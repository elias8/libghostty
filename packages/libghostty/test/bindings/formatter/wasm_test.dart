@Tags(['wasm'])
library;

import 'package:libghostty/src/bindings/formatter/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/types.dart';
import 'package:test/test.dart';

import '../helpers/output_buffer_fault.dart';
import '../helpers/wasm_binding_fixture.dart';

void main() {
  final fixture = WasmBindingFixture();
  setUpAll(fixture.load);
  tearDownAll(fixture.close);

  group('WasmFormatterBindings.formatterFormat', () {
    const handle = LibGhosttyHandle.fromAddress(64);
    late OutputBufferFault fault;
    late WasmFormatterBindings bindings;

    setUp(() {
      fault = OutputBufferFault('ghostty_formatter_format_buf');
      bindings = WasmFormatterBindings(fault.harness.exports, fixture.layout);
    });

    test(
      'copies large output before freeing it and reuses the small buffer',
      () {
        final fixedAllocations = fault.harness.allocations.length;

        final large = bindings.formatterFormat(handle);
        final temporary = fault.harness.allocations.last;
        expect(temporary.$2, 5000);
        expect(fault.harness.frees, [temporary]);
        Memory(fault.harness.exports).writeU8(temporary.$1, 0xff);

        fault
          ..length = 3
          ..fill = 0x42;
        expect(bindings.formatterFormat(handle), 'BBB');
        expect(large, 'A' * 5000);
        expect(fault.harness.allocations, hasLength(fixedAllocations + 1));
        expect(fault.harness.frees, [temporary]);
      },
    );

    test('frees the large buffer after a failed retry', () {
      fault.retryFailure = Result.invalidValue;

      expect(
        () => bindings.formatterFormat(handle),
        throwsA(isA<InvalidValueException>()),
      );
      final temporary = fault.harness.allocations.last;
      expect(temporary.$2, 5000);
      expect(fault.harness.frees, [temporary]);

      fault
        ..length = 3
        ..fill = 0x42;
      expect(bindings.formatterFormat(handle), 'BBB');
      expect(fault.harness.frees, [temporary]);
    });
  });
}
