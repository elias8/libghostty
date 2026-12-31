@Tags(['ffi'])
library;

import 'dart:convert' show utf8;

import 'package:libghostty/src/bindings/render/ffi.dart';
import 'package:libghostty/src/bindings/terminal/ffi.dart';
import 'package:libghostty/src/bindings/types.dart' show CellStyleWords;
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';

void main() {
  group('FfiRenderBindings', () {
    late FfiRenderBindings render;
    late FfiTerminalBindings terminalBindings;

    setUp(() {
      render = FfiRenderBindings();
      terminalBindings = FfiTerminalBindings();
    });

    group('renderStateGetSummary', () {
      test('returns the current dimensions through the direct adapter', () {
        final terminal = terminalBindings.terminalNew(8, 4);
        final state = render.renderStateNew();
        addTearDown(() {
          render.renderStateFree(state);
          terminalBindings.terminalFree(terminal);
        });

        render.renderStateUpdate(state, terminal);

        final summary = render.renderStateGetSummary(state);

        expect(summary.cols, 8);
        expect(summary.rows, 4);
      });

      test('maps an invalid render handle to the public exception type', () {
        final live = render.renderStateNew();
        addTearDown(() => render.renderStateFree(live));
        expect(
          () => render.renderStateGetSummary(const .fromAddress(0)),
          throwsA(
            isA<InvalidValueException>().having(
              (error) => error.operation,
              'operation',
              'ghostty_render_state_get_multi',
            ),
          ),
        );
      });
    });

    test('invalid cell handles do not resolve to default colors', () {
      final state = render.renderStateNew();
      addTearDown(() => render.renderStateFree(state));
      for (final read in [
        render.rowCellsGetFgColorArgb,
        render.rowCellsGetBgColorArgb,
      ]) {
        expect(
          () => read(const .fromAddress(0)),
          throwsA(isA<InvalidValueException>()),
        );
      }
    });

    test('style lookup preserves the native error and operation', () {
      final state = render.renderStateNew();
      addTearDown(() => render.renderStateFree(state));
      expect(
        () => render.rowCellsGetStyle(const .fromAddress(0), CellStyleWords()),
        throwsA(
          isA<InvalidValueException>().having(
            (error) => error.operation,
            'operation',
            'ghostty_render_state_row_cells_get',
          ),
        ),
      );
    });

    test('reads codepoint buffers using their capacity and output length', () {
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
      terminalBindings.terminalVtWrite(terminal, utf8.encode('🙂\u0301'));
      render.renderStateUpdate(state, terminal);
      render.rowIteratorInit(rows, state);
      expect(render.rowIteratorNext(rows), isTrue);
      render.rowCellsInit(cells, rows);
      render.rowCellsSelect(cells, 0);

      final retained = render.rowCellsGetGraphemes(cells, 2);
      retained.add(0x78);
      retained[0] = 0x79;
      expect(render.rowCellsGetGraphemeLen(cells), 2);
      expect(render.rowCellsGetGraphemes(cells, 2), [0x1f642, 0x301]);
      expect(render.rowCellsGetGraphemes(cells, 33), [0x1f642, 0x301]);
      expect(
        () => render.rowCellsGetGraphemes(cells, 1),
        throwsA(isA<OutOfSpaceException>()),
      );
      expect(render.rowCellsGetGraphemes(cells, 2), [0x1f642, 0x301]);
      final long = 'a${'\u0301' * 64}';
      terminalBindings.terminalVtWrite(terminal, utf8.encode('\x1b[H$long'));
      render.renderStateUpdate(state, terminal);
      render.rowIteratorInit(rows, state);
      expect(render.rowIteratorNext(rows), isTrue);
      render.rowCellsInit(cells, rows);
      render.rowCellsSelect(cells, 0);
      final expected = long.runes.toList();
      expect(render.rowCellsGetGraphemes(cells, expected.length), expected);
      expect(retained, [0x79, 0x301, 0x78]);
    });
  });
}
