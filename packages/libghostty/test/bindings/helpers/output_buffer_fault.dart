import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';

import 'wasm_binding_fixture.dart';

final class OutputBufferFault(String exportName) {
  final harness = FaultExports();
  var length = 5000;
  var calls = 0;
  var fill = 0x41;
  Result? retryFailure;

  this {
    final memory = Memory(harness.exports);
    harness.object[exportName] =
        (JSNumber _, JSNumber buffer, JSNumber capacity, JSNumber written) {
          calls++;
          memory.writeU32(written.toDartInt, length);
          if (capacity.toDartInt < length) {
            return Result.outOfSpace.value.toJS;
          }
          if (retryFailure case final failure? when length > 4096) {
            return failure.value.toJS;
          }
          memory.writeBytes(buffer.toDartInt, List.filled(length, fill));
          return Result.success.value.toJS;
        }.toJS;
  }
}
