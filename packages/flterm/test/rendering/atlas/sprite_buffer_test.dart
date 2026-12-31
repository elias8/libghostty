import 'dart:typed_data';
import 'dart:ui';

import 'package:flterm/src/rendering/atlas/atlas.dart';
import 'package:flterm/src/rendering/atlas/shaped_paragraph_cache.dart';
import 'package:flterm/src/rendering/atlas/sprite_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AtlasEntry entry({
    double srcLeft = 0,
    double srcTop = 0,
    double srcRight = 8,
    double srcBottom = 16,
  }) => AtlasEntry(
    srcLeft: srcLeft,
    srcTop: srcTop,
    srcRight: srcRight,
    srcBottom: srcBottom,
    bearingY: 0,
    lane: .text,
  );

  ShapedRun shapedRun(
    String text, {
    Offset offset = Offset.zero,
    Rect clip = Rect.largest,
  }) {
    final paragraph =
        (ParagraphBuilder(
            ParagraphStyle(textDirection: TextDirection.ltr),
          )..addText(text)).build()
          ..layout(const ParagraphConstraints(width: double.infinity));
    return ShapedRun(paragraph: paragraph, offset: offset, clip: clip);
  }

  group('AtlasSprites', () {
    test('count and hasSprites are zero before any emit', () {
      final sprites = AtlasSprites()..configure(4, 4);
      sprites.seal();
      expect(sprites.count, 0);
      expect(sprites.hasSprites, isFalse);
      expect(sprites.sealedTransforms.length, 0);
    });

    test('empty seals allow the first sprite in a lower row', () {
      final sprites = AtlasSprites()..configure(3, 2);
      sprites.seal();
      sprites.seal();

      sprites.beginRow(2);
      sprites.add(7, 8, entry(), 0.5, 0xFFAABBCC);
      sprites.endRow();
      sprites.seal();

      expect(sprites.count, 1);
      expect(sprites.sealedTransforms, [0.5, 0.0, 7.0, 8.0]);
      expect(sprites.sealedRects, [0.0, 0.0, 8.0, 16.0]);
      expect(sprites.sealedColors, [0xFFAABBCC.toSigned(32)]);
    });

    test('sparse edits preserve row order through growth and compaction', () {
      final sprites = AtlasSprites()..configure(24, 96);
      addTearDown(sprites.dispose);
      final glyph = entry();
      final lengths = List.filled(24, 0);
      void write(int row, int length) {
        lengths[row] = length;
        sprites.beginRow(row);
        for (var x = 0; x < length; x++) {
          sprites.add(x.toDouble(), row.toDouble(), glyph, 1, row * 100 + x);
        }
        sprites.endRow();
      }

      void verify() {
        sprites.seal();
        expect(sprites.sealedColors, [
          for (var row = 0; row < lengths.length; row++)
            for (var x = 0; x < lengths[row]; x++) row * 100 + x,
        ]);
        expect(sprites.sealedTransforms, [
          for (var row = 0; row < lengths.length; row++)
            for (var x = 0; x < lengths[row]; x++) ...[
              1.0,
              0.0,
              x.toDouble(),
              row.toDouble(),
            ],
        ]);
      }

      write(2, 1);
      write(18, 3);
      verify();
      write(2, 77); // Growing this row must preserve the later one.
      verify();
      write(2, 0);
      verify();
      write(0, 2); // The sparse frame persists with row 18 untouched.
      verify();
      write(23, 96);
      verify();
    });

    test('populated channel can empty and repopulate after sealing', () {
      final sprites = AtlasSprites()..configure(2, 3);
      sprites.beginRow(1);
      sprites.add(1, 2, entry(), 1.0, 0xFF111111);
      sprites.endRow();
      sprites.seal();

      sprites.beginRow(1);
      sprites.endRow();
      sprites.seal();
      expect(sprites.count, 0);
      expect(sprites.sealedTransforms, isEmpty);

      sprites.beginRow(0);
      sprites.add(9, 10, entry(), 0.25, 0xFFABCDEF);
      sprites.endRow();
      sprites.seal();

      expect(sprites.count, 1);
      expect(sprites.sealedTransforms, [0.25, 0.0, 9.0, 10.0]);
      expect(sprites.sealedColors, [0xFFABCDEF.toSigned(32)]);
    });

    test('seal packs active slots across rows', () {
      final sprites = AtlasSprites()..configure(4, 3);
      sprites.beginRow(1);
      sprites.add(
        100.0,
        200.0,
        entry(srcLeft: 10, srcTop: 20, srcRight: 18, srcBottom: 36),
        0.5,
        0xFFAABBCC,
      );
      sprites.endRow();
      sprites.seal();

      expect(sprites.count, 1);
      expect(sprites.sealedTransforms, [0.5, 0.0, 100.0, 200.0]);
      expect(sprites.sealedRects, [10.0, 20.0, 18.0, 36.0]);
      expect(sprites.sealedColors, [0xFFAABBCC.toSigned(32)]);
    });

    test('shrinking a row drops dropped sprites from the packed output', () {
      final sprites = AtlasSprites()..configure(2, 4);
      sprites.beginRow(0);
      sprites.add(10, 0, entry(), 1.0, 0x11111111);
      sprites.add(20, 0, entry(), 1.0, 0x22222222);
      sprites.add(30, 0, entry(), 1.0, 0x33333333);
      sprites.endRow();
      sprites.seal();
      expect(sprites.count, 3);

      sprites.beginRow(0);
      sprites.add(40, 0, entry(), 1.0, 0x44444444);
      sprites.endRow();
      sprites.seal();

      expect(sprites.count, 1);
      expect(sprites.sealedTransforms.length, 4);
      expect(sprites.sealedTransforms[2], 40.0);
    });

    test('configure resets active slot count when reusing the buffer', () {
      final sprites = AtlasSprites()..configure(4, 6);
      sprites.beginRow(3);
      sprites.add(1, 2, entry(), 1.0);
      sprites.endRow();
      sprites.seal();
      expect(sprites.count, 1);

      sprites.configure(2, 3);
      sprites.seal();
      expect(sprites.count, 0);
      expect(sprites.sealedTransforms.length, 0);
    });

    test('dispose releases buffers and resets counters', () {
      final sprites = AtlasSprites()..configure(4, 6);
      sprites.beginRow(0);
      sprites.add(1, 2, entry(), 1.0);
      sprites.endRow();
      sprites.seal();

      sprites.dispose();

      expect(sprites.count, 0);
      expect(sprites.hasSprites, isFalse);
      expect(sprites.sealedTransforms.length, 0);
    });

    test('repeat seal with no dirty rows keeps packed contents stable', () {
      final sprites = AtlasSprites()..configure(3, 4);
      sprites.beginRow(1);
      sprites.add(7, 8, entry(), 1.0, 0xFFAABBCC);
      sprites.endRow();
      sprites.seal();

      sprites.seal();
      sprites.seal();

      expect(sprites.count, 1);
      expect(sprites.sealedTransforms[2], 7.0);
      expect(sprites.sealedTransforms[3], 8.0);
      expect(sprites.sealedColors[0], 0xFFAABBCC.toSigned(32));
    });

    test('incremental seal preserves clean row prefix', () {
      final sprites = AtlasSprites()..configure(3, 4);
      sprites.beginRow(0);
      sprites.add(1, 2, entry(), 1.0, 0xFF111111);
      sprites.endRow();
      sprites.beginRow(2);
      sprites.add(3, 4, entry(), 1.0, 0xFF333333);
      sprites.endRow();
      sprites.seal();
      expect(sprites.count, 2);

      sprites.beginRow(2);
      sprites.add(9, 9, entry(), 1.0, 0xFF999999);
      sprites.endRow();
      sprites.seal();

      expect(sprites.count, 2);
      expect(sprites.sealedColors[0], 0xFF111111.toSigned(32));
      expect(sprites.sealedTransforms[2], 1.0);
      expect(sprites.sealedColors[1], 0xFF999999.toSigned(32));
      expect(sprites.sealedTransforms[4 + 2], 9.0);
    });

    test('a row edited on a full grid survives a return to sparse rows', () {
      final sprites = AtlasSprites()..configure(2, 1);
      addTearDown(sprites.dispose);

      void edit(int row, int? color) {
        sprites.beginRow(row);
        if (color != null) {
          sprites.add(color.toDouble(), 0, entry(), 1, color);
        }
        sprites.endRow();
        sprites.seal();
      }

      edit(0, 1);
      edit(1, 2);
      edit(0, 3);
      expect(sprites.sealedColors, [3, 2]);
      edit(1, null);
      expect(sprites.sealedColors, [3]);
      expect(sprites.sealedTransforms[2], 3);
    });

    test('keeps packed views across updates with a stable sprite count', () {
      final sprites = AtlasSprites()..configure(4, 4);
      for (var row = 0; row < 4; row++) {
        sprites.beginRow(row);
        sprites.add(10.0 * row, 1, entry(), 1.0, row);
        sprites.endRow();
      }
      sprites.seal();
      final transforms = sprites.sealedTransforms;
      final colors = sprites.sealedColors;

      sprites.beginRow(0);
      sprites.add(40, 1, entry(), 1.0, 4);
      sprites.endRow();
      sprites.beginRow(2);
      sprites.endRow();
      sprites.beginRow(3);
      sprites.add(30, 1, entry(), 1.0, 3);
      sprites.add(50, 1, entry(), 1.0, 5);
      sprites.endRow();
      sprites.seal();

      expect(sprites.sealedTransforms, same(transforms));
      expect(sprites.sealedColors, same(colors));
      expect(colors, [4, 1, 3, 5]);
      expect(
        [for (var i = 2; i < transforms.length; i += 4) transforms[i]],
        [40, 10, 30, 50],
      );
    });
  });

  group('RectSprites', () {
    test('count and hasSprites are zero before any emit', () {
      final sprites = RectSprites()..configure(2, 3);
      expect(sprites.count, 0);
      expect(sprites.hasSprites, isFalse);
    });

    test('add and endRow update the active count', () {
      final sprites = RectSprites()..configure(2, 3);
      sprites.beginRow(0);
      sprites.add(0, 0, 1, 1, 0xFFAA0000);
      sprites.endRow();
      sprites.beginRow(1);
      sprites.add(2, 2, 3, 3, 0xFF00BB00);
      sprites.add(4, 4, 5, 5, 0xFF0000CC);
      sprites.endRow();
      expect(sprites.count, 3);
    });

    test('shrinking a row decreases the active count', () {
      final sprites = RectSprites()..configure(1, 4);
      sprites.beginRow(0);
      sprites.add(10, 10, 20, 20, 0xFFFF0000);
      sprites.add(30, 30, 40, 40, 0xFF00FF00);
      sprites.endRow();
      expect(sprites.count, 2);

      sprites.beginRow(0);
      sprites.add(50, 50, 60, 60, 0xFF0000FF);
      sprites.endRow();
      expect(sprites.count, 1);
    });

    test('dispose releases buffers', () {
      final sprites = RectSprites()..configure(2, 3);
      sprites.beginRow(0);
      sprites.add(1, 2, 3, 4, 0xFFAA0000);
      sprites.endRow();

      sprites.dispose();

      expect(sprites.count, 0);
      expect(sprites.hasSprites, isFalse);
    });

    group('paint', () {
      const red = 0xfffc0000;
      const green = 0xff00fc00;
      void writeRow(
        SpriteBuffer buffer,
        int row,
        List<(double, double, double, double, int)> rects,
      ) {
        buffer.beginRow(row);
        for (final rect in rects) {
          buffer.background.add(rect.$1, rect.$2, rect.$3, rect.$4, rect.$5);
        }
        buffer.endRow();
      }

      Future<Uint8List> pixels(void Function(Canvas) paint) async {
        final recorder = PictureRecorder();
        paint(Canvas(recorder));
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(32, 32);
          try {
            return (await image.toByteData())!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        } finally {
          picture.dispose();
        }
      }

      Future<Uint8List> background(SpriteBuffer buffer) =>
          pixels((canvas) => buffer.background.paint(canvas, Paint()));

      test(
        'tints, touching edges and thin decorations match solid fills',
        () async {
          final buffer = SpriteBuffer()..configure(1, 8);
          addTearDown(buffer.dispose);
          const rects = [
            (0.0, 0.0, 7.75, 12.0, red),
            (7.75, 0.0, 18.0, 12.0, green),
            (0.0, 4.0, 18.0, 5.0, 0x770000ff),
            (2.0, 12.0, 11.0, 15.0, 0x8000ffff),
          ];
          writeRow(buffer, 0, rects);
          buffer.seal();
          for (final scale in [1.0, 1.25, 1.5, 2.0]) {
            final actual = await pixels((canvas) {
              canvas.scale(scale);
              buffer.background.paint(canvas, Paint());
            });
            final expected = await pixels((canvas) {
              canvas.scale(scale);
              for (final (left, top, right, bottom, argb) in rects) {
                canvas.drawRect(
                  Rect.fromLTRB(left, top, right, bottom),
                  Paint()
                    ..isAntiAlias = false
                    ..color = Color(argb),
                );
              }
            });
            expect(actual, orderedEquals(expected), reason: 'scale $scale');
          }
        },
      );

      test(
        'equal-total shifts keep draw order equivalent to fresh construction',
        () async {
          final updated = SpriteBuffer()..configure(4, 4);
          final fresh = SpriteBuffer()..configure(4, 4);
          addTearDown(updated.dispose);
          addTearDown(fresh.dispose);
          const redRect = (0.0, 0.0, 8.0, 8.0, red);
          const greenRect = (4.0, 4.0, 12.0, 12.0, green);
          writeRow(updated, 0, [redRect]);
          writeRow(updated, 2, [greenRect, redRect]);
          updated.seal();
          final old = await background(updated);
          writeRow(updated, 2, [greenRect]);
          writeRow(updated, 0, [redRect, redRect]);
          updated.seal();
          writeRow(fresh, 0, [redRect, redRect]);
          writeRow(fresh, 2, [greenRect]);
          fresh.seal();
          final current = await background(updated);
          expect(current, orderedEquals(await background(fresh)));
          expect(current, isNot(orderedEquals(old)));
        },
      );

      test('the last tint survives a large batch, clear and reuse', () async {
        const count = 16385;
        final buffer = SpriteBuffer()..configure(1, count);
        addTearDown(buffer.dispose);
        void fill(int last) {
          buffer.beginRow(0);
          for (var i = 0; i < count - 1; i++) {
            buffer.background.add(0, 0, 1, 1, red);
          }
          buffer.background.add(1, 0, 2, 1, last);
          buffer.endRow();
          buffer.seal();
        }

        fill(red);
        final before = await background(buffer);
        final held = PictureRecorder();
        buffer.background.paint(Canvas(held), Paint());
        final picture = held.endRecording();
        addTearDown(picture.dispose);

        fill(green);
        final after = await background(buffer);
        expect(after, isNot(orderedEquals(before)));
        writeRow(buffer, 0, []);
        buffer.seal();
        expect(await background(buffer), everyElement(0));
        buffer.dispose();
        // An already recorded frame must retain its tint and texture.
        expect(
          await pixels((canvas) => canvas.drawPicture(picture)),
          orderedEquals(before),
        );
        buffer.configure(1, count);
        fill(green);
        expect(await background(buffer), orderedEquals(after));
      });
    });
  });

  group('SpriteBuffer', () {
    group('row painting and sampling', () {
      test('a dense grid can narrow and widen in the same storage', () {
        final sprites = SpriteBuffer();
        addTearDown(sprites.dispose);
        final glyph = entry();
        const rows = 5;
        ByteBuffer draw(int cols) {
          sprites.configure(rows, cols);
          for (var y = 0; y < rows; y++) {
            sprites.beginRow(y);
            for (var x = 0; x < cols; x++) {
              sprites.regular.add(
                x.toDouble(),
                y.toDouble(),
                glyph,
                1,
                y * cols + x,
              );
            }
            sprites.endRow();
          }
          sprites.seal();
          final colors = sprites.regular.sealedColors;
          expect(colors, List.generate(rows * cols, (i) => i));
          return colors.buffer;
        }

        final storage = draw(80);
        expect(draw(76), storage);
        expect(draw(80), storage);
      });

      test(
        'shaped text survives sparse edits and releases cached pictures',
        () async {
          const rows = 24;
          final buffer = SpriteBuffer()..configure(rows, 16);
          addTearDown(buffer.dispose);

          void writeRow(int y, int count) {
            buffer.beginRow(y);
            for (var x = 0; x < count; x++) {
              final offset = Offset(x * 30.0, y * 18.0);
              buffer.shaped.add(
                shapedRun(
                  '=>',
                  offset: offset,
                  clip: offset & const Size(24, 18),
                ),
              );
            }
            buffer.endRow();
          }

          final pictures = <Picture>[];
          Future<Uint8List> pixels({required bool reference}) async {
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder)..scale(1.25);
            if (reference) {
              for (final row in buffer.shaped.rows) {
                for (final run in row) {
                  canvas.save();
                  canvas.clipRect(run.clip, doAntiAlias: false);
                  canvas.drawParagraph(run.paragraph, run.offset);
                  canvas.restore();
                }
              }
            } else {
              final previous = Picture.onCreate;
              Picture.onCreate = (picture) {
                previous?.call(picture);
                pictures.add(picture);
              };
              try {
                buffer.paintText(canvas, null, 1);
              } finally {
                Picture.onCreate = previous;
              }
            }
            final picture = recorder.endRecording();
            final image = await picture.toImage(150, 540);
            picture.dispose();
            final bytes = await image.toByteData();
            image.dispose();
            return Uint8List.sublistView(bytes!);
          }

          for (var y = 0; y < rows; y++) {
            writeRow(y, 4);
          }
          buffer.seal();
          await pixels(reference: false);
          for (final y in [0, 9, rows - 1]) {
            writeRow(y, 0);
            buffer.seal();
            expect(
              await pixels(reference: false),
              await pixels(reference: true),
            );
          }
          expect(pictures, isNotEmpty);
          buffer.configure(2, 8);
          expect(pictures.every((picture) => picture.debugDisposed), isTrue);
        },
      );

      test(
        'partial edits match a fresh atlas draw after row and texture changes',
        () async {
          const cols = 128;
          const rows = 35;
          final sprites = SpriteBuffer()..configure(rows, cols);
          addTearDown(sprites.dispose);
          final glyph = entry(srcRight: 1, srcBottom: 1);
          Future<Image> texture(int argb) async {
            final recorder = PictureRecorder();
            Canvas(recorder).drawColor(Color(argb), BlendMode.src);
            final picture = recorder.endRecording();
            final image = await picture.toImage(1, 1);
            picture.dispose();
            addTearDown(image.dispose);
            return image;
          }

          void writeRow(int y, int length, int color) {
            sprites.beginRow(y);
            for (var x = 0; x < length; x++) {
              sprites.regular.add(x.toDouble(), y.toDouble(), glyph, 1, color);
            }
            sprites.endRow();
          }

          final pictures = <Picture>[];
          Future<ByteData> pixels(
            Image atlas, {
            required bool reference,
          }) async {
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder);
            if (reference) {
              final regular = sprites.regular;
              canvas.drawRawAtlas(
                atlas,
                regular.sealedTransforms,
                regular.sealedRects,
                regular.sealedColors,
                BlendMode.modulate,
                null,
                Paint(),
              );
            } else {
              final onCreate = Picture.onCreate;
              Picture.onCreate = (picture) {
                onCreate?.call(picture);
                pictures.add(picture);
              };
              try {
                sprites.paintText(canvas, atlas, 1);
              } finally {
                Picture.onCreate = onCreate;
              }
            }
            final picture = recorder.endRecording();
            final image = await picture.toImage(cols, rows);
            picture.dispose();
            final bytes = await image.toByteData();
            image.dispose();
            return bytes!;
          }

          Future<void> verify(Image atlas) async {
            sprites.seal();
            final expected = await pixels(atlas, reference: true);
            final actual = await pixels(atlas, reference: false);
            expect(
              Uint8List.sublistView(actual),
              orderedEquals(Uint8List.sublistView(expected)),
            );
          }

          final white = await texture(0xffffffff);
          for (var y = 0; y < rows; y++) {
            writeRow(y, cols, 0xff00ffff);
          }
          await verify(white);
          await verify(white);
          final warm = pictures.toList();
          expect(warm, isNotEmpty);
          writeRow(0, 2, 0xffff0000);
          writeRow(rows - 1, cols, 0xff0000ff);
          await verify(white);
          writeRow(0, cols, 0xff00ff00);
          await verify(white);
          expect(warm.any((picture) => !picture.debugDisposed), isTrue);
          await verify(white);
          final original = pictures.toList();
          await verify(await texture(0x80ffffff));
          expect(original.every((picture) => picture.debugDisposed), isTrue);
          sprites.dispose();
          expect(pictures.every((picture) => picture.debugDisposed), isTrue);
        },
      );

      test(
        'clean wide rows survive moves in both directions as text changes',
        () {
          final sprites = SpriteBuffer()..configure(2, 12);
          addTearDown(sprites.dispose);
          sprites.beginRow(1);
          for (var i = 0; i < 8; i++) {
            sprites.wide.add(8.0 * i, 16, entry(srcRight: 16), 1, i);
          }
          sprites.endRow();
          for (final n in [4, 2, 3, 0, 12, 1]) {
            sprites.beginRow(0);
            for (var i = 0; i < n; i++) {
              sprites.regular.add(8.0 * i, 0, entry(), 1, 42);
            }
            sprites.endRow();
            sprites.seal();
            expect(sprites.regular.count, n);
            expect(sprites.wide.sealedColors, List.generate(8, (i) => i));
            expect(sprites.wide.sealedTransforms, [
              for (var i = 0; i < 8; i++) ...[1.0, 0.0, 8.0 * i, 16.0],
            ]);
          }
        },
      );

      for (final scale in [1.0, 0.5375, 1.25, 2.0]) {
        test('preserves tinted atlas pixels at scale $scale', () async {
          final recorder = PictureRecorder();
          final brush = Paint()..color = const Color(0xFFFFFFFF);
          Canvas(recorder)
            ..drawCircle(const Offset(4.25, 8.75), 3.5, brush)
            ..drawRect(const Rect.fromLTWH(11, 1, 3.5, 14), brush);
          final picture = recorder.endRecording();
          final texture = await picture.toImage(18, 18);
          picture.dispose();
          addTearDown(texture.dispose);
          final sprites = SpriteBuffer()..configure(10, 12);
          addTearDown(sprites.dispose);
          for (var y = 0; y < 10; y++) {
            sprites.beginRow(y);
            for (var x = 0; x < 12; x++) {
              final u = x.isEven ? 0.0 : 9.0;
              (x.isEven ? sprites.regular : sprites.wide).add(
                x * 6.4,
                y * 12.8,
                entry(srcLeft: u, srcRight: u + 8),
                0.8,
                y.isEven ? 0xFFFF8899 : 0x809FCAFF,
              );
            }
            sprites.endRow();
          }
          sprites.seal();

          Future<Uint8List> capture({required bool reference}) async {
            final recorder = PictureRecorder();
            final canvas = Canvas(recorder)..scale(scale);
            if (reference) {
              for (final channel in [sprites.regular, sprites.wide]) {
                canvas.drawRawAtlas(
                  texture,
                  channel.sealedTransforms,
                  channel.sealedRects,
                  channel.sealedColors,
                  BlendMode.modulate,
                  null,
                  Paint(),
                );
              }
            } else {
              sprites.paintText(canvas, texture, 0.8);
            }
            final picture = recorder.endRecording();
            final image = await picture.toImage(160, 256);
            picture.dispose();
            final data = await image.toByteData();
            image.dispose();
            return data!.buffer.asUint8List();
          }

          final a = await capture(reference: true);
          final b = await capture(reference: false);
          expect(b, orderedEquals(a));
        });
      }
    });

    test('resizing and disposing clear populated sprite channels', () {
      final buffer = SpriteBuffer()..configure(4, 4);
      addTearDown(buffer.dispose);
      final atlasChannels = [
        buffer.regular,
        buffer.wide,
        buffer.sprite,
        buffer.emoji,
        buffer.underline,
      ];
      final rectChannels = [buffer.background, buffer.decoration];

      void expectCounts(int count) {
        expect([
          for (final channel in atlasChannels) channel.count,
          for (final channel in rectChannels) channel.count,
          buffer.shaped.count,
        ], everyElement(count));
      }

      void populate() {
        buffer.beginRow(1);
        for (final channel in atlasChannels) {
          channel.add(0, 0, entry(), 1, 0xFFAABBCC);
        }
        for (final channel in rectChannels) {
          channel.add(0, 0, 1, 2, 0xFFAABBCC);
        }
        buffer.shaped.add(shapedRun('=>'));
        buffer.endRow();
        buffer.seal();
        expectCounts(1);
      }

      expectCounts(0);
      populate();
      buffer.configure(2, 2);
      expectCounts(0);
      populate();
      buffer.dispose();
      expectCounts(0);
    });

    test('resize rebuilds atlas and rectangle outputs for the new grid', () {
      final buffer = SpriteBuffer()..configure(30, 30);
      addTearDown(buffer.dispose);
      buffer.beginRow(29);
      buffer.regular.add(1, 2, entry(), 1.0, 0xFF111111);
      buffer.background.add(1, 2, 3, 4, 0xFF222222);
      buffer.decoration.add(5, 6, 7, 8, 0xFF333333);
      buffer.endRow();
      buffer.seal();

      buffer.configure(2, 2);
      buffer.beginRow(1);
      buffer.regular.add(9, 10, entry(), 0.5, 0xFFABCDEF);
      buffer.background.add(11, 12, 13, 14, 0xFF123456);
      buffer.decoration.add(15, 16, 17, 18, 0xFF654321);
      buffer.endRow();
      buffer.seal();

      expect(buffer.regular.count, 1);
      expect(buffer.regular.sealedTransforms, [0.5, 0.0, 9.0, 10.0]);
      expect(buffer.regular.sealedColors, [0xFFABCDEF.toSigned(32)]);
      expect(buffer.background.count, 1);
      expect(buffer.decoration.count, 1);
    });

    test(
      'partial rebuild replaces only the edited row’s sprites and shaped runs',
      () {
        final buffer = SpriteBuffer()..configure(3, 4);
        addTearDown(buffer.dispose);
        final row0 = shapedRun('=>');
        final row2 = shapedRun('!=');
        buffer.beginRow(0);
        buffer.regular.add(1, 2, entry(), 0.5, 0xFF112233);
        buffer.shaped.add(row0);
        buffer.endRow();
        buffer.beginRow(2);
        buffer.regular.add(3, 4, entry(), 0.5, 0xFF445566);
        buffer.shaped.add(row2);
        buffer.endRow();
        buffer.seal();

        final replacement = shapedRun('==');
        buffer.beginRow(2);
        buffer.regular.add(9, 9, entry(), 0.5, 0xFF778899);
        buffer.shaped.add(replacement);
        buffer.endRow();
        buffer.seal();

        expect(buffer.shaped.count, 2);
        expect(buffer.regular.count, 2);
        expect(buffer.regular.sealedTransforms, [
          0.5,
          0.0,
          1.0,
          2.0,
          0.5,
          0.0,
          9.0,
          9.0,
        ]);
        expect(buffer.regular.sealedColors, [
          0xFF112233.toSigned(32),
          0xFF778899.toSigned(32),
        ]);
        expect(buffer.shaped.rows[0].single, same(row0));
        expect(buffer.shaped.rows[2].single, same(replacement));
      },
    );

    test('only rows with shaped text need their own run list', () {
      final buffer = SpriteBuffer()..configure(3, 8);
      addTearDown(buffer.dispose);
      final rows = buffer.shaped.rows;
      expect(rows.toSet(), hasLength(1));

      buffer.beginRow(1);
      buffer.shaped.add(shapedRun('=>'));
      buffer.endRow();
      expect(rows[1], hasLength(1));
      expect(rows[0], same(rows[2]));
      expect(rows[0], isEmpty);
    });

    test('configure and dispose clear shaped runs', () {
      final buffer = SpriteBuffer()..configure(2, 4);
      final first = shapedRun('=>');
      buffer.beginRow(1);
      buffer.shaped.add(first);
      buffer.endRow();
      expect(buffer.shaped.count, 1);

      buffer.configure(1, 4);
      expect(buffer.shaped.count, 0);
      expect(buffer.shaped.rows.length, 1);

      buffer.beginRow(0);
      buffer.shaped.add(shapedRun('!='));
      buffer.endRow();
      expect(buffer.shaped.count, 1);

      buffer.dispose();
      expect(buffer.shaped.count, 0);
      expect(buffer.shaped.rows, isEmpty);
    });
  });
}
