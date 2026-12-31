@Tags(['ffi'])
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart' show Terminal;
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

      final terminal = Terminal(cols: 8, rows: 2)
        ..kittyImageStorageLimit = 1 << 20;
      addTearDown(terminal.dispose);
      var decodes = 0;
      final logs = <String>[];
      system.sysSetLogCallback((_, _, message) => logs.add(message));
      system.sysSetLogToStderr();
      system.sysSetPngDecoder((_) {
        decodes++;
        return null;
      });
      system.sysSetLogCallback((_, _, message) => logs.add(message));
      system.sysClearLogCallback();

      final logTrigger = Uint8List.fromList('\x1b[9K'.codeUnits);
      terminal.write(logTrigger);
      const png =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==';
      terminal.write(
        Uint8List.fromList('\x1b_Gf=100,a=t,i=1;$png\x1b\\'.codeUnits),
      );
      expect(decodes, 1);
      expect(logs, isEmpty);

      system.sysSetLogCallback((_, _, message) => logs.add(message));
      system.sysClearPngDecoder();
      terminal.write(logTrigger);
      expect(logs.single, contains('invalid erase line command'));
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
