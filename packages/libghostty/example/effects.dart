import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  try {
    terminal.onTitleChanged = () => print('Title: ${terminal.title}');
    terminal.onBell = () => print('Bell');

    // Show the escape character as ESC here. In an app, send the original
    // bytes back to the program.
    terminal.onWritePty = (bytes) {
      final reply = ascii.decode(bytes).replaceAll('\x1b', 'ESC');
      print('Cursor position reply: $reply');
    };

    terminal.write(utf8.encode('\x1b]2;Build\x07')); // Set the title.
    terminal.write(utf8.encode('Done!\x07')); // Ring the bell.
    terminal.write(utf8.encode('\x1b[6n')); // Request the cursor position.
  } finally {
    terminal.dispose();
  }
}
