import 'dart:typed_data';

import '../../generated/libghostty_enums.g.dart';
import '../../types/types.dart';
import '../types.dart';

// Both backends read these fields in order, one output slot per field.
const kittyPlacementFields = <KittyGraphicsPlacementData>[
  .imageId,
  .placementId,
  .isVirtual,
  .xOffset,
  .yOffset,
  .sourceX,
  .sourceY,
  .sourceWidth,
  .sourceHeight,
  .columns,
  .rows,
  .z,
];

abstract interface class KittyGraphicsBindings() {
  int? kittyGraphicsAnimationTick(LibGhosttyHandle graphics, int nowMs);
  LibGhosttyHandle? kittyGraphicsGet(LibGhosttyHandle terminal);
  int kittyGraphicsGetGeneration(LibGhosttyHandle graphics);
  void kittyGraphicsGetPlacements(
    LibGhosttyHandle graphics,
    LibGhosttyHandle iterator,
  );

  LibGhosttyHandle? kittyGraphicsImage(LibGhosttyHandle graphics, int imageId);
  int kittyGraphicsImageGetScalar(
    LibGhosttyHandle image,
    KittyGraphicsImageData data,
  );
  int kittyGraphicsImageGetPixelData(
    LibGhosttyHandle image,
    Uint8List destination,
  );

  KittyPlacement kittyGraphicsPlacementGet(
    LibGhosttyHandle iterator,
    LibGhosttyHandle graphics,
    LibGhosttyHandle terminal,
  );
  void kittyGraphicsPlacementIteratorFree(LibGhosttyHandle iterator);
  LibGhosttyHandle kittyGraphicsPlacementIteratorNew();
  void kittyGraphicsPlacementIteratorSetLayer(
    LibGhosttyHandle iterator,
    ImageLayer layer,
  );
  bool kittyGraphicsPlacementNext(LibGhosttyHandle iterator);
}
