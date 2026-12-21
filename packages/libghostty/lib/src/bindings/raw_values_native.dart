extension type const RawCell(int value) {
  factory fromOpaque(Object value) => RawCell(value as int);

  Object get opaque => value;
}

extension type const RawRow(int value) {
  factory fromOpaque(Object value) => RawRow(value as int);

  Object get opaque => value;
}
