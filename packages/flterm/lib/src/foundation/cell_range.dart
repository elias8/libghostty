import 'package:flutter/foundation.dart' show immutable, internal;
import 'package:libghostty/libghostty.dart' show GridRef, Position, Selection;

/// An inclusive range of viewport cells, ordered by row and then column.
/// A range whose [end] precedes its [start] is empty.
@immutable
final class const CellRange({
  /// First viewport cell in the range.
  required final Position start,

  /// Last viewport cell in the range.
  required final Position end,
}) {
  @override
  int get hashCode => Object.hash(start, end);

  @override
  bool operator ==(Object other) =>
      other is CellRange && start == other.start && end == other.end;

  /// Whether both endpoints are on the same row.
  bool get isSingleRow => start.row == end.row;

  /// Whether [position] falls in this range.
  bool contains(Position position) {
    return start.compareTo(position) <= 0 && position.compareTo(end) <= 0;
  }

  /// Whether this range and [other] share a cell.
  bool overlaps(CellRange other) {
    if (start.compareTo(end) > 0 || other.start.compareTo(other.end) > 0) {
      return false;
    }
    return start.compareTo(other.end) <= 0 && other.start.compareTo(end) <= 0;
  }
}

extension on Position {
  int compareTo(Position other) {
    final byRow = row.compareTo(other.row);
    return byRow != 0 ? byRow : col.compareTo(other.col);
  }
}

/// Projects a selection into clipped viewport rows and exclusive column ends.
@internal
@immutable
final class const ViewportSelection._(
  final int firstRow,
  final int lastRow,
  final int _firstStart,
  final int _lastEnd,
  final int _middleStart,
  final int _middleEnd,
) {
  int endColumn(int row) => row == lastRow ? _lastEnd : _middleEnd;

  int startColumn(int row) => row == firstRow ? _firstStart : _middleStart;

  static Position? positionOf(GridRef ref, int viewportOffset) {
    final viewport = ref.positionIn(.viewport);
    if (viewport != null) return viewport;
    final screen = ref.positionIn(.screen);
    if (screen == null) return null;
    return Position(row: screen.row - viewportOffset, col: screen.col);
  }

  static ViewportSelection? resolve(
    Selection selection, {
    required int rows,
    required int cols,
    required int viewportOffset,
  }) {
    var start = positionOf(selection.start, viewportOffset);
    var end = positionOf(selection.end, viewportOffset);
    if (start == null || end == null || rows == 0 || cols == 0) return null;
    if (start.compareTo(end) > 0) {
      (start, end) = (end, start);
    }

    if (end.row < 0 || start.row >= rows) return null;
    final firstRow = start.row.clamp(0, rows - 1);
    final lastRow = end.row.clamp(0, rows - 1);
    if (selection.rectangle) {
      final firstCol = (start.col < end.col ? start.col : end.col).clamp(
        0,
        cols,
      );
      final endCol = ((start.col > end.col ? start.col : end.col) + 1).clamp(
        0,
        cols,
      );
      return ViewportSelection._(
        firstRow,
        lastRow,
        firstCol,
        endCol,
        firstCol,
        endCol,
      );
    }
    return ViewportSelection._(
      firstRow,
      lastRow,
      firstRow == start.row ? start.col.clamp(0, cols) : 0,
      lastRow == end.row ? (end.col + 1).clamp(0, cols) : cols,
      0,
      cols,
    );
  }
}
