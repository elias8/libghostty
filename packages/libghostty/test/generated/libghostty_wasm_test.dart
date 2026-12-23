@Tags(['wasm'])
library;

import 'dart:js_interop';

import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:test/test.dart';

import '../bindings/helpers/wasm_binding_fixture.dart';

@JS('BigInt')
external JSBigInt _bigInt(JSString value);

void main() {
  group('GhosttyExports', () {
    group('exact i64 transport', () {
      final fixture = WasmBindingFixture();
      setUpAll(fixture.load);
      tearDownAll(fixture.close);

      test('actual exports retain bit 63 and supplementary codepoint bits', () {
        final exports = fixture.exports;
        final memory = Memory(exports);
        final buffer = exports.ghostty_wasm_alloc(32);
        expect(buffer, isNot(0));
        try {
          final cell = _bigInt('9223372036855290120'.toJS);
          final row = _bigInt('9223372041149743104'.toJS);
          final keys = buffer;
          final values = buffer + 4;
          final written = buffer + 8;
          final out = buffer + 16;

          expect(exports.ghostty_cell_get(cell, 1, out), 0);
          expect(memory.readU32(out), 0x1f642);

          memory.writeU32(keys, 1);
          memory.writePtr(values, out);
          memory.writeU32(out, 0);
          memory.writeU32(written, 0);
          expect(
            exports.ghostty_cell_get_multi(cell, 1, keys, values, written),
            0,
          );
          expect(memory.readU32(written), 1);
          expect(memory.readU32(out), 0x1f642);

          expect(exports.ghostty_row_get(row, 1, out), 0);
          expect(memory.readU8(out), 1);

          memory.writeU8(out, 0);
          memory.writeU32(written, 0);
          expect(
            exports.ghostty_row_get_multi(row, 1, keys, values, written),
            0,
          );
          expect(memory.readU32(written), 1);
          expect(memory.readU8(out), 1);
        } finally {
          exports.ghostty_wasm_free(buffer, 32);
        }
      });
    });
  });
}
