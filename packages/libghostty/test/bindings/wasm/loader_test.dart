@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:libghostty/src/bindings/wasm/loader.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

final _startTrapModule = base64Decode(
  'AGFzbQEAAAABBAFgAAACDQEDZW52BXRvdWNoAAADAgEACAEBCgcBBQAQAAAL',
);

final _memoryModule = base64Decode('AGFzbQEAAAAFAwEAAQcKAQZtZW1vcnkCAA==');

// Re-export three WASI imports and a one-page memory to exercise the
// browser callbacks through their real Wasm signatures.
final _wasiModule = base64Decode(
  'AGFzbQEAAAABEwNgAn9/AX9gA39+fwF/YAF/AX8CbwMWd2FzaV9zbmFwc2hvdF9wcmV2aWV3'
  'MQpyYW5kb21fZ2V0AAAWd2FzaV9zbmFwc2hvdF9wcmV2aWV3MQ5jbG9ja190aW1lX2dldAAB'
  'Fndhc2lfc25hcHNob3RfcHJldmlldzEIZmRfY2xvc2UAAgUDAQABBzMECnJhbmRvbV9nZXQA'
  'AA5jbG9ja190aW1lX2dldAABCGZkX2Nsb3NlAAIGbWVtb3J5AgA=',
);

@JS('BigInt')
external JSBigInt _bigInt(JSNumber value);

web.Response _response(Uint8List bytes, [String mime = 'application/wasm']) =>
    web.Response(
      bytes.toJS,
      web.ResponseInit(headers: web.Headers()..set('Content-Type', mime)),
    );

void main() {
  group('instantiateArtifact', () {
    test('WASI uses live memory and grants no file access', () async {
      final instance = await instantiateArtifact(
        web.Response(_wasiModule.toJS),
      );
      final exports = instance.exports;
      final memory = exports['memory']! as web.Memory;
      expect(
        exports.callMethod<JSNumber>('fd_close'.toJS, 1.toJS).toDartInt,
        52,
      );
      final clock = exports.callMethod<JSNumber>(
        'clock_time_get'.toJS,
        0.toJS,
        _bigInt(1.toJS),
        0.toJS,
      );
      expect(clock.toDartInt, 0);
      expect(
        ByteData.view(memory.buffer.toDart).getUint32(4, .little),
        isPositive,
      );

      memory.grow(1);
      final random = exports.callMethod<JSNumber>(
        'random_get'.toJS,
        8.toJS,
        65600.toJS,
      );
      expect(random.toDartInt, 0);
      final bytes = memory.buffer.toDart.asUint8List();
      expect(bytes.sublist(8, 72), contains(isNot(0)));
      expect(bytes.sublist(65544, 65608), contains(isNot(0)));
      expect(bytes[65608], 0);
    });

    for (final mime in ['application/wasm', 'application/octet-stream']) {
      test('instantiates a memory export with $mime', () async {
        final response = _response(_memoryModule, mime);
        final instance = await instantiateArtifact(response);
        final memory = instance.exports['memory']! as web.Memory;
        expect(memory.buffer.toDart.lengthInBytes, 65536);
      });
    }

    test(
      'falls back after compile streaming consumes the response and fails',
      () async {
        final original = web.WebAssembly['compileStreaming'];
        addTearDown(() => web.WebAssembly['compileStreaming'] = original);
        Future<JSObject> consumeAndReject(web.Response response) async {
          await response.arrayBuffer().toDart;
          throw StateError('compilation failed after consuming the body');
        }

        web.WebAssembly['compileStreaming'] = ((
          web.Response response,
        ) => consumeAndReject(response).toJS).toJS;
        final response = _response(_memoryModule);
        final instance = await instantiateArtifact(response);
        final memory = instance.exports['memory']! as web.Memory;
        expect(memory.buffer.toDart.lengthInBytes, 65536);
      },
    );

    test(
      'does not retry a module that fails while running its start function',
      () async {
        var calls = 0;
        final env = JSObject()..['touch'] = (() => calls++).toJS;
        final response = _response(_startTrapModule);

        await expectLater(
          instantiateArtifact(response, env: env),
          throwsA(anything),
        );
        expect(calls, 1);
      },
    );

    test('invalid Wasm still fails after the streaming fallback', () async {
      final response = _response(Uint8List.fromList([1, 2, 3]));
      await expectLater(instantiateArtifact(response), throwsA(anything));
    });
  });
}
