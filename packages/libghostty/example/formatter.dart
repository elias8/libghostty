import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 40, rows: 5);
  final formatter = Formatter(terminal: terminal, format: .plain, trim: true);
  try {
    terminal.write(utf8.encode('Download: 0%'));
    print(formatter.format());

    // A carriage return moves the cursor back to the start of the line.
    terminal.write(utf8.encode('\rDownload: 100%'));
    print(formatter.format());
  } finally {
    formatter.dispose();
    terminal.dispose();
  }
}
