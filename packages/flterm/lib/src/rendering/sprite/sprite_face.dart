library;

import 'dart:math' as math;
import 'dart:ui';

part 'blocks.dart';
part 'box_drawing.dart';
part 'registry.dart';
part 'shapes.dart';
part 'symbols.dart';

final class SpriteFace() {
  static final _registry = _buildBuiltinSpriteRegistry();

  Iterable<int> get supportedCodepoints => _registry.keys;

  SpriteGlyph? glyphFor(int codepoint) => _registry[codepoint];

  bool hasCodepoint(int codepoint) => _registry.containsKey(codepoint);
}

sealed class const SpriteGlyph() {
  void paint(Canvas canvas, Rect cell, SpriteContext ctx);
}

void drawBox(Canvas c, Paint p, double l, double t, double r, double b) {
  c.drawRect(Rect.fromLTRB(l, t, r, b), p);
}

final class SpriteContext() {
  final path = Path();
  final fill = Paint()..color = const Color(0xFFFFFFFF);
  final stroke = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = .stroke;

  double heavyThickness(Rect cell) => thickness(cell) * 2;

  void reset() {
    resetForGlyph(
      fillColor: const Color(0xFFFFFFFF),
      strokeColor: const Color(0xFFFFFFFF),
    );
  }

  void resetForGlyph({
    required Color fillColor,
    required Color strokeColor,
    BlendMode fillBlendMode = BlendMode.srcOver,
    BlendMode strokeBlendMode = BlendMode.srcOver,
  }) {
    path
      ..reset()
      ..fillType = .nonZero;
    fill
      ..color = fillColor
      ..blendMode = fillBlendMode
      ..style = .fill
      ..isAntiAlias = true
      ..strokeWidth = 0.0
      ..strokeCap = .butt
      ..strokeJoin = .miter;
    stroke
      ..color = strokeColor
      ..blendMode = strokeBlendMode
      ..style = .stroke
      ..isAntiAlias = true
      ..strokeWidth = 0.0
      ..strokeCap = .butt
      ..strokeJoin = .miter;
  }

  double thickness(Rect cell) {
    return math.max(1.0, (cell.width / 8).roundToDouble());
  }

  Path polygon(
    Rect cell,
    List<(double, double)> vertices, {
    required bool snap,
  }) {
    path.reset();
    for (var i = 0; i < vertices.length; i++) {
      final (vx, vy) = vertices[i];
      final x = cell.left + vx * cell.width;
      final y = cell.top + vy * cell.height;
      if (i == 0) {
        path.moveTo(snap ? x.roundToDouble() : x, snap ? y.roundToDouble() : y);
      } else {
        path.lineTo(snap ? x.roundToDouble() : x, snap ? y.roundToDouble() : y);
      }
    }
    return path;
  }

  void paintParts(
    Canvas canvas,
    Rect cell,
    List<SpriteGlyph> parts, {
    bool knockout = false,
  }) {
    final fillColor = fill.color;
    final strokeColor = stroke.color;
    final fillMode = fill.blendMode;
    final strokeMode = stroke.blendMode;
    for (final part in parts) {
      resetForGlyph(
        fillColor: fillColor,
        strokeColor: strokeColor,
        fillBlendMode: knockout ? .clear : fillMode,
        strokeBlendMode: knockout ? .clear : strokeMode,
      );
      part.paint(canvas, cell, this);
    }
    if (knockout) {
      fill
        ..color = fillColor
        ..blendMode = fillMode;
      stroke
        ..color = strokeColor
        ..blendMode = strokeMode;
    }
  }
}
