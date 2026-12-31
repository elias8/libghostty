part of 'sprite_face.dart';

final class const BoxLines({
  final int up = 0,
  final int right = 0,
  final int down = 0,
  final int left = 0,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final stroke = ctx.thickness(cell);
    final fill = ctx.fill..isAntiAlias = false;

    // Work in arm-local coordinates: along points across the junction,
    // across spans the stroke. Transpose the resulting rectangles for
    // horizontal arms instead of rotating the canvas or its pixel grid.
    void arm(
      int weight,
      int opposite,
      int low,
      int high, {
      required bool vertical,
      required bool fromStart,
    }) {
      if (weight < 1 || weight > 3) return;
      final along = vertical ? cell.height : cell.width;
      final across = vertical ? cell.width : cell.height;
      final light = (along - stroke) / 2;
      final heavy = (along - 2 * stroke) / 2;
      final far = light + stroke;
      final extent = _extent(
        low,
        high,
        opposite,
        weight,
        fromStart ? heavy + 2 * stroke : heavy,
        fromStart ? far + stroke : light - stroke,
        fromStart ? far : light,
        fromStart ? light : far,
      );

      void stripe(double first, double last, double tip) {
        final start = fromStart ? 0.0 : tip;
        final end = fromStart ? tip : along;
        if (vertical) {
          drawBox(
            canvas,
            fill,
            cell.left + first,
            cell.top + start,
            cell.left + last,
            cell.top + end,
          );
        } else {
          drawBox(
            canvas,
            fill,
            cell.left + start,
            cell.top + first,
            cell.left + end,
            cell.top + last,
          );
        }
      }

      if (weight == 3) {
        final edge = (across - stroke) / 2;
        final inset = fromStart ? light : far;
        stripe(edge - stroke, edge, low == 3 ? inset : extent);
        stripe(
          edge + stroke,
          (edge + stroke) + stroke,
          high == 3 ? inset : extent,
        );
      } else {
        final width = stroke * weight;
        final edge = (across - width) / 2;
        stripe(edge, edge + width, extent);
      }
    }

    arm(up, down, left, right, vertical: true, fromStart: true);
    arm(right, left, up, down, vertical: false, fromStart: false);
    arm(down, up, left, right, vertical: true, fromStart: false);
    arm(left, right, up, down, vertical: false, fromStart: true);
  }

  static double _extent(
    int perp1,
    int perp2,
    int parallel,
    int self,
    double heavy,
    double dbl,
    double light,
    double alt,
  ) {
    if (perp1 == 2 || perp2 == 2) return heavy;
    if (perp1 == perp2 && parallel != self) return perp1 == 0 ? light : alt;
    return (perp1 == 3 || perp2 == 3) ? dbl : light;
  }
}

final class const BoxArc(final int corner) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final x = cell.left + cell.width / 2;
    final y = cell.top + cell.height / 2;
    final radius = math.min(cell.width, cell.height) / 2;
    final right = corner.isOdd;
    final bottom = corner >= 2;
    final rx = right ? radius : -radius;
    final ry = bottom ? radius : -radius;
    final path = ctx.path
      ..reset()
      ..moveTo(x, bottom ? cell.bottom : cell.top)
      ..lineTo(x, y + ry)
      ..cubicTo(x, y + 0.25 * ry, x + 0.25 * rx, y, x + rx, y)
      ..lineTo(right ? cell.right : cell.left, y);
    ctx.stroke
      ..strokeWidth = ctx.thickness(cell)
      ..strokeCap = .butt;
    canvas.drawPath(path, ctx.stroke);
  }
}

final class const BoxSpur({
  required final BoxSpurY y,
  required final BoxSpurSide side,
  required final BoxSpurHalf half,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final w = cell.width;
    final h = cell.height;
    final ox = cell.left;
    final oy = cell.top;

    final hTop = switch (y) {
      .top => oy,
      .center => oy + (h - thickness) / 2,
      .bottom => oy + h - thickness,
    };
    drawBox(canvas, ctx.fill, ox, hTop, ox + w, hTop + thickness);

    final vLeft = switch (side) {
      .left => ox,
      .right => ox + w - thickness,
    };
    final vTop = switch (half) {
      .top => oy,
      .bottom => oy + h / 2,
    };
    final vBottom = switch (half) {
      .top => oy + h / 2,
      .bottom => oy + h,
    };
    drawBox(canvas, ctx.fill, vLeft, vTop, vLeft + thickness, vBottom);
  }
}

enum BoxSpurHalf() {
  top,
  bottom,
}

enum BoxSpurSide() {
  left,
  right,
}

enum BoxSpurY() {
  top,
  center,
  bottom,
}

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

final class const DashLine({
  required final bool horizontal,
  required final int count,
  final bool heavy = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final length = horizontal ? cell.width : cell.height;
    final cross = horizontal ? cell.height : cell.width;
    final light = ctx.thickness(cell);
    final solid = length < 2 * count;
    final width = heavy && !solid ? 2 * light : light;
    final gap = solid
        ? 0.0
        : math.min(math.max(4.0, light), length / (2 * count));
    final segments = solid ? 1 : count;
    final dash = (length - gap * segments) / segments;
    final center = (horizontal ? cell.top : cell.left) + (cross - width) / 2;
    var start = (horizontal ? cell.left : cell.top) + gap / 2;
    for (var i = 0; i < segments; i++) {
      if (horizontal) {
        drawBox(canvas, ctx.fill, start, center, start + dash, center + width);
      } else {
        drawBox(canvas, ctx.fill, center, start, center + width, start + dash);
      }
      start += dash + gap;
    }
  }
}

final class const DiagonalLine({required final bool topLeftToBottomRight})
    extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final half = thickness / 2;
    final start = topLeftToBottomRight
        ? cell.topLeft
        : Offset(cell.right, cell.top);
    final end = topLeftToBottomRight
        ? cell.bottomRight
        : Offset(cell.left, cell.bottom);
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final length = math.sqrt(dx * dx + dy * dy);
    final ux = dx / length;
    final uy = dy / length;
    final nx = -uy * half;
    final ny = ux * half;
    // A diagonal stroke has to cross the cell corner so adjacent cells share
    // the same stroke body instead of two separately capped segments.
    final extension = thickness;
    final extendedStart = Offset(
      start.dx - ux * extension,
      start.dy - uy * extension,
    );
    final extendedEnd = Offset(
      end.dx + ux * extension,
      end.dy + uy * extension,
    );

    ctx.path
      ..reset()
      ..moveTo(extendedStart.dx + nx, extendedStart.dy + ny)
      ..lineTo(extendedEnd.dx + nx, extendedEnd.dy + ny)
      ..lineTo(extendedEnd.dx - nx, extendedEnd.dy - ny)
      ..lineTo(extendedStart.dx - nx, extendedStart.dy - ny)
      ..close();

    canvas.drawPath(ctx.path, ctx.fill);
  }
}

final class const CornerDiagonalLines(final int corners) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final centerX = cell.left + (cell.width / 2).ceilToDouble();
    final centerY = cell.top + (cell.height / 2).ceilToDouble();

    ctx.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;

    for (var i = 0; i < 4; i++) {
      if (corners & (1 << i) == 0) continue;
      canvas.drawLine(
        Offset(centerX, i < 2 ? cell.top : cell.bottom),
        Offset(i.isEven ? cell.left : cell.right, centerY),
        ctx.stroke,
      );
    }
  }
}
