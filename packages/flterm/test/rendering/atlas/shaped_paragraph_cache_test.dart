import 'dart:typed_data';
import 'dart:ui';

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/rendering/atlas/atlas_config.dart';
import 'package:flterm/src/rendering/atlas/shaped_paragraph_cache.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/font_loader.dart';

void main() {
  group('ShapedParagraphCache', () {
    setUpAll(loadBundledFonts);

    ShapedParagraphCache makeCache({double dpr = 1}) => ShapedParagraphCache(
      AtlasConfig(
        fontSize: 18,
        fontFamily: 'JetBrains Mono',
        fontFamilyFallback: const [],
        fontWeight: FontWeight.normal,
        metrics: const CellMetrics(cellWidth: 11, cellHeight: 24, baseline: 18),
        devicePixelRatio: dpr,
      ),
    );

    Future<Uint8List> pixels(Paragraph paragraph, double dpr) async {
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder)..scale(dpr);
      canvas.clipRect(const Rect.fromLTWH(0, 0, 160, 28));
      canvas.drawParagraph(paragraph, const Offset(0, 2));
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        (160 * dpr).ceil(),
        (32 * dpr).ceil(),
      );
      final data = await image.toByteData();
      final result = Uint8List.fromList(data!.buffer.asUint8List());
      image.dispose();
      picture.dispose();
      return result;
    }

    test(
      'retired cache keeps borrowed paragraph until last idempotent release',
      () {
        final cache = makeCache();
        addTearDown(cache.dispose);
        ShapedRun acquire() => cache.acquire(
          '=>',
          foreground: 0xffffffff,
          bold: false,
          italic: false,
          x: 12,
          baselineY: 16,
          clip: Rect.largest,
        );
        final first = acquire();
        final second = acquire();
        final paragraph = first.paragraph;
        expect(second.paragraph, same(paragraph));
        expect(first.offset.dy, 16 - paragraph.alphabeticBaseline);
        cache.dispose();
        expect(acquire, throwsStateError);
        first.dispose();
        first.dispose();
        expect(paragraph.debugDisposed, isFalse);
        second.dispose();
        expect(paragraph.debugDisposed, isTrue);
      },
    );

    test('idle entry churn evicts old paragraphs', () {
      final cache = makeCache();
      addTearDown(cache.dispose);
      ShapedRun acquire(String text) => cache.acquire(
        text,
        foreground: 0xFFFFFFFF,
        bold: false,
        italic: false,
        x: 0,
        baselineY: 0,
        clip: Rect.largest,
      );
      final first = acquire('first');
      final paragraph = first.paragraph;
      first.dispose();
      for (var index = 0; index < 140; index++) {
        acquire('entry $index').dispose();
      }
      final replacement = acquire('first');
      expect(replacement.paragraph, isNot(same(paragraph)));
      replacement.dispose();
    });

    test('long idle text is bounded independently of entry count', () {
      final cache = makeCache();
      addTearDown(cache.dispose);
      ShapedRun acquire(String text) => cache.acquire(
        text,
        foreground: 0xFFFFFFFF,
        bold: false,
        italic: false,
        x: 0,
        baselineY: 0,
        clip: Rect.largest,
      );
      final text = List.filled(18000, '=').join();
      final first = acquire(text);
      final paragraph = first.paragraph;
      first.dispose();
      acquire('$text>').dispose();
      final replacement = acquire(text);
      expect(replacement.paragraph, isNot(same(paragraph)));
      replacement.dispose();
    });

    for (final dpr in [1.0, 1.25, 2.0]) {
      test(
        'leased paragraphs preserve pixels through churn at DPR $dpr',
        () async {
          var cache = makeCache(dpr: dpr);
          addTearDown(() => cache.dispose());
          for (final text in [
            '=> === != !== <= >= -> <->',
            r'$$$@@@%%%',
            '${List.filled(260, '=').join()}>',
          ]) {
            for (final foreground in [0xFFFFFFFF, 0x887733EE]) {
              ShapedRun acquire() => cache.acquire(
                text,
                foreground: foreground,
                bold: false,
                italic: true,
                x: 0,
                baselineY: 0,
                clip: Rect.largest,
              );
              final first = acquire();
              final second = acquire();
              expect(second.paragraph, same(first.paragraph));
              final expected = await pixels(first.paragraph, dpr);
              expect(
                [for (var i = 3; i < expected.length; i += 4) expected[i]],
                contains(greaterThan(0)),
                reason: 'the reference paragraph must contain visible ink',
              );
              first.dispose();
              for (var index = 0; index < 140; index++) {
                final otherText = '=>$index';
                cache
                    .acquire(
                      otherText,
                      foreground: foreground,
                      bold: false,
                      italic: false,
                      x: 0,
                      baselineY: 0,
                      clip: Rect.largest,
                    )
                    .dispose();
              }
              expect(
                await pixels(second.paragraph, dpr),
                orderedEquals(expected),
              );
              cache.dispose();
              cache = makeCache(dpr: dpr);
              final replacement = acquire();
              expect(replacement.paragraph, isNot(same(second.paragraph)));
              expect(
                await pixels(second.paragraph, dpr),
                orderedEquals(expected),
              );
              expect(
                await pixels(replacement.paragraph, dpr),
                orderedEquals(expected),
              );
              second.dispose();
              replacement.dispose();
            }
          }
        },
      );
    }
  });
}
