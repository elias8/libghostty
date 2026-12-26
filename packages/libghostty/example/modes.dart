import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 80, rows: 24);
  const mode = TerminalMode.cursorVisible();
  try {
    // The program hides the cursor. The host can turn it back on.
    terminal.write(utf8.encode('\x1b[?25l'));
    print('Cursor visible: ${terminal.modeGet(mode)}');

    terminal.modeSet(mode, value: true);
    final isVisible = terminal.modeGet(mode);
    print('Cursor visible: $isVisible');

    final report = mode.encodeReport(isVisible ? .set : .reset);
    print('Mode report: ${report.replaceAll('\x1b', 'ESC')}');
  } finally {
    terminal.dispose();
  }
}
