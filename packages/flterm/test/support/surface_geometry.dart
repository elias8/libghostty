import 'package:flterm/src/foundation/surface_geometry.dart';
import 'package:flutter/painting.dart' show EdgeInsets;

SurfaceGeometry testGeometry({
  int cols = 80,
  int rows = 24,
  double cellWidth = 8,
  double cellHeight = 16,
  double dpr = 1,
  EdgeInsets padding = .zero,
}) => SurfaceGeometry.tryFrom(
  SurfaceMeasurement(
    cols: cols,
    rows: rows,
    cellWidth: cellWidth,
    cellHeight: cellHeight,
    padding: padding,
    devicePixelRatio: dpr,
  ),
)!;
