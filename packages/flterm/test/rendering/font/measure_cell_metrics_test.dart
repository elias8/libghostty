import 'dart:typed_data';
import 'dart:ui' show loadFontFromList;

import 'package:flterm/src/rendering/font/measure_cell_metrics.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/font_loader.dart';

void main() {
  setUpAll(loadBundledFonts);

  group('measureCellMetrics', () {
    testWidgets('returns valid dimensions with baseline within cell height', (
      tester,
    ) async {
      final metrics = measureCellMetrics(
        fontFamily: 'monospace',
        fontSize: 14.0,
      );

      expect(metrics.cellWidth, greaterThan(0));
      expect(metrics.cellHeight, greaterThan(0));
      expect(metrics.baseline, greaterThan(0));
      expect(metrics.baseline, lessThanOrEqualTo(metrics.cellHeight));
    });

    testWidgets('larger font produces larger dimensions', (tester) async {
      final small = measureCellMetrics(fontFamily: 'monospace', fontSize: 10);
      final large = measureCellMetrics(fontFamily: 'monospace', fontSize: 24);

      expect(large.cellWidth, greaterThan(small.cellWidth));
      expect(large.cellHeight, greaterThan(small.cellHeight));
    });

    testWidgets('a proportional face fits its widest printable ASCII advance', (
      tester,
    ) async {
      // In this bundled face lowercase m is wider than uppercase M.
      const style = TextStyle(fontFamily: 'Noto Sans JP', fontSize: 48);
      double advance(String glyph) {
        final painter = TextPainter(
          text: TextSpan(text: glyph, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      }

      final metrics = measureCellMetrics(
        fontFamily: 'Noto Sans JP',
        fontSize: 24,
        devicePixelRatio: 2,
      );
      final widest = [
        for (var c = 0x20; c <= 0x7e; c++) advance(String.fromCharCode(c)),
      ].reduce((a, b) => a > b ? a : b);
      expect(widest, greaterThan(advance('M') + 1));
      expect(metrics.cellWidth * 2, widest.round());
    });

    testWidgets('ASCII fallback advances do not inflate the primary line', (
      tester,
    ) async {
      // Noto Emoji contains digits but not M. The actual fallback's M line
      // defines the baseline, while the wider digits still need to fit.
      const style = TextStyle(
        fontFamily: 'Noto Emoji',
        fontFamilyFallback: ['JetBrains Mono'],
        fontSize: 28,
      );
      final primary = TextPainter(
        text: const TextSpan(text: 'M', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final letter = primary.computeLineMetrics().single;
      final primaryWidth = primary.width;
      primary.dispose();

      final digit = TextPainter(
        text: const TextSpan(text: '0', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final digitWidth = digit.width;
      digit.dispose();

      final metrics = measureCellMetrics(
        fontFamily: 'Noto Emoji',
        fontFamilyFallback: const ['JetBrains Mono'],
        fontSize: 14,
        devicePixelRatio: 2,
      );
      expect(digitWidth, greaterThan(primaryWidth));
      expect(metrics.cellWidth * 2, greaterThanOrEqualTo(digitWidth.round()));
      final height = (letter.ascent + letter.descent).round();
      expect(metrics.cellHeight * 2, height);
      expect(
        metrics.baseline * 2,
        height -
            (letter.descent - (height - letter.ascent - letter.descent) / 2)
                .round(),
      );
    });

    testWidgets('identical physical sizes share a grid and font decorations', (
      tester,
    ) async {
      for (final data in [null, jetBrainsMonoBytes]) {
        final physical = measureCellMetrics(
          fontFamily: 'JetBrains Mono',
          fontSize: 17.5,
          fontData: data,
        );
        final logical = measureCellMetrics(
          fontFamily: 'JetBrains Mono',
          fontSize: 14,
          devicePixelRatio: 1.25,
          fontData: data,
        );
        expect(logical.cellWidth * 1.25, physical.cellWidth);
        expect(logical.cellHeight * 1.25, physical.cellHeight);
        expect(logical.baseline * 1.25, physical.baseline);
        expect(logical.underlineThickness * 1.25, physical.underlineThickness);
        expect(
          logical.strikethroughThickness * 1.25,
          physical.strikethroughThickness,
        );
        expect(logical.underlinePosition * 1.25, physical.underlinePosition);
        expect(
          logical.strikethroughPosition * 1.25,
          physical.strikethroughPosition,
        );
      }
    });

    testWidgets(
      'JetBrains Mono matches fixture metrics with Ghostty rounding',
      (tester) async {
        // The bundled face has 1000 units/em, a 600-unit ASCII advance,
        // ascent 1020, descent -300, and no line gap in either hhea or OS/2.
        // post and OS/2 give strokes 50 units thick at -155 and 320.
        // Ghostty rounds the cell size and the bottom-referenced baseline,
        // then computes decoration tops relative to the snapped baseline.
        for (final (
              size,
              dpr,
              width,
              height,
              baseline,
              underline,
              strike,
              thickness,
            )
            in [
              (8.0, 1.0, 5, 11, 9, 10, 6, 1),
              (14.0, 1.0, 8, 18, 14, 16, 10, 1),
              (7.0, 2.0, 8, 18, 14, 16, 10, 1),
              (14.0, 1.25, 11, 23, 18, 21, 12, 1),
              (9.0, 2.0, 11, 24, 19, 22, 13, 1),
              (24.0, 1.0, 14, 32, 25, 29, 17, 2),
              (9.0, 3.0, 16, 36, 28, 32, 19, 2),
            ]) {
          final metrics = measureCellMetrics(
            fontFamily: 'JetBrains Mono',
            fontSize: size,
            devicePixelRatio: dpr,
            fontData: jetBrainsMonoBytes,
          );
          expect(metrics.cellWidth * dpr, closeTo(width, 0.000001));
          expect(metrics.cellHeight * dpr, closeTo(height, 0.000001));
          expect(metrics.baseline * dpr, closeTo(baseline, 0.000001));
          expect(metrics.underlinePosition * dpr, closeTo(underline, 0.000001));
          expect(
            metrics.strikethroughPosition * dpr,
            closeTo(strike, 0.000001),
          );
          expect(
            metrics.underlineThickness * dpr,
            closeTo(thickness, 0.000001),
          );
          expect(
            metrics.strikethroughThickness * dpr,
            closeTo(thickness, 0.000001),
          );
          expect(metrics.overlinePosition, 0);
        }
      },
    );

    testWidgets('cached geometry follows fallback list contents', (
      tester,
    ) async {
      const family = 'Noto Emoji';
      final fallback = ['JetBrains Mono'];
      final cache = FontGeometryCache.shared();
      final first = measureCellMetrics(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 24,
        geometryCache: cache,
      );
      fallback[0] = 'Ahem';
      final second = measureCellMetrics(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 24,
        geometryCache: cache,
      );
      final expected = measureCellMetrics(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 24,
      );
      expect(second, isNot(first));
      expect(second, expected);

      fallback[0] = 'JetBrains Mono';
      expect(
        measureCellMetrics(
          fontFamily: family,
          fontFamilyFallback: fallback,
          fontSize: 24,
          geometryCache: cache,
        ),
        first,
      );
    });

    testWidgets('reusing geometry does not cache mutable font bytes', (
      tester,
    ) async {
      final data = Uint8List.fromList(jetBrainsMonoBytes!);
      final cache = FontGeometryCache.shared();
      final first = measureCellMetrics(
        fontFamily: 'JetBrains Mono',
        fontSize: 20,
        fontData: data,
        geometryCache: cache,
      );
      final bytes = ByteData.sublistView(data);
      for (var i = 0; i < bytes.getUint16(4); i++) {
        final offset = 12 + i * 16;
        if (bytes.getUint32(offset) == 0x706f7374) {
          // post
          bytes.setInt16(bytes.getUint32(offset + 8) + 10, 250);
          break;
        }
      }
      final second = measureCellMetrics(
        fontFamily: 'JetBrains Mono',
        fontSize: 20,
        fontData: data,
        geometryCache: cache,
      );
      expect(first.underlineThickness, 1);
      expect(second.underlineThickness, 5);
      expect(second.cellWidth, first.cellWidth);
      expect(second.cellHeight, first.cellHeight);
      expect(second.baseline, first.baseline);
      expect(second.strikethroughThickness, first.strikethroughThickness);
    });

    testWidgets(
      'cache invalidates before observers remeasure after font load',
      (tester) async {
        const family = 'GeometryCacheLatePrimary';
        final cache = FontGeometryCache.shared();
        final first = measureCellMetrics(
          fontFamily: family,
          fontFamilyFallback: const ['Ahem'],
          fontSize: 20,
          geometryCache: cache,
        );
        var observed = first;
        void observe() {
          observed = measureCellMetrics(
            fontFamily: family,
            fontFamilyFallback: const ['Ahem'],
            fontSize: 20,
            geometryCache: cache,
          );
        }

        cache.addListener(observe);
        addTearDown(() => cache.removeListener(observe));
        await tester.runAsync(
          () => loadFontFromList(jetBrainsMonoBytes!, fontFamily: family),
        );
        // No TerminalView is mounted. Dispatch through Flutter's font-change
        // notification path; even synchronous observers must see new metrics.
        await tester.binding.handleSystemMessage({'type': 'fontsChange'});
        final expected = measureCellMetrics(
          fontFamily: family,
          fontFamilyFallback: const ['Ahem'],
          fontSize: 20,
        );
        expect(expected.cellWidth, isNot(first.cellWidth));
        expect(observed, expected);
      },
    );

    testWidgets('without fontData uses heuristic fallback', (tester) async {
      final withoutFont = measureCellMetrics(
        fontFamily: 'JetBrains Mono',
        fontSize: 14.0,
      );
      final withFont = measureCellMetrics(
        fontFamily: 'JetBrains Mono',
        fontSize: 14.0,
        fontData: jetBrainsMonoBytes,
      );

      expect(withoutFont.underlineThickness, greaterThanOrEqualTo(1.0));
      expect(withoutFont.strikethroughThickness, greaterThanOrEqualTo(1.0));
      expect(withoutFont.underlinePosition, greaterThan(0));
      expect(withoutFont.strikethroughPosition, greaterThan(0));
      expect(
        withFont.underlineThickness,
        lessThanOrEqualTo(withoutFont.underlineThickness),
      );
      expect(withFont.cellWidth, withoutFont.cellWidth);
      expect(withFont.cellHeight, withoutFont.cellHeight);
      expect(withFont.baseline, withoutFont.baseline);
    });
  });
}
