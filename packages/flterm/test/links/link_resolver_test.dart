import 'dart:convert';

import 'package:flterm/src/foundation/cell_range.dart';
import 'package:flterm/src/links/link_resolver.dart';
import 'package:flterm/src/links/link_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart'
    show CellIterator, Position, RenderState, RowIterator, Terminal;

import '../support/web.dart';

void main() {
  setUpWebTerminal();

  group('LinkContext', () {
    late Terminal terminal;
    late LinkContext context;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 5);
      context = LinkContext(terminal: terminal, rows: 5, cols: 80);
    });

    tearDown(() => terminal.dispose());

    void write(String text) {
      terminal.write(utf8.encode(text));
    }

    ActivatedLink? linkAt(int col, {LinkSettings? settings}) {
      return context.linkAt(
        Position(row: 0, col: col),
        settings ?? const LinkSettings(types: {LinkType.text}),
      );
    }

    group('linkAt', () {
      test('wrapped OSC 8 offsets skip wide tails and trimmed blanks', () {
        final small = Terminal(cols: 8, rows: 4);
        addTearDown(small.dispose);
        const uri = 'https://example.test';
        const open = '\x1b]8;;$uri\x07';
        const close = '\x1b]8;;\x07';
        small.write(
          utf8.encode(
            'plain\r\nabc😀${open}defgh${close}x\r\n'
            'z$open   $close',
          ),
        );
        const settings = LinkSettings(types: {LinkType.osc8});
        final viewport = LinkContext(terminal: small, rows: 4, cols: 8);
        final snapshot = viewport.buildSnapshot(settings);
        final link = snapshot.matches.single.link;
        expect(link.type, LinkType.osc8);
        expect(link.id, isNull);
        expect(link.text, 'defgh');
        expect(
          link.range,
          const CellRange(
            start: Position(row: 1, col: 5),
            end: Position(row: 2, col: 1),
          ),
        );
        expect(link.uri, Uri.parse(uri));
        expect(viewport.linkAt(const Position(row: 2, col: 0), settings), link);
        final stale = LinkContext(
          terminal: small,
          rows: 6,
          cols: 10,
        ).buildSnapshot(settings);
        expect(stale.matches.map((match) => match.link.text), ['def', 'gh']);
      });

      test('both halves of a wide glyph activate and highlight its link', () {
        write('a\x1b]8;;https://example.test\x07界\x1b]8;;\x07!');
        final link = linkAt(1, settings: const LinkSettings())!;
        expect(link.text, '界');
        expect(linkAt(2, settings: const LinkSettings()), link);
        expect(link.range.end, const Position(row: 0, col: 2));
        expect(linkAt(3, settings: const LinkSettings()), isNull);
      });

      test('wide glyph wrap padding is absent from custom link text', () {
        final small = Terminal(cols: 4, rows: 2);
        addTearDown(small.dispose);
        small.write(utf8.encode('abc界'));
        final settings = LinkSettings(
          types: const {LinkType.custom},
          rules: [LinkRule(id: 'wide', pattern: RegExp('abc界'))],
        );
        final link = LinkContext(
          terminal: small,
          rows: 2,
          cols: 4,
        ).linkAt(const Position(row: 1, col: 1), settings);
        expect(link?.text, 'abc界');
        expect(link?.range.end, const Position(row: 1, col: 1));
      });

      test(
        'concealed cells cannot activate or contribute to link captures',
        () {
          write(
            'A\x1b[8m\x1b]8;;https://hidden.test\x07界\x1b]8;;\x07'
            ' https://secret.test\x1b[28m B https://public.test',
          );
          final settings = LinkSettings(
            rules: [LinkRule(id: 'capture', pattern: RegExp('A(.*)B'))],
          );
          final state = RenderState();
          final rows = RowIterator();
          final cells = CellIterator();
          addTearDown(state.dispose);
          addTearDown(rows.dispose);
          addTearDown(cells.dispose);
          state.update(terminal);
          final snapshot = context.buildSnapshot(
            settings,
            frame: (state: state, rows: rows, cells: cells),
          );
          final link = snapshot.matches.single.link;
          expect(link.text, 'https://public.test');
          expect(linkAt(link.range.start.col, settings: settings), link);
          for (final col in [0, 1, 2, 6]) {
            expect(linkAt(col, settings: settings), isNull);
          }
        },
      );

      test(
        'concealed suffixes cannot turn a URL prefix into a different link',
        () {
          write('https://example.test/\x1b[8mhidden\x1b[28m public');
          expect(linkAt(1), isNull);
        },
      );

      test('resolves URLs with built-in text detection', () {
        write('open https://example.test/path.');

        final link = linkAt(7)!;

        expect(link.type, LinkType.text);
        expect(link.id, isNull);
        expect(link.text, 'https://example.test/path');
        expect(link.uri, Uri.parse('https://example.test/path'));
      });

      for (final path in [
        '.',
        './lib/main.dart:12:4',
        './.git/logs/refs/heads/backup',
        r'.\.git\logs\refs\heads\backup',
        r'C:\Project\app\main.dart:12:4',
        r'$PWD/main.dart',
      ]) {
        test('preserves the path $path without inferring a URI', () {
          write(path);
          final link = linkAt(0)!;
          expect(link.type, LinkType.text);
          expect(link.text, path);
          expect(link.uri, isNull);
        });
      }

      test('retains the host of a file URI', () {
        write('file://remote.example/work/app.dart');
        final link = linkAt(2)!;
        expect(link.uri, Uri.parse('file://remote.example/work/app.dart'));
      });

      test('resolves relative file paths before following prose', () {
        write('./lib/main.dart is mentioned');

        final link = linkAt(2)!;

        expect(link.text, './lib/main.dart');
        expect(link.range.end, const Position(row: 0, col: 14));
        expect(linkAt(16), isNull);
      });

      test('resolves spaced relative file path segments', () {
        write('../test folder/file.txt next');

        final link = linkAt(3)!;

        expect(link.text, '../test folder/file.txt');
      });

      test('preserves unmatched optional groups in custom links', () {
        write('failed ISSUE-123');

        final link = linkAt(
          10,
          settings: LinkSettings(
            types: const {LinkType.text, LinkType.custom},
            rules: [
              LinkRule(id: 'issue', pattern: RegExp(r'ISSUE-(\d+)(?:-(\w+))?')),
            ],
          ),
        )!;

        expect(link.type, LinkType.custom);
        expect(link.id, 'issue');
        expect(link.text, 'ISSUE-123');
        expect(link.captureGroups, ['123', null]);
      });

      test(
        'prefers higher-priority custom matches over built-in text links',
        () {
          write('https://example.test/issue/123');

          final link = linkAt(
            10,
            settings: LinkSettings(
              rules: [
                LinkRule(
                  id: 'issue-url',
                  pattern: RegExp(r'https://example\.test/issue/(\d+)'),
                  priority: 10,
                ),
              ],
            ),
          )!;

          expect(link.type, LinkType.custom);
          expect(link.id, 'issue-url');
          expect(link.captureGroups, ['123']);
        },
      );

      test('does not scan beyond the visible grid dimensions', () {
        write('https://example.test');

        final link = LinkContext(terminal: terminal, rows: 0, cols: 80).linkAt(
          const Position(row: 0, col: 1),
          const LinkSettings(types: {LinkType.text}),
        );

        expect(link, isNull);
      });
    });

    group('buildSnapshot', () {
      test('frame offsets survive a wrap, interior blanks and a wide tail', () {
        final grid = Terminal(cols: 8, rows: 4);
        final state = RenderState();
        final rows = RowIterator();
        final cells = CellIterator();
        addTearDown(grid.dispose);
        addTearDown(state.dispose);
        addTearDown(rows.dispose);
        addTearDown(cells.dispose);
        grid.write(utf8.encode('head\r\n123456a  b\r\n界x\x1b[2Cy'));
        state.update(grid);
        final settings = LinkSettings(
          types: const {LinkType.custom},
          rules: [LinkRule(id: 'blanks', pattern: RegExp('a  b|x  y'))],
        );
        final painted = LinkContext(terminal: grid, rows: 4, cols: 8)
            .buildSnapshot(
              settings,
              frame: (state: state, rows: rows, cells: cells),
            );
        expect(painted.matches.map((match) => match.link.range), const [
          CellRange(
            start: Position(row: 1, col: 6),
            end: Position(row: 2, col: 1),
          ),
          CellRange(
            start: Position(row: 3, col: 2),
            end: Position(row: 3, col: 5),
          ),
        ]);
      });

      test('painted links match hit tests across wrapped clusters', () {
        final grid = Terminal(cols: 12, rows: 4);
        final state = RenderState();
        final rows = RowIterator();
        final cells = CellIterator();
        addTearDown(grid.dispose);
        addTearDown(state.dispose);
        addTearDown(rows.dispose);
        addTearDown(cells.dispose);
        grid.write(
          utf8.encode(
            'abc\x1b]8;;https://a.test\x07e\u0301😀界\x1b]8;;\x07\r\n'
            'see https://example.com\r\n./src/a.dart',
          ),
        );
        state.update(grid);
        const settings = LinkSettings();
        final viewport = LinkContext(terminal: grid, rows: 4, cols: 12);
        final live = viewport.buildSnapshot(settings);
        final painted = viewport.buildSnapshot(
          settings,
          frame: (state: state, rows: rows, cells: cells),
        );
        expect(live.matches, hasLength(3));
        expect(painted, live);
      });

      test('highlighting stops at the end of each matched link', () {
        write('https://a.test ISSUE-123 tail');
        final settings = LinkSettings(
          rules: [LinkRule(id: 'issue', pattern: RegExp(r'ISSUE-\d+'))],
        );
        final snapshot = context
            .buildSnapshot(settings)
            .withHighlighted(
              const CellRange(
                start: Position(row: 0, col: 0),
                end: Position(row: 0, col: 79),
              ),
            );
        expect(snapshot.isHighlighted(const Position(row: 0, col: 13)), isTrue);
        expect(
          snapshot.isHighlighted(const Position(row: 0, col: 14)),
          isFalse,
        );
        const issue = Position(row: 0, col: 23);
        expect(snapshot.contains(issue), isFalse);
        expect(snapshot.isHighlighted(issue), isTrue);
        expect(
          snapshot.isHighlighted(const Position(row: 0, col: 24)),
          isFalse,
        );
      });
    });
  });
}
