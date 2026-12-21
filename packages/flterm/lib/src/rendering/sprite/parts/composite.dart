part of '../sprite_face.dart';

final class const Composite(final List<SpriteGlyph> parts) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final fillColor = ctx.fill.color;
    final strokeColor = ctx.stroke.color;
    final fillBlendMode = ctx.fill.blendMode;
    final strokeBlendMode = ctx.stroke.blendMode;
    for (final part in parts) {
      ctx.resetForGlyph(
        fillColor: fillColor,
        strokeColor: strokeColor,
        fillBlendMode: fillBlendMode,
        strokeBlendMode: strokeBlendMode,
      );
      part.paint(canvas, cell, ctx);
    }
  }
}
