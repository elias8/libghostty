part of 'terminal.dart';

/// Images and placements on the terminal's active screen.
///
/// Call [KittyGraphics.of] to read the current screen. After changing the
/// [Terminal] or calling [SnapshotDecoder.next], get a new reference before
/// reading images or placements. A stale reference throws [StateError].
///
/// To receive images, set [Terminal.kittyImageStorageLimit] to a positive
/// byte count. Register a `LibGhostty.setPngDecoder` callback for PNG images.
///
/// Use [RenderState.kittyPlacements] to draw the rectangles from a frame.
/// Use [placements] to inspect the placement requests in storage.
///
/// ```dart
/// Uint8List? readRgba(KittyGraphics kitty, RenderedKittyPlacement placement) {
///   final image = kitty.image(placement.imageId);
///   if (image == null || image.generation != placement.imageGeneration) {
///     return null;
///   }
///   if (image.format != KittyImageFormat.rgba) return null;
///   final pixels = Uint8List(image.expectedByteLength);
///   try {
///     image.copyPixelDataInto(pixels);
///   } on NoValueException {
///     return null; // Snapshot pixels are still pending.
///   }
///   return pixels;
/// }
/// ```
@immutable
final class const KittyGraphics._(
  final LibGhosttyHandle _handle,
  final Terminal _terminal,
  final int _generation,
) {
  /// Identifies the last change to the stored images or their placements.
  ///
  /// If the value stays the same, you can reuse the image data. Scrolling
  /// and resizing can still move placements, so refresh their geometry with
  /// [placements] when the viewport changes.
  ///
  /// Values increase across the process. Zero means storage has never changed.
  int get generation =>
      bindings.kittyGraphics.kittyGraphicsGetGeneration(_requireHandle());

  /// Returns the image with [imageId], or null if it isn't stored.
  ///
  /// Read or copy its pixels before changing the terminal. Throws
  /// [RangeError] if [imageId] is outside the unsigned 32-bit range.
  KittyImage? image(int imageId) {
    final handle = bindings.kittyGraphics.kittyGraphicsImage(
      _requireHandle(),
      RangeError.checkValueInInterval(imageId, 0, 0xffffffff, 'imageId'),
    );
    if (handle == null) return null;
    return KittyImage._(handle, _terminal, _generation, _terminal._imageTick);
  }

  /// Returns stored placements in [layer], or in all layers if omitted.
  ///
  /// Virtual placements have no position in storage. For their resolved
  /// rectangles, use [RenderState.kittyPlacements].
  ///
  /// Each [KittyPlacement] keeps its position and size at the time of the
  /// call. To read pixels after a terminal change, use [KittyGraphics.of]
  /// again and look up the image by [KittyPlacement.imageId].
  ///
  /// Throws [OutOfMemoryException] if the iterator allocation fails.
  List<KittyPlacement> placements({ImageLayer? layer}) {
    final handle = _requireHandle();
    final iterator = bindings.kittyGraphics.kittyGraphicsPlacementIteratorNew();
    try {
      bindings.kittyGraphics.kittyGraphicsGetPlacements(handle, iterator);
      if (layer != null) {
        bindings.kittyGraphics.kittyGraphicsPlacementIteratorSetLayer(
          iterator,
          layer,
        );
      }
      final out = <KittyPlacement>[];
      while (bindings.kittyGraphics.kittyGraphicsPlacementNext(iterator)) {
        out.add(
          bindings.kittyGraphics.kittyGraphicsPlacementGet(
            iterator,
            handle,
            _terminal._handle,
          ),
        );
      }
      return out;
    } finally {
      bindings.kittyGraphics.kittyGraphicsPlacementIteratorFree(iterator);
    }
  }

  LibGhosttyHandle _requireHandle() {
    _terminal._checkGeneration(_generation);
    return _handle;
  }

  /// Returns image storage for the active screen of [terminal].
  ///
  /// Returns null if the loaded library was built without Kitty graphics.
  static KittyGraphics? of(Terminal terminal) {
    final handle = bindings.kittyGraphics.kittyGraphicsGet(
      terminal._requireHandle(),
    );
    return handle == null
        ? null
        : KittyGraphics._(handle, terminal, terminal._generation);
  }
}

/// A Kitty image in the terminal's current image storage.
///
/// Accessing an image after a terminal change or [Terminal.tickKittyAnimations]
/// throws [StateError]. Look it up again through [KittyGraphics.of] and
/// [KittyGraphics.image], or use [copyPixelDataInto] before the change to
/// keep a copy of the pixels.
@immutable
final class const KittyImage._(
  final LibGhosttyHandle _handle,
  final Terminal _owner,
  final int _generation,
  final int _imageTick,
) {
  /// Compression of the stored pixel data.
  KittyImageCompression get compression => .fromValue(_scalar(.compression));

  /// Number of decoded pixel bytes, even when the pixels are still pending.
  ///
  /// Use this to size the destination for [copyPixelDataInto]. If the copy
  /// throws [NoValueException], retry after [KittyGraphics.generation]
  /// changes. Completing a pending image can leave [generation] unchanged.
  int get expectedByteLength => _scalar(.expectedLen);

  /// Format of the stored pixel data.
  KittyImageFormat get format => .fromValue(_scalar(.format));

  /// Generation stamp for this image's pixel contents.
  ///
  /// A changed value means cached texture data for this image id is stale, even
  /// when dimensions, format, and byte length are unchanged. This catches
  /// same-sized retransmissions that size heuristics cannot detect.
  ///
  /// Generation stamps are unique and monotonically increasing process-wide and
  /// use the same sequence as [KittyGraphics.generation]. Stored images never
  /// have generation zero, so zero can be used as an empty cache sentinel.
  int get generation => _scalar(.generation);

  /// Image height in pixels.
  int get height => _scalar(.height);

  /// Image id assigned by the Kitty graphics protocol.
  int get id => _scalar(.id);

  /// Image number assigned by the protocol, or zero when unset.
  int get number => _scalar(.number);

  /// Image width in pixels.
  int get width => _scalar(.width);

  /// Copies the raw pixel bytes into [destination] and returns the byte count.
  ///
  /// The bytes remain valid after the terminal changes. PNG images are
  /// decoded to RGBA by the callback set with `LibGhostty.setPngDecoder`.
  ///
  /// Throws [RangeError] if [destination] is too small or [NoValueException]
  /// if the pixels have not arrived yet.
  int copyPixelDataInto(Uint8List destination) {
    return bindings.kittyGraphics.kittyGraphicsImageGetPixelData(
      _requireHandle(),
      destination,
    );
  }

  int _scalar(KittyGraphicsImageData data) => bindings.kittyGraphics
      .kittyGraphicsImageGetScalar(_requireHandle(), data);

  LibGhosttyHandle _requireHandle() {
    _owner._checkGeneration(_generation);
    if (_imageTick != _owner._imageTick) {
      throw StateError(
        'Look up the Kitty image again after an animation tick.',
      );
    }
    return _handle;
  }
}
