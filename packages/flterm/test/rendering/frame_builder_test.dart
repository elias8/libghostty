@Tags(['ffi'])
library;

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/foundation/cell_range.dart';
import 'package:flterm/src/foundation/dynamic_color.dart';
import 'package:flterm/src/foundation/terminal_theme.dart';
import 'package:flterm/src/links/link_settings.dart'
    show ActivatedLink, LinkType;
import 'package:flterm/src/links/link_snapshot.dart';
import 'package:flterm/src/rendering/atlas/atlas.dart';
import 'package:flterm/src/rendering/atlas/sprite_buffer.dart';
import 'package:flterm/src/rendering/frame_builder.dart';
import 'package:flterm/src/rendering/paint_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

import 'helpers/font_loader.dart';

void main() {
  group('FrameBuilder', () {
    setUpAll(loadBundledFonts);
    const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);

    void writeUtf8(Terminal terminal, String text) {
      terminal.write(Uint8List.fromList(utf8.encode(text)));
    }

    Future<Uint8List> rasterize(
      int width,
      int height,
      void Function(Canvas) paint,
    ) async {
      final recorder = PictureRecorder();
      paint(Canvas(recorder));
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      try {
        return Uint8List.sublistView((await image.toByteData())!);
      } finally {
        image.dispose();
        picture.dispose();
      }
    }

    List<double> xPositions(AtlasSprites sprites) {
      final transforms = sprites.sealedTransforms;
      return List.generate(sprites.count, (index) => transforms[index * 4 + 2]);
    }

    List<double> yPositions(AtlasSprites sprites) {
      final transforms = sprites.sealedTransforms;
      return List.generate(sprites.count, (index) => transforms[index * 4 + 3]);
    }

    String entryRectKey(AtlasEntry entry) {
      return [
        entry.srcLeft,
        entry.srcTop,
        entry.srcRight,
        entry.srcBottom,
      ].join(',');
    }

    String spriteRectKey(AtlasSprites sprites, int index) {
      final rects = sprites.sealedRects;
      final offset = index * 4;
      return [
        rects[offset],
        rects[offset + 1],
        rects[offset + 2],
        rects[offset + 3],
      ].join(',');
    }

    List<String> wideGlyphs(
      Atlas atlas,
      AtlasSprites sprites,
      Iterable<String> glyphs,
    ) {
      final glyphByRect = <String, String>{};
      for (final glyph in glyphs) {
        final entry = atlas.addCodepoint(
          glyph.runes.single,
          bold: false,
          italic: false,
          span: 2,
        ) as AtlasEntry;
        glyphByRect[entryRectKey(entry)] = glyph;
      }
      return [
        for (var i = 0; i < sprites.count; i++)
          glyphByRect[spriteRectKey(sprites, i)]!,
      ];
    }

    ({
      Terminal terminal,
      Atlas atlas,
      SpriteBuffer sprites,
      PaintState state,
      FrameBuilder builder,
    })
    createFrame({
      required int cols,
      required int rows,
      TerminalTheme? theme,
      double dpr = 1,
      CellMetrics cellMetrics = metrics,
    }) {
      final terminal = Terminal(cols: cols, rows: rows);
      final resolvedTheme = theme ?? TerminalTheme.dark();
      final atlas = Atlas(
        AtlasConfig.fromTheme(
          theme: resolvedTheme,
          metrics: cellMetrics,
          devicePixelRatio: dpr,
        ),
      );
      final sprites = SpriteBuffer();
      final state = PaintState(resolvedTheme, cellMetrics)
        ..cols = cols
        ..rows = rows;
      final builder = FrameBuilder(atlas, sprites, state)
        ..configure(rows, cols);
      addTearDown(() {
        builder.dispose();
        sprites.dispose();
        atlas.dispose();
        terminal.dispose();
      });
      return (
        terminal: terminal,
        atlas: atlas,
        sprites: sprites,
        state: state,
        builder: builder,
      );
    }

    late Terminal terminal;
    late Atlas atlas;
    late SpriteBuffer sprites;
    late PaintState state;
    late FrameBuilder builder;

    setUp(() {
      (:terminal, :atlas, :sprites, :state, :builder) = createFrame(
        cols: 8,
        rows: 2,
      );
    });

    Future<int> backgroundPixel(int col, int row) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      sprites.background.paint(canvas, Paint());
      final picture = recorder.endRecording();
      final image = picture.toImageSync(state.cols * 8, state.rows * 16);
      try {
        final pixels = (await image.toByteData())!;
        return pixels.getUint32(
          ((row * 16 + 8) * image.width + col * 8 + 4) * 4,
        );
      } finally {
        image.dispose();
        picture.dispose();
      }
    }

    group('sync', () {
      group('row updates and glyphs', () {
        test('switching terminals refreshes rows even without new output', () {
          final other = Terminal(cols: 8, rows: 2);
          addTearDown(other.dispose);
          writeUtf8(terminal, '\x1b[38;2;1;2;3mA');
          writeUtf8(other, '\x1b[38;2;4;5;6mB');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.sealedColors, [0xff010203.toSigned(32)]);

          builder.sync(other, terminalDirty: false);
          expect(sprites.regular.sealedColors, [0xff040506.toSigned(32)]);
          builder.sync(terminal, terminalDirty: false);
          expect(sprites.regular.sealedColors, [0xff010203.toSigned(32)]);
        });

        test('preserves rows when viewport identities move and return', () {
          writeUtf8(
            terminal,
            '\x1b[38;2;1;2;3mA\r\n\x1b[38;2;4;5;6mB\r\n\x1b[38;2;7;8;9mC',
          );
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.sealedColors, [
            0xFF040506.toSigned(32),
            0xFF070809.toSigned(32),
          ]);
          terminal.scrollViewport(-1);
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.sealedColors, [
            0xFF010203.toSigned(32),
            0xFF040506.toSigned(32),
          ]);
          terminal.scrollToBottom();
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.sealedColors, [
            0xFF040506.toSigned(32),
            0xFF070809.toSigned(32),
          ]);
        });

        test(
          'erase colors do not leak into reused rows or resized tails',
          () async {
            void sync(String data) {
              writeUtf8(terminal, data);
              builder.sync(terminal, terminalDirty: true);
            }

            sync(
              '\x1b[38;2;1;2;3;48;2;0;0;0mA'
              '\x1b[38;2;4;5;6;48;2;7;8;9mBB\x1b[49mCC\x1b[0mD',
            );
            expect(await backgroundPixel(0, 0), 0x000000ff);
            expect(await backgroundPixel(1, 0), 0x070809ff);
            expect(await backgroundPixel(2, 0), 0x070809ff);
            expect(await backgroundPixel(3, 0), 0);
            expect(await backgroundPixel(4, 0), 0);
            expect(sprites.regular.sealedColors, [
              0xff010203.toSigned(32),
              ...List.filled(4, 0xff040506.toSigned(32)),
              state.terminalForegroundArgb.toSigned(32),
            ]);

            sync('\x1b[1;8H\x1b[48;2;17;34;51m\x1b[K\x1b[0m');
            expect(await backgroundPixel(7, 0), 0x112233ff);
            expect(await backgroundPixel(6, 0), 0);
            sync('\x1b[H\x1b[2K');
            builder.markRowsDirty(0, 2);
            builder.sync(terminal, terminalDirty: false);
            expect(await backgroundPixel(7, 0), 0);
            sync('\x1b[2;1H\x1b[48;2;1;3;5m\x1b[X\x1b[0m\x1b[2;1H\r\n');
            expect(await backgroundPixel(0, 0), 0x010305ff);
            expect(await backgroundPixel(7, 0), 0);
            terminal.resize(cols: 12, rows: 2);
            state.cols = 12;
            builder.configure(2, 12);
            sync('\x1b[1;12H\x1b[48;2;3;4;5m\x1b[K\x1b[0m');
            expect(await backgroundPixel(11, 0), 0x030405ff);
            expect(await backgroundPixel(7, 0), 0);
          },
        );

        test('a changed cluster does not replace another in the same row', () {
          String clusterRect(String text) => entryRectKey(
            atlas.add((text: text, bold: false, italic: false)) as AtlasEntry,
          );
          const acute = 'e\u0301';
          const slash = 'q\u0338';
          const grave = 'o\u0300';
          writeUtf8(terminal, '$acute$slash');
          builder.sync(terminal, terminalDirty: true);
          expect(spriteRectKey(sprites.regular, 0), clusterRect(acute));
          expect(spriteRectKey(sprites.regular, 1), clusterRect(slash));

          writeUtf8(terminal, '\x1b[1;1H \x1b[1;4H$grave');
          builder.sync(terminal, terminalDirty: true);
          builder.markRowsDirty(0, 1);
          builder.sync(terminal, terminalDirty: false);
          expect(xPositions(sprites.regular), [8, 24]);
          expect(spriteRectKey(sprites.regular, 0), clusterRect(slash));
          expect(spriteRectKey(sprites.regular, 1), clusterRect(grave));
        });

        test('replaces grapheme and wide content with plain text', () {
          writeUtf8(terminal, 'e\u0301\u4e2d');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.count, 1);
          expect(
            spriteRectKey(sprites.regular, 0),
            entryRectKey(
              atlas.add((text: 'e\u0301', bold: false, italic: false))
                  as AtlasEntry,
            ),
          );
          writeUtf8(terminal, '\r\x1b[2KAB');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.count, 2);
          expect(sprites.wide.count, 0);
          expect(sprites.emoji.count, 0);
          expect(xPositions(sprites.regular), [0, 8]);
          builder.markRowsDirty(0, 1);
          builder.sync(terminal, terminalDirty: false);
          expect(sprites.regular.count, 2);
          expect(xPositions(sprites.regular), [0, 8]);
        });

        test('emits text, sprite, and emoji channels', () {
          writeUtf8(terminal, 'A\u2500\u{1F600}');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.count, greaterThan(0));
          expect(sprites.sprite.count, greaterThan(0));
          expect(sprites.emoji.count, greaterThan(0));
          expect(atlas.spriteImage, isNotNull);
          expect(atlas.emojiImage, isNotNull);
        });

        test('rebuilds external and terminal dirty rows together', () {
          writeUtf8(terminal, 'A\r\nB');
          builder.sync(terminal, terminalDirty: true);
          builder.markRowsDirty(1, 2);
          writeUtf8(terminal, '\x1b[1;1HC');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.count, 2);
        });

        test(
          'faint dims selected text and underline, keeping the fill',
          () async {
            state.updateTheme(
              state.theme.copyWith(
                faintOpacity: 0.5,
                backgroundOpacity: 0.25,
                applyOpacityToCellBackgrounds: true,
                selection: const SelectionTheme(
                  foreground: DynamicColor.fixed(Color(0xff334455)),
                  background: DynamicColor.fixed(Color(0xff112233)),
                ),
              ),
            );
            writeUtf8(terminal, '\x1b[2;4;58;2;1;2;3mA');
            final cell = GridRef.at(terminal, const Position(row: 0, col: 0));
            terminal.selection = Selection.fromRefs(start: cell, end: cell);
            builder.sync(terminal, terminalDirty: true);
            expect(
              sprites.underline.sealedColors.single,
              0x80010203.toSigned(32),
            );
            expect(
              sprites.regular.sealedColors.single,
              0x80334455.toSigned(32),
            );
            expect(await backgroundPixel(0, 0), 0x112233ff);
          },
        );

        test('keeps the visible tail when clipping starts at column zero', () {
          final frame = createFrame(cols: 4, rows: 1);

          frame.builder.sync(
            frame.terminal,
            terminalDirty: true,
            preeditText: '一二三四五',
          );

          expect(xPositions(frame.sprites.wide), [0.0, 16.0]);
          expect(
            wideGlyphs(frame.atlas, frame.sprites.wide, [
              '一',
              '二',
              '三',
              '四',
              '五',
            ]),
            ['四', '五'],
          );
        });
      });

      group('cell colors and styles', () {
        test(
          'backgrounds span wide glyphs and stop at color boundaries',
          () async {
            writeUtf8(terminal, '\x1b[48;2;1;2;3mA東京B\x1b[48;2;4;5;6m界');
            builder.sync(terminal, terminalDirty: true);
            expect(sprites.background.count, 2);
            expect(await backgroundPixel(2, 0), 0x010203ff);
            expect(await backgroundPixel(5, 0), 0x010203ff);
            expect(await backgroundPixel(6, 0), 0x040506ff);
            expect(await backgroundPixel(7, 0), 0x040506ff);

            writeUtf8(terminal, '\r\x1b[0m\x1b[2K\x1b[48;2;7;8;9m界\x1b[0mX');
            builder.sync(terminal, terminalDirty: true);
            expect(await backgroundPixel(1, 0), 0x070809ff);
            expect(await backgroundPixel(2, 0), 0);
            expect(await backgroundPixel(7, 0), 0);
          },
        );

        test('preserves RGB and palette erase backgrounds', () async {
          terminal.palette = [
            for (var i = 0; i < 256; i++)
              if (i == 1) const RgbColor(4, 5, 6) else const RgbColor(0, 0, 0),
          ];
          writeUtf8(
            terminal,
            '\x1b[48;2;1;2;3m\x1b[2K\x1b[2;1H\x1b[41m\x1b[2K\x1b[0m',
          );
          builder.sync(terminal, terminalDirty: true);
          final recorder = PictureRecorder();
          final canvas = Canvas(recorder);
          sprites.background.paint(canvas, Paint());
          final picture = recorder.endRecording();
          final image = picture.toImageSync(64, 32);
          final pixels = (await image.toByteData())!;
          expect(pixels.getUint32(0), 0x010203FF);
          expect(pixels.getUint32(16 * 64 * 4), 0x040506FF);
          image.dispose();
          picture.dispose();
        });

        test('RGB blocks preserve both colors across text and selection', () {
          state.updateTheme(
            state.theme.copyWith(
              selection: const SelectionTheme(
                foreground: DynamicColor.cellBackground(),
                background: DynamicColor.cellForeground(),
              ),
            ),
          );
          writeUtf8(
            terminal,
            '\x1b[38;2;1;2;3;48;2;4;5;6m▀▀A=>'
            '\x1b[38;2;7;8;9m─\x1b[7m▄',
          );
          builder.sync(terminal, terminalDirty: true);
          final fg = 0xff010203.toSigned(32);
          final bg = 0xff040506.toSigned(32);
          final line = 0xff070809.toSigned(32);
          expect(sprites.sprite.sealedColors, [fg, fg, line, bg]);
          expect(sprites.regular.sealedColors, [fg]);
          expect(sprites.shaped.rows.first.single.clip.left, 24);
          expect(sprites.background.count, 2);

          final cell = GridRef.at(terminal, const Position(row: 0, col: 1));
          terminal.selection = Selection.fromRefs(start: cell, end: cell);
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.sprite.sealedColors, [fg, bg, line, bg]);
          expect(sprites.background.count, 4);
          expect(builder.readVisibleText(rows: 1, cols: 7), '▀▀A=>─▄');
        });

        test('RGB spaces respect decorations and break operator runs', () {
          writeUtf8(
            terminal,
            '=>\x1b[48;2;1;2;3m =>\x1b[4m \x1b[24;7m \x1b[0mX',
          );
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.shaped.rows.first.map((run) => run.clip.left), [
            0,
            24,
          ]);
          expect(sprites.underline.count, 1);
          expect(sprites.background.count, 2);
          expect(sprites.regular.sealedColors, [
            state.terminalForegroundArgb.toSigned(32),
          ]);
        });

        test('RGB colors survive punctuation and inverse text', () {
          writeUtf8(
            terminal,
            '\x1b[38;2;1;2;3;48;2;4;5;6mA.B\x1b[7mC\x1b[27mD',
          );
          builder.sync(terminal, terminalDirty: true);
          final fg = 0xff010203.toSigned(32);
          final bg = 0xff040506.toSigned(32);
          expect(sprites.regular.sealedColors, [fg, fg, fg, bg, fg]);
          expect(sprites.background.count, 3);
          expect(builder.readVisibleText(rows: 1, cols: 5), 'A.BCD');
        });

        test(
          'background runs distinguish white, transparent black and gaps',
          () {
            writeUtf8(terminal, '\x1b[38;2;1;2;3;48;2;255;255;255mA.\x1b[49mB');
            builder.sync(terminal, terminalDirty: true);
            expect(sprites.background.count, 1);

            state.updateTheme(
              state.theme.copyWith(
                backgroundOpacity: 0,
                applyOpacityToCellBackgrounds: true,
              ),
            );
            writeUtf8(
              terminal,
              '\r\x1b[48;2;0;0;0mA.\x1b[49mB\x1b[48;2;0;0;0mC',
            );
            builder.sync(terminal, terminalDirty: true);
            expect(sprites.background.count, 2);
          },
        );

        test('RGB replaces a cluster without losing adjacent styles', () {
          writeUtf8(terminal, '\x1b[38;2;1;2;3me\u0301o\u0300');
          builder.sync(terminal, terminalDirty: true);

          writeUtf8(terminal, '\r\x1b[48;2;4;5;6mA\x1b[1;3H\x1b[7mB\x1b[27mC');
          builder.sync(terminal, terminalDirty: true);
          builder.markRowsDirty(0, 1);
          builder.sync(terminal, terminalDirty: false);

          expect(builder.readVisibleText(rows: 1, cols: 4), 'Ao\u0300BC');
          final fg = 0xff010203.toSigned(32);
          final bg = 0xff040506.toSigned(32);
          expect(sprites.regular.sealedColors, [fg, fg, bg, fg]);
        });

        test('RGB runs respect ligatures and hidden cells on repaint', () {
          writeUtf8(
            terminal,
            '\x1b[?25l\x1b[38;2;1;2;3m=>A\x1b[38;2;4;5;6m7\x1b[8mB\x1b[28mC!=',
          );
          builder.sync(terminal, terminalDirty: true);
          final rects = sprites.regular.sealedRects.toList();
          final colors = [
            0xff010203.toSigned(32),
            0xff040506.toSigned(32),
            0xff040506.toSigned(32),
          ];
          expect(sprites.regular.sealedColors, colors);
          expect(sprites.shaped.rows[0].map((run) => run.clip.left), [0, 48]);

          builder.markRowsDirty(0, 1);
          builder.sync(terminal, terminalDirty: false);
          expect(sprites.regular.sealedRects, rects);
          expect(sprites.regular.sealedColors, colors);
          expect(sprites.shaped.rows[0].map((run) => run.clip.left), [0, 48]);
        });

        test('preserves page-local style colors across a tall viewport', () {
          final frame = createFrame(cols: 300, rows: 400);
          final input = StringBuffer();
          for (var row = 0; row < 400; row++) {
            input.write('\x1b[${row + 1};1H\x1b[38;2;${row % 256};2;3mA');
          }
          writeUtf8(frame.terminal, input.toString());
          expect(frame.terminal.memoryUsage.primaryPages, greaterThan(1));
          final snapshot = RenderState();
          final rows = RowIterator();
          final cells = CellIterator();
          final colorsById = <int, int>{};
          var hasPageLocalCollision = false;
          try {
            snapshot.update(frame.terminal);
            rows.reset(snapshot);
            while (rows.next()) {
              cells.reset(rows);
              expect(cells.next(), isTrue);
              final id = cells.styleId;
              final color = (cells.style.foreground as RgbColor).toArgb32;
              final previous = colorsById[id];
              if (id > 0 &&
                  id < 1024 &&
                  previous != null &&
                  previous != color) {
                hasPageLocalCollision = true;
              }
              colorsById[id] = color;
            }
          } finally {
            cells.dispose();
            rows.dispose();
            snapshot.dispose();
          }
          expect(hasPageLocalCollision, isTrue);
          frame.builder.sync(frame.terminal, terminalDirty: true);
          expect(frame.sprites.regular.sealedColors, [
            for (var row = 0; row < 400; row++)
              (0xFF000203 | ((row % 256) << 16)).toSigned(32),
          ]);
        });

        test('resolves palette colors from render state colors', () {
          terminal.palette = [
            for (var i = 0; i < 256; i++)
              if (i == 1) const RgbColor(1, 2, 3) else const RgbColor(0, 0, 0),
          ];
          writeUtf8(terminal, '\x1b[31mA');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.sealedColors.single, 0xFF010203.toSigned(32));
        });

        test('updates terminal background after OSC 11', () {
          terminal.foreground = const RgbColor(255, 255, 255);
          terminal.background = const RgbColor(0, 0, 0);
          builder.sync(terminal, terminalDirty: true);
          writeUtf8(terminal, '\x1b]11;rgb:1e/20/24\x1b\\');

          builder.sync(terminal, terminalDirty: true);

          expect(state.terminalBackgroundArgb, 0xFF1E2024);
        });

        test('rebuilds retained text colors after OSC 10', () {
          terminal.foreground = const RgbColor(255, 255, 255);
          terminal.background = const RgbColor(0, 0, 0);
          writeUtf8(terminal, 'A\r\nB');
          builder.sync(terminal, terminalDirty: true);
          writeUtf8(terminal, '\x1b]10;rgb:01/02/03\x1b\\');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.sealedColors, [
            0xFF010203.toSigned(32),
            0xFF010203.toSigned(32),
          ]);
        });

        test('emits erase backgrounds after resize', () {
          final frame = createFrame(cols: 8, rows: 2);
          writeUtf8(
            frame.terminal,
            '\x1b[2;2H\x1b[48;2;30;32;36m\x1b[K\x1b[0m',
          );
          frame.builder.sync(frame.terminal, terminalDirty: true);
          frame.terminal.resize(cols: 10, rows: 2);
          frame.state
            ..cols = 10
            ..rows = 2;
          frame.builder
            ..configure(2, 10)
            ..markAllRowsDirty();

          frame.builder.sync(frame.terminal, terminalDirty: true);

          expect(frame.sprites.background.count, greaterThan(0));
        });

        test('resolves underline colors from render state colors', () {
          terminal.palette = [
            for (var i = 0; i < 256; i++)
              if (i == 1) const RgbColor(1, 2, 3) else const RgbColor(0, 0, 0),
          ];
          writeUtf8(terminal, '\x1b[4;58;5;1mA');

          builder.sync(terminal, terminalDirty: true);

          expect(
            sprites.underline.sealedColors.single,
            0xFF010203.toSigned(32),
          );
        });

        test('emits selection background without terminal access in paint', () {
          writeUtf8(terminal, 'hello');
          terminal.selection = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 1)),
            end: GridRef.at(terminal, const Position(row: 0, col: 2)),
          );

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.background.count, greaterThan(0));
        });

        test('resets hidden style state at a default row', () {
          final frame = createFrame(cols: 1, rows: 2);
          writeUtf8(frame.terminal, '\x1b[8;31mA\x1b[0m\r\nB');

          frame.builder.sync(frame.terminal, terminalDirty: true);

          expect(frame.sprites.regular.sealedColors, [
            frame.state.terminalForegroundArgb.toSigned(32),
          ]);
          expect(yPositions(frame.sprites.regular), [16.0]);
        });
      });

      group('symbol cell width', () {
        test('lets a private-use symbol occupy a following blank cell', () {
          writeUtf8(terminal, '\u{E5FF} A');

          builder.sync(terminal, terminalDirty: true);

          expect(
            (sprites.regular.count, sprites.wide.count, sprites.emoji.count),
            (1, 1, 0),
          );
        });

        test('constrains a private-use symbol before text to one cell', () {
          writeUtf8(terminal, '\u{E5FF}A');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.count, 2);
          expect(sprites.wide.count, 0);
        });

        test('constrains consecutive private-use symbols to one cell', () {
          writeUtf8(terminal, '\u{E5FF}\u{E5FF} ');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.regular.count, 2);
          expect(sprites.wide.count, 0);
        });

        test('lets a symbol borrow after an invisible symbol', () {
          writeUtf8(terminal, '\x1b[8m\u{E5FF}\x1b[28m\u{E5FF} ');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.wide.count, 1);
        });

        test('constrains a final-column private-use symbol to one cell', () {
          final frame = createFrame(cols: 1, rows: 1);
          writeUtf8(frame.terminal, '\u{E5FF}');

          frame.builder.sync(frame.terminal, terminalDirty: true);

          expect(frame.sprites.regular.count, 1);
          expect(frame.sprites.wide.count, 0);
        });

        test('does not expand a private-use symbol over nonbreaking space', () {
          writeUtf8(terminal, '\u{E5FF}\u00A0');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.wide.count, 0);
        });
      });

      group('text shaping', () {
        test('emits operator ligatures without adding text atlas entries', () {
          final initialCacheSize = atlas.cacheSize;
          writeUtf8(terminal, '\x1b[?25l=> != ==');

          builder.sync(terminal, terminalDirty: true);

          expect(sprites.shaped.count, 3);
          expect(
            sprites.shaped.rows.where((row) => row.isNotEmpty).single,
            hasLength(3),
          );
          expect(atlas.cacheSize, initialCacheSize);
        });

        test('shorter operator runs retain only their current ink extent', () {
          writeUtf8(terminal, '\x1b[?25l======\r\n=>');
          builder.sync(terminal, terminalDirty: true);
          final arrow = sprites.shaped.rows[1].single.paragraph;
          expect(sprites.shaped.rows[0].single.clip.width, 49);

          writeUtf8(terminal, '\x1b[1;1H\x1b[2K?');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.shaped.rows[0], isEmpty);

          writeUtf8(terminal, '\x1b[1;1H\x1b[2K=>');
          builder.sync(terminal, terminalDirty: true);
          final short = sprites.shaped.rows[0].single;
          expect(short.paragraph, same(arrow));
          expect(short.clip, const Rect.fromLTWH(0, 0, 17, 16));

          writeUtf8(terminal, '\x1b[1;1H\x1b[2KA!=');
          builder.sync(terminal, terminalDirty: true);
          final shifted = sprites.shaped.rows[0].single;
          expect(shifted.paragraph, isNot(same(arrow)));
          expect(shifted.clip, const Rect.fromLTWH(8, 0, 17, 16));
        });

        test(
          'shared operator paragraphs survive replacing one visible row',
          () {
            writeUtf8(terminal, '\x1b[?25l=>\r\n=>');
            builder.sync(terminal, terminalDirty: true);
            final untouched = sprites.shaped.rows[1].single;
            expect(
              sprites.shaped.rows[0].single.paragraph,
              same(untouched.paragraph),
            );
            builder.markRowsDirty(0, 1);
            builder.sync(terminal, terminalDirty: false);
            expect(sprites.shaped.rows[1].single, same(untouched));
            writeUtf8(terminal, '\x1b[1;1H!=');
            builder.sync(terminal, terminalDirty: true);
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder);
            canvas.drawParagraph(untouched.paragraph, untouched.offset);
            final picture = recorder.endRecording();
            picture.dispose();
            expect(
              sprites.shaped.rows[1].single.paragraph,
              same(untouched.paragraph),
            );
            expect(untouched.clip, const Rect.fromLTWH(0, 16, 17, 16));
            expect(
              sprites.shaped.rows[0].single.clip,
              const Rect.fromLTWH(0, 0, 17, 16),
            );
            builder.markRowsDirty(0, 1);
            writeUtf8(terminal, '\x1b[1;1H=>');
            builder.sync(terminal, terminalDirty: true);
            expect(
              sprites.shaped.rows[0].single.paragraph,
              same(untouched.paragraph),
            );
          },
        );

        test('separates operator runs at a foreground color boundary', () {
          writeUtf8(terminal, '=>\x1b[31m!=');

          builder.sync(terminal, terminalDirty: true);

          expect(
            sprites.shaped.rows.where((row) => row.isNotEmpty).single,
            hasLength(2),
          );
        });

        test(
          'fixed pitch keeps natural glyph ink for both spacing directions',
          () async {
            for (final fontSize in [11.0, 15.0]) {
              const cols = 10;
              final theme = TerminalTheme.dark().copyWith(fontSize: fontSize);
              final frame = createFrame(cols: cols, rows: 1, theme: theme);
              writeUtf8(frame.terminal, '\x1b[?25l ${r'$' * 8}');
              frame.builder.sync(frame.terminal, terminalDirty: true);
              expect(frame.sprites.shaped.rows.single, hasLength(1));

              final foreground = Color(frame.state.terminalForegroundArgb);
              final glyph =
                  (ParagraphBuilder(
                          ParagraphStyle(
                            fontSize: fontSize,
                            fontFamily: theme.fontFamily,
                          ),
                        )
                        ..pushStyle(
                          TextStyle(
                            fontSize: fontSize,
                            fontFamily: theme.fontFamily,
                            color: foreground,
                          ),
                        )
                        ..addText(r'$')
                        ..pop())
                      .build()
                    ..layout(const ParagraphConstraints(width: .infinity));
              addTearDown(glyph.dispose);
              expect(
                glyph.longestLine,
                fontSize < 12 ? lessThan(8) : greaterThan(8),
              );

              Future<Uint8List> pixels({required bool reference}) =>
                  rasterize(80, 16, (canvas) {
                    if (reference) {
                      canvas.clipRect(
                        const Rect.fromLTWH(8, 0, 64, 16),
                        doAntiAlias: false,
                      );
                      for (var col = 1; col <= 8; col++) {
                        canvas.drawParagraph(
                          glyph,
                          Offset(
                            col * metrics.cellWidth,
                            metrics.baseline - glyph.alphabeticBaseline,
                          ),
                        );
                      }
                    } else {
                      frame.sprites.shaped.paint(canvas);
                    }
                  });

              expect(
                await pixels(reference: false),
                await pixels(reference: true),
                reason: 'natural $fontSize px glyph outlines on an 8px grid',
              );
            }
          },
        );

        test('italic punctuation stays on-grid across chunks', () async {
          const dpr = 1.25;
          const cols = 265;
          const pxCell = 11;
          const cellMetrics = CellMetrics(
            cellWidth: pxCell / dpr,
            cellHeight: 16,
            baseline: 12,
          );
          final frame = createFrame(
            cols: cols,
            rows: 1,
            dpr: dpr,
            cellMetrics: cellMetrics,
            theme: TerminalTheme.dark().copyWith(fontSize: 11),
          );
          const filler = r'$';
          final text = '${filler * 7}=>${filler * 246}=>${filler * 3}';
          final controlColumn = 2 + text.indexOf('=>');
          final seamColumn = 2 + text.lastIndexOf('=>');
          writeUtf8(frame.terminal, '\x1b[?25l  \x1b[3m$text');
          frame.builder.sync(frame.terminal, terminalDirty: true);
          final chunks = frame.sprites.shaped.rows.single;
          expect(chunks, hasLength(2));
          expect(chunks.first.clip.left, cellMetrics.cellWidth * 2);
          expect(
            chunks.first.clip.right,
            cellMetrics.cellWidth * (seamColumn + 1),
          );
          expect(chunks.first.clip.right, chunks.last.clip.left);
          expect(
            chunks.last.clip.right,
            greaterThan(262 * cellMetrics.cellWidth),
          );
          expect(frame.atlas.cacheSize, 0);

          const width = cols * pxCell;
          const height = 20;
          final rgba = await rasterize(width, height, (canvas) {
            frame.sprites.shaped.paint(canvas..scale(dpr));
          });
          final paintedColumns = <int>{};
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < width; x++) {
              if (rgba[(y * width + x) * 4 + 3] > 64) {
                paintedColumns.add(x ~/ pxCell);
              }
            }
          }
          expect(paintedColumns, {for (var col = 2; col < 262; col++) col});

          const rowBytes = width * 4;
          int alpha(int col, int x, int y) =>
              rgba[y * rowBytes + (col * pxCell + x) * 4 + 3];
          var different = 0;
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < pxCell * 2; x++) {
              final control = alpha(controlColumn, x, y);
              if ((control - alpha(seamColumn, x, y)).abs() > 32) different++;
            }
          }
          expect(different, lessThan(6), reason: 'ligature at the seam');

          Future<Uint8List> shapeArrow({required bool ligatures}) async {
            const pxSize = 11 * dpr;
            // The bundled JetBrains fixture has a 600/1000 em advance.
            const spacing = pxCell - pxSize * 0.6;
            final paragraph =
                (ParagraphBuilder(
                        ParagraphStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: pxSize,
                          textDirection: TextDirection.ltr,
                        ),
                      )
                      ..pushStyle(
                        TextStyle(
                          fontFamily: 'JetBrains Mono',
                          fontSize: pxSize,
                          fontStyle: FontStyle.italic,
                          color: const Color(0xffffffff),
                          letterSpacing: spacing,
                          fontFeatures: [
                            FontFeature('liga', ligatures ? 1 : 0),
                            FontFeature('calt', ligatures ? 1 : 0),
                            const FontFeature.disable('kern'),
                          ],
                        ),
                      )
                      ..addText('${filler * 2}=>${filler * 2}')
                      ..pop())
                    .build()
                  ..layout(const ParagraphConstraints(width: .infinity));
            try {
              return await rasterize(pxCell * 2, height, (canvas) {
                canvas.drawParagraph(
                  paragraph,
                  Offset(
                    -2 * pxCell - spacing / 2,
                    cellMetrics.baseline * dpr - paragraph.alphabeticBaseline,
                  ),
                );
              });
            } finally {
              paragraph.dispose();
            }
          }

          final arrow = await shapeArrow(ligatures: true);
          final operators = await shapeArrow(ligatures: false);
          var arrowMismatch = 0;
          var operatorsMismatch = 0;
          for (var y = 0; y < height; y++) {
            for (var x = 0; x < pxCell * 2; x++) {
              final index = (y * pxCell * 2 + x) * 4 + 3;
              final sample = alpha(seamColumn, x, y);
              if ((sample - arrow[index]).abs() > 32) arrowMismatch++;
              if ((sample - operators[index]).abs() > 32) {
                operatorsMismatch++;
              }
            }
          }
          expect(arrowMismatch, lessThan(6), reason: 'enabled arrow ink');
          expect(
            operatorsMismatch,
            greaterThan(12),
            reason: 'distinct unshaped punctuation',
          );
        });

        test(
          'last shaped glyph retains its overhang on the snapped grid',
          () async {
            const dpr = 1.25;
            const cellWidth = 14.0 / dpr;
            const cellMetrics = CellMetrics(
              cellWidth: cellWidth,
              cellHeight: 32.0 / dpr,
              baseline: 24.0 / dpr,
            );
            final theme = TerminalTheme.dark().copyWith(fontSize: 24.0 / dpr);
            final frame = createFrame(
              cols: 4,
              rows: 1,
              dpr: dpr,
              cellMetrics: cellMetrics,
              theme: theme,
            );
            writeUtf8(
              frame.terminal,
              '\x1b[?25l'
              r'$$&I',
            );
            frame.builder.sync(frame.terminal, terminalDirty: true);
            final run = frame.sprites.shaped.rows.single.single;
            expect(run.clip.right, closeTo(43 / dpr, 0.00001));
            expect(
              xPositions(frame.sprites.regular).single,
              closeTo(cellWidth * 3, 0.00001),
            );

            Future<Uint8List> pixels({
              required bool reference,
            }) => rasterize(56, 32, (canvas) {
              if (reference) {
                for (final (index, glyph) in [r'$', r'$', '&', 'I'].indexed) {
                  final paragraph =
                      (ParagraphBuilder(
                              ParagraphStyle(
                                fontFamily: theme.fontFamily,
                                fontSize: 24,
                              ),
                            )
                            ..pushStyle(
                              TextStyle(
                                fontFamily: theme.fontFamily,
                                fontSize: 24,
                                color: Color(
                                  frame.state.terminalForegroundArgb,
                                ),
                              ),
                            )
                            ..addText(glyph)
                            ..pop())
                          .build()
                        ..layout(const ParagraphConstraints(width: .infinity));
                  canvas.drawParagraph(
                    paragraph,
                    Offset(index * 14.0, 24 - paragraph.alphabeticBaseline),
                  );
                  addTearDown(paragraph.dispose);
                }
              } else {
                canvas.scale(dpr);
                frame.sprites.paintText(canvas, frame.atlas.textImage, 1 / dpr);
              }
            });

            final reference = await pixels(reference: true);
            final rendered = await pixels(reference: false);
            expect([
              for (var y = 0; y < 32; y++) reference[(y * 56 + 42) * 4 + 3],
            ], contains(greaterThan(0)));
            expect(rendered, reference);
          },
        );

        test('proportional punctuation follows the cell grid', () {
          final frame = createFrame(
            cols: 8,
            rows: 1,
            theme: TerminalTheme.dark().copyWith(fontFamily: 'Noto Sans JP'),
          );
          writeUtf8(frame.terminal, '\x1b[?25l .@!#');
          frame.builder.sync(frame.terminal, terminalDirty: true);
          expect(xPositions(frame.sprites.regular), [8, 16, 24, 32]);
          expect(frame.sprites.shaped.count, 0);
        });
      });

      group('selection, links and search', () {
        test('dense text keeps its ink when another row is highlighted', () {
          final frame = createFrame(cols: 40, rows: 2);
          final buffer = frame.sprites;
          writeUtf8(frame.terminal, '= >');
          frame.builder.sync(frame.terminal, terminalDirty: true);
          writeUtf8(
            frame.terminal,
            '\rAA=>AA\x1b[1;3;31mAA\x1b[0mAA\x1b[4mxy\x1b[0mAA\uE5FF '
            '\uE5FF A\x1b[8mhide\x1b[0mAA界e\u0301AA '
            '\x1b[38;2;1;2;3mA\x1b[38;2;4;5;6mA\x1b[38;2;7;8;9mA\x1b[0mA',
          );
          frame.builder.sync(frame.terminal, terminalDirty: true);

          final ref = GridRef.at(
            frame.terminal,
            const Position(row: 1, col: 0),
          );
          final match = Selection.fromRefs(start: ref, end: ref);
          List<Object> ink() => [
            for (final channel in [
              buffer.regular,
              buffer.wide,
              buffer.underline,
            ]) ...[
              channel.sealedRects.toList(),
              channel.sealedTransforms.toList(),
              channel.sealedColors.toList(),
            ],
            buffer.shaped.rows.first.single.clip,
          ];

          expect(buffer.wide.count, 3);
          expect(buffer.underline.count, 2);
          expect(buffer.regular.sealedColors.skip(buffer.regular.count - 4), [
            0xFF010203.toSigned(32),
            0xFF040506.toSigned(32),
            0xFF070809.toSigned(32),
            frame.state.terminalForegroundArgb.toSigned(32),
          ]);
          expect(
            buffer.shaped.rows.first.single.clip,
            // The bundled face advances 8.4px on this 8px grid. Its final
            // glyph may extend one pixel beyond the two logical cells.
            const Rect.fromLTWH(16, 0, 17, 16),
          );
          final original = ink();
          for (final highlights in [
            [match],
            const <Selection>[],
          ]) {
            frame.builder.markRowsDirty(0, 1);
            frame.builder.sync(
              frame.terminal,
              terminalDirty: false,
              searchMatches: highlights,
            );
            expect(ink(), original);
          }
        });

        test('clears old styles and keeps the selection on an empty row', () {
          writeUtf8(terminal, 'ABC\x1b[4;41mDEFGH\x1b[0m');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.underline.count, greaterThan(0));
          expect(sprites.background.count, greaterThan(0));

          writeUtf8(terminal, '\r\x1b[2KX');
          builder.sync(terminal, terminalDirty: true);
          expect(xPositions(sprites.regular), [0]);
          expect(sprites.underline.count, 0);
          expect(sprites.background.count, 0);

          writeUtf8(terminal, '\r\x1b[2K');
          terminal.selection = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 4)),
            end: GridRef.at(terminal, const Position(row: 0, col: 7)),
          );
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.regular.count, 0);
          expect(sprites.background.count, greaterThan(0));
        });

        test('reusing blank rows keeps overlays and new text independent', () {
          writeUtf8(terminal, '\x1b[4m界\r\n界\x1b[0m');
          builder.sync(terminal, terminalDirty: true);
          for (var i = 0; i < 2; i++) {
            writeUtf8(terminal, '\x1b[2J\x1b[H');
            builder.sync(terminal, terminalDirty: true);
          }
          expect(sprites.wide.count, 0);
          expect(sprites.underline.count, 0);

          writeUtf8(terminal, '\x1b[2;1H界');
          const range = CellRange(
            start: Position(row: 0, col: 4),
            end: Position(row: 0, col: 5),
          );
          builder.markAllRowsDirty();
          builder.sync(
            terminal,
            terminalDirty: true,
            links: (_) => LinkSnapshot.highlighted(range).frozen(),
          );
          expect(yPositions(sprites.wide), [16]);
          expect(xPositions(sprites.underline), [32, 40]);
          expect(yPositions(sprites.underline), [0, 0]);
          expect(builder.readVisibleText(rows: 2, cols: 8), '界');
        });

        test('overlays see cleared cells when a cached row shrinks', () {
          writeUtf8(terminal, 'AB\x1b[44m界e\u0301o\u0300XY\x1b[0m');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.wide.count, 1);
          expect(sprites.background.count, greaterThan(0));

          writeUtf8(terminal, '\r\x1b[2KZ');
          builder.sync(terminal, terminalDirty: true);
          const range = CellRange(
            start: Position(row: 0, col: 2),
            end: Position(row: 0, col: 7),
          );
          builder.markRowsDirty(0, 1);
          builder.sync(
            terminal,
            terminalDirty: false,
            links: (_) => LinkSnapshot.highlighted(range).frozen(),
          );
          expect(builder.readVisibleText(rows: 2, cols: 8), 'Z');
          expect(xPositions(sprites.regular), [0]);
          expect(sprites.wide.count, 0);
          expect(sprites.background.count, 0);
          expect(xPositions(sprites.underline), [16, 24, 32, 40, 48, 56]);
        });

        test('hover across empty row tails includes both endpoints', () {
          writeUtf8(terminal, 'A');
          const range = CellRange(
            start: Position(row: 0, col: 7),
            end: Position(row: 1, col: 1),
          );
          builder.sync(
            terminal,
            terminalDirty: true,
            links: (_) => LinkSnapshot.highlighted(range).frozen(),
          );
          expect(xPositions(sprites.underline), [56, 0, 8]);
          expect(yPositions(sprites.underline), [0, 16, 16]);

          writeUtf8(terminal, '\x1b[2;1HX\x1b[1;1HZ');
          builder.sync(terminal, terminalDirty: true);
          expect(sprites.underline.count, 0);
        });

        test(
          'link highlighting preserves explicit SGR underline and color',
          () {
            writeUtf8(terminal, '\x1b[4;58;2;1;2;3mA');
            const cell = Position(row: 0, col: 0);
            builder.sync(
              terminal,
              terminalDirty: true,
              links: (_) => LinkSnapshot.highlighted(
                const CellRange(start: cell, end: cell),
              ),
            );
            final single = atlas.addDecoration(.single) as AtlasEntry;
            expect(spriteRectKey(sprites.underline, 0), entryRectKey(single));
            expect(
              sprites.underline.sealedColors.single,
              0xFF010203.toSigned(32),
            );
          },
        );

        test('preserves link underline across a highlight boundary', () {
          final singleUnderline = atlas.addDecoration(.single) as AtlasEntry;
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              hyperlink: const HyperlinkTheme(
                idle: HyperlinkStyle(underline: .single),
              ),
            ),
          );
          writeUtf8(terminal, 'ab');
          terminal.selection = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 1)),
            end: GridRef.at(terminal, const Position(row: 0, col: 1)),
          );
          const link = LinkMatch(
            priority: 0,
            sourceOrder: 0,
            hoverOnly: false,
            link: ActivatedLink(
              type: LinkType.custom,
              id: 'test',
              text: 'ab',
              range: CellRange(
                start: Position(row: 0, col: 0),
                end: Position(row: 0, col: 1),
              ),
            ),
          );

          builder.sync(
            terminal,
            terminalDirty: true,
            links: (_) => const LinkSnapshot([link]),
          );

          expect(sprites.underline.count, 2);
          expect(
            spriteRectKey(sprites.underline, 0),
            entryRectKey(singleUnderline),
          );
          expect(
            spriteRectKey(sprites.underline, 1),
            entryRectKey(singleUnderline),
          );
        });

        test('emits search match colors', () {
          final search = Search(terminal);
          addTearDown(search.dispose);
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              search: const SearchTheme(
                match: SelectionTheme(
                  background: DynamicColor.fixed(Color(0xFF112233)),
                  foreground: DynamicColor.fixed(Color(0xFF445566)),
                ),
              ),
            ),
          );
          writeUtf8(terminal, 'h\x1b[38;2;1;2;3me\x1b[38;2;4;5;6mll\x1b[0mo');
          search.setNeedle('ell');
          search.run();

          builder.sync(
            terminal,
            terminalDirty: true,
            searchMatches: search.viewportMatches,
          );

          expect(sprites.background.count, greaterThan(0));
          expect(sprites.regular.sealedColors, [
            state.terminalForegroundArgb.toSigned(32),
            ...List.filled(3, 0xFF445566.toSigned(32)),
            state.terminalForegroundArgb.toSigned(32),
          ]);
        });

        test('highlights the visible part of a multiline search match', () {
          final frame = createFrame(cols: 5, rows: 2);
          final search = Search(frame.terminal);
          addTearDown(search.dispose);
          frame.state.updateTheme(
            TerminalTheme.dark().copyWith(
              search: const SearchTheme(
                match: SelectionTheme(
                  foreground: DynamicColor.fixed(Color(0xFF445566)),
                ),
              ),
            ),
          );
          writeUtf8(frame.terminal, 'abcdef\r\n11111\r\n22222\r\n33333');
          search.setNeedle('abcdef');
          search.run();
          frame.terminal.scrollToRow(1);
          search.run();

          frame.builder.sync(
            frame.terminal,
            terminalDirty: true,
            searchMatches: search.viewportMatches,
          );

          expect(
            frame.sprites.regular.sealedColors,
            contains(0xFF445566.toSigned(32)),
          );
        });

        test('drops search highlights when the viewport scrolls', () {
          final search = Search(terminal);
          addTearDown(search.dispose);
          writeUtf8(terminal, 'A\r\nB\r\nC');
          search.setNeedle('B');
          search.run();
          builder.sync(
            terminal,
            terminalDirty: true,
            searchMatches: search.viewportMatches,
          );
          expect(sprites.background.count, greaterThan(0));

          terminal.scrollToRow(0);
          builder.sync(terminal, terminalDirty: true);

          expect(sprites.background.count, 0);
        });

        test('applies highlight precedence', () {
          final search = Search(terminal);
          addTearDown(search.dispose);
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              selection: const SelectionTheme(
                foreground: DynamicColor.fixed(Color(0xFF0000FF)),
              ),
              search: const SearchTheme(
                match: SelectionTheme(
                  foreground: DynamicColor.fixed(Color(0xFFFF0000)),
                ),
                selectedMatch: SelectionTheme(
                  foreground: DynamicColor.fixed(Color(0xFF00FF00)),
                ),
              ),
            ),
          );
          writeUtf8(terminal, 'hello');
          terminal.selection = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 1)),
            end: GridRef.at(terminal, const Position(row: 0, col: 3)),
          );
          search.setNeedle('ell');
          search.run();

          builder.sync(
            terminal,
            terminalDirty: true,
            searchMatches: search.viewportMatches,
          );
          final ordinaryColors = sprites.regular.sealedColors.toList();
          search.selectNext();
          builder.sync(
            terminal,
            terminalDirty: true,
            searchMatches: search.viewportMatches,
            selectedSearchMatch: search.selectedMatch,
          );

          expect(ordinaryColors, contains(0xFF0000FF.toSigned(32)));
          expect(ordinaryColors, isNot(contains(0xFFFF0000.toSigned(32))));
          expect(
            sprites.regular.sealedColors,
            contains(0xFF00FF00.toSigned(32)),
          );
        });

        test('restores rows when search matches are cleared', () {
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              search: const SearchTheme(
                match: SelectionTheme(
                  foreground: DynamicColor.fixed(Color(0xFFFF0000)),
                ),
              ),
            ),
          );
          writeUtf8(terminal, 'AB\r\nCD');
          builder.sync(terminal, terminalDirty: true);
          final normalColors = sprites.regular.sealedColors.toList();
          final match = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 0)),
            end: GridRef.at(terminal, const Position(row: 0, col: 1)),
          );

          builder.sync(terminal, terminalDirty: false, searchMatches: [match]);
          builder.sync(terminal, terminalDirty: false, searchMatches: const []);

          expect(sprites.regular.sealedColors, normalColors);
        });
      });

      group('cursor presentation', () {
        test('resolves cursor dynamic colors from render state colors', () {
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              cursor: const CursorTheme(color: DynamicColor.cellForeground()),
            ),
          );
          terminal.palette = [
            for (var i = 0; i < 256; i++)
              if (i == 1) const RgbColor(1, 2, 3) else const RgbColor(0, 0, 0),
          ];
          writeUtf8(terminal, '\x1b[31mA\x1b[1;1H');

          builder.sync(terminal, terminalDirty: true);

          expect(state.cursorColorArgb, 0xFF010203);
        });

        test('a cursor resolves the background of an erased cell', () {
          state.updateTheme(
            state.theme.copyWith(
              cursor: const CursorTheme(color: DynamicColor.cellBackground()),
            ),
          );
          writeUtf8(terminal, '\x1b[48;2;1;2;3m\x1b[2K\x1b[0m');
          builder.sync(terminal, terminalDirty: true);
          expect(state.cursorColorArgb, 0xff010203);
        });

        test(
          'keeps a cursor still in view when scrolled above the live edge',
          () {
            writeUtf8(terminal, 'History\r\nA\r\n\x1b[1;1H');
            terminal.scrollToTop();
            builder.sync(terminal, terminalDirty: true);
            expect(state.cursor.visible, isTrue);
            expect(state.cursor.viewportY, 1);
            expect(state.cursorGlyph, isNotNull);
          },
        );

        test('resolves block cursor glyph from cached frame state', () {
          writeUtf8(terminal, 'A\x1b[1;1H');
          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursor.viewportX, 0);
          expect(state.cursorGlyph, isNotNull);
        });

        test(
          'cursor refresh replaces ink and disposal clears borrowed state',
          () {
            const largeMetrics = CellMetrics(
              cellWidth: 1100,
              cellHeight: 1100,
              baseline: 850,
            );
            final largeAtlas = Atlas(
              AtlasConfig(
                fontSize: 800,
                fontWeight: FontWeight.normal,
                fontFamily: 'monospace',
                fontFamilyFallback: const [],
                metrics: largeMetrics,
                devicePixelRatio: 1,
              ),
            );
            final localTerminal = Terminal(cols: 2, rows: 1);
            final localSprites = SpriteBuffer();
            final localState =
                PaintState(
                    TerminalTheme.dark().copyWith(
                      fontFamily: 'monospace',
                      fontSize: 800,
                      fontFamilyFallback: const [],
                    ),
                    largeMetrics,
                  )
                  ..rows = 1
                  ..cols = 2;
            final localBuilder = FrameBuilder(
              largeAtlas,
              localSprites,
              localState,
            )..configure(1, 2);
            try {
              writeUtf8(localTerminal, 'A\x1b[H');
              localBuilder.sync(localTerminal, terminalDirty: true);
              final first = localState.cursorGlyph;
              expect(first, isA<DirectGlyph>());
              expect(largeAtlas.cacheSize, 0);
              localBuilder.refreshCursorGlyph();
              expect(localState.cursorGlyph, isA<DirectGlyph>());
              expect(localState.cursorGlyph, isNot(same(first)));
              localState.cursorFocused = false;
              localBuilder.refreshCursorGlyph();
              expect(localState.cursorGlyph, isNull);
              localState.cursorFocused = true;
              localBuilder.refreshCursorGlyph();
              expect(localState.cursorGlyph, isA<DirectGlyph>());
              writeUtf8(localTerminal, '\r\x1b[5mA\x1b[H');
              localBuilder.sync(localTerminal, terminalDirty: true);
              localState.blinkVisible = false;
              localBuilder.refreshCursorGlyph();
              expect(localState.cursorGlyph, isNull);
              localState.blinkVisible = true;
              localBuilder.refreshCursorGlyph();
              expect(localState.cursorGlyph, isA<DirectGlyph>());
              writeUtf8(localTerminal, '\x1b[6 q');
              localBuilder.sync(localTerminal, terminalDirty: true);
              expect(localState.cursorGlyph, isNull);
              localBuilder.dispose();
              expect(localState.cursorGlyph, isNull);
            } finally {
              localSprites.dispose();
              largeAtlas.dispose();
              localTerminal.dispose();
            }
          },
        );

        test(
          'refresh restores a custom cursor tint cleared by a painter',
          () async {
            state.updateTheme(
              state.theme.copyWith(
                cursor: const CursorTheme(
                  textColor: DynamicColor.fixed(_CallerTint()),
                ),
              ),
            );
            writeUtf8(terminal, 'A\x1b[H');
            builder.sync(terminal, terminalDirty: true);
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder);
            final paint = state.cursorGlyphPaint
              ..color = const Color(0xffffffff);
            canvas.drawRect(const Rect.fromLTWH(0, 0, 1, 1), paint);
            paint.colorFilter = null;
            builder.refreshCursorGlyph();
            canvas.drawRect(const Rect.fromLTWH(1, 0, 1, 1), paint);
            final picture = recorder.endRecording();
            addTearDown(picture.dispose);
            final image = await picture.toImage(2, 1);
            addTearDown(image.dispose);
            final pixels = (await image.toByteData())!;
            expect(pixels.getUint32(0), 0x00b5ffff);
            expect(pixels.getUint32(4), 0x00b5ffff);
          },
        );

        test('skips cursor glyph on empty cells', () {
          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursorGlyph, isNull);
        });

        test('skips cursor glyph when the terminal is unfocused', () {
          state.cursorFocused = false;
          writeUtf8(terminal, 'A\x1b[1;1H');

          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursorGlyph, isNull);
        });

        test('skips cursor glyph for non-block cursors', () {
          state.updateTheme(
            TerminalTheme.dark().copyWith(
              cursor: const CursorTheme(shape: CursorStyle.underline),
            ),
          );
          writeUtf8(terminal, 'A\x1b[1;1H');

          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursor.visualStyle, CursorStyle.underline);
          expect(state.cursorGlyph, isNull);
        });

        test('skips cursor glyph on invisible text', () {
          writeUtf8(terminal, '\x1b[8mA\x1b[1;1H');

          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursorGlyph, isNull);
        });

        test('skips cursor glyph on blink-hidden text', () {
          state.blinkVisible = false;
          writeUtf8(terminal, '\x1b[5mA\x1b[1;1H');

          builder.sync(terminal, terminalDirty: true);

          expect(state.cursor.visible, isTrue);
          expect(state.cursorGlyph, isNull);
        });
      });

      group('IME composition', () {
        test('shifted preedit clears the overlapping wide glyph', () async {
          writeUtf8(terminal, '\x1b[48;2;1;2;3m界\x1b[48;2;4;5;6m界');
          builder.sync(terminal, terminalDirty: true, preeditText: 'abcde');

          expect(await backgroundPixel(1, 0), 0x010203ff);
          expect(await backgroundPixel(2, 0), 0);
        });

        test('lets a symbol borrow after a preedit replacement', () {
          writeUtf8(terminal, '\u{E5FF}\u{E5FF} \x1b[1;1H');

          builder.sync(terminal, terminalDirty: true, preeditText: 'a');

          expect(sprites.wide.count, 1);
        });

        test('shows IME composition when the application hides its cursor', () {
          writeUtf8(terminal, '\x1b[?25l');
          builder.sync(terminal, terminalDirty: true, preeditText: 'A');
          expect(state.cursor.visible, isFalse);
          expect(state.preeditActive, isTrue);
          expect(sprites.regular.count, 1);
        });

        test('replaces only the active preedit cell range', () {
          writeUtf8(terminal, 'abcdef\x1b[1;3H');

          builder.sync(terminal, terminalDirty: true, preeditText: '日');

          expect(xPositions(sprites.regular), [0.0, 8.0, 32.0, 40.0]);
          expect(xPositions(sprites.wide), [16.0]);
        });

        test('treats Unicode preedit text as grapheme clusters', () {
          const preeditClusterCases = [
            (
              description: 'ZWJ emoji preedit text as one cluster',
              text: '👩‍💻',
              regularPositions: [0.0, 8.0, 32.0, 40.0],
              emojiPositions: [16.0],
            ),
            (
              description: 'skin tone emoji preedit text as one cluster',
              text: '👍🏽',
              regularPositions: [0.0, 8.0, 32.0, 40.0],
              emojiPositions: [16.0],
            ),
            (
              description: 'combining preedit text as one narrow cluster',
              text: 'é',
              regularPositions: [0.0, 8.0, 16.0, 24.0, 32.0, 40.0],
              emojiPositions: <double>[],
            ),
            (
              description: 'variation selector preedit text as one cluster',
              text: '❤️',
              regularPositions: [0.0, 8.0, 32.0, 40.0],
              emojiPositions: [16.0],
            ),
          ];

          for (final clusterCase in preeditClusterCases) {
            final frame = createFrame(cols: 8, rows: 2);
            writeUtf8(frame.terminal, 'abcdef\x1b[1;3H');

            frame.builder.sync(
              frame.terminal,
              terminalDirty: true,
              preeditText: clusterCase.text,
            );

            expect(
              xPositions(frame.sprites.regular),
              clusterCase.regularPositions,
              reason: clusterCase.description,
            );
            expect(
              xPositions(frame.sprites.emoji),
              clusterCase.emojiPositions,
              reason: clusterCase.description,
            );
          }
        });

        test('emits a continuous preedit underline', () {
          writeUtf8(terminal, 'abcdef\x1b[1;3H');

          builder.sync(terminal, terminalDirty: true, preeditText: '日');

          expect(sprites.underline.count, 0);
          expect(sprites.decoration.count, 1);
        });

        test('shifts wide preedit left at the row edge', () {
          writeUtf8(terminal, 'abcdefgh\x1b[1;8H');

          builder.sync(terminal, terminalDirty: true, preeditText: '日');

          expect(xPositions(sprites.wide), [48.0]);
          expect(sprites.decoration.count, 1);
        });

        test('keeps visible tail when preedit is wider than the row', () {
          final frame = createFrame(cols: 6, rows: 1);
          writeUtf8(frame.terminal, 'ab\x1b[1;3H');

          frame.builder.sync(
            frame.terminal,
            terminalDirty: true,
            preeditText: '一二三四五',
          );

          expect(xPositions(frame.sprites.wide), [0.0, 16.0, 32.0]);
          expect(
            wideGlyphs(frame.atlas, frame.sprites.wide, [
              '一',
              '二',
              '三',
              '四',
              '五',
            ]),
            ['三', '四', '五'],
          );
        });

        test('preserves cells after a partial wide preedit slot', () {
          final frame = createFrame(cols: 7, rows: 1);
          writeUtf8(frame.terminal, 'abcdefg\x1b[1;1H');

          frame.builder.sync(
            frame.terminal,
            terminalDirty: true,
            preeditText: '一二三四',
          );

          expect(xPositions(frame.sprites.regular), [48.0]);
          expect(xPositions(frame.sprites.wide), [0.0, 16.0, 32.0]);
        });

        test('suppresses wide cell that overlaps preedit range', () {
          final frame = createFrame(cols: 5, rows: 1);
          writeUtf8(frame.terminal, 'ab日x\x1b[1;5H');

          frame.builder.sync(
            frame.terminal,
            terminalDirty: true,
            preeditText: '你',
          );

          expect(xPositions(frame.sprites.wide), [24.0]);
        });

        test('clears preedit when text becomes empty', () {
          writeUtf8(terminal, 'abcdef\x1b[1;3H');
          builder.sync(terminal, terminalDirty: true, preeditText: '日');

          builder.sync(terminal, terminalDirty: false);

          expect(state.preeditActive, isFalse);
          expect(xPositions(sprites.regular), [
            0.0,
            8.0,
            16.0,
            24.0,
            32.0,
            40.0,
          ]);
        });

        test('moves unchanged preedit text with the cursor', () {
          writeUtf8(terminal, 'A\r\nB\x1b[1;1H');
          builder.sync(terminal, terminalDirty: true, preeditText: '日');
          writeUtf8(terminal, '\x1b[2;1H');

          builder.sync(terminal, terminalDirty: true, preeditText: '日');

          expect(xPositions(sprites.regular), [0.0]);
          expect(yPositions(sprites.regular), [0.0]);
          expect(xPositions(sprites.wide), [0.0]);
          expect(yPositions(sprites.wide), [16.0]);
        });

        test('ignores zero-width preedit text', () {
          writeUtf8(terminal, 'abcdef\x1b[1;3H');

          builder.sync(terminal, terminalDirty: true, preeditText: '\u200B');

          expect(state.preeditActive, isFalse);
        });
      });

      group('row invalidation', () {
        test('blink changes retain rows without blinking cells', () {
          writeUtf8(terminal, '\x1b[5m=>\x1b[0m\r\n!=');
          builder.sync(terminal, terminalDirty: true);
          final retainedRun = sprites.shaped.rows[1].single;
          state.blinkVisible = false;
          builder.markBlinkRowsDirty();

          builder.sync(terminal, terminalDirty: false);

          expect(sprites.shaped.rows[1].single, same(retainedRun));
        });

        test('blink changes hide and show blinking rows', () {
          writeUtf8(terminal, '\x1b[5mA\x1b[0m\r\nB');
          builder.sync(terminal, terminalDirty: true);

          state.blinkVisible = false;
          builder.markBlinkRowsDirty();
          builder.sync(terminal, terminalDirty: false);
          expect(sprites.regular.count, 1);

          state.blinkVisible = true;
          builder.markBlinkRowsDirty();
          builder.sync(terminal, terminalDirty: false);

          expect(sprites.regular.count, 2);
        });

        test('search changes retain rows outside matches', () {
          writeUtf8(terminal, '=>\r\n!=');
          builder.sync(terminal, terminalDirty: true);
          final retainedRun = sprites.shaped.rows[1].single;
          final match = Selection.fromRefs(
            start: GridRef.at(terminal, const Position(row: 0, col: 0)),
            end: GridRef.at(terminal, const Position(row: 0, col: 1)),
          );

          builder.sync(terminal, terminalDirty: false, searchMatches: [match]);

          expect(sprites.shaped.rows[1].single, same(retainedRun));
        });
      });
    });
  });
}

final class const _CallerTint() extends Color {
  this : super(0xff00b5ff);

  @override
  Type get runtimeType => throw StateError('unexpected type query');
}
