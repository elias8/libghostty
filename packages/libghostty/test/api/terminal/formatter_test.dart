import 'dart:convert';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('Formatter', () {
    test('preserves selected Unicode text across different output sizes', () {
      final terminal = Terminal(cols: 96, rows: 60);
      addTearDown(terminal.dispose);
      final lines = List.filled(60, 'x' * 80);
      terminal.write(utf8.encode(lines.join('\r\n')));
      final selected = Formatter(
        terminal: terminal,
        format: .plain,
        trim: true,
        selection: terminal.selectAll(),
      );
      addTearDown(selected.dispose);
      final large = selected.format();
      expect(large, lines.join('\n'));

      final small = Terminal(cols: 8, rows: 1);
      addTearDown(small.dispose);
      const text = 'e\u0301😀';
      small.write(utf8.encode(text));
      final selection = small.selectAll()!;
      final retained = selection.format();
      expect(selected.format(), large);
      expect(retained, text);
      expect(selection.format(), text);
      expect(large, lines.join('\n'));
    });

    test('formats empty, single ASCII and multibyte output after updates', () {
      final terminal = Terminal(cols: 8, rows: 1);
      addTearDown(terminal.dispose);
      final formatter = Formatter(
        terminal: terminal,
        format: FormatterFormat.plain,
        trim: true,
      );
      addTearDown(formatter.dispose);
      for (final text in ['', 'A', '~', 'é', '€', '😀', 'Z', '']) {
        terminal.write(utf8.encode('\x1b[2J\x1b[H$text'));
        expect(formatter.format(), text);
      }
    });

    group('format', () {
      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
      });

      tearDown(() {
        terminal.dispose();
      });

      test('returns terminal content for plain format', () {
        terminal.write(utf8.encode('Hello World'));
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.plain,
        );
        addTearDown(formatter.dispose);

        final result = formatter.format();
        expect(result, contains('Hello World'));
      });

      test('limits plain output to the selected cells', () {
        terminal.write(utf8.encode('ABCDE\r\nFGHIJ'));
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          selection: Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 0)),
            end: GridRef.at(terminal, const Position(row: 0, col: 2)),
          ),
        );
        addTearDown(formatter.dispose);

        expect(formatter.format(), 'ABC');
      });

      test('preserves escape sequences for vt format', () {
        terminal.write(utf8.encode('\x1b[1mBold\x1b[0m'));
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.vt,
        );
        addTearDown(formatter.dispose);

        final result = formatter.format();
        expect(result, contains('Bold'));
        expect(result, contains('\x1b['));
      });

      test('restricts HTML link targets and encodes non-ASCII URLs', () {
        terminal.write(
          utf8.encode(
            '\x1b]8;;custom:opaque\x1b\\Hidden target\x1b]8;;\x1b\\ '
            '\x1b]8;;https://example.com/café\x1b\\Allowed link\x1b]8;;\x1b\\',
          ),
        );
        final formatter = Formatter(terminal: terminal, format: .html);
        addTearDown(formatter.dispose);

        final result = formatter.format();
        expect(result, contains('href="#">Hidden target</a>'));
        expect(
          result,
          contains('href="https://example.com/caf%C3%A9">Allowed link</a>'),
        );
      });

      test('strips trailing whitespace only when trim is true', () {
        final screen = Terminal(cols: 5, rows: 2);
        addTearDown(screen.dispose);
        screen.write(utf8.encode('Hi   \r\nThere'));

        final plain = Formatter(terminal: screen, format: .plain);
        addTearDown(plain.dispose);
        final trimmed = Formatter(terminal: screen, format: .plain, trim: true);
        addTearDown(trimmed.dispose);

        expect(plain.format(), 'Hi   \nThere');
        expect(trimmed.format(), 'Hi\nThere');
      });

      test('includes CUP sequence for cursor extra', () {
        terminal.write(utf8.encode('Hi\x1b[3;7H'));
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.vt,
          extra: const FormatterExtra(cursor: true),
        );
        addTearDown(formatter.dispose);

        final result = formatter.format();
        expect(result, contains('\x1b[3;7H'));
      });

      test('includes additional state for all extras', () {
        terminal.write(utf8.encode('Hi'));
        final withoutExtras = Formatter(
          terminal: terminal,
          format: FormatterFormat.vt,
        );
        final withExtras = Formatter(
          terminal: terminal,
          format: FormatterFormat.vt,
          extra: const FormatterExtra.all(),
        );
        addTearDown(withoutExtras.dispose);
        addTearDown(withExtras.dispose);

        final basic = withoutExtras.format();
        final full = withExtras.format();
        expect(full.length, greaterThan(basic.length));
      });

      test('tracks selected cells across writes, scrolling and resize', () {
        final terminal = Terminal(cols: 8, rows: 3);
        addTearDown(terminal.dispose);
        terminal.write(utf8.encode('alpha\r\nbravo\r\ncharlie'));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 4)),
        );
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          trim: true,
          selection: selection,
        );
        addTearDown(formatter.dispose);
        expect(formatter.format(), 'alpha');

        terminal.write(utf8.encode('\r\ndelta'));
        expect(formatter.format(), 'alpha');
        terminal.resize(cols: 10, rows: 3, cellWidthPx: 8, cellHeightPx: 16);
        expect(formatter.format(), 'alpha');
      });

      test('reads changed content at tracked selection endpoints', () {
        terminal.write(utf8.encode('Hello'));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 4)),
        );
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          trim: true,
          selection: selection,
        );
        addTearDown(formatter.dispose);
        expect(formatter.format(), 'Hello');
        terminal.write(utf8.encode('\x1b[HWorld'));
        expect(formatter.format(), 'World');
        expect(formatter.format(), 'World');
      });

      test('rejects selection after reset discards tracked endpoints', () {
        terminal.write(utf8.encode('Hello'));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 4)),
        );
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          selection: selection,
        );
        addTearDown(formatter.dispose);
        expect(formatter.format(), contains('Hello'));
        terminal.reset();
        expect(formatter.format, throwsStateError);
      });

      test('rejects selection while another screen is active', () {
        terminal.write(utf8.encode('Hello'));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 4)),
        );
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          trim: true,
          selection: selection,
        );
        addTearDown(formatter.dispose);
        terminal.write(utf8.encode('\x1b[?1049h'));
        expect(formatter.format, throwsStateError);
        terminal.write(utf8.encode('\x1b[?1049l'));
        expect(formatter.format(), 'Hello');
      });

      test('disposes tracked selection after terminal disposal', () {
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 1)),
        );
        final formatter = Formatter(
          terminal: terminal,
          format: .plain,
          selection: selection,
        );
        terminal.dispose();
        expect(formatter.format, throwsStateError);
        expect(formatter.dispose, returnsNormally);
        expect(formatter.dispose, returnsNormally);
      });

      test('rejects a selection from another terminal', () {
        final other = Terminal(cols: 8, rows: 2);
        addTearDown(other.dispose);
        final selection = Selection.fromRefs(
          start: GridRef.at(other, const Position(row: 0, col: 0)),
          end: GridRef.at(other, const Position(row: 0, col: 1)),
        );
        expect(
          () => Formatter(
            terminal: terminal,
            format: .plain,
            selection: selection,
          ),
          throwsArgumentError,
        );
      });

      test('rejects formatting after its terminal is disposed', () {
        terminal.write(utf8.encode('owned content'));
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.plain,
          trim: true,
        );
        addTearDown(formatter.dispose);
        expect(formatter.format(), contains('owned content'));

        terminal.dispose();

        expect(formatter.format, throwsStateError);
      });
    });

    group('dispose', () {
      test('is idempotent', () {
        final terminal = Terminal(cols: 80, rows: 24);
        addTearDown(terminal.dispose);
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.plain,
        );
        addTearDown(formatter.dispose);

        formatter.dispose();

        expect(formatter.dispose, returnsNormally);
      });

      test('throws StateError when formatting after disposal', () {
        final terminal = Terminal(cols: 80, rows: 24);
        addTearDown(terminal.dispose);
        final formatter = Formatter(
          terminal: terminal,
          format: FormatterFormat.plain,
        );
        addTearDown(formatter.dispose);
        formatter.dispose();

        expect(formatter.format, throwsStateError);
      });
    });
  });
}
