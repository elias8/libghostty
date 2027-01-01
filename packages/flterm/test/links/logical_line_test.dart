import 'dart:convert';

import 'package:flterm/src/foundation/cell_range.dart';
import 'package:flterm/src/links/logical_line.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show Position, Terminal;

void main() {
  group('LogicalLine', () {
    test('UTF-16 offsets inside clusters select their entire wrapped cell', () {
      const wide = Position(row: 1, col: 6);
      const accent = Position(row: 2, col: 0);
      const next = Position(row: 2, col: 1);
      final logical = LogicalLine(
        '😀e\u0301x',
        const [wide, accent, next],
        const [null, null, null],
        const [2, 4, 5],
      );

      expect(
        logical.rangeForOffsets(1, 3),
        const CellRange(start: wide, end: accent),
      );
      expect(
        logical.rangeForOffsets(3, 4),
        const CellRange(start: accent, end: accent),
      );
      expect(
        logical.rangeForOffsets(4, 5),
        const CellRange(start: next, end: next),
      );
      expect(logical.textForCellRange(0, 1), '😀e\u0301');
    });

    test('visible offsets follow cells, not columns or UTF-16 units', () {
      final term = Terminal(cols: 12, rows: 2);
      addTearDown(term.dispose);
      term.write(utf8.encode('界a  \r\nabc😀e\u0301z '));
      final lines = LogicalLine.visible(term, rows: 3, cols: 12);
      expect(lines.map((line) => line.text), ['界a', 'abc😀e\u0301z']);
      expect(
        lines.first.rangeForOffsets(1, 2)?.start,
        const Position(row: 0, col: 2),
      );
      expect(lines.last.textForCellRange(2, 5), 'c😀e\u0301z');
      expect(
        lines.last.rangeForOffsets(4, 7),
        const CellRange(
          start: Position(row: 1, col: 3),
          end: Position(row: 1, col: 5),
        ),
      );
    }, tags: 'ffi');

    test('single-unit cells map directly to text offsets', () {
      const start = Position(row: 0, col: 3);
      const end = Position(row: 0, col: 4);
      final line = LogicalLine('abc', const [
        Position(row: 0, col: 2),
        start,
        end,
      ], const []);

      const range = CellRange(start: start, end: end);
      expect(line.rangeForOffsets(1, 3), range);
      expect(line.rangeForCellRange(1, 2), range);
      expect(line.textForCellRange(1, 2), 'bc');
    });
  });
}
