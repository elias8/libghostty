import 'package:libghostty/libghostty.dart';

void main() {
  // Send these reports only when the program requests focus events.
  for (final event in FocusEvent.values) {
    final report = event.encode();
    print('Focus ${event.name}: ${report.replaceAll('\x1b', 'ESC')}');
  }
}
