import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  try {
    // Show the paste markers as text. In an app, forward the bytes unchanged.
    terminal.onWritePty = (bytes) {
      print(utf8.decode(bytes).replaceAll('\x1b', 'ESC'));
    };

    final request = PasteRequest.text('hello');
    terminal.paste(request);

    // Bracketed paste wraps the same text in start and end markers.
    terminal.write(utf8.encode('\x1b[?2004h'));
    terminal.paste(request);

    const multiline = 'first line\nsecond line';
    if (!pasteIsSafe(multiline)) {
      print('Ask the user before pasting multiple lines.');
    }
  } finally {
    terminal.dispose();
  }
}
