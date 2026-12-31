@Tags(['wasm'])
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:libghostty/src/bindings/parser/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/bindings/wasm/layouts.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:test/test.dart';

import '../helpers/wasm_binding_fixture.dart';

const _command = LibGhosttyHandle.fromAddress(9);

void main() {
  final fixture = WasmBindingFixture();
  setUpAll(fixture.load);
  tearDownAll(fixture.close);

  group('WasmParserBindings.oscCommandWindowTitle', () {
    test('copies length-delimited text and frees only the output slot', () {
      final harness = _TitleFixture(fixture.layout)
        ..setTitle(utf8.encode('München'));
      final bindings = WasmParserBindings(
        harness.fault.exports,
        fixture.layout,
      );

      expect(bindings.oscCommandWindowTitle(_command), 'München');
      expect(harness.fault.frees, harness.fault.allocations);
    });

    test('frees the output slot for a missing title', () {
      final harness = _TitleFixture(fixture.layout, result: Result.noValue);
      final bindings = WasmParserBindings(
        harness.fault.exports,
        fixture.layout,
      );

      expect(bindings.oscCommandWindowTitle(_command), isNull);
      expect(harness.fault.frees, harness.fault.allocations);
    });

    test('frees the output slot if UTF-8 decoding throws', () {
      final harness = _TitleFixture(fixture.layout)..setTitle([0xff]);
      final bindings = WasmParserBindings(
        harness.fault.exports,
        fixture.layout,
      );

      try {
        bindings.oscCommandWindowTitle(_command);
        fail('Expected invalid UTF-8');
      } on FormatException catch (error) {
        harness.setTitle([65]);
        expect(bindings.oscCommandWindowTitle(_command), 'A');
        // Some runtimes omit the source. Any retained bytes must be owned.
        if (error.source != null) expect(error.source, [0xff]);
      }
      expect(harness.fault.frees, harness.fault.allocations);
    });
  });
}

final class _TitleFixture(
  final Layouts _layout, {
  final Result _result = Result.success,
}) {
  // Constant borrowed bytes in the simulated parser, outside the ABI
  // allocator's output region. No SDK code owns or frees this address.
  static const _title = 128;

  final fault = FaultExports();
  late final _memory = Memory(fault.exports);
  var _titleLength = 0;

  this {
    fault.object['ghostty_osc_command_data'] =
        ((JSNumber command, JSNumber kind, JSNumber output) {
          expect(command.toDartInt, _command.value);
          expect(kind.toDartInt, OscCommandData.changeWindowTitleStr.value);
          final address = output.toDartInt;
          // Refuse insufficient storage before writing anything in the fixture.
          expect(fault.allocations.last, (address, _layout.stringSize));
          if (_result == Result.success) {
            _memory.writePtr(address, _title);
            _memory.writeU32(address + _layout.stringLen, _titleLength);
          }
          return _result.value.toJS;
        }).toJS;
  }

  void setTitle(List<int> bytes) {
    _titleLength = bytes.length;
    // Put an ordinary nonzero sentinel just past the declared text so the
    // test distinguishes a length-delimited string from a C string.
    _memory.writeBytes(_title, Uint8List.fromList([...bytes, 0x58, 0]));
  }
}
