import 'dart:ui';

import 'package:libghostty/libghostty.dart';

import 'kitty_image_cache.dart';
import 'paint_state.dart';

/// Paints the image rectangles resolved by the same snapshot as the text.
final class KittyPlacementCache({
  required final PaintState _state,
  required final KittyImageCache _images,
}) {
  Set<int> _liveImageIds = const {};
  List<KittyPlacementSnapshot> _snapshots = const [];
  _SnapshotKey? _key;
  Terminal? _terminal;
  TerminalScreen? _screen;
  var _belowBackgroundEnd = 0;
  var _belowTextEnd = 0;

  late final _paint = Paint()..filterQuality = .low;

  void paintLayer(Canvas canvas, ImageLayer layer) {
    final (start, end) = range(layer);
    paint(canvas, _snapshots, start: start, end: end);
  }

  /// Clips and draws a slice of a placement snapshot in z order.
  void paint(
    Canvas canvas,
    List<KittyPlacementSnapshot> snapshots, {
    int start = 0,
    int? end,
  }) {
    final limit = end ?? snapshots.length;
    if (start == limit) return;
    final width = _state.cols * _state.metrics.cellWidth;
    final height = _state.rows * _state.metrics.cellHeight;
    if (width <= 0 || height <= 0) return;

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, width, height));
    for (var i = start; i < limit; i++) {
      final snap = snapshots[i];
      final image = _images.imageForPaint(snap.imageId, snap.imageGeneration);
      if (image != null) {
        canvas.drawImageRect(image, snap.src, snap.dst, _paint);
      }
    }
    canvas.restore();
  }

  /// Placement snapshots ordered by signed z-index, then image ID.
  List<KittyPlacementSnapshot> get snapshots => _snapshots;

  /// Ranges of the z-sorted snapshot, without materializing three more lists.
  (int start, int end) range(ImageLayer layer) => switch (layer) {
    .belowBackground => (0, _belowBackgroundEnd),
    .belowText => (_belowBackgroundEnd, _belowTextEnd),
    .aboveText => (_belowTextEnd, _snapshots.length),
  };

  void sync(Terminal terminal, RenderState frame) {
    final generation = frame.imagePlacementsGeneration;
    final previous = _key;
    if (previous == null && generation == 0) return;
    // Ghostty resolves dimensions and offsets in the owner's pixel grid.
    // A mirror can have different cell metrics or device pixel density.
    // Native-size images can keep their placement generation on resize.
    final owner = terminal.geometry;
    final widthPx = owner.widthPx ~/ owner.cols;
    final heightPx = owner.heightPx ~/ owner.rows;
    final metrics = _state.metrics;
    final key = (
      frame: frame,
      generation: generation,
      cellWidth: metrics.cellWidth,
      cellHeight: metrics.cellHeight,
      scaleX: widthPx > 0
          ? metrics.cellWidth / widthPx
          : 1 / _state.devicePixelRatio,
      scaleY: heightPx > 0
          ? metrics.cellHeight / heightPx
          : 1 / _state.devicePixelRatio,
    );
    if (key == previous && identical(_terminal, terminal)) return;
    final screen = terminal.activeScreen;
    if (!identical(_terminal, terminal) || _screen != screen) {
      clear();
      _terminal = terminal;
      _screen = screen;
    }
    final graphics = KittyGraphics.of(terminal);
    if (graphics == null) {
      clear();
      return;
    }

    final nextSnapshots = <KittyPlacementSnapshot>[];
    final nextLiveImageIds = <int>{};
    var replacementPending = false;
    var belowBackground = 0;
    var belowText = 0;
    for (final placement in frame.kittyPlacements()) {
      final id = placement.imageId;
      final imageGeneration = placement.imageGeneration;
      if (!nextLiveImageIds.contains(id)) {
        final image = graphics.image(id);
        if (image == null || image.generation != imageGeneration) continue;
        nextLiveImageIds.add(id);
        final entry = _images.lookup(image, generation: imageGeneration);
        replacementPending |=
            entry is KittyImagePending ||
            (entry is KittyImageReady && entry.generation != imageGeneration);
      }
      switch (placement.layer) {
        case .belowBackground:
          belowBackground++;
        case .belowText:
          belowText++;
        case .aboveText:
          break;
      }
      nextSnapshots.add(
        KittyPlacementSnapshot(
          imageId: id,
          imageGeneration: imageGeneration,
          dst: Rect.fromLTWH(
            placement.viewportCol * key.cellWidth +
                placement.xOffset * key.scaleX,
            placement.viewportRow * key.cellHeight +
                placement.yOffset * key.scaleY,
            placement.pixelWidth * key.scaleX,
            placement.pixelHeight * key.scaleY,
          ),
          src: Rect.fromLTWH(
            placement.sourceX.toDouble(),
            placement.sourceY.toDouble(),
            placement.sourceWidth.toDouble(),
            placement.sourceHeight.toDouble(),
          ),
          z: placement.z,
        ),
      );
    }
    if (nextSnapshots.length > 1) nextSnapshots.sort(_compareZ);
    // Animated clients often replace every image before its decode completes.
    // Keep the last complete frame only while its placement geometry remains
    // compatible; changed geometry must wait for matching pixels instead.
    if (replacementPending && _hasCompatibleGeometry(nextSnapshots)) {
      // Even a single image can finish decoding and be replaced again
      // before the next paint, displacing the last displayed pixels.
      for (final snapshot in _snapshots) {
        _images.retainPresentedImage(
          snapshot.imageId,
          snapshot.imageGeneration,
        );
      }
      _images.evict(nextLiveImageIds..addAll(_liveImageIds));
      return;
    }

    _images.releasePresentedImages();
    _snapshots = nextSnapshots;
    _belowBackgroundEnd = belowBackground;
    _belowTextEnd = belowBackground + belowText;
    _liveImageIds = nextLiveImageIds;
    _images.evict(_liveImageIds);
    _key = key;
  }

  void clear() {
    _snapshots = const [];
    _images.releasePresentedImages();
    _liveImageIds = const {};
    _belowBackgroundEnd = _belowTextEnd = 0;
    _images.evict(_liveImageIds);
    _key = null;
    _terminal = null;
    _screen = null;
  }

  bool _hasCompatibleGeometry(List<KittyPlacementSnapshot> next) {
    if (_snapshots.isEmpty || _snapshots.length != next.length) return false;
    if (next.length == 1) {
      return next.single._geometry == _snapshots.single._geometry;
    }
    final remaining = <({Rect dst, Rect src, int z}), int>{};
    for (final replacement in next) {
      final geometry = replacement._geometry;
      remaining.update(geometry, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final previous in _snapshots) {
      final geometry = previous._geometry;
      final count = remaining[geometry];
      if (count == null) return false;
      if (count == 1) {
        remaining.remove(geometry);
      } else {
        remaining[geometry] = count - 1;
      }
    }
    return true;
  }

  static int _compareZ(KittyPlacementSnapshot a, KittyPlacementSnapshot b) {
    final z = a.z.compareTo(b.z);
    return z != 0 ? z : a.imageId.compareTo(b.imageId);
  }
}

/// Placement data copied from libghostty for use during paint.
///
/// The snapshot remains valid when subsequent terminal mutations invalidate
/// libghostty's borrowed placement handles.
final class const KittyPlacementSnapshot({
  required final int imageId,

  /// Image generation this geometry was resolved against.
  ///
  /// The painter only draws a decoded image with the same generation, keeping
  /// replacement geometry from being paired with stale pixels.
  final int imageGeneration = 0,

  /// Destination rectangle in the same logical-pixel space as cells.
  required final Rect dst,

  /// Source rectangle in the image's own pixel space.
  required final Rect src,

  /// Signed z-index from the Kitty graphics protocol.
  required final int z,
}) {
  ({Rect dst, Rect src, int z}) get _geometry => (dst: dst, src: src, z: z);
}

typedef _SnapshotKey = ({
  RenderState frame,
  int generation,
  double cellWidth,
  double cellHeight,
  double scaleX,
  double scaleY,
});
