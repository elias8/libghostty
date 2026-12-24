import 'dart:ffi';
import 'dart:typed_data';

import '../generated/libghostty.g.dart' as native;
import '../types/render.dart';
import 'style.dart';

CellStyleWords copyNativeStyleBytes(
  Pointer<native.Style> style,
  CellStyleWords out,
) {
  // The ABI only requires two-byte alignment. The flags are host-endian.
  final bytes = ByteData.sublistView(
    style.cast<Uint8>().asTypedList(sizeOf<native.Style>()),
  );
  return out..set(
    bytes.getUint32(0, Endian.little),
    bytes.getUint32(4, Endian.little),
    bytes.getUint32(8, Endian.little),
    bytes.getUint16(12, Endian.host),
  );
}

/// Ghostty fixes the layout of GhosttyStyle at 16 bytes in vt/style.h.
Style readNativeStyle(Pointer<native.Style> style) {
  if (Endian.host == Endian.little && style.address & 3 == 0) {
    final words = style.cast<Uint32>();
    return readStyleWords(words[0], words[1], words[2], words[3]);
  }

  return copyNativeStyleBytes(style, CellStyleWords()).value;
}
