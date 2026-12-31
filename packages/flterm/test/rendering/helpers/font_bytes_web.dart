import 'dart:typed_data';
import 'dart:ui_web' as web;

import 'package:flutter_test/flutter_test.dart' show addTearDown;

Future<Uint8List> readFont(String filename) async {
  final previous = web.TestEnvironment.instance;
  if (previous.forceTestFonts) {
    // Keep the test harness, but let Skwasm shape the requested families.
    web.TestEnvironment.setUp(
      web.TestEnvironment(
        ignorePlatformMessages: previous.ignorePlatformMessages,
        disableFontFallbacks: previous.disableFontFallbacks,
        keepSemanticsDisabledOnUpdate: previous.keepSemanticsDisabledOnUpdate,
        defaultToTestUrlStrategy: previous.defaultToTestUrlStrategy,
      ),
    );
    addTearDown(() => web.TestEnvironment.setUp(previous));
  }
  // The browser test server serves test/ at the origin root.
  final url = Uri.base.resolve('/fixtures/fonts/$filename');
  return Uint8List.sublistView(await web.assetManager.load(url.toString()));
}
