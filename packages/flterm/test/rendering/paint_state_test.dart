import 'package:flterm/src/foundation.dart';
import 'package:flterm/src/rendering/paint_state.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/web.dart';

void main() {
  setUpWebTerminal();

  group('PaintState', () {
    late final TerminalTheme theme;
    const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);

    setUpAll(() => theme = TerminalTheme.dark());

    test('derives colors and opacity from the initial theme', () {
      final state = PaintState(theme, metrics);

      expect(state.theme, theme);
      expect(state.metrics, metrics);
      expect(state.faintAlpha, (theme.faintOpacity * 255).ceil());
      expect(state.terminalForegroundArgb, theme.foreground.toARGB32());
      expect(state.terminalBackgroundArgb, theme.background.toARGB32());
    });

    group('updateTheme', () {
      test('adopts colors and opacity from the new theme', () {
        final state = PaintState(theme, metrics);
        final light = TerminalTheme.light();

        state.updateTheme(light);

        expect(state.theme, light);
        expect(state.faintAlpha, (light.faintOpacity * 255).ceil());
      });

      test('updates faint alpha at both opacity extremes', () {
        final state = PaintState(theme, metrics);

        state.updateTheme(theme.copyWith(faintOpacity: 0.0));
        expect(state.faintAlpha, 0);

        state.updateTheme(theme.copyWith(faintOpacity: 1.0));
        expect(state.faintAlpha, 255);
      });
    });

    test('starts with default frame state', () {
      final state = PaintState(theme, metrics);

      expect(state.rows, 0);
      expect(state.cols, 0);
      expect(state.blinkVisible, isTrue);
      expect(state.viewportOffset, 0);
      expect(state.cursorWide, isFalse);
      expect(state.cursorFocused, isTrue);
    });
  });
}
