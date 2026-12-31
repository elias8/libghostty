import 'dart:ui';

import 'package:flterm/src/foundation.dart';
import 'package:flterm/src/rendering/atlas/atlas_config.dart';
import 'package:flterm/src/rendering/atlas/shaped_paragraph_cache.dart';
import 'package:flterm/src/rendering/atlas/sprite_buffer.dart';
import 'package:flterm/src/rendering/atlas_pool.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_test/flutter_test.dart';

import 'helpers/font_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadBundledFonts);
  group('AtlasPool', () {
    AtlasConfig key({double fontSize = 14}) {
      return AtlasConfig(
        fontSize: fontSize,
        fontWeight: FontWeight.normal,
        fontFamily: 'JetBrains Mono',
        fontFamilyFallback: const [],
        metrics: const CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12),
        devicePixelRatio: 1.0,
      );
    }

    ShapedRun paragraph(AtlasLease atlas, {int foreground = 0xFFFFFFFF}) =>
        atlas.atlas.paragraphs.acquire(
          '===',
          foreground: foreground,
          bold: false,
          italic: false,
          x: 0,
          baselineY: 0,
          clip: Rect.largest,
        );

    void paint(Paragraph value) {
      final recorder = PictureRecorder();
      Canvas(recorder).drawParagraph(value, Offset.zero);
      recorder.endRecording().dispose();
    }

    test('shares paragraphs across buffers and survives either disposal', () {
      final pool = AtlasPool();
      addTearDown(pool.dispose);
      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key());
      final firstRun = paragraph(first);
      final secondRun = paragraph(second);
      final value = secondRun.paragraph;
      expect(firstRun.paragraph, same(value));
      final firstBuffer = ShapedRunBuffer()..configure(1);
      final secondBuffer = ShapedRunBuffer()..configure(1);
      for (final item in [(firstBuffer, firstRun), (secondBuffer, secondRun)]) {
        item.$1.beginRow(0);
        item.$1.add(item.$2);
        item.$1.endRow();
      }
      firstBuffer.configure(2);
      firstRun.dispose(); // Does not release the other view's borrow.
      firstBuffer.dispose();
      first.release();
      paint(value);
      final thirdRun = paragraph(second);
      expect(thirdRun.paragraph, same(value));
      thirdRun.dispose();
      second.release();
      paint(value);
      expect(() => paragraph(second), throwsStateError);
      secondBuffer.dispose();
      secondRun.dispose();
    });

    test('foreground themes separate entries within a shared atlas', () {
      final pool = AtlasPool();
      addTearDown(pool.dispose);
      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key());
      addTearDown(first.release);
      addTearDown(second.release);
      final white = paragraph(first);
      final red = paragraph(second, foreground: 0xFFFF0000);
      final whiteAgain = paragraph(second);
      expect(white.paragraph, isNot(same(red.paragraph)));
      expect(whiteAgain.paragraph, same(white.paragraph));
      white.dispose();
      red.dispose();
      whiteAgain.dispose();
    });

    test(
      'font and DPR changes isolate paragraph and operator spacing caches',
      () async {
        final pool = AtlasPool();
        addTearDown(pool.dispose);
        final old = pool.acquireAtlas(key());
        final sameKey = pool.acquireAtlas(key());
        final oldRun = paragraph(old);
        final oldParagraph = oldRun.paragraph;
        final scaled = pool.acquireAtlas(key().copyWith(devicePixelRatio: 2));
        final resized = pool.acquireAtlas(key(fontSize: 20));
        final scaledRun = paragraph(scaled);
        final resizedRun = paragraph(resized);
        expect(scaledRun.paragraph, isNot(same(oldParagraph)));
        expect(resizedRun.paragraph, isNot(same(oldParagraph)));

        final variants = [
          (bold: false, italic: false),
          (bold: true, italic: false),
          (bold: false, italic: true),
          (bold: true, italic: true),
        ];
        double spacing(AtlasLease lease, ({bool bold, bool italic}) variant) =>
            lease.atlas.paragraphs.operatorSpacing(
              bold: variant.bold,
              italic: variant.italic,
            );
        for (final variant in variants) {
          // Each fixture variant has a 600/1000 em advance.
          final measured = spacing(old, variant);
          expect(measured, closeTo(-0.4, 0.0001));
          expect(spacing(sameKey, variant), measured);
        }
        final regular = variants.first;
        expect(spacing(scaled, regular), closeTo(-0.8, 0.0001));
        expect(spacing(resized, regular), closeTo(-4, 0.0001));

        await PaintingBinding.instance.handleSystemMessage({
          'type': 'fontsChange',
        });
        final next = pool.acquireAtlas(key());
        final nextRun = paragraph(next);
        expect(nextRun.paragraph, isNot(same(oldParagraph)));
        expect(spacing(next, regular), closeTo(-0.4, 0.0001));
        expect(spacing(sameKey, regular), spacing(next, regular));
        sameKey.release();
        old.release();
        paint(oldParagraph);
        oldRun.dispose();
        scaledRun.dispose();
        resizedRun.dispose();
        nextRun.dispose();
        scaled.release();
        resized.release();
        next.release();
      },
    );

    test('shares atlas for matching keys', () {
      final pool = AtlasPool();
      addTearDown(pool.dispose);

      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key());
      addTearDown(second.release);
      addTearDown(first.release);

      expect(second.atlas, same(first.atlas));
    });

    test('keeps atlas alive until the last lease is released', () {
      final pool = AtlasPool();
      addTearDown(pool.dispose);

      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key());
      final atlas = first.atlas;
      atlas.addCodepoint(0x41, bold: false, italic: false);
      atlas.ensureImage();
      expect(atlas.textImage, isNotNull);

      first.release();
      expect(atlas.textImage, isNotNull);

      second.release();
      expect(atlas.textImage, isNull);
    });

    test('rotates shared atlases while preserving old leases', () async {
      final pool = AtlasPool();
      addTearDown(pool.dispose);
      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key());
      final oldAtlas = first.atlas;
      oldAtlas.addCodepoint(0x41, bold: false, italic: false);
      oldAtlas.ensureImage();

      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });

      final next = pool.acquireAtlas(key());
      final sharedNext = pool.acquireAtlas(key());
      addTearDown(sharedNext.release);
      addTearDown(next.release);
      expect(first.isCurrent, isFalse);
      expect(next.isCurrent, isTrue);
      expect(next.atlas, isNot(same(oldAtlas)));
      expect(sharedNext.atlas, same(next.atlas));
      expect(oldAtlas.textImage, isNotNull);
      next.atlas.addCodepoint(0x42, bold: false, italic: false);
      next.atlas.ensureImage();

      first.release();
      expect(oldAtlas.textImage, isNotNull);
      second.release();
      expect(oldAtlas.textImage, isNull);
      expect(next.atlas.textImage, isNotNull);
    });

    test('stops observing fonts after the last release and resumes', () async {
      final pool = AtlasPool();
      addTearDown(pool.dispose);
      final released = pool.acquireAtlas(key());
      released.release();

      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      expect(released.isCurrent, isTrue);

      final resumed = pool.acquireAtlas(key());
      addTearDown(resumed.release);
      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      expect(resumed.isCurrent, isFalse);
    });

    test('stops observing fonts on disposal and allows reuse', () async {
      final pool = AtlasPool();
      addTearDown(pool.dispose);
      final abandoned = pool.acquireAtlas(key());
      pool.dispose();
      final reused = pool.acquireAtlas(key());
      abandoned.release();
      expect(reused.isCurrent, isTrue);
      reused.release();

      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      expect(reused.isCurrent, isTrue);
    });

    test('does not share atlas across font-affecting keys', () {
      final pool = AtlasPool();
      addTearDown(pool.dispose);

      final first = pool.acquireAtlas(key());
      final second = pool.acquireAtlas(key(fontSize: 16));
      addTearDown(second.release);
      addTearDown(first.release);

      expect(second.atlas, isNot(same(first.atlas)));
    });
  });
}
