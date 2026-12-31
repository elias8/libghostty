import 'dart:convert';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';
import 'helpers/cell_reader.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('RenderState', () {
    late Terminal terminal;
    late RenderState renderState;
    late RowIterator rows;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
      renderState = RenderState();
      rows = RowIterator();
    });

    tearDown(() {
      rows.dispose();
      renderState.dispose();
      terminal.dispose();
    });

    void clearDirty() {
      rows.reset(renderState);
      while (rows.next()) {
        rows.dirty = false;
      }
      renderState.dirty = .clean;
    }

    group('update', () {
      test('keeps snapshot readable after source terminal disposal', () {
        terminal.write(Uint8List.fromList('hello'.codeUnits));
        renderState.update(terminal);
        terminal.dispose();

        final cells = CellIterator();
        addTearDown(cells.dispose);
        expect(renderState.cols, 80);
        rows.reset(renderState);
        expect(rows.next(), isTrue);
        cells.reset(rows);
        final text = StringBuffer();
        for (var i = 0; i < 5; i++) {
          expect(cells.next(), isTrue);
          text.write(cells.content);
        }
        expect(text.toString(), 'hello');
      });

      test('reports terminal dimensions', () {
        renderState.update(terminal);

        expect(renderState.cols, 80);
        expect(renderState.rows, 24);
      });

      test('reports dimensions after terminal resize', () {
        terminal.resize(cols: 120, rows: 40);

        renderState.update(terminal);

        expect(renderState.cols, 120);
        expect(renderState.rows, 40);
      });

      test('defaults to no overscan', () {
        expect(
          renderState.overscanRequest,
          const RenderOverscan(above: 0, below: 0),
        );

        renderState.update(terminal);

        expect(renderState.overscan, const RenderOverscan(above: 0, below: 0));
      });

      test('captures requested overscan around the viewport', () {
        terminal.resize(cols: 10, rows: 10);
        terminal.write(
          Uint8List.fromList(
            List.generate(50, (i) => 'line $i').join('\r\n').codeUnits,
          ),
        );
        terminal.scrollViewport(-5);
        renderState.overscanRequest = const RenderOverscan(above: 3, below: 2);

        renderState.update(terminal);

        expect(
          renderState.overscanRequest,
          const RenderOverscan(above: 3, below: 2),
        );
        expect(renderState.overscan, const RenderOverscan(above: 3, below: 2));

        renderState.overscanRequest = const RenderOverscan(above: 0, below: 0);
        expect(renderState.overscan, const RenderOverscan(above: 3, below: 2));
        renderState.update(terminal);

        expect(renderState.overscan, const RenderOverscan(above: 0, below: 0));
      });
    });

    test('resolves virtual and relative images from the captured rows', () {
      terminal
        ..kittyImageStorageLimit = 1 << 20
        ..resize(cols: 10, rows: 5, cellWidthPx: 10, cellHeightPx: 10)
        ..write(
          utf8.encode(
            '\x1b_Ga=T,f=24,i=1,p=1,s=1,v=2,U=1,c=2,r=1;////////\x1b\\'
            '\x1b_Ga=p,i=1,p=2,P=1,Q=1,H=2,V=1,c=1,r=1\x1b\\'
            '\x1b[2;4H\x1b[38;5;1;58;5;1m\u{10eeee}\u{10eeee}',
          ),
        );
      renderState.update(terminal);
      final generation = renderState.imagePlacementsGeneration;
      final placements = renderState.kittyPlacements();
      final run = placements.singleWhere((p) => p.kind == .virtual);
      expect(run.imageId, 1);
      expect(
        run.imageGeneration,
        KittyGraphics.of(terminal)!.image(1)!.generation,
      );
      expect(run.placementId, 1);
      expect(run.z, -1);
      expect(run.layer, ImageLayer.belowText);
      expect(run.xOffset, 8);
      expect(run.viewportCol, 3);
      expect(run.viewportRow, 1);
      expect(run.sourceHeight, 2);
      expect(run.pixelWidth, 5);
      final child = placements.singleWhere((p) => p.kind == .relative);
      expect(child.viewportCol, 5);
      expect(child.viewportRow, 2);
      terminal.write(utf8.encode('\x1b[2J'));
      expect(renderState.kittyPlacements(), placements);
      renderState.update(terminal);
      expect(renderState.imagePlacementsGeneration, isNot(generation));
      expect(renderState.kittyPlacements(), isEmpty);
    });

    test('preserves signed coordinates and layer of a clipped image', () {
      terminal
        ..kittyImageStorageLimit = 1 << 20
        ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16)
        ..write(
          utf8.encode(
            '\x1b_Ga=T,f=24,i=2,s=1,v=1,c=1,r=2,C=1,z=-1073741825;/wAA\x1b\\'
            '\x1b[2;1H\n',
          ),
        );
      renderState.update(terminal);
      final placement = renderState.kittyPlacements().single;
      expect(placement.kind, RenderStateKittyPlacementKind.fixed);
      expect(placement.z, -1073741825);
      expect(placement.layer, ImageLayer.belowBackground);
      expect(placement.viewportRow, -1);
      expect(placement.pixelHeight, 32);
    });

    test('captures images that are visible only in overscan', () {
      terminal
        ..kittyImageStorageLimit = 1 << 20
        ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16)
        ..write(
          utf8.encode(
            '\x1b_Ga=T,f=24,i=2,s=1,v=1,c=1,r=1,C=1;/wAA\x1b\\'
            '\x1b[2;1H\n',
          ),
        );
      renderState.update(terminal);
      expect(renderState.kittyPlacements(), isEmpty);

      renderState
        ..overscanRequest = const RenderOverscan(above: 1, below: 0)
        ..update(terminal);
      final placement = renderState.kittyPlacements().single;
      expect(placement.imageId, 2);
      expect(placement.viewportRow, -1);
      expect(placement.gridRows, 1);
    });

    group('dispose', () {
      test('is idempotent', () {
        renderState.dispose();

        expect(renderState.dispose, returnsNormally);
      });

      test('rejects all operations after disposal', () {
        renderState.dispose();

        expect(() => renderState.cols, throwsStateError);
        expect(renderState.kittyPlacements, throwsStateError);
        expect(() => renderState.imagePlacementsGeneration, throwsStateError);
        expect(() => renderState.update(terminal), throwsStateError);
      });
    });

    test(
      'colors preserve previous snapshots across palette and cursor changes',
      () {
        terminal
          ..foreground = const RgbColor(1, 2, 3)
          ..background = const RgbColor(4, 5, 6)
          ..cursorColor = const RgbColor(7, 8, 9);
        renderState.update(terminal);
        final colors = renderState.colors;
        expect(colors.foreground, const RgbColor(1, 2, 3));
        expect(colors.background, const RgbColor(4, 5, 6));
        expect(colors.cursor, const RgbColor(7, 8, 9));
        final original = colors.palette[7];
        expect(
          () => colors.palette[7] = colors.background,
          throwsUnsupportedError,
        );

        terminal.cursorColor = null;
        renderState.update(terminal);
        expect(renderState.colors.cursor, isNull);
        expect(renderState.colors.palette, same(colors.palette));

        terminal.write(Uint8List.fromList('\x1b]4;7;#123456\x07'.codeUnits));
        renderState.update(terminal);
        expect(renderState.colors.palette[7], const RgbColor(0x12, 0x34, 0x56));
        expect(colors.palette[7], original);
        expect(colors.cursor, const RgbColor(7, 8, 9));
      },
    );

    group('cursor', () {
      test('reports an active cursor in the viewport', () {
        renderState.update(terminal);

        expect(renderState.cursor.viewportHasValue, isTrue);
      });

      test('reports a cursor outside a scrolled viewport', () {
        terminal.resize(cols: 5, rows: 2);
        terminal.write(Uint8List.fromList('one\r\ntwo\r\nthree'.codeUnits));
        terminal.scrollViewport(-1);

        renderState.update(terminal);

        expect(renderState.cursor.viewportHasValue, isFalse);
      });

      test('tracks write position', () {
        terminal.write(Uint8List.fromList('Hi'.codeUnits));

        renderState.update(terminal);

        expect(renderState.cursor.viewportX, 2);
        expect(renderState.cursor.viewportY, 0);
      });

      test('tracks visibility mode', () {
        terminal.write(Uint8List.fromList('\x1b[?25l'.codeUnits));
        renderState.update(terminal);

        expect(renderState.cursor.visible, isFalse);

        terminal.write(Uint8List.fromList('\x1b[?25h'.codeUnits));
        renderState.update(terminal);

        expect(renderState.cursor.visible, isTrue);
      });

      test('uses the default cursor shape for a reset sequence', () {
        terminal.defaultCursorShape = .underline;
        terminal.write(Uint8List.fromList('\x1b[0 q'.codeUnits));

        renderState.update(terminal);

        expect(renderState.cursor.visualStyle, CursorStyle.underline);
      });

      test('uses the default cursor blink for a reset sequence', () {
        terminal.defaultCursorBlink = true;
        terminal.write(Uint8List.fromList('\x1b[0 q'.codeUnits));

        renderState.update(terminal);

        expect(renderState.cursor.blinking, isTrue);
      });

      test('reports a normal cursor as not a wide tail', () {
        renderState.update(terminal);

        expect(renderState.cursor.wideTail, isFalse);
      });
    });

    group('dirty', () {
      test('writing content makes the state dirty', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('A'.codeUnits));

        renderState.update(terminal);

        expect(renderState.dirty, isNot(DirtyState.clean));
      });

      test('reports partial dirty state for written text', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('Hello'.codeUnits));

        renderState.update(terminal);

        expect(renderState.dirty, DirtyState.partial);
      });

      test('reports clean after clearing the dirty state', () {
        terminal.write(Uint8List.fromList('A'.codeUnits));
        renderState.update(terminal);
        clearDirty();

        expect(renderState.dirty, DirtyState.clean);
      });

      test('reports clean after a cursor-only move', () {
        terminal.write(Uint8List.fromList('Hello'.codeUnits));
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('\x1b[H'.codeUnits));

        renderState.update(terminal);

        expect(renderState.dirty, DirtyState.clean);
      });

      test('accumulates changes across multiple writes', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('X'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[H'.codeUnits));

        renderState.update(terminal);

        expect(renderState.dirty, isNot(DirtyState.clean));
      });

      test('reports full dirty state after an alternate screen switch', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('\x1b[?1049h'.codeUnits));

        renderState.update(terminal);

        expect(renderState.dirty, DirtyState.full);
      });

      test('clean clears global and row dirty state', () {
        terminal.write(Uint8List.fromList('A'.codeUnits));
        renderState.update(terminal);

        renderState.clean();
        rows.reset(renderState);

        expect(renderState.dirty, DirtyState.clean);
        expect(rows.nextDirty(), isFalse);
      });
    });

    group('isRowDirty', () {
      test('reports a written row as dirty', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('Hello'.codeUnits));

        renderState.update(terminal);

        expect(isRowDirty(renderState, 0), isTrue);
      });

      test('reports an unwritten row as clean', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('Hello'.codeUnits));

        renderState.update(terminal);

        expect(isRowDirty(renderState, 1), isFalse);
      });

      test('clears row dirty state through the row iterator', () {
        terminal.write(Uint8List.fromList('Hello'.codeUnits));
        renderState.update(terminal);
        clearDirty();

        expect(isRowDirty(renderState, 0), isFalse);
      });

      test('tracks multiple dirty rows independently', () {
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('Line1\r\nLine2'.codeUnits));

        renderState.update(terminal);

        expect(isRowDirty(renderState, 0), isTrue);
        expect(isRowDirty(renderState, 1), isTrue);
        expect(isRowDirty(renderState, 2), isFalse);
      });

      test('keeps a row clean after a cursor-only move', () {
        terminal.write(Uint8List.fromList('Hello'.codeUnits));
        renderState.update(terminal);
        clearDirty();
        terminal.write(Uint8List.fromList('\x1b[H'.codeUnits));

        renderState.update(terminal);

        expect(isRowDirty(renderState, 0), isFalse);
      });
    });
  });
}
