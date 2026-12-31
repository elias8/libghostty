import 'dart:typed_data';
import 'dart:ui';

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/rendering/atlas/atlas_config.dart';
import 'package:flterm/src/rendering/atlas/atlas_entry.dart';
import 'package:flterm/src/rendering/atlas/atlas_lane.dart';
import 'package:flterm/src/rendering/atlas/sprite_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/font_loader.dart';

void main() {
  group('TextLane', () {
    AtlasConfig config({
      CellMetrics metrics = const CellMetrics(
        cellWidth: 8,
        cellHeight: 16,
        baseline: 12,
      ),
    }) {
      return AtlasConfig(
        fontSize: 14,
        fontWeight: FontWeight.normal,
        fontFamily: 'monospace',
        fontFamilyFallback: const [],
        metrics: metrics,
        devicePixelRatio: 1.0,
      );
    }

    late TextLane lane;

    setUp(() {
      lane = TextLane(initialSize: 32, maxSize: 128)..configure(config());
    });

    tearDown(() {
      lane.dispose();
    });

    Future<({int height, int left, int right, int width})> paintedBounds(
      Image image,
      AtlasEntry entry,
    ) async {
      final bytes = await image.toByteData();
      final data = bytes!.buffer.asUint8List();
      final imageWidth = image.width;
      final left = entry.srcLeft.floor();
      final right = entry.srcRight.ceil();
      final top = entry.srcTop.floor();
      final bottom = entry.srcBottom.ceil();
      var paintedLeft = right;
      var paintedRight = left - 1;
      var paintedTop = bottom;
      var paintedBottom = top - 1;
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          final alpha = data[(y * imageWidth + x) * 4 + 3];
          if (alpha > 0) {
            paintedLeft = x < paintedLeft ? x : paintedLeft;
            paintedRight = x > paintedRight ? x : paintedRight;
            paintedTop = y < paintedTop ? y : paintedTop;
            paintedBottom = y > paintedBottom ? y : paintedBottom;
          }
        }
      }

      return (
        height: paintedBottom >= paintedTop
            ? paintedBottom - paintedTop + 1
            : 0,
        left: paintedLeft,
        right: paintedRight,
        width: paintedRight >= paintedLeft ? paintedRight - paintedLeft + 1 : 0,
      );
    }

    test('glyphs respect changed layout and font size on a reused lane', () {
      (double, double) measure(TextLane target, double size, double width) {
        final paragraph = target.buildParagraph(
          'ABCDE',
          bold: false,
          italic: false,
          size: size,
          width: width,
        );
        try {
          return (paragraph.height, paragraph.maxIntrinsicWidth);
        } finally {
          paragraph.dispose();
        }
      }

      final original = measure(lane, 12, 120);
      final narrow = measure(lane, 12, 9);
      final large = measure(lane, 24, 120);
      expect(narrow.$1, greaterThan(original.$1));
      expect(narrow.$2, original.$2);
      expect(large.$2, greaterThan(original.$2));
      expect(measure(lane, 12, 120), original);
    });

    test('rasterizeText allocates a pending text entry', () {
      final entry =
          lane.rasterizeText('A', bold: false, italic: false) as AtlasEntry;

      expect(entry.lane, AtlasEntryLane.text);
      expect(entry.srcRight, greaterThan(entry.srcLeft));
      expect(lane.hasPending, isTrue);
      expect(lane.image, isNull);
    });

    test('ensureImage grows the texture to fit pending text', () {
      lane.configure(
        config(
          metrics: const CellMetrics(cellWidth: 40, cellHeight: 8, baseline: 6),
        ),
      );
      final entry =
          lane.rasterizeText('A', bold: false, italic: false) as AtlasEntry;
      lane.ensureImage();

      expect(entry.srcRight, lessThanOrEqualTo(lane.image!.width));
      expect(entry.srcBottom, lessThanOrEqualTo(lane.image!.height));
      expect(lane.hasPending, isFalse);
    });

    test(
      'snapping the grid down preserves ordinary glyph ink beside its neighbor',
      () async {
        await loadBundledFonts();
        Future<Uint8List> render(
          double cellWidth, {
          required bool admit,
        }) async {
          final lane = TextLane(initialSize: 128, maxSize: 128)
            ..configure(
              config(
                metrics: CellMetrics(
                  cellWidth: cellWidth,
                  cellHeight: 32,
                  baseline: 24,
                ),
              ).copyWith(fontFamily: 'JetBrains Mono', fontSize: 24),
            );
          final sprites = AtlasSprites()
            ..configure(1, 2)
            ..beginRow(0);
          try {
            for (final (glyph, x) in [('&', 0.0), ('I', 14.0)]) {
              final entry = lane.rasterizeText(
                glyph,
                bold: false,
                italic: false,
                admit: admit,
              );
              switch (entry) {
                case AtlasEntry():
                  // The fixture advances 14.4px on a 14px grid.
                  expect(
                    entry.srcRight - entry.srcLeft,
                    greaterThanOrEqualTo(15),
                  );
                  sprites.add(
                    x + entry.bearingX,
                    entry.bearingY,
                    entry,
                    1,
                    0xffffffff,
                  );
                case DirectGlyph():
                  sprites.addDirect(x, 0, entry, 1);
              }
            }
            sprites.endRow();
            sprites.seal();
            lane.ensureImage();
            final recorder = PictureRecorder();
            sprites.paint(Canvas(recorder), lane.image, 1, Paint());
            final picture = recorder.endRecording();
            final image = await picture.toImage(32, 32);
            try {
              return Uint8List.sublistView((await image.toByteData())!);
            } finally {
              image.dispose();
              picture.dispose();
            }
          } finally {
            sprites.dispose();
            lane.dispose();
          }
        }

        // Wider, unclipped raster sources at the original 14px grid positions
        // supply the independent comparison. Transparent pixels of the next
        // sprite must not overwrite ink extending one pixel into that cell.
        final reference = await render(16, admit: true);
        expect(
          [for (var y = 0; y < 32; y++) reference[(y * 32 + 14) * 4 + 3]],
          contains(greaterThan(0)),
          reason: 'ampersand ink crosses the snapped grid edge',
        );
        expect(await render(14, admit: true), reference);
        expect(await render(14, admit: false), reference);
      },
    );

    test('rasterizeText preserves narrow glyph width in wide spans', () async {
      final lane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      addTearDown(lane.dispose);
      final single =
          lane.rasterizeText('A', bold: false, italic: false) as AtlasEntry;
      final wide = lane.rasterizeText(
        'A',
        bold: false,
        italic: false,
        span: 2,
      ) as AtlasEntry;

      lane.ensureImage();
      final image = lane.image!;
      final singleBounds = await paintedBounds(image, single);
      final wideBounds = await paintedBounds(image, wide);

      expect(wideBounds.width, lessThanOrEqualTo(singleBounds.width + 2));
    });

    test('rasterizeText centers narrow glyphs in wide spans', () async {
      final lane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      addTearDown(lane.dispose);
      final entry = lane.rasterizeText(
        'A',
        bold: false,
        italic: false,
        span: 2,
      ) as AtlasEntry;

      lane.ensureImage();
      final image = lane.image!;
      final bounds = await paintedBounds(image, entry);
      final leftInset = bounds.left - entry.srcLeft.floor();
      final rightInset = entry.srcRight.ceil() - bounds.right - 1;
      final insetDelta = (leftInset - rightInset).abs();

      expect(insetDelta, lessThanOrEqualTo(2));
    });

    test('rasterizeText centers borrowed symbols in the first cell', () async {
      final lane = TextLane()
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      addTearDown(lane.dispose);
      final centered = lane.rasterizeText(
        'A',
        bold: false,
        italic: false,
        span: 2,
      ) as AtlasEntry;
      final centerInFirstCell = lane.rasterizeText(
        'A',
        bold: false,
        italic: false,
        span: 2,
        centerInFirstCell: true,
      ) as AtlasEntry;

      lane.ensureImage();
      final image = lane.image!;
      final centeredBounds = await paintedBounds(image, centered);
      final firstCellBounds = await paintedBounds(image, centerInFirstCell);

      final centeredInset = centeredBounds.left - centered.srcLeft.floor();
      final firstCellInset =
          firstCellBounds.left - centerInFirstCell.srcLeft.floor();
      expect(firstCellInset, lessThan(centeredInset));
      expect(firstCellBounds.width, centeredBounds.width);
    });

    test('rasterizeText uniformly fits an oversized glyph', () async {
      final regularLane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      final constrainedLane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 4,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      addTearDown(regularLane.dispose);
      addTearDown(constrainedLane.dispose);
      final regular = regularLane.rasterizeText(
        '■',
        bold: false,
        italic: false,
      ) as AtlasEntry;
      final constrained = constrainedLane.rasterizeText(
        '■',
        bold: false,
        italic: false,
      ) as AtlasEntry;
      regularLane.ensureImage();
      constrainedLane.ensureImage();

      final regularBounds = await paintedBounds(regularLane.image!, regular);
      final constrainedBounds = await paintedBounds(
        constrainedLane.image!,
        constrained,
      );

      expect(constrainedBounds.width, lessThanOrEqualTo(4));
      expect(constrainedBounds.height, lessThan(regularBounds.height));
    });

    test('rasterizeText uniformly fits a glyph taller than its cell', () async {
      final regularLane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 32,
              baseline: 24,
            ),
          ),
        );
      final constrainedLane = TextLane(initialSize: 128, maxSize: 128)
        ..configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 8,
              baseline: 6,
            ),
          ),
        );
      addTearDown(regularLane.dispose);
      addTearDown(constrainedLane.dispose);
      final regular = regularLane.rasterizeText(
        '■',
        bold: false,
        italic: false,
      ) as AtlasEntry;
      final constrained = constrainedLane.rasterizeText(
        '■',
        bold: false,
        italic: false,
        span: 2,
        centerInFirstCell: true,
      ) as AtlasEntry;
      regularLane.ensureImage();
      constrainedLane.ensureImage();

      final regularBounds = await paintedBounds(regularLane.image!, regular);
      final constrainedBounds = await paintedBounds(
        constrainedLane.image!,
        constrained,
      );

      expect(constrainedBounds.height, lessThanOrEqualTo(8));
      expect(constrainedBounds.width, lessThan(regularBounds.width));
    });

    test('clear drops pending text and releases the image', () {
      lane.rasterizeText('A', bold: false, italic: false);
      lane.ensureImage();
      lane.rasterizeText('B', bold: false, italic: false);

      lane.clear();

      expect(lane.hasPending, isFalse);
      expect(lane.image, isNull);
    });

    group('atlas capacity', () {
      const maxAtlasSize = 32;
      late TextLane capacityLane;

      setUp(() {
        capacityLane = TextLane(initialSize: 16, maxSize: maxAtlasSize)
          ..configure(
            config(
              metrics: const CellMetrics(
                cellWidth: 8,
                cellHeight: 8,
                baseline: 6,
              ),
            ),
          );
      });

      tearDown(() {
        capacityLane.dispose();
      });

      ({List<AtlasEntry> entries, DirectGlyph? overflow}) fillUntilFull() {
        final entries = <AtlasEntry>[];
        for (var index = 0; index < 64; index++) {
          final glyph = capacityLane.rasterizeText(
            String.fromCharCode(0x41 + index),
            bold: false,
            italic: false,
          );
          if (glyph is DirectGlyph) {
            addTearDown(glyph.dispose);
            return (entries: entries, overflow: glyph);
          }
          entries.add(glyph as AtlasEntry);
        }
        return (entries: entries, overflow: null);
      }

      test('keeps allocated entries within the maximum atlas bounds', () {
        final result = fillUntilFull();

        expect(result.entries, isNotEmpty);
        expect(
          result.entries.map((entry) => entry.srcRight),
          everyElement(lessThanOrEqualTo(maxAtlasSize.toDouble())),
        );
        expect(
          result.entries.map((entry) => entry.srcBottom),
          everyElement(lessThanOrEqualTo(maxAtlasSize.toDouble())),
        );
      });

      test('returns owned direct ink when the next entry exceeds capacity', () {
        final result = fillUntilFull();

        expect(result.overflow, isA<DirectGlyph>());
      });

      test('returns owned direct ink when a single entry is oversized', () {
        capacityLane.configure(
          config(
            metrics: const CellMetrics(
              cellWidth: 32,
              cellHeight: 8,
              baseline: 6,
            ),
          ),
        );

        final glyph = capacityLane.rasterizeText(
          'A',
          bold: false,
          italic: false,
        );
        expect(glyph, isA<DirectGlyph>());
        (glyph as DirectGlyph).dispose();
      });
    });
  });

  group('EmojiLane', () {
    Rect entryRect(AtlasEntry entry) {
      return Rect.fromLTRB(
        entry.srcLeft,
        entry.srcTop,
        entry.srcRight,
        entry.srcBottom,
      );
    }

    Future<Rect> paintedRect(Image image) async {
      final byteData = await image.toByteData();
      final bytes = byteData!.buffer.asUint8List();
      var left = image.width;
      var top = image.height;
      var right = 0;
      var bottom = 0;

      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          final alpha = bytes[(y * image.width + x) * 4 + 3];
          if (alpha == 0) continue;
          if (x < left) left = x;
          if (y < top) top = y;
          if (x + 1 > right) right = x + 1;
          if (y + 1 > bottom) bottom = y + 1;
        }
      }

      if (right <= left || bottom <= top) return Rect.zero;
      return Rect.fromLTRB(
        left.toDouble(),
        top.toDouble(),
        right.toDouble(),
        bottom.toDouble(),
      );
    }

    AtlasConfig config() {
      return AtlasConfig(
        fontSize: 24,
        fontWeight: .normal,
        fontFamily: 'JetBrains Mono',
        fontFamilyFallback: bundledFontFamilyFallback,
        metrics: const CellMetrics(cellWidth: 14, cellHeight: 28, baseline: 22),
        devicePixelRatio: 1.0,
      );
    }

    Future<void>? fontsLoaded;
    late EmojiLane lane;

    Future<(AtlasEntry, Rect)> rasterizedRect(
      String text, {
      int span = 1,
    }) async {
      final entry = lane.rasterizeEmoji(
        text,
        bold: false,
        italic: false,
        span: span,
      ) as AtlasEntry;
      lane.ensureImage();

      return (entry, await paintedRect(lane.image!));
    }

    setUp(() async {
      fontsLoaded ??= loadBundledFonts();
      await fontsLoaded;
      lane = EmojiLane(initialSize: 64, maxSize: 256)..configure(config());
    });

    tearDown(() {
      lane.dispose();
    });

    test('rasterizeEmoji allocates a pending emoji entry', () {
      final entry = lane.rasterizeEmoji(
        '\u{1F600}',
        bold: false,
        italic: false,
      ) as AtlasEntry;

      expect(entry.lane, AtlasEntryLane.emoji);
      expect(entry.srcRight, greaterThan(entry.srcLeft));
      expect(lane.hasPending, isTrue);
      expect(lane.image, isNull);
    });

    test('ensureImage creates the atlas image and clears pending emoji', () {
      lane.rasterizeEmoji('\u{1F600}', bold: false, italic: false);

      lane.ensureImage();

      expect(lane.image, isNotNull);
      expect(lane.hasPending, isFalse);
    });

    test('VS16 heart fits centered in a wide cell span', () async {
      final (entry, rect) = await rasterizedRect('\u2764\uFE0F', span: 2);
      final bounds = entryRect(entry);

      expect(rect.height, greaterThanOrEqualTo(20));
      expect(rect.left, greaterThanOrEqualTo(bounds.left));
      expect(rect.right, lessThan(bounds.right));
      expect(rect.center.dx, closeTo(bounds.center.dx, 3.0));
    });

    test('wide emoji stays inside its atlas span', () async {
      final (entry, rect) = await rasterizedRect('\u{1F602}', span: 2);
      final bounds = entryRect(entry);

      expect(rect.left, greaterThan(bounds.left));
      expect(rect.top, greaterThanOrEqualTo(bounds.top));
      expect(rect.right, lessThan(bounds.right));
      expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
    });
  });
}
