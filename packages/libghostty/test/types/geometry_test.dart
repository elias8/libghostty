import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('Position', () {
    Position create({int row = 1, int col = 2}) => Position(row: row, col: col);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(row: 2)));
      expect(value, isNot(create(col: 3)));
    });

    test('includes row and column in the string representation', () {
      const position = Position(row: 1, col: 2);

      final result = position.toString();

      expect(result, 'Position(row: 1, col: 2)');
    });
  });

  group('MouseEncoderSize', () {
    MouseEncoderSize create({int screenWidth = 800}) => MouseEncoderSize(
      screenWidth: screenWidth,
      screenHeight: 600,
      cellWidth: 8,
      cellHeight: 16,
    );

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(screenWidth: 801)));
    });
  });

  group('Scrollbar', () {
    Scrollbar create({int total = 100}) =>
        Scrollbar(total: total, offset: 10, visible: 24);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(total: 101)));
    });
  });

  group('TerminalGeometry', () {
    TerminalGeometry create({int cols = 80}) =>
        TerminalGeometry(cols: cols, rows: 24, widthPx: 640, heightPx: 384);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(cols: 81)));
    });
  });

  group('TerminalSizeInfo', () {
    TerminalSizeInfo create({int rows = 24}) =>
        TerminalSizeInfo(rows: rows, columns: 80, cellWidth: 8, cellHeight: 16);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(rows: 25)));
    });
  });
}
