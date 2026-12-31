import 'package:meta/meta.dart';

import '../generated/libghostty_enums.g.dart';

/// One drawable Kitty image rectangle in a render snapshot.
///
/// Position the rectangle at (`viewportCol`, `viewportRow`) in cells,
/// then add (`xOffset`, `yOffset`) in pixels. Scale the source rectangle
/// in image pixels to `pixelWidth` by `pixelHeight`. Coordinates can be
/// negative, and the rectangle can lie entirely in the overscan rows.
///
/// A virtual placement can produce multiple rectangles, one per captured
/// run of neighboring Unicode placeholders. Rectangles with the same
/// `imageId` and `imageGeneration` share their source pixels.
typedef RenderedKittyPlacement = ({
  int imageId,
  int imageGeneration,
  int placementId,
  RenderStateKittyPlacementKind kind,
  ImageLayer layer,
  int z,
  int xOffset,
  int yOffset,
  int viewportCol,
  int viewportRow,
  int gridCols,
  int gridRows,
  int pixelWidth,
  int pixelHeight,
  int sourceX,
  int sourceY,
  int sourceWidth,
  int sourceHeight,
});

/// Resolved rendering geometry for a Kitty graphics placement.
///
/// This combines rendered pixel size, grid extent, viewport-relative
/// position, and the source rectangle returned by libghostty. When
/// [viewportVisible] is false, the placement is fully off-screen or virtual,
/// and [viewportCol] and [viewportRow] are not meaningful.
@immutable
final class const KittyPlacementRenderInfo({
  /// Rendered width in pixels.
  required final int pixelWidth,

  /// Rendered height in pixels.
  required final int pixelHeight,

  /// Number of grid columns occupied by the placement.
  required final int gridCols,

  /// Number of grid rows occupied by the placement.
  required final int gridRows,

  /// Viewport-relative column of the placement's top-left corner.
  ///
  /// This may be negative for a partially visible placement.
  required final int viewportCol,

  /// Viewport-relative row of the placement's top-left corner.
  ///
  /// This may be negative for a partially visible placement.
  required final int viewportRow,

  /// Whether the placement is at least partially visible in the viewport.
  required final bool viewportVisible,

  /// Resolved source rectangle x origin in pixels, clamped to image bounds.
  required final int sourceX,

  /// Resolved source rectangle y origin in pixels, clamped to image bounds.
  required final int sourceY,

  /// Resolved source rectangle width in pixels.
  required final int sourceWidth,

  /// Resolved source rectangle height in pixels.
  required final int sourceHeight,
}) {
  /// Creates the value used when a placement has no visible render geometry.
  const new offscreen()
    : this(
        pixelWidth: 0,
        pixelHeight: 0,
        gridCols: 0,
        gridRows: 0,
        viewportCol: 0,
        viewportRow: 0,
        viewportVisible: false,
        sourceX: 0,
        sourceY: 0,
        sourceWidth: 0,
        sourceHeight: 0,
      );

  @override
  int get hashCode => Object.hash(
    pixelWidth,
    pixelHeight,
    gridCols,
    gridRows,
    viewportCol,
    viewportRow,
    viewportVisible,
    sourceX,
    sourceY,
    sourceWidth,
    sourceHeight,
  );

  @override
  bool operator ==(Object other) =>
      other is KittyPlacementRenderInfo &&
      other.pixelWidth == pixelWidth &&
      other.pixelHeight == pixelHeight &&
      other.gridCols == gridCols &&
      other.gridRows == gridRows &&
      other.viewportCol == viewportCol &&
      other.viewportRow == viewportRow &&
      other.viewportVisible == viewportVisible &&
      other.sourceX == sourceX &&
      other.sourceY == sourceY &&
      other.sourceWidth == sourceWidth &&
      other.sourceHeight == sourceHeight;
}

/// Snapshot of a single Kitty graphics placement.
///
/// The placement fields and [renderInfo] are copied while the native iterator
/// is positioned, so this value remains valid after iteration finishes. Image
/// pixel data is separate and must be resolved through the Kitty graphics
/// storage while its borrowed handle remains valid.
@immutable
final class const KittyPlacement({
  /// Image id this placement references.
  required final int imageId,

  /// Placement id assigned by the protocol, or zero when none was supplied.
  required final int placementId,

  /// Whether this is a virtual Unicode placeholder placement.
  ///
  /// Virtual placements do not participate in normal placement rendering.
  required final bool isVirtual,

  /// Pixel offset from the left edge of the anchor cell.
  required final int xOffset,

  /// Pixel offset from the top edge of the anchor cell.
  required final int yOffset,

  /// Requested source rectangle x origin in pixels.
  required final int sourceX,

  /// Requested source rectangle y origin in pixels.
  required final int sourceY,

  /// Requested source rectangle width in pixels, or zero for the full image.
  required final int sourceWidth,

  /// Requested source rectangle height in pixels, or zero for the full image.
  required final int sourceHeight,

  /// Requested number of grid columns, or zero to derive it from image size.
  required final int columns,

  /// Requested number of grid rows, or zero to derive it from image size.
  required final int rows,

  /// Z-index controlling compositing order.
  ///
  /// Negative values draw below text and non-negative values draw above text.
  required final int z,

  /// Resolved rendering geometry at the time of capture.
  required final KittyPlacementRenderInfo renderInfo,
}) {
  @override
  int get hashCode => Object.hash(
    imageId,
    placementId,
    isVirtual,
    xOffset,
    yOffset,
    sourceX,
    sourceY,
    sourceWidth,
    sourceHeight,
    columns,
    rows,
    z,
    renderInfo,
  );

  @override
  bool operator ==(Object other) =>
      other is KittyPlacement &&
      other.imageId == imageId &&
      other.placementId == placementId &&
      other.isVirtual == isVirtual &&
      other.xOffset == xOffset &&
      other.yOffset == yOffset &&
      other.sourceX == sourceX &&
      other.sourceY == sourceY &&
      other.sourceWidth == sourceWidth &&
      other.sourceHeight == sourceHeight &&
      other.columns == columns &&
      other.rows == rows &&
      other.z == z &&
      other.renderInfo == renderInfo;
}
