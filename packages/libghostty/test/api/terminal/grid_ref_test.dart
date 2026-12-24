import 'dart:convert' show utf8;
import 'dart:typed_data' show Uint8List;

import 'package:libghostty/libghostty.dart'
    show
        CellWide,
        GridRef,
        InvalidValueException,
        PaletteColor,
        Position,
        RgbColor,
        SgrUnderline,
        Style,
        Terminal;
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('GridRef', () {
    late Terminal terminal;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      terminal.write(Uint8List.fromList('Hello'.codeUnits));
    });

    tearDown(() {
      terminal.dispose();
    });

    test('rejects borrowed cell reads after terminal disposal', () {
      final ref = GridRef.at(terminal, const Position(row: 0, col: 0));
      expect(ref.content, 'H');

      terminal.dispose();

      expect(() => ref.content, throwsStateError);
      expect(() => ref.graphemes, throwsStateError);
      expect(() => ref.hyperlinkUri, throwsStateError);
      expect(() => ref.style, throwsStateError);
      expect(() => ref.rowWrap, throwsStateError);
      expect(() => ref.wide, throwsStateError);
    });

    group('at', () {
      test('returns content for a resolved cell', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));

        final result = ref.content;

        expect(result, 'H');
      });

      test('returns empty content for an empty cell', () {
        final ref = GridRef.at(terminal, const Position(row: 23, col: 79));

        final result = ref.content;

        expect(result, isEmpty);
      });

      test('throws for an out of range column', () {
        expect(
          () => GridRef.at(terminal, const Position(row: 0, col: 80)),
          throwsA(isA<InvalidValueException>()),
        );
      });
    });

    group('style', () {
      test('returns the cell style', () {
        terminal.write(Uint8List.fromList('\x1b[1mB'.codeUnits));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 5));

        final result = ref.style;

        expect(result, isA<Style>());
      });

      test('reads packed attributes and colors', () {
        terminal.write(
          Uint8List.fromList('\x1b[1;3;4;9;38;2;1;2;3;48;5;42mB'.codeUnits),
        );
        final style = GridRef.at(
          terminal,
          const Position(row: 0, col: 5),
        ).style;

        expect(style.bold, isTrue);
        expect(style.italic, isTrue);
        expect(style.strikethrough, isTrue);
        expect(style.faint, isFalse);
        expect(style.underline, SgrUnderline.single);
        expect(style.foreground, const RgbColor(1, 2, 3));
        expect(style.background, const PaletteColor(42));
      });

      test('reflects bold text', () {
        terminal.write(Uint8List.fromList('\x1b[1mB'.codeUnits));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 5));

        final result = ref.style.bold;

        expect(result, isTrue);
      });
    });

    group('graphemes', () {
      test('long and short reads return independent owned codepoints', () {
        final cluster = 'e${'\u0301' * 40}';
        terminal.write(utf8.encode(cluster));
        final long = GridRef.at(terminal, const Position(row: 0, col: 5));
        final short = GridRef.at(terminal, const Position(row: 0, col: 0));
        final saved = long.graphemes;
        expect(saved, cluster.runes.toList());
        expect(short.content, 'H');
        expect(long.content, cluster);
        final firstShort = short.graphemes;
        firstShort[0] = 0;
        expect(saved, cluster.runes.toList());
        expect(short.graphemes, [0x48]);
        expect(firstShort, [0]);
      });

      test('returns the cell codepoints', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));

        final result = ref.graphemes;

        expect(result, contains(0x48));
      });
    });

    group('hyperlinkUri', () {
      test('retains exact URIs across inline, overflow and empty queries', () {
        const prefix = 'https://example.test/';
        final uris = [
          for (final length in [255, 256, 257, 1025])
            "$prefix${'a' * (length - prefix.length - 2)}é",
        ];
        final held = <String?>[];
        for (final uri in uris) {
          terminal.write(
            Uint8List.fromList(
              utf8.encode('\x1b[H\x1b]8;;$uri\x07X\x1b]8;;\x07Y'),
            ),
          );
          final first = GridRef.at(terminal, const Position(row: 0, col: 0));
          final second = GridRef.at(terminal, const Position(row: 0, col: 1));
          held.add(first.hyperlinkUri);
          expect(second.hyperlinkUri, isNull);
          expect(first.content, 'X');
          expect(first.rowWrap, isFalse);
        }
        expect(held, uris);
      });

      test('decoding errors do not retain borrowed URI memory', () {
        final expected = <Uint8List>[];
        final errors = <FormatException>[];
        for (final count in [16, 400]) {
          final bytes = Uint8List.fromList([
            ...'https://example.test/'.codeUnits,
            ...List.filled(count, 0x61),
            0xff,
          ]);
          terminal.write(
            Uint8List.fromList([
              ...'\x1b[H\x1b]8;;'.codeUnits,
              ...bytes,
              ...'\x07X\x1b]8;;\x07'.codeUnits,
            ]),
          );
          final ref = GridRef.at(terminal, const Position(row: 0, col: 0));
          try {
            ref.hyperlinkUri;
            fail('Expected strict UTF-8 decoding to fail.');
          } on FormatException catch (error) {
            errors.add(error);
          }
          expected.add(bytes);
        }
        terminal.write(Uint8List.fromList('\x1b[Hnew'.codeUnits));
        expect(
          GridRef.at(terminal, const Position(row: 0, col: 0)).content,
          'n',
        );
        for (var i = 0; i < errors.length; i++) {
          try {
            utf8.decode(expected[i]);
            fail('The reference decoder unexpectedly accepted the URI.');
          } on FormatException catch (reference) {
            expect(errors[i].message, reference.message);
            expect(errors[i].offset, reference.offset);
            expect(errors[i].source, reference.source);
          }
        }
      });

      test('returns null when the cell has no hyperlink', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));

        final result = ref.hyperlinkUri;

        expect(result, isNull);
      });
    });

    group('wide', () {
      test('returns narrow for a single width cell', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));

        final result = ref.wide;

        expect(result, CellWide.narrow);
      });

      test('returns wide for a leading wide cell', () {
        terminal.write(Uint8List.fromList([0xE6, 0x97, 0xA5]));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 5));

        final result = ref.wide;

        expect(result, CellWide.wide);
      });
    });

    group('isWide', () {
      test('returns false for a single width cell', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));

        final result = ref.isWide;

        expect(result, isFalse);
      });

      test('returns true for a leading wide cell', () {
        terminal.write(Uint8List.fromList([0xE6, 0x97, 0xA5]));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 5));

        final result = ref.isWide;

        expect(result, isTrue);
      });
    });

    group('rowWrap', () {
      test('returns true for a wrapped row', () {
        final wrapped = Terminal(cols: 5, rows: 2);
        addTearDown(wrapped.dispose);
        wrapped.write(Uint8List.fromList('ABCDEF'.codeUnits));
        final ref = GridRef.at(wrapped, const Position(row: 0, col: 0));

        final result = ref.rowWrap;

        expect(result, isTrue);
      });
    });

    group('positionIn', () {
      test('returns coordinates in the requested coordinate space', () {
        final ref = GridRef.at(terminal, const Position(row: 0, col: 2));

        final result = ref.positionIn(.active);

        expect(result, const Position(row: 0, col: 2));
      });

      test('returns null outside the requested coordinate space', () {
        final scrolled = Terminal(cols: 5, rows: 2);
        addTearDown(scrolled.dispose);
        scrolled.write(
          Uint8List.fromList('first\r\nsecond\r\nthird'.codeUnits),
        );
        final ref = GridRef.at(
          scrolled,
          const Position(row: 0, col: 0),
          pointTag: .screen,
        );
        scrolled.scrollToBottom();

        final result = ref.positionIn(.viewport);

        expect(result, isNull);
      });
    });
  });
}
