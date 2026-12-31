part of 'terminal.dart';

/// Follows a cell as the terminal scrolls, prunes history, or wraps text
/// after a resize.
///
/// Call [snapshot] just before reading the cell. If the cell is discarded
/// or the terminal is disposed, [hasValue] becomes false and [snapshot]
/// and [positionIn] return null.
///
/// Call [dispose] when finished. Repeated calls are safe. Other operations
/// throw [StateError] after disposal.
///
/// ```dart
/// final tracked = TrackedGridRef.at(
///   terminal,
///   const Position(row: 0, col: 0),
/// );
/// try {
///   terminal.write(moreOutput);
///   print(tracked.snapshot()?.content);
/// } finally {
///   tracked.dispose();
/// }
/// ```
final class TrackedGridRef.at(
  Terminal terminal,
  Position position, {
  PointTag pointTag = .active,
}) {
  static final _finalizer = Finalizer(bindings.render.trackedGridRefFree);

  final _handle = bindings.render.terminalGridRefTrack(
    terminal._requireHandle(),
    pointTag,
    _checkedPosition(position),
  );
  Terminal? _terminal = terminal;

  /// Resolves and tracks the grid cell at [position] in the coordinate
  /// space identified by [pointTag].
  ///
  /// Throws [InvalidValueException] if the coordinates are out of range.
  this {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Whether the tracked cell still exists.
  bool get hasValue {
    return bindings.render.trackedGridRefHasValue(_requireHandle());
  }

  /// Releases the native tracked grid reference handle.
  ///
  /// It is safe to dispose after the creating terminal has been disposed.
  void dispose() {
    final terminal = _terminal;
    if (terminal == null) return;
    terminal._checkAccess();
    bindings.render.trackedGridRefFree(_handle);
    _finalizer.detach(this);
    _terminal = null;
  }

  /// Converts this tracked reference to coordinates in the given coordinate
  /// space.
  ///
  /// Returns null if the tracked location has been discarded or cannot be
  /// represented in [pointTag].
  Position? positionIn(PointTag pointTag) {
    return bindings.render.trackedGridRefPoint(_requireHandle(), pointTag);
  }

  /// Moves this tracked reference to a new position.
  ///
  /// The new position is resolved against the same terminal that created this
  /// tracked reference. The terminal must not have been disposed.
  void set(Position position, {PointTag pointTag = .active}) {
    bindings.render.trackedGridRefSet(
      _requireHandle(),
      _terminal!._requireHandle(),
      pointTag,
      _checkedPosition(position),
    );
  }

  /// Creates a short-lived [GridRef] snapshot for reading cell data.
  ///
  /// Read the result before changing the terminal again. Returns null if
  /// the cell was discarded or the terminal was disposed.
  GridRef? snapshot() {
    final ref = bindings.render.trackedGridRefSnapshot(_requireHandle());
    return ref == null ? null : GridRef._fromValue(_terminal!, ref);
  }

  LibGhosttyHandle _requireHandle() {
    final terminal = _terminal;
    if (terminal == null) throw StateError('TrackedGridRef has been disposed');
    terminal._checkAccess();
    return _handle;
  }
}
