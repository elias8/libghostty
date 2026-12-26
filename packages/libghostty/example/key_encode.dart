import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  final encoder = KeyEncoder();
  final event = KeyEvent()
    ..action = .press
    ..key = .arrowUp;

  void printUpArrowReport() {
    // The same key can send a different sequence after a mode change.
    encoder.sync(terminal);
    final report = encoder.encode(event);
    print(report.replaceAll('\x1b', 'ESC'));
  }

  try {
    printUpArrowReport(); // ESC[A

    // The program switches to application cursor keys.
    terminal.write(utf8.encode('\x1b[?1h'));
    printUpArrowReport(); // ESCOA
  } finally {
    event.dispose();
    encoder.dispose();
    terminal.dispose();
  }
}
