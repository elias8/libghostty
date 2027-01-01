import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<Uint8List> capturePixels(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  final pixels = await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      return Uint8List.sublistView((await image.toByteData())!);
    } finally {
      image.dispose();
    }
  });
  return pixels!;
}

bool containsRgba(Uint8List pixels, int red, int green, int blue, int alpha) {
  for (var index = 0; index + 3 < pixels.length; index += 4) {
    if (pixels[index] == red &&
        pixels[index + 1] == green &&
        pixels[index + 2] == blue &&
        pixels[index + 3] == alpha) {
      return true;
    }
  }
  return false;
}
