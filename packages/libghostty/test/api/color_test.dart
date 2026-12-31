import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../helpers/setup.dart';

void main() {
  setUp(() => testEnvironment);

  group('parseColor', () {
    test('parses X11 color names', () {
      final color = parseColor('ForestGreen');
      expect(color, const RgbColor(34, 139, 34));
    });

    test('ignores surrounding spaces and tabs', () {
      final color = parseColor('\t ForestGreen \t');
      expect(color, const RgbColor(34, 139, 34));
    });

    test('throws for invalid color values', () {
      expect(
        () => parseColor('not-a-color'),
        throwsA(isA<InvalidValueException>()),
      );
    });
  });

  test(
    'parseX11ColorName and x11ColorNames agree on aliases, not hex values',
    () {
      const green = RgbColor(0, 250, 154);
      expect(parseX11ColorName('  MEDIUMSPRINGGREEN\t'), green);
      expect(parseX11ColorName('medium spring green'), green);
      expect(
        () => parseX11ColorName('#00fa9a'),
        throwsA(isA<InvalidValueException>()),
      );
      expect(
        x11ColorNames(),
        containsAll(const [
          X11ColorName(name: 'MediumSpringGreen', color: green),
          X11ColorName(name: 'medium spring green', color: green),
        ]),
      );
    },
  );

  group('parsePaletteEntry', () {
    test('returns index and color', () {
      final entry = parsePaletteEntry('0x10=#282c34');
      expect(entry.index, 16);
      expect(entry.color, const RgbColor(40, 44, 52));
    });

    test('accepts surrounding spaces and tabs', () {
      final entry = parsePaletteEntry('\t 0b10000 = ForestGreen \t');
      expect(entry.index, 16);
      expect(entry.color, const RgbColor(34, 139, 34));
    });
  });

  test('defaultColorPalette contains the xterm cube and grayscale ramp', () {
    final palette = defaultColorPalette();
    expect(palette, hasLength(256));
    expect(palette[16], const RgbColor(0, 0, 0));
    expect(palette[196], const RgbColor(255, 0, 0));
    expect(palette[231], const RgbColor(255, 255, 255));
    expect(palette[232], const RgbColor(8, 8, 8));
    expect(palette[255], const RgbColor(238, 238, 238));
  });

  test('colorContrast reports maximum contrast for black and white', () {
    final contrast = colorContrast(
      const RgbColor(0, 0, 0),
      const RgbColor(255, 255, 255),
    );
    expect(contrast, closeTo(21, 0.001));
  });

  test(
    'generateColorPalette preserves skipped entries at high mask indices',
    () {
      final base = List.generate(
        256,
        (index) => RgbColor(index, (index * 3) % 256, 255 - index),
      );

      const skip = {31, 32, 63, 64, 127, 128, 191, 192, 255};
      final palette = generateColorPalette(
        base: base,
        skip: skip,
        background: const RgbColor(0, 0, 0),
        foreground: const RgbColor(255, 255, 255),
      );

      expect(palette.take(16), base.take(16));
      for (final index in skip) {
        expect(palette[index], base[index], reason: 'Skipped index $index');
      }
      // Non-skipped grayscale entries must still be interpolated.
      expect(palette[254], isNot(base[254]));
    },
  );
}
