import 'dart:typed_data';

import '../../types/render.dart';
import '../style.dart';
import 'layouts.dart';

/// Copies a GhosttyStyle from the current Wasm memory view.
Style readWasmStyle(ByteData bytes, Layouts layout, int address) =>
    copyWasmStyle(bytes, layout, address, CellStyleWords()).value;

CellStyleWords copyWasmStyle(
  ByteData bytes,
  Layouts layout,
  int address,
  CellStyleWords out,
) => out
  ..set(
    bytes.getUint32(address + layout.styleFg, Endian.little),
    bytes.getUint32(address + layout.styleBg, Endian.little),
    bytes.getUint32(address + layout.styleUnderlineColor, Endian.little),
    bytes.getUint16(address + layout.styleFlags, Endian.little),
  );
