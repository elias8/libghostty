import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  try {
    // After each write or resize, read the cursor's zero-based row and column.
    terminal.addListener(() {
      final grid = terminal.geometry;
      final cursor = terminal.cursorPosition;
      print(
        '${grid.cols} x ${grid.rows}, cursor at ${cursor.row}, ${cursor.col}',
      );
    });

    terminal.write(utf8.encode('Hello, terminal!'));
    terminal.resize(cols: 40, rows: 12, cellWidthPx: 8, cellHeightPx: 16);
    terminal.write(utf8.encode('\r\nSecond line'));
  } finally {
    terminal.dispose();
  }
}
