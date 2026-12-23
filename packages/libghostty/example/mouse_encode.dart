import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  final encoder = MouseEncoder()
    ..setSize(
      const MouseEncoderSize(
        screenWidth: 640,
        screenHeight: 384,
        cellWidth: 8,
        cellHeight: 16,
      ),
    );
  final event = MouseEvent()
    ..action = .press
    ..button = .left
    ..setPosition(x: 100, y: 200);
  try {
    // The program requests button reports in SGR format.
    terminal.write(utf8.encode('\x1b[?1000h\x1b[?1006h'));
    encoder.sync(terminal);
    print('Press: ${encoder.encodeBytes(event)}');

    // Forward reports as bytes. Some mouse formats can contain invalid UTF-8.
    event.action = .release;
    encoder.sync(terminal);
    print('Release: ${encoder.encodeBytes(event)}');
  } finally {
    event.dispose();
    encoder.dispose();
    terminal.dispose();
  }
}
