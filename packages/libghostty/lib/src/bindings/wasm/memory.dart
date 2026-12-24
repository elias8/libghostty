import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../../generated/libghostty_wasm.g.dart';
import 'layouts.dart' show CellMemory;

extension _ExactDataView on JSDataView {
  external JSBigInt getBigUint64(int byteOffset, JSBoolean littleEndian);
}

extension _ByteCopy on JSUint8Array {
  external void set(JSUint8Array source, [int offset]);
}

final class Memory(GhosttyExports exports) implements CellMemory {
  // JavaScript uses doubles for integers and lacks ByteData.getInt64.
  static const _supportsInt64 = !identical(0, 0.0);
  static final _dartUint8ListType = Uint8List(0).runtimeType;

  // The memory object is stable. Its buffer can change on every grow.
  final _memory = exports.memory as web.Memory;
  JSArrayBuffer? _bufferObject;
  ByteBuffer? _unsharedBuffer;
  late ByteData _byteData;
  late Uint8List _bytes;

  @override
  ByteData get view {
    _refresh();
    return _byteData;
  }

  Uint8List readBytes(int addr, int len) {
    _refresh();
    _checkRange(addr, len);
    return _bytes.buffer.asUint8List(addr, len);
  }

  // The entire borrowed range was checked when acquiring the row. Growth
  // preserves shared prefixes, but even grow(0) detaches unshared views.
  @override
  @pragma('wasm:prefer-inline')
  int readBorrowedI64(int addr) {
    try {
      return _byteData.getInt64(addr, Endian.little);
    } on Object {
      if (_unsharedBuffer?.lengthInBytes != 0) rethrow;
      return view.getInt64(addr, Endian.little);
    }
  }

  void checkRange(int addr, int length) {
    _refresh();
    _checkRange(addr, length);
  }

  void copyInto(int addr, JSUint8Array destination) {
    destination.set(readBytes(addr, destination.toDart.length).toJS);
  }

  String readCString(int addr) {
    if (addr == 0) return '';
    _refresh();
    if (addr < 0 || addr >= _bytes.length) {
      throw StateError(
        'Invalid WebAssembly C string address: $addr '
        '(memory length ${_bytes.length})',
      );
    }
    final bytes = <int>[];
    for (var offset = addr; offset < _bytes.length; offset++) {
      final byte = _bytes[offset];
      if (byte == 0) {
        return utf8.decode(bytes);
      }
      bytes.add(byte);
    }
    throw StateError('Unterminated WebAssembly C string at address $addr');
  }

  double readF32(int addr) => view.getFloat32(addr, .little);

  int readI32(int addr) => view.getInt32(addr, .little);

  int readPtr(int addr) => readU32(addr);

  int readU16(int addr) => view.getUint16(addr, .little);

  int readU32(int addr) => view.getUint32(addr, .little);

  int readU64(int addr) {
    final lo = view.getUint32(addr, .little);
    final hi = view.getUint32(addr + 4, .little);
    // Uses multiplication by 2^32 instead of << 32 because JS
    // bitwise operators truncate to 32 bits.
    return lo + hi * 0x100000000;
  }

  JSBigInt readU64BigInt(int addr) {
    _refresh();
    _checkRange(addr, 8);
    return _byteData.toJS.getBigUint64(addr, true.toJS);
  }

  int readU8(int addr) => view.getUint8(addr);

  void writeBytes(int addr, List<int> bytes) {
    _refresh();
    _checkRange(addr, bytes.length);
    if (bytes is Uint8List) {
      if (bytes.length == 1) {
        _bytes[addr] = bytes[0];
      } else if (_supportsInt64 &&
          bytes.length >= 256 &&
          bytes.runtimeType == _dartUint8ListType) {
        // On dart2wasm, toJS copies Dart bytes one at a time. Copy eight
        // bytes per step instead. Browser views can overlap the destination,
        // so they still use TypedArray.set.
        final source = ByteData.sublistView(bytes);
        final target = _byteData;
        final end = bytes.length & ~7;
        var i = 0;
        for (; i < end; i += 8) {
          target.setInt64(addr + i, source.getInt64(i, .little), .little);
        }
        for (; i < bytes.length; i++) {
          target.setUint8(addr + i, bytes[i]);
        }
      } else {
        _bytes.toJS.set(bytes.toJS, addr);
      }
    } else {
      _bytes.buffer.asUint8List(addr, bytes.length).setAll(0, bytes);
    }
  }

  void writeF32(int addr, double val) => view.setFloat32(addr, val, .little);

  void writeF64(int addr, double val) => view.setFloat64(addr, val, .little);

  void writeI32(int addr, int val) => view.setInt32(addr, val, .little);

  void writePtr(int addr, int val) => writeU32(addr, val);

  void writeU16(int addr, int val) => view.setUint16(addr, val, .little);

  void writeU32(int addr, int val) => view.setUint32(addr, val, .little);

  void writeU64(int addr, int val) {
    view.setUint32(addr, val & 0xffffffff, .little);
    view.setUint32(addr + 4, val ~/ 0x100000000, .little);
  }

  void writeU8(int addr, int val) => view.setUint8(addr, val);

  void _checkRange(int addr, int length) {
    if (addr < 0 || length < 0 || addr > _bytes.length - length) {
      throw StateError(
        'WebAssembly memory range is out of bounds: address=$addr, '
        'length=$length, memory length=${_bytes.length}',
      );
    }
  }

  void _refresh() {
    // Even grow(0) detaches an unshared buffer and sets its length to zero.
    // Shared buffers stay attached, so compare their identity on every read.
    final cached = _unsharedBuffer;
    if (cached != null && cached.lengthInBytes != 0) return;
    final bufferObject = _memory.buffer;
    // Compare in JavaScript because Dart can wrap one buffer more than once.
    if (bufferObject == _bufferObject) return;
    final buffer = bufferObject.toDart;
    final view = JSDataView(bufferObject).toDart;
    final bytes = buffer.asUint8List();
    _bufferObject = bufferObject;
    _unsharedBuffer = bufferObject.isA<JSArrayBuffer>() ? buffer : null;
    _byteData = view;
    _bytes = bytes;
  }
}
