@TestOn('browser')
library;

import 'dart:convert' show utf8;
import 'dart:js_interop';

import 'package:libghostty/libghostty.dart'
    show
        CellIterator,
        GridRef,
        OutOfMemoryException,
        PaletteColor,
        Position,
        RenderState,
        RgbColor,
        RowIterator,
        Selection,
        Style,
        Terminal;
import 'package:test/test.dart';

import '../../helpers/setup_wasm.dart';
import 'helpers/cell_reader.dart' show expectInvalidCells;

@JS('eval')
external JSAny? _evaluate(JSString source);

@JS('__borrowedArm')
external void _arm(JSString mode);

@JS('__borrowedGrow')
external void _grow(JSNumber pages);

@JS('__borrowedWatch')
external void _watch();

@JS('__borrowedFaultFired')
external JSNumber _faultFired();

@JS('__borrowedReads')
external JSNumber _reads();

void main() {
  setUpAll(() async {
    _evaluate(
      '''
(() => {
  const instantiate = WebAssembly.instantiate;
  let mode = '', watching = false, reads = 0, faultFired = 0, memory;
  globalThis.__borrowedArm = value => { mode = value; faultFired = 0; };
  globalThis.__borrowedFaultFired = () => faultFired;
  globalThis.__borrowedGrow = pages => memory.grow(pages);
  globalThis.__borrowedWatch = () => { reads = 0; watching = true; };
  globalThis.__borrowedReads = () => { watching = false; return reads; };
  for (const name of ['getUint8', 'getUint16', 'getUint32', 'getInt32', 'getBigInt64']) {
    const original = DataView.prototype[name];
    DataView.prototype[name] = function(...args) {
      if (watching && memory && this.buffer === memory.buffer) reads++;
      return original.apply(this, args);
    };
  }
  WebAssembly.instantiate = async (...args) => {
    const result = await instantiate(...args);
    const original = result.exports;
    memory = original.memory;
    const exports = {};
    for (const name of Object.keys(original)) {
      const value = original[name];
      exports[name] = typeof value !== 'function' ? value : (...callArgs) => {
        if (watching && (name.startsWith('ghostty_render_state_row_') ||
            name.startsWith('ghostty_cell_') || name.startsWith('ghostty_row_'))) {
          reads++;
        }
        const value = original[name](...callArgs);
        if (mode === 'style' && name === 'ghostty_render_state_row_cells_get' &&
            callArgs[1] === 2 && value === 0) {
          faultFired++;
          mode = '';
          return -1;
        }
        if (mode === 'scalarInit' && name === 'ghostty_render_state_row_get' && callArgs[1] === 5) {
          mode = 'cellInit';
          return -8; // Raw views unsupported. Require a scalar cursor on reset.
        }
        const fail =
          mode === 'rowInit' && name === 'ghostty_render_state_get' && callArgs[1] === 4 ||
          mode === 'cellInit' && name === 'ghostty_render_state_row_get' && callArgs[1] === 3 ||
          mode === 'selection' && name === 'ghostty_render_state_row_get' && callArgs[1] === 4 ||
          mode === 'cluster' && name === 'ghostty_render_state_row_cells_get' && callArgs[1] === 3 ||
          mode === 'update' && name === 'ghostty_render_state_update' ||
          mode === 'summary' && name === 'ghostty_render_state_get_multi';
        if (fail) { mode = ''; faultFired++; return -1; }
        if ((mode === 'cellView' || mode === 'cellRange') && name === 'ghostty_render_state_row_get' &&
            callArgs[1] === 5 && value === 0) {
          const address = mode === 'cellRange' ? memory.buffer.byteLength - 1 : 0;
          new DataView(memory.buffer).setUint32(callArgs[2], address, true);
          faultFired++;
          mode = '';
        }
        if (mode === 'shortView' && name === 'ghostty_render_state_row_get' &&
            callArgs[1] === 5 && value === 0) {
          new DataView(memory.buffer).setUint32(callArgs[2] + 4, 1, true);
          faultFired++;
          mode = '';
        }
        if (mode === 'next' && name === 'ghostty_render_state_row_iterator_next' ||
            mode === 'nextDirty' && name === 'ghostty_render_state_row_iterator_next_dirty') {
          mode = '';
          throw new Error('injected failure after native row advancement');
        }
        return value;
      };
    }
    WebAssembly.instantiate = instantiate;
    return {exports};
  };
})();
'''
          .toJS,
    );
    await setUpWasm();
  });

  late Terminal terminal;
  late RenderState state;
  late RowIterator rows;
  late CellIterator cells;

  void loadFirstRow(String text, {int cols = 3, int height = 1}) {
    terminal = Terminal(cols: cols, rows: height);
    addTearDown(terminal.dispose);
    state = RenderState();
    addTearDown(state.dispose);
    rows = RowIterator();
    addTearDown(rows.dispose);
    cells = CellIterator();
    addTearDown(cells.dispose);
    terminal.write(utf8.encode(text));
    state.update(terminal);
    rows.reset(state);
    expect(rows.next(), isTrue);
  }

  group('RowIterator / CellIterator', () {
    test('cell reads survive memory growth between iterator operations', () {
      loadFirstRow('\x1b[31mA\x1b[0mB', cols: 6);
      cells.reset(rows);
      _grow(0.toJS);
      expect(cells.contentEnd, 2);
      expect(cells.next(), isTrue);
      _grow(1.toJS);
      expect(cells.codepoint, 0x41);
      _grow(0.toJS);
      expect(cells.styleId, isNot(0));
      expect(cells.next(), isTrue);
      expect(cells.codepoint, 0x42);
      expect(cells.styleId, 0);
      cells.select(0);
      _grow(0.toJS);
      expect(cells.codepoint, 0x41);
      expect(cells.style.foreground, const PaletteColor(1));

      terminal.write(utf8.encode('\rZ'));
      state.update(terminal);
      expect(() => cells.codepoint, throwsStateError);
      rows.reset(state);
      expect(rows.next(), isTrue);
      cells.reset(rows);
      expect(cells.next(), isTrue);
      expect(cells.codepoint, 0x5a);
      expect(cells.styleId, 0);
    });

    test(
      'retries a failed style lookup without returning the previous style',
      () {
        loadFirstRow('\x1b[31mA\x1b[32mB\x1b[31mC');

        cells.reset(rows);

        expect(cells.next(), isTrue);
        expect(cells.style.foreground, const PaletteColor(1));

        expect(cells.next(), isTrue);

        _arm('style'.toJS);
        expect(() => cells.style, throwsA(isA<OutOfMemoryException>()));
        expect(_faultFired().toDartInt, 1);
        expect(cells.style.foreground, const PaletteColor(2));

        expect(cells.next(), isTrue);
        // Read the packed ID before checking for a second style lookup.
        expect(cells.styleId, isNot(0));
        _watch();
        final repeated = cells.style;
        expect(_reads().toDartInt, 0);
        expect(repeated.foreground, const PaletteColor(1));
      },
    );

    for (final mode in ['selection', 'cluster', 'cellInit']) {
      test('retries a deferred $mode query after failure', () {
        loadFirstRow('e\u0301X');
        _arm(mode.toJS);
        cells.reset(rows);
        expect(cells.next(), isTrue);
        expect(cells.codepoint, 0x65);
        expect(_faultFired().toDartInt, 0);
        expect(
          () => mode == 'selection' ? cells.isSelected : cells.graphemeLength,
          throwsA(isA<OutOfMemoryException>()),
        );
        expect(_faultFired().toDartInt, 1);
        cells.select(1);
        expect(cells.content, 'X');
        cells.select(0);
        expect(cells.content, 'e\u0301');
        expect(cells.isSelected, isFalse);
        expect(cells.next(), isTrue);
        expect(cells.content, 'X');
      });
    }

    test('scalar selection follows random access after a short view', () {
      loadFirstRow('ABC');
      terminal.selection = Selection.fromRefs(
        start: GridRef.at(terminal, const Position(row: 0, col: 0)),
        end: GridRef.at(terminal, const Position(row: 0, col: 1)),
      );
      state.update(terminal);
      rows.reset(state);
      expect(rows.next(), isTrue);
      _arm('shortView'.toJS);
      cells.reset(rows);
      expect(_faultFired().toDartInt, 1);

      cells.select(1);
      expect(cells.isSelected, isTrue);
      cells.select(2);
      expect(cells.isSelected, isFalse);
      cells.select(0);
      expect(cells.isSelected, isTrue);
    });

    test('a short raw view falls back to scalar backgrounds', () {
      loadFirstRow('\x1b[48;2;255;128;0m\x1b[1X\x1b[0m\x1b[2GX');

      _arm('shortView'.toJS);

      cells.reset(rows);
      expect(_faultFired().toDartInt, 1);
      // The scalar suffix contains X beyond the truncated packed view.
      expect(cells.contentEnd, 3);
      expect(cells.next(), isTrue);
      expect(cells.hasText, isFalse);
      expect(cells.styleId, 0);
      expect(cells.style, const Style());
      expect(cells.background, const RgbColor(255, 128, 0));
      expect(cells.backgroundArgb, 0xFFFF8000);
      expect(cells.next(), isTrue);
      expect(cells.background, isNull);
      expect(cells.backgroundArgb, isNull);
      expect(cells.codepoint, 'X'.codeUnitAt(0));
    });

    for (final mode in [
      'rowInit',
      'scalarInit',
      'cellView',
      'cellRange',
      'next',
      'nextDirty',
      'update',
      'summary',
    ]) {
      test('rejects borrowed reads after a mutating $mode failure', () {
        loadFirstRow('AB\r\nCD', height: 2);

        _watch();
        cells.reset(rows);

        expect(cells.next(), isTrue);

        expect(cells.content, 'A');
        expect(_reads().toDartInt, greaterThan(0));

        _arm(mode.toJS);
        final void Function() mutate = switch (mode) {
          'rowInit' => () => rows.reset(state),
          'scalarInit' || 'cellView' || 'cellRange' => () => cells.reset(rows),
          'next' => rows.next,
          'nextDirty' => rows.nextDirty,
          _ => () => state.update(terminal),
        };
        expect(
          mutate,
          mode == 'next' || mode == 'nextDirty'
              ? throwsA(
                  predicate<Object>(
                    (error) => error.toString().contains(
                      'injected failure after native row advancement',
                    ),
                  ),
                )
              : mode == 'cellView' || mode == 'cellRange'
              ? throwsStateError
              : throwsA(isA<OutOfMemoryException>()),
        );

        _watch();
        expectInvalidCells(cells);
        if (mode == 'rowInit' ||
            mode == 'next' ||
            mode == 'nextDirty' ||
            mode == 'update' ||
            mode == 'summary') {
          expect(() => rows.index, throwsStateError);
          expect(rows.next, throwsStateError);
          expect(rows.nextDirty, throwsStateError);
          expect(() => cells.reset(rows), throwsStateError);
        }
        expect(_reads().toDartInt, 0);

        rows.reset(state);

        expect(rows.next(), isTrue);
        expect(rows.index, 0);

        cells.reset(rows);

        expect(cells.next(), isTrue);
        expect(cells.content, 'A');
      });
    }
  });
}
