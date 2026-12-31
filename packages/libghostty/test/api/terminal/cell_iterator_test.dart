import 'dart:convert' show utf8;
import 'dart:typed_data' show Uint32List;

import 'package:libghostty/libghostty.dart'
    show
        CellIterator,
        CellSemanticContent,
        CellWide,
        GridRef,
        InvalidValueException,
        PaletteColor,
        Position,
        RenderState,
        RgbColor,
        RowIterator,
        Selection,
        Style,
        Terminal;
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('CellIterator', () {
    late Terminal terminal;
    late RenderState renderState;
    late RowIterator rows;
    late CellIterator cells;

    setUp(() {
      terminal = Terminal(cols: 10, rows: 3);
      renderState = RenderState();
      rows = RowIterator();
      cells = CellIterator();
    });

    tearDown(() {
      cells.dispose();
      rows.dispose();
      renderState.dispose();
      terminal.dispose();
    });

    void installSelection() {
      terminal.selection = Selection.fromRefs(
        start: GridRef.at(terminal, const Position(row: 1, col: 1)),
        end: GridRef.at(terminal, const Position(row: 1, col: 3)),
      );
    }

    void bindSelectedRow() {
      renderState.update(terminal);
      rows.reset(renderState);
      expect(rows.next(), isTrue);
      expect(rows.next(), isTrue);
      cells.reset(rows);
    }

    test('contentEnd skips only trailing default cells without moving', () {
      expect(() => cells.contentEnd, throwsStateError);
      terminal.write(utf8.encode('a  界\r\n\x1b[5G\x1b[4m \x1b[0m'));
      renderState.update(terminal);
      rows.reset(renderState);
      expect(rows.next(), isTrue);
      cells.reset(rows);
      expect(cells.contentEnd, 5);
      expect(() => cells.col, throwsStateError);
      expect(cells.next(), isTrue);
      expect(cells.content, 'a');
      cells.select(3);
      expect(cells.contentEnd, 5);
      expect(cells.content, '界');
      expect(cells.next(), isTrue);
      expect(cells.col, 4);
      cells.select(9);
      expect(cells.contentEnd, 5);
      expect(cells.next(), isFalse);

      expect(rows.next(), isTrue);
      cells.reset(rows);
      expect(cells.contentEnd, 5);
      expect(rows.next(), isTrue);
      cells.reset(rows);
      expect(cells.contentEnd, 0);
      expect(cells.next(), isTrue);
      expect(cells.col, 0);
    });

    test('reads require a position and select cannot wrap', () {
      bindSelectedRow();
      expect(() => cells.col, throwsStateError);
      expect(() => cells.isSelected, throwsStateError);
      expect(() => cells.style, throwsStateError);
      expect(() => cells.copyPlainRgb(Uint32List(2)), throwsStateError);
      expect(() => cells.select(65536), throwsA(isA<InvalidValueException>()));
      expect(cells.next(), isTrue);
      expect(cells.col, 0);
    });

    void bindFirstCell() {
      renderState.update(terminal);
      rows.reset(renderState);
      rows.next();
      cells.reset(rows);
      cells.next();
    }

    test('preserves emoji and combining marks when reused', () {
      terminal.write(utf8.encode('🙂e\u0301'));
      bindFirstCell();
      expect(cells.codepoint, 0x1f642);
      expect(cells.content, '🙂');
      expect(cells.wide, CellWide.wide);

      cells.select(2);
      expect(cells.content, 'e\u0301');
      expect(cells.hasHyperlink, isFalse);
      expect(cells.isProtected, isFalse);
      expect(cells.semanticContent, CellSemanticContent.output);

      cells.select(4);
      expect(cells.content, '');

      cells.reset(rows);

      expect(() => cells.codepoint, throwsStateError);

      expect(cells.next(), isTrue);
      expect(cells.codepoint, 0x1f642);
      renderState.update(terminal);

      expect(() => cells.codepoint, throwsStateError);
    });

    test('packed attributes follow the column and the bound row', () {
      terminal.write(
        utf8.encode(
          '\x1b]133;A\x07\x1b[1"q\x1b[31m'
          '\x1b]8;;https://example.com\x1b\\A\x1b]8;;\x1b\\'
          '\x1b[0"q\x1b[0m\x1b]133;C\x07B\r\nC',
        ),
      );
      bindFirstCell();

      void expectPlain() {
        expect(cells.hasHyperlink, isFalse);
        expect(cells.isProtected, isFalse);
        expect(cells.styleId, 0);
        expect(cells.semanticContent, CellSemanticContent.output);
      }

      expect(cells.hasHyperlink, isTrue);
      expect(cells.isProtected, isTrue);
      expect(cells.styleId, isNot(0));
      expect(cells.semanticContent, CellSemanticContent.prompt);
      expect(cells.next(), isTrue);
      expectPlain();
      cells.select(0);
      expect(cells.hasHyperlink, isTrue);
      expect(rows.next(), isTrue);
      expect(() => cells.hasHyperlink, throwsStateError);
      cells.reset(rows);
      expect(cells.next(), isTrue);
      expectPlain();
      expect(cells.content, 'C');
    });

    test('interleaved iterators keep independent style positions', () {
      terminal.write(utf8.encode('\x1b[31mA\x1b[32mB\x1b[33mC\x1b[34mD'));
      bindFirstCell();
      final other = CellIterator();
      try {
        other.reset(rows);
        expect(cells.style.foreground, const PaletteColor(1));
        other.select(2);
        expect(other.style.foreground, const PaletteColor(3));
        expect(cells.next(), isTrue);
        expect(cells.style.foreground, const PaletteColor(2));
        expect(other.next(), isTrue);
        expect(other.style.foreground, const PaletteColor(4));
      } finally {
        other.dispose();
      }
      cells.select(3);
      expect(cells.style.foreground, const PaletteColor(4));
    });

    group('copyPlainRgb', () {
      test('distinguishes default and explicit backgrounds', () {
        terminal.write(
          utf8.encode(
            '\x1b[38;2;255;128;1;48;2;0;0;0mA\x1b[49mB'
            '\x1b[38;2;0;0;0;48;2;255;255;255mC',
          ),
        );
        bindFirstCell();
        final short = Uint32List(1);
        expect(() => cells.copyPlainRgb(short), throwsRangeError);
        expect(short.single, 0);

        final colors = Uint32List(2);
        expect(cells.copyPlainRgb(colors), isTrue);
        expect(colors, [0xffff8001, 0xff000000]);
        expect(cells.style.foreground, const RgbColor(255, 128, 1));
        cells.select(1);
        expect(cells.copyPlainRgb(colors), isTrue);
        expect(colors, [0xffff8001, 0]);
        cells.select(2);
        expect(cells.copyPlainRgb(colors), isTrue);
        rows.next();
        expect(colors, [0xff000000, 0xffffffff]);
      });

      test('leaves palette colors and attributes to style', () {
        terminal.write(
          utf8.encode(
            'A\x1b[31mB\x1b[38;2;1;2;3;48;5;2mC\x1b[49;1mD'
            '\x1b[22;58;2;1;2;3mE\x1b[59;4mF\x1b[24;8mG',
          ),
        );
        bindFirstCell();
        final colors = Uint32List.fromList([1, 2]);
        for (var col = 0; col < 7; col++) {
          cells.select(col);
          expect(cells.copyPlainRgb(colors), isFalse, reason: cells.content);
          expect(colors, [1, 2]);
        }
        expect(cells.style.invisible, isTrue);
      });
    });

    group('style', () {
      test('retained RGB styles survive other reads and a snapshot update', () {
        terminal.write(
          utf8.encode(
            '\x1b[1;3;53m\x1b[4:3m\x1b[38;2;0;128;255m'
            '\x1b[48;2;254;1;127m\x1b[58;2;255;0;192mA'
            '\x1b[0;38;5;241mB',
          ),
        );
        bindFirstCell();
        final first = cells.style;
        expect(cells.next(), isTrue);
        expect(cells.style, const Style(foreground: PaletteColor(241)));

        terminal.write(utf8.encode('\r\x1b[38;2;1;2;3mC'));
        bindFirstCell();
        expect(cells.style, const Style(foreground: RgbColor(1, 2, 3)));
        expect(
          first,
          const Style(
            bold: true,
            italic: true,
            overline: true,
            underline: .curly,
            foreground: RgbColor(0, 128, 255),
            background: RgbColor(254, 1, 127),
            underlineColor: RgbColor(255, 0, 192),
          ),
        );
      });

      test('styles survive many distinct colors and revisiting columns', () {
        terminal.resize(cols: 80, rows: 1);
        final line = List.generate(80, (i) => '\x1b[38;5;${i + 16}mX').join();
        terminal.write(utf8.encode(line));
        bindFirstCell();
        for (var col = 0; col < 80; col++) {
          expect(cells.style.foreground, PaletteColor(col + 16));
          if (col < 79) expect(cells.next(), isTrue);
        }
        for (var col = 79; col >= 0; col--) {
          cells.select(col);
          expect(cells.style.foreground, PaletteColor(col + 16));
        }
      });

      test(
        'reusing a cell iterator never carries styles between terminals',
        () {
          terminal.write(utf8.encode('\x1b[31mA\x1b[32mB\x1b[31mC'));
          bindFirstCell();
          expect(cells.style.foreground, const PaletteColor(1));
          expect(cells.next(), isTrue);
          expect(cells.style.foreground, const PaletteColor(2));
          expect(cells.next(), isTrue);
          expect(cells.style.foreground, const PaletteColor(1));

          final other = Terminal(cols: 10, rows: 3);
          addTearDown(other.dispose);
          final snapshot = RenderState();
          addTearDown(snapshot.dispose);
          other.write(utf8.encode('\x1b[34mA\x1b[35mB'));
          snapshot.update(other);
          rows.reset(snapshot);
          expect(() => cells.style, throwsStateError);
          expect(rows.next(), isTrue);
          cells.reset(rows);
          expect(cells.next(), isTrue);
          expect(cells.style.foreground, const PaletteColor(4));
          expect(cells.next(), isTrue);
          expect(cells.style.foreground, const PaletteColor(5));
        },
      );
    });

    test('select keeps native reads on the current row and column', () {
      terminal.write(
        utf8.encode(
          '\x1b[31mAB\x1b[0m\r\n'
          'abc\x1b[32me\u0301\x1b[34mz\x1b[0m',
        ),
      );
      bindFirstCell();
      expect(cells.style.foreground, const PaletteColor(1));
      expect(rows.next(), isTrue);
      cells.reset(rows);
      cells.select(3);
      expect(cells.content, 'e\u0301');
      expect(cells.style.foreground, const PaletteColor(2));
      expect(cells.next(), isTrue);
      expect(cells.style.foreground, const PaletteColor(4));
      cells.select(0);
      expect(cells.content, 'a');
      cells.select(3);
      expect(cells.content, 'e\u0301');
      expect(cells.style.foreground, const PaletteColor(2));
    });

    test('deferred reads follow the current cell and row lifetime', () {
      terminal.write(utf8.encode('e\u0301abcdefghz\u0308\r\nxy'));
      installSelection();
      bindFirstCell();
      expect(cells.codepoint, 0x65);
      expect(cells.isSelected, isFalse);
      for (var i = 1; i < 10; i++) {
        expect(cells.next(), isTrue);
      }
      expect(cells.codepoint, 0x7a);
      expect(cells.next(), isFalse);
      expect(cells.graphemeLength, 2);
      expect(cells.content, 'z\u0308');
      cells.select(0);
      expect(cells.codepoint, 0x65);
      expect(rows.next(), isTrue);
      expect(() => cells.graphemeLength, throwsStateError);
      expect(() => cells.isSelected, throwsStateError);
      cells.reset(rows);
      expect(cells.next(), isTrue);
      expect(cells.isSelected, isFalse);
      expect(cells.next(), isTrue);
      expect(cells.isSelected, isTrue);
      expect(cells.content, 'y');
      renderState.update(terminal);
      expect(() => cells.isSelected, throwsStateError);
    });

    test('retains combining and supplementary text after disposal', () {
      const combining = 'e\u0301';
      const supplementary = '\u{1D41A}\u0308';
      final marks = '\u0301' * 33;
      final longCluster = 'a$marks';
      final input = utf8.encode('$combining $supplementary $longCluster');
      terminal.write(input);
      bindFirstCell();

      final first = cells.content;
      cells.select(2);
      final second = cells.content;
      cells.select(4);
      expect(cells.graphemeLength, 34);
      final third = cells.content;
      cells.dispose();
      rows.dispose();
      renderState.dispose();
      terminal.dispose();

      expect(first, combining);
      expect(second, supplementary);
      expect(third, longCluster);
    });

    test('independent iterators preserve rows when another row is bound', () {
      final otherRows = RowIterator();
      final otherCells = CellIterator();
      addTearDown(() {
        otherCells.dispose();
        otherRows.dispose();
      });
      terminal.write(utf8.encode('alpha\r\nbravo'));
      renderState.update(terminal);
      rows.reset(renderState);
      expect(rows.next(), isTrue);
      cells.reset(rows);
      otherRows.reset(renderState);
      expect(otherRows.next(), isTrue);
      expect(otherRows.next(), isTrue);
      otherCells.reset(otherRows);
      for (var col = 0; col < 5; col++) {
        expect(cells.next(), isTrue);
        expect(cells.content, 'alpha'[col]);
        expect(otherCells.next(), isTrue);
        expect(otherCells.content, 'bravo'[col]);
      }
      terminal.write(utf8.encode('\x1b[HGAMMA'));
      renderState.update(terminal);
      expect(otherCells.next, throwsStateError);
      rows.reset(renderState);
      expect(rows.next(), isTrue);
      cells.reset(rows);
      for (var col = 0; col < 5; col++) {
        expect(cells.next(), isTrue);
        expect(cells.content, 'GAMMA'[col]);
      }
      otherRows.reset(renderState);
      expect(otherRows.next(), isTrue);
      expect(otherRows.next(), isTrue);
      otherCells.reset(otherRows);
      expect(otherCells.next(), isTrue);
      expect(otherCells.content, 'b');
    });

    test('selection includes both endpoints and leaves empty rows blank', () {
      installSelection();
      bindSelectedRow();
      expect(cells.contentEnd, 0);
      for (var col = 0; col <= 4; col++) {
        cells.select(col);
        expect(cells.isSelected, col >= 1 && col <= 3, reason: 'column $col');
      }
    });

    group('properties', () {
      test('distinguishes plain text from a trailing blank', () {
        terminal.write(utf8.encode('A'));
        bindFirstCell();

        expect(cells.col, 0);
        expect(cells.codepoint, 0x41);
        expect(cells.graphemeLength, 1);
        expect(cells.style.bold, isFalse);
        expect(cells.isProtected, isFalse);
        expect(cells.semanticContent, CellSemanticContent.output);
        expect(cells.backgroundArgb, isNull);
        expect(cells.foregroundArgb, isNull);

        expect(cells.next(), isTrue);
        expect(cells.col, 1);
        expect(cells.codepoint, 0);
        expect(cells.graphemeLength, 0);
      });

      test('reads prompt, input and output as the iterator moves', () {
        terminal.write(
          utf8.encode('\x1b]133;A\x07>\x1b]133;B\x07x\x1b]133;C\x07y'),
        );
        bindFirstCell();
        expect(cells.semanticContent, CellSemanticContent.prompt);
        expect(cells.next(), isTrue);
        expect(cells.semanticContent, CellSemanticContent.input);
        expect(cells.next(), isTrue);
        expect(cells.semanticContent, CellSemanticContent.output);
        cells.select(0);
        expect(cells.semanticContent, CellSemanticContent.prompt);
      });

      test('preserves backgrounds on blank cells with no text style', () {
        terminal.write(
          utf8.encode(
            '\x1b]4;1;#123456\x07'
            '\x1b[41m\x1b[2K'
            '\x1b[2;1H\x1b[48;2;7;8;9m\x1b[2K'
            '\x1b[3;1H\x1b[0m',
          ),
        );
        bindFirstCell();
        expect(cells.hasText, isFalse);
        expect(cells.backgroundArgb, 0xFF123456);
        expect(cells.contentEnd, 10);
        expect(cells.background?.toArgb32, 0xFF123456);

        expect(rows.next(), isTrue);
        cells.reset(rows);
        expect(cells.next(), isTrue);
        expect(cells.hasText, isFalse);
        expect(cells.backgroundArgb, 0xFF070809);
        expect(cells.contentEnd, 10);
        expect(cells.background?.toArgb32, 0xFF070809);

        expect(rows.next(), isTrue);
        cells.reset(rows);
        expect(cells.next(), isTrue);
        expect(cells.hasText, isFalse);
        expect(cells.backgroundArgb, isNull);
        expect(cells.background, isNull);
      });

      test('returns packed ARGB colors', () {
        terminal.write(utf8.encode('\x1b[48;2;255;128;0m\x1b[38;2;0;255;64mY'));
        bindFirstCell();

        expect(cells.hasStyling, isTrue);
        expect(cells.backgroundArgb, 0xFFFF8000);
        expect(cells.foregroundArgb, 0xFF00FF40);
      });
    });

    test(
      'preserves style and graphemes after advancing through plain cells',
      () {
        terminal.write(
          utf8.encode('AB\x1b[1;38;2;7;8;9;48;2;10;11;12me\u0301Z'),
        );
        bindFirstCell();
        expect(cells.content, 'A');
        expect(cells.next(), isTrue);
        expect(cells.content, 'B');
        expect(cells.next(), isTrue);
        expect(cells.graphemeLength, 2);
        expect(cells.content, 'e\u0301');
        expect(cells.style.bold, isTrue);
        expect(cells.foregroundArgb, 0xff070809);
        expect(cells.backgroundArgb, 0xff0a0b0c);
        expect(cells.next(), isTrue);
        expect(cells.content, 'Z');
        expect(cells.style.bold, isTrue);
        expect(cells.foregroundArgb, 0xff070809);
      },
    );

    group('select', () {
      test('keeps the last cell readable after next reports exhaustion', () {
        terminal.write(utf8.encode('ABCDEFGHIJ'));
        bindFirstCell();
        cells.next();
        expect(cells.content, 'B');
        cells.select(5);
        expect(cells.content, 'F');
        expect(cells.next(), isTrue);
        expect(cells.content, 'G');
        cells.select(1);
        expect(cells.next(), isTrue);
        expect(cells.content, 'C');
        cells.select(9);
        expect(cells.next(), isFalse);
        expect(cells.next(), isFalse);
        expect(cells.col, 9);
        expect(cells.content, 'J');
        expect(cells.foregroundArgb, isNull);
      });

      test('out-of-range columns leave the current cell usable', () {
        terminal.write(utf8.encode('AB'));
        bindFirstCell();
        for (final col in [-1, 10, 65535]) {
          expect(
            () => cells.select(col),
            throwsA(isA<InvalidValueException>()),
          );
          expect(cells.col, 0);
          expect(cells.content, 'A');
        }
        expect(cells.next(), isTrue);
        expect(cells.content, 'B');
      });
    });

    test('dispose is idempotent and prevents rebinding', () {
      bindFirstCell();
      cells.dispose();
      expect(cells.dispose, returnsNormally);
      expect(() => cells.codepoint, throwsStateError);
      expect(() => cells.reset(rows), throwsStateError);
    });
  });
}
