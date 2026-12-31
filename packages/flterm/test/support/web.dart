import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart' show setUpAll;
import 'package:libghostty/libghostty.dart' show initializeForWeb;

void setUpWebTerminal() {
  if (kIsWeb) {
    setUpAll(
      () => initializeForWeb(
        Uri.parse('/packages/libghostty/src/wasm/libghostty.wasm'),
      ),
    );
  }
}
