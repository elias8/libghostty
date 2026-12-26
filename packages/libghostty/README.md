# libghostty

[![pub package](https://img.shields.io/pub/v/libghostty)](https://pub.dev/packages/libghostty)
[![GitHub Actions](https://github.com/elias8/libghostty/actions/workflows/build.yml/badge.svg)](https://github.com/elias8/libghostty/actions)
[![Sponsor](https://img.shields.io/github/sponsors/elias8?logo=githubsponsors&label=sponsor)](https://github.com/sponsors/elias8)

Dart bindings for [libghostty-vt](https://github.com/ghostty-org/ghostty),
the terminal engine behind [Ghostty](https://ghostty.org).

| Android | iOS | macOS | Linux | Windows | Web |
|:-------:|:---:|:-----:|:-----:|:-------:|:---:|
|    ✅    |  ✅  |   ✅   |   ✅   |    ✅    |  ✅  |

## Installation

Run `dart pub add libghostty` or add this to your `pubspec.yaml` and run
`dart pub get`.

```yaml
dependencies:
  libghostty: ^0.0.13
```

### Web

Download `libghostty-wasm32-freestanding.wasm` from the
[release](https://github.com/elias8/libghostty/releases) matching your
package version. Save it as `libghostty.wasm` beside your HTML page.

In an async `main`, call `await initializeForWeb(Uri.parse('libghostty.wasm'));`
before creating a terminal.

## Terminal

This example simulates a file export that replaces `Exporting...` with
`Done` on the same line. Feed the output to a `Terminal` and use a
`Formatter` to read the final screen as plain text.

```dart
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
```

Pass a running program's output bytes to `terminal.write`. Send replies
from `terminal.onWritePty` back to the program.

## Render state

Use `RenderState` to find out which rows need redrawing. For the same
export, `nextDirty()` visits rows 0 and 1 on the first update. When the
status changes, it visits only row 1.

```dart
import 'dart:convert';

import 'package:libghostty/libghostty.dart';

void main() {
  final terminal = Terminal(cols: 32, rows: 2);
  final frame = RenderState();
  final rows = RowIterator();
  try {
    for (final chunk in ['report.csv\r\nExporting...', '\r\x1b[KDone']) {
      terminal.write(utf8.encode(chunk));
      frame.update(terminal);
      rows.reset(frame);
      while (rows.nextDirty()) {
        print('Redraw row ${rows.viewportY}');
      }
      frame.clean();
    }
  } finally {
    rows.dispose();
    frame.dispose();
    terminal.dispose();
  }
}
```

Reuse the frame and iterators. Call `frame.clean()` after all views
finish drawing.

## Resource lifetime

Call `dispose()` in a `finally` block. Dispose iterators before their
render state and formatters before their terminal.

A write or resize can invalidate a `GridRef`. Save the values you need
before changing the terminal, or look up the cell again afterward.
Finish reading a row's cells before advancing the row iterator or
updating the frame.

[More examples](example/) · [API reference](https://pub.dev/documentation/libghostty/latest/)
