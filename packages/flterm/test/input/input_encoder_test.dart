@Tags(['ffi'])
library;

import 'dart:convert';

import 'package:flterm/src/input/input_encoder.dart';
import 'package:flterm/src/input/input_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

import '../support/surface_geometry.dart';

void main() {
  group('InputEncoder', () {
    late Terminal terminal;
    late InputEncoder encoder;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      encoder = InputEncoder(terminal);
    });

    tearDown(() {
      encoder.dispose();
      terminal.dispose();
    });

    test('disposal before input is idempotent and rejects new work', () {
      encoder.updateGeometry(testGeometry());
      encoder.dispose();
      encoder.dispose();

      expect(
        () => encoder.encodeKeyPress(Key.arrowUp, mods: const .none()),
        throwsStateError,
      );
      expect(() => encoder.encodeMouse(_press), throwsStateError);
      expect(() => encoder.updateGeometry(testGeometry()), throwsStateError);
    });

    test('reused keyboard resources follow live terminal modes', () {
      expect(
        encoder.encodeKeyPress(Key.arrowUp, mods: const .none()),
        '\x1b[A',
      );
      terminal.write(utf8.encode('\x1b[?1h'));
      expect(
        encoder.encodeKeyPress(Key.arrowUp, mods: const .none()),
        '\x1bOA',
      );
      expect(
        encoder.encodeKey(const (
          action: .press,
          character: ' ',
          composing: false,
          consumedMods: .none(),
          key: .space,
          mods: .ctrl(),
          unshiftedCodepoint: 32,
        )),
        '\x00',
      );
      expect(
        encoder.encodeKeyPress(Key.arrowUp, mods: const .none()),
        '\x1bOA',
      );
    });

    test('X10 preserves non-UTF-8 bytes in mouse and wheel reports', () {
      terminal.write(utf8.encode('\x1b[?1000h'));
      encoder.updateGeometry(testGeometry(cols: 96));
      // X10 adds 32 to the one-based column, so column 96 becomes 0x80.
      const x = 95 * 8.0;
      final press = encoder.encodeMouse(const (
        action: .press,
        anyButtonPressed: true,
        button: .left,
        mods: .none(),
        pixelX: x,
        pixelY: 0,
      ));
      final wheel = encoder.encodeScrollButton(const (
        mods: .none(),
        pixelX: x,
        pixelY: 0,
        vertical: 1,
        horizontal: 0,
        reportMouse: true,
      ), button: .five);

      expect(press, [27, 91, 77, 32, 0x80, 33]);
      expect(wheel, [27, 91, 77, 97, 0x80, 33]);
    });

    test('first pointer input uses the latest encoder size', () {
      terminal.write(utf8.encode('\x1b[?1000h\x1b[?1006h'));
      final positionGeometry = testGeometry();
      encoder.updateGeometry(positionGeometry);
      encoder.updateGeometry(testGeometry(cellWidth: 16, cellHeight: 32));

      expect(encoder.encodeMouse(_press), '\x1b[<0;2;2M'.codeUnits);
      encoder.updateGeometry(positionGeometry);
      expect(encoder.encodeMouse(_press), '\x1b[<0;3;3M'.codeUnits);
    });

    test(
      'a mirror reports pixels in the owner grid after a density change',
      () {
        terminal.write(utf8.encode('\x1b[?1000h\x1b[?1016h'));
        encoder.updateGeometry(testGeometry(dpr: 2));
        terminal.resize(cols: 80, rows: 24, cellWidthPx: 8, cellHeightPx: 16);
        expect(encoder.encodeMouse(_press), '\x1b[<0;17;33M'.codeUnits);
        terminal.resize(cols: 80, rows: 24, cellWidthPx: 16, cellHeightPx: 48);
        expect(encoder.encodeMouse(_press), '\x1b[<0;34;99M'.codeUnits);
        terminal.write(utf8.encode('\x1b[?1016l\x1b[?1006h'));
        expect(encoder.encodeMouse(_press), '\x1b[<0;3;3M'.codeUnits);
      },
    );

    test('first wheel input uses current size and clamps to the grid', () {
      terminal.write(utf8.encode('\x1b[?1000h\x1b[?1006h'));
      encoder.updateGeometry(testGeometry());
      encoder.updateGeometry(testGeometry(cellWidth: 16, cellHeight: 32));

      expect(
        encoder.encodeScrollButton(const (
          mods: .none(),
          pixelX: 2000,
          pixelY: 1000,
          vertical: 1,
          horizontal: 0,
          reportMouse: true,
        ), button: .five),
        '\x1b[<65;80;24M'.codeUnits,
      );
    });

    test(
      'mouse reuse clears a previous button and follows tracking changes',
      () {
        terminal.write(utf8.encode('\x1b[?1000h\x1b[?1006h'));
        encoder.updateGeometry(testGeometry(dpr: 2));
        expect(encoder.encodeMouse(_press), '\x1b[<0;3;3M'.codeUnits);
        terminal.write(utf8.encode('\x1b[?1003h'));

        expect(
          encoder.encodeMouse(const (
            action: .motion,
            anyButtonPressed: false,
            button: null,
            mods: .none(),
            pixelX: 17,
            pixelY: 33,
          )),
          '\x1b[<35;3;3M'.codeUnits,
        );
      },
    );
  });
}

const MouseInput _press = (
  action: .press,
  anyButtonPressed: true,
  button: .left,
  mods: .none(),
  pixelX: 17,
  pixelY: 33,
);
