@Tags(['ffi'])
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flterm/src/foundation.dart' show CellMetrics, TerminalTheme;
import 'package:flterm/src/rendering/atlas/atlas.dart';
import 'package:flterm/src/rendering/cursor_painter.dart';
import 'package:flterm/src/rendering/paint_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show CursorStyle, RenderStateCursor;

void main() {
  group('CursorPainter', () {
    const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);
    const background = ui.Color(0xFFFF0000);

    Future<ByteData> render({
      bool preeditActive = false,
      bool blinkVisible = true,
      bool blinking = false,
      bool focused = true,
      CursorStyle shape = .block,
    }) async {
      final atlas = Atlas(
        AtlasConfig(
          fontSize: 14,
          fontWeight: ui.FontWeight.normal,
          fontFamily: 'monospace',
          fontFamilyFallback: const [],
          metrics: metrics,
          devicePixelRatio: 1.0,
        ),
      );
      addTearDown(atlas.dispose);
      final state = PaintState(TerminalTheme.dark(), metrics)
        ..cols = 2
        ..rows = 1
        ..blinkVisible = blinkVisible
        ..cursorFocused = focused
        ..cursor = RenderStateCursor(
          viewportHasValue: true,
          blinking: blinking,
          visualStyle: shape,
        )
        ..cursorColorArgb = 0xFF0000FF
        ..preeditActive = preeditActive;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 16, 16),
        ui.Paint()..color = background,
      );
      CursorPainter(state, atlas).paint(canvas);
      final picture = recorder.endRecording();
      final image = await picture.toImage(16, 16);
      final bytes = await image.toByteData();
      picture.dispose();
      image.dispose();
      return bytes!;
    }

    int pixel(ByteData bytes, {required int x, required int y}) {
      final offset = (y * 16 + x) * 4;
      final r = bytes.getUint8(offset);
      final g = bytes.getUint8(offset + 1);
      final b = bytes.getUint8(offset + 2);
      final a = bytes.getUint8(offset + 3);
      return (a << 24) | (r << 16) | (g << 8) | b;
    }

    test('only hides a blinking cursor during the hidden phase', () async {
      final steady = await render(blinkVisible: false);
      final blinking = await render(blinkVisible: false, blinking: true);
      expect(pixel(steady, x: 4, y: 8), 0xFF0000FF);
      expect(pixel(blinking, x: 4, y: 8), 0xFFFF0000);
    });

    test('unfocused cursor stays hollow for all terminal shapes', () async {
      for (final shape in CursorStyle.values) {
        final bytes = await render(
          shape: shape,
          focused: false,
          blinking: true,
          blinkVisible: false,
        );
        expect(pixel(bytes, x: 4, y: 8), 0xFFFF0000);
        expect(pixel(bytes, x: 7, y: 8), isNot(0xFFFF0000));
      }
    });

    test('paints cursor when preedit is inactive', () async {
      final bytes = await render();

      final cursorPixel = pixel(bytes, x: 1, y: 1);

      expect(cursorPixel, 0xFF0000FF);
    });

    test('skips cursor when preedit is active', () async {
      final bytes = await render(preeditActive: true);

      final cursorPixel = pixel(bytes, x: 1, y: 1);

      expect(cursorPixel, 0xFFFF0000);
    });
  });
}
