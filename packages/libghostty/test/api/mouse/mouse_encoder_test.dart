import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('MouseEncoder', () {
    late MouseEncoder encoder;
    late MouseEvent event;

    setUp(() {
      encoder = MouseEncoder();
      event = MouseEvent()
        ..action = MouseAction.press
        ..button = MouseButton.left
        ..setPosition(x: 10.0, y: 5.0);
    });

    tearDown(() {
      event.dispose();
      encoder.dispose();
    });

    group('encode', () {
      test(
        'preserves legacy report bytes and independent buffer ownership',
        () {
          encoder
            ..setTrackingMode(MouseTrackingMode.normal)
            ..setFormat(MouseFormat.x10)
            ..setSize(
              const MouseEncoderSize(
                screenWidth: 2048,
                screenHeight: 2048,
                cellWidth: 8,
                cellHeight: 8,
              ),
            );
          for (final col in [94, 95, 96, 222, 223]) {
            event.setPosition(x: col * 8.0, y: 0);
            expect(
              encoder.encodeBytes(event),
              col == 223 ? isEmpty : [27, 91, 77, 32, 33 + col, 33],
            );
          }
          event.setPosition(x: 0, y: 95 * 8);
          final prior = encoder.encodeBytes(event);
          expect(prior, [27, 91, 77, 32, 33, 128]);
          expect(() => encoder.encode(event), throwsFormatException);
          event.setPosition(x: 95 * 8, y: 0);
          final next = encoder.encodeBytes(event)..[3] = 0;
          expect(next, [27, 91, 77, 0, 128, 33]);
          expect(prior, [27, 91, 77, 32, 33, 128]);
          encoder.dispose();
          expect(() => encoder.encodeBytes(event), throwsStateError);
          expect(prior.last, 128);
        },
      );

      test('byte and text encoders preserve UTF-8 and SGR reports', () {
        encoder
          ..setTrackingMode(MouseTrackingMode.normal)
          ..setSize(
            const MouseEncoderSize(
              screenWidth: 960,
              screenHeight: 160,
              cellWidth: 8,
              cellHeight: 16,
            ),
          );
        event.setPosition(x: 760, y: 0);
        encoder.setFormat(MouseFormat.utf8);
        expect(encoder.encodeBytes(event), [27, 91, 77, 32, 194, 128, 33]);
        expect(encoder.encode(event), '\x1b[M \u0080!');
        encoder.setFormat(MouseFormat.sgr);
        expect(encoder.encodeBytes(event), '\x1b[<0;96;1M'.codeUnits);
        expect(encoder.encode(event), '\x1b[<0;96;1M');
        encoder.setTrackingMode(MouseTrackingMode.none);
        expect(encoder.encodeBytes(event), isEmpty);
        event.dispose();
        expect(() => encoder.encodeBytes(event), throwsStateError);
      });

      test('returns empty without tracking mode', () {
        expect(encoder.encode(event), isEmpty);
      });

      test('returns SGR sequence after terminal sync enables tracking', () {
        final terminal = Terminal(cols: 80, rows: 24);
        addTearDown(terminal.dispose);

        terminal.write(.fromList('\x1b[?1000h\x1b[?1006h'.codeUnits));

        encoder.sync(terminal);
        encoder.setSize(
          const MouseEncoderSize(
            screenWidth: 640,
            screenHeight: 384,
            cellWidth: 8,
            cellHeight: 16,
          ),
        );

        event
          ..action = MouseAction.press
          ..button = MouseButton.left
          ..setPosition(x: 24.0, y: 32.0);

        final result = encoder.encode(event);
        expect(result, '\x1b[<0;4;3M');
      });

      test('returns SGR sequence with manual tracking and format', () {
        encoder.setTrackingMode(MouseTrackingMode.normal);
        encoder.setFormat(MouseFormat.sgr);
        encoder.setSize(
          const MouseEncoderSize(
            screenWidth: 640,
            screenHeight: 384,
            cellWidth: 8,
            cellHeight: 16,
          ),
        );

        event
          ..action = MouseAction.press
          ..button = MouseButton.left
          ..setPosition(x: 24.0, y: 32.0);

        final result = encoder.encode(event);
        expect(result, '\x1b[<0;4;3M');
      });

      test('suppresses repeat motion after syncing the same settings', () {
        final terminal = Terminal(cols: 80, rows: 24);
        addTearDown(terminal.dispose);
        terminal.write(.fromList('\x1b[?1003h\x1b[?1006h'.codeUnits));
        const size = MouseEncoderSize(
          screenWidth: 640,
          screenHeight: 384,
          cellWidth: 8,
          cellHeight: 16,
        );
        encoder
          ..setTrackLastCell(enabled: true)
          ..sync(terminal)
          ..setSize(size);
        event
          ..action = MouseAction.motion
          ..clearButton()
          ..setPosition(x: 24.0, y: 32.0);

        expect(encoder.encode(event), '\x1b[<35;4;3M');
        encoder.sync(terminal);
        expect(encoder.encodeBytes(event), isEmpty);
        encoder.setSize(size);
        expect(encoder.encode(event), isEmpty);
        event.setPosition(x: 32.0, y: 32.0);
        expect(encoder.encodeBytes(event), '\x1b[<35;5;3M'.codeUnits);
        expect(encoder.encode(event), isEmpty);
      });
    });

    test('rejects zero and overflowing cell sizes', () {
      for (final width in [0, 0x100000001]) {
        expect(
          () => encoder.setSize(
            MouseEncoderSize(
              screenWidth: 800,
              screenHeight: 600,
              cellWidth: width,
              cellHeight: 16,
            ),
          ),
          throwsRangeError,
        );
      }
    });

    group('setSize', () {
      test('accepts padding values', () {
        encoder.setSize(
          const MouseEncoderSize(
            screenWidth: 800,
            screenHeight: 600,
            cellWidth: 8,
            cellHeight: 16,
            paddingTop: 4,
            paddingBottom: 4,
            paddingLeft: 4,
            paddingRight: 4,
          ),
        );

        expect(encoder.encode(event), isEmpty);
      });
    });

    group('reset', () {
      test('clears motion deduplication and preserves configured options', () {
        encoder
          ..setTrackingMode(MouseTrackingMode.any)
          ..setFormat(MouseFormat.sgr)
          ..setSize(
            const MouseEncoderSize(
              screenWidth: 640,
              screenHeight: 384,
              cellWidth: 8,
              cellHeight: 16,
            ),
          )
          ..setTrackLastCell(enabled: true);
        event
          ..action = MouseAction.motion
          ..clearButton()
          ..setPosition(x: 24.0, y: 32.0);

        expect(encoder.encode(event), '\x1b[<35;4;3M');
        expect(encoder.encode(event), isEmpty);

        encoder.reset();

        expect(encoder.encode(event), '\x1b[<35;4;3M');
        expect(encoder.encode(event), isEmpty);
      });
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

        expect(encoder.reset, throwsStateError);
        expect(() => encoder.encode(event), throwsStateError);
        expect(
          () => encoder.setAnyButtonPressed(pressed: true),
          throwsStateError,
        );
        expect(() => encoder.setFormat(MouseFormat.sgr), throwsStateError);
        expect(
          () => encoder.setSize(
            const MouseEncoderSize(
              screenWidth: 640,
              screenHeight: 384,
              cellWidth: 8,
              cellHeight: 16,
            ),
          ),
          throwsStateError,
        );
        expect(
          () => encoder.setTrackingMode(MouseTrackingMode.normal),
          throwsStateError,
        );
        expect(() => encoder.setTrackLastCell(enabled: true), throwsStateError);
        expect(() => encoder.sync(terminal), throwsStateError);
      });
    });
  });
}
