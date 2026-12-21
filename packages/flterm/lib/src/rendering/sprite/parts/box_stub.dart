part of '../sprite_face.dart';

final class const BoxStub({
  required final bool top,
  required final bool right,
  final bool heavy = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = heavy ? ctx.heavyThickness(cell) : ctx.thickness(cell);
    final w = cell.width;
    final h = cell.height;
    final ox = cell.left;
    final oy = cell.top;
    final half = w / 2;

    final vLeft = ox + (w - thickness) / 2;
    final vRight = vLeft + thickness;
    drawBox(canvas, ctx.fill, vLeft, oy, vRight, oy + h);

    final barTop = top ? oy : oy + h - thickness;
    final barBottom = barTop + thickness;
    final barLeft = right ? ox + half : ox;
    final barRight = right ? ox + w : ox + half;
    drawBox(canvas, ctx.fill, barLeft, barTop, barRight, barBottom);
  }
}
