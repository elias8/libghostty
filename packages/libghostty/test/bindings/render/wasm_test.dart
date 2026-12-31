@Tags(['wasm'])
library;

import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:libghostty/src/bindings/render/wasm.dart';
import 'package:libghostty/src/bindings/terminal/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/bindings/wasm/memory.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/types.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import '../helpers/wasm_binding_fixture.dart';

@JS('String')
external JSString _stringify(JSAny value);

@JS('BigInt')
external JSBigInt _bigInt(JSString value);

void main() {
  final fixture = WasmBindingFixture();
  setUpAll(fixture.load);
  tearDownAll(fixture.close);

  group('GhosttyExports', () {
    test(
      'cell and row getters retain bit 63 and supplementary codepoint bits',
      () {
        final exports = fixture.exports;
        final memory = Memory(exports);
        final buffer = exports.ghostty_wasm_alloc(32);
        expect(buffer, isNot(0));
        try {
          final cell = _bigInt('9223372036855290120'.toJS);
          final row = _bigInt('9223372041149743104'.toJS);
          final keys = buffer;
          final values = buffer + 4;
          final written = buffer + 8;
          final out = buffer + 16;

          expect(exports.ghostty_cell_get(cell, 1, out), 0);
          expect(memory.readU32(out), 0x1f642);

          memory.writeU32(keys, 1);
          memory.writePtr(values, out);
          memory.writeU32(out, 0);
          memory.writeU32(written, 0);
          expect(
            exports.ghostty_cell_get_multi(cell, 1, keys, values, written),
            0,
          );
          expect(memory.readU32(written), 1);
          expect(memory.readU32(out), 0x1f642);

          expect(exports.ghostty_row_get(row, 1, out), 0);
          expect(memory.readU8(out), 1);

          memory.writeU8(out, 0);
          memory.writeU32(written, 0);
          expect(
            exports.ghostty_row_get_multi(row, 1, keys, values, written),
            0,
          );
          expect(memory.readU32(written), 1);
          expect(memory.readU8(out), 1);
        } finally {
          exports.ghostty_wasm_free(buffer, 32);
        }
      },
    );
  });

  group('WasmRenderBindings', () {
    test('only missing colors fall back to the default', () {
      final harness = FaultExports();
      var result = Result.noValue;
      harness.object['ghostty_render_state_row_cells_get'] = ((
        JSNumber _,
        JSNumber _,
        JSNumber _,
      ) => result.value.toJS).toJS;
      final render = WasmRenderBindings(harness.exports, fixture.layout);
      for (final read in [
        render.rowCellsGetFgColorArgb,
        render.rowCellsGetBgColorArgb,
      ]) {
        result = Result.noValue;
        expect(read(const .fromAddress(64)), isNull);
        result = Result.invalidValue;
        expect(
          () => read(const .fromAddress(64)),
          throwsA(isA<InvalidValueException>()),
        );
      }
    });

    test('reads codepoint buffers after memory growth', () {
      final harness = FaultExports();
      final memory = Memory(harness.exports);
      harness.object['ghostty_render_state_row_cells_get'] =
          (JSNumber _, JSNumber key, JSNumber output) {
            expect(key.toDartInt, RenderStateRowCellsData.graphemesBuf.value);
            final buffer = output.toDartInt;
            final data = memory.readU32(buffer + fixture.layout.bufferPtr);
            final capacity = memory.readU32(buffer + fixture.layout.bufferCap);
            expect(capacity, 3);
            expect(memory.readU32(buffer + fixture.layout.bufferLen), 0);
            harness.memory.grow(1);
            memory.writeU32(data, 0x1f642);
            memory.writeU32(data + 4, 0x301);
            memory.writeU32(buffer + fixture.layout.bufferLen, 2);
            return Result.success.value.toJS;
          }.toJS;
      final render = WasmRenderBindings(harness.exports, fixture.layout);
      expect(
        render.rowCellsGetGraphemes(const LibGhosttyHandle.fromAddress(64), 3),
        [0x1f642, 0x301],
      );
    });

    test('rowIteratorGetRawCells views survive growth and updates', () {
      final terminals = WasmTerminalBindings(fixture.exports, fixture.layout);
      final render = WasmRenderBindings(fixture.exports, fixture.layout);
      final terminal = terminals.terminalNew(8, 2);
      final state = render.renderStateNew();
      final rows = render.rowIteratorNew();
      addTearDown(() {
        render.rowIteratorFree(rows);
        render.renderStateFree(state);
        terminals.terminalFree(terminal);
      });
      terminals.terminalVtWrite(
        terminal,
        utf8.encode('\x1b[48;2;4;5;6m\x1b[2J\x1b[HA\r\n\x1b[0mB'),
      );
      render.renderStateUpdate(state, terminal);
      render.rowIteratorInit(rows, state);
      final first = RawCellsView();
      final second = RawCellsView();
      expect(render.rowIteratorNext(rows), isTrue);
      expect(render.rowIteratorGetRawCells(rows, first), isTrue);
      final decoded = RawCellData();
      expect(render.decodeRawCell(first, 0, decoded), isTrue);
      final before = _cellFields(decoded);
      expect(decoded.codepoint, 0x41);
      expect(render.decodeRawCell(first, -1, decoded), isFalse);
      expect(render.rowIteratorNext(rows), isTrue);
      expect(render.rowIteratorGetRawCells(rows, second), isTrue);
      expect(render.decodeRawCell(second, 0, decoded), isTrue);
      expect(decoded.codepoint, 0x42);
      expect(render.decodeRawCell(first, 0, decoded), isTrue);
      expect(_cellFields(decoded), before);

      (fixture.exports.memory as web.Memory).grow(1);
      expect(render.decodeRawCell(first, 0, decoded), isTrue);
      expect(_cellFields(decoded), before);
      expect(render.decodeRawCell(second, 0, decoded), isTrue);
      expect(decoded.codepoint, 0x42);

      first.clear();
      expect(render.decodeRawCell(first, 0, decoded), isFalse);
      expect(render.decodeRawCell(first, -1, decoded), isFalse);
      terminals.terminalVtWrite(terminal, utf8.encode('\x1b[HZ'));
      render.renderStateUpdate(state, terminal);
      render.rowIteratorInit(rows, state);
      expect(render.rowIteratorNext(rows), isTrue);
      expect(render.rowIteratorGetRawCells(rows, first), isTrue);
      expect(render.decodeRawCell(first, 0, decoded), isTrue);
      expect(decoded.codepoint, 0x5a);
      expect(render.decodeRawCell(first, first.length, decoded), isFalse);
      for (final width in [32, 4, 8]) {
        terminals.terminalResize(terminal, width, 2, 0, 0);
        terminals.terminalVtWrite(terminal, utf8.encode('\x1bcZ'));
        render.renderStateUpdate(state, terminal);
        render.rowIteratorInit(rows, state);
        expect(render.rowIteratorNext(rows), isTrue);
        expect(render.rowIteratorGetRawCells(rows, first), isTrue);
        expect(first.length, width);
        expect(render.decodeRawCell(first, 0, decoded), isTrue);
        expect(decoded.codepoint, 0x5a);
        expect(render.decodeRawCell(first, width, decoded), isFalse);
      }
    });

    test(
      'raw cell and row getters preserve all bits in single and multi calls',
      () {
        final harness = FaultExports();
        final memory = Memory(harness.exports);
        final captures = <String>[];

        void writeRaw(int address) {
          memory.writeU32(address, 0x0001f642);
          memory.writeU32(address + 4, 0x80000000);
        }

        JSNumber produce(JSNumber _, JSNumber out) {
          writeRaw(out.toDartInt);
          return 0.toJS;
        }

        harness.object['ghostty_grid_ref_cell'] = produce.toJS;
        harness.object['ghostty_grid_ref_row'] = produce.toJS;
        harness.object['ghostty_render_state_row_get'] =
            (JSNumber _, JSNumber key, JSNumber out) {
              writeRaw(out.toDartInt);
              return 0.toJS;
            }.toJS;

        harness.object['ghostty_render_state_row_cells_get_multi'] =
            ((
                  JSNumber _,
                  JSNumber count,
                  JSNumber keys,
                  JSNumber values,
                  JSNumber _,
                ) {
                  for (var i = 0; i < count.toDartInt; i++) {
                    final key = memory.readU32(keys.toDartInt + i * 4);
                    final out = memory.readPtr(values.toDartInt + i * 4);
                    memory.writeU32(out, 0);
                    memory.writeU32(out + 4, 0);
                    if (key == RenderStateRowCellsData.raw.value) {
                      writeRaw(out);
                    }
                  }
                  return 0.toJS;
                })
                .toJS;

        JSNumber capture(JSBigInt value) {
          captures.add(_stringify(value).toDart);
          return Result.invalidValue.value.toJS;
        }

        for (final domain in ['cell', 'row']) {
          harness.object['ghostty_${domain}_get'] = ((
            JSBigInt value,
            JSNumber _,
            JSNumber _,
          ) => capture(value)).toJS;
          harness.object['ghostty_${domain}_get_multi'] = ((
            JSBigInt value,
            JSNumber _,
            JSNumber _,
            JSNumber _,
            JSNumber _,
          ) => capture(value)).toJS;
        }

        final bindings = WasmRenderBindings(harness.exports, fixture.layout);
        const handle = LibGhosttyHandle.fromAddress(64);
        const ref = (node: 64, x: 0, y: 0);
        final cells = [
          bindings.gridRefCell(ref),
          bindings.rowCellsGetSummary(handle).rawCell,
        ];
        final rows = [
          bindings.gridRefRow(ref),
          bindings.rowIteratorGetRawRow(handle),
        ];

        for (final cell in cells) {
          expect(
            () => bindings.cellGetProtected(cell),
            throwsA(isA<InvalidValueException>()),
          );
          expect(
            () => bindings.cellGetSummary(cell),
            throwsA(isA<InvalidValueException>()),
          );
        }

        for (final row in rows) {
          expect(
            () => bindings.rowGetWrap(row),
            throwsA(isA<InvalidValueException>()),
          );
          expect(
            () => bindings.rowGetSummary(row),
            throwsA(isA<InvalidValueException>()),
          );
        }

        expect(
          captures,
          List<String>.filled(
            2 * (cells.length + rows.length),
            '9223372036854904386',
          ),
        );
      },
    );

    group('rowCellsGetStyle', () {
      for (final grow in [false, true]) {
        test(
          'preserves styles ${grow ? 'after growth' : 'without growth'}',
          () {
            final terminalBindings = WasmTerminalBindings(
              fixture.exports,
              fixture.layout,
            );
            final render = WasmRenderBindings(fixture.exports, fixture.layout);
            final terminal = terminalBindings.terminalNew(8, 1);
            final state = render.renderStateNew();
            final rows = render.rowIteratorNew();
            final cells = render.rowCellsNew();
            addTearDown(() {
              render.rowCellsFree(cells);
              render.rowIteratorFree(rows);
              render.renderStateFree(state);
              terminalBindings.terminalFree(terminal);
            });
            terminalBindings.terminalVtWrite(
              terminal,
              utf8.encode(
                'A\x1b[1;2;3;5;7;8;9;53m\x1b[4:3m'
                '\x1b[38;2;1;2;3m\x1b[48;2;4;5;6m\x1b[58;2;7;8;9mB'
                '\x1b[0;38;5;241;48;5;17;58;5;253mC',
              ),
            );
            render.renderStateUpdate(state, terminal);
            render.rowIteratorInit(rows, state);
            expect(render.rowIteratorNext(rows), isTrue);
            render.rowCellsInit(cells, rows);
            render.rowCellsSelect(cells, 0);
            final words = CellStyleWords();
            render.rowCellsGetStyle(cells, words);
            expect(words.value, const Style());
            if (grow) (fixture.exports.memory as web.Memory).grow(1);
            render.rowCellsSelect(cells, 1);
            render.rowCellsGetStyle(cells, words);
            expect(
              words.value,
              const Style(
                bold: true,
                faint: true,
                italic: true,
                blink: true,
                inverse: true,
                invisible: true,
                overline: true,
                strikethrough: true,
                underline: SgrUnderline.curly,
                foreground: RgbColor(1, 2, 3),
                background: RgbColor(4, 5, 6),
                underlineColor: RgbColor(7, 8, 9),
              ),
            );
            render.rowCellsSelect(cells, 2);
            render.rowCellsGetStyle(cells, words);
            expect(
              words.value,
              const Style(
                foreground: PaletteColor(241),
                background: PaletteColor(17),
                underlineColor: PaletteColor(253),
              ),
            );
          },
        );
      }

      test('style reads reuse storage across growth, failure and retry', () {
        final harness = FaultExports();
        final memory = Memory(harness.exports);
        var calls = 0;
        harness.object['ghostty_render_state_row_cells_get'] =
            (JSNumber _, JSNumber key, JSNumber output) {
              expect(key.toDartInt, RenderStateRowCellsData.style.value);
              final address = output.toDartInt;
              harness.memory.grow(1);
              if (++calls == 2) {
                // Decoding this failed output would read an invalid color tag.
                memory.writeU8(address + fixture.layout.styleFg, 255);
                return Result.invalidValue.value.toJS;
              }
              memory.writeBytes(address, Uint8List(fixture.layout.styleSize));
              if (calls == 3) return Result.success.value.toJS;
              void color(int offset, StyleColorTag tag, int r, int g, int b) {
                memory.writeU8(address + offset, tag.value);
                memory.writeU8(
                  address + offset + fixture.layout.styleColorR,
                  r,
                );
                memory.writeU8(
                  address + offset + fixture.layout.styleColorG,
                  g,
                );
                memory.writeU8(
                  address + offset + fixture.layout.styleColorB,
                  b,
                );
              }

              color(fixture.layout.styleFg, StyleColorTag.palette, 241, 0, 0);
              color(fixture.layout.styleBg, StyleColorTag.rgb, 4, 128, 255);
              color(
                fixture.layout.styleUnderlineColor,
                StyleColorTag.none,
                0,
                0,
                0,
              );
              memory.writeU16(
                address + fixture.layout.styleFlags,
                (1 << 1) |
                    (1 << 3) |
                    (1 << 5) |
                    (1 << 7) |
                    (SgrUnderline.dashed.value << 8),
              );
              return Result.success.value.toJS;
            }.toJS;
        final render = WasmRenderBindings(harness.exports, fixture.layout);
        final allocations = harness.attempts;
        const cells = LibGhosttyHandle.fromAddress(64);
        final words = CellStyleWords();
        render.rowCellsGetStyle(cells, words);
        final first = words.value;
        expect(
          () => render.rowCellsGetStyle(cells, words),
          throwsA(isA<InvalidValueException>()),
        );
        expect(words.value, same(first));
        render.rowCellsGetStyle(cells, words);
        expect(words.value, const Style());
        expect(harness.attempts, allocations);
        expect(
          first,
          const Style(
            italic: true,
            blink: true,
            invisible: true,
            overline: true,
            underline: SgrUnderline.dashed,
            foreground: PaletteColor(241),
            background: RgbColor(4, 128, 255),
          ),
        );
      });
    });

    group('renderStateGetColors', () {
      for (final grow in [false, true]) {
        test(
          'preserves the palette ${grow ? 'after growth' : 'without growth'}',
          () {
            final terminalBindings = WasmTerminalBindings(
              fixture.exports,
              fixture.layout,
            );
            final render = WasmRenderBindings(fixture.exports, fixture.layout);
            final terminal = terminalBindings.terminalNew(8, 1);
            final state = render.renderStateNew();
            addTearDown(() {
              render.renderStateFree(state);
              terminalBindings.terminalFree(terminal);
            });
            final palette = [
              for (var i = 0; i < 256; i++) RgbColor(i, (3 * i) & 255, 255 - i),
            ];
            terminalBindings.terminalSetColorPalette(terminal, palette);
            terminalBindings.terminalSetColorForeground(
              terminal,
              const RgbColor(11, 22, 33),
            );
            terminalBindings.terminalSetColorBackground(
              terminal,
              const RgbColor(44, 55, 66),
            );
            terminalBindings.terminalSetColorCursor(
              terminal,
              const RgbColor(77, 88, 99),
            );
            render.renderStateUpdate(state, terminal);
            render.renderStateGetColors(state);
            if (grow) (fixture.exports.memory as web.Memory).grow(1);
            final colors = render.renderStateGetColors(state);
            expect(colors.foreground, const RgbColor(11, 22, 33));
            expect(colors.background, const RgbColor(44, 55, 66));
            expect(colors.cursor, const RgbColor(77, 88, 99));
            expect(colors.palette, orderedEquals(palette));
            terminalBindings.terminalSetColorCursor(terminal, null);
            render.renderStateUpdate(state, terminal);
            expect(render.renderStateGetColors(state).cursor, isNull);
          },
        );
      }

      for (final cursor in [false, true]) {
        test('reads grown palette ${cursor ? 'with' : 'without'} a cursor', () {
          final harness = FaultExports();
          final memory = Memory(harness.exports);
          final expected = [
            for (var i = 0; i < 256; i++) RgbColor(255 - i, i, (i * 5) & 255),
          ];
          harness.object['ghostty_render_state_get'] =
              (JSNumber _, JSNumber key, JSNumber output) {
                expect(key.toDartInt, RenderStateData.colors.value);
                final address = output.toDartInt;
                expect(memory.readU32(address), fixture.layout.colorsSize);
                harness.memory.grow(1);
                memory.writeBytes(
                  address,
                  Uint8List(fixture.layout.colorsSize),
                );
                memory.writeU32(address, fixture.layout.colorsSize);
                void rgb(int offset, RgbColor color) {
                  memory.writeU8(
                    address + offset + fixture.layout.colorRgbR,
                    color.r,
                  );
                  memory.writeU8(
                    address + offset + fixture.layout.colorRgbG,
                    color.g,
                  );
                  memory.writeU8(
                    address + offset + fixture.layout.colorRgbB,
                    color.b,
                  );
                }

                rgb(fixture.layout.colorsFg, const RgbColor(13, 29, 47));
                rgb(fixture.layout.colorsBg, const RgbColor(61, 79, 101));
                rgb(fixture.layout.colorsCursor, const RgbColor(127, 151, 181));
                memory.writeU8(
                  address + fixture.layout.colorsCursorHasValue,
                  cursor ? 1 : 0,
                );
                for (var i = 0; i < 256; i++) {
                  rgb(
                    fixture.layout.colorsPalette +
                        i * fixture.layout.colorRgbSize,
                    expected[i],
                  );
                }
                return Result.success.value.toJS;
              }.toJS;
          final render = WasmRenderBindings(harness.exports, fixture.layout);
          final colors = render.renderStateGetColors(
            const LibGhosttyHandle.fromAddress(64),
          );
          expect(colors.foreground, const RgbColor(13, 29, 47));
          expect(colors.background, const RgbColor(61, 79, 101));
          expect(colors.cursor, cursor ? const RgbColor(127, 151, 181) : null);
          expect(colors.palette, orderedEquals(expected));
        });
      }
    });
  });
}

List<Object> _cellFields(RawCellData cell) => [
  cell.contentTag,
  cell.codepoint,
  cell.hasGrapheme,
  cell.styleId,
  cell.wide,
  cell.isProtected,
  cell.hasHyperlink,
  cell.semanticContent,
  cell.hasBackgroundRgb,
  cell.backgroundR,
  cell.backgroundG,
  cell.backgroundB,
];
