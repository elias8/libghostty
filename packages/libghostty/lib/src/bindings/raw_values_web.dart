import 'dart:js_interop';

import 'wasm/layouts.dart' show WebCells;

typedef PackedCellReader = WebCells;

const usesNativeCellAddress = false;

@pragma('wasm:prefer-inline')
WebCells readCurrentCell(int address, WebCells? reader, int col) =>
    reader!..select(address, col);

extension type RawCell(JSBigInt value) {
  factory fromOpaque(Object value) => RawCell(value as JSBigInt);

  Object get opaque => value;
}

extension type RawRow(JSBigInt value) {
  factory fromOpaque(Object value) => RawRow(value as JSBigInt);

  Object get opaque => value;
}
