import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 40, rows: 2);
  try {
    terminal.scrollbackMaxLines = 100;
    terminal.write(utf8.encode('A\r\nB'));

    const topLeft = Position(row: 0, col: 0);
    final trackedCell = TrackedGridRef.at(terminal, topLeft);
    try {
      // The new line pushes A into scrollback. B now occupies its cell.
      terminal.write(utf8.encode('\r\nC'));

      final currentCell = GridRef.at(terminal, topLeft);
      print('Top of the active screen: ${currentCell.content}'); // B
      print('Original cell: ${trackedCell.snapshot()?.content}'); // A
    } finally {
      trackedCell.dispose();
    }
  } finally {
    terminal.dispose();
  }
}
