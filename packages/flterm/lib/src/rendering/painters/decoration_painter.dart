import 'dart:ui';

import 'package:flutter/painting.dart';

import '../atlas/sprite_buffer.dart';

/// Paints strikethrough and overline rects via batched [Canvas.drawRawAtlas].
///
/// Drawn AFTER text so strikethrough is visibly crossing through glyphs.
/// Underlines are handled separately by [UnderlinePainter].
class DecorationPainter(final SpriteBuffer _sprites) {
  final _paint = Paint();

  void paint(Canvas canvas) {
    _sprites.decoration.paint(canvas, _paint);
  }
}
