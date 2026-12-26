import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 40, rows: 2);
  final frame = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();

  void printChangedRows() {
    if (frame.update(terminal) == .clean) return;

    rows.reset(frame);
    while (rows.nextDirty()) {
      final text = StringBuffer();
      cells.reset(rows);
      while (cells.next()) {
        final content = cells.content;
        if (content.isNotEmpty) {
          text.write(content);
        } else if (cells.wide == .narrow) {
          // Keep gaps between words. Skip the second cell of wide characters.
          text.write(' ');
        }
      }
      print('Row ${rows.viewportY}: ${text.toString().trimRight()}');
    }

    // Clear the change flags once all views have drawn this frame.
    frame.clean();
  }

  try {
    terminal.write(utf8.encode('Build started\r\nRunning tests'));
    printChangedRows();

    // Erase the second line and replace it with a shorter message.
    terminal.write(utf8.encode('\r\x1b[2KPassed'));
    printChangedRows();
  } finally {
    cells.dispose();
    rows.dispose();
    frame.dispose();
    terminal.dispose();
  }
}
