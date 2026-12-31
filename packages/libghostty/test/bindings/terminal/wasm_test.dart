@Tags(['wasm'])
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:libghostty/src/bindings/terminal/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/bindings/wasm/adapter.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/types.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import '../helpers/wasm_binding_fixture.dart';

void main() {
  final fixture = WasmBindingFixture();
  setUpAll(fixture.load);
  tearDownAll(fixture.close);

  group('WasmTerminalBindings', () {
    test('reuses linear memory and table slots after callback failures', () {
      final bindings = WasmTerminalBindings(fixture.exports, fixture.layout);
      final memory = Memory(fixture.exports);
      final table = fixture.exports['__indirect_function_table']! as web.Table;
      final bytes = Uint8List(65536)..[0] = 7;
      final failure = StateError('bell');
      void cycle() {
        final terminal = bindings.terminalNew(80, 24);
        try {
          bindings.terminalSetOnBell(terminal, () => throw failure);
          expect(
            () => bindings.terminalVtWrite(terminal, bytes),
            throwsA(same(failure)),
          );
          bindings.terminalSetOnBell(terminal, () {});
          bindings.terminalVtWrite(terminal, bytes);
        } finally {
          bindings.terminalFree(terminal);
        }
      }

      for (var i = 0; i < 8; i++) {
        cycle();
      }
      final length = table.length;
      final size = memory.view.lengthInBytes;
      for (var i = 0; i < 64; i++) {
        cycle();
      }
      expect(table.length, length);
      expect(memory.view.lengthInBytes, size);
    });

    test('distinguishes unlimited scrollback from the upstream reset', () {
      final bindings = WasmTerminalBindings(fixture.exports, fixture.layout);
      final terminal = bindings.terminalNew(8, 4);
      addTearDown(() => bindings.terminalFree(terminal));
      bindings.terminalSetScrollbackMaxBytes(terminal, null);
      expect(bindings.terminalGetScrollbackMaxBytes(terminal), isNull);
      expect(
        fixture.exports.ghostty_terminal_set(
          terminal.value,
          TerminalOption.scrollbackMaxBytes.value,
          0,
        ),
        Result.success.value,
      );
      expect(bindings.terminalGetScrollbackMaxBytes(terminal), 10000);
      bindings.terminalSetScrollbackMaxBytes(terminal, null);
      expect(bindings.terminalGetScrollbackMaxBytes(terminal), isNull);
    });

    test('reads updated coordinates and dimensions after memory grows', () {
      final bindings = WasmTerminalBindings(fixture.exports, fixture.layout);
      final terminal = bindings.terminalNew(8, 4);
      addTearDown(() => bindings.terminalFree(terminal));
      expect(bindings.terminalGetCursorY(terminal), 0);
      expect(bindings.terminalGetCursorX(terminal), 0);
      expect(bindings.terminalGetGeometry(terminal).cols, 8);
      expect(bindings.terminalGetWidthPx(terminal), 0);

      bindings.terminalResize(terminal, 12, 6, 8, 14);
      bindings.terminalVtWrite(
        terminal,
        Uint8List.fromList('\x1b[3;5H'.codeUnits),
      );
      (fixture.exports.memory as web.Memory).grow(1);

      expect(bindings.terminalGetWidthPx(terminal), 96);
      expect(bindings.terminalGetCursorY(terminal), 2);
      expect(bindings.terminalGetCursorX(terminal), 4);
      expect(
        bindings.terminalGetGeometry(terminal),
        const TerminalGeometry(cols: 12, rows: 6, widthPx: 96, heightPx: 84),
      );
    });

    test('reads packed cursor style and colors', () {
      final bindings = WasmTerminalBindings(fixture.exports, fixture.layout);
      final terminal = bindings.terminalNew(8, 4);
      addTearDown(() => bindings.terminalFree(terminal));
      bindings.terminalVtWrite(
        terminal,
        Uint8List.fromList('\x1b[1;3;4:3;38;2;12;34;56m'.codeUnits),
      );
      final style = bindings.terminalGetCursorStyle(terminal);
      expect(style.bold, isTrue);
      expect(style.italic, isTrue);
      expect(style.faint, isFalse);
      expect(style.underline, SgrUnderline.curly);
      expect(style.foreground, const RgbColor(12, 34, 56));
    });

    test('writes through ground and reports partial consumption', () {
      final bindings = WasmTerminalBindings(fixture.exports, fixture.layout);
      final terminal = bindings.terminalNew(8, 4);
      addTearDown(() => bindings.terminalFree(terminal));

      bindings.terminalVtWrite(terminal, Uint8List.fromList([0x1b, 0x5b]));
      expect(
        bindings.terminalWriteUntilGround(
          terminal,
          Uint8List.fromList('31mA'.codeUnits),
        ),
        3,
      );
      bindings.terminalVtWrite(terminal, Uint8List.fromList([0x1b, 0x5b]));
      expect(
        bindings.terminalWriteUntilGround(
          terminal,
          Uint8List.fromList('31'.codeUnits),
        ),
        isNull,
      );
    });

    test('handles unsupported Kitty options without hiding other failures', () {
      final harness = FaultExports()..poisonAllocations = true;
      harness.object['__indirect_function_table'] = web.Table(
        web.TableDescriptor(element: 'anyfunc', initial: 0),
      );
      var result = Result.unsupported.value;
      harness.object['ghostty_terminal_get'] = ((
        JSNumber _,
        JSNumber _,
        JSNumber _,
      ) => result.toJS).toJS;
      harness.object['ghostty_terminal_set'] = ((
        JSNumber _,
        JSNumber _,
        JSNumber _,
      ) => result.toJS).toJS;
      final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
      const terminal = LibGhosttyHandle.fromAddress(7);

      expect(bindings.terminalGetKittyImageMediumFile(terminal), isNull);
      expect(bindings.terminalGetKittyImageMediumSharedMem(terminal), isNull);
      expect(bindings.terminalGetKittyImageMediumTempFile(terminal), isNull);
      expect(bindings.terminalGetKittyImageStorageLimit(terminal), isNull);
      for (final value in [true, false, null]) {
        expect(
          () => bindings.terminalSetKittyImageMediumFile(
            terminal,
            enabled: value,
          ),
          throwsA(isA<UnsupportedException>()),
        );
        expect(
          () => bindings.terminalSetKittyImageMediumSharedMem(
            terminal,
            enabled: value,
          ),
          throwsA(isA<UnsupportedException>()),
        );
      }
      for (final value in ['/tmp/kitty', null]) {
        expect(
          () => bindings.terminalSetKittyImageMediumTempFile(terminal, value),
          throwsA(isA<UnsupportedException>()),
        );
      }
      for (final value in [42, null]) {
        expect(
          () => bindings.terminalSetKittyImageStorageLimit(terminal, value),
          throwsA(isA<UnsupportedException>()),
        );
      }
      expect(
        () => bindings.terminalGetTitle(terminal),
        throwsA(isA<UnsupportedException>()),
      );
      expect(
        () => bindings.terminalSetTitle(terminal, 'title'),
        throwsA(isA<UnsupportedException>()),
      );

      result = Result.invalidValue.value;
      expect(
        () => bindings.terminalGetKittyImageMediumFile(terminal),
        throwsA(isA<InvalidValueException>()),
      );
      expect(
        () => bindings.terminalSetKittyImageMediumTempFile(terminal, null),
        throwsA(isA<InvalidValueException>()),
      );
      expect(harness.frees, harness.allocations);
    });

    group('terminalPaste', () {
      test(
        'paste owns one block and releases it after retry and rejection',
        () {
          final harness = FaultExports()..poisonAllocations = true;
          final table = web.Table(
            web.TableDescriptor(element: 'anyfunc', initial: 0),
          );
          harness.object['__indirect_function_table'] = table;
          final memory = Memory(harness.exports);
          var accepted = true;
          harness.object['ghostty_terminal_paste'] =
              (JSNumber _, JSNumber paste, JSNumber written) {
                expect(paste.toDartInt % 4, 0);
                expect(memory.readU8(written.toDartInt), 0);
                final mimes = memory.readPtr(
                  paste.toDartInt + fixture.layout.pasteMimes,
                );
                expect(mimes % 4, 0);
                expect(memory.readU32(mimes + fixture.layout.stringLen), 10);
                expect(
                  memory.readBytes(memory.readPtr(mimes), 10),
                  'text/plain'.codeUnits,
                );
                if (accepted) memory.writeU8(written.toDartInt, 1);
                return Result.success.value.toJS;
              }.toJS;
          final bindings = WasmTerminalBindings(
            harness.exports,
            fixture.layout,
          );

          harness.failAt = harness.attempts + 1;

          expect(
            () => bindings.terminalPaste(
              const .fromAddress(7),
              PasteRequest.text('retry me'),
            ),
            throwsA(isA<OutOfMemoryException>()),
          );
          expect(harness.frees, isEmpty);

          harness.failAt = null;
          expect(
            bindings.terminalPaste(
              const .fromAddress(7),
              PasteRequest.text('retry me'),
            ),
            isTrue,
          );
          expect(harness.allocations, hasLength(1));
          expect(harness.frees, harness.allocations);

          accepted = false;
          expect(
            bindings.terminalPaste(
              const .fromAddress(7),
              PasteRequest.text('retry me'),
            ),
            isFalse,
          );
          expect(harness.allocations, hasLength(2));
          expect(harness.frees, harness.allocations);
        },
      );

      test(
        'MIME reader isolates reentrant writes and releases failed storage',
        () {
          final harness = FaultExports();
          final table = web.Table(
            web.TableDescriptor(element: 'anyfunc', initial: 1),
          );
          harness.object['__indirect_function_table'] = table;
          final memory = Memory(harness.exports);
          late PasteSink borrowed;
          var nested = false;
          var writes = 0;
          var chunks = [
            Uint8List.fromList([1, 2, 3]),
          ];
          late Uint8List outerBytes;
          late Uint8List nestedBytes;
          table.set(
            0,
            wrapJsAsWasmFunction(
              (JSNumber _, JSNumber pointer, JSNumber length) {
                writes++;
                if (nested) {
                  expect(
                    memory.readBytes(pointer.toDartInt, length.toDartInt),
                    [4, 5],
                  );
                  nestedBytes.buffer.toJS.callMethod<JSArrayBuffer>(
                    'transfer'.toJS,
                  );
                  expect(nestedBytes.buffer.lengthInBytes, 0);
                } else {
                  expect(
                    memory.readBytes(pointer.toDartInt, length.toDartInt),
                    outerBytes,
                  );
                  nested = true;
                  try {
                    nestedBytes = JSUint8Array.withLength(2).toDart
                      ..setAll(0, [4, 5]);
                    expect(borrowed.write(nestedBytes), isTrue);
                  } finally {
                    nested = false;
                  }
                  expect(
                    memory.readBytes(pointer.toDartInt, length.toDartInt),
                    outerBytes,
                  );
                }
                return 1.toJS;
              }.toJS,
              ['i32', 'i32', 'i32'],
              ['i32'],
            ),
          );
          memory.writePtr(128 + fixture.layout.writerWrite, 0);
          memory.writePtr(128 + fixture.layout.writerUserdata, 0);
          harness.object['ghostty_terminal_paste'] =
              (JSNumber _, JSNumber paste, JSNumber written) {
                final reader = memory.readU32(
                  paste.toDartInt + fixture.layout.pasteReader,
                );
                final mime = memory.readPtr(
                  paste.toDartInt + fixture.layout.pasteMimes,
                );
                final accepted =
                    (table.get(reader)! as JSFunction).callAsFunction(
                          null,
                          0.toJS,
                          mime.toJS,
                          128.toJS,
                        )!
                        as JSNumber;
                memory.writeU8(written.toDartInt, accepted.toDartInt);
                return Result.success.value.toJS;
              }.toJS;
          final bindings = WasmTerminalBindings(
            harness.exports,
            fixture.layout,
          );
          final request = PasteRequest.mime(
            source: .text,
            mimes: const ['text/plain'],
            read: (_, sink) {
              borrowed = sink;
              for (final bytes in chunks) {
                outerBytes = bytes;
                if (!sink.write(bytes)) return false;
              }
              return true;
            },
          );

          expect(
            bindings.terminalPaste(const .fromAddress(7), request),
            isTrue,
          );

          expect(writes, 2);
          expect(harness.frees, unorderedEquals(harness.allocations));
          expect(() => borrowed.write(Uint8List(0)), throwsStateError);

          harness.failAt = harness.attempts + 2;
          expect(
            () => bindings.terminalPaste(const .fromAddress(7), request),
            throwsA(isA<OutOfMemoryException>()),
          );
          expect(harness.frees, unorderedEquals(harness.allocations));
          expect(
            () => borrowed.write(Uint8List.fromList([6])),
            throwsStateError,
          );

          harness.failAt = null;
          expect(
            bindings.terminalPaste(const .fromAddress(7), request),
            isTrue,
          );
          expect(writes, 4);
          expect(harness.frees, unorderedEquals(harness.allocations));

          harness.failAt = harness.attempts + 3;
          expect(
            () => bindings.terminalPaste(const .fromAddress(7), request),
            throwsA(isA<OutOfMemoryException>()),
          );
          expect(writes, 5);
          expect(harness.frees, unorderedEquals(harness.allocations));
          expect(() => borrowed.write(Uint8List(0)), throwsStateError);

          harness.failAt = null;
          chunks = [
            Uint8List.fromList([1, 2, 3]),
            Uint8List.fromList([1, 2, 3, 4, 5, 6, 7]),
            Uint8List.fromList([8, 9]),
          ];
          final allocationCount = harness.allocations.length;

          expect(
            bindings.terminalPaste(const .fromAddress(7), request),
            isTrue,
          );
          expect(writes, 11);
          expect(
            harness.allocations
                .skip(allocationCount + 1)
                .map((value) => value.$2),
            [3, 2, 7, 2, 2],
          );
          expect(harness.frees, unorderedEquals(harness.allocations));
        },
      );

      test('paste dispatcher restores readers and releases nested slots', () {
        final harness = FaultExports();
        final memory = Memory(harness.exports);
        final table = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 1, maximum: 3),
        );
        harness.object['__indirect_function_table'] = table;
        final output = <int, List<int>>{};
        table.set(
          0,
          wrapJsAsWasmFunction(
            (int id, int pointer, int length) {
              output
                  .putIfAbsent(id, () => [])
                  .addAll(memory.readBytes(pointer, length));
              return 1;
            }.toJS,
            ['i32', 'i32', 'i32'],
            ['i32'],
          ),
        );
        var depth = 0;
        JSFunction? cachedReader;
        harness.object['ghostty_terminal_paste'] =
            (JSNumber terminal, JSNumber paste, JSNumber written) {
              final readerIndex = memory.readU32(
                paste.toDartInt + fixture.layout.pasteReader,
              );
              final reader = table.get(readerIndex)! as JSFunction;
              cachedReader = reader;
              final writer = 128 + depth * 32;
              memory.writePtr(writer + fixture.layout.writerWrite, 0);
              memory.writePtr(
                writer + fixture.layout.writerUserdata,
                terminal.toDartInt,
              );
              final mime = memory.readPtr(
                paste.toDartInt + fixture.layout.pasteMimes,
              );
              depth++;
              try {
                final accepted =
                    reader.callAsFunction(null, 0.toJS, mime.toJS, writer.toJS)!
                        as JSNumber;
                memory.writeU8(written.toDartInt, accepted.toDartInt);
              } finally {
                depth--;
              }
              return Result.success.value.toJS;
            }.toJS;
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        final failure = StateError('reader failed');

        PasteRequest mime(bool Function(PasteSink) read) => PasteRequest.mime(
          source: .text,
          mimes: const ['text/plain'],
          read: (_, sink) => read(sink),
        );

        bool paste(int id, PasteRequest request) =>
            bindings.terminalPaste(.fromAddress(id), request);

        void expectReleased() {
          for (var index = 1; index < table.length; index++) {
            expect(table.get(index), isNull);
          }
          expect(
            (cachedReader!.callAsFunction(null, 0.toJS, 0.toJS, 0.toJS)!
                    as JSNumber)
                .toDartInt,
            0,
          );
          expect(harness.frees, unorderedEquals(harness.allocations));
        }

        expect(paste(7, PasteRequest.text('\x01')), isTrue);
        expectReleased();

        expect(
          () => paste(7, mime((_) => throw failure)),
          throwsA(same(failure)),
        );
        expectReleased();

        expect(
          paste(7, mime((sink) => sink.write(Uint8List.fromList([2])))),
          isTrue,
        );
        expectReleased();

        expect(
          paste(
            7,
            mime((outer) {
              expect(outer.write(Uint8List.fromList([3])), isTrue);
              expect(
                paste(
                  8,
                  mime((inner) {
                    expect(
                      () => paste(9, PasteRequest.text('unregistered')),
                      throwsA(anything),
                    );
                    expect(outer.write(Uint8List.fromList([4])), isTrue);
                    return inner.write(Uint8List.fromList([9]));
                  }),
                ),
                isTrue,
              );
              expect(paste(8, PasteRequest.text('\n')), isTrue);
              expect(
                () => paste(8, mime((_) => throw failure)),
                throwsA(same(failure)),
              );
              return outer.write(Uint8List.fromList([5]));
            }),
          ),
          isTrue,
        );
        expect(output, {
          7: [1, 2, 3, 4, 5],
          8: [9, 10],
        });
        expect(table.length, 3);
        expectReleased();
      });

      test('paste table growth failure releases transfer storage', () {
        final harness = FaultExports();
        final table = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0, maximum: 0),
        );
        harness.object['__indirect_function_table'] = table;
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        var reads = 0;
        final request = PasteRequest.mime(
          source: .text,
          mimes: const ['text/plain'],
          read: (_, _) {
            reads++;
            return true;
          },
        );

        for (var attempt = 0; attempt < 2; attempt++) {
          expect(
            () => bindings.terminalPaste(const .fromAddress(7), request),
            throwsA(anything),
          );
          expect(reads, 0);
          expect(table.length, 0);
          expect(harness.frees, unorderedEquals(harness.allocations));
        }
      });
    });

    group('terminalVtWrite', () {
      FaultExports writeHarness({required int memoryMiB}) {
        final harness = FaultExports();
        final pages = memoryMiB * 1024 * 1024 ~/ 65536;
        harness.object['memory'] = web.Memory(
          web.MemoryDescriptor(initial: pages, maximum: pages),
        );
        harness.object['__indirect_function_table'] = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0),
        );
        return harness;
      }

      test('short writes survive allocation failure, growth and nesting', () {
        final harness = FaultExports()..failAt = 1;
        harness.object['__indirect_function_table'] = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0),
        );
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        final memory = Memory(harness.exports);
        final inner = Uint8List.fromList([0xff, 0, 0x80]);
        var nestedWrites = 0;
        late Uint8List outer;
        harness.object['ghostty_terminal_vt_write'] =
            (JSNumber terminal, JSNumber pointer, JSNumber size) {
              final address = pointer.toDartInt;
              final length = size.toDartInt;
              if (terminal.toDartInt == 8) {
                expect(memory.readBytes(address, length), inner);
                nestedWrites++;
                return;
              }
              harness.memory.grow(0);
              bindings.terminalVtWrite(const .fromAddress(8), inner);
              expect(memory.readBytes(address, length), outer);
            }.toJS;

        void write() => bindings.terminalVtWrite(const .fromAddress(7), outer);
        outer = Uint8List.fromList([0xff]);
        expect(write, throwsA(isA<OutOfMemoryException>()));
        write();
        for (final length in [8, 9, 256, 257, 1]) {
          final bytes = Uint8List.fromList([
            for (var i = 0; i <= length; i++) (i * 37 + length) & 0xff,
          ]);
          outer = Uint8List.sublistView(bytes, 1);
          write();
        }
        expect(nestedWrites, 6);
      });

      for (final length in [70 * 1024, 1024 * 1024, 16 * 1024 * 1024]) {
        test('write storage retention at $length bytes', () {
          final harness = writeHarness(
            memoryMiB: length > 1024 * 1024 ? 64 : 4,
          );
          final memory = Memory(harness.exports);
          final payload = Uint8List(length)..last = 0x5a;
          var writes = 0;
          harness.object['ghostty_terminal_vt_write'] =
              (JSNumber _, JSNumber pointer, JSNumber size) {
                final address = pointer.toDartInt;
                expect(size.toDartInt, payload.length);
                expect(
                  harness.frees.map((block) => block.$1),
                  isNot(contains(address)),
                );
                expect(memory.readBytes(address, size.toDartInt), payload);
                writes++;
              }.toJS;
          final bindings = WasmTerminalBindings(
            harness.exports,
            fixture.layout,
          );
          bindings.terminalVtWrite(const .fromAddress(7), payload);
          final first = harness.allocations.single;
          bindings.terminalVtWrite(const .fromAddress(8), payload);
          expect(writes, 2);
          if (length <= 1024 * 1024) {
            expect(harness.allocations, [first]);
            expect(harness.frees, isEmpty);
          } else {
            expect(harness.allocations, hasLength(2));
            expect(harness.frees, unorderedEquals(harness.allocations));
          }
        });
      }

      test('oversize write remains live across nested writes', () {
        final harness = writeHarness(memoryMiB: 32);
        final memory = Memory(harness.exports);
        final outer = Uint8List(16 * 1024 * 1024)..last = 0x5a;
        final inner = Uint8List(70 * 1024)..last = 0xa5;
        late WasmTerminalBindings bindings;
        var depth = 0;
        harness.object['ghostty_terminal_vt_write'] =
            (JSNumber _, JSNumber pointer, JSNumber size) {
              final address = pointer.toDartInt;
              final freed = harness.frees.map((block) => block.$1);
              expect(freed, isNot(contains(address)));
              if (depth == 0) {
                depth++;
                bindings.terminalVtWrite(const .fromAddress(8), inner);
                depth--;
                expect(memory.readBytes(address, size.toDartInt), outer);
                expect(freed, isNot(contains(address)));
              } else {
                expect(memory.readBytes(address, size.toDartInt), inner);
              }
            }.toJS;
        bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        bindings.terminalVtWrite(const .fromAddress(7), outer);
        expect(harness.allocations, hasLength(2));
        expect(harness.frees, [harness.allocations.first]);
      });

      test('failed burst preserves reusable storage and permits retry', () {
        final harness = writeHarness(memoryMiB: 4);
        final memory = Memory(harness.exports);
        final small = Uint8List(70 * 1024)..last = 0x5a;
        final burst = Uint8List(2 * 1024 * 1024)..last = 0xa5;
        var writes = 0;
        harness.object['ghostty_terminal_vt_write'] =
            (JSNumber _, JSNumber pointer, JSNumber size) {
              expect(
                memory.readBytes(pointer.toDartInt, size.toDartInt),
                size.toDartInt == small.length ? small : burst,
              );
              writes++;
            }.toJS;
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        bindings.terminalVtWrite(const .fromAddress(7), small);
        final retained = harness.allocations.single;
        harness.failAt = harness.attempts + 1;
        expect(
          () => bindings.terminalVtWrite(const .fromAddress(7), burst),
          throwsA(isA<OutOfMemoryException>()),
        );
        expect(harness.frees, isEmpty);
        harness.failAt = null;
        bindings.terminalVtWrite(const .fromAddress(7), small);
        expect(harness.allocations, [retained]);
        bindings.terminalVtWrite(const .fromAddress(7), burst);
        expect(writes, 3);
        expect(harness.frees, unorderedEquals(harness.allocations));
        bindings.terminalVtWrite(const .fromAddress(7), small);
        expect(writes, 4);
        expect(harness.allocations, hasLength(3));
        expect(harness.frees, isNot(contains(harness.allocations.last)));
      });
    });

    group('terminalSetOnEnquiry', () {
      test('reuses reply buffers after an allocation failure', () {
        final harness = FaultExports();
        final table = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0),
        );
        harness.object['__indirect_function_table'] = table;
        final memory = Memory(harness.exports);
        var callbackIndex = 0;
        harness.object['ghostty_terminal_set'] =
            (JSNumber _, JSNumber _, JSNumber pointer) {
              callbackIndex = pointer.toDartInt;
              return Result.success.value.toJS;
            }.toJS;
        harness.object['ghostty_terminal_free'] = ((JSNumber _) {}).toJS;
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        var reply = Uint8List.fromList([1, 2, 3]);
        bindings.terminalSetOnEnquiry(const .fromAddress(7), () => reply);

        void invoke() {
          (table.get(callbackIndex)! as JSFunction).callAsFunction(
            null,
            64.toJS,
            7.toJS,
            0.toJS,
          );
        }

        invoke();
        final firstPointer = memory.readU32(64);
        final allocations = harness.allocations.length;
        invoke();

        expect(harness.allocations, hasLength(allocations));
        expect(memory.readU32(64), firstPointer);

        reply = Uint8List(0);
        invoke();
        final emptyPointer = memory.readU32(64);
        expect(memory.readU32(64 + fixture.layout.stringLen), 0);
        expect(harness.allocations.last, (emptyPointer, 1));
        expect(harness.frees, contains((firstPointer, 3)));

        final emptyAllocations = harness.allocations.length;
        invoke();

        expect(harness.allocations, hasLength(emptyAllocations));

        harness.failAt = harness.attempts + 1;
        reply = Uint8List.fromList([4, 5]);
        invoke();

        expect(memory.readU32(64), 0);
        expect(memory.readU32(64 + fixture.layout.stringLen), 0);
        expect(harness.frees, isNot(contains((emptyPointer, 1))));

        harness.failAt = null;

        reply = Uint8List(0);
        invoke();

        expect(memory.readU32(64), emptyPointer);

        bindings.terminalFree(const .fromAddress(7));
        expect(harness.frees, contains((emptyPointer, 1)));
      });

      test('self clear frees reply storage only after native consumption', () {
        final harness = FaultExports();
        final table = web.Table(
          web.TableDescriptor(element: 'anyfunc', initial: 0),
        );
        harness.object['__indirect_function_table'] = table;
        final memory = Memory(harness.exports);
        var callbackIndex = 0;
        harness.object['ghostty_terminal_set'] =
            (JSNumber _, JSNumber _, JSNumber index) {
              callbackIndex = index.toDartInt;
              return Result.success.value.toJS;
            }.toJS;
        harness.object['ghostty_terminal_free'] = ((JSNumber _) {}).toJS;
        late (int, int) replyAllocation;
        harness.object['ghostty_terminal_vt_write'] =
            (JSNumber _, JSNumber _, JSNumber _) {
              final callback = table.get(callbackIndex)! as JSFunction;
              callback.callAsFunction(null, 64.toJS, 7.toJS, 0.toJS);
              final pointer = memory.readU32(64);
              final length = memory.readU32(64 + fixture.layout.stringLen);
              replyAllocation = (pointer, length);
              expect(memory.readBytes(pointer, length), [1, 2, 3]);
              expect(harness.frees, isNot(contains(replyAllocation)));
            }.toJS;
        final bindings = WasmTerminalBindings(harness.exports, fixture.layout);
        bindings.terminalSetOnEnquiry(const .fromAddress(7), () {
          bindings.terminalSetOnEnquiry(const .fromAddress(7), null);
          return Uint8List.fromList([1, 2, 3]);
        });

        bindings.terminalVtWrite(
          const .fromAddress(7),
          Uint8List.fromList([5]),
        );

        expect(
          harness.frees.where((value) => value == replyAllocation),
          hasLength(1),
        );

        bindings.terminalFree(const .fromAddress(7));
        expect(
          harness.frees.where((value) => value == replyAllocation),
          hasLength(1),
        );
      });
    });
  });
}
