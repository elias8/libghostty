import '../../generated/libghostty_wasm.g.dart';
import '../../types/types.dart';
import 'allocator.dart';

/// Size and natural alignment of a pointer-sized scalar in the wasm32 ABI.
const wasm32PointerSize = 4;

/// A linear-memory allocation retained by a [WasmScratchPool].
///
/// The allocator owns the storage until [ScratchAllocator.free] is called.
/// The pool never stores a typed memory view for this allocation. Callers must
/// reacquire a current memory view after an export that may grow memory.
final class const ScratchAllocation({
  required final int address,
  required final int capacity,
  int? releaseAddress,
  int? releaseCapacity,
}) {
  final int releaseAddress = releaseAddress ?? address;
  final int releaseCapacity = releaseCapacity ?? capacity;
}

/// Allocates and releases regions in the WebAssembly module's linear memory.
///
/// Implementations must return a region whose capacity is at least the
/// requested length and whose address satisfies the requested alignment. A
/// returned allocation remains owned by the caller until it is passed to
/// [free] exactly once.
abstract interface class ScratchAllocator() {
  ScratchAllocation allocate({required int length, required int alignment});

  void free(ScratchAllocation allocation);
}

/// Uses the artifact's generic byte allocator for scratch storage.
final class const WasmExportScratchAllocator(final GhosttyExports _exports)
    implements ScratchAllocator {
  @override
  ScratchAllocation allocate({required int length, required int alignment}) {
    if (length == 0) return const ScratchAllocation(address: 0, capacity: 0);
    final allocationLength = length + alignment - 1;
    final baseAddress = _exports.allocateBytes(allocationLength);
    if (baseAddress == 0) throw const OutOfMemoryException();
    final address = (baseAddress + alignment - 1) ~/ alignment * alignment;
    return ScratchAllocation(
      address: address,
      capacity: length,
      releaseAddress: baseAddress,
      releaseCapacity: allocationLength,
    );
  }

  @override
  void free(ScratchAllocation allocation) {
    if (allocation.capacity == 0) return;
    _exports.freeBytes(allocation.releaseAddress, allocation.releaseCapacity);
  }
}

/// One active invocation frame owned by a [WasmScratchPool].
///
/// A frame is valid from [WasmScratchPool.acquire] until [release]. It must
/// not be retained across ABI operations or used after release.
final class WasmScratchFrame._(final WasmScratchPool _pool) {
  final List<_VariableScratchSlot> _variableSlots = [];
  var _active = false;
  var _needsTrim = false;

  /// Releases this frame while retaining its allocated capacity for reuse.
  ///
  /// Retained capacity remains available to the next acquisition. Releasing
  /// the same frame more than once is harmless; nested frames must be released
  /// in reverse acquisition order.
  void release() => _pool._release(this);

  /// Returns the address of a variable byte region with at least [length]
  /// bytes.
  ///
  /// The address is valid while this frame is active.
  int variableAddress(int index, int length, {int alignment = 1}) {
    _checkActive();
    _validateIndex(index);
    if (length < 0) throw RangeError.range(length, 0, null, 'length');
    if (alignment < 1) {
      throw RangeError.range(alignment, 1, null, 'alignment');
    }
    final slot = _variableSlot(index);
    final capacity = _capacityFor(slot, length);
    // Row reads alternate between a struct and a pointer in the same slot.
    // A change in requested alignment need not invalidate the address.
    final misaligned =
        alignment != slot.alignment &&
        (slot.allocation?.address ?? 0) % alignment != 0;
    if (capacity != slot.capacity || misaligned) {
      _replaceVariableAllocation(slot, capacity, alignment);
    }
    slot.alignment = alignment;
    return slot.allocation?.address ?? 0;
  }

  ScratchAllocation _allocate({required int length, required int alignment}) {
    final allocation = _pool._allocator.allocate(
      length: length,
      alignment: alignment,
    );
    if (allocation.capacity < length ||
        allocation.address < 0 ||
        allocation.address % alignment != 0) {
      _pool._allocator.free(allocation);
      throw StateError('Scratch allocator returned an invalid allocation');
    }
    return allocation;
  }

  int _capacityFor(_VariableScratchSlot slot, int length) {
    final maxLength = _pool.maxVariableLength;
    if (length > maxLength) {
      throw RangeError.range(length, 0, maxLength, 'length');
    }
    if (length <= slot.capacity) {
      return slot.capacity;
    }

    var capacity = slot.capacity == 0 ? 1 : slot.capacity;
    while (capacity < length) {
      if (capacity > maxLength ~/ 2) {
        capacity = maxLength;
        break;
      }
      capacity *= 2;
    }
    return capacity;
  }

  void _checkActive() {
    if (!_active) throw StateError('Scratch frame is not active');
  }

  void _disposeAllocations() {
    for (final slot in _variableSlots) {
      if (slot.allocation case final allocation?) {
        _pool._allocator.free(allocation);
      }
    }
    _variableSlots.clear();
  }

  void _trimVariableAllocations() {
    if (!_needsTrim) return;
    for (var i = 0; i < _variableSlots.length; i++) {
      final slot = _variableSlots[i];
      if (i >= _pool.maxRetainedVariableSlots ||
          slot.capacity > _pool.maxRetainedVariableLength) {
        if (slot.allocation case final allocation?) {
          _pool._allocator.free(allocation);
        }
        slot.allocation = null;
      }
    }
    if (_variableSlots.length > _pool.maxRetainedVariableSlots) {
      _variableSlots.length = _pool.maxRetainedVariableSlots;
    }
    _needsTrim = false;
  }

  void _replaceVariableAllocation(
    _VariableScratchSlot slot,
    int capacity,
    int alignment,
  ) {
    final allocation = _allocate(length: capacity, alignment: alignment);
    if (allocation.capacity > _pool.maxRetainedVariableLength) {
      _needsTrim = true;
    }
    final old = slot.allocation;
    slot.allocation = allocation;
    if (old case final oldAllocation?) {
      _pool._allocator.free(oldAllocation);
    }
  }

  void _validateIndex(int index) {
    if (index < 0) throw RangeError.index(index, _variableSlots, 'index');
  }

  _VariableScratchSlot _variableSlot(int index) {
    while (_variableSlots.length <= index) {
      _variableSlots.add(_VariableScratchSlot());
      if (_variableSlots.length > _pool.maxRetainedVariableSlots) {
        _needsTrim = true;
      }
    }
    return _variableSlots[index];
  }
}

/// Reusable, reentrant WebAssembly scratch storage.
///
/// Nested calls use separate frames. Release each frame in a `finally`
/// block so the next call can reuse its allocations.
final class WasmScratchPool(
  final ScratchAllocator _allocator, {
  required final int maxVariableLength,
  final int maxRetainedVariableLength = 64 * 1024,
  final int maxRetainedVariableSlots = 16,
}) {
  static const defaultMaxVariableLength = 1 << 30;

  final _frames = <WasmScratchFrame>[];
  var _activeDepth = 0;
  var _disposed = false;

  this {
    if (maxVariableLength < 0) {
      throw RangeError.range(maxVariableLength, 0, null, 'maxVariableLength');
    }
    RangeError.checkNotNegative(
      maxRetainedVariableLength,
      'maxRetainedVariableLength',
    );
    RangeError.checkNotNegative(
      maxRetainedVariableSlots,
      'maxRetainedVariableSlots',
    );
  }

  /// Acquires the frame at the current nesting depth.
  WasmScratchFrame acquire() {
    if (_disposed) throw StateError('Scratch pool is disposed');
    final frame = _activeDepth < _frames.length
        ? _frames[_activeDepth]
        : WasmScratchFrame._(this);
    if (_activeDepth == _frames.length) _frames.add(frame);

    frame._active = true;
    _activeDepth++;
    return frame;
  }

  /// Releases every retained allocation. Repeated calls are harmless.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _activeDepth = 0;
    for (final frame in _frames) {
      frame._active = false;
      frame._disposeAllocations();
    }
  }

  void _release(WasmScratchFrame frame) {
    if (!frame._active) return;
    if (_activeDepth == 0 || !identical(frame, _frames[_activeDepth - 1])) {
      throw StateError('Scratch frames must be released in reverse order');
    }
    frame._trimVariableAllocations();
    frame._active = false;
    _activeDepth--;
  }
}

final class _VariableScratchSlot() {
  ScratchAllocation? allocation;
  var alignment = 1;

  int get capacity => allocation?.capacity ?? 0;
}
