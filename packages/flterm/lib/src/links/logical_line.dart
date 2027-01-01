import 'package:libghostty/libghostty.dart'
    show
        CellIterator,
        GridRef,
        InvalidValueException,
        Position,
        RenderState,
        RowIterator,
        Terminal;

import '../foundation/cell_range.dart';

typedef LinkFrame = ({RenderState state, RowIterator rows, CellIterator cells});

/// A wrapped logical line. Each retained cell ends at a UTF-16 offset in
/// [text]. Wide cells contribute text once and occupy two hit targets.
final class LogicalLine(
  final String text,
  final List<Position>? _cells,

  /// OSC 8 metadata aligned with retained cells, or empty without links.
  final List<String?> uris, [
  // Null when every retained cell contributes exactly one UTF-16 code unit.
  final List<int>? _ends,
  final Set<int>? _wide,
  final int _firstRow = 0,
  final int _cols = 0,
  final Set<int>? _concealed,
]) {
  this
    : assert(
        _cells != null || _cols > 0,
        'A line needs cell positions or a grid width.',
      );

  Position _position(int index) =>
      _cells?[index] ?? _gridPosition(_firstRow, _cols, index);

  static Position _gridPosition(int row, int cols, int index) =>
      Position(row: row + index ~/ cols, col: index % cols);

  CellRange rangeForCellRange(int start, int end) {
    final last = _position(end);
    return CellRange(
      start: _position(start),
      end: _wide?.contains(end) ?? false
          ? Position(row: last.row, col: last.col + 1)
          : last,
    );
  }

  String textForCellRange(int start, int end) {
    final ends = _ends;
    if (ends == null) return text.substring(start, end + 1);
    return text.substring(start == 0 ? 0 : ends[start - 1], ends[end]);
  }

  // Reject matches across concealed cells, even when a rule matches spaces.
  CellRange? rangeForOffsets(
    int start,
    int end, {
    bool rejectAdjacent = false,
  }) {
    final first = _cellAt(start);
    final last = _cellAt(end - 1);
    final hidden = _concealed;
    if (hidden != null) {
      // A hidden suffix must not turn a URL prefix into a different link.
      final margin = rejectAdjacent ? 1 : 0;
      for (final index in hidden) {
        if (index >= first - margin && index <= last + margin) return null;
      }
    }
    return rangeForCellRange(first, last);
  }

  int _cellAt(int offset) {
    final ends = _ends;
    if (ends == null) return offset;
    var low = 0;
    var high = ends.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (ends[mid] <= offset) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  static LogicalLine? atPosition(
    Terminal terminal,
    Position position, {
    required int rows,
    required int cols,
  }) {
    if (position.row < 0 ||
        position.row >= rows ||
        position.col < 0 ||
        position.col >= cols) {
      return null;
    }
    var start = position.row;
    try {
      while (start > 0 && _ref(terminal, start - 1, 0).rowWrap) {
        start--;
      }
    } on InvalidValueException {
      return null;
    }
    return _lines(terminal, start, rows, cols).firstOrNull;
  }

  static List<LogicalLine> visible(
    Terminal terminal, {
    required int rows,
    required int cols,
    LinkFrame? frame,
  }) {
    if (frame != null) frame.rows.reset(frame.state);
    return _lines(terminal, 0, rows, cols, frame).toList();
  }

  static GridRef _ref(Terminal terminal, int row, int col) => GridRef.at(
    terminal,
    Position(row: row, col: col),
    pointTag: .viewport,
  );

  static Iterable<LogicalLine> _lines(
    Terminal terminal,
    int firstRow,
    int rows,
    int cols, [
    LinkFrame? frame,
  ]) sync* {
    if (cols <= 0) return;
    var row = firstRow;
    while (row < rows) {
      final buffer = StringBuffer();
      final start = row;
      var count = 0;
      List<Position>? cells;
      List<String?>? uris;
      List<int>? ends;
      Set<int>? wide;
      Set<int>? concealed;
      var wraps = false;
      do {
        try {
          GridRef? first;
          if (frame != null) {
            if (!frame.rows.next()) return;
            wraps = frame.rows.wrap;
            frame.cells.reset(frame.rows);
          } else {
            first = _ref(terminal, row, 0);
            wraps = first.rowWrap;
          }
          final end = frame == null || wraps
              ? cols
              : frame.cells.contentEnd.clamp(0, cols);
          for (var col = 0; col < end; col++) {
            final live = frame == null
                ? (col == 0 ? first! : _ref(terminal, row, col))
                : null;
            final cell = frame?.cells;
            if (cell != null && !cell.next()) break;
            final width = cell?.wide ?? live!.wide;
            if (width == .spacerTail || width == .spacerHead) continue;
            final content = live?.content;
            final hidden = cell == null
                ? live!.style.invisible || content!.startsWith('\u{10eeee}')
                : cell.codepoint == 0x10eeee ||
                      (cell.hasStyling && cell.style.invisible);
            String? uri;
            if (hidden) {
              (concealed ??= <int>{}).add(count);
              buffer.write(' ');
            } else if (cell == null) {
              uri = live!.hyperlinkUri;
              buffer.write(content!.isEmpty ? ' ' : content);
            } else {
              if (cell.hasHyperlink) {
                uri = _ref(terminal, row, col).hyperlinkUri;
              }
              if (cell.graphemeLength > 1) {
                buffer.write(cell.content);
              } else {
                final codepoint = cell.codepoint;
                buffer.writeCharCode(codepoint == 0 ? 0x20 : codepoint);
              }
            }
            if (width == .wide && col + 1 < cols) {
              (wide ??= <int>{}).add(count);
            }
            // A spacer breaks the direct mapping from cell index to grid
            // position. Until then, only match endpoints need a Position.
            if (cells == null && (row - start) * cols + col != count) {
              cells = List.generate(
                count,
                (i) => _gridPosition(start, cols, i),
              );
            }
            cells?.add(Position(row: row, col: col));
            count++;
            if (uris != null) {
              uris.add(uri);
            } else if (uri != null) {
              uris = List<String?>.filled(count, null, growable: true)
                ..last = uri;
            }
            if (ends != null) {
              ends.add(buffer.length);
            } else if (buffer.length > count) {
              ends = List<int>.generate(count, (i) => i + 1)
                ..last = buffer.length;
            }
          }
        } on InvalidValueException {
          // A stale viewport can extend beyond the terminal.
          if (count == 0) return;
          wraps = false;
        }
        row++;
      } while (wraps && row < rows);
      final text = buffer.toString().trimRight();
      if (ends != null) {
        while (ends.isNotEmpty &&
            (ends.length == 1 ? 0 : ends[ends.length - 2]) >= text.length) {
          ends.removeLast();
        }
        if (ends.isNotEmpty) ends.last = text.length;
      }
      final retained = ends?.length ?? text.length;
      cells?.length = retained;
      if (uris != null) uris.length = retained;
      yield LogicalLine(
        text,
        cells,
        uris ?? const [],
        ends,
        wide,
        start,
        cols,
        concealed,
      );
    }
  }
}
