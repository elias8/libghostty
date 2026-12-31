import 'dart:typed_data' show Uint8List;

import 'package:libghostty/libghostty.dart'
    show InvalidValueException, Position, Terminal, TrackedGridRef;
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUp(() => testEnvironment);

  group('TrackedGridRef', () {
    late Terminal terminal;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      terminal.write(Uint8List.fromList('Hello'.codeUnits));
    });

    tearDown(() {
      terminal.dispose();
    });

    test('rejects an out of range column', () {
      expect(
        () => TrackedGridRef.at(terminal, const Position(row: 0, col: 80)),
        throwsA(isA<InvalidValueException>()),
      );
    });

    test('reset invalidates the tracked cell and its location', () {
      const position = Position(row: 0, col: 1);
      final tracked = TrackedGridRef.at(terminal, position);
      addTearDown(tracked.dispose);
      expect(tracked.hasValue, isTrue);
      expect(tracked.positionIn(.active), position);
      expect(tracked.snapshot()!.content, 'e');

      terminal.reset();

      expect(tracked.hasValue, isFalse);
      expect(tracked.positionIn(.active), isNull);
      expect(tracked.snapshot(), isNull);
    });

    group('set', () {
      test('moves the tracked position', () {
        final tracked = TrackedGridRef.at(
          terminal,
          const Position(row: 0, col: 0),
        );
        addTearDown(tracked.dispose);

        tracked.set(const Position(row: 0, col: 2));
        final result = tracked.positionIn(.active);

        expect(result, const Position(row: 0, col: 2));
      });

      test('throws for an out of range column', () {
        final tracked = TrackedGridRef.at(
          terminal,
          const Position(row: 0, col: 0),
        );
        addTearDown(tracked.dispose);

        expect(
          () => tracked.set(const Position(row: 0, col: 80)),
          throwsA(isA<InvalidValueException>()),
        );
      });
    });

    test('follows the cell after scrolling', () {
      final scrolled = Terminal(cols: 8, rows: 3);
      addTearDown(scrolled.dispose);
      scrolled.write(Uint8List.fromList('alpha\r\nbravo\r\ncharlie'.codeUnits));
      final tracked = TrackedGridRef.at(
        scrolled,
        const Position(row: 0, col: 0),
      );
      addTearDown(tracked.dispose);

      scrolled.write(Uint8List.fromList('\r\ndelta'.codeUnits));
      final result = tracked.snapshot();

      expect(result!.content, 'a');
    });

    test('loses its value after terminal disposal', () {
      final tracked = TrackedGridRef.at(
        terminal,
        const Position(row: 0, col: 0),
      );
      addTearDown(tracked.dispose);

      terminal.dispose();

      expect(tracked.hasValue, isFalse);
      expect(tracked.snapshot(), isNull);
      expect(tracked.positionIn(.active), isNull);
      expect(
        () => tracked.set(const Position(row: 0, col: 1)),
        throwsStateError,
      );
      expect(tracked.dispose, returnsNormally);
    });

    test('can be disposed twice and rejects subsequent operations', () {
      final tracked = TrackedGridRef.at(
        terminal,
        const Position(row: 0, col: 0),
      );
      addTearDown(tracked.dispose);
      tracked.dispose();
      expect(tracked.dispose, returnsNormally);

      expect(() => tracked.hasValue, throwsStateError);
      expect(() => tracked.positionIn(.active), throwsStateError);
      expect(
        () => tracked.set(const Position(row: 0, col: 1)),
        throwsStateError,
      );
      expect(tracked.snapshot, throwsStateError);
    });
  });
}
