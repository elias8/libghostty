import 'package:meta/meta.dart';

import '../generated/libghostty_enums.g.dart';

/// Result of restoring one terminal snapshot record.
@immutable
sealed class const SnapshotProgress({
  /// Screen affected by this record.
  required final TerminalScreen screen,
});

/// Result of restoring a history page.
final class const SnapshotPageProgress({
  required super.screen,

  /// Rows prepended from the page. Zero means the page could not be applied.
  required final int rows,

  /// Page records remaining in this screen's history sequence.
  required final int remaining,
}) extends SnapshotProgress {
  @override
  int get hashCode => Object.hash(screen, rows, remaining);

  @override
  bool operator ==(Object other) =>
      other is SnapshotPageProgress &&
      other.screen == screen &&
      other.rows == rows &&
      other.remaining == remaining;
}

/// Result of restoring pixels for a Kitty image or animation frame.
final class const SnapshotImageProgress({
  required super.screen,

  /// Kitty image identifier.
  required final int imageId,

  /// Kitty frame number. One is the image itself; later numbers are frames.
  required final int frame,

  /// Bytes attached to the image. Zero means the pixels were dropped.
  required final int bytes,
}) extends SnapshotProgress {
  @override
  int get hashCode => Object.hash(screen, imageId, frame, bytes);

  @override
  bool operator ==(Object other) =>
      other is SnapshotImageProgress &&
      other.screen == screen &&
      other.imageId == imageId &&
      other.frame == frame &&
      other.bytes == bytes;
}
