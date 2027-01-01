part of 'frame_builder.dart';

int _resolveColorArgb(CellColor color, Uint32List palette, int defaultArgb) {
  return switch (color) {
    DefaultColor() => defaultArgb,
    RgbColor() => color.toArgb32,
    PaletteColor(:final index) => palette[index],
  };
}

(int foreground, int background) _resolveStyleColors(
  PaintState state,
  Style style,
) {
  var foreground = _resolveColorArgb(
    style.foreground,
    state.terminalPaletteArgb,
    state.terminalForegroundArgb,
  );
  var background = _resolveColorArgb(
    style.background,
    state.terminalPaletteArgb,
    state.terminalBackgroundArgb,
  );

  if (style.bold) {
    final boldColor = state.theme.boldColor;
    if (boldColor != null) {
      foreground = boldColor.toARGB32();
    } else if (state.theme.boldIsBright) {
      final raw = style.foreground;
      if (raw is PaletteColor && raw.index < 8) {
        foreground = state.terminalPaletteArgb[raw.index + 8];
      }
    }
  }

  if (style.inverse) (foreground, background) = (background, foreground);

  return (foreground, background);
}

final class _DecodedRow() {
  static const _text = 4;
  static const _background = 8;
  static const _cluster = 16;
  static const _placeholder = 32;
  static final _emptyCodepoints = Uint32List(0);
  static final _emptyFlags = Uint8List(0);
  static final _lastPlainRgb = Uint32List(2);

  RenderRowId? id;
  String? _fullText;
  var end = 0;
  var _writtenColumns = 0;
  var codepoints = _emptyCodepoints;
  Uint32List? _colors;
  var flags = _emptyFlags;

  // A null entry means the cell uses a pair of packed colors in _colors.
  // Keep simple glyphs in one run across color changes.
  // Explicit RGB colors are opaque, so zero means the default background.
  List<Style?> styles = const [];
  (int, String)? _singleCluster;
  List<(int, String)?>? _clusters;

  (int, String)? clusterAt(int col) {
    assert(flags[col] & _cluster != 0, 'Cell $col has no grapheme cluster.');
    final clusters = _clusters;
    return clusters == null ? _singleCluster : clusters[col];
  }

  String visibleText(int cols, StringBuffer scratch) {
    if (end == 0 || cols == 0) return '';
    if (cols >= end && _fullText != null) return _fullText!;
    scratch.clear();
    final limit = math.min(end, cols);
    var blanks = 0;
    for (var x = 0; x < limit; x++) {
      final cellWidth = width(x);
      if (cellWidth == .spacerTail || cellWidth == .spacerHead) continue;
      final codepoint = codepoints[x];
      if (styles[x]?.invisible == true ||
          codepoint == 0 ||
          (cellWidth == .wide && x + 1 >= cols)) {
        blanks += cellWidth == .wide ? 2 : 1;
        continue;
      }
      if (blanks != 0) scratch.write(' ' * blanks);
      blanks = 0;
      if (flags[x] & _cluster != 0) {
        scratch.write(clusterAt(x)!.$2);
      } else {
        scratch.writeCharCode(codepoint);
      }
    }
    final text = scratch.toString();
    final label = text.trimLeft().isEmpty ? '' : text;
    if (cols >= end) _fullText = label;
    return label;
  }

  void _ensureColumns(int columns) {
    if (columns > flags.length || columns * 2 < flags.length) {
      final capacity = columns + columns ~/ 4;
      codepoints = Uint32List(capacity);
      _colors = null;
      flags = Uint8List(capacity);
      styles = List.filled(capacity, const Style());
      _clusters = null;
      _writtenColumns = 0;
    }
  }

  void refresh(CellIterator cells, int columns) {
    _fullText = null;
    final limit = math.min(columns, cells.contentEnd);
    if (limit == 0 && _writtenColumns == 0) {
      if (flags.isNotEmpty) {
        codepoints = _emptyCodepoints;
        flags = _emptyFlags;
        _colors = null;
        _clusters = null;
        styles = const [];
      }
      return;
    }
    _ensureColumns(columns);
    end = 0;
    var firstClusterCol = -1;
    _singleCluster = null;
    var clusters = _clusters;

    final rowCodepoints = codepoints;
    final rowStyles = styles;
    final cellFlags = flags;
    var colors = _colors;
    var col = 0;
    var previousStyleId = 0;
    Style? previousStyle;
    if (limit > _writtenColumns) _writtenColumns = limit;
    while (col < limit && cells.next()) {
      // A Kitty placeholder and its combining marks describe an image.
      // Keep its column and background, but never shape or read it as text.
      final point = cells.codepoint;
      final placeholder = point == 0x10eeee;
      final length = placeholder ? 0 : cells.graphemeLength;
      final styleId = cells.styleId;
      final codepoint = placeholder ? 0 : point;
      rowCodepoints[col] = codepoint;
      final wide = cells.wide;

      final simple = length == 1 && wide == .narrow;
      if (styleId == 0) {
        rowStyles[col] = const Style();
      } else if (styleId == previousStyleId && previousStyle != null) {
        rowStyles[col] = previousStyle;
      } else if (simple &&
          (_isAsciiAlphanumeric(codepoint) || Atlas.isBoxOrBlock(codepoint)) &&
          (previousStyleId == styleId || cells.copyPlainRgb(_lastPlainRgb))) {
        final buffer = colors ??= Uint32List(cellFlags.length * 2);
        buffer[col * 2] = _lastPlainRgb[0];
        buffer[col * 2 + 1] = _lastPlainRgb[1];
        rowStyles[col] = previousStyle = null;
      } else {
        rowStyles[col] = previousStyle = cells.style;
      }
      previousStyleId = styleId;

      if (simple) {
        cellFlags[col] = _text;
        if (clusters != null) clusters[col] = null;
        col++;
        end = col;
        continue;
      }

      final background = length > 0 || wide == .spacerTail
          ? null
          : cells.backgroundArgb;
      final bits =
          wide.index |
          (placeholder ? _placeholder : 0) |
          (length > 0 ? _text : 0) |
          (length > 1 ? _cluster : 0) |
          (background != null ? _background : 0);
      if (bits != 0 || styleId != 0) end = col + 1;
      if (background != null) {
        (colors ??= Uint32List(cellFlags.length * 2))[col * 2 + 1] = background;
      }
      final cluster = length > 1 ? (length, cells.content) : null;
      if (clusters != null) {
        clusters[col] = cluster;
      } else if (cluster != null) {
        if (firstClusterCol < 0) {
          firstClusterCol = col;
          _singleCluster = cluster;
        } else {
          clusters = _clusters = List.filled(cellFlags.length, null)
            ..[firstClusterCol] = _singleCluster
            ..[col] = cluster;
          _singleCluster = null;
        }
      }
      cellFlags[col] = bits;
      col++;
    }
    _colors = colors;
    if (col < _writtenColumns) {
      rowCodepoints.fillRange(col, _writtenColumns, 0);
      rowStyles.fillRange(col, _writtenColumns, const Style());
      cellFlags.fillRange(col, _writtenColumns, 0);
      clusters?.fillRange(col, _writtenColumns);
    }
    _writtenColumns = col;
  }

  CellWide width(int col) => CellWide.values[flags[col] & 3];
  (int, int) colorsAt(PaintState state, int col, int? backgroundArgb) {
    final style = styles[col];
    if (style == null) {
      return (
        _colors![col * 2],
        backgroundArgb ?? state.terminalBackgroundArgb,
      );
    }
    final (fg, bg) = _resolveStyleColors(state, style);
    return (fg, style.inverse ? bg : backgroundArgb ?? bg);
  }

  int? background(int col) {
    if (flags[col] & _background == 0 && styles[col] != null) return null;
    final color = _colors![col * 2 + 1];
    return color == 0 ? null : color;
  }
}

typedef _PreeditCluster = ({
  String text,
  int firstCodepoint,
  int graphemeLength,
  int span,
});

typedef _PreeditRange = ({
  int row,
  int startCol,
  int endCol,
  int clusterOffset,
  List<_PreeditCluster> clusters,
});

final class _PreeditText {
  final String text;
  final List<_PreeditCluster> clusters;
  final int cellWidth;

  const new(this.text, this.clusters, this.cellWidth);

  const new empty() : text = '', clusters = const [], cellWidth = 0;

  factory parse(String text) {
    if (text.isEmpty) return const _PreeditText.empty();

    final codepoints = Uint32List.fromList(text.runes.toList(growable: false));
    final clusters = <_PreeditCluster>[];
    var cellWidth = 0;
    var index = 0;
    while (index < codepoints.length) {
      final result = unicodeGraphemeWidth(
        Uint32List.sublistView(codepoints, index),
      );
      final end = math.min(index + result.consumed, codepoints.length);
      if (end <= index) break;

      final span = result.width;
      if (span > 0) {
        cellWidth += span;
        clusters.add((
          text: String.fromCharCodes(codepoints, index, end),
          firstCodepoint: codepoints[index],
          graphemeLength: end - index,
          span: span,
        ));
      }
      index = end;
    }

    return _PreeditText(text, clusters, cellWidth);
  }

  _PreeditRange? layout(RenderStateCursor cursor, int rows, int cols) {
    final row = cursor.viewportY;
    final col = cursor.viewportX;
    if (clusters.isEmpty ||
        !cursor.viewportHasValue ||
        cursor.passwordInput ||
        row < 0 ||
        row >= rows ||
        col < 0 ||
        col >= cols) {
      return null;
    }

    final start = (cols - cellWidth).clamp(0, col);
    var width = cellWidth;
    var offset = 0;
    while (width > cols) {
      width -= clusters[offset++].span;
    }
    if (width == 0) return null;
    return (
      row: row,
      startCol: start,
      endCol: start + width,
      clusterOffset: offset,
      clusters: clusters,
    );
  }
}
