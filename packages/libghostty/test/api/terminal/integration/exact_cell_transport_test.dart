import 'dart:convert';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('CellIterator', () {
    test('preserves emoji and combining marks when reused', () {
      final terminal = Terminal(cols: 12, rows: 1);
      addTearDown(terminal.dispose);
      final state = RenderState();
      addTearDown(state.dispose);
      final rows = RowIterator();
      addTearDown(rows.dispose);
      final cells = CellIterator();
      addTearDown(cells.dispose);

      terminal.write(utf8.encode('🙂e\u0301'));
      state.update(terminal);

      rows.reset(state);

      expect(rows.next(), isTrue);

      cells.reset(rows);

      expect(cells.next(), isTrue);
      expect(cells.codepoint, 128578);
      expect(cells.content, '🙂');
      expect(cells.wide, CellWide.wide);

      cells.select(2);
      expect(cells.content, 'e\u0301');
      expect(cells.hasHyperlink, isFalse);
      expect(cells.isProtected, isFalse);
      expect(cells.semanticContent, CellSemanticContent.output);

      cells.select(4);
      expect(cells.content, '');

      cells.reset(rows);

      expect(() => cells.codepoint, throwsStateError);

      expect(cells.next(), isTrue);
      expect(cells.codepoint, 128578);
      state.update(terminal);

      expect(() => cells.codepoint, throwsStateError);
    });
  });
}
