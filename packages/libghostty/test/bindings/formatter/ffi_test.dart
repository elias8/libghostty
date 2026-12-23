@Tags(['ffi'])
library;

import 'dart:convert';

import 'package:libghostty/src/bindings/formatter/ffi.dart';
import 'package:libghostty/src/bindings/terminal/ffi.dart';
import 'package:test/test.dart';

void main() {
  group('FfiFormatterBindings', () {
    test('returns independent results across large and small formats', () {
      final terminals = FfiTerminalBindings();
      final formatters = FfiFormatterBindings();
      final results = <(String, String)>[];
      for (final (cols, rows) in [(128, 40), (8, 2), (256, 80)]) {
        final terminal = terminals.terminalNew(cols, rows);
        addTearDown(() => terminals.terminalFree(terminal));
        final line = 'x' * (cols - 1);
        terminals.terminalVtWrite(
          terminal,
          utf8.encode(List.filled(rows, line).join('\r\n')),
        );
        final formatter = formatters.formatterTerminalNew(
          terminal,
          .plain,
          trim: true,
        );
        addTearDown(() => formatters.formatterFree(formatter));
        results.add((
          formatters.formatterFormat(formatter),
          List.filled(rows, line).join('\n'),
        ));
      }
      for (final (actual, expected) in results) {
        expect(actual, expected);
      }
    });
  });
}
