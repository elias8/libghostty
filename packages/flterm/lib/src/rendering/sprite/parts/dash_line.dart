part of '../sprite_face.dart';

final class const DashLine({
  required final bool horizontal,
  required final int count,
  final bool heavy = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = heavy ? ctx.heavyThickness(cell) : ctx.thickness(cell);
    final gap = math.max(4.0, ctx.thickness(cell));

    if (horizontal) {
      drawDashHorizontal(canvas, ctx.fill, count, thickness, gap, cell);
    } else {
      drawDashVertical(canvas, ctx.fill, count, thickness, gap, cell);
    }
  }
}
