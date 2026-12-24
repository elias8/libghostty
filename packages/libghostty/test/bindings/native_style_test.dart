@Tags(['ffi'])
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:libghostty/src/bindings/native_style.dart';
import 'package:libghostty/src/generated/libghostty.g.dart' as native;
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/color.dart';
import 'package:test/test.dart';

void main() {
  group('readNativeStyle', () {
    test(
      'copies only the tagged colors, independent of the native storage',
      () {
        using((arena) {
          final pointer = arena<native.Style>();
          final nativeStyle = pointer.ref;
          void setColor(native.StyleColor color, int tag) {
            color.tag = tag;
            color.value.rgb
              ..r = 17
              ..g = 35
              ..b = 251;
          }

          const colors = [
            DefaultColor(),
            PaletteColor(17),
            RgbColor(17, 35, 251),
          ];
          for (var foreground = 0; foreground < colors.length; foreground++) {
            for (var background = 0; background < colors.length; background++) {
              for (var underline = 0; underline < colors.length; underline++) {
                setColor(nativeStyle.fg_color, foreground);
                setColor(nativeStyle.bg_color, background);
                setColor(nativeStyle.underline_color, underline);
                final result = readNativeStyle(pointer);
                for (final color in [
                  nativeStyle.fg_color,
                  nativeStyle.bg_color,
                  nativeStyle.underline_color,
                ]) {
                  color.tag = 0;
                  color.value.rgb
                    ..r = 0
                    ..g = 0
                    ..b = 0;
                }
                expect(result.foreground, colors[foreground]);
                expect(result.background, colors[background]);
                expect(
                  result.underlineColor,
                  underline == 0 ? null : colors[underline],
                );
              }
            }
          }
        });
      },
    );

    test(
      'distinguishes explicit black and palette zero from default colors',
      () {
        using((arena) {
          final pointer = arena<native.Style>();
          final nativeStyle = pointer.ref;
          nativeStyle.fg_color.tag = 2;
          nativeStyle.bg_color.tag = 1;
          nativeStyle.underline_color.tag = 2;
          final result = readNativeStyle(pointer);
          expect(result.foreground, const RgbColor(0, 0, 0));
          expect(result.background, const PaletteColor(0));
          expect(result.underlineColor, const RgbColor(0, 0, 0));
          nativeStyle.underline_color.tag = 1;
          expect(
            readNativeStyle(pointer).underlineColor,
            const PaletteColor(0),
          );
          nativeStyle.underline_color.tag = 0;
          expect(readNativeStyle(pointer).underlineColor, isNull);
        });
      },
    );

    test('accepts a style aligned to two bytes', () {
      using((arena) {
        final pointer = (arena<Uint8>(sizeOf<native.Style>() + 2) + 2)
            .cast<native.Style>();
        pointer.ref.fg_color.tag = StyleColorTag.rgb.value;
        pointer.ref.fg_color.value.rgb
          ..r = 255
          ..g = 127
          ..b = 128;
        pointer.ref.flags = (SgrUnderline.curly.value << 8) | 1;
        final style = readNativeStyle(pointer);
        expect(style.foreground, const RgbColor(255, 127, 128));
        expect(style.bold, isTrue);
        expect(style.underline, SgrUnderline.curly);
      });
    });

    test('copies each flag and underline style, ignoring reserved bits', () {
      using((arena) {
        final pointer = arena<native.Style>();
        final nativeStyle = pointer.ref;
        nativeStyle.reserved = 0xabcd;
        for (var i = 0; i < 8; i++) {
          for (final underline in SgrUnderline.values) {
            nativeStyle.flags = 0xf800 | (underline.value << 8) | (1 << i);
            final style = readNativeStyle(pointer);
            expect(
              [
                style.bold,
                style.italic,
                style.faint,
                style.blink,
                style.inverse,
                style.invisible,
                style.strikethrough,
                style.overline,
              ],
              [for (var bit = 0; bit < 8; bit++) bit == i],
            );
            expect(style.underline, underline);
          }
        }
      });
    });
  });
}
