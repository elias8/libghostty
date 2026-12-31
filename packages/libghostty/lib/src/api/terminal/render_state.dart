part of 'terminal.dart';

/// How much of the viewport needs redrawing after [RenderState.update].
enum DirtyState {
  /// No rows changed. The cursor and image placements can still change.
  clean,

  /// Redraw the rows marked by [RowIterator.dirty].
  partial,

  /// Redraw the entire viewport, for example after a change of screen.
  full;

  factory _fromRaw(RenderStateDirty value) => switch (value) {
    .false$ => .clean,
    .partial => .partial,
    .full => .full,
  };
}

/// A reusable snapshot of a terminal's visible rows and colors.
///
/// Call [update] once per frame. You can read the snapshot independently
/// of the terminal until the next update. If several views need the same
/// data, share this snapshot because [update] consumes the terminal's
/// record of which rows changed.
///
/// Reuse a [RowIterator] and [CellIterator] to walk the snapshot. After all
/// views finish drawing, call [clean] to clear the change flags for the
/// frame. Dispose the iterators and the snapshot when you finish using them.
///
/// ```dart
/// final renderState = RenderState();
/// final rows = RowIterator();
/// final cells = CellIterator();
///
/// void renderFrame(Terminal terminal) {
///   renderState.update(terminal);
///
///   rows.reset(renderState);
///   while (rows.nextDirty()) {
///     cells.reset(rows);
///     while (cells.next()) {
///       drawCell(cells.col, rows.viewportY, cells.content, cells.style);
///     }
///   }
///   renderState.clean();
/// }
/// ```
final class RenderState() {
  static final _finalizer = Finalizer(bindings.render.renderStateFree);

  final LibGhosttyHandle _handle;
  var _disposed = false;
  var _generation = 0;
  final _cellVersion = _CellVersion();
  var _dirty = DirtyState.clean;
  TerminalColors? _colors;
  var _cols = 0;
  var _rows = 0;

  /// Creates an empty render state.
  ///
  /// Call [update] before reading any viewport data. Throws
  /// [OutOfMemoryException] if the native allocation fails.
  this : _handle = bindings.render.renderStateNew() {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// The terminal colors captured by the last [update].
  ///
  /// You can keep this snapshot across updates. The 256-color palette is
  /// read-only. This render state reuses the same list while its entries
  /// stay unchanged, so you can compare palettes with [identical].
  TerminalColors get colors =>
      _colors = bindings.render.renderStateGetColors(_requireHandle(), _colors);

  /// Viewport width in cells from the last [update].
  int get cols {
    _requireHandle();
    return _cols;
  }

  /// Cursor state from the last [update].
  ///
  /// Check [RenderStateCursor.viewportHasValue] before reading its viewport
  /// coordinates or wide-tail state. Viewport presence is independent of
  /// [RenderStateCursor.visible], which reflects terminal cursor modes.
  RenderStateCursor get cursor {
    return bindings.render.renderStateGetCursor(_requireHandle());
  }

  /// Global dirty state from the last [update].
  DirtyState get dirty {
    _requireHandle();
    return _dirty;
  }

  /// Sets the dirty state of the entire frame.
  ///
  /// Individual [RowIterator.dirty] flags stay unchanged. Call [clean] to
  /// clear both the frame and row flags after drawing.
  set dirty(DirtyState value) {
    bindings.render.renderStateSetDirty(_requireHandle(), switch (value) {
      DirtyState.clean => RenderStateDirty.false$,
      DirtyState.partial => RenderStateDirty.partial,
      DirtyState.full => RenderStateDirty.full,
    });
    _dirty = value;
  }

  /// Changes when the set of drawable images, their pixels or their
  /// positions change. Compare only within this render state.
  ///
  /// Image changes can occur even if no text rows are dirty.
  int get imagePlacementsGeneration =>
      bindings.render.renderStateGetImagePlacementsGeneration(_requireHandle());

  /// Number of rows captured above and below the viewport by the last update.
  ///
  /// The captured amount can be smaller than [overscanRequest] near the
  /// beginning or end of the scrollback.
  RenderOverscan get overscan {
    return bindings.render.renderStateGetOverscan(_requireHandle());
  }

  /// Requested overscan for subsequent updates.
  ///
  /// Both values default to zero, which captures only the viewport. A new
  /// request takes effect on the next [update].
  RenderOverscan get overscanRequest {
    return bindings.render.renderStateGetOverscanRequest(_requireHandle());
  }

  /// Sets how many extra rows to capture above and below the viewport.
  ///
  /// Throws [RangeError] if either row count is outside 0 through 65535.
  set overscanRequest(RenderOverscan value) {
    final handle = _requireHandle();
    RangeError.checkValueInInterval(value.above, 0, 0xffff, 'above');
    RangeError.checkValueInInterval(value.below, 0, 0xffff, 'below');
    bindings.render.renderStateSetOverscanRequest(handle, value);
  }

  /// Viewport height in cells from the last [update].
  int get rows {
    _requireHandle();
    return _rows;
  }

  /// Clears the global dirty state and every per-row dirty flag.
  ///
  /// Call this after a complete frame has been rendered. Use [dirty] and
  /// [RowIterator.dirty] when only part of a frame has been consumed.
  void clean() {
    bindings.render.renderStateClean(_requireHandle());
    _dirty = .clean;
  }

  /// Releases the native render state handle.
  void dispose() {
    if (_disposed) return;
    _generation++;
    if (usesCellAddress) _cellVersion.value++;
    _disposed = true;
    _colors = null;
    bindings.render.renderStateFree(_handle);
    _finalizer.detach(this);
  }

  /// Returns the Kitty rectangles in the viewport and [overscan] rows from
  /// the last [update], including virtual placements and their children.
  ///
  /// The rectangles are independent of subsequent updates. Draw by layer
  /// and then ascending z-index, clipping to the viewport. Before changing
  /// the terminal, use [KittyGraphics.image] with each image ID to read
  /// any pixels missing from your cache.
  List<RenderedKittyPlacement> kittyPlacements() =>
      bindings.render.renderStateGetKittyPlacements(_requireHandle());

  /// Refreshes the snapshot from [terminal] and returns what needs redrawing.
  ///
  /// This consumes the terminal's change flags. Updating another snapshot
  /// independently can miss changes to rows or the selection.
  ///
  /// Call [RowIterator.reset] and [CellIterator.reset] before using the
  /// iterators again. If you draw only some of the changed rows, clear
  /// [RowIterator.dirty] on those rows and leave the others for later.
  ///
  /// Throws [OutOfMemoryException] if updating requires allocation and
  /// that allocation fails.
  DirtyState update(Terminal terminal) {
    final handle = _requireHandle();
    final terminalHandle = terminal._requireHandle();
    _generation++;
    if (usesCellAddress) _cellVersion.value++;
    bindings.render.renderStateUpdate(handle, terminalHandle);
    final summary = bindings.render.renderStateGetSummary(handle);
    _dirty = DirtyState._fromRaw(summary.dirty);
    _cols = summary.cols;
    _rows = summary.rows;
    return _dirty;
  }

  LibGhosttyHandle _requireHandle() {
    if (_disposed) throw StateError('RenderState has been disposed');
    return _handle;
  }
}

// A single check covers row movement and snapshot updates on native and
// Wasm. Retaining the counter does not keep an old render state alive.
final class _CellVersion() {
  var value = 0;
}
