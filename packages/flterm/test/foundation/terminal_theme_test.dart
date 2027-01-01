import 'package:flterm/flterm.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/web.dart';

void main() {
  setUpWebTerminal();

  group('CursorTheme', () {
    group('constructor', () {
      test('uses default values', () {
        const cursor = CursorTheme();

        expect(cursor.shape, CursorStyle.block);
        expect(cursor.color, isNull);
        expect(cursor.blinkInterval, const Duration(milliseconds: 600));
        expect(cursor.opacity, 1.0);
      });

      test('stores custom values', () {
        const cursor = CursorTheme(
          shape: CursorStyle.bar,
          color: DynamicColor.fixed(Color(0xFFFF0000)),
          textColor: DynamicColor.cellBackground(),
          blinkInterval: Duration(milliseconds: 500),
          opacity: 0.7,
        );

        expect(cursor.shape, CursorStyle.bar);
        expect(cursor.color, const DynamicColor.fixed(Color(0xFFFF0000)));
        expect(cursor.textColor, const DynamicColor.cellBackground());
        expect(cursor.blinkInterval, const Duration(milliseconds: 500));
        expect(cursor.opacity, 0.7);
      });
    });

    group('equality', () {
      test('compares cursor themes by value', () {
        const a = CursorTheme();
        final b = CursorTheme(shape: a.shape);

        expect(a, equals(b));
        expect(a.hashCode, b.hashCode);
        expect(a, isNot(equals(const CursorTheme(shape: CursorStyle.bar))));
        expect(a, isNot(equals(const CursorTheme(opacity: 0.5))));
        expect(
          a,
          isNot(
            equals(const CursorTheme(textColor: DynamicColor.cellBackground())),
          ),
        );
      });
    });

    group('lerp', () {
      test('returns endpoints at boundaries', () {
        const a = CursorTheme(
          color: DynamicColor.fixed(Color(0xFF000000)),
          blinkInterval: Duration(milliseconds: 400),
          opacity: 0.2,
        );
        const b = CursorTheme(
          shape: CursorStyle.bar,
          color: DynamicColor.fixed(Color(0xFFFFFFFF)),
          blinkInterval: Duration(milliseconds: 800),
          opacity: 0.8,
        );

        final at0 = CursorTheme.lerp(a, b, 0.0)!;
        expect(at0.shape, CursorStyle.block);
        expect(at0.blinkInterval, const Duration(milliseconds: 400));
        expect(at0.opacity, 0.2);

        final at1 = CursorTheme.lerp(a, b, 1.0)!;
        expect(at1.shape, CursorStyle.bar);
        expect(at1.blinkInterval, const Duration(milliseconds: 800));
        expect(at1.opacity, 0.8);
      });

      test('interpolates opacity and snaps shape at midpoint', () {
        const a = CursorTheme(opacity: 0.0);
        const b = CursorTheme(shape: CursorStyle.bar);

        final mid = CursorTheme.lerp(a, b, 0.5)!;

        expect(mid.opacity, 0.5);
        expect(CursorTheme.lerp(a, b, 0.49)!.shape, CursorStyle.block);
        expect(CursorTheme.lerp(a, b, 0.5)!.shape, CursorStyle.bar);
      });

      test('returns nullable endpoints at boundaries', () {
        const a = CursorTheme();

        expect(CursorTheme.lerp(a, null, 0.0), a);
        expect(CursorTheme.lerp(a, null, 1.0), isNull);
        expect(CursorTheme.lerp(null, a, 0.0), isNull);
        expect(CursorTheme.lerp(null, a, 1.0), a);
      });
    });
  });

  group('SelectionTheme', () {
    test('defaults: null background and foreground', () {
      const theme = SelectionTheme();
      expect(theme.background, isNull);
      expect(theme.foreground, isNull);
    });

    test('stores custom values', () {
      const theme = SelectionTheme(
        background: DynamicColor.fixed(Color(0xFF112233)),
        foreground: DynamicColor.cellBackground(),
      );
      expect(theme.background, const DynamicColor.fixed(Color(0xFF112233)));
      expect(theme.foreground, const DynamicColor.cellBackground());
    });

    test('equality and hashCode', () {
      const a = SelectionTheme();
      final b = SelectionTheme(foreground: a.foreground);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          equals(
            const SelectionTheme(
              background: DynamicColor.fixed(Color(0xFFFF0000)),
            ),
          ),
        ),
      );
      expect(
        a,
        isNot(
          equals(
            const SelectionTheme(
              foreground: DynamicColor.fixed(Color(0xFF00FF00)),
            ),
          ),
        ),
      );
    });

    test('lerp at boundaries returns endpoints', () {
      const a = SelectionTheme(
        background: DynamicColor.fixed(Color(0xFF000000)),
      );
      const b = SelectionTheme(
        background: DynamicColor.fixed(Color(0xFFFFFFFF)),
      );
      expect(SelectionTheme.lerp(a, b, 0.0), a);
      expect(SelectionTheme.lerp(a, b, 1.0), b);
    });

    test('lerp snaps background at midpoint', () {
      const a = SelectionTheme(
        background: DynamicColor.fixed(Color(0xFF000000)),
      );
      const b = SelectionTheme(background: DynamicColor.cellForeground());
      expect(SelectionTheme.lerp(a, b, 0.49)!.background, a.background);
      expect(SelectionTheme.lerp(a, b, 0.5)!.background, b.background);
    });

    test('lerp with null returns other at boundary', () {
      const a = SelectionTheme();
      expect(SelectionTheme.lerp(a, null, 0.0), a);
      expect(SelectionTheme.lerp(a, null, 1.0), isNull);
      expect(SelectionTheme.lerp(null, a, 0.0), isNull);
      expect(SelectionTheme.lerp(null, a, 1.0), a);
    });
  });

  group('SearchTheme', () {
    test('distinguishes matches from the selected match by default', () {
      const theme = SearchTheme();

      expect(theme.match, isNot(theme.selectedMatch));
      expect(theme.match.background, isNotNull);
      expect(theme.selectedMatch.background, isNotNull);
    });
  });

  group('HyperlinkStyle', () {
    test('defaults: no underline, no colors', () {
      const style = HyperlinkStyle();
      expect(style.underline, SgrUnderline.none);
      expect(style.underlineColor, isNull);
      expect(style.textColor, isNull);
    });

    test('stores custom values', () {
      const style = HyperlinkStyle(
        underline: SgrUnderline.single,
        underlineColor: Color(0xFF00FF00),
        textColor: Color(0xFF0000FF),
      );
      expect(style.underline, SgrUnderline.single);
      expect(style.underlineColor, const Color(0xFF00FF00));
      expect(style.textColor, const Color(0xFF0000FF));
    });

    test('equality compares all fields', () {
      const a = HyperlinkStyle();
      final b = HyperlinkStyle(underline: a.underline);
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(equals(const HyperlinkStyle(underline: SgrUnderline.single))),
      );
      expect(
        a,
        isNot(equals(const HyperlinkStyle(underlineColor: Color(0xFFFF0000)))),
      );
      expect(
        a,
        isNot(equals(const HyperlinkStyle(textColor: Color(0xFFFF0000)))),
      );
    });

    test('lerp snaps underline at midpoint', () {
      const a = HyperlinkStyle();
      const b = HyperlinkStyle(underline: SgrUnderline.single);
      expect(HyperlinkStyle.lerp(a, b, 0.49)!.underline, SgrUnderline.none);
      expect(HyperlinkStyle.lerp(a, b, 0.5)!.underline, SgrUnderline.single);
    });

    test('lerp interpolates colors', () {
      const a = HyperlinkStyle(textColor: Color(0xFF000000));
      const b = HyperlinkStyle(textColor: Color(0xFFFFFFFF));
      final mid = HyperlinkStyle.lerp(a, b, 0.5)!;
      expect(mid.textColor, isNot(equals(a.textColor)));
      expect(mid.textColor, isNot(equals(b.textColor)));
    });

    test('lerp with null returns other at boundary', () {
      const a = HyperlinkStyle();
      expect(HyperlinkStyle.lerp(a, null, 0.0), a);
      expect(HyperlinkStyle.lerp(a, null, 1.0), isNull);
      expect(HyperlinkStyle.lerp(null, a, 0.0), isNull);
      expect(HyperlinkStyle.lerp(null, a, 1.0), a);
    });
  });

  group('HyperlinkTheme', () {
    test('defaults: idle plain, highlighted single underline', () {
      const theme = HyperlinkTheme();
      expect(theme.idle.underline, SgrUnderline.none);
      expect(theme.idle.textColor, isNull);
      expect(theme.highlighted.underline, SgrUnderline.single);
      expect(theme.highlighted.textColor, isNull);
    });

    test('equality and hashCode', () {
      const a = HyperlinkTheme();
      final b = HyperlinkTheme(idle: a.idle);
      const c = HyperlinkTheme(highlighted: HyperlinkStyle());
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });

    test('lerp with null returns other at boundary', () {
      const a = HyperlinkTheme();
      expect(HyperlinkTheme.lerp(a, null, 0.0), a);
      expect(HyperlinkTheme.lerp(a, null, 1.0), isNull);
      expect(HyperlinkTheme.lerp(null, a, 0.0), isNull);
      expect(HyperlinkTheme.lerp(null, a, 1.0), a);
    });
  });

  group('TerminalTheme', () {
    test(
      'dark and light presets have opaque colors with opposite contrast',
      () {
        final dark = TerminalTheme.dark();
        final light = TerminalTheme.light();

        for (final theme in [dark, light]) {
          expect(theme.foreground.a, 1.0);
          expect(theme.background.a, 1.0);
        }
        expect(
          dark.background.computeLuminance(),
          lessThan(dark.foreground.computeLuminance()),
        );
        expect(
          light.background.computeLuminance(),
          greaterThan(light.foreground.computeLuminance()),
        );
        expect(dark.foreground, isNot(equals(light.foreground)));
        expect(dark.background, isNot(equals(light.background)));
        expect(dark, isNot(equals(light)));
      },
    );

    test('owns an immutable snapshot of fallback font families', () {
      final families = ['Menlo'];
      final theme = TerminalTheme.dark().copyWith(fontFamilyFallback: families);
      families.clear();
      expect(theme.fontFamilyFallback, ['Menlo']);
      expect(theme.fontFamilyFallback.clear, throwsUnsupportedError);
    });

    test('defaults: boldIsBright, faintOpacity, '
        'fontFamilyFallback', () {
      final theme = TerminalTheme.dark();
      expect(theme.boldIsBright, isFalse);
      expect(theme.boldColor, isNull);
      expect(theme.faintOpacity, 0.5);
      expect(theme.fontFamilyFallback, isNotEmpty);
      expect(theme.selection, const SelectionTheme());
      expect(theme.search, const SearchTheme());
    });

    test('prioritizes the proportional Nerd Symbols fallback', () {
      final theme = TerminalTheme.dark();

      expect(theme.fontFamilyFallback.first, 'Symbols Nerd Font');
    });

    test('defaults: fully opaque background, per-cell opacity off', () {
      final theme = TerminalTheme.dark();
      expect(theme.backgroundOpacity, 1.0);
      expect(theme.applyOpacityToCellBackgrounds, isFalse);
    });

    test('backgroundOpacity must be in [0.0, 1.0]', () {
      final palette = ColorPalette(
        ansiColors: List.filled(16, const Color(0xFF000000)),
        background: const Color(0xFF000000),
        foreground: const Color(0xFFFFFFFF),
      );
      expect(
        () => TerminalTheme(palette: palette, backgroundOpacity: -0.1),
        throwsAssertionError,
      );
      expect(
        () => TerminalTheme(palette: palette, backgroundOpacity: 1.1),
        throwsAssertionError,
      );
    });

    test('independently created preset palettes interpolate their colors', () {
      for (final preset in [TerminalTheme.dark, TerminalTheme.light]) {
        final a = preset().palette;
        final b = preset().palette;
        final interpolated = ColorPalette.lerp(a, b, 0.2)!;

        for (var i = 0; i < 256; i++) {
          expect(interpolated[i], Color.lerp(a[i], b[i], 0.2));
        }
      }
    });

    test('equality compares all fields', () {
      final a = TerminalTheme.dark();
      final b = TerminalTheme.dark();
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          equals(
            a.copyWith(
              palette: a.palette.copyWith(foreground: const Color(0xFFFFFFFF)),
            ),
          ),
        ),
      );
      expect(a, isNot(equals(a.copyWith(boldIsBright: true))));
      expect(a, isNot(equals(a.copyWith(boldColor: const Color(0xFF123456)))));
      expect(a, isNot(equals(a.copyWith(faintOpacity: 0.3))));
      expect(a, isNot(equals(a.copyWith(fontFamilyFallback: ['Menlo']))));
      expect(a, isNot(equals(a.copyWith(backgroundOpacity: 0.5))));
      expect(a, isNot(equals(a.copyWith(applyOpacityToCellBackgrounds: true))));
      expect(
        a,
        isNot(
          equals(
            a.copyWith(
              selection: const SelectionTheme(
                background: DynamicColor.fixed(Color(0xFFFF0000)),
              ),
            ),
          ),
        ),
      );
    });

    test('copyWith replaces fields and preserves the rest', () {
      final original = TerminalTheme.dark();
      final modified = original.copyWith(
        palette: original.palette.copyWith(foreground: const Color(0xFFFFFFFF)),
        boldIsBright: true,
        faintOpacity: 0.3,
        fontFamily: 'Fira Code',
        fontFamilyFallback: const ['Fira Code', 'Menlo'],
        selection: const SelectionTheme(
          foreground: DynamicColor.fixed(Color(0xFF000000)),
        ),
      );
      expect(modified.foreground, const Color(0xFFFFFFFF));
      expect(modified.boldIsBright, isTrue);
      expect(modified.faintOpacity, 0.3);
      expect(modified.fontFamilyFallback, ['Fira Code', 'Menlo']);
      expect(modified.background, original.background);
    });

    test('copyWith without palette reuses the same instance', () {
      final original = TerminalTheme.dark();
      final modified = original.copyWith(
        cursor: const CursorTheme(shape: CursorStyle.bar),
        hyperlink: const HyperlinkTheme(),
      );
      expect(identical(modified.palette, original.palette), isTrue);
    });

    test('background and foreground delegate to palette', () {
      final theme = TerminalTheme.dark();
      expect(theme.background, theme.palette.background);
      expect(theme.foreground, theme.palette.foreground);
    });

    test('lerp at boundaries returns endpoints', () {
      final dark = TerminalTheme.dark();
      final light = TerminalTheme.light();
      expect(TerminalTheme.lerp(dark, light, 0.0), dark);
      expect(TerminalTheme.lerp(dark, light, 1.0), light);
    });

    test('lerp restores absent bold and link color overrides at endpoints', () {
      final plain = TerminalTheme.dark();
      final styled = plain.copyWith(
        boldColor: const Color(0xFF112233),
        hyperlink: const HyperlinkTheme(
          idle: HyperlinkStyle(textColor: Color(0xFF112233)),
        ),
      );
      expect(TerminalTheme.lerp(plain, styled, 0), plain);
      expect(TerminalTheme.lerp(styled, plain, 1), plain);
      expect(
        HyperlinkTheme.lerp(styled.hyperlink, plain.hyperlink, 1),
        plain.hyperlink,
      );
    });

    test('lerp at midpoint produces intermediate values', () {
      final dark = TerminalTheme.dark();
      final light = TerminalTheme.light();
      final mid = TerminalTheme.lerp(dark, light, 0.5)!;
      expect(mid.foreground, isNot(equals(dark.foreground)));
      expect(mid.foreground, isNot(equals(light.foreground)));
      expect(mid.background, isNot(equals(dark.background)));
      expect(mid.background, isNot(equals(light.background)));
    });

    test('lerp interpolates continuous fields', () {
      final a = TerminalTheme.dark().copyWith(
        faintOpacity: 0.0,
        backgroundOpacity: 0.0,
      );
      final b = TerminalTheme.dark().copyWith(
        faintOpacity: 1.0,
        backgroundOpacity: 1.0,
      );
      final mid = TerminalTheme.lerp(a, b, 0.5)!;
      expect(mid.faintOpacity, 0.5);
      expect(mid.backgroundOpacity, 0.5);
    });

    test('lerp snaps discrete fields at midpoint', () {
      final a = TerminalTheme.dark().copyWith(
        boldIsBright: true,
        fontFamily: 'Menlo',
        fontFamilyFallback: ['Menlo'],
      );
      final b = TerminalTheme.dark().copyWith(
        boldIsBright: false,
        fontFamily: 'Consolas',
        fontFamilyFallback: ['Consolas'],
      );
      expect(TerminalTheme.lerp(a, b, 0.49)!.boldIsBright, isTrue);
      expect(TerminalTheme.lerp(a, b, 0.5)!.boldIsBright, isFalse);
      expect(TerminalTheme.lerp(a, b, 0.49)!.fontFamily, 'Menlo');
      expect(TerminalTheme.lerp(a, b, 0.5)!.fontFamily, 'Consolas');
      expect(TerminalTheme.lerp(a, b, 0.49)!.fontFamilyFallback, ['Menlo']);
      expect(TerminalTheme.lerp(a, b, 0.5)!.fontFamilyFallback, ['Consolas']);

      final c = TerminalTheme.dark().copyWith(
        applyOpacityToCellBackgrounds: false,
      );
      final d = TerminalTheme.dark().copyWith(
        applyOpacityToCellBackgrounds: true,
      );
      expect(
        TerminalTheme.lerp(c, d, 0.49)!.applyOpacityToCellBackgrounds,
        isFalse,
      );
      expect(
        TerminalTheme.lerp(c, d, 0.5)!.applyOpacityToCellBackgrounds,
        isTrue,
      );
    });

    test('lerp with null returns other at boundary', () {
      final theme = TerminalTheme.dark();
      expect(TerminalTheme.lerp(theme, null, 0.0), theme);
      expect(TerminalTheme.lerp(theme, null, 1.0), isNull);
      expect(TerminalTheme.lerp(null, theme, 0.0), isNull);
      expect(TerminalTheme.lerp(null, theme, 1.0), theme);
    });
  });
}
