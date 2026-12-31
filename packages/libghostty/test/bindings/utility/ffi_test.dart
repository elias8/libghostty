@Tags(['ffi'])
library;

import 'package:libghostty/src/bindings/utility/ffi.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/color.dart';
import 'package:test/test.dart';

void main() {
  group('FfiUtilityBindings', () {
    const bindings = FfiUtilityBindings();

    test('colorPaletteDefault returns the native 256-color palette', () {
      final palette = bindings.colorPaletteDefault();

      expect(palette, hasLength(256));
      expect(palette[196], const RgbColor(255, 0, 0));
      expect(palette[255], const RgbColor(238, 238, 238));
    });

    test('colorParse decodes RGB channels', () {
      expect(bindings.colorParse('#102030'), const RgbColor(16, 32, 48));
    });

    test('unicodeCodepointWidth counts a wide character as two columns', () {
      expect(bindings.unicodeCodepointWidth('界'.runes.single), 2);
    });

    test('unicodeGraphemeWidth returns consumed codepoints and columns', () {
      expect(bindings.unicodeGraphemeWidth('A'.runes.toList()), (
        consumed: 1,
        width: 1,
      ));
    });

    test('pasteEncode wraps bracketed text in terminal delimiters', () {
      expect(
        bindings.pasteEncode('hello', bracketed: true),
        '\x1b[200~hello\x1b[201~'.codeUnits,
      );
    });

    test('sizeReportEncode reports rows before columns', () {
      expect(
        bindings.sizeReportEncode(SizeReportStyle.csi18T, 24, 80, 9, 18),
        '\x1b[8;24;80t',
      );
    });
  });
}
