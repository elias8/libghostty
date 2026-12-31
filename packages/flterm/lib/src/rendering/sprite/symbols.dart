part of 'sprite_face.dart';

final class const BranchNode({
  final bool up = false,
  final bool right = false,
  final bool down = false,
  final bool left = false,
  final bool filled = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final w = cell.width;
    final h = cell.height;

    final hTop = (h - thickness) / 2;
    final hBottom = hTop + thickness;
    final vLeft = (w - thickness) / 2;
    final vRight = vLeft + thickness;

    final cx = vLeft + thickness / 2;
    final cy = hTop + thickness / 2;
    final radius = math.min(math.min(cx, cy), math.min(w - cx, h - cy));

    if (up) {
      drawBox(
        canvas,
        ctx.fill,
        cell.left + vLeft,
        cell.top,
        cell.left + vRight,
        cell.top + (cy - radius + thickness / 2).ceilToDouble(),
      );
    }
    if (right) {
      drawBox(
        canvas,
        ctx.fill,
        cell.left + (cx + radius - thickness / 2).floorToDouble(),
        cell.top + hTop,
        cell.right,
        cell.top + hBottom,
      );
    }
    if (down) {
      drawBox(
        canvas,
        ctx.fill,
        cell.left + vLeft,
        cell.top + (cy + radius - thickness / 2).floorToDouble(),
        cell.left + vRight,
        cell.bottom,
      );
    }
    if (left) {
      drawBox(
        canvas,
        ctx.fill,
        cell.left,
        cell.top + hTop,
        cell.left + (cx - radius + thickness / 2).ceilToDouble(),
        cell.top + hBottom,
      );
    }

    final center = Offset(cell.left + cx, cell.top + cy);
    if (filled) {
      canvas.drawCircle(center, radius, ctx.fill);
    } else {
      ctx.stroke
        ..strokeWidth = thickness
        ..strokeCap = StrokeCap.butt;
      canvas.drawCircle(center, radius - thickness / 2, ctx.stroke);
    }
  }
}

final class const FadingLine(final int direction) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final color = ctx.fill.color;
    final w = cell.width;
    final h = cell.height;
    final hTop = (h - thickness) / 2;
    final vLeft = (w - thickness) / 2;

    if (direction == 0 || direction == 2) {
      final steps = h.toInt();
      for (var i = 0; i < steps; i++) {
        final fraction = i / steps;
        final alpha = direction == 0 ? 1.0 - fraction : fraction;
        ctx.fill.color = color.withValues(alpha: alpha);
        drawBox(
          canvas,
          ctx.fill,
          cell.left + vLeft,
          cell.top + i,
          cell.left + vLeft + thickness,
          cell.top + i + 1,
        );
      }
    } else {
      final steps = w.toInt();
      for (var i = 0; i < steps; i++) {
        final fraction = i / steps;
        final alpha = direction == 1 ? 1.0 - fraction : fraction;
        ctx.fill.color = color.withValues(alpha: alpha);
        drawBox(
          canvas,
          ctx.fill,
          cell.left + i,
          cell.top + hTop,
          cell.left + i + 1,
          cell.top + hTop + thickness,
        );
      }
    }

    ctx.fill.color = color;
  }
}

final class const PowerlineFlame({required final bool right})
    extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final midTop = cell.top + cell.height / 2 - thickness / 2;
    final midBottom = cell.top + cell.height / 2 + thickness / 2;

    final top = ctx.path..reset();
    if (right) {
      top.moveTo(cell.left, cell.top);
      top.lineTo(cell.right, cell.top);
      top.lineTo(cell.left + cell.width / 2, midTop);
      top.lineTo(cell.left, midTop);
    } else {
      top.moveTo(cell.right, cell.top);
      top.lineTo(cell.left, cell.top);
      top.lineTo(cell.left + cell.width / 2, midTop);
      top.lineTo(cell.right, midTop);
    }
    top.close();
    canvas.drawPath(top, ctx.fill);

    final bottom = ctx.path..reset();
    if (right) {
      bottom.moveTo(cell.left, cell.bottom);
      bottom.lineTo(cell.right, cell.bottom);
      bottom.lineTo(cell.left + cell.width / 2, midBottom);
      bottom.lineTo(cell.left, midBottom);
    } else {
      bottom.moveTo(cell.right, cell.bottom);
      bottom.lineTo(cell.left, cell.bottom);
      bottom.lineTo(cell.left + cell.width / 2, midBottom);
      bottom.lineTo(cell.right, midBottom);
    }
    bottom.close();
    canvas.drawPath(bottom, ctx.fill);
  }
}

final class const PowerlineSemicircle({
  required final bool right,
  required final bool filled,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    const c = (math.sqrt2 - 1.0) * 4.0 / 3.0;
    final w = cell.width;
    final h = cell.height;
    final r = math.min(w, h / 2);
    final path = ctx.path..reset();

    if (right) {
      path.moveTo(cell.left, cell.top);
      path.cubicTo(
        cell.left + r * c,
        cell.top,
        cell.left + r,
        cell.top + r - r * c,
        cell.left + r,
        cell.top + r,
      );
      path.lineTo(cell.left + r, cell.top + h - r);
      path.cubicTo(
        cell.left + r,
        cell.top + h - r + r * c,
        cell.left + r * c,
        cell.bottom,
        cell.left,
        cell.bottom,
      );
    } else {
      path.moveTo(cell.right, cell.top);
      path.cubicTo(
        cell.right - r * c,
        cell.top,
        cell.right - r,
        cell.top + r - r * c,
        cell.right - r,
        cell.top + r,
      );
      path.lineTo(cell.right - r, cell.top + h - r);
      path.cubicTo(
        cell.right - r,
        cell.top + h - r + r * c,
        cell.right - r * c,
        cell.bottom,
        cell.right,
        cell.bottom,
      );
    }

    if (filled) {
      final fillPath = Path.from(path)..close();
      canvas.drawPath(fillPath, ctx.fill);
      return;
    }

    final clipPath = Path.from(path)..close();
    final thickness = ctx.thickness(cell);
    ctx.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;
    canvas.save();
    canvas.clipPath(clipPath);
    canvas.drawPath(path, ctx.stroke);
    canvas.restore();
  }
}
