part of '../sprite_face.dart';

final class const Circle(
  final double cx,
  final double cy,
  final double radiusFraction, {
  required final bool filled,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final px = cell.left + cx * cell.width;
    final py = cell.top + cy * cell.height;
    final radius = radiusFraction * math.min(cell.width, cell.height);

    if (filled) {
      canvas.drawCircle(Offset(px, py), radius, ctx.fill);
    } else {
      final thickness = ctx.thickness(cell);
      ctx.stroke.strokeWidth = thickness;
      canvas.drawCircle(Offset(px, py), radius - thickness / 2, ctx.stroke);
    }
  }
}
