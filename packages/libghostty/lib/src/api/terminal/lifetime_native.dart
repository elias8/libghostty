import 'dart:ffi' show Finalizable, Size, sizeOf;

const keepsDereferencedTargetsAliveForJob = false;
final has32BitSize = sizeOf<Size>() == 4;

typedef NativeFinalizable = Finalizable;
