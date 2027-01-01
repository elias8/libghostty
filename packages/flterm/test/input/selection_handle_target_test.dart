import 'package:flterm/src/foundation/cell_metrics.dart' show CellMetrics;
import 'package:flterm/src/input/selection_handle_target.dart'
    show
        SelectionHandleLayout,
        SelectionHandleTarget,
        layoutSelectionHandles,
        positionForHandleDrag;
import 'package:flterm/src/input/selection_session.dart' show SelectionEndpoint;
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart'
    show GridRef, Position, Selection, Terminal;
import 'package:material_ui/material_ui.dart';

void main() {
  group('SelectionHandleTarget', () {
    const start = (
      anchor: Offset(16, 24),
      endpoint: SelectionEndpoint.start,
      leading: true,
    );
    const end = (
      anchor: Offset(24, 24),
      endpoint: SelectionEndpoint.end,
      leading: false,
    );

    SelectionHandleTarget target(
      SelectionHandleLayout layout, {
      required Offset? peerAnchor,
      GestureDragStartCallback? onDragStart,
    }) => SelectionHandleTarget(
      layout: layout,
      lineHeight: 16,
      controls: materialTextSelectionHandleControls,
      peerAnchor: peerAnchor,
      onDragStart: onDragStart ?? (_) {},
      onDragUpdate: (_) {},
      onDragEnd: () {},
    );

    Future<void> pump(WidgetTester tester, List<Widget> handles) =>
        tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 64,
                height: 48,
                child: Stack(children: handles),
              ),
            ),
          ),
        );

    testWidgets('provides a minimum 48-pixel touch target', (tester) async {
      await pump(tester, [target(start, peerAnchor: null)]);

      final size = tester.getSize(
        find.byKey(const ValueKey(SelectionEndpoint.start)),
      );

      expect(size, const Size.square(48));
    });

    testWidgets('routes overlapping targets to the nearest endpoint', (
      tester,
    ) async {
      SelectionEndpoint? dragged;
      await pump(tester, [
        target(
          start,
          peerAnchor: end.anchor,
          onDragStart: (_) => dragged = .start,
        ),
        target(
          end,
          peerAnchor: start.anchor,
          onDragStart: (_) => dragged = .end,
        ),
      ]);

      final gesture = await tester.startGesture(start.anchor);
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.up();

      expect(dragged, SelectionEndpoint.start);
    });
  });

  group('layoutSelectionHandles', () {
    const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);
    late Terminal terminal;

    setUp(() {
      terminal = Terminal(cols: 8, rows: 3);
      addTearDown(terminal.dispose);
    });

    ({Offset start, Offset end}) select({
      Position start = const Position(row: 1, col: 1),
      Position end = const Position(row: 1, col: 6),
      bool rectangle = false,
    }) {
      terminal.selection = Selection.fromRefs(
        start: GridRef.at(terminal, start),
        end: GridRef.at(terminal, end),
        rectangle: rectangle,
      );
      final layout = layoutSelectionHandles(terminal.selection!, metrics);
      return (start: layout.start!.anchor, end: layout.end!.anchor);
    }

    test('anchors inclusive selection boundaries', () {
      final anchors = select();

      expect(anchors, (start: const Offset(8, 32), end: const Offset(56, 32)));
    }, tags: const ['ffi']);

    test('anchors reversed endpoints by logical ownership', () {
      final anchors = select(
        start: const Position(row: 1, col: 6),
        end: const Position(row: 1, col: 1),
      );

      expect(anchors, (start: const Offset(56, 32), end: const Offset(8, 32)));
    }, tags: const ['ffi']);

    test('anchors top-right to bottom-left rectangle endpoints', () {
      final anchors = select(
        start: const Position(row: 0, col: 6),
        end: const Position(row: 2, col: 1),
        rectangle: true,
      );

      expect(anchors, (start: const Offset(56, 16), end: const Offset(8, 48)));
    }, tags: const ['ffi']);

    test('anchors bottom-left to top-right rectangle endpoints', () {
      final anchors = select(
        start: const Position(row: 2, col: 1),
        end: const Position(row: 0, col: 6),
        rectangle: true,
      );

      expect(anchors, (start: const Offset(8, 48), end: const Offset(56, 16)));
    }, tags: const ['ffi']);
  });

  test('both handles return to their painted fractional edges', () {
    const fractional = CellMetrics(
      cellWidth: 11 / 1.25,
      cellHeight: 23 / 1.25,
      baseline: 14,
    );
    // Dividing the two horizontal edges by the width rounds in opposite
    // directions. The lower edge belongs to the selected row in both cases.
    final rect = fractional.cellRangeRect(14, 15, 63, Offset.zero);
    expect(
      positionForHandleDrag(
        anchor: rect.bottomLeft,
        leading: true,
        metrics: fractional,
      ),
      const Position(row: 14, col: 15),
    );
    expect(
      positionForHandleDrag(
        anchor: rect.bottomRight,
        leading: false,
        metrics: fractional,
      ),
      const Position(row: 14, col: 62),
    );
  }, tags: const ['ffi']);
}
