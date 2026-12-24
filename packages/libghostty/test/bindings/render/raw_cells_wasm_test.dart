@Tags(['wasm'])
library;

import 'dart:convert';

import 'package:libghostty/src/bindings/render/wasm.dart';
import 'package:libghostty/src/bindings/terminal/wasm.dart';
import 'package:libghostty/src/bindings/types.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import '../helpers/wasm_binding_fixture.dart';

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

void main() {
  final fixture = WasmBindingFixture();
  setUpAll(fixture.load);
  tearDownAll(fixture.close);
  group('WasmRenderBindings.decodeRawCell', () {
    test('keeps views independent across memory growth and updates', () {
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
  });
}
