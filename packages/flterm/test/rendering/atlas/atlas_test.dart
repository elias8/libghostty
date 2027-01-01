import 'dart:ui';

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/rendering/atlas/atlas.dart';
import 'package:flterm/src/rendering/atlas/atlas_budget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

void main() {
  group('Atlas', () {
    const defaultMetrics = CellMetrics(
      cellWidth: 8,
      cellHeight: 16,
      baseline: 12,
    );

    AtlasConfig config({double dpr = 1}) {
      return AtlasConfig(
        fontSize: 14,
        fontWeight: FontWeight.normal,
        fontFamily: 'monospace',
        fontFamilyFallback: const [],
        metrics: defaultMetrics,
        devicePixelRatio: dpr,
      );
    }

    // dart format off
    const spriteSamples = [
      0x2500, 0x25E2, 0xF5D6, 0x1CC21,
      0x1CC30, 0x1CE0B, 0x1FB95, 0x1FBBD,
    ];
    // dart format on

    late Atlas atlas;

    setUp(() {
      atlas = Atlas(config());
    });

    tearDown(() => atlas.dispose());

    group('construction', () {
      test('applies config without allocating unused glyphs', () {
        atlas.dispose();
        atlas = Atlas(config(dpr: 2.0));

        expect(atlas.devicePixelRatio, 2.0);
        expect(atlas.cacheSize, 0);
        expect(atlas.textImage, isNull);
        expect(atlas.spriteImage, isNull);
      });

      test('publishes each entry in its own texture only when requested', () {
        expect(atlas.cacheSize, 0);
        final entries = [
          atlas.add((text: 'A', bold: false, italic: false)) as AtlasEntry,
          atlas.add((
            text: '\u{1F600}',
            bold: false,
            italic: false,
          ), emoji: true) as AtlasEntry,
          atlas.addCodepoint(0x2500, bold: false, italic: false) as AtlasEntry,
          atlas.addDecoration(SgrUnderline.single) as AtlasEntry,
        ];
        expect(atlas.cacheSize, 4);
        expect(entries.map(atlas.imageFor), everyElement(isNull));
        atlas.ensureImage();

        final images = [
          atlas.textImage!,
          atlas.emojiImage!,
          atlas.spriteImage!,
          atlas.decorationImage!,
        ];
        expect(images.toSet(), hasLength(4));
        expect(entries.map(atlas.imageFor), images);
      });
    });

    group('addCodepoint', () {
      test('uncached blocks do not outlive a direct draw', () {
        final budget = AtlasBudget(maxIndexEntries: 1);
        final limited = Atlas(config(), budget: budget);
        addTearDown(limited.dispose);
        final first = limited.addCodepoint(0x2500, bold: false, italic: false);
        expect(limited.cachedBox(0x2500), same(first));
        expect(budget.indexEntries, 1);
        final next = limited.addCodepoint(0x2580, bold: false, italic: false);
        expect(next, isA<DirectGlyph>());
        (next as DirectGlyph).dispose();
        expect(limited.cachedBox(0x2580), isNull);
        expect(limited.cacheSize, 1);
        limited.clear();
        expect(budget.indexEntries, 0);
        expect(limited.cachedBox(0x2500), isNull);
      });

      test('cached boxes and blocks follow span and atlas lifetime', () {
        for (final codepoint in [0x2500, 0x2580, 0x259f]) {
          expect(atlas.cachedBox(codepoint), isNull);
          final wide = atlas.addCodepoint(
            codepoint,
            bold: false,
            italic: false,
            span: 2,
          );
          expect(atlas.cachedBox(codepoint), isNull);
          final narrow = atlas.addCodepoint(
            codepoint,
            bold: false,
            italic: false,
          );
          expect(narrow, isNot(same(wide)));
          expect(atlas.cachedBox(codepoint), same(narrow));
          expect(atlas.cacheSize, 2);
          atlas.clear();
          expect(atlas.cacheSize, 0);
          expect(atlas.cachedBox(codepoint), isNull);
        }
      });

      test('creates entry and returns cached on second call', () {
        final entry1 =
            atlas.addCodepoint(0x100, bold: false, italic: false) as AtlasEntry;
        final entry2 =
            atlas.addCodepoint(0x100, bold: false, italic: false) as AtlasEntry;

        expect(entry1.srcRight, greaterThan(entry1.srcLeft));
        expect(identical(entry1, entry2), isTrue);
      });

      test('font aliases isolate Unicode, style, width and centering', () {
        final seen = <Glyph>{};
        for (final cp in [0x41, 0x141, 0x10141]) {
          for (final bold in [false, true]) {
            for (final italic in [false, true]) {
              for (final (span, center) in [
                (1, false),
                (2, false),
                (2, true),
              ]) {
                Glyph resolve() => atlas.addCodepoint(
                  cp,
                  bold: bold,
                  italic: italic,
                  span: span,
                  centerInFirstCell: center,
                );
                final entry = resolve();
                expect(entry, isA<AtlasEntry>());
                expect(seen.add(entry), isTrue);
                expect(resolve(), same(entry));
              }
            }
          }
        }
        expect(atlas.cacheSize, seen.length);
      });

      test('sprite codepoints reuse geometry across styles', () {
        for (final codepoint in spriteSamples) {
          final before = atlas.cacheSize;
          final plain = atlas.addCodepoint(
            codepoint,
            bold: false,
            italic: false,
          ) as AtlasEntry;
          final boldItalic = atlas.addCodepoint(
            codepoint,
            bold: true,
            italic: true,
          ) as AtlasEntry;

          expect(boldItalic, same(plain), reason: '$codepoint');
          expect(atlas.cacheSize, before + 1);
        }
      });

      test('box and sparse sprite entries are cached separately by span', () {
        for (final codepoint in [0x2500, 0xE0B0]) {
          final before = atlas.cacheSize;
          final single = atlas.addCodepoint(
            codepoint,
            bold: false,
            italic: false,
          ) as AtlasEntry;
          final wide = atlas.addCodepoint(
            codepoint,
            bold: false,
            italic: false,
            span: 2,
          ) as AtlasEntry;
          expect(wide, isNot(same(single)));
          expect(
            wide.srcRight - wide.srcLeft,
            greaterThan(single.srcRight - single.srcLeft),
          );
          expect(atlas.cacheSize, before + 2);
        }
      });

      test('sprite codepoints are rasterized lazily on first use', () {
        final sizeBefore = atlas.cacheSize;
        expect(atlas.spriteImage, isNull);

        final entry = atlas.addCodepoint(
          0x2500,
          bold: false,
          italic: false,
        ) as AtlasEntry;
        expect(entry.srcRight, greaterThan(entry.srcLeft));
        expect(atlas.cacheSize, sizeBefore + 1);
        expect(atlas.spriteImage, isNull);

        atlas.ensureImage();
        expect(atlas.spriteImage, isNotNull);
      });
    });

    group('cache keys and admission', () {
      test(
        'bounds primary keys, aliases and UTF16 payload without rejected keys',
        () {
          final limited = AtlasBudget(maxIndexEntries: 3, maxKeyBytes: 4);
          final bounded = Atlas(config(), budget: limited);
          addTearDown(bounded.dispose);
          final first = bounded.addCodepoint(0x41, bold: false, italic: false);
          expect(first, isA<AtlasEntry>());
          expect(limited.indexEntries, 2); // primary plus ASCII alias
          expect(limited.keyBytes, 2);
          for (var index = 0; index < 4; index++) {
            final rejected = bounded.add((
              text: 'long$index',
              bold: false,
              italic: false,
            ));
            expect(rejected, isA<DirectGlyph>());
            (rejected as DirectGlyph).dispose();
          }
          expect(limited.indexEntries, 2);
          expect(limited.keyBytes, 2);
          final smaller = bounded.addCodepoint(
            0x42,
            bold: false,
            italic: false,
          );
          expect(smaller, isA<AtlasEntry>());
          expect(limited.indexEntries, 3);
          expect(limited.keyBytes, 4);
          expect(
            bounded.addCodepoint(0x41, bold: false, italic: false),
            same(first),
          );
          final rejected = bounded.addCodepoint(
            0x43,
            bold: false,
            italic: false,
          );
          expect(rejected, isA<DirectGlyph>());
          (rejected as DirectGlyph).dispose();
          expect(bounded.cacheSize, 2);
          expect(limited.indexEntries, 3);
        },
      );

      test('shares codepoint entries with text entries', () {
        const key = (text: 'A', bold: false, italic: false);

        final text = atlas.add(key) as AtlasEntry;
        final codepoint =
            atlas.addCodepoint(0x41, bold: false, italic: false) as AtlasEntry;

        expect(codepoint, same(text));
        expect(atlas.cacheSize, 1);
      });

      test('keeps text and emoji entries separate for matching keys', () {
        const key = (text: '\u{1F600}', bold: false, italic: false);

        final text = atlas.add(key) as AtlasEntry;
        final emoji = atlas.add(key, emoji: true) as AtlasEntry;

        expect(emoji, isNot(same(text)));
        expect(atlas.cacheSize, 2);
      });

      test(
        'ASCII style aliases agree at both endpoints and reset on clear',
        () {
          for (final bold in [false, true]) {
            for (final italic in [false, true]) {
              for (final cp in [0x21, 0x7e]) {
                final glyph = atlas.addCodepoint(
                  cp,
                  bold: bold,
                  italic: italic,
                );
                expect(glyph, isA<AtlasEntry>());
                expect(
                  atlas.add((
                    text: String.fromCharCode(cp),
                    bold: bold,
                    italic: italic,
                  )),
                  same(glyph),
                );
              }
            }
          }
          expect(atlas.cacheSize, 8);
          final first = atlas.addCodepoint(0x7e, bold: true, italic: true);
          atlas.clear();
          expect(
            atlas.addCodepoint(0x7e, bold: true, italic: true),
            isNot(same(first)),
          );
        },
      );

      test('sprite and text lanes keep separate entries', () {
        final text = atlas.add((
          text: '\u2500',
          bold: false,
          italic: false,
        )) as AtlasEntry;
        final sprite = atlas.addCodepoint(
          0x2500,
          bold: false,
          italic: false,
        ) as AtlasEntry;

        expect(sprite, isNot(same(text)));
        expect(atlas.cacheSize, 2);
      });

      test('single-cell non-ASCII text entries include source padding', () {
        final entry = atlas.addCodepoint(
          0x25C6,
          bold: false,
          italic: false,
        ) as AtlasEntry;

        expect(entry.lane, AtlasEntryLane.text);
        expect(entry.srcRight - entry.srcLeft, 12);
        expect(entry.srcBottom - entry.srcTop, 20);
        expect(entry.bearingX, -2);
        expect(entry.bearingY, -2);
      });

      test('shares non-ASCII text entries with codepoint entries', () {
        const key = (text: '\u25C6', bold: false, italic: false);

        final text = atlas.add(key) as AtlasEntry;
        final codepoint = atlas.addCodepoint(
          0x25C6,
          bold: false,
          italic: false,
        ) as AtlasEntry;

        expect(codepoint, same(text));
        expect(atlas.cacheSize, 1);
      });

      test('reports supported sprite codepoints', () {
        expect(atlas.hasSprite(0x2500), isTrue);
        expect(atlas.hasSprite(0x41), isFalse);
      });

      test('shares decoration entries for matching styles', () {
        final first = atlas.addDecoration(SgrUnderline.single) as AtlasEntry;
        final second = atlas.addDecoration(SgrUnderline.single) as AtlasEntry;

        expect(second, same(first));
      });

      test('clear evicts every lane and both codepoint aliases', () {
        List<Glyph> addEntries() => [
          atlas.add((text: 'A', bold: true, italic: false)),
          atlas.addCodepoint(0x41, bold: true, italic: false),
          atlas.addCodepoint(0x25C6, bold: false, italic: false),
          atlas.add((text: '\u25C6', bold: false, italic: false)),
          atlas.add((
            text: '\u{1F600}',
            bold: false,
            italic: false,
          ), emoji: true),
          atlas.addCodepoint(0x2500, bold: false, italic: false),
          atlas.addCodepoint(0xE0B0, bold: false, italic: false),
          atlas.addDecoration(SgrUnderline.single),
        ];
        final before = addEntries();
        expect(atlas.cacheSize, 6);
        atlas.clear();
        expect(atlas.cacheSize, 0);
        final after = addEntries();
        expect(atlas.cacheSize, 6);
        expect(after[0], same(after[1]));
        expect(after[2], same(after[3]));
        for (var i = 0; i < before.length; i++) {
          expect(after[i], isNot(same(before[i])));
        }
      });
    });

    group('add', () {
      test('repeated text keys reuse their ASCII and non-ASCII entries', () {
        for (final text in ['A', '\u{1234}']) {
          final before = atlas.cacheSize;
          final key = (text: text, bold: false, italic: false);
          final entry = atlas.add(key) as AtlasEntry;

          expect(atlas.add(key), same(entry));
          expect(atlas.cacheSize, before + 1);
        }
      });

      test('wide text entry spans 2 cells', () {
        const key = (text: '\u{4e00}', bold: false, italic: false);
        final entry = atlas.add(key, span: 2) as AtlasEntry;

        expect(entry.srcRight - entry.srcLeft, 2 * defaultMetrics.cellWidth);
        expect(entry.lane, AtlasEntryLane.text);
      });
    });

    group('ensureImage', () {
      test('composites pending glyphs into atlas image', () {
        atlas.add((text: '\u{1234}', bold: false, italic: false));
        atlas.ensureImage();
        expect(atlas.textImage, isNotNull);
      });

      test('composites pending sprite glyphs into sprite image', () {
        for (final codepoint in spriteSamples) {
          atlas.addCodepoint(codepoint, bold: false, italic: false);
        }
        atlas.ensureImage();
        expect(atlas.spriteImage, isNotNull);
      });

      test('keeps existing image without pending glyphs', () {
        atlas.ensureImage();
        expect(atlas.textImage, isNull);
        atlas.add((text: 'A', bold: false, italic: false));
        atlas.ensureImage();
        final imageBefore = atlas.textImage!;

        atlas.ensureImage();
        expect(atlas.textImage, same(imageBefore));
      });
    });

    group('dispose', () {
      test('releases image', () {
        atlas.addCodepoint(0x41, bold: false, italic: false);
        atlas.ensureImage();
        expect(atlas.textImage, isNotNull);

        atlas.dispose();
        expect(atlas.textImage, isNull);
        expect(atlas.emojiImage, isNull);
        expect(atlas.spriteImage, isNull);
        expect(atlas.decorationImage, isNull);
      });
    });

    group('resolve', () {
      test('chooses the glyph lane from the codepoint and cluster', () {
        for (final (text, span, lane) in [
          ('', 1, null),
          (' ', 1, null),
          ('\u{10eeee}', 1, null),
          ('A', 1, AtlasEntryLane.text),
          ('\u4E00', 2, AtlasEntryLane.text),
          ('\u{30000}', 2, AtlasEntryLane.text),
          ('\u{17000}', 2, AtlasEntryLane.text),
          ('\u{1F600}\uFE0E', 2, AtlasEntryLane.text),
          ('\u{1F600}', 2, AtlasEntryLane.emoji),
          ('\u2764\uFE0F', 1, AtlasEntryLane.emoji),
          ('\u2500', 2, AtlasEntryLane.sprite),
        ]) {
          final glyph = atlas.resolve(
            content: text.runes.length == 1 ? null : text,
            codepoint: text.runes.firstOrNull ?? 0,
            graphemeLength: text.runes.length,
            style: const Style(),
            span: span,
          );
          expect(glyph?.lane, lane, reason: text);
        }
      });

      test('wide emoji and borrowed text keep separate atlas entries', () {
        Glyph resolve({required bool borrowed}) => atlas.resolve(
          content: null,
          codepoint: 0x1F600,
          graphemeLength: 1,
          style: const Style(),
          span: 2,
          borrowedCell: borrowed,
        )!;

        final emoji = resolve(borrowed: false);
        final text = resolve(borrowed: true);
        expect(emoji.lane, AtlasEntryLane.emoji);
        expect(text.lane, AtlasEntryLane.text);
        expect(resolve(borrowed: false), same(emoji));
        expect(resolve(borrowed: true), same(text));
      });
    });
  });
}
