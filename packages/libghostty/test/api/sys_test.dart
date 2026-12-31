@Tags(['ffi'])
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  group('LibGhostty', () {
    // Ghostty's logger is process-wide, but its native callback must run on
    // the installing isolate. Even an unrelated encoder test can emit a log.
    test('runs native callbacks in isolation from unrelated logging', () async {
      final result = await Process.run('dart', [
        'test',
        '--concurrency=1',
        '--reporter=expanded',
        'test/api/sys_cases.dart',
        'test/bindings/system/ffi_cases.dart',
      ], runInShell: Platform.isWindows);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    });
  });
}
