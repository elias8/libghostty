import 'dart:typed_data';

import 'package:image/image.dart' show decodePng;
import 'package:libghostty/libghostty.dart';

/// Decodes PNG [bytes] into RGBA pixels for Kitty graphics.
///
/// Register this function once, before a terminal receives its first image.
/// On the web, await [initializeForWeb] with the WASI build first.
///
/// ```dart
/// LibGhostty.setPngDecoder(decodeKittyPng);
/// ```
///
/// Registration replaces any existing decoder. Creating or disposing a
/// `TerminalView` leaves it unchanged. Call [LibGhostty.clearPngDecoder] when
/// your app no longer needs it.
///
/// The decoder can return null or throw for invalid data. When registered
/// with [LibGhostty.setPngDecoder], both outcomes reject the image.
DecodedImage? decodeKittyPng(Uint8List bytes) {
  final decoded = decodePng(bytes);
  if (decoded == null) return null;
  final rgba = decoded.convert(format: .uint8, numChannels: 4);
  return DecodedImage(
    width: rgba.width,
    height: rgba.height,
    rgba: rgba.toUint8List(),
  );
}
