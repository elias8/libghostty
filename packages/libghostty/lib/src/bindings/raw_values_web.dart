import 'dart:js_interop';

extension type RawCell(JSBigInt value) {
  factory fromOpaque(Object value) => RawCell(value as JSBigInt);

  Object get opaque => value;
}

extension type RawRow(JSBigInt value) {
  factory fromOpaque(Object value) => RawRow(value as JSBigInt);

  Object get opaque => value;
}
