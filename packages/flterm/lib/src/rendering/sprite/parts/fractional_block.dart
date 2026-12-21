part of '../sprite_face.dart';

final class const FractionalBlock(
  final double x0,
  final double y0,
  final double x1,
  final double y1, {
  final double alpha = 1.0,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final originalColor = ctx.fill.color;
    if (alpha < 1.0) {
      ctx.fill.color = originalColor.withValues(alpha: alpha);
    }
    final w = cell.width;
    final h = cell.height;
    drawBox(
      canvas,
      ctx.fill,
      cell.left + (w * x0).roundToDouble(),
      cell.top + (h * y0).roundToDouble(),
      cell.left + (w * x1).roundToDouble(),
      cell.top + (h * y1).roundToDouble(),
    );
    if (alpha < 1.0) {
      ctx.fill.color = originalColor;
    }
  }
}
