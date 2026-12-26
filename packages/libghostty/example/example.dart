import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 32, rows: 2);
  final formatter = Formatter(terminal: terminal, format: .plain, trim: true);
  try {
    terminal.write(utf8.encode('report.csv\r\nExporting...'));

    // Return to the start of the line and erase the old status.
    terminal.write(utf8.encode('\r\x1b[KDone'));
    print(formatter.format());
  } finally {
    formatter.dispose();
    terminal.dispose();
  }
}
