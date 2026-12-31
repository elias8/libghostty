@Tags(['wasm'])
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:libghostty/src/bindings/wasm/scratch.dart';
import 'package:libghostty/src/generated/libghostty_wasm.g.dart';
import 'package:test/test.dart';

void main() {
  group('WasmScratchPool', () {
    test('release frees large storage but reuses small slots', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(
        allocator,
        maxVariableLength: 1024,
        maxRetainedVariableLength: 16,
        maxRetainedVariableSlots: 2,
      );
      final first = pool.acquire();
      final small = first.variableAddress(0, 8);
      final large = first.variableAddress(1, 128);
      final overflow = first.variableAddress(2, 8);
      first.release();
      expect(allocator.freedAddresses, [large, overflow]);
      expect(allocator.activeAllocations, {small});

      final second = pool.acquire();
      expect(second.variableAddress(0, 8), small);
      expect(second.variableAddress(1, 8), isNot(large));
      second.release();
      pool.dispose();
      expect(allocator.activeAllocations, isEmpty);
    });

    test('reuses a frame after a zero-length overflow slot', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(
        allocator,
        maxVariableLength: 64,
        maxRetainedVariableSlots: 1,
      );
      final first = pool.acquire();
      expect(first.variableAddress(2, 0, alignment: 8), 0);
      first.release();

      final second = pool.acquire();
      expect(allocator.allocations, 0);
      final overflow = second.variableAddress(2, 8);
      second.release();
      expect(allocator.freedAddresses, [overflow]);
      expect(allocator.activeAllocations, isEmpty);
      pool.dispose();
    });

    test('release trims overflow slots after failed growth', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(
        allocator,
        maxVariableLength: 64,
        maxRetainedVariableSlots: 1,
      );
      final first = pool.acquire();
      final retained = first.variableAddress(0, 8);
      final overflow = first.variableAddress(2, 8, alignment: 8);
      allocator.failAllocation = true;
      expect(
        () => first.variableAddress(2, 16, alignment: 8),
        throwsStateError,
      );
      expect(first.variableAddress(2, 8, alignment: 8), overflow);
      first.release();
      expect(allocator.freedAddresses, [overflow]);

      allocator.failAllocation = false;
      final second = pool.acquire();
      expect(second.variableAddress(0, 8), retained);
      expect(second.variableAddress(2, 0), 0);
      expect(allocator.activeAllocations, {retained});
      second.release();
      pool.dispose();
    });

    test(
      'release frees capacity above the limit returned by the allocator',
      () {
        final allocator = _TestScratchAllocator()..extraCapacity = 16;
        final pool = WasmScratchPool(
          allocator,
          maxVariableLength: 64,
          maxRetainedVariableLength: 16,
        );
        final first = pool.acquire();
        final address = first.variableAddress(0, 8);
        expect(allocator.requests, [(length: 8, alignment: 1)]);
        first.release();
        expect(allocator.freedAddresses, [address]);
        expect(allocator.activeAllocations, isEmpty);

        final second = pool.acquire();
        expect(second.variableAddress(0, 0), 0);
        second.release();
        pool.dispose();
        expect(allocator.freeCalls, 1);
      },
    );

    test('rejects variable length above the configured maximum', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(allocator, maxVariableLength: 8);
      final frame = pool.acquire();

      expect(() => frame.variableAddress(0, 9), throwsRangeError);
      frame.release();
      pool.dispose();
    });

    test('rejects a negative maximum length', () {
      final allocator = _TestScratchAllocator();

      expect(
        () => WasmScratchPool(allocator, maxVariableLength: -1),
        throwsRangeError,
      );
    });

    test('rejects an allocator region with invalid alignment', () {
      final allocator = _InvalidScratchAllocator();
      final pool = WasmScratchPool(allocator, maxVariableLength: 64);

      final frame = pool.acquire();
      expect(() => frame.variableAddress(0, 8, alignment: 8), throwsStateError);
      frame.release();
      expect(allocator.freeCalls, 1);
      pool.dispose();
    });

    test('frees an aligned region through its original Wasm allocation', () {
      final allocated = <int>[];
      final freed = <(int, int)>[];
      final exports = JSObject()
        ..['ghostty_wasm_alloc'] = ((JSNumber length) {
          allocated.add(length.toDartInt);
          return 1001.toJS;
        }).toJS
        ..['ghostty_wasm_free'] = ((JSNumber pointer, JSNumber length) {
          freed.add((pointer.toDartInt, length.toDartInt));
        }).toJS;
      final pool = WasmScratchPool(
        WasmExportScratchAllocator(GhosttyExports(exports)),
        maxVariableLength: 64,
      );
      final frame = pool.acquire();
      expect(frame.variableAddress(0, 8, alignment: 8), 1008);
      expect(allocated, [15]);
      frame.release();
      expect(freed, isEmpty);
      pool.dispose();
      expect(freed, [(1001, 15)]);
    });

    test('caps geometric growth at the configured maximum', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(allocator, maxVariableLength: 7);
      final frame = pool.acquire();

      frame.variableAddress(0, 7);

      expect(allocator.requests.single.length, 7);
      frame.release();
      pool.dispose();
    });
    test('dispose frees every retained allocation exactly once', () {
      final allocator = _TestScratchAllocator();
      final pool = WasmScratchPool(allocator, maxVariableLength: 64);
      addTearDown(pool.dispose);
      final first = pool.acquire();
      first.variableAddress(0, 4);
      first.release();
      final second = pool.acquire();
      second.variableAddress(1, 12);
      second.release();

      pool.dispose();
      pool.dispose();

      expect(allocator.freeCalls, 2);
      expect(allocator.activeAllocations, isEmpty);
    });
  });

  group('WasmScratchFrame', () {
    late _TestScratchAllocator allocator;
    late WasmScratchPool pool;

    setUp(() {
      allocator = _TestScratchAllocator();
      pool = WasmScratchPool(allocator, maxVariableLength: 64);
    });

    tearDown(() => pool.dispose());

    test('keeps storage separate across nested calls', () {
      final outer = pool.acquire();
      final outerAddress = outer.variableAddress(0, 8);
      final middle = pool.acquire();
      final middleAddress = middle.variableAddress(0, 8);
      final inner = pool.acquire();
      final innerAddress = inner.variableAddress(0, 8);

      expect({outerAddress, middleAddress, innerAddress}, hasLength(3));
      inner.release();
      expect(middle.variableAddress(0, 8), middleAddress);
      middle.release();
      expect(outer.variableAddress(0, 8), outerAddress);
      outer.release();
    });

    group('variableAddress', () {
      test('reuses a compatible address across alignment changes', () {
        final first = pool.acquire();
        final address = first.variableAddress(0, 8, alignment: 16);
        first.release();

        final second = pool.acquire();
        expect(second.variableAddress(0, 4, alignment: 4), address);
        expect(second.variableAddress(0, 8, alignment: 16), address);
        expect(allocator.allocations, 1);
        expect(allocator.freedAddresses, isEmpty);
        second.release();
      });

      test('replaces a misaligned slot only after allocation succeeds', () {
        final frame = pool.acquire();
        final address = frame.variableAddress(0, 8, alignment: 4);
        expect(address % 16, isNot(0));
        allocator.failAllocation = true;
        expect(
          () => frame.variableAddress(0, 8, alignment: 16),
          throwsStateError,
        );
        expect(frame.variableAddress(0, 8, alignment: 4), address);
        expect(allocator.freedAddresses, isEmpty);

        allocator.failAllocation = false;
        final aligned = frame.variableAddress(0, 8, alignment: 16);
        expect(aligned % 16, 0);
        expect(allocator.freedAddresses, [address]);
        frame.release();
      });

      test('grows a slot geometrically, freeing only retired allocations', () {
        final frame = pool.acquire();
        final first = frame.variableAddress(0, 3);
        final second = frame.variableAddress(0, 5);
        final third = frame.variableAddress(0, 9);

        expect(allocator.requests.map((request) => request.length), [4, 8, 16]);
        expect(allocator.freedAddresses, [first, second]);
        expect(allocator.activeAllocations, {third});
        frame.release();
      });

      test('returns an empty region for a zero-length variable request', () {
        final frame = pool.acquire();

        expect(frame.variableAddress(0, 0), 0);
        expect(allocator.allocations, 0);
        frame.release();
      });

      test('warm frames reuse retained capacity without allocating', () {
        final first = pool.acquire();
        final address = first.variableAddress(0, 12);
        first.release();

        for (final length in [16, 8, 12, 16]) {
          final next = pool.acquire();
          expect(next.variableAddress(0, length), address);
          next.release();
        }
        expect(allocator.allocations, 1);
        expect(allocator.freedAddresses, isEmpty);
      });

      test('rejects use after frame release', () {
        final frame = pool.acquire();
        frame.release();

        expect(() => frame.variableAddress(0, 1), throwsStateError);
      });
    });

    test('rejects release of a non-top frame', () {
      final outer = pool.acquire();
      final inner = pool.acquire();

      final outerAddress = outer.variableAddress(0, 8);
      final innerAddress = inner.variableAddress(0, 8);
      expect(outer.release, throwsStateError);
      expect(inner.variableAddress(0, 8), innerAddress);
      inner.release();
      expect(outer.variableAddress(0, 8), outerAddress);
      outer.release();
      final next = pool.acquire();
      expect(next.variableAddress(0, 8), outerAddress);
      next.release();
    });
  });
}

final class _TestScratchAllocator() implements ScratchAllocator {
  final List<({int length, int alignment})> requests = [];
  final List<int> freedAddresses = [];
  final Set<int> activeAllocations = {};
  var extraCapacity = 0;
  var failAllocation = false;
  var _nextAddress = 1000;
  var allocations = 0;
  var freeCalls = 0;

  @override
  ScratchAllocation allocate({required int length, required int alignment}) {
    if (failAllocation) throw StateError('Allocation failed');
    final address = (_nextAddress + alignment - 1) ~/ alignment * alignment;
    final allocation = ScratchAllocation(
      address: address,
      capacity: length + extraCapacity,
    );
    _nextAddress = address + allocation.capacity;
    allocations++;
    activeAllocations.add(allocation.address);
    requests.add((length: length, alignment: alignment));
    return allocation;
  }

  @override
  void free(ScratchAllocation allocation) {
    freeCalls++;
    freedAddresses.add(allocation.address);
    activeAllocations.remove(allocation.address);
  }
}

final class _InvalidScratchAllocator() implements ScratchAllocator {
  var freeCalls = 0;

  @override
  ScratchAllocation allocate({required int length, required int alignment}) =>
      ScratchAllocation(address: 1, capacity: length);

  @override
  void free(ScratchAllocation allocation) => freeCalls++;
}
