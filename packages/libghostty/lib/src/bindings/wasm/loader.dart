import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../generated/libghostty_wasm.g.dart';
import 'layouts.dart';
import 'memory.dart';

Future<(GhosttyExports, Layouts)> loadArtifact(Uri uri) async {
  final response = await web.window.fetch(uri.toString().toJS).toDart;
  if (!response.ok) {
    throw StateError(
      'Unable to fetch libghostty WebAssembly from $uri '
      '(HTTP ${response.status}).',
    );
  }
  final instance = await instantiateArtifact(response);
  if (!instance.exports['memory'].isA<JSObject>()) {
    throw StateError('libghostty WebAssembly export is missing: memory');
  }
  final exports = GhosttyExports(instance.exports);
  final json = Memory(exports).readCString(exports.ghostty_type_json());
  return (exports, Layouts.fromJson(json));
}

Future<web.Instance> instantiateArtifact(
  web.Response response, {
  JSObject? env,
}) async {
  final module = await _compileArtifact(response);
  final imports = JSObject()
    ..['env'] =
        env ?? (JSObject()..['log'] = ((JSNumber _, JSNumber _) {}).toJS);
  const wasi = 'wasi_snapshot_preview1';
  final functions = JSObject();
  late final web.Instance instance;
  late final memory = instance.exports['memory']! as web.Memory;

  // ReleaseSafe links Zig's debug I/O table. The browser provides no
  // filesystem, process environment, file descriptors or blocking I/O.
  final unsupported = (() => 52).toJS; // WASI ENOSYS
  for (final descriptor in web.Module.imports(module).toDart) {
    if (descriptor.module == wasi) functions[descriptor.name] = unsupported;
  }

  // Memory growth replaces the buffer. Web Crypto accepts 64 KiB per call.
  functions['random_get'] = ((int address, int length) {
    final buffer = memory.buffer;
    for (var i = 0; i < length; i += 65536) {
      web.window.crypto.getRandomValues(
        JSUint8Array(buffer, address + i, (length - i).clamp(0, 65536)),
      );
    }
    return 0;
  }).toJS;
  functions['clock_time_get'] = ((int id, JSBigInt _, int address) {
    final nanoseconds = switch (id) {
      0 => DateTime.now().millisecondsSinceEpoch * 1000000,
      1 => (web.window.performance.now() * 1000000).round(),
      _ => null,
    };
    if (nanoseconds == null) return 28; // WASI EINVAL
    final view = ByteData.view(memory.buffer.toDart);
    view.setUint32(address, nanoseconds & 0xffffffff, .little);
    view.setUint32(address + 4, nanoseconds ~/ 0x100000000, .little);
    return 0;
  }).toJS;
  imports[wasi] = functions;
  return instance =
      await web.WebAssembly.instantiate(module, imports).toDart as web.Instance;
}

Future<web.Module> _compileArtifact(web.Response response) async {
  final mime = response.headers.get('Content-Type')?.split(';').first.trim();
  if (mime?.toLowerCase() == 'application/wasm' &&
      web.WebAssembly['compileStreaming'].isA<JSFunction>()) {
    final fallback = response.clone();
    try {
      return await _compileStreaming(response).toDart;
    } on Object {
      return await _compileBytes(fallback);
    }
  }
  return await _compileBytes(response);
}

Future<web.Module> _compileBytes(web.Response response) async {
  final bytes = await response.arrayBuffer().toDart;
  return await web.WebAssembly.compile(bytes).toDart;
}

@JS('WebAssembly.compileStreaming')
external JSPromise<web.Module> _compileStreaming(web.Response response);
