import 'dart:ffi' show Finalizable, Size, sizeOf;

final has32BitSize = sizeOf<Size>() == 4;

typedef NativeFinalizable = Finalizable;
