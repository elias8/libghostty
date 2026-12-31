import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('RgbColor', () {
    test('packs components as opaque ARGB', () {
      const color = RgbColor(10, 20, 30);
      expect(color.r, 10);
      expect(color.g, 20);
      expect(color.b, 30);
      expect(color.toArgb32, 0xff0a141e);
    });

    test('compares components', () {
      RgbColor color(int blue) => RgbColor(100, 150, blue);
      final a = color(200);
      final b = color(200);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(const RgbColor(101, 150, 200)));
      expect(a, isNot(const RgbColor(100, 151, 200)));
      expect(a, isNot(color(201)));
    });

    test('formats RGB components as a string', () {
      const color = RgbColor(10, 20, 30);
      expect(color.toString(), 'RgbColor(10, 20, 30)');
    });
  });

  group('NamedColor', () {
    test('return ANSI color indices', () {
      expect(const NamedColor.black(), 0);
      expect(const NamedColor.red(), 1);
      expect(const NamedColor.green(), 2);
      expect(const NamedColor.yellow(), 3);
      expect(const NamedColor.blue(), 4);
      expect(const NamedColor.magenta(), 5);
      expect(const NamedColor.cyan(), 6);
      expect(const NamedColor.white(), 7);
    });

    test('return bright ANSI color indices', () {
      expect(const NamedColor.brightBlack(), 8);
      expect(const NamedColor.brightRed(), 9);
      expect(const NamedColor.brightGreen(), 10);
      expect(const NamedColor.brightYellow(), 11);
      expect(const NamedColor.brightBlue(), 12);
      expect(const NamedColor.brightMagenta(), 13);
      expect(const NamedColor.brightCyan(), 14);
      expect(const NamedColor.brightWhite(), 15);
    });
  });
}
