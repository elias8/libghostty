import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../generated/libghostty_enums.g.dart';
import '../../generated/libghostty_wasm.g.dart';
import '../../types/types.dart';
import '../result_helpers.dart';
import '../wasm/adapter.dart';
import '../wasm/layouts.dart';
import '../wasm/memory.dart';
import 'sys.dart';

final class WasmSystemBindings(
  final GhosttyExports _exports,
  final Layouts _layout,
) implements SystemBindings {
  final _memory = Memory(_exports);
  final web.Table _table =
      (_exports['__indirect_function_table'] as web.Table?) ??
      (throw StateError(
        'WASM module does not export __indirect_function_table',
      ));
  final _freeTableIndices = <int>[];
  int? _sysLogIndex;
  int? _sysDecodePngIndex;
  int? _sysRandomSecureIndex;

  @override
  void sysClearLogCallback() {
    _set(SysOption.log, 0);
    if (_sysLogIndex case final index?) {
      _releaseTableIndex(index);
      _sysLogIndex = null;
    }
  }

  @override
  void sysClearPngDecoder() {
    _set(SysOption.decodePng, 0);
    if (_sysDecodePngIndex case final index?) {
      _releaseTableIndex(index);
      _sysDecodePngIndex = null;
    }
  }

  @override
  void sysClearRandomSecure() {
    _set(SysOption.randomSecure, 0);
    if (_sysRandomSecureIndex case final index?) {
      _releaseTableIndex(index);
      _sysRandomSecureIndex = null;
    }
  }

  @override
  void sysSetLogCallback(SysLogCallback callback) {
    _installSysLog((userdata, level, scope, scopeLen, message, messageLen) {
      try {
        callback(
          SysLogLevel.fromValue(level),
          utf8.decode(_memory.readBytes(scope, scopeLen), allowMalformed: true),
          utf8.decode(
            _memory.readBytes(message, messageLen),
            allowMalformed: true,
          ),
        );
      } on Object catch (_) {}
    });
  }

  @override
  void sysSetLogToStderr() => _installSysLog(_sysLogStderr);

  @override
  void sysSetPngDecoder(PngDecoder decoder) {
    int trampoline(
      int userdata,
      int allocator,
      int pngData,
      int pngLen,
      int out,
    ) {
      try {
        final bytes = Uint8List.fromList(_memory.readBytes(pngData, pngLen));
        final decoded = decoder(bytes);
        if (decoded == null || !validImage(decoded)) return 0;
        final rgba = decoded.rgba;
        final buffer = _exports.ghostty_alloc(allocator, rgba.length);
        if (buffer == 0) return 0;
        try {
          _memory.writeBytes(buffer, rgba);
          _memory.writeU32(out + _layout.sysImageWidth, decoded.width);
          _memory.writeU32(out + _layout.sysImageHeight, decoded.height);
          _memory.writePtr(out + _layout.sysImageData, buffer);
          _memory.writeU32(out + _layout.sysImageDataLen, rgba.length);
        } on Object {
          _exports.ghostty_free(allocator, buffer, rgba.length);
          rethrow;
        }
        return 1;
      } on Object catch (_) {
        return 0;
      }
    }

    final index = _registerCallback(
      trampoline.toJS,
      ['i32', 'i32', 'i32', 'i32', 'i32'],
      results: ['i32'],
      option: SysOption.decodePng,
      previous: _sysDecodePngIndex,
    );
    _sysDecodePngIndex = index;
  }

  @override
  void sysSetRandomSecure(SysRandomSecureCallback callback) {
    final index = _registerCallback(
      ((int _, int buffer, int length) {
        try {
          final bytes = Uint8List(length);
          if (!callback(bytes)) return 0;
          _memory.writeBytes(buffer, bytes);
          return 1;
        } on Object {
          return 0;
        }
      }).toJS,
      ['i32', 'i32', 'i32'],
      results: ['i32'],
      option: SysOption.randomSecure,
      previous: _sysRandomSecureIndex,
    );
    _sysRandomSecureIndex = index;
  }

  void _installSysLog(void Function(int, int, int, int, int, int) callback) {
    final index = _registerCallback(
      callback.toJS,
      ['i32', 'i32', 'i32', 'i32', 'i32', 'i32'],
      option: SysOption.log,
      previous: _sysLogIndex,
    );
    _sysLogIndex = index;
  }

  int _registerCallback(
    JSFunction jsFunction,
    List<String> params, {
    List<String> results = const [],
    required SysOption option,
    required int? previous,
  }) {
    final wasmFunction = wrapJsAsWasmFunction(jsFunction, params, results);
    // Keep the old entry live until Ghostty accepts its replacement.
    final index = _freeTableIndices.isEmpty
        ? _table.grow(1)
        : _freeTableIndices.removeLast();
    try {
      _table.set(index, wasmFunction);
      _set(option, index);
    } on Object {
      _releaseTableIndex(index);
      rethrow;
    }
    if (previous != null) _releaseTableIndex(previous);
    return index;
  }

  void _set(SysOption option, int index) {
    checkResultCode(
      _exports.ghostty_sys_set(option.value, index),
      operation: 'ghostty_sys_set',
    );
  }

  void _releaseTableIndex(int index) {
    _table.set(index);
    _freeTableIndices.add(index);
  }

  void _sysLogStderr(
    int userdata,
    int level,
    int scope,
    int scopeLen,
    int message,
    int messageLen,
  ) => _exports.ghostty_sys_log_stderr(
    userdata,
    level,
    scope,
    scopeLen,
    message,
    messageLen,
  );
}
