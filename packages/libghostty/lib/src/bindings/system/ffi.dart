import 'dart:async';
import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:ffi';
import 'dart:typed_data';

import '../../generated/libghostty.g.dart';
import '../../types/types.dart';
import '../result_helpers.dart';
import 'sys.dart';

@Native<SysLogFnFunction>(
  symbol: 'ghostty_sys_log_stderr',
  assetId: 'package:libghostty/libghostty.dart',
)
external void _nativeStderr(
  Pointer<Void> userdata,
  int level,
  Pointer<Uint8> scope,
  int scopeLen,
  Pointer<Uint8> message,
  int messageLen,
);

final class FfiSystemBindings() implements SystemBindings {
  // sys.h does not expose a quiescence operation for process-global callbacks.
  // Keep the transport trampolines alive for the binding lifetime so a native
  // thread already inside a callback can never call a closed function pointer.
  NativeCallable? _sysLogTransport;
  NativeCallable? _sysDecodePngCallable;
  NativeCallable? _sysRandomSecureCallable;
  SysLogCallback? _sysLogCallback;
  PngDecoder? _pngDecoder;
  SysRandomSecureCallback? _sysRandomSecure;
  Zone? _sysLogZone;

  @override
  void sysClearLogCallback() {
    final result = ghostty_sys_set(.log, nullptr);
    checkResultCode(result.value, operation: 'ghostty_sys_set(log)');
    _sysLogTransport?.keepIsolateAlive = false;
    _sysLogCallback = null;
    _sysLogZone = null;
  }

  @override
  void sysClearPngDecoder() {
    final result = ghostty_sys_set(.decodePng, nullptr);
    checkResultCode(result.value, operation: 'ghostty_sys_set(decodePng)');
    _sysDecodePngCallable?.keepIsolateAlive = false;
    _pngDecoder = null;
  }

  @override
  void sysClearRandomSecure() {
    final result = ghostty_sys_set(.randomSecure, nullptr);
    checkResultCode(result.value, operation: 'ghostty_sys_set(randomSecure)');
    _sysRandomSecureCallable?.keepIsolateAlive = false;
    _sysRandomSecure = null;
  }

  @override
  void sysSetLogCallback(SysLogCallback callback) {
    _ensureLogTransport();
    final previousCallback = _sysLogCallback;
    final previousZone = _sysLogZone;
    _sysLogCallback = callback;
    _sysLogZone = Zone.current;
    try {
      final result = ghostty_sys_set(
        .log,
        _sysLogTransport!.nativeFunction.cast(),
      );
      checkResultCode(result.value, operation: 'ghostty_sys_set(log)');
      _sysLogTransport!.keepIsolateAlive = true;
    } on Object {
      _sysLogTransport!.keepIsolateAlive = previousCallback != null;
      _sysLogCallback = previousCallback;
      _sysLogZone = previousZone;
      rethrow;
    }
  }

  @override
  void sysSetLogToStderr() {
    final result = ghostty_sys_set(
      .log,
      Native.addressOf<NativeFunction<SysLogFnFunction>>(_nativeStderr).cast(),
    );
    checkResultCode(result.value, operation: 'ghostty_sys_set(log)');
    _sysLogTransport?.keepIsolateAlive = false;
    _sysLogCallback = null;
    _sysLogZone = null;
  }

  @override
  void sysSetPngDecoder(PngDecoder decoder) {
    final previous = _pngDecoder;
    _pngDecoder = decoder;
    final callable = _sysDecodePngCallable ??= _createPngCallable();
    try {
      final result = ghostty_sys_set(
        .decodePng,
        callable.nativeFunction.cast(),
      );
      checkResultCode(result.value, operation: 'ghostty_sys_set(decodePng)');
      _sysDecodePngCallable!.keepIsolateAlive = true;
    } on Object {
      callable.keepIsolateAlive = previous != null;
      _pngDecoder = previous;
      rethrow;
    }
  }

  @override
  void sysSetRandomSecure(SysRandomSecureCallback callback) {
    final previous = _sysRandomSecure;
    _sysRandomSecure = callback;
    final callable = _sysRandomSecureCallable ??=
        NativeCallable<SysRandomSecureFnFunction>.isolateLocal((
          ffi.Pointer<ffi.Void> _,
          ffi.Pointer<ffi.Uint8> buffer,
          int length,
        ) {
          try {
            final callback = _sysRandomSecure;
            if (callback == null) return false;
            final bytes = Uint8List(length);
            if (!callback(bytes)) return false;
            buffer.asTypedList(length).setAll(0, bytes);
            return true;
          } on Object {
            return false;
          }
        }, exceptionalReturn: false);
    try {
      final result = ghostty_sys_set(
        .randomSecure,
        callable.nativeFunction.cast(),
      );
      checkResultCode(result.value, operation: 'ghostty_sys_set(randomSecure)');
      _sysRandomSecureCallable!.keepIsolateAlive = true;
    } on Object {
      callable.keepIsolateAlive = previous != null;
      _sysRandomSecure = previous;
      rethrow;
    }
  }

  NativeCallable _createPngCallable() {
    return NativeCallable<SysDecodePngFnFunction>.isolateLocal((
      Pointer<Void> userdata,
      Pointer<Allocator> allocator,
      Pointer<Uint8> pngData,
      int pngLen,
      Pointer<SysImage> out,
    ) {
      Pointer<Uint8> buffer = nullptr;
      var bufferLength = 0;
      try {
        final decoder = _pngDecoder;
        if (decoder == null) return false;
        final decoded = decoder(
          Uint8List.fromList(pngData.asTypedList(pngLen)),
        );
        if (decoded == null || !validImage(decoded)) return false;
        final rgba = decoded.rgba;
        bufferLength = rgba.length;
        buffer = ghostty_alloc(allocator, bufferLength);
        if (buffer == nullptr) return false;
        buffer.asTypedList(bufferLength).setAll(0, rgba);
        out.ref
          ..width = decoded.width
          ..height = decoded.height
          ..data = buffer
          ..data_len = bufferLength;
        buffer = nullptr;
        return true;
      } on Object {
        if (buffer != nullptr) {
          ghostty_free(allocator, buffer, bufferLength);
        }
        return false;
      }
    }, exceptionalReturn: false);
  }

  void _ensureLogTransport() {
    if (_sysLogTransport != null) return;
    // Like the PNG decoder, this must be called back on the isolate's own
    // thread: the SysLogFn pointers are only valid during the native call,
    // so the Dart closure must run synchronously to copy them.
    // NativeCallable.isolateGroupBound would allow calls from any thread
    // but is unavailable on stable SDKs (it aborts without
    // --experimental-shared-data).
    _sysLogTransport = NativeCallable<SysLogFnFunction>.isolateLocal((
      Pointer<Void> userdata,
      int level,
      Pointer<Uint8> scope,
      int scopeLen,
      Pointer<Uint8> message,
      int messageLen,
    ) {
      final callback = _sysLogCallback;
      final zone = _sysLogZone;
      if (callback == null || zone == null) return;
      final scopeBytes = Uint8List.fromList(scope.asTypedList(scopeLen));
      final messageBytes = Uint8List.fromList(message.asTypedList(messageLen));
      zone.runGuarded(() {
        callback(
          .fromValue(level),
          utf8.decode(scopeBytes, allowMalformed: true),
          utf8.decode(messageBytes, allowMalformed: true),
        );
      });
    });
  }
}
