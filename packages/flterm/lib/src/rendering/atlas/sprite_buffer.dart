import 'dart:math' show max, min;
import 'dart:typed_data';
import 'dart:ui';

import 'atlas_entry.dart';
import 'shaped_paragraph_cache.dart';

/// Text laid out once per row and reused until the row changes.
final class ShapedRunBuffer() with _PictureBands {
  static const _minimumRuns = 64;
  static const _empty = <ShapedRun>[];
  List<List<ShapedRun>> _rows = const [];
  var _activeRuns = 0;
  var _currentRow = -1;

  @override
  int get _rowCount => _rows.length;

  int get count => _activeRuns;

  List<List<ShapedRun>> get rows => _rows;

  void add(ShapedRun run) {
    assert(_currentRow >= 0, 'add() called outside beginRow/endRow');
    final row = _rows[_currentRow];
    if (identical(row, _empty)) {
      _rows[_currentRow] = [run];
    } else {
      row.add(run);
    }
    _activeRuns++;
  }

  void beginRow(int row) {
    _currentRow = row;
    _activeRuns -= _clearRow(_rows[row]);
    _invalidateBand(row);
  }

  void configure(int rowCount) {
    for (final row in _rows) {
      _clearRow(row);
    }
    _configureBands(rowCount);
    _rows = rowCount == 0 ? const [] : List.filled(rowCount, _empty);
    _activeRuns = 0;
    _currentRow = -1;
  }

  void dispose() => configure(0);

  void endRow() {
    assert(_currentRow >= 0, 'endRow() without beginRow()');
    _currentRow = -1;
  }

  void seal() {
    assert(_currentRow < 0, 'seal() called before endRow()');
  }

  void paint(Canvas canvas) {
    if (_useBands(count >= _minimumRuns)) {
      _paintBands(canvas, _paintRows);
    } else if (count != 0) {
      _paintRows(canvas, 0, _rows.length);
    }
  }

  void _paintRows(Canvas canvas, int start, int end) {
    for (var i = start; i < end; i++) {
      for (final run in _rows[i]) {
        canvas.save();
        canvas.clipRect(run.clip, doAntiAlias: false);
        if (run.scale == 1) {
          canvas.drawParagraph(run.paragraph, run.offset);
        } else {
          canvas.translate(run.offset.dx, run.offset.dy);
          canvas.scale(run.scale);
          canvas.drawParagraph(run.paragraph, Offset.zero);
        }
        canvas.restore();
      }
    }
  }

  static int _clearRow(List<ShapedRun> row) {
    final count = row.length;
    if (count == 0) return 0;
    for (final run in row) {
      run.dispose();
    }
    row.clear();
    return count;
  }
}

/// Reuse recorded commands during sparse edits. Pictures retain the draw
/// data even when changing a row moves later rows in the packed buffer.
/// Each bit in the dirty mask covers one band of rows. Draw changed
/// bands directly and cache only the ones that stayed unchanged.
mixin _PictureBands {
  static const _maxBands = 4;
  var _bandHeight = 8;
  var _dirtyBands = 0;
  List<Picture?> _bands = const [];

  int get _rowCount;

  void _configureBands(int rows) {
    _clearBands();
    _dirtyBands = 0;
    _bandHeight = max(8, (rows + _maxBands - 1) ~/ _maxBands);
  }

  void _invalidateBand(int row) {
    final i = row ~/ _bandHeight;
    _dirtyBands |= 1 << i;
    if (_bands.isEmpty) return;
    _bands[i]?.dispose();
    _bands[i] = null;
  }

  void _clearBands() {
    for (final picture in _bands) {
      picture?.dispose();
    }
    _bands = const [];
  }

  bool _useBands(bool eligible) {
    if (eligible && _dirtyBands != (1 << _bandCount) - 1) return true;
    if (_bands.isNotEmpty) _clearBands();
    _dirtyBands = 0;
    return false;
  }

  int get _bandCount => (_rowCount + _bandHeight - 1) ~/ _bandHeight;

  void _paintBands(Canvas canvas, void Function(Canvas, int, int) draw) {
    if (_bands.isEmpty) _bands = List.filled(_bandCount, null);
    for (var i = 0; i < _bands.length; i++) {
      var picture = _bands[i];
      if (picture == null) {
        final start = i * _bandHeight;
        final end = min(start + _bandHeight, _rowCount);
        if (_dirtyBands & (1 << i) != 0) {
          draw(canvas, start, end);
          continue;
        }
        final recorder = PictureRecorder();
        try {
          draw(Canvas(recorder), start, end);
          picture = _bands[i] = recorder.endRecording();
        } finally {
          if (recorder.isRecording) recorder.endRecording().dispose();
        }
      }
      canvas.drawPicture(picture);
    }
    _dirtyBands = 0;
  }
}

/// Retains fixed row slots and tracks incremental updates for numeric channels.
abstract class _RowSprites() {
  var _rects = Float32List(0);
  var _colors = Int32List(0);
  var _rowCounts = Int32List(0);
  var _rowCount = 0;
  var _stride = 0;
  var _activeSlots = 0;
  var _currentRow = -1;
  var _writeOffset = 0;
  var _firstDirtyRow = 0;

  /// Total number of active slots across all rows.
  int get count => _activeSlots;

  /// Whether any row has an active slot.
  bool get hasSprites => _activeSlots > 0;

  /// Begins rewriting row [row]'s slots. Call only for dirty rows.
  void beginRow(int row) {
    _currentRow = row;
    _writeOffset = 0;
    if (row < _firstDirtyRow) _firstDirtyRow = row;
  }

  void configure(int rowCount, int stride) {
    _rowCount = rowCount;
    _stride = stride;
    final totalSlots = rowCount * stride;
    final need = totalSlots * 4;
    if (_rects.isNotEmpty &&
        (_rects.length < need || _rects.length > need * 4)) {
      _rects = Float32List(0);
      _colors = Int32List(0);
    }
    if (_rowCounts.length < rowCount || _rowCounts.length > rowCount * 4) {
      _rowCounts = Int32List(rowCount);
    } else {
      _rowCounts.fillRange(0, rowCount, 0);
    }
    _activeSlots = 0;
    _currentRow = -1;
    _writeOffset = 0;
    _firstDirtyRow = 0;
  }

  void _ensureStorage() {
    if (_rects.isNotEmpty) return;
    final slots = _rowCount * _stride;
    _rects = Float32List(slots * 4);
    _colors = Int32List(slots);
  }

  void dispose() {
    _rects = Float32List(0);
    _colors = Int32List(0);
    _rowCounts = Int32List(0);
    _activeSlots = 0;
    _rowCount = 0;
    _stride = 0;
    _currentRow = -1;
    _writeOffset = 0;
    _firstDirtyRow = 0;
  }

  /// Finishes the current row.
  void endRow() {
    assert(_currentRow >= 0, 'endRow() without beginRow()');
    final oldCount = _rowCounts[_currentRow];
    final newCount = _writeOffset;
    _activeSlots += newCount - oldCount;
    _rowCounts[_currentRow] = newCount;
    _currentRow = -1;
  }
}

/// Sprite data for [Canvas.drawRawAtlas] calls, organized as fixed per-row
/// slot ranges for incremental row-dirty rebuilds.
///
/// Each row owns a contiguous slice of `stride` slots in the flat buffer.
/// Dirty rows rewrite their slots via [beginRow]/[add]/[endRow]; clean
/// rows keep the sprites they had last frame with zero work. [seal]
/// packs each channel's active slots into a tight array so painters
/// submit exactly `count` sprites to [Canvas.drawRawAtlas] without
/// interleaved degenerate quads (Skia does not reliably cull scale-0
/// RSTransforms, so leaving them in the submission corrupts output).
///
/// Packing on [seal] is incremental: only rows from the first dirty
/// row onward are re-copied; rows before it keep their packed position
/// because their counts are unchanged.
class AtlasSprites() extends _RowSprites {
  List<List<_DirectRun>?> _direct = [];
  var _directCount = 0;
  late final _untintedPaint = Paint();

  @override
  void beginRow(int row) {
    super.beginRow(row);
    if (_direct.isEmpty) return;
    final runs = _direct[row];
    if (runs == null) return;
    for (final run in runs) {
      _directCount -= run.items.length;
      for (final item in run.items) {
        item.glyph.dispose();
      }
    }
    _direct[row] = null;
  }

  void addDirect(
    double x,
    double y,
    DirectGlyph glyph,
    double inverseDpr, [
    int argb = 0xFFFFFFFF,
  ]) {
    assert(_currentRow >= 0, 'addDirect() called outside beginRow/endRow');
    glyph.configureTint(glyph.lane == .emoji ? null : argb);
    if (_direct.isEmpty) _direct = List.filled(_rowCount, null);
    final bounds = glyph.boundsAt(x, y, inverseDpr);
    final runs = _direct[_currentRow] ??= <_DirectRun>[];
    final previous = runs.isEmpty ? null : runs.last;
    if (previous != null && previous.canAppend(glyph, _writeOffset, bounds)) {
      previous.append(glyph, x, y, bounds);
    } else {
      runs.add(_DirectRun(glyph, x, y, _writeOffset, bounds));
    }
    _directCount++;
  }

  void paint(
    Canvas canvas,
    Image? image,
    double inverseDpr,
    Paint paint, {
    bool tinted = true,
  }) {
    if (_directCount == 0) {
      _paintPacked(canvas, image, paint, tinted, 0, count);
      return;
    }
    var start = 0;
    for (var row = 0; row < _direct.length; row++) {
      final runs = _direct[row];
      if (runs == null) continue;
      for (final run in runs) {
        final end = _packedStarts[row] + run.before;
        _paintPacked(canvas, image, paint, tinted, start, end);
        run.paint(canvas, inverseDpr, _untintedPaint);
        start = end;
      }
    }
    _paintPacked(canvas, image, paint, tinted, start, count);
  }

  void _paintPacked(
    Canvas canvas,
    Image? image,
    Paint paint,
    bool tinted,
    int start,
    int end,
  ) {
    if (image == null || start == end) return;
    canvas.drawRawAtlas(
      image,
      Float32List.sublistView(_packedTransforms, start * 4, end * 4),
      Float32List.sublistView(_packedRects, start * 4, end * 4),
      tinted ? Int32List.sublistView(_packedColors, start, end) : null,
      tinted ? BlendMode.modulate : BlendMode.src,
      null,
      paint,
    );
  }

  void _disposeDirect() {
    for (final row in _direct) {
      if (row == null) continue;
      for (final run in row) {
        for (final item in run.items) {
          item.glyph.dispose();
        }
      }
    }
    _direct = [];
    _directCount = 0;
  }

  var _transforms = Float32List(0);
  var _packedTransforms = Float32List(0);
  var _packedRects = Float32List(0);
  var _packedColors = Int32List(0);
  var _packedStarts = Int32List(0);

  /// Per-sprite ARGB tints, packed to `count` entries after [seal].
  Int32List get sealedColors =>
      Int32List.sublistView(_packedColors, 0, _activeSlots);

  /// Per-sprite source rects (LTRB), packed to `count * 4` floats after [seal].
  Float32List get sealedRects =>
      Float32List.sublistView(_packedRects, 0, _activeSlots * 4);

  /// Per-sprite RST transforms, packed to `count * 4` floats after [seal].
  Float32List get sealedTransforms =>
      Float32List.sublistView(_packedTransforms, 0, _activeSlots * 4);

  /// Appends a sprite to the current row (must be inside [beginRow]/[endRow]).
  void add(
    double x,
    double y,
    AtlasEntry entry,
    double inverseDpr, [
    int argb = 0,
  ]) {
    assert(_currentRow >= 0, 'add() called outside beginRow/endRow');
    assert(_writeOffset < _stride, 'row $_currentRow exceeded stride $_stride');
    _ensureStorage();
    if (_transforms.length != _rects.length) {
      _transforms = Float32List(_rects.length);
    }
    final slot = _currentRow * _stride + _writeOffset;
    final offset4 = slot * 4;
    _transforms[offset4] = inverseDpr;
    _transforms[offset4 + 1] = 0.0;
    _transforms[offset4 + 2] = x;
    _transforms[offset4 + 3] = y;
    _rects[offset4] = entry.srcLeft;
    _rects[offset4 + 1] = entry.srcTop;
    _rects[offset4 + 2] = entry.srcRight;
    _rects[offset4 + 3] = entry.srcBottom;
    _colors[slot] = argb;
    _writeOffset++;
  }

  /// Reconfigures the buffer for a grid of [rowCount] rows with [stride]
  /// slots per row.
  ///
  /// Grows on demand; shrinks only when the current buffer is more than
  /// 4x the new requirement so routine resize drags don't churn
  /// allocations but a step down from (e.g.) 300x100 to 80x24 releases
  /// the excess.
  @override
  void configure(int rowCount, int stride) {
    _disposeDirect();
    super.configure(rowCount, stride);
    if (_transforms.length != _rects.length) {
      _transforms = Float32List(0);
    }
    final maximum = rowCount * stride;
    if (_packedColors.length > maximum * 4) {
      _packedTransforms = Float32List(0);
      _packedRects = Float32List(0);
      _packedColors = Int32List(0);
    }
    if (_packedStarts.length > (rowCount + 1) * 4) {
      _packedStarts = Int32List(0);
    }
  }

  /// Releases all buffers so their memory can be collected. The instance
  /// must not be used again after this call.
  @override
  void dispose() {
    _disposeDirect();
    super.dispose();
    _transforms = Float32List(0);
    _packedTransforms = Float32List(0);
    _packedRects = Float32List(0);
    _packedColors = Int32List(0);
    _packedStarts = Int32List(0);
  }

  /// Packs active slots into the contiguous arrays returned by
  /// [sealedTransforms] and friends.
  ///
  /// Incremental: rows before [_firstDirtyRow] already sit at the right
  /// packed offsets from the previous seal, so only rows from that
  /// point onward are re-copied. When the packed buffer has to grow,
  /// the prefix is no longer backed by valid data and we restart from
  /// row 0.
  void seal() {
    if (_firstDirtyRow >= _rowCount) return;

    final need = _activeSlots;
    var start = _firstDirtyRow;
    if (need > 0 &&
        (_packedTransforms.length < need * 4 ||
            _packedTransforms.length > need * 16)) {
      _packedTransforms = Float32List(need * 4);
      _packedRects = Float32List(need * 4);
      _packedColors = Int32List(need);
      start = 0;
    }
    if (_packedStarts.length < _rowCount + 1) {
      _packedStarts = Int32List(_rowCount + 1);
      start = 0;
    }

    var dst = _packedStarts[start];
    for (var row = start; row < _rowCount; row++) {
      _packedStarts[row] = dst;
      final rowCount = _rowCounts[row];
      if (rowCount > 0) {
        final srcBase = row * _stride;
        _packedTransforms.setRange(
          dst * 4,
          (dst + rowCount) * 4,
          _transforms,
          srcBase * 4,
        );
        _packedRects.setRange(
          dst * 4,
          (dst + rowCount) * 4,
          _rects,
          srcBase * 4,
        );
        _packedColors.setRange(dst, dst + rowCount, _colors, srcBase);
      }
      dst += rowCount;
    }
    _packedStarts[_rowCount] = dst;
    _firstDirtyRow = _rowCount;
  }
}

final class _DirectRun(
  DirectGlyph glyph,
  double x,
  double y,
  final int before,
  var Rect bounds,
) {
  final int argb = glyph.tintArgb;
  final List<({DirectGlyph glyph, double x, double y})> items = [
    (glyph: glyph, x: x, y: y),
  ];
  Paint? tint;

  bool canAppend(DirectGlyph glyph, int nextBefore, Rect nextBounds) =>
      before == nextBefore &&
      (argb >>> 24) == 0xFF &&
      items.first.glyph.lane != .emoji &&
      glyph.lane != .emoji &&
      glyph.tintArgb == argb &&
      !bounds.overlaps(nextBounds);

  void append(DirectGlyph glyph, double x, double y, Rect nextBounds) {
    if (argb != 0xFFFFFFFF) {
      tint ??= Paint()
        ..colorFilter = ColorFilter.mode(Color(argb), BlendMode.modulate);
    }
    items.add((glyph: glyph, x: x, y: y));
    bounds = bounds.expandToInclude(nextBounds);
  }

  void paint(Canvas canvas, double inverseDpr, Paint untintedPaint) {
    if (items.length == 1) {
      final item = items.single;
      item.glyph.paint(canvas, item.x, item.y, inverseDpr);
      return;
    }

    if (argb == 0xFFFFFFFF) {
      for (final item in items) {
        item.glyph.paint(
          canvas,
          item.x,
          item.y,
          inverseDpr,
          tint: untintedPaint,
        );
      }
      return;
    }

    final clip = bounds.intersect(canvas.getLocalClipBounds());
    if (clip.isEmpty) return;
    canvas.saveLayer(clip, tint!);
    for (final item in items) {
      item.glyph.paint(canvas, item.x, item.y, inverseDpr, tint: untintedPaint);
    }
    canvas.restore();
  }
}

/// Rect and color data for [Canvas.drawVertices] calls, organized as
/// fixed per-row slot ranges.
///
/// Stores LTRB rects during the sprite build phase. [buildVertices]
/// expands active rects into a tight indexed triangle-quad buffer for
/// a single [Canvas.drawVertices] call. Used for cell backgrounds and
/// text decorations (underlines, strikethroughs, overlines).
///
/// Expansion on [buildVertices] is incremental: rows before the first
/// dirty row keep their vertex data from the previous call. A fresh
/// [Vertices] is constructed only when rect contents actually changed.
class RectSprites() extends _RowSprites {
  static const _maxRectsPerBatch = 0x10000 ~/ 4;

  var _positions = Float32List(0);
  var _vertexColors = Int32List(0);
  var _vertexStarts = Int32List(0);
  List<Vertices> _cachedVertices = const [];

  /// The vertex batches produced by the most recent [buildVertices] call.
  List<Vertices> get cachedVertices => _cachedVertices;

  /// Appends a colored rect to the current row.
  void add(double left, double top, double right, double bottom, int argb) {
    assert(_currentRow >= 0, 'add() called outside beginRow/endRow');
    assert(_writeOffset < _stride, 'row $_currentRow exceeded stride $_stride');
    _ensureStorage();
    final slot = _currentRow * _stride + _writeOffset;
    final offset4 = slot * 4;
    _rects[offset4] = left;
    _rects[offset4 + 1] = top;
    _rects[offset4 + 2] = right;
    _rects[offset4 + 3] = bottom;
    _colors[slot] = argb;
    _writeOffset++;
  }

  /// Walks per-row active rects and expands them into a tight indexed
  /// triangle-quad buffer for [Canvas.drawVertices].
  ///
  /// Returns an empty list when no row has any active rect. Returns the cached
  /// batches unchanged when no row has been dirtied since the last call.
  /// Each batch stays within the 16-bit index range accepted by [Vertices].
  List<Vertices> buildVertices(Uint16List indices) {
    if (_firstDirtyRow >= _rowCount) return _cachedVertices;

    final posLen = _activeSlots * 8;
    final colLen = _activeSlots * 4;
    var start = _firstDirtyRow;
    if (_activeSlots > 0 &&
        (_positions.length < posLen || _positions.length > posLen * 4)) {
      _positions = Float32List(posLen);
      _vertexColors = Int32List(colLen);
      start = 0;
    }
    if (_vertexStarts.length < _rowCount + 1) {
      _vertexStarts = Int32List(_rowCount + 1);
      start = 0;
    }

    var dst = _vertexStarts[start];
    for (var row = start; row < _rowCount; row++) {
      _vertexStarts[row] = dst;
      final rowCount = _rowCounts[row];
      final srcBase = row * _stride;
      for (var i = 0; i < rowCount; i++) {
        final srcOffset = (srcBase + i) * 4;
        final left = _rects[srcOffset];
        final top = _rects[srcOffset + 1];
        final right = _rects[srcOffset + 2];
        final bottom = _rects[srcOffset + 3];
        final posOffset = dst * 8;
        _positions[posOffset] = left;
        _positions[posOffset + 1] = top;
        _positions[posOffset + 2] = right;
        _positions[posOffset + 3] = top;
        _positions[posOffset + 4] = right;
        _positions[posOffset + 5] = bottom;
        _positions[posOffset + 6] = left;
        _positions[posOffset + 7] = bottom;
        final argb = _colors[srcBase + i];
        final colOffset = dst * 4;
        _vertexColors[colOffset] = argb;
        _vertexColors[colOffset + 1] = argb;
        _vertexColors[colOffset + 2] = argb;
        _vertexColors[colOffset + 3] = argb;
        dst++;
      }
    }
    _vertexStarts[_rowCount] = dst;
    _firstDirtyRow = _rowCount;

    _disposeCachedVertices();
    if (_activeSlots == 0) return _cachedVertices;

    final batches = <Vertices>[];
    var firstRect = 0;
    while (firstRect < _activeSlots) {
      final remaining = _activeSlots - firstRect;
      final batchCount = remaining > _maxRectsPerBatch
          ? _maxRectsPerBatch
          : remaining;
      final endRect = firstRect + batchCount;
      batches.add(
        Vertices.raw(
          VertexMode.triangles,
          Float32List.sublistView(_positions, firstRect * 8, endRect * 8),
          colors: Int32List.sublistView(
            _vertexColors,
            firstRect * 4,
            endRect * 4,
          ),
          indices: Uint16List.sublistView(indices, 0, batchCount * 6),
        ),
      );
      firstRect = endRect;
    }
    return _cachedVertices = batches;
  }

  /// Reconfigures the buffer for [rowCount] rows with [stride] slots per row.
  ///
  /// Grows on demand; shrinks only when the current buffer is more than
  /// 4x the new requirement.
  @override
  void configure(int rowCount, int stride) {
    super.configure(rowCount, stride);
    final maximum = rowCount * stride;
    if (_positions.length > maximum * 8 * 4) {
      _positions = Float32List(0);
      _vertexColors = Int32List(0);
    }
    if (_vertexStarts.length > (rowCount + 1) * 4) {
      _vertexStarts = Int32List(0);
    }
    _disposeCachedVertices();
  }

  /// Releases all buffers and any cached [Vertices]. The instance must
  /// not be used again after this call.
  @override
  void dispose() {
    super.dispose();
    _positions = Float32List(0);
    _vertexColors = Int32List(0);
    _vertexStarts = Int32List(0);
    _disposeCachedVertices();
  }

  void _disposeCachedVertices() {
    for (final vertices in _cachedVertices) {
      vertices.dispose();
    }
    _cachedVertices = const [];
  }
}

/// Assembled sprite data for all terminal visual layers, organized as
/// fixed per-row slot ranges for incremental row-dirty rebuilds.
///
/// Written by the terminal frame builder during the update phase. Read by
/// painters during the paint phase. Dirty rows are rewritten via
/// [beginRow]/[endRow]; clean rows are left untouched across frames.
/// [seal] packs each channel's active slots into tight buffers (atlas
/// channels for [Canvas.drawRawAtlas], rect channels for
/// [Canvas.drawVertices]).
///
/// Contains sprite channels consumed by dedicated painters:
/// [regular] and [wide] for text, [sprite] for built-in glyph geometry,
/// [emoji] for full-color glyphs, [background] for cell color runs,
/// [underline] for underline decoration sprites, and [decoration] for
/// strikethroughs and overlines.
class SpriteBuffer() {
  /// Regular-width text glyphs.
  final regular = AtlasSprites();

  /// Wide (2-cell) text glyphs (CJK).
  final wide = AtlasSprites();

  /// Built-in sprite glyphs.
  final sprite = AtlasSprites();

  /// Full-color emoji glyphs.
  final emoji = AtlasSprites();

  /// Cell background color runs.
  final background = RectSprites();

  /// Underline decoration atlas sprites, tinted with underline color.
  final underline = AtlasSprites();

  /// Rect-based decorations (strikethroughs, overlines).
  final decoration = RectSprites();

  /// Paragraph-shaped text runs for ligatures.
  final shaped = ShapedRunBuffer();

  var _indices = Uint16List(0);

  /// Finalized background vertex data, available after [seal].
  List<Vertices> get backgroundVertices => background.cachedVertices;

  /// Finalized decoration vertex data, available after [seal].
  List<Vertices> get decorationVertices => decoration.cachedVertices;

  /// Begins rewriting row [row] across every channel.
  ///
  /// Call once per dirty row, followed by the emit calls and [endRow].
  /// Clean rows must not be bracketed: their slots stay untouched.
  void beginRow(int row) {
    regular.beginRow(row);
    wide.beginRow(row);
    sprite.beginRow(row);
    emoji.beginRow(row);
    background.beginRow(row);
    underline.beginRow(row);
    decoration.beginRow(row);
    shaped.beginRow(row);
  }

  /// Reconfigures all channels for a grid of [rows] rows and [cols]
  /// columns.
  ///
  /// Stride per channel is the per-row upper bound on sprite emits:
  /// `cols + 1` for text/background/underline channels (cells emit
  /// at most once plus one end-of-row flush), and `2 * cols + 1` for
  /// decorations (a cell can emit both strikethrough and overline).
  void configure(int rows, int cols) {
    final atlasStride = cols + 1;
    regular.configure(rows, atlasStride);
    wide.configure(rows, atlasStride);
    sprite.configure(rows, atlasStride);
    emoji.configure(rows, atlasStride);
    background.configure(rows, atlasStride);
    underline.configure(rows, atlasStride);
    decoration.configure(rows, 2 * cols + 1);
    shaped.configure(rows);
    final maxRects = rows * (2 * cols + 1);
    final maxBatch = maxRects > RectSprites._maxRectsPerBatch
        ? RectSprites._maxRectsPerBatch
        : maxRects;
    if (_indices.length > maxBatch * 6 * 4) {
      _indices = Uint16List(0);
    }
  }

  /// Releases buffers, sized arrays and cached [Vertices] for all
  /// channels. The buffer must not be used again after this call.
  void dispose() {
    regular.dispose();
    wide.dispose();
    sprite.dispose();
    emoji.dispose();
    background.dispose();
    underline.dispose();
    decoration.dispose();
    shaped.dispose();
    _indices = Uint16List(0);
  }

  /// Ends the row started by [beginRow] across every channel.
  void endRow() {
    regular.endRow();
    wide.endRow();
    sprite.endRow();
    emoji.endRow();
    background.endRow();
    underline.endRow();
    decoration.endRow();
    shaped.endRow();
  }

  /// Packs atlas channels and builds vertex data for rect channels.
  void seal() {
    regular.seal();
    wide.seal();
    sprite.seal();
    emoji.seal();
    underline.seal();
    shaped.seal();
    final maxRects = background.count > decoration.count
        ? background.count
        : decoration.count;
    if (maxRects > 0) _ensureIndices(maxRects);
    background.buildVertices(_indices);
    decoration.buildVertices(_indices);
  }

  void _ensureIndices(int rectCount) {
    final batchRectCount = rectCount > RectSprites._maxRectsPerBatch
        ? RectSprites._maxRectsPerBatch
        : rectCount;
    final needed = batchRectCount * 6;
    if (_indices.length >= needed) return;
    // Power-of-two growth amortizes churn when rect counts drift across
    // frames.
    var size = _indices.isEmpty ? 384 : _indices.length;
    while (size < needed) {
      size *= 2;
    }
    if (size > RectSprites._maxRectsPerBatch * 6) {
      size = RectSprites._maxRectsPerBatch * 6;
    }
    final indices = Uint16List(size);
    final quadCount = size ~/ 6;
    for (var i = 0; i < quadCount; i++) {
      final base = i * 4;
      final offset = i * 6;
      indices[offset] = base;
      indices[offset + 1] = base + 1;
      indices[offset + 2] = base + 2;
      indices[offset + 3] = base;
      indices[offset + 4] = base + 2;
      indices[offset + 5] = base + 3;
    }
    _indices = indices;
  }
}
