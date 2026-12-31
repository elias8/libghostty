import 'dart:convert';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('Search', () {
    late Terminal terminal;
    late Search search;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      search = Search(terminal);
    });

    tearDown(() {
      search.dispose();
      terminal.dispose();
    });

    group('dispose', () {
      test('is idempotent and rejects operations afterward', () {
        search.dispose();

        expect(search.dispose, returnsNormally);
        expect(() => search.matches, throwsStateError);
        expect(() => search.needle, throwsStateError);
        expect(() => search.selectedIndex, throwsStateError);
        expect(() => search.selectedMatch, throwsStateError);
        expect(() => search.selectScroll, throwsStateError);
        expect(() => search.selectScroll = SearchScroll.none, throwsStateError);
        expect(() => search.status, throwsStateError);
        expect(() => search.totalMatches, throwsStateError);
        expect(() => search.viewportMatches, throwsStateError);
        expect(search.feed, throwsStateError);
        expect(search.run, throwsStateError);
        expect(search.selectNext, throwsStateError);
        expect(search.selectPrevious, throwsStateError);
        expect(() => search.setNeedle('hello'), throwsStateError);
        expect(search.tick, throwsStateError);
      });

      test('succeeds after terminal disposal', () {
        terminal.dispose();

        expect(search.run, throwsStateError);
        expect(search.dispose, returnsNormally);
      });
    });

    test('finds matches after running the search', () {
      terminal.write(utf8.encode('hello world hello'));

      search.setNeedle('hello');
      search.run();

      expect(search.status, SearchStatus.complete);
      expect(search.totalMatches, 2);
      expect(search.matches, hasLength(2));
      expect(search.viewportMatches, hasLength(2));
    });

    group('after a completed search', () {
      final text = utf8.encode('hello ');

      setUp(() {
        terminal.write(text);
        search.setNeedle('hello');
        search.run();
      });

      test('keeps results after selection and color changes', () {
        terminal.selection = terminal.selectAll();
        terminal.background = const RgbColor(1, 2, 3);

        expect(search.status, SearchStatus.complete);
        expect(search.matches, hasLength(1));
      });

      test('rejects stale match locations until the next feed', () {
        terminal.write(text);

        expect(search.status, SearchStatus.feedRequired);
        expect(search.tick(), SearchStatus.feedRequired);
        expect(() => search.matches, throwsStateError);
        expect(() => search.viewportMatches, throwsStateError);
        expect(() => search.selectedMatch, throwsStateError);
        search.feed();
        expect(search.totalMatches, 2);
      });

      for (final forward in [true, false]) {
        test(
          '${forward ? 'selectNext' : 'selectPrevious'} refreshes after output',
          () {
            terminal.write(text);

            if (forward) {
              search.selectNext();
            } else {
              search.selectPrevious();
            }

            expect(search.totalMatches, 2);
            expect(search.selectedMatch?.format(), 'hello');
            expect(search.matches, hasLength(2));
          },
        );
      }

      test('ignores new output after clearing the query', () {
        search.setNeedle(null);

        terminal.write(text);

        expect(search.status, SearchStatus.complete);
      });
    });

    test('scrolling to a match returns fresh grid references', () {
      terminal.write(utf8.encode('needle\r\n${'line\r\n' * 32}'));
      search.setNeedle('needle');
      search.run();
      final old = search.matches.single;
      expect(terminal.scrollbar.offset, greaterThan(0));

      search.selectNext();

      expect(terminal.scrollbar.offset, 0);
      expect(old.format, throwsStateError);
      expect(search.selectedMatch?.format(), 'needle');
    });

    test('selects matches and exposes the selected range', () {
      terminal.write(utf8.encode('hello world hello'));

      search.setNeedle('hello');
      search.run();
      search.selectNext();

      expect(search.selectedIndex, 0);
      expect(search.selectedMatch, isNotNull);
      expect(
        search.selectedMatch!.end.positionIn(PointTag.active)!.col,
        greaterThan(0),
      );
    });
  });
}
