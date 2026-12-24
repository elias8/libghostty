import 'dart:typed_data' show Uint8List;

import 'package:libghostty/libghostty.dart'
    show
        CellIterator,
        DirtyState,
        GridRef,
        Position,
        RenderOverscan,
        RenderRowId,
        RenderState,
        RowIterator,
        RowSemanticPrompt,
        Selection,
        Terminal;
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('RowIterator', () {
    late Terminal terminal;
    late RenderState renderState;
    late RowIterator rows;

    setUp(() {
      terminal = Terminal(cols: 10, rows: 3);
      renderState = RenderState();
      rows = RowIterator();
    });

    tearDown(() {
      rows.dispose();
      renderState.dispose();
      terminal.dispose();
    });

    group('properties', () {
      test('rejects rows after their render state is disposed', () {
        renderState.update(terminal);
        rows.reset(renderState);
        expect(rows.next(), isTrue);
        expect(rows.index, 0);

        renderState.dispose();

        expect(() => rows.index, throwsStateError);
        expect(() => rows.wrap, throwsStateError);
        expect(rows.next, throwsStateError);
        expect(rows.nextDirty, throwsStateError);
      });

      test('rejects an old snapshot until rebound after a render update', () {
        renderState.update(terminal);
        rows.reset(renderState);
        expect(rows.next(), isTrue);
        expect(rows.index, 0);

        terminal.write(Uint8List.fromList('updated'.codeUnits));
        renderState.update(terminal);

        expect(() => rows.index, throwsStateError);
        expect(rows.next, throwsStateError);
        rows.reset(renderState);
        expect(rows.next(), isTrue);
        expect(rows.hasStyled, isFalse);
        expect(rows.index, 0);
      });

      test('rejects properties before the first successful next', () {
        renderState.update(terminal);
        rows.reset(renderState);

        expect(() => rows.index, throwsStateError);
        expect(() => rows.hasStyled, throwsStateError);
        expect(() => rows.selection, throwsStateError);
      });

      test('rejects properties after iteration is exhausted', () {
        renderState.update(terminal);
        rows.reset(renderState);
        rows.next();
        rows.next();
        rows.next();

        expect(rows.next(), isFalse);
        expect(() => rows.index, throwsStateError);
        expect(() => rows.hasStyled, throwsStateError);
        expect(() => rows.selection, throwsStateError);
      });

      test('returns content flags for an empty row', () {
        renderState.update(terminal);
        rows.reset(renderState);
        rows.next();

        expect(rows.hasGrapheme, isFalse);
        expect(rows.hasStyled, isFalse);
        expect(rows.hasHyperlink, isFalse);
        expect(rows.hasKittyVirtualPlaceholder, isFalse);
        expect(rows.semanticPrompt, RowSemanticPrompt.none);
      });

      test('reports styled rows', () {
        terminal.write(Uint8List.fromList('\x1b[1mBold'.codeUnits));
        renderState.update(terminal);
        rows.reset(renderState);
        rows.next();

        final result = rows.hasStyled;

        expect(result, isTrue);
      });

      test('tracks row position', () {
        renderState.update(terminal);
        rows.reset(renderState);
        rows.next();
        final first = rows.index;
        rows.next();

        final second = rows.index;

        expect(first, 0);
        expect(second, 1);
      });

      test(
        'reports viewport positions and stable row ids without overscan',
        () {
          renderState.update(terminal);
          rows.reset(renderState);
          expect(rows.next(), isTrue);
          final firstId = rows.id;

          expect(rows.viewportY, 0);
          expect(
            rows.id == RenderRowId(word0: BigInt.zero, word1: BigInt.zero),
            isFalse,
          );
          renderState.update(terminal);
          rows.reset(renderState);
          expect(rows.next(), isTrue);

          expect(rows.id, firstId);
          expect(rows.viewportY, 0);
        },
      );

      test(
        'reports negative viewport positions for rows above the viewport',
        () {
          terminal.resize(cols: 10, rows: 10);
          terminal.write(
            Uint8List.fromList(
              List.generate(50, (i) => 'line $i').join('\r\n').codeUnits,
            ),
          );
          terminal.scrollViewport(-5);
          renderState.overscanRequest = const RenderOverscan(
            above: 3,
            below: 2,
          );
          renderState.update(terminal);
          rows.reset(renderState);
          final positions = <int>[];
          while (rows.next()) {
            positions.add(rows.viewportY);
          }

          expect(positions, [-3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
        },
      );
    });

    void installSelection() {
      terminal.selection = Selection.fromRefs(
        start: GridRef.at(terminal, const Position(row: 1, col: 1)),
        end: GridRef.at(terminal, const Position(row: 1, col: 3)),
      );
    }

    void bindSecondRow() {
      renderState.update(terminal);
      rows.reset(renderState);
      expect(rows.next(), isTrue);
      expect(rows.next(), isTrue);
    }

    group('selection', () {
      test('keeps selections independent across borrowed cells and rows', () {
        final other = RowIterator();
        final first = CellIterator();
        final second = CellIterator();
        addTearDown(() {
          first.dispose();
          second.dispose();
          other.dispose();
        });
        installSelection();
        bindSecondRow();
        other.reset(renderState);
        expect(other.next(), isTrue);
        expect(other.selection, isNull);
        first.reset(rows);
        second.reset(rows);
        first.select(1);
        second.select(4);
        expect(first.isSelected, isTrue);
        expect(second.isSelected, isFalse);
        expect(rows.selection, (startCol: 1, endCol: 3));
        second.reset(other);
        second.select(1);
        expect(second.isSelected, isFalse);
        expect(rows.selection, (startCol: 1, endCol: 3));
        expect(other.selection, isNull);
        second.reset(rows);
        expect(rows.next(), isTrue);
        expect(() => first.isSelected, throwsStateError);
        expect(() => second.isSelected, throwsStateError);
        first.reset(rows);
        first.select(1);
        expect(first.isSelected, isFalse);
        terminal.selection = null;
        bindSecondRow();
        expect(() => other.selection, throwsStateError);
        expect(rows.selection, isNull);
        second.reset(rows);
        second.select(1);
        expect(second.isSelected, isFalse);
      });

      test(
        'invalidates selected rows on terminal mode and viewport updates',
        () {
          terminal.write(Uint8List.fromList(('line\r\n' * 20).codeUnits));
          installSelection();
          bindSecondRow();
          final cells = CellIterator();
          addTearDown(cells.dispose);
          cells.reset(rows);
          cells.select(2);
          expect(cells.isSelected, isTrue);
          expect(rows.selection, (startCol: 1, endCol: 3));

          terminal.modeSet(const .bracketedPaste(), value: true);
          terminal.scrollViewport(-1);
          terminal.selection = null;
          renderState.update(terminal);
          expect(() => rows.selection, throwsStateError);
          expect(() => cells.isSelected, throwsStateError);
          rows.reset(renderState);
          while (rows.next()) {
            cells.reset(rows);
            cells.select(2);
            expect(cells.isSelected, isFalse);
            expect(rows.selection, isNull);
          }
        },
      );
    });

    test('reset rewinds after exhaustion', () {
      renderState.update(terminal);
      for (var pass = 0; pass < 2; pass++) {
        rows.reset(renderState);
        final indexes = <int>[];
        while (rows.next()) {
          indexes.add(rows.index);
        }
        expect(indexes, [0, 1, 2]);
      }
    });

    group('nextDirty', () {
      test('visits every remaining row when fully dirty', () {
        renderState.update(terminal);
        renderState.clean();
        renderState.dirty = DirtyState.full;
        rows.reset(renderState);

        final indexes = <int>[];
        while (rows.nextDirty()) {
          indexes.add(rows.index);
        }

        expect(indexes, [0, 1, 2]);
      });

      test('skips clean rows and reports the viewport index', () {
        terminal.write(Uint8List.fromList('\x1b[2;1H'.codeUnits));
        renderState.update(terminal);
        renderState.clean();
        terminal.write(Uint8List.fromList('B'.codeUnits));
        renderState.update(terminal);
        rows.reset(renderState);

        final hasRow = rows.nextDirty();

        expect(hasRow, isTrue);
        expect(rows.index, 1);
        expect(rows.nextDirty(), isFalse);
      });
    });

    group('dispose', () {
      test('is idempotent', () {
        rows.dispose();

        expect(rows.dispose, returnsNormally);
      });

      test('rejects all operations after disposal', () {
        rows.dispose();

        expect(rows.next, throwsStateError);
        expect(() => rows.index, throwsStateError);
        expect(() => rows.reset(renderState), throwsStateError);
      });
    });
  });
}
