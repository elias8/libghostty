import 'dart:ui';

import 'package:flterm/src/rendering/sprite/sprite_face.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('KnockoutComposite', () {
    group('paint', () {
      test('restores the caller colors and blend modes', () {
        const cell = Rect.fromLTWH(0, 0, 8, 16);
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        addTearDown(() => recorder.endRecording().dispose());
        final paintContext = SpriteContext()..reset();
        const fillColor = Color(0xFFABCDEF);
        const strokeColor = Color(0xFFFEDCBA);
        paintContext.fill
          ..color = fillColor
          ..blendMode = BlendMode.plus;
        paintContext.stroke
          ..color = strokeColor
          ..blendMode = BlendMode.screen;

        const KnockoutComposite([
          FractionalBlock(0, 0, 1, 1),
          Circle(0.5, 0.5, 0.25, filled: false),
        ]).paint(canvas, cell, paintContext);

        expect(paintContext.fill.color.toARGB32(), fillColor.toARGB32());
        expect(paintContext.fill.blendMode, BlendMode.plus);
        expect(paintContext.stroke.color.toARGB32(), strokeColor.toARGB32());
        expect(paintContext.stroke.blendMode, BlendMode.screen);
      });
    });
  });
}
