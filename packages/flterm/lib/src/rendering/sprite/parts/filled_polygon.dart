part of '../sprite_face.dart';

final class const FilledPolygon(
  final List<(double, double)> vertices, {
  final double alpha = 1.0,
  final bool inverted = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final originalColor = ctx.fill.color;
    if (alpha < 1.0) ctx.fill.color = originalColor.withValues(alpha: alpha);

    final w = cell.width;
    final h = cell.height;
    final path = ctx.path;
    path.reset();

    var first = true;
    for (final (vx, vy) in vertices) {
      final px = (cell.left + vx * w).roundToDouble();
      final py = (cell.top + vy * h).roundToDouble();
      if (first) {
        path.moveTo(px, py);
        first = false;
      } else {
        path.lineTo(px, py);
      }
    }
    path.close();

    if (inverted) {
      path.addRect(cell);
      path.fillType = PathFillType.evenOdd;
    }
    canvas.drawPath(path, ctx.fill);
    path.fillType = PathFillType.nonZero;
    if (alpha < 1.0) ctx.fill.color = originalColor;
  }
}
