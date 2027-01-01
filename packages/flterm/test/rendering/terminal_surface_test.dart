@Tags(['ffi'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/foundation/cell_range.dart';
import 'package:flterm/src/foundation/surface_geometry.dart';
import 'package:flterm/src/foundation/terminal_theme.dart';
import 'package:flterm/src/links/link_snapshot.dart';
import 'package:flterm/src/rendering/atlas/atlas.dart' show AtlasConfig;
import 'package:flterm/src/rendering/atlas_pool.dart';
import 'package:flterm/src/rendering/terminal_surface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

import 'helpers/font_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('TerminalSurface', () {
    group('layout and lifecycle', () {
      const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);
      late AtlasPool pool;
      late Terminal terminal;
      late TerminalSurface pipeline;

      AtlasConfig config({TerminalTheme? theme}) {
        return .fromTheme(
          theme: theme ?? TerminalTheme.dark(),
          metrics: metrics,
          devicePixelRatio: 1,
        );
      }

      void paint(TerminalSurface subject, Terminal terminal) {
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        subject.draw(canvas, terminal);
        recorder.endRecording().dispose();
      }

      void writeUtf8(String text) {
        terminal.write(Uint8List.fromList(utf8.encode(text)));
      }

      setUp(() {
        pool = AtlasPool();
        terminal = Terminal(cols: 8, rows: 2);
        pipeline = TerminalSurface(
          atlasPool: pool,
          theme: TerminalTheme.dark(),
          metrics: metrics,
          devicePixelRatio: 1,
          onImageReady: () {},
        );
        pipeline.layout(
          terminal: terminal,
          grid: pipeline.measureGrid(
            const BoxConstraints(maxWidth: 64, maxHeight: 32),
          ),
          surfacePadding: EdgeInsets.zero,
          onGeometryChanged: SurfaceGeometry.tryFrom,
        );
      });

      tearDown(() {
        pipeline.dispose();
        pool.dispose();
        terminal.dispose();
      });

      test('reuses grid measurement until constraints or metrics change', () {
        final first = pipeline.measureGrid(
          const BoxConstraints(maxWidth: 65, maxHeight: 35),
        );
        expect(first, const (cols: 8, rows: 2, size: Size(64, 32)));
        final repeated = pipeline.measureGrid(
          const BoxConstraints(maxWidth: 65, maxHeight: 35),
        );
        expect(repeated.size, same(first.size));

        pipeline.updateMetrics(
          const CellMetrics(cellWidth: 9, cellHeight: 17, baseline: 13),
        );
        final updated = pipeline.measureGrid(
          const BoxConstraints(maxWidth: 65, maxHeight: 35),
        );
        expect(updated, const (cols: 7, rows: 2, size: Size(63, 34)));
        final resized = pipeline.measureGrid(
          const BoxConstraints(maxWidth: 72, maxHeight: 51),
        );
        expect(resized, const (cols: 8, rows: 3, size: Size(72, 51)));
      });

      test(
        'visible text omits a wide glyph clipped by a fractional viewport edge',
        () {
          const fractional = CellMetrics(
            cellWidth: 11 / 1.25,
            cellHeight: 16,
            baseline: 12,
          );
          pipeline
            ..updateDevicePixelRatio(1.25)
            ..updateMetrics(fractional)
            ..layout(
              terminal: terminal,
              grid: pipeline.measureGrid(
                const BoxConstraints(maxWidth: 71, maxHeight: 32),
              ),
              surfacePadding: EdgeInsets.zero,
              onGeometryChanged: SurfaceGeometry.tryFrom,
            );
          writeUtf8('abcde界');
          paint(pipeline, terminal);

          // 61.6 divides to exactly seven columns but falls just short of the
          // painted right edge of the seventh cell.
          const clipped = Size(61.6, 16);
          final complete = Size(7 * fractional.cellWidth, 16);
          expect(pipeline.readVisibleText(clipped), 'abcde');
          expect(pipeline.readVisibleText(complete), 'abcde界');
        },
      );

      group('presentation lifetime', () {
        test('retains one captured picture until release and fresh paint', () {
          writeUtf8('READY');
          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isTrue);
          expect(pipeline.isContentInteractionReady, isFalse);
          final held = TestRecordingCanvas();
          pipeline.draw(held, terminal);
          final picture =
              held.invocations.single.invocation.positionalArguments.single
                  as Picture;
          expect(picture.debugDisposed, isFalse);

          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isTrue);
          final repeated = TestRecordingCanvas();
          pipeline.draw(repeated, terminal);
          expect(
            repeated.invocations.single.invocation.positionalArguments.single,
            same(picture),
          );

          pipeline.releaseRenderHold();
          expect(picture.debugDisposed, isTrue);
          expect(pipeline.isContentInteractionReady, isFalse);
          pipeline.releaseRenderHold();
          expect(pipeline.isContentInteractionReady, isFalse);

          writeUtf8('FRESH');
          paint(pipeline, terminal);
          expect(pipeline.isContentInteractionReady, isTrue);
          expect(
            pipeline.textInputCaretRect,
            const Rect.fromLTWH(16, 16, 8, 16),
          );
        });

        test('an empty paint cannot make a released frame interactive', () {
          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isTrue);
          pipeline.releaseRenderHold();
          pipeline.layout(
            terminal: terminal,
            grid: pipeline.measureGrid(
              const BoxConstraints.tightFor(width: 0, height: 0),
            ),
            surfacePadding: .zero,
            onGeometryChanged: SurfaceGeometry.tryFrom,
          );
          final canvas = TestRecordingCanvas();
          pipeline.draw(canvas, terminal);
          expect(canvas.invocations, isEmpty);
          expect(pipeline.isContentInteractionReady, isFalse);
          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isFalse);

          pipeline.layout(
            terminal: terminal,
            grid: pipeline.measureGrid(
              const BoxConstraints.tightFor(width: 64, height: 32),
            ),
            surfacePadding: .zero,
            onGeometryChanged: SurfaceGeometry.tryFrom,
          );
          paint(pipeline, terminal);
          expect(pipeline.isContentInteractionReady, isTrue);
        });

        test(
          'disposal ends interaction readiness and prevents further paint',
          () {
            paint(pipeline, terminal);
            expect(pipeline.isContentInteractionReady, isTrue);

            pipeline.dispose();
            expect(pipeline.isContentInteractionReady, isFalse);
            pipeline.captureRenderHold(terminal);
            expect(pipeline.hasRenderHold, isFalse);
            final canvas = TestRecordingCanvas();
            pipeline.draw(canvas, terminal);
            expect(canvas.invocations, isEmpty);
            pipeline.releaseRenderHold();
            pipeline.dispose();
            expect(pipeline.isContentInteractionReady, isFalse);
          },
        );

        test('disposal releases a captured picture exactly once', () {
          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isTrue);
          final canvas = TestRecordingCanvas();
          pipeline.draw(canvas, terminal);
          final picture =
              canvas.invocations.single.invocation.positionalArguments.single
                  as Picture;

          pipeline.dispose();
          expect(picture.debugDisposed, isTrue);
          pipeline.releaseRenderHold();
          pipeline.dispose();
          expect(pipeline.isContentInteractionReady, isFalse);
          pipeline.captureRenderHold(terminal);
          expect(pipeline.hasRenderHold, isFalse);
        });

        test('stops layout if the geometry callback disposes the surface', () {
          pipeline.layout(
            terminal: terminal,
            grid: pipeline.measureGrid(
              const BoxConstraints.tightFor(width: 72, height: 32),
            ),
            surfacePadding: .zero,
            onGeometryChanged: (measurement) {
              pipeline.dispose();
              return SurfaceGeometry.tryFrom(measurement);
            },
          );

          expect(pipeline.isContentInteractionReady, isFalse);
          final canvas = TestRecordingCanvas();
          pipeline.draw(canvas, terminal);
          expect(canvas.invocations, isEmpty);
        });
      });

      group('undersized surfaces', () {
        for (final (name, size) in [
          ('zero width', const Size(0, 32)),
          ('zero height', const Size(64, 0)),
          ('sub-cell width', const Size(7, 32)),
          ('sub-cell height', const Size(64, 15)),
        ]) {
          test('suppresses painting only while the surface has $name', () {
            writeUtf8('visible content');
            paint(pipeline, terminal);
            final collapsed = TestRecordingCanvas();
            final expanded = TestRecordingCanvas();

            pipeline.layout(
              terminal: terminal,
              grid: pipeline.measureGrid(BoxConstraints.tight(size)),
              surfacePadding: .zero,
              onGeometryChanged: SurfaceGeometry.tryFrom,
            );
            pipeline.draw(collapsed, terminal);
            pipeline.layout(
              terminal: terminal,
              grid: pipeline.measureGrid(
                const BoxConstraints.tightFor(width: 64, height: 32),
              ),
              surfacePadding: .zero,
              onGeometryChanged: SurfaceGeometry.tryFrom,
            );
            pipeline.draw(expanded, terminal);

            expect(
              [collapsed.invocations, expanded.invocations],
              [isEmpty, isNotEmpty],
            );
          });
        }
      });

      group('sync', () {
        test('retains native grid when geometry callback declines', () {
          final fallback = TerminalSurface(
            atlasPool: pool,
            theme: TerminalTheme.dark(),
            metrics: metrics,
            devicePixelRatio: 1,
            onImageReady: () {},
          );
          addTearDown(fallback.dispose);

          fallback.layout(
            terminal: terminal,
            grid: fallback.measureGrid(
              const BoxConstraints(maxWidth: 64, maxHeight: 32),
            ),
            surfacePadding: EdgeInsets.zero,
            onGeometryChanged: (_) => null,
          );

          expect(
            (cols: fallback.cols, rows: fallback.rows),
            (cols: 8, rows: 2),
          );
        });

        test('prepares the terminal cursor caret', () {
          writeUtf8('A\x1b[1;2H');

          paint(pipeline, terminal);

          expect(pipeline.textInputCaretRect, const Rect.fromLTWH(8, 0, 8, 16));
        });

        test('IME caret stays on the leading column of a wide cell', () {
          writeUtf8('AB語Z\x1b[1;4H');
          paint(pipeline, terminal);
          expect(
            pipeline.textInputCaretRect,
            const Rect.fromLTWH(16, 0, 8, 16),
          );

          writeUtf8('\x1b[?25l');
          pipeline.requestTerminalSync();
          paint(pipeline, terminal);
          expect(
            pipeline.textInputCaretRect,
            const Rect.fromLTWH(16, 0, 8, 16),
          );

          writeUtf8('\x1b[?25h\x1b[1;3H');
          pipeline.requestTerminalSync();
          paint(pipeline, terminal);
          expect(
            pipeline.textInputCaretRect,
            const Rect.fromLTWH(16, 0, 8, 16),
          );
        });

        test('IME caret stays within the visible part of the grid', () {
          final narrow = TerminalSurface(
            atlasPool: pool,
            theme: TerminalTheme.dark(),
            metrics: metrics,
            devicePixelRatio: 1,
            onImageReady: () {},
          );
          addTearDown(narrow.dispose);
          narrow.layout(
            terminal: terminal,
            grid: narrow.measureGrid(
              const BoxConstraints.tightFor(width: 16, height: 32),
            ),
            surfacePadding: .zero,
            onGeometryChanged: SurfaceGeometry.tryFrom,
          );
          writeUtf8('AB語Z\x1b[1;4H');
          paint(pipeline, terminal);
          paint(narrow, terminal);
          expect(narrow.textInputCaretRect, const Rect.fromLTWH(8, 0, 8, 16));
          expect(
            pipeline.textInputCaretRect,
            const Rect.fromLTWH(16, 0, 8, 16),
          );
        });

        Future<Uint8List> pixels({LinkSnapshot links = .empty}) async {
          final recorder = PictureRecorder();
          pipeline.draw(Canvas(recorder), terminal, links: (_) => links);
          final picture = recorder.endRecording();
          try {
            final image = await picture.toImage(64, 32);
            try {
              return Uint8List.sublistView((await image.toByteData())!);
            } finally {
              image.dispose();
            }
          } finally {
            picture.dispose();
          }
        }

        test(
          'a selection repaints retained text and clears without new output',
          () async {
            writeUtf8('hello\x1b[?25l');
            final plain = await pixels();

            terminal.selection = Selection.fromRefs(
              start: GridRef.at(terminal, const Position(row: 0, col: 1)),
              end: GridRef.at(terminal, const Position(row: 0, col: 2)),
            );
            pipeline.requestTerminalSync();
            final selected = await pixels();
            expect(selected, isNot(orderedEquals(plain)));
            expect(await pixels(), orderedEquals(selected));

            terminal.selection = null;
            pipeline.requestTerminalSync();
            expect(await pixels(), orderedEquals(plain));
          },
        );

        test(
          'a changed link snapshot repaints without another terminal write',
          () async {
            writeUtf8('a.test\x1b[?25l');
            final plain = await pixels();
            final links = LinkSnapshot.highlighted(
              const CellRange(
                start: Position(row: 0, col: 0),
                end: Position(row: 0, col: 5),
              ),
            );

            final highlighted = await pixels(links: links);
            expect(highlighted, isNot(orderedEquals(plain)));
            expect(await pixels(links: links), orderedEquals(highlighted));
            expect(await pixels(), orderedEquals(plain));
          },
        );
      });

      group('atlas lease', () {
        setUp(() {
          final lease = pool.acquireAtlas(config());
          lease.atlas.addCodepoint(0x41, bold: false, italic: false);
          lease.atlas.ensureImage();
          expect(lease.atlas.textImage, isNotNull);
          lease.release();
        });

        test('keeps a shared atlas alive', () {
          final sharedLease = pool.acquireAtlas(config());
          final sharedAtlas = sharedLease.atlas;

          sharedLease.release();

          expect(sharedAtlas.textImage, isNotNull);
        });

        test('releases the atlas on disposal', () {
          final sharedLease = pool.acquireAtlas(config());
          final sharedAtlas = sharedLease.atlas;
          sharedLease.release();

          pipeline.dispose();

          expect(sharedAtlas.textImage, isNull);
        });

        test(
          'rebuilds unchanged content after fonts become available',
          () async {
            writeUtf8('ABC');
            paint(pipeline, terminal);
            final oldLease = pool.acquireAtlas(config());
            final oldAtlas = oldLease.atlas;
            expect(oldAtlas.cacheSize, greaterThan(0));

            await PaintingBinding.instance.handleSystemMessage({
              'type': 'fontsChange',
            });
            pipeline.layout(
              terminal: terminal,
              grid: pipeline.measureGrid(
                const BoxConstraints(maxWidth: 64, maxHeight: 32),
              ),
              surfacePadding: EdgeInsets.zero,
              onGeometryChanged: SurfaceGeometry.tryFrom,
            );
            final nextLease = pool.acquireAtlas(config());
            addTearDown(nextLease.release);
            expect(nextLease.atlas, isNot(same(oldAtlas)));
            expect(nextLease.atlas.cacheSize, 0);

            paint(pipeline, terminal);
            expect(nextLease.atlas.cacheSize, greaterThan(0));
            oldLease.release();
            expect(oldAtlas.textImage, isNull);
            expect(nextLease.atlas.textImage, isNotNull);
          },
        );

        test('rebinds after atlas configuration changes', () {
          final oldLease = pool.acquireAtlas(config());
          final oldAtlas = oldLease.atlas;
          oldLease.release();
          pipeline.updateTheme(TerminalTheme.dark().copyWith(fontSize: 16));

          pipeline.layout(
            terminal: terminal,
            grid: pipeline.measureGrid(
              const BoxConstraints(maxWidth: 64, maxHeight: 32),
            ),
            surfacePadding: EdgeInsets.zero,
            onGeometryChanged: SurfaceGeometry.tryFrom,
          );

          expect(oldAtlas.textImage, isNull);
        });
      });
    });

    group('atlas recovery', () {
      setUpAll(loadBundledFonts);

      testWidgets(
        'large cold metrics and live glyphs can exceed atlas dimensions',
        (tester) async {
          await tester.runAsync(() async {
            final terminal = Terminal(cols: 2, rows: 1);
            final pool = AtlasPool();
            TerminalSurface? surface;
            try {
              surface = _surface(
                pool,
                terminal,
                const CellMetrics(
                  cellWidth: 5000,
                  cellHeight: 5000,
                  baseline: 4000,
                ),
              );
              terminal.write(
                Uint8List.fromList(
                  utf8.encode(
                    '\x1b]11;#1d1f21\x07\x1b]10;#c5c8c6\x07\x1b[?25lA',
                  ),
                ),
              );
              _expectInk(await _pixels(surface, terminal));
            } finally {
              surface?.dispose();
              pool.dispose();
              terminal.dispose();
            }
          });
        },
      );

      testWidgets(
        'historical diversity never prevents production surface paint',
        (tester) async {
          await tester.runAsync(() async {
            final terminal = Terminal(cols: 2, rows: 1);
            final pool = AtlasPool();
            TerminalSurface? surface;
            try {
              const metrics = CellMetrics(
                cellWidth: 320,
                cellHeight: 320,
                baseline: 250,
              );
              surface = _surface(pool, terminal, metrics);
              for (var mark = 0x300; mark < 0x320; mark++) {
                final content = '\u03b1${String.fromCharCode(mark)}';
                terminal.write(
                  Uint8List.fromList(
                    utf8.encode(
                      '\x1b]11;#1d1f21\x07\x1b]10;#c5c8c6\x07'
                      '\x1b[?25l\x1b[2J\x1b[H$content',
                    ),
                  ),
                );
                surface.requestTerminalSync();
                final actual = await _pixels(
                  surface,
                  terminal,
                  fullResolution: true,
                );
                _expectInk(actual);
                final referenceTerminal = Terminal(cols: 2, rows: 1);
                final referencePool = AtlasPool();
                TerminalSurface? reference;
                try {
                  reference = _surface(
                    referencePool,
                    referenceTerminal,
                    metrics,
                  );
                  _write(referenceTerminal, content);
                  expect(
                    actual,
                    orderedEquals(
                      await _pixels(
                        reference,
                        referenceTerminal,
                        fullResolution: true,
                      ),
                    ),
                    reason: 'Grapheme $content must survive atlas churn.',
                  );
                } finally {
                  reference?.dispose();
                  referencePool.dispose();
                  referenceTerminal.dispose();
                }
                final native = RenderState();
                final rows = RowIterator();
                final cells = CellIterator();
                try {
                  // Observe after paint: native update consumes dirty flags.
                  native.update(terminal);
                  rows.reset(native);
                  expect(rows.next(), isTrue);
                  cells.reset(rows);
                  expect(cells.next(), isTrue);
                  expect(cells.content, content);
                } finally {
                  cells.dispose();
                  rows.dispose();
                  native.dispose();
                }
              }
            } finally {
              surface?.dispose();
              pool.dispose();
              terminal.dispose();
            }
          });
        },
      );
      testWidgets(
        'clean focus refresh publishes a newly admitted shaped cursor glyph',
        (tester) async {
          await tester.runAsync(() async {
            const metrics = CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 25,
            );
            final pool = AtlasPool();
            final terminal = Terminal(cols: 2, rows: 1);
            final surface = _surface(pool, terminal, metrics);
            final lease = pool.acquireAtlas(
              AtlasConfig.fromTheme(
                theme: surface.theme,
                metrics: metrics,
                devicePixelRatio: 1,
              ),
            );
            try {
              terminal.write(Uint8List.fromList(utf8.encode('==\x1b[H')));
              await _pixels(surface, terminal);
              expect(lease.atlas.textImage, isNull);
              surface.updateInput(
                focused: true,
                blinkVisible: surface.blinkVisible,
                preeditText: surface.preeditText,
              );
              final focused = await _pixels(surface, terminal);
              expect(lease.atlas.textImage, isNotNull);
              surface.requestTerminalSync();
              expect(await _pixels(surface, terminal), orderedEquals(focused));
            } finally {
              surface.dispose();
              lease.release();
              pool.dispose();
              terminal.dispose();
            }
          });
        },
      );

      for (final cellSize in [320.0, 1100.0]) {
        testWidgets(
          'shared clean and held peers retain exact pixels at $cellSize cells',
          (tester) async {
            await tester.runAsync(() async {
              final metrics = CellMetrics(
                cellWidth: cellSize,
                cellHeight: cellSize,
                baseline: cellSize * .78,
              );
              final pool = AtlasPool();
              final changing = Terminal(cols: 2, rows: 1);
              final peer = Terminal(cols: 2, rows: 1);
              final first = _surface(pool, changing, metrics);
              final retained = _surface(pool, peer, metrics);
              try {
                _write(peer, 'B');
                final baseline = await _pixels(retained, peer);
                _expectInk(baseline);
                retained.captureRenderHold(peer);
                expect(retained.hasRenderHold, isTrue);
                for (var mark = 0x300; mark < 0x310; mark++) {
                  _write(changing, '\u03b1${String.fromCharCode(mark)}');
                  first.requestTerminalSync();
                  _expectInk(await _pixels(first, changing));
                }
                expect(await _pixels(retained, peer), orderedEquals(baseline));
                retained.releaseRenderHold();
                expect(await _pixels(retained, peer), orderedEquals(baseline));
                retained.updateInput(
                  focused: retained.focused,
                  blinkVisible: false,
                  preeditText: retained.preeditText,
                );
                expect(await _pixels(retained, peer), orderedEquals(baseline));
                retained.captureRenderHold(peer);
                expect(retained.hasRenderHold, isTrue);
                _write(peer, 'C');
                retained.requestTerminalSync();
                expect(await _pixels(retained, peer), orderedEquals(baseline));
                retained.releaseRenderHold();
                final fresh = await _pixels(retained, peer);
                _expectInk(fresh);
                final referenceTerminal = Terminal(cols: 2, rows: 1);
                final reference = _surface(pool, referenceTerminal, metrics);
                try {
                  _write(referenceTerminal, 'C');
                  expect(
                    fresh,
                    orderedEquals(await _pixels(reference, referenceTerminal)),
                  );
                } finally {
                  reference.dispose();
                  referenceTerminal.dispose();
                }
              } finally {
                first.dispose();
                retained.dispose();
                pool.dispose();
                changing.dispose();
                peer.dispose();
              }
            });
          },
        );
      }
    });

    group('Kitty image composition', () {
      const redPixel = 0xff0000ff;
      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 8, rows: 2)
          ..kittyImageStorageLimit = 1 << 20
          ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16);
        addTearDown(terminal.dispose);
      });

      Future<TerminalSurface> drawImage(String input) async {
        terminal.write(utf8.encode('\x1b[?25l$input'));
        final atlas = AtlasPool();
        addTearDown(atlas.dispose);
        final decoded = Completer<void>();
        final surface = TerminalSurface(
          atlasPool: atlas,
          theme: TerminalTheme.dark(),
          metrics: const CellMetrics(
            cellWidth: 8,
            cellHeight: 16,
            baseline: 12,
          ),
          devicePixelRatio: 1,
          onImageReady: decoded.complete,
        );
        addTearDown(surface.dispose);
        surface.layout(
          terminal: terminal,
          grid: surface.measureGrid(
            const BoxConstraints.tightFor(width: 64, height: 32),
          ),
          surfacePadding: EdgeInsets.zero,
          onGeometryChanged: SurfaceGeometry.tryFrom,
        );
        final recorder = PictureRecorder();
        surface.draw(Canvas(recorder), terminal);
        recorder.endRecording().dispose();
        await decoded.future;
        return surface;
      }

      Future<List<int>> sample(TerminalSurface surface) async {
        final recorder = PictureRecorder();
        surface.draw(Canvas(recorder), terminal);
        final picture = recorder.endRecording();
        addTearDown(picture.dispose);
        final image = await picture.toImage(64, 32);
        addTearDown(image.dispose);
        final pixels = (await image.toByteData())!;
        return [
          for (final x in [4, 12, 20]) pixels.getUint32((8 * 64 + x) * 4),
        ];
      }

      test(
        'deep images sit between the base and explicit backgrounds',
        () async {
          final surface = await drawImage(
            '\x1b_Ga=T,f=24,i=1,s=1,v=1,c=2,r=1,C=1,z=-1073741825;/wAA\x1b\\'
            '\x1b[1;2H\x1b[48;2;0;255;0m ',
          );
          final row = await sample(surface);
          expect(row[0], redPixel);
          expect(row[1], 0x00ff00ff);
          expect(row[2], isNot(redPixel));
        },
      );

      test(
        'virtual graphics replace placeholder text and move with it',
        () async {
          final surface = await drawImage(
            '\x1b_Ga=T,f=24,i=1,p=1,s=1,v=2,U=1,c=1,r=1;/wAA/wAA\x1b\\'
            '\x1b[38;5;1;58;5;1m\u{10eeee}\x1b[0mA',
          );
          const viewport = Size(64, 32);
          expect(surface.readVisibleText(viewport), ' A');
          expect((await sample(surface)).first, redPixel);
          terminal.write(
            utf8.encode('\x1b[2J\x1b[1;3H\x1b[38;5;1;58;5;1m\u{10eeee}'),
          );
          surface.requestTerminalSync();
          final moved = await sample(surface);
          expect(moved.first, isNot(redPixel));
          expect(moved.last, redPixel);
          expect(surface.readVisibleText(viewport), isEmpty);
        },
      );

      test('straight alpha Kitty pixels blend over cell colors', () async {
        final payload = base64Encode([255, 0, 0, 128]);
        final surface = await drawImage(
          '\x1b[48;2;0;0;255m \r'
          '\x1b_Ga=T,f=32,i=1,s=1,v=1,c=1,r=1,C=1;$payload\x1b\\',
        );
        expect((await sample(surface)).first, 0x80007fff);
      });
    });
  });
}

TerminalSurface _surface(
  AtlasPool pool,
  Terminal terminal,
  CellMetrics metrics,
) {
  final surface = TerminalSurface(
    atlasPool: pool,
    theme: TerminalTheme.dark().copyWith(fontSize: metrics.cellHeight * .75),
    metrics: metrics,
    devicePixelRatio: 1,
    focused: false,
    onImageReady: () {},
  );
  surface.layout(
    terminal: terminal,
    grid: surface.measureGrid(
      BoxConstraints.tightFor(
        width: metrics.cellWidth * 2,
        height: metrics.cellHeight,
      ),
    ),
    surfacePadding: EdgeInsets.zero,
    onGeometryChanged: SurfaceGeometry.tryFrom,
  );
  return surface;
}

Future<Uint8List> _pixels(
  TerminalSurface surface,
  Terminal terminal, {
  bool fullResolution = false,
}) async {
  final width = fullResolution
      ? (surface.metrics.cellWidth * surface.cols).ceil()
      : 128;
  final height = fullResolution
      ? (surface.metrics.cellHeight * surface.rows).ceil()
      : 128;
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder)
    ..clipRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
  final scale = fullResolution
      ? 1.0
      : 128 / (surface.metrics.cellWidth * surface.cols);
  canvas.scale(scale);
  surface.draw(canvas, terminal);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final data = (await image.toByteData())!;
      return Uint8List.fromList(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void _expectInk(Uint8List bytes) {
  var ink = 0;
  var background = 0;
  for (var offset = 0; offset < bytes.length; offset += 4) {
    if (bytes[offset + 3] == 0) continue;
    if (bytes[offset] == 29 &&
        bytes[offset + 1] == 31 &&
        bytes[offset + 2] == 33) {
      background++;
    } else {
      ink++;
    }
  }
  expect(
    ink,
    greaterThan(0),
    reason: 'The requested glyph must paint visible ink.',
  );
  expect(
    background,
    greaterThan(0),
    reason: 'The opaque terminal background must remain.',
  );
}

void _write(Terminal terminal, String content) {
  terminal.write(
    Uint8List.fromList(
      utf8.encode(
        '\x1b]11;#1d1f21\x07\x1b]10;#c5c8c6\x07\x1b[?25l\x1b[2J\x1b[H$content',
      ),
    ),
  );
}
