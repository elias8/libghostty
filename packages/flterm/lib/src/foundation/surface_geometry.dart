import 'package:meta/meta.dart';

/// A validated, immutable measurement of the terminal surface.
///
/// Logical values describe the Flutter view. Physical values describe the
/// surface supplied to the terminal engine and the mouse encoder. Construction
/// rejects non-finite, empty, or protocol-unrepresentable measurements; callers
/// can therefore commit every non-null instance without repeating validation.
@immutable
@internal
final class const SurfaceGeometry._({
  required final int cols,
  required final int rows,
  required final double cellWidth,
  required final double cellHeight,
  required final double paddingLeft,
  required final double paddingRight,
  required final double paddingTop,
  required final double paddingBottom,
  required final double devicePixelRatio,
  required final int cellWidthPx,
  required final int cellHeightPx,
  required final int paddingLeftPx,
  required final int paddingRightPx,
  required final int paddingTopPx,
  required final int paddingBottomPx,
  required final int screenWidth,
  required final int screenHeight,
}) {
  /// Maximum grid dimension representable by the native terminal geometry.
  static const _maxGridDimension = 0xffff;

  /// Maximum physical dimension representable by mouse-coordinate encoding.
  static const _maxMouseDimension = 0xffffffff;

  @override
  int get hashCode => Object.hash(
    cols,
    rows,
    cellWidth,
    cellHeight,
    paddingLeft,
    paddingRight,
    paddingTop,
    paddingBottom,
    devicePixelRatio,
  );

  @override
  bool operator ==(Object other) {
    return other is SurfaceGeometry &&
        other.cols == cols &&
        other.rows == rows &&
        other.cellWidth == cellWidth &&
        other.cellHeight == cellHeight &&
        other.paddingLeft == paddingLeft &&
        other.paddingRight == paddingRight &&
        other.paddingTop == paddingTop &&
        other.paddingBottom == paddingBottom &&
        other.devicePixelRatio == devicePixelRatio;
  }

  /// Creates validated geometry from [measurement].
  ///
  /// Returns `null` when a logical value is invalid, a cell rounds to zero
  /// physical pixels, or a derived physical value exceeds its C ABI field.
  static SurfaceGeometry? tryFrom(SurfaceMeasurement measurement) {
    if (measurement.cols <= 0 ||
        measurement.cols > _maxGridDimension ||
        measurement.rows <= 0 ||
        measurement.rows > _maxGridDimension ||
        !_isPositive(measurement.cellWidth) ||
        !_isPositive(measurement.cellHeight) ||
        !_isNonNegative(measurement.paddingLeft) ||
        !_isNonNegative(measurement.paddingRight) ||
        !_isNonNegative(measurement.paddingTop) ||
        !_isNonNegative(measurement.paddingBottom) ||
        !_isPositive(measurement.devicePixelRatio)) {
      return null;
    }

    final dpr = measurement.devicePixelRatio;
    final cellWidthPx = _physicalPixels(
      measurement.cellWidth,
      dpr,
      nonZero: true,
    );
    final cellHeightPx = _physicalPixels(
      measurement.cellHeight,
      dpr,
      nonZero: true,
    );
    final paddingLeftPx = _physicalPixels(measurement.paddingLeft, dpr);
    final paddingRightPx = _physicalPixels(measurement.paddingRight, dpr);
    final paddingTopPx = _physicalPixels(measurement.paddingTop, dpr);
    final paddingBottomPx = _physicalPixels(measurement.paddingBottom, dpr);
    if (cellWidthPx == null ||
        cellHeightPx == null ||
        paddingLeftPx == null ||
        paddingRightPx == null ||
        paddingTopPx == null ||
        paddingBottomPx == null) {
      return null;
    }

    final screenWidth =
        measurement.cols * cellWidthPx + paddingLeftPx + paddingRightPx;
    final screenHeight =
        measurement.rows * cellHeightPx + paddingTopPx + paddingBottomPx;
    if (screenWidth > _maxMouseDimension || screenHeight > _maxMouseDimension) {
      return null;
    }

    return SurfaceGeometry._(
      cols: measurement.cols,
      rows: measurement.rows,
      cellWidth: measurement.cellWidth,
      cellHeight: measurement.cellHeight,
      paddingLeft: measurement.paddingLeft,
      paddingRight: measurement.paddingRight,
      paddingTop: measurement.paddingTop,
      paddingBottom: measurement.paddingBottom,
      devicePixelRatio: measurement.devicePixelRatio,
      cellWidthPx: cellWidthPx,
      cellHeightPx: cellHeightPx,
      paddingLeftPx: paddingLeftPx,
      paddingRightPx: paddingRightPx,
      paddingTopPx: paddingTopPx,
      paddingBottomPx: paddingBottomPx,
      screenWidth: screenWidth,
      screenHeight: screenHeight,
    );
  }

  static bool _isNonNegative(double value) => value.isFinite && value >= 0;

  static bool _isPositive(double value) => value.isFinite && value > 0;

  static int? _physicalPixels(
    double logicalPixels,
    double devicePixelRatio, {
    bool nonZero = false,
  }) {
    final physicalPixels = logicalPixels * devicePixelRatio;
    if (!physicalPixels.isFinite || physicalPixels > _maxMouseDimension) {
      return null;
    }
    final pixels = physicalPixels.round();
    return nonZero && pixels == 0 ? null : pixels;
  }
}

/// A complete terminal surface measurement in logical pixels.
///
/// The renderer produces this value; the controller validates and commits it
/// before input and selection consume the resulting [SurfaceGeometry]. One
/// value contains the grid, cell metrics, surface padding, and device scale so
/// no consumer can observe a partially updated measurement.
@internal
@immutable
final class const SurfaceMeasurement({
  /// Number of measured terminal columns.
  required final int cols,

  /// Number of measured terminal rows.
  required final int rows,

  /// Logical width of one terminal cell.
  required final double cellWidth,

  /// Logical height of one terminal cell.
  required final double cellHeight,

  /// Logical padding before the grid's horizontal origin.
  required final double paddingLeft,

  /// Logical padding after the grid's horizontal extent.
  required final double paddingRight,

  /// Logical padding before the grid's vertical origin.
  required final double paddingTop,

  /// Logical padding after the grid's vertical extent.
  required final double paddingBottom,

  /// Number of physical pixels represented by one logical pixel.
  required final double devicePixelRatio,
}) {
  @override
  int get hashCode => Object.hash(
    cols,
    rows,
    cellWidth,
    cellHeight,
    paddingLeft,
    paddingRight,
    paddingTop,
    paddingBottom,
    devicePixelRatio,
  );

  @override
  bool operator ==(Object other) {
    return other is SurfaceMeasurement &&
        other.cols == cols &&
        other.rows == rows &&
        other.cellWidth == cellWidth &&
        other.cellHeight == cellHeight &&
        other.paddingLeft == paddingLeft &&
        other.paddingRight == paddingRight &&
        other.paddingTop == paddingTop &&
        other.paddingBottom == paddingBottom &&
        other.devicePixelRatio == devicePixelRatio;
  }
}
