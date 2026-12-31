part of 'sprite_face.dart';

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

final class const GridFill(
  final int columns,
  final int rows,
  final int pattern, {
  final bool separated = false,
}) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final w = cell.width;
    final h = cell.height;
    final gap = separated ? ctx.thickness(cell) / 2 : 0.0;

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < columns; col++) {
        final bit = row * columns + col;
        if (pattern & (1 << bit) == 0) continue;

        drawBox(
          canvas,
          ctx.fill,
          cell.left + (w * col / columns).roundToDouble() + gap,
          cell.top + (h * row / rows).roundToDouble() + gap,
          cell.left + (w * (col + 1) / columns).roundToDouble() - gap,
          cell.top + (h * (row + 1) / rows).roundToDouble() - gap,
        );
      }
    }
  }
}

final class const StripeFill() extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final h = cell.height;
    final q1 = (h / 4).roundToDouble();
    final q2 = (h / 2).roundToDouble();
    final q3 = (h * 3 / 4).roundToDouble();

    drawBox(
      canvas,
      ctx.fill,
      cell.left,
      cell.top + q1,
      cell.right,
      cell.top + q2,
    );
    drawBox(
      canvas,
      ctx.fill,
      cell.left,
      cell.top + q3,
      cell.right,
      cell.bottom,
    );
  }
}

final class const Checkerboard({final bool inverted = false})
    extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final w = cell.width;
    final h = cell.height;
    final ySize = (4 * (h / w)).round();
    const xSize = 4;

    for (var yi = 0; yi < ySize; yi++) {
      for (var xi = 0; xi < xSize; xi++) {
        final fill = (xi + yi) % 2 == (inverted ? 1 : 0);
        if (!fill) continue;
        drawBox(
          canvas,
          ctx.fill,
          cell.left + (w * xi / xSize).roundToDouble(),
          cell.top + (h * yi / ySize).roundToDouble(),
          cell.left + (w * (xi + 1) / xSize).roundToDouble(),
          cell.top + (h * (yi + 1) / ySize).roundToDouble(),
        );
      }
    }
  }
}

final class const DiagonalFill({required final bool topLeftToBottomRight})
    extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    final thickness = ctx.thickness(cell);
    final w = cell.width;
    final h = cell.height;
    final lineCount = (w / (2 * thickness)).floor();
    if (lineCount == 0) return;

    final stride = (w / lineCount).roundToDouble();

    ctx.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.butt;

    for (var i = -lineCount; i <= lineCount; i++) {
      if (topLeftToBottomRight) {
        final topX = i * stride;
        canvas.drawLine(
          Offset(cell.left + topX, cell.top),
          Offset(cell.left + topX + h, cell.bottom),
          ctx.stroke,
        );
      } else {
        final topX = w + i * stride;
        canvas.drawLine(
          Offset(cell.left + topX, cell.top),
          Offset(cell.left + topX - h, cell.bottom),
          ctx.stroke,
        );
      }
    }
  }
}

final class const BraillePattern(final int pattern) extends SpriteGlyph {
  @override
  void paint(Canvas canvas, Rect cell, SpriteContext ctx) {
    if (pattern == 0) return;

    final iw = cell.width.toInt();
    final ih = cell.height.toInt();

    var dotW = math.min(iw ~/ 4, ih ~/ 8);
    var xSpacing = iw ~/ 4;
    var ySpacing = ih ~/ 8;
    var xMargin = xSpacing ~/ 2;
    var yMargin = ySpacing ~/ 2;

    var xLeft = iw - 2 * xMargin - xSpacing - 2 * dotW;
    var yLeft = ih - 2 * yMargin - 3 * ySpacing - 4 * dotW;

    if (xLeft >= 2 && yLeft >= 4 && dotW == 0) {
      dotW += 1;
      xLeft -= 2;
      yLeft -= 4;
    }
    if (xLeft >= 2 && xMargin == 0) {
      xMargin = 1;
      xLeft -= 2;
    }
    if (yLeft >= 2 && yMargin == 0) {
      yMargin = 1;
      yLeft -= 2;
    }
    if (xLeft >= 1) {
      xSpacing += 1;
      xLeft -= 1;
    }
    if (yLeft >= 3) {
      ySpacing += 1;
      yLeft -= 3;
    }
    if (xLeft >= 2) {
      xMargin += 1;
      xLeft -= 2;
    }
    if (yLeft >= 2) {
      yMargin += 1;
      yLeft -= 2;
    }
    if (xLeft >= 2 && yLeft >= 4) {
      dotW += 1;
    }

    const dotCol = [0, 0, 0, 1, 1, 1, 0, 1];
    const dotRow = [0, 1, 2, 0, 1, 2, 3, 3];

    final ox = cell.left;
    final oy = cell.top;
    final dw = dotW.toDouble();
    for (var i = 0; i < 8; i++) {
      if (pattern & (1 << i) == 0) continue;
      final dx = ox + (xMargin + dotCol[i] * (dotW + xSpacing));
      final dy = oy + (yMargin + dotRow[i] * (dotW + ySpacing));
      drawBox(canvas, ctx.fill, dx, dy, dx + dw, dy + dw);
    }
  }
}
