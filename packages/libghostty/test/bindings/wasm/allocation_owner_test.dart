@Tags(['wasm'])
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:libghostty/src/bindings/formatter/wasm.dart';
import 'package:libghostty/src/bindings/kitty_graphics/wasm.dart';
import 'package:libghostty/src/bindings/render/wasm.dart';
import 'package:libghostty/src/bindings/selection/wasm.dart';
import 'package:libghostty/src/bindings/snapshot/wasm.dart';
import 'package:libghostty/src/bindings/wasm/allocation_owner.dart';
import 'package:libghostty/src/generated/libghostty_wasm.g.dart';
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';

import '../helpers/wasm_binding_fixture.dart';

void main() {
  group('WasmAllocationOwner.create', () {
    final fixture = WasmBindingFixture();
    setUpAll(fixture.load);
    tearDownAll(fixture.close);

    test('frees a misaligned block and earlier allocations on failure', () {
      final harness = FaultExports();
      final pointers = [1024, 2049].iterator;
      harness.object['ghostty_wasm_alloc'] = ((JSNumber _) {
        if (!pointers.moveNext()) throw StateError('Unexpected allocation');
        return pointers.current.toJS;
      }).toJS;

      expect(
        () => WasmAllocationOwner.create(harness.exports, (owner) {
          owner.allocate(8);
          owner.allocate(24);
        }),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('misaligned'),
          ),
        ),
      );
      expect(harness.frees, [(2049, 24), (1024, 8)]);
    });

    final constructors = <String, Object Function(GhosttyExports)>{
      'WasmFormatterBindings': (exports) =>
          WasmFormatterBindings(exports, fixture.layout),
      'WasmKittyGraphicsBindings': (exports) =>
          WasmKittyGraphicsBindings(exports, fixture.layout),
      'WasmRenderBindings': (exports) =>
          WasmRenderBindings(exports, fixture.layout),
      'WasmSelectionBindings': (exports) =>
          WasmSelectionBindings(exports, fixture.layout),
      'WasmSnapshotBindings': WasmSnapshotBindings.new,
    };

    for (final MapEntry(key: name, value: construct) in constructors.entries) {
      test('$name rolls back each failed allocation and succeeds on retry', () {
        final baseline = FaultExports();
        construct(baseline.exports);
        expect(baseline.allocations, isNotEmpty);
        expect(baseline.frees, isEmpty);

        for (var failure = 1; failure <= baseline.attempts; failure++) {
          final harness = FaultExports()..failAt = failure;
          expect(
            () => construct(harness.exports),
            throwsA(isA<OutOfMemoryException>()),
          );
          expect(harness.frees, hasLength(failure - 1));
          expect(harness.frees, harness.allocations.reversed);

          harness.failAt = null;
          harness.frees.clear();
          harness.allocations.clear();
          construct(harness.exports);

          expect(
            harness.allocations.map((block) => block.$2),
            baseline.allocations.map((block) => block.$2),
          );
          expect(harness.frees, isEmpty);
        }
      });
    }
  });
}
