@Tags(['ffi'])
library;

import 'dart:convert';

import 'package:flterm/src/foundation.dart';
import 'package:flterm/src/links/link_interaction.dart';
import 'package:flterm/src/links/link_resolver.dart' show LinkContext;
import 'package:flterm/src/links/link_settings.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show Mods, Position, Terminal;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LinkInteraction', () {
    const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);

    late Terminal terminal;
    late LinkInteraction interaction;

    void updateLinks({
      LinkSettings settings = const LinkSettings(modifier: null),
      bool activationEnabled = true,
      HyperlinkStyle idleStyle = const HyperlinkStyle(),
    }) {
      interaction.update(
        context: LinkContext(terminal: terminal, rows: 4, cols: 80),
        settings: settings,
        activationEnabled: activationEnabled,
        idleStyle: idleStyle,
      );
    }

    setUp(() {
      terminal = Terminal(cols: 80, rows: 4);
      interaction = LinkInteraction();
      updateLinks(activationEnabled: false);
    });

    tearDown(() {
      interaction.dispose();
      terminal.dispose();
    });

    void write(String text) {
      terminal.write(utf8.encode(text));
      interaction.invalidateContent();
    }

    group('handleHover', () {
      test('returns a range when activation is allowed', () {
        write('https://example.test');
        updateLinks();

        final result = interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );

        expect(
          result,
          const CellRange(
            start: Position(row: 0, col: 0),
            end: Position(row: 0, col: 19),
          ),
        );
      });

      test('returns null when activation is unavailable', () {
        write('https://example.test');

        final result = interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );

        expect(result, isNull);
      });
    });

    group('handlePress', () {
      test('returns false when no link is present', () {
        write('plain text');
        updateLinks();

        final result = interaction.handlePress(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          pointerKind: PointerDeviceKind.mouse,
          virtualMods: const Mods.none(),
        );

        expect(result, isFalse);
      });
    });

    group('handleRelease', () {
      test('accepts a press and returns the same-cell link', () {
        write('https://example.test');
        updateLinks();
        final pressed = interaction.handlePress(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          pointerKind: PointerDeviceKind.mouse,
          virtualMods: const Mods.none(),
        );
        expect(pressed, isTrue);

        final result = interaction.handleRelease(
          localPosition: const Offset(8, 0),
          metrics: metrics,
        );

        expect(result?.text, 'https://example.test');
      });

      test('returns null on a different cell', () {
        write('https://example.test');
        updateLinks();
        interaction.handlePress(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          pointerKind: PointerDeviceKind.mouse,
          virtualMods: const Mods.none(),
        );

        final result = interaction.handleRelease(
          localPosition: const Offset(24, 0),
          metrics: metrics,
        );

        expect(result, isNull);
      });
    });

    group('invalidateContent', () {
      test('cancels activation of a pressed link', () {
        write('https://example.test');
        updateLinks();
        interaction.handlePress(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          pointerKind: .mouse,
          virtualMods: const .none(),
        );

        interaction.invalidateContent();

        expect(
          interaction.handleRelease(
            localPosition: const Offset(8, 0),
            metrics: metrics,
          ),
          isNull,
        );
      });

      test('refreshes stationary hover after content changes', () {
        write('https://example.test');
        updateLinks();
        interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );
        var notifications = 0;
        interaction.addListener(() => notifications++);

        terminal.write(utf8.encode('\r\x1b[2Kplain text'));
        interaction.invalidateContent();

        expect(interaction.highlighted, isNull);
        expect(notifications, 0);
      });
    });

    group('snapshot', () {
      test('returns highlight-only state without idle styling', () {
        write('https://example.test');
        updateLinks();
        interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );

        final result = interaction.snapshot();

        expect(result.matches, isEmpty);
      });

      test('includes idle links when idle styling is visible', () {
        write('https://a.test https://b.test');
        updateLinks(idleStyle: const HyperlinkStyle(underline: .single));

        final result = interaction.snapshot();

        expect(result.contains(const Position(row: 0, col: 20)), isTrue);
      });

      test('repaints a stationary hover when link settings change', () {
        write('https://example.test');
        interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );
        expect(interaction.highlighted, isNull);
        var paints = 0;
        interaction.addListener(() => paints++);
        updateLinks();
        expect(paints, 1);
        expect(interaction.highlighted, isNotNull);
        updateLinks(activationEnabled: false);
        expect(paints, 2);
        expect(interaction.highlighted, isNull);
      });

      test('keeps cached snapshot when activation toggles', () {
        write('https://example.test');
        updateLinks(idleStyle: const HyperlinkStyle(underline: .single));
        final first = interaction.snapshot();

        updateLinks(
          activationEnabled: false,
          idleStyle: const HyperlinkStyle(underline: .single),
        );
        final second = interaction.snapshot();

        expect(identical(first, second), isTrue);
      });

      test('reuses idle matches when hover changes', () {
        write('https://a.test https://b.test');
        updateLinks(idleStyle: const HyperlinkStyle(underline: .single));
        final first = interaction.snapshot();

        interaction.handleHover(
          localPosition: const Offset(8, 0),
          metrics: metrics,
          virtualMods: const Mods.none(),
        );
        final second = interaction.snapshot();

        expect(identical(first.matches, second.matches), isTrue);
      });
    });
  });
}
