import 'package:flterm/src/foundation/cell_range.dart';
import 'package:flterm/src/links/link_settings.dart';
import 'package:flterm/src/links/link_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show Position;

void main() {
  LinkMatch match({
    required Position start,
    required Position end,
    bool hoverOnly = false,
    int priority = 0,
    int sourceOrder = 0,
  }) {
    final range = CellRange(start: start, end: end);
    return LinkMatch(
      priority: priority,
      sourceOrder: sourceOrder,
      hoverOnly: hoverOnly,
      link: ActivatedLink(
        type: LinkType.custom,
        id: 'test',
        text: 'label',
        range: range,
      ),
    );
  }

  group('LinkSnapshot', () {
    test('freezing a hover isolates caller-owned matches', () {
      const range = CellRange(
        start: Position(row: 2, col: 3),
        end: Position(row: 2, col: 5),
      );
      final mutable = <LinkMatch>[];
      final snapshot = LinkSnapshot(mutable, highlighted: range);
      final frozen = snapshot.frozen();
      mutable.add(
        match(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 1),
        ),
      );

      expect(frozen.isHighlighted(range.start), isTrue);
      expect(snapshot.isHighlighted(range.start), isFalse);
      expect(frozen.matches, isEmpty);
      expect(() => frozen.matches.add(mutable.single), throwsUnsupportedError);
    });

    test('row filtering preserves wrapped hits and hover-only matches', () {
      const start = Position(row: 1, col: 3);
      const end = Position(row: 2, col: 1);
      final snapshot = LinkSnapshot([
        match(start: start, end: end, hoverOnly: true),
      ], highlighted: const CellRange(start: start, end: end));
      expect(snapshot.forRow(0).isEmpty, isTrue);
      expect(snapshot.forRow(1).isHighlighted(start), isTrue);
      expect(snapshot.forRow(2).isHighlighted(end), isTrue);
      expect(snapshot.forRow(2).contains(end), isFalse);
      expect(snapshot.forRow(3).isEmpty, isTrue);
    });

    group('contains', () {
      test('contains only cells inside the visible link', () {
        final snapshot = LinkSnapshot([
          match(
            start: const Position(row: 0, col: 0),
            end: const Position(row: 0, col: 4),
          ),
        ]);

        expect(snapshot.contains(const Position(row: 0, col: 2)), isTrue);
        expect(snapshot.contains(const Position(row: 0, col: 5)), isFalse);
      });

      test('returns false for hover-only links before highlight', () {
        final snapshot = LinkSnapshot([
          match(
            start: const Position(row: 0, col: 0),
            end: const Position(row: 0, col: 4),
            hoverOnly: true,
          ),
        ]);

        final result = snapshot.contains(const Position(row: 0, col: 2));

        expect(result, isFalse);
      });
    });

    group('isHighlighted', () {
      test('highlights only the intersection of the hover range and link', () {
        final snapshot = LinkSnapshot(
          [
            match(
              start: const Position(row: 0, col: 0),
              end: const Position(row: 0, col: 4),
            ),
          ],
          highlighted: const CellRange(
            start: Position(row: 0, col: 2),
            end: Position(row: 0, col: 6),
          ),
        );

        expect(snapshot.isHighlighted(const Position(row: 0, col: 1)), isFalse);
        expect(snapshot.isHighlighted(const Position(row: 0, col: 2)), isTrue);
        expect(snapshot.isHighlighted(const Position(row: 0, col: 5)), isFalse);
      });
    });
  });

  group('LinkMatch', () {
    group('resolveOverlaps', () {
      test('keeps the highest-priority overlapping match', () {
        final low = match(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 8),
        );
        final high = match(
          start: const Position(row: 0, col: 4),
          end: const Position(row: 0, col: 6),
          priority: 1,
        );

        final result = LinkMatch.resolveOverlaps([low, high]);

        expect(result, [high]);
      });

      test('keeps non-overlapping matches', () {
        final first = match(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 3),
        );
        final second = match(
          start: const Position(row: 0, col: 5),
          end: const Position(row: 0, col: 8),
        );

        final result = LinkMatch.resolveOverlaps([first, second]);

        expect(result, [first, second]);
      });

      test('prefers the longer match before considering source order', () {
        final short = match(
          start: const Position(row: 0, col: 3),
          end: const Position(row: 0, col: 4),
        );
        final long = match(
          start: const Position(row: 0, col: 2),
          end: const Position(row: 0, col: 5),
          sourceOrder: 1,
        );

        expect(LinkMatch.resolveOverlaps([short, long]), [long]);
      });

      test('keeps earlier source order for otherwise equal matches', () {
        final later = match(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 8),
          sourceOrder: 1,
        );
        final earlier = match(
          start: const Position(row: 0, col: 0),
          end: const Position(row: 0, col: 8),
        );

        final result = LinkMatch.resolveOverlaps([later, earlier]);

        expect(result, [earlier]);
      });
    });
  });
}
