import 'dart:math' show max, min;
import 'dart:typed_data';
import 'dart:ui';

import 'atlas_entry.dart';
import 'shaped_paragraph_cache.dart';

final _emptyInts = Int32List(0);
final _emptyFloats = Float32List(0);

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

/// Retains row slots and tracks incremental updates for numeric channels.
abstract class _RowSprites() {
  var _slots = _AtlasBatch.empty;
  var _rowCounts = _emptyInts;
  var _rowCount = 0;
  var _stride = 0;
  var _slotStride = 0;
  var _rowStart = 0;
  var _rowCapacity = 0;
  var _shrinkFrom = 0;
  var _activeSlots = 0;
  var _currentRow = -1;
  var _writeOffset = 0;
  var _firstDirtyRow = 0;
  var _packedStarts = _emptyInts;
  var _storage = _AtlasBatch.empty;
  var _batch = _AtlasBatch.empty;

  /// Total number of active slots across all rows.
  int get count => _activeSlots;

  /// Whether any row has an active slot.
  bool get hasSprites => _activeSlots > 0;

  /// Begins rewriting row [row]'s slots. Call only for dirty rows.
  void beginRow(int row) {
    _currentRow = row;
    _rowStart = row * _slotStride;
    _rowCapacity = _rowStart + _slotStride <= _slots.length ? _slotStride : 0;
    _writeOffset = 0;
  }

  void configure(int rowCount, int stride) {
    _rowCount = rowCount;
    _stride = stride;
    final totalSlots = rowCount * stride;
    // A resize invalidates every row. Repartition a retained full grid
    // immediately, even when the previous frame used narrower rows.
    if (_slots.length > totalSlots * 4) {
      _slots = _AtlasBatch.empty;
      _slotStride = 0;
    } else if (_slots.length >= totalSlots) {
      _slotStride = stride;
    } else {
      _slotStride = min(_slotStride, stride);
    }
    if (_rowCounts.length < rowCount || _rowCounts.length > rowCount * 4) {
      _rowCounts = Int32List(rowCount);
      _packedStarts = Int32List(rowCount);
    } else {
      _rowCounts.fillRange(0, rowCount, 0);
    }
    _packedStarts.fillRange(0, rowCount, -1);
    _activeSlots = 0;
    _shrinkFrom = 0;
    _currentRow = -1;
    _writeOffset = 0;
    _firstDirtyRow = 0;
    if (_storage.length > totalSlots * 4) _storage = _AtlasBatch.empty;
    _batch = _AtlasBatch.empty;
  }

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _append(
    double left,
    double top,
    double right,
    double bottom,
    int argb,
    double x,
    double y,
    double scale,
  ) {
    assert(_currentRow >= 0, 'add() called outside beginRow/endRow');
    assert(_writeOffset < _stride, 'row $_currentRow exceeded stride $_stride');
    if (_writeOffset == _rowCapacity) _growSlots();
    final slot = _rowStart + _writeOffset++;
    final offset = slot * 4;
    final rects = _slots.rects;
    rects[offset] = left;
    rects[offset + 1] = top;
    rects[offset + 2] = right;
    rects[offset + 3] = bottom;
    final transforms = _slots.transforms;
    transforms[offset] = scale;
    // The rotation component stays zero.
    transforms[offset + 2] = x;
    transforms[offset + 3] = y;
    _slots.colors[slot] = argb;
  }

  // A single underline or wide glyph should not reserve a full screen of
  // slots. Grow only when this channel reaches a new row or a wider run.
  void _growSlots() {
    final oldStride = _slotStride;
    final oldRows = _allocatedRows;
    final stride = _writeOffset < oldStride
        ? oldStride
        : min(_stride, max(4, oldStride * 2));
    // Multiple full-width rows are the dense path: reserve the grid once,
    // rather than copying a screenful through successively larger buffers.
    final rows = _currentRow < oldRows
        ? oldRows
        : stride == _stride && oldRows != 0
        ? _rowCount
        : min(_rowCount, max(_currentRow + 1, oldRows * 2));
    _resizeSlots(rows, stride);
    _rowCapacity = stride;
    _rowStart = _currentRow * stride;
  }

  int get _allocatedRows =>
      _slotStride == 0 ? 0 : min(_rowCount, _slots.length ~/ _slotStride);

  void _resizeSlots(int rows, int stride) {
    final slots = rows == 0 ? _AtlasBatch.empty : _AtlasBatch(rows * stride);
    final retained = min(rows, _allocatedRows);
    if (stride == _slotStride) {
      slots.copyFrom(_slots, 0, 0, retained * stride);
    } else {
      for (var row = 0; row < retained; row++) {
        final length = row == _currentRow ? _writeOffset : _rowCounts[row];
        if (length != 0) {
          slots.copyFrom(_slots, row * _slotStride, row * stride, length);
        }
      }
    }
    _slots = slots;
    _slotStride = stride;
  }

  void _trimSlots() {
    var rows = 0;
    var stride = 0;
    for (var row = 0; row < _rowCount; row++) {
      final length = _rowCounts[row];
      if (length > 0) {
        rows = row + 1;
        stride = max(stride, length);
      }
    }
    if (rows * stride * 4 < _slots.length) _resizeSlots(rows, stride);
    if (count == 0) _storage = _AtlasBatch.empty;
  }

  /// Finishes the current row.
  void endRow() {
    assert(_currentRow >= 0, 'endRow() without beginRow()');
    final oldCount = _rowCounts[_currentRow];
    final newCount = _writeOffset;
    // Rewriting an empty row cannot change a packed channel.
    if (oldCount != 0 || newCount != 0) {
      _packedStarts[_currentRow] = -1;
      if (_currentRow < _firstDirtyRow) _firstDirtyRow = _currentRow;
    }
    _activeSlots += newCount - oldCount;
    _rowCounts[_currentRow] = newCount;
    _currentRow = -1;
  }

  void seal() {
    // Reclaim a large working grid after the next seal confirms a sustained
    // drop. A single clear and redraw should not have to regrow the grid.
    if (_shrinkFrom != 0) {
      if (count * 4 < _shrinkFrom) _trimSlots();
      _shrinkFrom = 0;
    }
    if (_firstDirtyRow == _rowCount) return;
    if (_batch.length > count * 4 && _slots.length > _stride * 4) {
      _shrinkFrom = _batch.length;
    }
    final capacity = _rowCount * _stride;
    // A full grid is already contiguous in draw order.
    if (count == capacity) {
      if (_batch.length != count) _batch = _slots.slice(0, count);
      for (var row = _firstDirtyRow; row < _rowCount; row++) {
        _packedStarts[row] = row * _stride;
      }
      _firstDirtyRow = _rowCount;
      return;
    }

    final wasFull = _batch.length == capacity;
    final newStorage =
        _storage.length < count || (count > 0 && _storage.length > count * 4);
    if (newStorage) _storage = _AtlasBatch(count + count ~/ 8);
    if (newStorage || _batch.length != count) _batch = _storage.slice(0, count);

    // An invalidated offset (-1) forces a copy even when the row did
    // not move. Clean rows only move when an earlier row changed length.
    // While full, even clean rows may have changed since the last pack.
    final repack = newStorage || wasFull;
    final start = repack ? 0 : _firstDirtyRow;
    var dst = start == 0 ? 0 : _packedStarts[start - 1] + _rowCounts[start - 1];
    for (var row = start; row < _rowCount; row++) {
      final count = _rowCounts[row];
      if (count > 0 && (repack || _packedStarts[row] != dst)) {
        _batch.copyFrom(_slots, row * _slotStride, dst, count);
      }
      _packedStarts[row] = dst;
      dst += count;
    }
    assert(dst == _activeSlots, 'Packed size must match the active row slots');
    _firstDirtyRow = _rowCount;
  }

  void dispose() => configure(0, 0);
}

/// Stores sprites by row for [Canvas.drawRawAtlas].
///
/// Each row has space for `stride` sprites. Use [beginRow], [add], and
/// [endRow] to replace a changed row. Unchanged rows keep their sprites.
///
/// [seal] submits full grids directly. Sparse grids need packing because
/// even zero-scale sprites can leave artifacts in Skia.
final class AtlasSprites() extends _RowSprites with _PictureBands {
  static const _minimumGlyphs = 2048;
  Image? _image;
  List<List<_DirectRun>?> _direct = const [];
  var _directCount = 0;
  late final _untintedPaint = Paint();

  @override
  void beginRow(int row) {
    super.beginRow(row);
    _invalidateBand(row);
    _clearDirectRow(row);
  }

  void _clearDirectRow(int row) {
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
      _batch.paint(canvas, image, paint, tinted);
      return;
    }
    var start = 0;
    for (var row = 0; row < _direct.length; row++) {
      final runs = _direct[row];
      if (runs == null) continue;
      for (final run in runs) {
        final end = _packedStarts[row] + run.before;
        _batch.slice(start, end).paint(canvas, image, paint, tinted);
        run.paint(canvas, inverseDpr, _untintedPaint);
        start = end;
      }
    }
    _batch.slice(start, count).paint(canvas, image, paint, tinted);
  }

  void _paintCached(
    Canvas canvas,
    Image? image,
    double inverseDpr,
    Paint textPaint,
  ) {
    // Direct glyphs must stay interleaved with the atlas draws.
    if (!_useBands(
      image != null && _directCount == 0 && count >= _minimumGlyphs,
    )) {
      _image = null;
      paint(canvas, image, inverseDpr, textPaint);
      return;
    }
    if (!identical(image, _image)) {
      _clearBands();
      _image = image;
    }
    _paintBands(canvas, (target, first, last) {
      final start = _packedStarts[first];
      final end = last == _rowCount ? count : _packedStarts[last];
      if (start != end) {
        _batch.slice(start, end).paint(target, image, textPaint, true);
      }
    });
  }

  Int32List get sealedColors => _batch.colors;
  Float32List get sealedRects => _batch.rects;
  Float32List get sealedTransforms => _batch.transforms;

  /// Appends a sprite to the current row (must be inside [beginRow]/[endRow]).
  void add(
    double x,
    double y,
    AtlasEntry entry,
    double inverseDpr, [
    int argb = 0,
  ]) {
    _append(
      entry.srcLeft,
      entry.srcTop,
      entry.srcRight,
      entry.srcBottom,
      argb,
      x,
      y,
      inverseDpr,
    );
  }

  /// Reconfigures the buffer for a grid of [rowCount] rows with [stride]
  /// slots per row.
  ///
  /// Shrinks only when capacity exceeds four times the requested size.
  /// This avoids repeated allocations while dragging a window edge.
  @override
  void configure(int rowCount, int stride) {
    _configureBands(rowCount);
    _image = null;
    for (var row = 0; row < _direct.length; row++) {
      _clearDirectRow(row);
    }
    _direct = const [];
    super.configure(rowCount, stride);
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

/// Typed views into the same contiguous drawRawAtlas submission.
final class _AtlasBatch._(
  final Float32List transforms,
  final Float32List rects,
  final Int32List colors,
) {
  static final empty = _AtlasBatch._(_emptyFloats, _emptyFloats, _emptyInts);
  new(int count)
    : this._(Float32List(count * 4), Float32List(count * 4), Int32List(count));

  int get length => colors.length;

  void copyFrom(_AtlasBatch source, int src, int dst, int count) {
    final end = (dst + count) * 4;
    transforms.setRange(dst * 4, end, source.transforms, src * 4);
    rects.setRange(dst * 4, end, source.rects, src * 4);
    colors.setRange(dst, dst + count, source.colors, src);
  }

  _AtlasBatch slice(int start, int end) {
    if (start == end) return empty;
    if (start == 0 && end == length) return this;
    return _AtlasBatch._(
      Float32List.sublistView(transforms, start * 4, end * 4),
      Float32List.sublistView(rects, start * 4, end * 4),
      Int32List.sublistView(colors, start, end),
    );
  }

  void paint(Canvas canvas, Image? image, Paint paint, bool tinted) {
    if (image == null || length == 0) return;
    canvas.drawRawAtlas(
      image,
      transforms,
      rects,
      tinted ? colors : null,
      tinted ? BlendMode.modulate : BlendMode.src,
      null,
      paint,
    );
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

    if (argb != 0xFFFFFFFF) {
      final clip = bounds.intersect(canvas.getLocalClipBounds());
      if (clip.isEmpty) return;
      canvas.saveLayer(clip, tint!);
    }
    for (final item in items) {
      item.glyph.paint(canvas, item.x, item.y, inverseDpr, tint: untintedPaint);
    }
    if (argb != 0xFFFFFFFF) canvas.restore();
  }
}

/// Each rectangle samples a portion of one solid white texel. Its atlas
/// transform sets the scale and position. The tint supplies the color.
final class RectSprites() extends _RowSprites {
  Image? _white;

  void add(double left, double top, double right, double bottom, int argb) {
    if (right <= left || bottom <= top) return;
    final width = right - left;
    final height = bottom - top;
    final scale = max(width, height);
    _append(0, 0, width / scale, height / scale, argb, left, top, scale);
  }

  void paint(Canvas canvas, Paint paint) {
    if (!hasSprites) return;
    if (_white == null) {
      final recorder = PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xffffffff), BlendMode.src);
      final picture = recorder.endRecording();
      try {
        _white = picture.toImageSync(1, 1);
      } finally {
        picture.dispose();
      }
    }
    _batch.paint(canvas, _white, paint, true);
  }

  @override
  void configure(int rowCount, int stride) {
    super.configure(rowCount, stride);
    if (rowCount == 0) {
      _white?.dispose();
      _white = null;
    }
  }
}

/// Retained paint channels. Only dirty rows are rewritten.
final class SpriteBuffer() {
  final _textPaint = Paint();
  final regular = AtlasSprites();
  final wide = AtlasSprites();
  final sprite = AtlasSprites();
  final emoji = AtlasSprites();
  final underline = AtlasSprites();
  final background = RectSprites();
  final decoration = RectSprites();
  final shaped = ShapedRunBuffer();
  late final _atlasChannels = [regular, wide, sprite, emoji, underline];

  void paintText(Canvas canvas, Image? image, double inverseDpr) {
    regular._paintCached(canvas, image, inverseDpr, _textPaint);
    wide._paintCached(canvas, image, inverseDpr, _textPaint);
    shaped.paint(canvas);
  }

  void paintSprites(Canvas canvas, Image? image, double inverseDpr) {
    sprite._paintCached(canvas, image, inverseDpr, _textPaint);
  }

  void configure(int rows, int cols) {
    for (final channel in _atlasChannels) {
      channel.configure(rows, cols);
    }
    background.configure(rows, cols);
    // A cell can have both strikethrough and overline.
    decoration.configure(rows, 2 * cols + 1);
    shaped.configure(rows);
  }

  void dispose() => configure(0, 0);

  void beginRow(int row) {
    for (final channel in _atlasChannels) {
      channel.beginRow(row);
    }
    background.beginRow(row);
    decoration.beginRow(row);
    shaped.beginRow(row);
  }

  void endRow() {
    for (final channel in _atlasChannels) {
      channel.endRow();
    }
    background.endRow();
    decoration.endRow();
    shaped.endRow();
  }

  void seal() {
    for (final channel in _atlasChannels) {
      channel.seal();
    }
    shaped.seal();
    background.seal();
    decoration.seal();
  }
}
