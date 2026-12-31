import 'dart:math';
import 'dart:ui';

import 'package:libghostty/libghostty.dart' show SgrUnderline;

import '../sprite/sprite_face.dart';
import 'atlas_budget.dart';
import 'atlas_config.dart';
import 'atlas_entry.dart';
import 'atlas_texture.dart';

part 'font_lanes.dart';
part 'geometry_lanes.dart';

abstract class AtlasLane({
  required final AtlasEntryLane entryLane,
  int initialSize = AtlasTexture.defaultInitialSize,
  int maxSize = AtlasTexture.defaultMaxSize,
  AtlasBudget? budget,
}) {
  final _texture = AtlasTexture(
    initialSize: initialSize,
    maxSize: maxSize,
    budget: budget,
  );
  final List<(_GlyphRaster, AtlasEntry)> _pending = [];

  bool get hasPending => _pending.isNotEmpty;

  Image? get image => _texture.image;

  Glyph _addRaster(_GlyphRaster raster, {bool admit = true}) {
    final gutter = raster.gutter;
    final slot = admit
        ? _texture.allocate(
            width: raster.extent.width + gutter * 2,
            height: raster.extent.height + gutter * 2,
            bearingX: raster.bearing.dx,
            bearingY: raster.bearing.dy,
            lane: entryLane,
          )
        : null;
    if (slot == null) return raster.record(entryLane);
    final entry = gutter == 0
        ? slot
        : AtlasEntry(
            srcLeft: slot.srcLeft + gutter,
            srcTop: slot.srcTop + gutter,
            srcRight: slot.srcRight - gutter,
            srcBottom: slot.srcBottom - gutter,
            bearingX: slot.bearingX,
            bearingY: slot.bearingY,
            lane: entryLane,
          );
    _pending.add((raster, entry));
    return entry;
  }

  void clear() {
    _clearPending();
    _texture.clear();
  }

  void _clearPending() {
    for (final (raster, _) in _pending) {
      raster.dispose();
    }
    _pending.clear();
  }

  late AtlasConfig config;
  late double pxCellWidth;
  late double pxCellHeight;

  void configure(AtlasConfig config) {
    this.config = config;
    // Metrics are integral in device pixels. Undo the logical-unit conversion
    // once; ceiling a value such as 11.000000000000002 would add a pixel.
    pxCellWidth = (config.metrics.cellWidth * config.devicePixelRatio)
        .roundToDouble();
    pxCellHeight = (config.metrics.cellHeight * config.devicePixelRatio)
        .roundToDouble();
  }

  void dispose() {
    _clearPending();
    _texture.dispose();
  }

  void ensureImage() {
    if (_pending.isEmpty) return;
    _texture.replaceImage((canvas) {
      for (final (raster, entry) in _pending) {
        canvas.save();
        canvas.translate(entry.srcLeft, entry.srcTop);
        canvas.clipRect(
          (Offset.zero & raster.extent).inflate(raster.gutter),
          doAntiAlias: false,
        );
        raster.paintSource(canvas);
        canvas.restore();
      }
    });
    _clearPending();
  }
}

abstract class _GlyphRaster(
  final Size extent, {
  final Offset bearing = Offset.zero,
  final double gutter = 0,
}) {
  void paintSource(Canvas canvas);

  void dispose() {}

  DirectGlyph record(AtlasEntryLane lane) {
    final recorder = PictureRecorder();
    try {
      final canvas = Canvas(recorder);
      canvas.clipRect(Offset.zero & extent, doAntiAlias: false);
      paintSource(canvas);
      return DirectGlyph(
        recorder.endRecording(),
        extent,
        lane,
        bearing.dx,
        bearing.dy,
      );
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
      dispose();
    }
  }
}

final class _ParagraphRaster(
  final Paragraph paragraph,
  super.extent, {
  super.bearing,
  required final Offset paragraphOffset,
  final double scaleX = 1,
  final double scaleY = 1,
}) extends _GlyphRaster {
  @override
  void paintSource(Canvas canvas) {
    // Both the atlas slot and direct picture already isolate and clip the ink.
    if (scaleX == 1 && scaleY == 1) {
      canvas.drawParagraph(paragraph, paragraphOffset);
      return;
    }
    canvas.translate(paragraphOffset.dx, paragraphOffset.dy);
    canvas.scale(scaleX, scaleY);
    canvas.drawParagraph(paragraph, Offset.zero);
  }

  @override
  void dispose() => paragraph.dispose();
}
