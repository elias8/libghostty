part of '../sprite_face.dart';

final class const BoxArc(final int corner) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    drawArc(canvas, ctx.stroke, ctx.path, corner, cell, ctx.thickness(cell));
  }
}
