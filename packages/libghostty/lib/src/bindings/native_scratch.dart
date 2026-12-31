import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../generated/libghostty_enums.g.dart' show Result;
import '../types/exceptions.dart';
import 'output_size.dart';
import 'result_helpers.dart';

// Small terminal queries fit in 256 bytes. The render layouts fit in
// one 1664-byte block on 64-bit hosts. Larger requests get their own blocks.
final terminalScratch = NativeScratch(256);
final renderScratch = NativeScratch(1664);

// Formatting and snapshot encoding copy their output before returning.
final outputScratch = ScratchBuffer(terminalScratch, OutputScratch.new);

// Both live terminals (grid queries) and independent render snapshots use
// render scratch. Only a live terminal can format or encode output.
void retainTerminal() {
  terminalScratch.retain();
  renderScratch.retain();
}

void releaseTerminal() {
  terminalScratch.release();
  renderScratch.release();
}

/// Shares temporary native storage between handles on the same isolate.
///
/// Each handle calls [retain] on creation and [release] on disposal. The last
/// release clears the cached views before freeing their backing memory.
final class NativeScratch(final int _blockSize)
    implements Allocator, Finalizable {
  static final _finalizer = NativeFinalizer(calloc.nativeFree);
  final _allocations = <Pointer<Void>>[];
  final _active = <ScratchBuffer<Object>>[];
  var _owners = 0;
  var _next = 0;
  var _remaining = 0;

  bool get hasOwners => _owners != 0;

  bool get isEmpty => _allocations.isEmpty;

  void retain() => _owners++;

  void release() {
    assert(_owners > 0, 'Unbalanced scratch release');
    if (--_owners != 0) return;
    while (_active.isNotEmpty) {
      _active.removeLast()._value = null;
    }
    if (_allocations.isEmpty) return;
    _finalizer.detach(this);
    while (_allocations.isNotEmpty) {
      calloc.free(_allocations.removeLast());
    }
    _next = _remaining = 0;
  }

  @override
  Pointer<T> allocate<T extends NativeType>(int byteCount, {int? alignment}) {
    // All scratch types have at most 8-byte alignment. Keep full-size
    // output buffers separate so small fields can reuse the current block.
    assert((alignment ?? 1) <= 8, 'Unsupported scratch alignment');
    if (byteCount >= _blockSize) return _block(byteCount).cast();
    final size = (byteCount + 7) & ~7;
    if (size > _remaining) {
      _next = _block(_blockSize).address;
      _remaining = _blockSize;
    }
    final pointer = Pointer<T>.fromAddress(_next);
    _next += size;
    _remaining -= size;
    return pointer;
  }

  Pointer<Void> _block(int byteCount) {
    final pointer = calloc<Uint8>(byteCount).cast<Void>();
    final count = _allocations.length;
    try {
      _allocations.add(pointer);
      _finalizer.attach(this, pointer, detach: this, externalSize: byteCount);
    } on Object {
      if (_allocations.length != count) _allocations.removeLast();
      calloc.free(pointer);
      rethrow;
    }
    return pointer;
  }

  // As with Arena, allocations are released together.
  @override
  void free(Pointer<NativeType> pointer) {}
}

/// Caches typed views only until the last owner releases the backing blocks.
final class ScratchBuffer<T extends Object>(
  final NativeScratch _scope,
  final T Function(Allocator) _create,
) {
  T? _value;

  @pragma('vm:prefer-inline')
  T get value => _value ??= _initialize();

  T _initialize() {
    if (!_scope.hasOwners) throw const InvalidValueException();
    final value = _create(_scope);
    _scope._active.add(this);
    return value;
  }
}

/// Shares a buffer and tracks format and snapshot sizes separately.
final class OutputScratch(Allocator alloc) {
  static const capacity = OutputSize.scratchCapacity;
  final format = OutputSize();
  final snapshot = OutputSize();

  final Pointer<Uint8> buffer = alloc<Uint8>(capacity);
  final Pointer<Size> written = alloc<Size>();
}

// Key and mouse reports usually fit in one small buffer. A larger key event
// or a nested encode uses temporary storage only for the duration of the call.
final encoderScratch = NativeScratch(144);
final _encoderBuffer = ScratchBuffer(encoderScratch, _EncoderBuffer.new);

final class _EncoderBuffer(Allocator alloc) {
  static const capacity = 128;
  final data = alloc<Uint8>(capacity);
  final written = alloc<Size>();
  var busy = false;
}

T encodeReport<T>(
  Result Function(Pointer<Uint8>, int, Pointer<Size>) encode,
  T Function(Uint8List) read,
  String operation,
) {
  final scratch = _encoderBuffer.value;
  if (scratch.busy) {
    return using(
      (arena) => _encodeReport(_EncoderBuffer(arena), encode, read, operation),
    );
  }
  scratch.busy = true;
  try {
    return _encodeReport(scratch, encode, read, operation);
  } finally {
    scratch.busy = false;
  }
}

T _encodeReport<T>(
  _EncoderBuffer scratch,
  Result Function(Pointer<Uint8>, int, Pointer<Size>) encode,
  T Function(Uint8List) read,
  String operation,
) {
  final written = scratch.written;
  final result = encode(scratch.data, _EncoderBuffer.capacity, written);
  if (result != .outOfSpace) {
    checkResultCode(result.value, operation: operation);
    return read(scratch.data.asTypedList(written.value));
  }
  final capacity = written.value;
  final data = malloc<Uint8>(capacity);
  try {
    checkResultCode(
      encode(data, capacity, written).value,
      operation: operation,
    );
    return read(data.asTypedList(written.value));
  } finally {
    malloc.free(data);
  }
}
