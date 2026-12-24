@Tags(['ffi'])
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart' show DecodedImage;
import 'package:libghostty/src/bindings/system/ffi.dart';
import 'package:test/test.dart';

void main() {
  group('FfiSystemBindings', () {
    test('cleared callbacks let the registering isolate exit', () async {
      final exit = ReceivePort();
      addTearDown(exit.close);
      final isolate = await Isolate.spawn(
        _registerAndClear,
        null,
        onExit: exit.sendPort,
        onError: exit.sendPort,
      );
      addTearDown(isolate.kill);
      expect(await exit.first.timeout(const Duration(seconds: 5)), isNull);
    });

    test('preserves process-global logger and PNG decoder ownership', () {
      final system = FfiSystemBindings();
      addTearDown(() {
        system.sysClearLogCallback();
        system.sysClearPngDecoder();
      });

      system.sysSetLogCallback((_, _, _) {});
      expect(system.sysSetLogToStderr, returnsNormally);

      system.sysSetPngDecoder(
        (_) => DecodedImage(
          width: 1,
          height: 1,
          rgba: Uint8List.fromList([0, 0, 0, 255]),
        ),
      );
      system.sysSetLogCallback((_, _, _) {});

      expect(system.sysClearLogCallback, returnsNormally);
      expect(system.sysClearPngDecoder, returnsNormally);
    });
  });
}

void _registerAndClear(void _) {
  final system = FfiSystemBindings();
  for (var i = 0; i < 10; i++) {
    system.sysSetLogCallback((_, _, _) {});
    system.sysSetPngDecoder((_) => null);
    system.sysSetRandomSecure((_) => false);
    system.sysClearLogCallback();
    system.sysClearPngDecoder();
    system.sysClearRandomSecure();
  }
}
