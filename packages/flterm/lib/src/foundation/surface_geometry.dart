import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:libghostty/libghostty.dart' show MouseEncoderSize;
import 'package:meta/meta.dart';

/// Logical dimensions from layout, before validation and pixel rounding.
@immutable
final class const SurfaceMeasurement({
  required final int cols,
  required final int rows,
  required final double cellWidth,
  required final double cellHeight,
  required final EdgeInsets padding,
  required final double devicePixelRatio,
}) {
  @override
  int get hashCode =>
      Object.hash(cols, rows, cellWidth, cellHeight, padding, devicePixelRatio);

  @override
  bool operator ==(Object other) =>
      other is SurfaceMeasurement &&
      cols == other.cols &&
      rows == other.rows &&
      cellWidth == other.cellWidth &&
      cellHeight == other.cellHeight &&
      padding == other.padding &&
      devicePixelRatio == other.devicePixelRatio;
}

/// A logical grid and its physical mouse protocol dimensions.
@immutable
final class const SurfaceGeometry._(
  final SurfaceMeasurement logical,
  final MouseEncoderSize pixels,
) {
  int get cols => logical.cols;
  int get rows => logical.rows;
  double get cellWidth => logical.cellWidth;
  double get cellHeight => logical.cellHeight;
  double get devicePixelRatio => logical.devicePixelRatio;
  int get cellWidthPx => pixels.cellWidth;
  int get cellHeightPx => pixels.cellHeight;

  @override
  int get hashCode => logical.hashCode;

  @override
  bool operator ==(Object other) =>
      other is SurfaceGeometry && logical == other.logical;

  static SurfaceGeometry? tryFrom(SurfaceMeasurement m) {
    const limit = 0xffffffff;
    final scale = m.devicePixelRatio;
    if (m.cols <= 0 ||
        m.cols > 0xffff ||
        m.rows <= 0 ||
        m.rows > 0xffff ||
        !scale.isFinite ||
        scale <= 0) {
      return null;
    }

    int? physical(double value) {
      final px = value * scale;
      return value >= 0 && px <= limit ? px.round() : null;
    }

    final w = physical(m.cellWidth);
    final h = physical(m.cellHeight);
    final left = physical(m.padding.left);
    final right = physical(m.padding.right);
    final top = physical(m.padding.top);
    final bottom = physical(m.padding.bottom);
    if (w == null ||
        w == 0 ||
        h == null ||
        h == 0 ||
        left == null ||
        right == null ||
        top == null ||
        bottom == null) {
      return null;
    }

    final width = m.cols * w + left + right;
    final height = m.rows * h + top + bottom;
    if (width > limit || height > limit) return null;
    return SurfaceGeometry._(
      m,
      MouseEncoderSize(
        screenWidth: width,
        screenHeight: height,
        cellWidth: w,
        cellHeight: h,
        paddingLeft: left,
        paddingRight: right,
        paddingTop: top,
        paddingBottom: bottom,
      ),
    );
  }
}
