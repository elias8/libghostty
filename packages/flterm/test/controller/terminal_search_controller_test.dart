import 'dart:convert';

import 'package:flterm/flterm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show SearchScroll, Terminal;

import '../support/web.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpWebTerminal();

  testWidgets('earlier terminal listeners see no matches after reset', (
    tester,
  ) async {
    final terminal = Terminal(cols: 80, rows: 24);
    addTearDown(terminal.dispose);
    terminal.write(utf8.encode('hello world hello'));

    late final TerminalSearchController search;
    final counts = <int>[];
    terminal.addListener(() => counts.add(search.totalMatches));
    search = TerminalSearchController(terminal: terminal)..search('hello');
    addTearDown(search.dispose);
    expect(search.totalMatches, 2);

    terminal.reset();
    expect(counts, [0]);
    await tester.pumpAndSettle();
    expect(search.totalMatches, 0);
  });

  group('TerminalSearchController', () {
    late Terminal terminal;
    late TerminalSearchController search;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      search = TerminalSearchController(terminal: terminal);
    });

    tearDown(() {
      search.dispose();
      terminal.dispose();
    });

    test('has no query and uses the default scroll policy', () {
      expect(search.query, isNull);
      expect(search.isSearching, isFalse);
      expect(search.totalMatches, 0);
      expect(search.selectedIndex, isNull);
      expect(search.selectedMatch, isNull);
      expect(search.viewportMatches, isEmpty);
      expect(search.scrollPolicy, SearchScroll.ifNeeded);
    });

    group('search', () {
      testWidgets('hides stale results until new output is searched', (
        tester,
      ) async {
        terminal.write(utf8.encode('hello world hello'));

        search.search('hello');
        await tester.pumpAndSettle();

        expect(search.query, 'hello');
        expect(search.isSearching, isFalse);
        expect(search.totalMatches, 2);
        expect(search.viewportMatches, hasLength(2));
        search.next();
        expect(search.selectedMatch, isNotNull);

        terminal.write(utf8.encode(' hello'));

        expect(search.isSearching, isTrue);
        expect(search.viewportMatches, isEmpty);
        expect(search.selectedMatch, isNull);
        await tester.pumpAndSettle();
        expect(search.totalMatches, 3);
      });

      testWidgets('resubmitting a query includes pending output', (
        tester,
      ) async {
        terminal.write(utf8.encode('hello'));
        search.search('hello');
        await tester.pumpAndSettle();
        terminal.write(utf8.encode(' hello'));
        search.search('HELLO');
        await tester.pumpAndSettle();
        expect(search.totalMatches, 2);
      });

      testWidgets('clears an empty query', (tester) async {
        terminal.write(utf8.encode('hello'));
        search.search('hello');
        await tester.pumpAndSettle();

        terminal.write(utf8.encode(' more'));
        search.search('');
        await tester.pump();

        expect(search.query, isNull);
        expect(search.viewportMatches, isEmpty);
      });

      testWidgets('keeps visible matches stable while deleting the query', (
        tester,
      ) async {
        terminal.write(utf8.encode('hello hello'));
        search.search('hello');
        await tester.pumpAndSettle();
        final matchCounts = <int>[];
        search.addListener(
          () => matchCounts.add(search.viewportMatches.length),
        );

        search.search('hell');
        search.search('hel');
        search.search('');
        await tester.pumpAndSettle();

        expect(matchCounts, [2, 2, 0]);
      });

      testWidgets('keeps the selected match when only the query case changes', (
        tester,
      ) async {
        terminal.write(utf8.encode('hello hello hello'));
        search.search('hello');
        await tester.pumpAndSettle();

        search.next();
        expect(search.selectedIndex, 0);
        search.next();
        expect(search.selectedIndex, 1);

        search.search('HELLO');
        expect(search.selectedIndex, 1);
        await tester.pumpAndSettle();
        expect(search.selectedIndex, 1);

        search.previous();
        expect(search.selectedIndex, 0);
      });

      testWidgets('tracks results independently across terminal screens', (
        tester,
      ) async {
        terminal.write(utf8.encode('primary'));
        search.search('primary');
        await tester.pumpAndSettle();
        expect(search.totalMatches, 1);

        terminal.write(utf8.encode('\x1b[?1049h'));
        await tester.pumpAndSettle();
        expect(search.totalMatches, 0);

        terminal.write(utf8.encode('\x1b[?1049l'));
        await tester.pumpAndSettle();
        expect(search.totalMatches, 1);
      });

      testWidgets('never returns pre-resize ranges after the grid reflows', (
        tester,
      ) async {
        terminal.write(utf8.encode('prefix hello suffix'));
        search.search('hello');
        await tester.pumpAndSettle();
        expect(search.viewportMatches.single.format(), 'hello');

        terminal.resize(cols: 9, rows: 8);
        expect(search.viewportMatches, isEmpty);
        expect(search.selectedMatch, isNull);
        await tester.pumpAndSettle();

        expect(search.totalMatches, 1);
        expect(search.viewportMatches.single.format(unwrap: true), 'hello');
      });

      testWidgets('keeps results valid when only selection changes', (
        tester,
      ) async {
        terminal.write(utf8.encode('hello world hello'));
        search.search('hello');
        await tester.pumpAndSettle();

        terminal.selection = terminal.selectAll();

        expect(search.isSearching, isFalse);
        expect(search.totalMatches, 2);
      });
    });

    group('next and previous', () {
      void writeHistory() {
        terminal.scrollbackMaxBytes = 32 * 1024 * 1024;
        terminal.write(utf8.encode('hit in history\r\n' * 6000 + 'hit here'));
        expect(terminal.scrollbackRows, greaterThan(5900));
      }

      testWidgets('navigates in order without finishing a long scan inline', (
        tester,
      ) async {
        writeHistory();
        search.scrollPolicy = SearchScroll.none;
        search.search('hit');
        final visibleCounts = <int>[];
        search.addListener(
          () => visibleCounts.add(search.viewportMatches.length),
        );

        search.next();
        search.next();
        expect(search.isSearching, isTrue);
        expect(search.selectedIndex, isNull);
        await tester.pumpAndSettle();

        expect(search.totalMatches, 6001);
        expect(search.selectedIndex, 1);
        expect(visibleCounts, isNotEmpty);
        expect(visibleCounts, everyElement(greaterThan(0)));
      });

      testWidgets('pending navigation does not cross query boundaries', (
        tester,
      ) async {
        writeHistory();
        search.search('hit');
        search.next();
        search.search('here');
        await tester.pumpAndSettle();

        expect(search.selectedIndex, isNull);
        expect(search.totalMatches, 1);
      });

      testWidgets('refreshes highlights after scrolling and navigation', (
        tester,
      ) async {
        final lines = 'other line\r\n' * 1000;
        terminal.write(utf8.encode('target\r\n$lines'));
        search.search('target');
        await tester.pumpAndSettle();
        expect(search.totalMatches, 1);
        expect(search.viewportMatches, isEmpty);

        terminal.scrollToTop();
        expect(search.viewportMatches, hasLength(1));
        terminal.scrollToBottom();
        expect(search.viewportMatches, isEmpty);

        final bottom = terminal.scrollbar.offset;
        search.scrollPolicy = SearchScroll.none;
        search.next();
        expect(search.selectedIndex, 0);
        expect(search.selectedMatch?.format(), 'target');
        expect(terminal.scrollbar.offset, bottom);
        expect(search.viewportMatches, isEmpty);

        search.scrollPolicy = SearchScroll.ifNeeded;
        search.next();
        expect(search.viewportMatches.single, search.selectedMatch);
        await tester.pumpAndSettle();
      });

      testWidgets('refreshes content changed by an owner during navigation', (
        tester,
      ) async {
        final lines = 'scrollback filler\r\n' * 60;
        terminal.write(utf8.encode('hello\r\n$lines'));
        search.search('hello');
        await tester.pumpAndSettle();
        expect(search.totalMatches, 1);

        final viewport = terminal.scrollbar.offset;
        var reset = false;
        terminal.addListener(() {
          if (reset || terminal.scrollbar.offset == viewport) return;
          reset = true;
          terminal.reset();
        });
        search.next();

        expect(reset, isTrue);
        expect(search.selectedMatch, isNull);
        await tester.pumpAndSettle();
        expect(search.totalMatches, 0);
        expect(search.isSearching, isFalse);
      });
    });

    testWidgets(
      'disposal cancels pending work and leaves the terminal usable',
      (tester) async {
        search.search('hello');
        terminal.write(utf8.encode('hello'));
        search.dispose();
        await tester.pump();

        expect(() => search.query, throwsStateError);
        expect(
          () => terminal.write(utf8.encode('still live')),
          returnsNormally,
        );
      },
    );
  });
}
