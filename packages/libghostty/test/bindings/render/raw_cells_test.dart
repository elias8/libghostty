import 'dart:convert' show utf8;

import 'package:libghostty/src/bindings/bindings.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/types.dart' show Position;
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('RenderBindings.decodeRawCell', () {
    test('matches Ghostty queries for mixed cells', () {
      final render = bindings.render;
      final terminal = bindings.terminal.terminalNew(12, 1);
      final state = render.renderStateNew();
      final rows = render.rowIteratorNew();
      final cells = render.rowCellsNew();
      addTearDown(() {
        render.rowCellsFree(cells);
        render.rowIteratorFree(rows);
        render.renderStateFree(state);
        bindings.terminal.terminalFree(terminal);
      });

      bindings.terminal.terminalVtWrite(
        terminal,
        utf8.encode(
          '\u001b[48;2;4;5;6m\u001b[2K\u001b[1;1H'
          '\u001b]133;A\u0007'
          '\u001b[1;38;2;1;2;3m\u001b[1"q'
          '\u001b]8;;https://example.com\u001b\\A'
          '\u001b]8;;\u001b\\\u001b[0"q界e\u0301',
        ),
      );
      final selectionStart = render.terminalGridRef(
        terminal,
        .active,
        const Position(row: 0, col: 0),
      );
      final selectionEnd = render.terminalGridRef(
        terminal,
        .active,
        const Position(row: 0, col: 11),
      );
      bindings.selection.terminalSetSelection(terminal, (
        start: selectionStart,
        end: selectionEnd,
        rectangle: false,
      ));
      render.renderStateUpdate(state, terminal);
      render.rowIteratorInit(rows, state);
      expect(render.rowIteratorNext(rows), isTrue);
      render.rowCellsInit(cells, rows);

      final view = RawCellsView();
      expect(render.rowIteratorGetRawCells(rows, view), isTrue);
      expect(view.length, 12);
      final address = view.packedAddressFor(12);
      expect(address, isNot(0));
      expect(view.packedAddressFor(13), 0);
      final decoded = RawCellData();
      expect(render.rowIteratorGetSelection(rows), (startCol: 0, endCol: 11));
      final decodedCodepoints = <int>[];
      final graphemeColumns = <int>[];
      final backgroundColumns = <int>[];
      var sawProtected = false;
      var sawHyperlink = false;
      var sawSemanticPrompt = false;

      for (var col = 0; col < view.length; col++) {
        expect(render.decodeRawCell(view, col, decoded), isTrue);
        render.rowCellsSelect(cells, col);
        final cell = render.rowCellsGetSummary(cells).rawCell;
        final summary = render.cellGetSummary(cell);
        decodedCodepoints.add(decoded.codepoint);
        if (decoded.hasGrapheme) graphemeColumns.add(col);
        if (decoded.hasBackgroundRgb) backgroundColumns.add(col);
        sawProtected |= decoded.isProtected;
        sawHyperlink |= decoded.hasHyperlink;
        sawSemanticPrompt |= decoded.semanticContent != .output;
        expect(decoded.contentTag, switch (col) {
          3 => CellContentTag.codepointGrapheme,
          >= 4 => CellContentTag.bgColorRgb,
          _ => CellContentTag.codepoint,
        });
        expect(decoded.codepoint, summary.codepoint);
        expect(decoded.styleId, summary.styleId);
        expect(decoded.wide, summary.wide);
        expect(decoded.isProtected, render.cellGetProtected(cell));
        expect(decoded.hasHyperlink, render.cellGetHasHyperlink(cell));
        expect(decoded.semanticContent, render.cellGetSemanticContent(cell));
        final packed = readCurrentCell(
          address + col * PackedCell.size,
          view.webCells,
          col,
        );
        expect(packed.codepoint, decoded.codepoint);
        expect(packed.hasGrapheme, decoded.hasGrapheme);
        expect(packed.styleId, decoded.styleId);
        expect(packed.wide, decoded.wide);
        expect(packed.isProtected, decoded.isProtected);
        expect(packed.hasHyperlink, decoded.hasHyperlink);
        expect(packed.semanticContent, decoded.semanticContent);
        if (decoded.hasBackgroundRgb) {
          expect(
            (decoded.backgroundR, decoded.backgroundG, decoded.backgroundB),
            (4, 5, 6),
          );
        }
        expect(render.rowCellsGetSelected(cells), isTrue);
      }

      expect(decodedCodepoints.take(5), [0x41, 0x754c, 0, 0x65, 0]);
      expect(graphemeColumns, [3]);
      expect(decodedCodepoints.skip(5), everyElement(0));
      expect(backgroundColumns, [4, 5, 6, 7, 8, 9, 10, 11]);
      expect(sawProtected, isTrue);
      expect(sawHyperlink, isTrue);
      expect(sawSemanticPrompt, isTrue);
      expect(render.decodeRawCell(view, -1, decoded), isFalse);
      expect(render.decodeRawCell(view, view.length, decoded), isFalse);
    });
  });
}
