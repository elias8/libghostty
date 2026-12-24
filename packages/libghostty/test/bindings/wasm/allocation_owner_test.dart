@Tags(['wasm'])
library;

import 'package:libghostty/src/bindings/formatter/wasm.dart';
import 'package:libghostty/src/bindings/kitty_graphics/wasm.dart';
import 'package:libghostty/src/bindings/render/wasm.dart';
import 'package:libghostty/src/bindings/selection/wasm.dart';
import 'package:libghostty/src/bindings/snapshot/wasm.dart';
import 'package:libghostty/src/generated/libghostty_wasm.g.dart';
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';

import '../helpers/wasm_binding_fixture.dart';

void main() {
  group('Wasm binding construction', () {
    final fixture = WasmBindingFixture();
    setUpAll(fixture.load);
    tearDownAll(fixture.close);

    final constructors = <String, Object Function(GhosttyExports)>{
      'formatter': (exports) => WasmFormatterBindings(exports, fixture.layout),
      'kitty graphics': (exports) =>
          WasmKittyGraphicsBindings(exports, fixture.layout),
      'render': (exports) => WasmRenderBindings(exports, fixture.layout),
      'selection': (exports) => WasmSelectionBindings(exports, fixture.layout),
      'snapshot': WasmSnapshotBindings.new,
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
