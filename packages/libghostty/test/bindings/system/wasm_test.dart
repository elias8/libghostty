@Tags(['wasm'])
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:libghostty/src/bindings/system/wasm.dart';
import 'package:libghostty/src/bindings/wasm/layouts.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_wasm.g.dart';
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import '../helpers/wasm_binding_fixture.dart';

void main() {
  final fixture = WasmBindingFixture();
  late Layouts layout;

  setUpAll(() async {
    await fixture.load();
    layout = fixture.layout;
  });

  tearDownAll(fixture.close);

  group('WasmSystemBindings', () {
    test('failed replacement and clear preserve the old callback', () {
      final table = web.Table(
        web.TableDescriptor(element: 'anyfunc', initial: 1),
      );
      var fail = false;
      final object = JSObject()
        ..['memory'] = fixture.exports.memory
        ..['__indirect_function_table'] = table
        ..['ghostty_sys_set'] = ((
          JSNumber _,
          JSNumber _,
        ) => (fail ? -2 : 0).toJS).toJS;
      final system = WasmSystemBindings(GhosttyExports(object), layout);
      system.sysSetRandomSecure((_) => false);
      final first = table.get(1);
      fail = true;
      for (var i = 0; i < 10; i++) {
        expect(
          () => system.sysSetRandomSecure((_) => true),
          throwsA(isA<InvalidValueException>()),
        );
        expect(
          system.sysClearRandomSecure,
          throwsA(isA<InvalidValueException>()),
        );
        expect(table.get(1) == first, isTrue);
        expect(table.get(2), isNull);
      }
      expect(table.length, 3);
      fail = false;
      system.sysClearRandomSecure();
      expect(table.get(1), isNull);
    });

    group('sysSetRandomSecure', () {
      test('secure random callback writes bytes after memory growth', () {
        final wasmMemory = web.Memory(
          web.MemoryDescriptor(initial: 1, maximum: 2),
        );
        final table = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0),
        );
        final object = JSObject()
          ..['memory'] = wasmMemory
          ..['__indirect_function_table'] = table;
        var callbackIndex = -1;
        object['ghostty_sys_set'] = (JSNumber _, JSNumber index) {
          callbackIndex = index.toDartInt;
          return 0.toJS;
        }.toJS;
        final memory = Memory(GhosttyExports(object));
        final bindings = WasmSystemBindings(GhosttyExports(object), layout);
        bindings.sysSetRandomSecure((bytes) {
          wasmMemory.grow(1);
          bytes.setAll(0, const [0x13, 0x37, 0xa5, 0x5a]);
          return true;
        });
        const output = 65536 - 4;

        final result =
            (table.get(callbackIndex)! as JSFunction).callAsFunction(
                  null,
                  0.toJS,
                  output.toJS,
                  4.toJS,
                )!
                as JSNumber;

        expect(result.toDartInt, 1);
        expect(memory.readBytes(output, 4), [0x13, 0x37, 0xa5, 0x5a]);
      });
    });
  });
}
