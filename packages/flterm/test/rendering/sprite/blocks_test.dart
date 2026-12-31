import 'dart:ui';

import 'package:flterm/src/rendering/sprite/sprite_face.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FractionalBlock', () {
    group('paint', () {
      test('restores the caller fill color after painting with alpha', () {
        const cell = Rect.fromLTWH(0, 0, 8, 16);
        final recorder = PictureRecorder();
        final canvas = Canvas(recorder);
        addTearDown(() => recorder.endRecording().dispose());
        final paintContext = SpriteContext()..reset();
        const originalColor = Color(0xFF123456);
        paintContext.fill.color = originalColor;

        const FractionalBlock(
          0,
          0,
          1,
          1,
          alpha: 0.5,
        ).paint(canvas, cell, paintContext);

        expect(paintContext.fill.color.toARGB32(), originalColor.toARGB32());
      });
    });
  });
}
