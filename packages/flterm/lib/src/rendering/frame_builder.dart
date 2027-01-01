import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:libghostty/libghostty.dart';

import '../foundation/cell_metrics.dart';
import '../foundation/cell_range.dart';
import '../foundation/dynamic_color.dart';
import '../foundation/terminal_theme.dart';
import '../links/link_snapshot.dart';
import 'atlas/atlas.dart';
import 'atlas/sprite_buffer.dart';
import 'paint_state.dart';

part 'frame_cells.dart';
part 'frame_rows.dart';

typedef SearchSnapshot = (List<Selection>, Selection?) Function();

// RenderState.update consumes the terminal's dirty flags. Keep them until
// the next update so every view can compose the same snapshot independently.
final class _TerminalSnapshot._(final Terminal terminal) {
  static final _snapshots = Expando<_TerminalSnapshot>();
  final state = RenderState();
  var _users = 0;
  var _stale = true;
  var revision = 0;

  factory acquire(Terminal terminal) {
    final snapshot = _snapshots[terminal] ??= _TerminalSnapshot._(terminal);
    if (++snapshot._users == 2) {
      terminal.addListener(snapshot._invalidate);
      snapshot._stale = true;
    }
    return snapshot;
  }

  void release() {
    if (--_users == 1) terminal.removeListener(_invalidate);
    if (_users == 0) {
      _snapshots[terminal] = null;
      state.dispose();
    }
  }

  void _invalidate() => _stale = true;

  DirtyState update(int previous) {
    if (_users == 1 || _stale) {
      if (state.dirty != .clean) state.clean();
      state.update(terminal);
      revision++;
      _stale = false;
    }
    if (previous == revision) return .clean;
    return previous + 1 == revision ? state.dirty : .full;
  }
}

final class CapturedFrame(final DirtyState dirty, final int viewportOffset);

/// Builds terminal visual layers for the current frame.
///
/// Reads terminal cells and writes [SpriteBuffer] channels for text, emoji,
/// built-in sprites, backgrounds, and decorations. The terminal surface owns
/// this builder and coordinates its lifecycle with the atlas and painters.
class FrameBuilder(
  final Atlas _atlas,
  final SpriteBuffer _sprites,
  final PaintState _state,
) {
  final _rows = RowIterator();
  final _cells = CellIterator();
  _TerminalSnapshot? _snapshot;

  RenderState get renderState => _snapshot!.state;
  final _dirtyRows = RowDirtyTracker();
  LinkSnapshot _linkSnapshot = .empty;
  late final _blankRow = _DecodedRow();
  final _decodedRows = <_DecodedRow>[];
  var _revision = -1;
  var _blinkRows = Uint8List(0);

  late final _rowBuilder = _RowBuilder(_atlas, _sprites, _state);

  String readVisibleText({required int rows, required int cols}) {
    final text = StringBuffer();
    final scratch = StringBuffer();
    var previous = -1;
    for (var y = 0; y < rows; y++) {
      final label = _rowAt(y).visibleText(cols, scratch);
      if (label.isEmpty) continue;
      if (text.isNotEmpty) text.write('\n' * (y - previous));
      text.write(label);
      previous = y;
    }
    return text.toString();
  }

  _DecodedRow _rowAt(int row) =>
      _decodedRows[(_state.viewportOffset + row) % _state.rows];

  _DecodedRow _paintRow(_DecodedRow row) {
    if (row.flags.isNotEmpty) return row;
    return _blankRow.._ensureColumns(_state.cols);
  }

  /// Reconfigures sprite storage for the current grid size.
  void configure(int rows, int cols) {
    _sprites.configure(rows, cols);
    _dirtyRows.resize(rows);
    if (_decodedRows.length > rows * 2) _decodedRows.length = rows;
    _invalidateRows();
    while (_decodedRows.length < rows) {
      _decodedRows.add(_DecodedRow());
    }
    _blinkRows = Uint8List(rows);
  }

  /// Releases the owned libghostty iterators.
  void dispose() {
    _clearCursorGlyph();
    _decodedRows.clear();

    _snapshot?.release();
    _snapshot = null;
    _cells.dispose();
    _rows.dispose();
  }

  /// Rebuilds every visible row on the next sync.
  void markAllRowsDirty() {
    _dirtyRows.markAll();
  }

  /// Rebuilds only rows containing SGR 5 blinking cells on the next sync.
  void markBlinkRowsDirty() {
    for (var row = 0; row < _blinkRows.length; row++) {
      if (_blinkRows[row] != 0) _dirtyRows.markRow(row);
    }
  }

  /// Rebuilds rows `[from, toExclusive)` on the next sync.
  void markRowsDirty(int from, int toExclusive) {
    _dirtyRows.markRange(from, toExclusive);
  }

  /// Re-resolves the cursor glyph from the last cursor cell snapshot.
  ///
  /// Used when flterm-side state changes, such as focus or blink visibility,
  /// without a new terminal render state.
  void refreshCursorGlyph() {
    _clearCursorGlyph();
    final cursor = _state.cursor;
    if (!cursor.viewportHasValue ||
        !cursor.visible ||
        !_state.cursorFocused ||
        cursor.passwordInput ||
        cursor.visualStyle != .block ||
        cursor.viewportY >= _state.rows ||
        cursor.viewportX >= _state.cols) {
      return;
    }

    final row = _rowAt(cursor.viewportY);
    final col = cursor.viewportX;
    if (col >= row.end || row.flags[col] & _DecodedRow._text == 0) return;
    final style = row.styles[col] ?? const Style();
    if (style.invisible || (style.blink && !_state.blinkVisible)) return;

    final cluster = row.flags[col] & _DecodedRow._cluster == 0
        ? null
        : row.clusterAt(col);
    final glyph = _atlas.resolve(
      content: cluster?.$2,
      codepoint: row.codepoints[col],
      graphemeLength: cluster?.$1 ?? 1,
      style: style,
      span: _state.cursorWide ? 2 : 1,
    );
    if (glyph == null) return;
    _state.cursorGlyph = glyph;
    final tint = _state.theme.cursor.textColor;
    _state.cursorGlyphPaint.colorFilter = ColorFilter.mode(
      tint == null
          ? Color(_state.terminalBackgroundArgb)
          : _cursorColor(row, col, tint),
      BlendMode.modulate,
    );
  }

  void _clearCursorGlyph() {
    if (_state.cursorGlyph case final DirectGlyph glyph) glyph.dispose();
    _state.cursorGlyph = null;
  }

  /// Syncs terminal state into paint-ready buffers.
  void sync(
    Terminal terminal, {
    required bool terminalDirty,
    List<Selection>? searchMatches,
    Selection? selectedSearchMatch,
    String preeditText = '',
    LinkSnapshotBuilder? links,
  }) {
    final frame = terminalDirty || !identical(_snapshot?.terminal, terminal)
        ? capture(terminal)
        : null;
    if (frame == null && searchMatches != null) {
      _state.viewportOffset = terminal.scrollbar.offset;
    }
    _updateLinkSnapshot(resolveLinks(links));
    compose(
      frame,
      forceFullRedraw: false,
      searchMatches: searchMatches,
      selectedSearchMatch: selectedSearchMatch,
      preeditText: preeditText,
      links: _linkSnapshot,
    );
  }

  LinkSnapshot resolveLinks(LinkSnapshotBuilder? build) =>
      build?.call((state: renderState, rows: _rows, cells: _cells)) ?? .empty;

  void _markLinkRowsDirty(CellRange? range) {
    if (range != null) markRowsDirty(range.start.row, range.end.row + 1);
  }

  void _markLinkSnapshotRowsDirty(LinkSnapshot snapshot) {
    _markLinkRowsDirty(snapshot.highlighted);
    for (final match in snapshot.matches) {
      _markLinkRowsDirty(match.link.range);
    }
  }

  void _updateLinkSnapshot(LinkSnapshot value) {
    if (_linkSnapshot == value) return;
    final previous = _linkSnapshot;
    _linkSnapshot = value.frozen();
    if (listEquals(previous.matches, value.matches)) {
      _markLinkRowsDirty(previous.highlighted);
      _markLinkRowsDirty(value.highlighted);
    } else {
      _markLinkSnapshotRowsDirty(previous);
      _markLinkSnapshotRowsDirty(value);
    }
  }

  CapturedFrame capture(Terminal terminal) {
    if (!identical(_snapshot?.terminal, terminal)) {
      _snapshot?.release();
      _snapshot = _TerminalSnapshot.acquire(terminal);
      _revision = -1;
    }
    final snapshot = _snapshot!;
    final dirty = snapshot.update(_revision);
    if (_revision + 1 < snapshot.revision) _invalidateRows();
    _revision = snapshot.revision;
    return CapturedFrame(dirty, terminal.scrollbar.offset);
  }

  /// Preserves captured changes until the next live sync.
  void discardCaptured(CapturedFrame? frame) {
    switch (frame?.dirty ?? DirtyState.full) {
      case DirtyState.clean:
        return;
      case DirtyState.partial:
        _invalidateRows();
        _rows.reset(renderState);
        while (_rows.nextDirty()) {
          final row = _viewportRow;
          if (row < 0 || row >= _state.rows) continue;
          _dirtyRows.markRow(row);
        }
      case DirtyState.full:
        _invalidateRows();
        _dirtyRows.markAll();
    }
  }

  void compose(
    CapturedFrame? newFrame, {
    required bool forceFullRedraw,
    required List<Selection>? searchMatches,
    required Selection? selectedSearchMatch,
    required String preeditText,
    required LinkSnapshot links,
  }) {
    var dirty = newFrame?.dirty ?? DirtyState.clean;
    final colors = newFrame == null ? null : renderState.colors;
    if (newFrame != null) {
      if (_state.updateTerminalColors(colors!) || forceFullRedraw) {
        _invalidateRows();
        dirty = .full;
      }
      _state.viewportOffset = newFrame.viewportOffset;
      _state.cursor = _visualCursor(renderState.cursor);
    }
    _rowBuilder._searchHighlights.update(
      searchMatches,
      selectedSearchMatch,
      state: _state,
      dirtyRows: _dirtyRows,
    );
    _rowBuilder.updatePreedit(preeditText, _dirtyRows);
    if (dirty != .clean || _dirtyRows.anyDirty) {
      _build(dirty, links);
    }
    if (colors != null) _syncCursor(colors.cursor);
    _atlas.ensureImage();
  }

  int get _viewportRow {
    final row = _rows.index;
    assert(row == _rows.viewportY, 'FLTerm requires zero viewport overscan.');
    return row;
  }

  void _build(DirtyState dirty, LinkSnapshot links) {
    _rowBuilder.beginFrame(links);

    final rebuildAll = dirty == DirtyState.full;
    final useDirtyIterator =
        dirty == renderState.dirty &&
        dirty != .clean &&
        (dirty != .partial || !_dirtyRows.anyDirty);
    final onlyDirtyRows = useDirtyIterator && dirty == .partial;
    _rows.reset(renderState);

    while (useDirtyIterator ? _rows.nextDirty() : _rows.next()) {
      final row = _viewportRow;
      if (row < 0 || row >= _state.rows) continue;
      final dirtyRow = onlyDirtyRows || (dirty != .clean && _rows.dirty);
      if (!useDirtyIterator &&
          !rebuildAll &&
          !dirtyRow &&
          !_dirtyRows.isDirty(row)) {
        continue;
      }

      final decoded = _rowAt(row);
      final id = dirtyRow ? null : _rows.id;
      if (id == null || decoded.id != id) {
        _cells.reset(_rows);
        decoded.refresh(_cells, _state.cols);
        decoded.id = id;
      }
      _blinkRows[row] =
          _rowBuilder.rebuildRow(
            row,
            _paintRow(decoded),
            selection: _rows.selection,
          )
          ? 1
          : 0;
    }
    _dirtyRows._clear();
    _sprites.seal();
  }

  void _invalidateRows() {
    for (final row in _decodedRows) {
      row.id = null;
    }
  }

  RenderStateCursor _visualCursor(RenderStateCursor cursor) {
    final shape = cursor.visualStyle == .block
        ? _state.theme.cursor.shape
        : cursor.visualStyle;
    final x = cursor.wideTail && cursor.viewportX > 0
        ? cursor.viewportX - 1
        : cursor.viewportX;
    final visible =
        cursor.visible &&
        cursor.viewportHasValue &&
        cursor.viewportY < _state.rows &&
        cursor.viewportX < _state.cols;
    if (x == cursor.viewportX &&
        shape == cursor.visualStyle &&
        visible == cursor.visible) {
      return cursor;
    }
    return cursor.copyWith(viewportX: x, visualStyle: shape, visible: visible);
  }

  // Read the same decoded cells as the rest of the frame. In particular, a
  // blank erased cell can have a background even with the default style.
  void _syncCursor(RgbColor? color) {
    final cursor = _state.cursor;
    if (!cursor.visible) {
      _state.cursorWide = false;
      _clearCursorGlyph();
      return;
    }
    final row = _paintRow(_rowAt(cursor.viewportY));
    final col = cursor.viewportX;
    _state.cursorWide = row.width(col) == .wide;
    final tint = _state.theme.cursor.color;
    _state.cursorColorArgb =
        color?.toArgb32 ??
        (tint == null
            ? _state.terminalForegroundArgb
            : _cursorColor(row, col, tint).toARGB32());
    refreshCursorGlyph();
  }

  Color _cursorColor(_DecodedRow row, int col, DynamicColor color) {
    final (fg, bg) = row.colorsAt(_state, col, row.background(col));
    return color.resolve(cellForeground: Color(fg), cellBackground: Color(bg));
  }
}

class RowDirtyTracker() {
  var _rows = Uint8List(0);
  var _anyDirty = false;

  bool get anyDirty => _anyDirty;

  /// Whether [row] is marked dirty. Out-of-range rows read as clean.
  bool isDirty(int row) => row >= 0 && row < _rows.length && _rows[row] != 0;

  void markAll() => markRange(0, _rows.length);

  /// Marks rows `[from, toExclusive)` dirty, clamped to the current row count.
  void markRange(int from, int toExclusive) {
    final start = from < 0 ? 0 : from;
    final end = toExclusive > _rows.length ? _rows.length : toExclusive;
    if (start >= end) return;
    _rows.fillRange(start, end, 1);
    _anyDirty = true;
  }

  /// Marks a single [row] dirty. Out-of-range rows are ignored.
  void markRow(int row) {
    if (row < 0 || row >= _rows.length) return;
    _rows[row] = 1;
    _anyDirty = true;
  }

  /// Resizes to track [rowCount] rows and clears all flags.
  void resize(int rowCount) {
    if (_rows.length != rowCount) _rows = Uint8List(rowCount);
    _clear();
  }

  void _clear() {
    if (!_anyDirty) return;
    _rows.fillRange(0, _rows.length, 0);
    _anyDirty = false;
  }
}
