import '../../generated/libghostty_wasm.g.dart';
import '../../types/types.dart';
import 'allocator.dart';

final class WasmAllocationOwner._(final GhosttyExports _exports) {
  final _allocations = <(int, int)>[];

  int allocate(int length) {
    final pointer = _exports.allocateBytes(length);
    if (pointer == 0) throw const OutOfMemoryException();
    _allocations.add((pointer, length));
    // Ghostty aligns WASM allocations for every C scalar, including uint64_t.
    if (pointer % 8 != 0) {
      throw StateError('libghostty WASM allocator returned misaligned memory.');
    }
    return pointer;
  }

  static T create<T>(
    GhosttyExports exports,
    T Function(WasmAllocationOwner) build,
  ) {
    final owner = WasmAllocationOwner._(exports);
    try {
      return build(owner);
    } on Object {
      for (final (pointer, length) in owner._allocations.reversed) {
        exports.freeBytes(pointer, length);
      }
      rethrow;
    }
  }
}
