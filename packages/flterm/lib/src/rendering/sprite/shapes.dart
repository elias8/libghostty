part of 'sprite_face.dart';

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

final class const CirclePiece(
  final double x,
  final double y,
  final double w,
  final double h,
  final int corner,
) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final width = cell.width * w;
    final height = cell.height * h;
    final xp = cell.width * x;
    final yp = cell.height * y;
    final thickness = ctx.thickness(cell);
    final halfThickness = thickness * 0.5;
    const control = (math.sqrt2 - 1.0) * 4.0 / 3.0;
    final cw = control * width;
    final ch = control * height;
    final ox = cell.left;
    final oy = cell.top;
    final path = ctx.path;

    path.reset();
    if (corner < 0 || corner > 3) {
      throw ArgumentError.value(corner, 'corner');
    }
    final right = corner.isOdd;
    final side = right
        ? ox + width * 2 - halfThickness - xp
        : ox + halfThickness - xp;
    final controlX = (right ? ox + width + cw : ox + width - cw) - xp;
    final centerX = ox + width - xp;
    final centerY = oy + height - yp;
    if (corner < 2) {
      final top = oy + halfThickness - yp;
      path
        ..moveTo(centerX, top)
        ..cubicTo(controlX, top, side, oy + height - ch - yp, side, centerY);
    } else {
      final bottom = oy + height * 2 - halfThickness - yp;
      path
        ..moveTo(side, centerY)
        ..cubicTo(
          side,
          oy + height + ch - yp,
          controlX,
          bottom,
          centerX,
          bottom,
        );
    }

    ctx.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    canvas.drawPath(path, ctx.stroke);
  }
}

final class const FilledPolygon(
  final List<(double, double)> vertices, {
  final double alpha = 1.0,
  final bool inverted = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final originalColor = ctx.fill.color;
    if (alpha < 1.0) ctx.fill.color = originalColor.withValues(alpha: alpha);

    final path = ctx.polygon(cell, vertices, snap: true)..close();

    if (inverted) {
      path.addRect(cell);
      path.fillType = PathFillType.evenOdd;
    }
    canvas.drawPath(path, ctx.fill);
    path.fillType = PathFillType.nonZero;
    if (alpha < 1.0) ctx.fill.color = originalColor;
  }
}

final class const StrokedPolygon(
  final List<(double, double)> vertices, {
  final bool closed = true,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final path = ctx.polygon(cell, vertices, snap: false);
    if (closed) {
      path.close();
      ctx.stroke
        ..strokeWidth = thickness * 2
        ..strokeCap = StrokeCap.butt;
      canvas.save();
      canvas.clipPath(path);
      canvas.drawPath(path, ctx.stroke);
      canvas.restore();
      return;
    }

    ctx.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    canvas.drawPath(path, ctx.stroke);
  }
}

final class const Composite(final List<SpriteGlyph> parts) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    ctx.paintParts(canvas, cell, parts);
  }
}

final class const KnockoutComposite(final List<SpriteGlyph> cutouts)
    extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    canvas.saveLayer(cell, Paint());
    canvas.drawRect(cell, ctx.fill);
    ctx.paintParts(canvas, cell, cutouts, knockout: true);
    canvas.restore();
  }
}
