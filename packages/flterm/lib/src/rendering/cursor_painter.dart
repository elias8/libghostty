import 'dart:ui';

import 'package:flutter/painting.dart';
import 'package:libghostty/libghostty.dart';

import 'atlas/atlas.dart';
import 'paint_state.dart';

/// Renders the terminal cursor in block, hollow, underline, and bar shapes.
class CursorPainter(final PaintState _state, final Atlas _atlas) {
  final _paint = Paint();

  void paint(Canvas canvas) {
    final cursor = _state.cursor;
    final focused = _state.cursorFocused;
    if (_state.preeditActive) return;
    if (!cursor.viewportHasValue ||
        !cursor.visible ||
        cursor.viewportY < 0 ||
        cursor.viewportY >= _state.rows ||
        cursor.viewportX < 0 ||
        cursor.viewportX >= _state.cols ||
        (focused &&
            !cursor.passwordInput &&
            cursor.blinking &&
            !_state.blinkVisible)) {
      return;
    }

    final metrics = _state.metrics;
    final opacity = focused ? (_state.theme.cursor.opacity * 255).ceil() : 255;
    if (opacity == 0) return;
    _paint.color = Color(
      (opacity << 24) | (_state.cursorColorArgb & 0x00FFFFFF),
    );

    final endCol = (cursor.viewportX + (_state.cursorWide ? 2 : 1)).clamp(
      0,
      _state.cols,
    );
    final rect = metrics.cellRangeRect(
      cursor.viewportY,
      cursor.viewportX,
      endCol,
      .zero,
    );
    final CursorStyle shape = switch ((
      focused,
      cursor.passwordInput,
      cursor.visualStyle,
    )) {
      (true, true, _) => .block,
      (false, _, _) => .blockHollow,
      _ => cursor.visualStyle,
    };

    _paint.style = PaintingStyle.fill;
    switch (shape) {
      case .block when cursor.passwordInput:
        canvas.drawRect(rect, _paint);
        _paint.color = Color(opacity << 24);
        canvas.drawCircle(
          rect.center,
          (metrics.cellHeight * 0.15).clamp(1.5, 4.0),
          _paint,
        );
      case .block:
        canvas.drawRect(rect, _paint);
        final glyph = _state.cursorGlyph;
        if (glyph == null) return;
        _state.cursorGlyphPaint.color = Color((opacity << 24) | 0xffffff);
        if (glyph is DirectGlyph) {
          glyph.paint(
            canvas,
            cursor.viewportX * metrics.cellWidth,
            cursor.viewportY * metrics.cellHeight,
            1 / _atlas.devicePixelRatio,
            tint: _state.cursorGlyphPaint,
          );
          return;
        }
        final entry = glyph as AtlasEntry;
        final atlasImage = _atlas.imageFor(entry);
        if (atlasImage == null) return;

        final inverseDpr = 1.0 / _atlas.devicePixelRatio;
        canvas.drawImageRect(
          atlasImage,
          Rect.fromLTRB(
            entry.srcLeft,
            entry.srcTop,
            entry.srcRight,
            entry.srcBottom,
          ),
          Rect.fromLTWH(
            rect.left + entry.bearingX * inverseDpr,
            rect.top + entry.bearingY * inverseDpr,
            (entry.srcRight - entry.srcLeft) * inverseDpr,
            (entry.srcBottom - entry.srcTop) * inverseDpr,
          ),
          _state.cursorGlyphPaint,
        );

      case .blockHollow:
        _paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5;
        canvas.drawRect(rect, _paint);

      case .underline:
        final thickness = metrics.underlineThickness;
        final underlineY = rect.top + metrics.underlinePosition;
        canvas.drawRect(
          .fromLTWH(rect.left, underlineY, rect.width, thickness),
          _paint,
        );

      case .bar:
        final barWidth = (metrics.cellWidth / 6).clamp(1.0, 3.0);
        canvas.drawRect(
          .fromLTWH(rect.left, rect.top, barWidth, rect.height),
          _paint,
        );
    }
  }
}
