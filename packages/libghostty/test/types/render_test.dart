import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('RenderStateCursor', () {
    RenderStateCursor create({int viewportY = 5, bool visible = true}) =>
        RenderStateCursor(
          viewportHasValue: true,
          viewportX: 10,
          viewportY: viewportY,
          visible: visible,
          visualStyle: .bar,
        );

    test('retains viewport presence independently of its coordinates', () {
      const absent = RenderStateCursor();
      final present = absent.copyWith(viewportHasValue: true);

      expect(absent.viewportHasValue, isFalse);
      expect(present.viewportHasValue, isTrue);
      expect((present.viewportX, present.viewportY), (0, 0));
      expect(
        absent.copyWith(viewportX: 10, viewportY: 5).viewportHasValue,
        isFalse,
      );
    });

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(viewportY: 6)));
      expect(value, isNot(create(visible: false)));
    });

    group('copyWith', () {
      test('preserves geometry when changing cursor shape', () {
        final cursor = create();
        for (final shape in const [
          CursorStyle.block,
          CursorStyle.underline,
          CursorStyle.bar,
          CursorStyle.blockHollow,
        ]) {
          final changed = cursor.copyWith(visualStyle: shape);
          expect(changed.visualStyle, shape);
          expect(changed.viewportHasValue, isTrue);
          expect((changed.viewportX, changed.viewportY), (10, 5));
        }
      });

      test('overrides selected fields', () {
        const cursor = RenderStateCursor(
          viewportHasValue: true,
          viewportX: 10,
          viewportY: 5,
          visualStyle: .bar,
        );

        final moved = cursor.copyWith(viewportX: 11, viewportY: 6);

        expect(moved.viewportX, 11);
        expect(moved.viewportY, 6);
        expect(moved.visualStyle, CursorStyle.bar);
        expect(moved.visible, isTrue);
      });
    });
  });

  group('Style', () {
    Style create({bool bold = true}) =>
        Style(bold: bold, foreground: const RgbColor(1, 2, 3));

    test('initializes default state', () {
      const style = Style();

      expect(style.bold, isFalse);
      expect(style.italic, isFalse);
      expect(style.faint, isFalse);
      expect(style.blink, isFalse);
      expect(style.inverse, isFalse);
      expect(style.overline, isFalse);
      expect(style.invisible, isFalse);
      expect(style.strikethrough, isFalse);
      expect(style.foreground, isA<DefaultColor>());
      expect(style.background, isA<DefaultColor>());
      expect(style.underlineColor, isNull);
      expect(style.underline, SgrUnderline.none);
    });

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(bold: false)));
    });
  });

  group('SgrAttribute', () {
    test('stores optional fields', () {
      const unknown = SgrAttribute(
        tag: SgrAttributeTag.unknown,
        unknownFull: [1, 2],
        unknownPartial: [3],
      );
      expect(unknown.unknownFull, [1, 2]);
      expect(unknown.unknownPartial, [3]);

      const color = SgrAttribute(
        tag: SgrAttributeTag.directColorFg,
        color: RgbColor(255, 128, 64),
      );
      expect(color.color, const RgbColor(255, 128, 64));

      const palette = SgrAttribute(tag: SgrAttributeTag.fg8, paletteIndex: 5);
      expect(palette.paletteIndex, 5);

      const underline = SgrAttribute(
        tag: SgrAttributeTag.underline,
        underlineStyle: SgrUnderline.curly,
      );
      expect(underline.underlineStyle, SgrUnderline.curly);
    });
  });
}
