@Tags(['ffi'])
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:libghostty/libghostty.dart';
import 'package:libghostty/src/bindings/native_scratch.dart';
import 'package:libghostty/src/bindings/terminal/ffi.dart';
import 'package:test/test.dart';

void main() {
  group('NativeScratch', () {
    test('shared report storage is released by the last encoder', () {
      final keys = KeyEncoder();
      addTearDown(keys.dispose);
      final mouse = MouseEncoder();
      addTearDown(mouse.dispose);
      final event = KeyEvent()
        ..action = .press
        ..key = .arrowUp;
      addTearDown(event.dispose);

      expect(keys.encode(event), '\x1b[A');
      keys.dispose();
      expect(encoderScratch.isEmpty, isFalse);

      mouse.dispose();
      expect(encoderScratch.hasOwners, isFalse);
      expect(encoderScratch.isEmpty, isTrue);
    });

    test('failed creation leaves the previous owner count intact', () {
      final bindings = FfiTerminalBindings();
      final terminal = bindings.terminalNew(8, 2);
      try {
        expect(
          () => bindings.terminalNew(0, 2),
          throwsA(isA<InvalidValueException>()),
        );
        expect(bindings.terminalGetGeometry(terminal).rows, 2);
      } finally {
        bindings.terminalFree(terminal);
      }
      expect(terminalScratch.isEmpty, isTrue);
      expect(terminalScratch.hasOwners, isFalse);
    });

    test('shares aligned storage and rebuilds it after the last release', () {
      final scope = NativeScratch(32)..retain();
      addTearDown(scope.release);
      final slot = ScratchBuffer(scope, (alloc) {
        final byte = alloc<Uint8>();
        final word = alloc<Uint64>();
        final bytes = alloc<Uint8>(64);
        return (byte, word, bytes);
      });
      final (byte, word, bytes) = slot.value;
      expect(word.address % sizeOf<Uint64>(), 0);
      byte.value = 7;
      word.value = 42;
      bytes[63] = 99;
      expect(byte.value, 7);
      expect(word.value, 42);
      expect(bytes[63], 99);
      scope.release();
      scope.retain();
      expect(slot.value.$2.value, 0);
    });

    test('releases terminal scratch while a render snapshot is still live', () {
      final state = RenderState();
      addTearDown(state.dispose);
      for (final incremental in [false, true]) {
        final source = Terminal(cols: 8, rows: 2)..write(utf8.encode('abc'));
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final other = incremental ? decoder.ready() : decoder.decode();
        addTearDown(other.dispose);
        source.dispose();
        expect(terminalScratch.isEmpty, isFalse);
        expect(other.totalRows, 2);
        if (incremental) expect(decoder.next(), isNull);
        state.update(other);
        other.dispose();
        expect(terminalScratch.isEmpty, isTrue);
        expect(renderScratch.isEmpty, isFalse);
        final rows = RowIterator()..reset(state);
        addTearDown(rows.dispose);
        expect(rows.next(), isTrue);
      }
      state.dispose();
      expect(renderScratch.isEmpty, isTrue);
    });
  });
}
