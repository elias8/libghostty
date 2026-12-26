import 'dart:convert';

import 'package:libghostty/libghostty.dart';

Future<void> main() async {
  final original = Terminal(cols: 40, rows: 5);
  final SnapshotDecoder decoder;
  try {
    // Write enough lines to load the scrollback in several steps.
    original.scrollbackMaxLines = 2000;
    final lines = List.generate(1500, (i) => 'Line ${i + 1}');
    original.write(utf8.encode(lines.join('\r\n')));
    decoder = SnapshotDecoder(original.encodeSnapshot());
  } finally {
    original.dispose();
  }

  Terminal? restored;
  try {
    // The active screen is ready before all the scrollback has loaded.
    restored = decoder.ready();
    do {
      print('Rows available: ${restored.totalRows}');
      // Give the app a chance to draw before loading the next page.
      await Future<void>.delayed(Duration.zero);
    } while (decoder.next() != null);
  } finally {
    decoder.dispose();
    restored?.dispose();
  }
}
