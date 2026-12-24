@Tags(['wasm'])
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart'
    show InvalidValueException, SnapshotImageProgress, SnapshotPageProgress;
import 'package:libghostty/src/bindings/snapshot/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:test/test.dart';

import '../helpers/output_buffer_fault.dart';
import '../helpers/wasm_binding_fixture.dart';

void main() {
  group('WasmSnapshotBindings', () {
    group('snapshotEncode', () {
      const handle = LibGhosttyHandle.fromAddress(64);
      late OutputBufferFault fault;
      late WasmSnapshotBindings bindings;

      setUp(() {
        fault = OutputBufferFault('ghostty_snapshot_encode_buf');
        bindings = WasmSnapshotBindings(fault.harness.exports);
      });

      test(
        'copies large output before freeing it and reuses the small buffer',
        () {
          final fixedAllocations = fault.harness.allocations.length;

          final large = bindings.snapshotEncode(handle);
          final temporary = fault.harness.allocations.last;
          expect(temporary.$2, 5000);
          expect(fault.harness.frees, [temporary]);
          Memory(fault.harness.exports).writeU8(temporary.$1, 0xff);

          fault
            ..length = 3
            ..fill = 0x42;
          expect(bindings.snapshotEncode(handle), [0x42, 0x42, 0x42]);
          expect(large, List.filled(5000, 0x41));
          expect(fault.harness.allocations, hasLength(fixedAllocations + 1));
          expect(fault.harness.frees, [temporary]);
        },
      );

      test(
        'predicts repeated large snapshots and frees both buffers on growth',
        () {
          final fixed = fault.harness.allocations.length;

          bindings.snapshotEncode(handle);
          bindings.snapshotEncode(handle);
          fault.calls = 0;
          expect(bindings.snapshotEncode(handle), hasLength(5000));
          expect(fault.calls, 1);

          fault
            ..calls = 0
            ..length = 6000;
          expect(bindings.snapshotEncode(handle), hasLength(6000));
          expect(fault.calls, 1);

          fault
            ..calls = 0
            ..length = 10000;
          expect(bindings.snapshotEncode(handle), hasLength(10000));
          expect(fault.calls, 2);
          expect(fault.harness.frees, fault.harness.allocations.skip(fixed));
        },
      );

      test('frees the large buffer after a failed retry', () {
        fault.retryFailure = Result.invalidValue;

        expect(
          () => bindings.snapshotEncode(handle),
          throwsA(isA<InvalidValueException>()),
        );
        final temporary = fault.harness.allocations.last;
        expect(temporary.$2, 5000);
        expect(fault.harness.frees, [temporary]);

        fault
          ..length = 3
          ..fill = 0x42;
        expect(bindings.snapshotEncode(handle), [0x42, 0x42, 0x42]);
        expect(fault.harness.frees, [temporary]);
      });
    });

    for (final incremental in [false, true]) {
      test(
        'frees source after ${incremental ? 'incremental' : 'full'} decoding',
        () {
          final harness = FaultExports();
          final memory = Memory(harness.exports);
          final bindings = WasmSnapshotBindings(harness.exports);
          var decoderFreed = false;
          var ready = false;
          harness.object['ghostty_snapshot_decoder_new_buf'] =
              (JSNumber _, JSNumber out, JSNumber source, JSNumber length) {
                expect(memory.readBytes(source.toDartInt, length.toDartInt), [
                  1,
                  2,
                  3,
                ]);
                memory.writePtr(out.toDartInt, 64);
                return Result.success.value.toJS;
              }.toJS;
          harness.object['ghostty_snapshot_decoder_ready'] =
              (JSNumber _, JSNumber out) {
                ready = true;
                memory.writePtr(out.toDartInt, 96);
                return Result.success.value.toJS;
              }.toJS;
          harness.object['ghostty_snapshot_decoder_decode'] =
              (JSNumber _, JSNumber out) {
                if (ready) return Result.invalidValue.value.toJS;
                memory.writePtr(out.toDartInt, 96);
                return Result.success.value.toJS;
              }.toJS;
          harness.object['ghostty_snapshot_decoder_next'] = ((
            JSNumber _,
          ) => Result.noValue.value.toJS).toJS;
          harness.object['ghostty_snapshot_decoder_get'] =
              (JSNumber _, JSNumber data, JSNumber out) {
                expect(data.toDartInt, SnapshotDecoderData.sourceOffset.value);
                memory.writeU32(out.toDartInt, 3);
                return Result.success.value.toJS;
              }.toJS;
          harness.object['ghostty_snapshot_decoder_free'] = (JSNumber _) {
            decoderFreed = true;
          }.toJS;

          final sourceIndex = harness.allocations.length;
          final decoder = bindings.snapshotDecoderNew(
            Uint8List.fromList([1, 2, 3]),
          );
          final source = harness.allocations[sourceIndex];
          expect(harness.frees, isNot(contains(source)));

          if (incremental) {
            expect(bindings.snapshotDecoderReady(decoder).value, 96);
            expect(
              () => bindings.snapshotDecoderDecode(decoder),
              throwsA(isA<InvalidValueException>()),
            );
            expect(harness.frees, isNot(contains(source)));
            expect(bindings.snapshotDecoderNext(decoder), isNull);
          } else {
            expect(bindings.snapshotDecoderDecode(decoder).value, 96);
          }
          expect(harness.frees, [source]);
          expect(bindings.snapshotDecoderSourceOffset(decoder), 3);
          expect(bindings.snapshotDecoderNext(decoder), isNull);

          bindings.snapshotDecoderFree(decoder);
          expect(decoderFreed, isTrue);
          expect(harness.allocations.skip(sourceIndex), [source]);
          expect(harness.frees, [source]);
        },
      );
    }

    test('decodes page and image progress before reporting completion', () {
      final harness = FaultExports();
      final memory = Memory(harness.exports);
      var event = -1;
      harness.object['ghostty_snapshot_decoder_next'] = (JSNumber _) {
        event++;
        return (event < 2 ? Result.success : Result.noValue).value.toJS;
      }.toJS;
      harness.object['ghostty_snapshot_decoder_get'] =
          (JSNumber _, JSNumber data, JSNumber out) {
            if (data.toDartInt != SnapshotDecoderData.progressKind.value) {
              return Result.invalidValue.value.toJS;
            }
            memory.writeU32(out.toDartInt, event);
            return Result.success.value.toJS;
          }.toJS;
      harness.object['ghostty_snapshot_decoder_get_multi'] =
          (
                JSNumber _,
                JSNumber count,
                JSNumber keys,
                JSNumber values,
                JSNumber written,
              ) {
                final fields = event == 0
                    ? <int, int>{
                        SnapshotDecoderData.progressScreen.value:
                            TerminalScreen.primary.value,
                        SnapshotDecoderData.progressRows.value: 12,
                        SnapshotDecoderData.progressRemaining.value: 2,
                      }
                    : <int, int>{
                        SnapshotDecoderData.progressScreen.value:
                            TerminalScreen.alternate.value,
                        SnapshotDecoderData.progressImageId.value: 42,
                        SnapshotDecoderData.progressImageFrame.value: 3,
                        SnapshotDecoderData.progressImageBytes.value: 768,
                      };
                if (count.toDartInt != fields.length) {
                  return Result.invalidValue.value.toJS;
                }
                for (var i = 0; i < count.toDartInt; i++) {
                  final key = memory.readU32(keys.toDartInt + i * 4);
                  final value = fields[key];
                  if (value == null) return Result.invalidValue.value.toJS;
                  memory.writeU32(
                    memory.readPtr(values.toDartInt + i * 4),
                    value,
                  );
                }
                memory.writeU32(written.toDartInt, count.toDartInt);
                return Result.success.value.toJS;
              }
              .toJS;

      final bindings = WasmSnapshotBindings(harness.exports);
      const decoder = LibGhosttyHandle.fromAddress(64);
      final page =
          bindings.snapshotDecoderNext(decoder)! as SnapshotPageProgress;
      expect(
        (page.screen, page.rows, page.remaining),
        (TerminalScreen.primary, 12, 2),
      );
      final image =
          bindings.snapshotDecoderNext(decoder)! as SnapshotImageProgress;
      expect(
        (image.screen, image.imageId, image.frame, image.bytes),
        (TerminalScreen.alternate, 42, 3, 768),
      );
      expect(bindings.snapshotDecoderNext(decoder), isNull);
    });
  });
}
