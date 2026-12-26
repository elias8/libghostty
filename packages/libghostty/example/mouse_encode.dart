import 'package:libghostty/libghostty.dart';

void main() {
  final encoder = MouseEncoder()
    ..setTrackingMode(.normal)
    ..setFormat(.sgr)
    ..setSize(
      const MouseEncoderSize(
        screenWidth: 800,
        screenHeight: 600,
        cellWidth: 10,
        cellHeight: 20,
      ),
    );

  // SGR counts columns and rows from 1, so (50, 40) is column 6, row 3.
  final event = MouseEvent()
    ..action = .press
    ..button = .left
    ..setPosition(x: 50, y: 40);
  try {
    // Send the bytes directly. Some mouse reports contain invalid UTF-8.
    print('Press: ${encoder.encodeBytes(event)}');
    event.action = .release;
    print('Release: ${encoder.encodeBytes(event)}');
  } finally {
    event.dispose();
    encoder.dispose();
  }
}
