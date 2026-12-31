import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:libghostty/libghostty.dart';
import 'package:meta/meta.dart';

/// Converts raw RGBA image bytes into a Flutter [Image].
///
/// The decoder can use [pixels] until it invokes [callback]. The cache may
/// reuse the buffer as soon as the callback runs.
typedef KittyImageDecoder = void Function(
  Uint8List pixels,
  int width,
  int height,
  PixelFormat format,
  ImageDecoderCallback callback,
);

/// Caches decoded images by Kitty image ID and [KittyImage.generation].
///
/// The PNG decoder has already converted PNGs to RGBA. Cache unsupported
/// formats as [KittyImageUnsupported] to avoid retrying on every paint.
///
/// Decode one image at a time. Keeping the original bytes in the queue
/// lets us discard obsolete frames before expanding RGB or decoding them.
class KittyImageCache({
  required final VoidCallback _onImageReady,
  final KittyImageDecoder _decodeImage = decodeImageFromPixels,
}) {
  final _entries = <int, _ImageSlot>{};
  final _queue = <int, _KittyDecodeRequest>{};
  // At most one retained handle for each ID in the published frame.
  Map<int, KittyImageReady>? _retained;
  _KittyDecodeRequest? _active;
  Uint8List? _rgbSourceBuffer;
  Uint8List? _rgbDecodeBuffer;
  var _activeUsesRgbStaging = false;
  Timer? _releaseRgbTimer;
  var _rgbActivity = false;
  var _disposed = false;

  /// Calls [onImageReady] when a decode finishes so the view can repaint.
  this;

  /// Releases every cached entry. Call before discarding the cache.
  void dispose() {
    evict(const {});
    releasePresentedImages();
    _active = null;
    _activeUsesRgbStaging = false;
    _disposed = true;
  }

  void evict(Set<int> live) {
    _entries.removeWhere((id, slot) {
      if (live.contains(id)) return false;
      _queue.remove(id);
      slot.dispose();
      return true;
    });
    // Don't keep both full-size pixel buffers after the last placement goes.
    if (_entries.isEmpty) {
      _releaseRgbTimer?.cancel();
      _releaseRgbTimer = null;
      _rgbSourceBuffer = _rgbDecodeBuffer = null;
    }
  }

  KittyImageCacheEntry? lookupById(int imageId) => _entries[imageId]?.entry;

  Image? imageForPaint(int id, int generation) {
    final current = _entries[id]?.entry;
    if (current is KittyImageReady && current.generation == generation) {
      return current.image;
    }
    final retained = _retained?[id];
    return retained?.generation == generation ? retained!.image : null;
  }

  void retainPresentedImage(int id, int generation) {
    if (_retained?.containsKey(id) ?? false) return;
    final current = _entries[id]?.entry;
    if (current is KittyImageReady && current.generation == generation) {
      (_retained ??= {})[id] = KittyImageReady(
        current.image.clone(),
        generation: generation,
      );
    }
  }

  void releasePresentedImages() {
    final retained = _retained;
    if (retained == null) return;
    _retained = null;
    for (final image in retained.values) {
      image.image.dispose();
    }
  }

  @visibleForTesting
  void putReady(int imageId, Image image, {int generation = 0}) {
    _replace(
      imageId,
      generation,
      KittyImageReady(image, generation: generation),
    );
  }

  void _replace(int id, int? generation, KittyImageCacheEntry entry) {
    _queue.remove(id);
    _entries[id]?.dispose();
    _entries[id] = _ImageSlot(generation, entry);
  }

  /// A fresh slot is the request identity, even if an evicted image returns
  /// with the same ID and generation. Keep painting the last ready image
  /// until the replacement is decoded.
  KittyImageCacheEntry lookup(KittyImage image, {int? generation}) {
    if (_disposed) throw StateError('KittyImageCache is disposed.');
    final id = image.id;
    final version = generation ?? image.generation;
    final old = _entries[id];
    if (old != null && old.generation == version) return old.entry;
    final entry = old?.entry;
    final fallback = entry is KittyImageReady
        ? entry
        : const KittyImagePending();
    final request = _KittyDecodeRequest(image, id, version, fallback);
    try {
      if (!_capture(image, request)) {
        _replace(id, version, const KittyImageUnsupported());
        return _entries[id]!.entry;
      }
    } on NoValueException {
      // Progressive restoration may supply these pixels on a later frame.
      _queue.remove(id);
      _entries[id] = _ImageSlot(null, fallback);
      return fallback;
    }
    _entries[id] = request;
    if (_active != null) {
      // Reinsert at the tail so a continuously refreshed animation cannot
      // starve other placements.
      _queue.remove(id);
      _queue[id] = request;
      return fallback;
    }
    try {
      _startDecode(request);
    } catch (_) {
      // A synchronous decoder may already have published its image and
      // disposed the fallback before a readiness listener threw.
      if (identical(_entries[id], request)) {
        if (old == null) {
          _entries.remove(id);
        } else {
          _entries[id] = old;
        }
      }
      rethrow;
    }
    return _entries[id]!.entry;
  }

  bool _capture(KittyImage image, _KittyDecodeRequest request) {
    if (image.compression != .none) return false;
    final format = request.format;
    final channels = switch (format) {
      .rgba => 4,
      .rgb => 3,
      .grayAlpha => 2,
      .gray => 1,
      .png => 0,
    };
    if (channels == 0) return false;
    final length = request.width * request.height * channels;
    // Queued images need independent snapshots. Only synchronous RGB
    // expansion can reuse a source buffer before the callback.
    final reuse = format == .rgb && _active == null;
    final bytes = reuse && _rgbSourceBuffer?.length == length
        ? _rgbSourceBuffer!
        : Uint8List(length);
    request.pixels = bytes;
    if (image.copyPixelDataInto(bytes) != length) return false;
    if (reuse) _rgbSourceBuffer = bytes;
    return true;
  }

  void _completeDecode(_KittyDecodeRequest request, Image decoded) {
    _finishDecode(request);
    try {
      if (identical(_entries[request.imageId], request)) {
        final version = request.generation!;
        _replace(
          request.imageId,
          version,
          KittyImageReady(decoded, generation: version),
        );
        _onImageReady();
      } else {
        decoded.dispose();
      }
    } finally {
      _startNextDecode();
    }
  }

  // A still image or a stopped animation shouldn't pin its former pixels.
  // Keep one idle check per cache, not one timer per frame.
  void _scheduleRgbRelease() {
    if (_rgbSourceBuffer == null && _rgbDecodeBuffer == null) {
      return;
    }
    if (_releaseRgbTimer != null) {
      _rgbActivity = true;
      return;
    }
    _rgbActivity = false;
    _releaseRgbTimer = Timer(const Duration(seconds: 1), () {
      _releaseRgbTimer = null;
      // Other formats own their input and queued requests own snapshots.
      // Only a decoder borrowing RGB staging can postpone its release.
      if (_activeUsesRgbStaging) return;
      if (_rgbActivity) {
        _scheduleRgbRelease();
      } else {
        _rgbSourceBuffer = _rgbDecodeBuffer = null;
      }
    });
  }

  void _finishDecode(_KittyDecodeRequest request) {
    if (!identical(_active, request)) return;
    _active = null;
    if (_activeUsesRgbStaging) {
      _activeUsesRgbStaging = false;
      _scheduleRgbRelease();
    }
  }

  void _startDecode(_KittyDecodeRequest request) {
    _active = request;
    _activeUsesRgbStaging = request.format == .rgb;
    try {
      // Only one decode is active, and its callback marks input consumption.
      // Reusing this staging buffer removes one full-frame allocation without
      // sharing mutable pixels between overlapping decoders.
      final pixels = request.takeRgba(_rgbDecodeBuffer);
      if (request.format == .rgb) _rgbDecodeBuffer = pixels;
      _activeUsesRgbStaging = identical(pixels, _rgbDecodeBuffer);
      _decodeImage(
        pixels,
        request.width,
        request.height,
        .rgba8888,
        (decoded) => _completeDecode(request, decoded),
      );
    } catch (_) {
      _finishDecode(request);
      rethrow;
    }
  }

  void _startNextDecode() {
    var decodeFailed = false;
    while (_active == null && _queue.isNotEmpty) {
      final imageId = _queue.keys.first;
      final request = _queue.remove(imageId)!;
      try {
        _startDecode(request);
      } on Object {
        if (identical(_entries[imageId], request)) {
          final entry = request.entry;
          if (entry is KittyImageReady) {
            _entries[imageId] = _ImageSlot(null, entry);
          } else {
            _entries.remove(imageId);
          }
        }
        decodeFailed = true;
      }
    }
    if (decodeFailed) _onImageReady();
  }
}

/// Result of a cache lookup for a decoded image.
sealed class const KittyImageCacheEntry();

/// A decode is in flight. A later repaint will see a [KittyImageReady].
final class const KittyImagePending() extends KittyImageCacheEntry;

/// The image is decoded and ready to draw.
final class const KittyImageReady(
  final Image image, {
  required final int generation,
}) extends KittyImageCacheEntry;

/// The image was rejected due to an unsupported format or compression.
final class const KittyImageUnsupported() extends KittyImageCacheEntry;

class _ImageSlot(final int? generation, final KittyImageCacheEntry entry) {
  void dispose() {
    if (entry case KittyImageReady(:final image)) image.dispose();
  }
}

final class _KittyDecodeRequest(
  KittyImage image,
  final int imageId,
  super.generation,
  super.entry,
) extends _ImageSlot {
  final int width = image.width;
  final int height = image.height;
  final KittyImageFormat format = image.format;
  Uint8List? pixels;

  Uint8List takeRgba(Uint8List? reusable) {
    final source = pixels!;
    pixels = null;
    if (format == .rgba) {
      // Kitty and PNG supply straight alpha. Flutter's rgba8888 format
      // requires each color channel to be multiplied by its alpha.
      for (var i = 0; i < source.length; i += 4) {
        final a = source[i + 3];
        if (a == 255) continue;
        source[i] = (source[i] * a + 127) ~/ 255;
        source[i + 1] = (source[i + 1] * a + 127) ~/ 255;
        source[i + 2] = (source[i + 2] * a + 127) ~/ 255;
      }
      return source;
    }
    final pixelCount = width * height;
    final byteLength = pixelCount * 4;
    final result = reusable?.length == byteLength
        ? reusable!
        : Uint8List(byteLength);
    if (format == .gray || format == .grayAlpha) {
      var index = 0;
      for (var i = 0; i < result.length; i += 4) {
        final gray = source[index++];
        final alpha = format == .gray ? 255 : source[index++];
        result[i] = result[i + 1] = result[i + 2] = (gray * alpha + 127) ~/ 255;
        result[i + 3] = alpha;
      }
      return result;
    }
    final rgba = Uint32List.view(result.buffer);
    // Advance the RGB offset once per pixel. Recomputing `pixel * 3` for each
    // channel measurably increases this per-frame conversion cost in profile.
    if (Endian.host == .little) {
      var sourceOffset = 0;
      for (var pixel = 0; pixel < pixelCount; pixel++) {
        rgba[pixel] =
            source[sourceOffset] |
            source[sourceOffset + 1] << 8 |
            source[sourceOffset + 2] << 16 |
            0xff000000;
        sourceOffset += 3;
      }
    } else {
      var sourceOffset = 0;
      for (var pixel = 0; pixel < pixelCount; pixel++) {
        rgba[pixel] =
            source[sourceOffset] << 24 |
            source[sourceOffset + 1] << 16 |
            source[sourceOffset + 2] << 8 |
            0xff;
        sourceOffset += 3;
      }
    }
    return result;
  }
}
