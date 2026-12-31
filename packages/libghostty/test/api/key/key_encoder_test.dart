import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUp(() => testEnvironment);

  group('KeyEncoder', () {
    late KeyEncoder encoder;
    late KeyEvent event;

    setUp(() {
      encoder = KeyEncoder();
      event = KeyEvent();
    });

    tearDown(() {
      event.dispose();
      encoder.dispose();
    });

    group('encode', () {
      test('returns default key sequences', () {
        String encode(Key key, {Mods mods = const Mods.none()}) {
          event.action = KeyAction.press;
          event.key = key;
          event.mods = mods;
          return encoder.encode(event);
        }

        expect(encode(Key.c, mods: const Mods.ctrl()), '\x03');
        expect(encode(Key.enter), '\r');
        expect(encode(Key.backspace), '\x7f');
        expect(encode(Key.escape), '\x1b');
        expect(encode(Key.shiftLeft), isEmpty);
        expect(encode(Key.arrowUp), '\x1b[A');
      });

      test('encodes Backspace in back-arrow key mode', () {
        encoder.setBackArrowKeyMode(enabled: true);

        event.action = KeyAction.press;
        event.key = Key.backspace;

        final result = encoder.encode(event);
        expect(result, '\x08');
      });

      test('encodes ArrowUp as SS3 in application mode', () {
        encoder.setCursorKeyApplication(enabled: true);

        event.action = KeyAction.press;
        event.key = Key.arrowUp;

        final result = encoder.encode(event);
        expect(result, '\x1bOA');
      });
    });

    group('setKittyFlags', () {
      test('reports Ctrl+C with the Kitty modifier field', () {
        encoder.setKittyFlags(const KittyKeyFlags.all());

        event.action = KeyAction.press;
        event.key = Key.c;
        event.mods = const Mods.ctrl();
        event.utf8 = 'c';
        event.unshiftedCodepoint = 0x63;

        final result = encoder.encode(event);
        expect(result, '\x1b[99;5u');
      });

      test('returns long sequence without truncation', () {
        encoder.setKittyFlags(const KittyKeyFlags.all());

        event.action = KeyAction.press;
        event.key = Key.a;
        event.utf8 = 'a' * 100;
        event.unshiftedCodepoint = 0x61;

        final result = encoder.encode(event);
        final codepoints = List.filled(100, '97').join(':');
        expect(result, '\x1b[97;;${codepoints}u');
      });
    });

    test('syncs the terminal back-arrow key mode', () {
      final terminal = Terminal(cols: 80, rows: 24);
      addTearDown(terminal.dispose);
      terminal.modeSet(const TerminalMode.backArrowKeyMode(), value: true);

      encoder.sync(terminal);
      event.action = KeyAction.press;
      event.key = Key.backspace;

      final result = encoder.encode(event);
      expect(result, '\x08');
    });

    group('dispose', () {
      test('can be called more than once', () {
        encoder.dispose();

        expect(encoder.dispose, returnsNormally);
      });

      test('rejects all operations after disposal', () {
        final terminal = Terminal(cols: 80, rows: 24);
        addTearDown(terminal.dispose);
        encoder.dispose();

        expect(
          () => encoder.setKittyFlags(const KittyKeyFlags.all()),
          throwsStateError,
        );
        expect(() => encoder.encode(event), throwsStateError);
        expect(() => encoder.setAltEscPrefix(enabled: true), throwsStateError);
        expect(
          () => encoder.setCursorKeyApplication(enabled: true),
          throwsStateError,
        );
        expect(
          () => encoder.setKeypadKeyApplication(enabled: true),
          throwsStateError,
        );
        expect(
          () => encoder.setIgnoreKeypadWithNumLock(enabled: true),
          throwsStateError,
        );
        expect(
          () => encoder.setBackArrowKeyMode(enabled: true),
          throwsStateError,
        );
        expect(
          () => encoder.setModifyOtherKeys(enabled: true),
          throwsStateError,
        );
        expect(
          () => encoder.setOptionAsAlt(OptionAsAlt.true$),
          throwsStateError,
        );
        expect(() => encoder.sync(terminal), throwsStateError);
      });
    });
  });
}
