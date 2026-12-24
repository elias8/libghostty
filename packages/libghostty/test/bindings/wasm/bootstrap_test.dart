@Tags(['wasm'])
library;

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('initializeForWeb', () {
    // Exercise retries first because initialization is permanent.
    test('allows retries until the first successful initialization', () async {
      final channel = spawnHybridUri('/test/helpers/asset_server.dart');
      addTearDown(channel.sink.close);
      final port = (await channel.stream.first as double).toInt();
      final base = Uri.parse('http://localhost:$port/lib/src/wasm/');
      final missing = base.resolve('missing.wasm');
      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          initializeForWeb(missing),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              contains('HTTP 404'),
            ),
          ),
        );
      }

      final wasmUri = base.resolve('libghostty.wasm');
      final conflictingUri = base.resolve('other.wasm');
      final initialization = initializeForWeb(wasmUri);

      expect(
        () => initializeForWeb(conflictingUri),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('already in progress'),
          ),
        ),
      );

      expect(identical(initializeForWeb(wasmUri), initialization), isTrue);
      await initialization;
      await initializeForWeb(wasmUri);
      expect(() => initializeForWeb(conflictingUri), throwsStateError);
    });
  });
}
