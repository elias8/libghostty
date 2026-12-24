import 'dart:ffi';

import 'wasm/layouts.dart' show PackedCell, WebCells;

typedef PackedCellReader = PackedCell;

const usesNativeCellAddress = true;

@pragma('vm:prefer-inline')
PackedCell readCurrentCell(int address, WebCells? reader, int col) {
  return PackedCell(Pointer<Uint64>.fromAddress(address).value);
}

extension type const RawCell(int value) {
  factory fromOpaque(Object value) => RawCell(value as int);

  Object get opaque => value;
}

extension type const RawRow(int value) {
  factory fromOpaque(Object value) => RawRow(value as int);

  Object get opaque => value;
}
