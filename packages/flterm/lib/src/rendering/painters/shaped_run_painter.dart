import 'dart:ui';

import '../atlas/sprite_buffer.dart';

/// Paints paragraph-shaped text runs that need ligature shaping.
final class const ShapedRunPainter(final ShapedRunBuffer _runs) {
  void paint(Canvas canvas) => _runs.paint(canvas);
}
