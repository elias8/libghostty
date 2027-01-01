part of 'frame_builder.dart';

const _italicOverhangFontSizeFactor = 0.15;

// Conservative context lets boundary-crossing ligatures shape correctly.
const _operatorLigatureContextCells = 16;

// Above common wide terminal columns; caps pathological operator animations.
const _operatorRunChunkCells = 256;

bool _isGraphicsElement(int codepoint) => switch (codepoint) {
  final cp when Atlas.isBoxOrBlock(cp) => true,
  >= 0xE0B0 && <= 0xE0D7 ||
  >= 0x1CC00 && <= 0x1CEBF ||
  >= 0x1FB00 && <= 0x1FBFF => true,
  _ => false,
};

@pragma('wasm:prefer-inline')
bool _isAsciiAlphanumeric(int cp) =>
    (cp >= 0x30 && cp <= 0x39) ||
    (cp >= 0x41 && cp <= 0x5A) ||
    (cp >= 0x61 && cp <= 0x7A);

bool _isSymbolCodepoint(int codepoint) {
  // Matches the symbol blocks Ghostty considers for glyph constraints.
  if (codepoint < 0x2190) return false;
  return switch (codepoint) {
    >= 0xE000 && <= 0xF8FF ||
    >= 0xF0000 && <= 0xFFFFD ||
    >= 0x100000 && <= 0x10FFFD ||
    >= 0x2190 && <= 0x21FF ||
    >= 0x2460 && <= 0x24FF ||
    >= 0x2600 && <= 0x26FF ||
    >= 0x2700 && <= 0x27BF ||
    >= 0x1F100 && <= 0x1F1FF ||
    >= 0x1F300 && <= 0x1F6FF => true,
    _ => false,
  };
}

enum _CellHighlight() {
  none,
  searchMatch,
  selection,
  selectedSearchMatch,
}

/// Rebuilds rows, owning cell traversal, style transitions, and channel runs.
final class _RowBuilder(
  final Atlas _atlas,
  final SpriteBuffer _sprites,
  final PaintState _state,
) {
  final _searchHighlights = _SearchHighlights();
  final _operatorCodepoints = <int>[];
  var _operatorLength = 0;
  var _operatorStart = 0;
  late CellMetrics _metrics;
  var _inverseDpr = 1.0;
  int? _backgroundAlpha;
  TerminalTheme? _cachedTheme;
  var _preedit = const _PreeditText.empty();
  _PreeditRange? _preeditRange;
  LinkSnapshot _links = .empty;
  LinkSnapshot _rowLinks = .empty;

  var _rowIndex = 0;
  var _column = 0;
  double get _x => _column * _metrics.cellWidth;
  var _y = 0.0;
  var _underline = SgrUnderline.none;
  int? _underlineColor;
  int? _prevBackgroundArgb;
  var _prevHighlight = _CellHighlight.none;
  HyperlinkStyle? _prevLinkStyle;
  var _foregroundArgb = 0xFFFFFFFF;
  static const _noBackground = -1;
  int _backgroundArgb = _noBackground;
  var _style = const Style();
  var _canReuseStyle = false;
  var _hidden = false;
  var _hasDecoration = false;
  var _hasBlink = false;
  var _backgroundStart = 0;
  int _backgroundRunArgb = _noBackground;
  var _preeditEmitted = false;
  var _previousSymbol = false;
  late _DecodedRow _row;

  double get _pxFontSize => _state.theme.fontSize * _atlas.devicePixelRatio;

  void beginFrame(LinkSnapshot links) {
    _metrics = _state.metrics;
    _inverseDpr = 1.0 / _atlas.devicePixelRatio;
    _links = links;
    final theme = _state.theme;
    if (!identical(theme, _cachedTheme)) {
      _backgroundAlpha =
          theme.applyOpacityToCellBackgrounds && theme.backgroundOpacity < 1.0
          ? (theme.backgroundOpacity * 255).round()
          : null;
      _cachedTheme = theme;
    }
  }

  bool rebuildRow(
    int rowIndex,
    _DecodedRow row, {
    required RowSelectionRange? selection,
  }) {
    if (_operatorLength != 0) _endOperatorRun();
    _sprites.beginRow(rowIndex);

    _row = row;
    _rowIndex = rowIndex;
    _y = rowIndex * _metrics.cellHeight;
    _column = 0;

    _canReuseStyle = false;
    _hasBlink = false;
    _backgroundStart = 0;
    _backgroundRunArgb = _noBackground;
    _preeditEmitted = false;
    _previousSymbol = false;
    _rowLinks = _links.forRow(rowIndex);
    final rowHasLinks = !_rowLinks.isEmpty;
    final hasOverlay =
        selection != null ||
        _searchHighlights._active ||
        rowHasLinks ||
        _preeditRange?.row == rowIndex;
    final end = hasOverlay ? _state.cols : row.end;
    while (_column < end) {
      if (!hasOverlay && row.flags[_column] == _DecodedRow._text) {
        _writeTextRun(end);
      } else {
        _writeCell(selection: selection, hasLinks: rowHasLinks);
      }
    }

    _flushForeground();
    _flushBackgroundRun(end);
    _sprites.endRow();
    return _hasBlink;
  }

  void updatePreedit(String text, RowDirtyTracker dirtyRows) {
    final previous = _preeditRange;
    if (text != _preedit.text) _preedit = _PreeditText.parse(text);
    final next = _preeditRange = _preedit.layout(
      _state.cursor,
      _state.rows,
      _state.cols,
    );
    _state.preeditActive = next != null;
    if (next == previous) return;
    if (previous != null) dirtyRows.markRow(previous.row);
    if (next != null) dirtyRows.markRow(next.row);
  }

  int _cellBackgroundArgb(int argb, {required bool inverse}) {
    final alpha = _backgroundAlpha;
    if (inverse || alpha == null) return argb;
    final adjustedAlpha = (((argb >>> 24) & 0xFF) * alpha + 127) ~/ 255;
    return (adjustedAlpha << 24) | (argb & 0x00FFFFFF);
  }

  void _emitCodepoint(int codepoint, {required double x}) {
    final entry = _atlas.addCodepoint(
      codepoint,
      bold: _style.bold,
      italic: _style.italic,
    );
    _emitEntry(entry, x: x, wideText: false);
  }

  void _emitDecorations(int span) {
    final x = _x;
    final style = _style;
    final right = x + _metrics.cellWidth * span;

    if (_underline != .none) {
      final entry = _atlas.addDecoration(_underline);
      for (var i = 0; i < span; i++) {
        final glyph = i == 0 || entry is AtlasEntry
            ? entry
            : _atlas.addDecoration(_underline);
        _emitEntry(
          glyph,
          x: x + _metrics.cellWidth * i,
          wideText: false,
          foreground: _underlineColor,
        );
      }
    }

    if (style.strikethrough) {
      final strikeY = _y + _metrics.strikethroughPosition;
      _sprites.decoration.add(
        x,
        strikeY,
        right,
        strikeY + _metrics.strikethroughThickness,
        _foregroundArgb,
      );
    }

    if (style.overline) {
      final overY = _y + _metrics.overlinePosition;
      _sprites.decoration.add(
        x,
        overY,
        right,
        overY + _metrics.underlineThickness,
        _foregroundArgb,
      );
    }
  }

  void _emitEntry(
    Glyph glyph, {
    required double x,
    required bool wideText,
    int? foreground,
  }) {
    final color = foreground ?? _foregroundArgb;
    final channel = switch (glyph.lane) {
      .emoji => _sprites.emoji,
      .sprite => _sprites.sprite,
      .text => wideText ? _sprites.wide : _sprites.regular,
      .decoration => _sprites.underline,
    };
    switch (glyph) {
      case DirectGlyph():
        channel.addDirect(x, _y, glyph, _inverseDpr, color);
      case AtlasEntry():
        channel.add(
          x + glyph.bearingX * _inverseDpr,
          _y + glyph.bearingY * _inverseDpr,
          glyph,
          _inverseDpr,
          glyph.lane == .emoji ? 0 : color,
        );
    }
  }

  void _writeTextRun(int end) {
    final row = _row;
    final style = row.styles[_column];
    if (row.codepoints[_column] == 0x20 &&
        style != null &&
        style.background is RgbColor &&
        !style.inverse &&
        !style.blink &&
        style.underline == .none &&
        !style.overline &&
        !style.strikethrough) {
      if (_operatorLength != 0) _flushForeground();
      _canReuseStyle = false;
      _previousSymbol = false;
      _backgroundArgb = _cellBackgroundArgb(
        (style.background as RgbColor).toArgb32,
        inverse: false,
      );
      _syncBackgroundRun();
      _column++;
      return;
    }
    if (!_canReuseStyle ||
        !identical(style, _style) ||
        _prevBackgroundArgb != null) {
      _flushForeground();
      _resolveStyle(backgroundArgb: null, highlight: .none, linkStyle: null);
    }
    if (style == null) {
      final colors = row._colors!;
      _previousSymbol = false;
      do {
        final offset = _column * 2;
        final bg = colors[offset + 1];
        _backgroundArgb = bg == 0
            ? _noBackground
            : _cellBackgroundArgb(bg, inverse: false);
        _syncBackgroundRun();
        final codepoint = row.codepoints[_column];
        final entry = codepoint < 0x80
            ? _atlas.cachedAscii(codepoint, const Style())
            : _atlas.cachedBox(codepoint);
        if (entry == null) {
          _foregroundArgb = colors[offset];
          _emitCodepoint(codepoint, x: _x);
        } else {
          _emitCached(
            entry,
            colors[offset],
            codepoint < 0x80 ? _sprites.regular : _sprites.sprite,
          );
        }
        _column++;
      } while (_column < end && row.styles[_column] == null);
      return;
    }
    _syncBackgroundRun();
    do {
      if (_hidden) {
        _previousSymbol = false;
      } else {
        final codepoint = row.codepoints[_column];
        final entry = _isAsciiAlphanumeric(codepoint)
            ? _atlas.cachedAscii(codepoint, _style)
            : null;
        if (codepoint == 0x20) {
          _previousSymbol = false;
          if (_operatorLength != 0) _flushForeground();
        } else if (entry == null) {
          _emitTextRunFallback(codepoint);
        } else {
          _previousSymbol = false;
          if (_operatorLength != 0) _flushForeground();
          _emitCached(entry, _foregroundArgb, _sprites.regular);
        }
        if (_hasDecoration) _emitDecorations(1);
      }
      _column++;
    } while (_column < end &&
        row.flags[_column] == _DecodedRow._text &&
        identical(row.styles[_column], style));
  }

  void _emitTextRunFallback(int codepoint) {
    if (Atlas.isBoxOrBlock(codepoint)) {
      final entry = _atlas.cachedBox(codepoint);
      if (entry != null) {
        _previousSymbol = false;
        if (_operatorLength != 0) _flushForeground();
        _emitCached(entry, _foregroundArgb, _sprites.sprite);
        return;
      }
    }
    _emitForeground(span: 1, glyphSpan: _glyphSpan(1));
  }

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _emitCached(AtlasEntry entry, int color, AtlasSprites channel) {
    channel.add(
      _x + entry.bearingX * _inverseDpr,
      _y + entry.bearingY * _inverseDpr,
      entry,
      _inverseDpr,
      color,
    );
  }

  void _emitForeground({required int span, required int glyphSpan}) {
    final flags = _row.flags[_column];
    if (flags & _DecodedRow._text == 0) {
      _flushForeground();
      return;
    }

    final codepoint = _row.codepoints[_column];
    final cluster = flags & _DecodedRow._cluster == 0
        ? null
        : _row.clusterAt(_column);
    final style = _style;

    if (cluster == null && span == 1 && codepoint > 0x20 && codepoint < 0x7F) {
      if (!_isAsciiAlphanumeric(codepoint)) {
        if (_operatorLength == 0) _operatorStart = _column;
        if (_operatorLength == _operatorCodepoints.length) {
          _operatorCodepoints.add(codepoint);
        } else {
          _operatorCodepoints[_operatorLength] = codepoint;
        }
        _operatorLength++;
        return;
      }

      _flushForeground();
      _emitCodepoint(codepoint, x: _x);
      return;
    }

    _flushForeground();
    if (codepoint == 0x20 && cluster == null) return;
    final entry = _atlas.resolve(
      content: cluster?.$2,
      codepoint: codepoint,
      graphemeLength: cluster?.$1 ?? 1,
      style: style,
      span: glyphSpan,
      borrowedCell: glyphSpan != span,
    );
    if (entry == null) return;
    _emitEntry(entry, x: _x, wideText: glyphSpan == 2);
  }

  void _emitPreedit(_PreeditRange range) {
    final underlineY = _y + _metrics.underlinePosition;
    _sprites.decoration.add(
      range.startCol * _metrics.cellWidth,
      underlineY,
      range.endCol * _metrics.cellWidth,
      underlineY + _metrics.underlineThickness,
      _state.terminalForegroundArgb,
    );

    var col = range.startCol;
    for (var i = range.clusterOffset; i < range.clusters.length; i++) {
      final cluster = range.clusters[i];
      final entry = _atlas.resolve(
        content: cluster.text,
        codepoint: cluster.firstCodepoint,
        graphemeLength: cluster.graphemeLength,
        style: const Style(),
        span: cluster.span,
      );
      if (entry != null) {
        _emitEntry(
          entry,
          x: col * _metrics.cellWidth,
          wideText: cluster.span == 2,
          foreground: _state.terminalForegroundArgb,
        );
      }
      col += cluster.span;
    }
  }

  void _emitShapedChunk(int coreStart, int coreEnd, double spacing) {
    final textStart = math.max(0, coreStart - _operatorLigatureContextCells);
    final textEnd = math.min(
      _operatorLength,
      coreEnd + _operatorLigatureContextCells,
    );
    final text = String.fromCharCodes(_operatorCodepoints, textStart, textEnd);
    final textX = (_operatorStart + textStart) * _metrics.cellWidth;
    final coreX = (_operatorStart + coreStart) * _metrics.cellWidth;
    final coreRight = (_operatorStart + coreEnd) * _metrics.cellWidth;
    final overhang = coreEnd == _operatorLength
        ? (math.max(0.0, -spacing).ceilToDouble() +
                  (_style.italic
                      ? math.max(
                          1.0,
                          (_pxFontSize * _italicOverhangFontSizeFactor)
                              .ceilToDouble(),
                        )
                      : 0.0)) *
              _inverseDpr
        : 0.0;
    final run = _atlas.paragraphs.acquire(
      text,
      foreground: _foregroundArgb,
      bold: _style.bold,
      italic: _style.italic,
      x: textX,
      baselineY: _y + _metrics.baseline,
      clip: Rect.fromLTRB(
        coreX,
        _y,
        coreRight + overhang,
        _y + _metrics.cellHeight,
      ),
    );
    _sprites.shaped.add(run);
  }

  void _flushBackgroundRun(int endCol) {
    if (_backgroundRunArgb == _noBackground) return;
    _sprites.background.add(
      _backgroundStart * _metrics.cellWidth,
      _y,
      endCol * _metrics.cellWidth,
      _y + _metrics.cellHeight,
      _backgroundRunArgb,
    );
  }

  void _flushForeground() {
    if (_operatorLength == 0) return;

    try {
      final spacing = _operatorLength == 1
          ? double.nan
          : _atlas.paragraphs.operatorSpacing(
              bold: _style.bold,
              italic: _style.italic,
            );
      if (spacing.isNaN) {
        // A common spacing cannot align differing advances within a paragraph.
        // Keep proportional punctuation at its natural size on its own cell.
        for (var i = 0; i < _operatorLength; i++) {
          _emitCodepoint(
            _operatorCodepoints[i],
            x: (_operatorStart + i) * _metrics.cellWidth,
          );
        }
      } else {
        for (
          var start = 0;
          start < _operatorLength;
          start += _operatorRunChunkCells
        ) {
          _emitShapedChunk(
            start,
            math.min(start + _operatorRunChunkCells, _operatorLength),
            spacing,
          );
        }
      }
    } finally {
      _endOperatorRun();
    }
  }

  void _endOperatorRun() {
    if (_operatorCodepoints.length > 32) _operatorCodepoints.clear();
    _operatorLength = 0;
  }

  int _glyphSpan(int span) {
    if (span > 1) {
      _previousSymbol = false;
      return span;
    }

    final codepoint = _row.codepoints[_column];
    final symbol = _isSymbolCodepoint(codepoint);
    final graphicsElement = symbol && _isGraphicsElement(codepoint);
    final previousSymbol = _previousSymbol;
    _previousSymbol = symbol && !graphicsElement;
    if (!symbol ||
        graphicsElement ||
        previousSymbol ||
        _column + 1 >= _state.cols) {
      return 1;
    }

    // Symbol glyphs may borrow a following blank cell without changing the
    // terminal's logical cursor or decoration span.
    final nextCodepoint = _row.codepoints[_column + 1];
    return nextCodepoint == 0 ||
            nextCodepoint == 0x20 ||
            nextCodepoint == 0x2002
        ? 2
        : 1;
  }

  HyperlinkStyle? _linkStyle() {
    final position = Position(row: _rowIndex, col: _column);
    if (_rowLinks.isHighlighted(position)) {
      return _state.theme.hyperlink.highlighted;
    }
    return _rowLinks.contains(position) ? _state.theme.hyperlink.idle : null;
  }

  void _resolveStyle({
    required int? backgroundArgb,
    required _CellHighlight highlight,
    required HyperlinkStyle? linkStyle,
  }) {
    final stored = _row.styles[_column];
    final style = stored ?? const Style();

    var (fg, bg) = _row.colorsAt(_state, _column, backgroundArgb);
    var explicitBg =
        style.inverse ||
        style.background is! DefaultColor ||
        backgroundArgb != null;
    final selection = switch (highlight) {
      .searchMatch => _state.theme.search.match,
      .selection => _state.theme.selection,
      .selectedSearchMatch => _state.theme.search.selectedMatch,
      .none => null,
    };
    if (selection != null) {
      final searchHighlight = highlight != .selection;
      final foreground =
          selection.foreground
              ?.resolve(cellForeground: Color(fg), cellBackground: Color(bg))
              .toARGB32() ??
          (searchHighlight ? fg : _state.terminalBackgroundArgb);
      final background =
          selection.background
              ?.resolve(cellForeground: Color(fg), cellBackground: Color(bg))
              .toARGB32() ??
          (searchHighlight ? bg : _state.terminalForegroundArgb);
      fg = foreground;
      bg = background;
      explicitBg = true;
    }

    fg = linkStyle?.textColor?.toARGB32() ?? fg;
    _canReuseStyle = stored != null;
    _underline = style.underline;
    final underlineColor = style.underlineColor;
    _underlineColor = underlineColor == null
        ? null
        : _resolveColorArgb(underlineColor, _state.terminalPaletteArgb, fg);
    if (_underline == .none &&
        linkStyle != null &&
        linkStyle.underline != .none) {
      _underline = linkStyle.underline;
      _underlineColor = linkStyle.underlineColor?.toARGB32();
    }
    if (style.faint) {
      fg = _faint(fg);
      if (_underlineColor case final color?) _underlineColor = _faint(color);
    }

    _prevBackgroundArgb = backgroundArgb;
    _style = style;
    _hidden = style.invisible || (!_state.blinkVisible && style.blink);
    _hasBlink = _hasBlink || style.blink;
    _hasDecoration =
        _underline != .none || style.strikethrough || style.overline;
    _foregroundArgb = fg;
    _backgroundArgb = explicitBg
        ? _cellBackgroundArgb(bg, inverse: style.inverse || selection != null)
        : _noBackground;
    _prevHighlight = highlight;
    _prevLinkStyle = linkStyle;
  }

  int _faint(int argb) {
    final alpha = ((argb >>> 24) * _state.faintAlpha + 127) ~/ 255;
    return (alpha << 24) | (argb & 0x00ffffff);
  }

  void _skipPreeditCell(_PreeditRange range, int span) {
    if (!_preeditEmitted) {
      _flushForeground();
      _flushBackgroundRun(_column);
      _backgroundStart = range.endCol;
      _backgroundRunArgb = _noBackground;
      _emitPreedit(range);
      _preeditEmitted = true;
    }

    _column += span;
  }

  void _syncBackgroundRun() {
    if (_backgroundArgb == _backgroundRunArgb) return;

    _flushBackgroundRun(_column);

    _backgroundRunArgb = _backgroundArgb;
    _backgroundStart = _column;
  }

  void _writeCell({
    required RowSelectionRange? selection,
    required bool hasLinks,
  }) {
    final span = _row.width(_column) == .wide ? 2 : 1;
    final glyphSpan = _glyphSpan(span);
    final preedit = _preeditRange;
    if (preedit != null &&
        preedit.row == _rowIndex &&
        _column < preedit.endCol &&
        _column + span > preedit.startCol) {
      _previousSymbol = false;
      _skipPreeditCell(preedit, span);
      return;
    }

    final highlight = _searchHighlights.at(
      _rowIndex,
      _column,
      selected:
          selection != null &&
          _column >= selection.startCol &&
          _column <= selection.endCol,
    );
    final linkStyle = hasLinks ? _linkStyle() : null;
    final backgroundArgb = _row.background(_column);
    if (!_canReuseStyle ||
        !identical(_row.styles[_column], _style) ||
        backgroundArgb != _prevBackgroundArgb ||
        highlight != _prevHighlight ||
        linkStyle != _prevLinkStyle) {
      _flushForeground();
      _resolveStyle(
        backgroundArgb: backgroundArgb,
        highlight: highlight,
        linkStyle: linkStyle,
      );
    }
    _syncBackgroundRun();

    if (!_hidden && _row.flags[_column] & _DecodedRow._placeholder == 0) {
      _emitForeground(span: span, glyphSpan: glyphSpan);
      if (_hasDecoration) {
        _emitDecorations(span);
      }
    } else {
      _flushForeground();
      _previousSymbol = false;
    }

    _column += span;
  }
}

/// Cell coverage precomputed when a search snapshot changes.
final class _SearchHighlights() {
  var _cells = Uint8List(0);
  var _active = false;
  var _cols = 0;
  var _rows = 0;
  var _viewportOffset = 0;

  _CellHighlight at(int row, int col, {required bool selected}) {
    if (!_active) return selected ? .selection : .none;
    if (row < 0 || row >= _rows || col < 0 || col >= _cols) {
      return selected ? .selection : .none;
    }
    return switch (_cells[row * _cols + col]) {
      2 => .selectedSearchMatch,
      1 when !selected => .searchMatch,
      _ when selected => .selection,
      _ => .none,
    };
  }

  void update(
    List<Selection>? newMatches,
    Selection? selected, {
    required PaintState state,
    required RowDirtyTracker dirtyRows,
  }) {
    if (newMatches == null &&
        _rows == state.rows &&
        _cols == state.cols &&
        _viewportOffset == state.viewportOffset) {
      return;
    }
    final matches = newMatches ?? const <Selection>[];
    if (!_active && matches.isEmpty && selected == null) return;
    for (var index = 0; index < _cells.length;) {
      if (_cells[index] == 0) {
        index++;
        continue;
      }
      final row = index ~/ _cols;
      dirtyRows.markRow(row);
      index = (row + 1) * _cols;
    }
    _rows = state.rows;
    _cols = state.cols;
    _viewportOffset = state.viewportOffset;
    _active = matches.isNotEmpty || selected != null;

    final length = _rows * _cols;
    if (_cells.length != length) {
      _cells = Uint8List(length);
    } else {
      _cells.fillRange(0, length, 0);
    }
    if (!_active) return;

    for (final match in matches) {
      _mark(match, 1, dirtyRows);
    }
    // The selected match overwrites ordinary matches at overlapping cells.
    if (selected != null) _mark(selected, 2, dirtyRows);
  }

  void _mark(Selection selection, int value, RowDirtyTracker dirtyRows) {
    final range = ViewportSelection.resolve(
      selection,
      rows: _rows,
      cols: _cols,
      viewportOffset: _viewportOffset,
    );
    if (range == null) return;
    for (var row = range.firstRow; row <= range.lastRow; row++) {
      final offset = row * _cols;
      _cells.fillRange(
        offset + range.startColumn(row),
        offset + range.endColumn(row),
        value,
      );
      dirtyRows.markRow(row);
    }
  }
}
