import 'package:libghostty/libghostty.dart';

import '../kitty_png_decoder.dart';

var _installed = false;

/// Installs flterm's default PNG decoder for Kitty graphics.
///
/// Installation is idempotent across terminal sessions.
void installDefaultKittyPngDecoder() {
  if (_installed) return;
  _installed = true;
  LibGhostty.setPngDecoder(decodeKittyPng);
}
