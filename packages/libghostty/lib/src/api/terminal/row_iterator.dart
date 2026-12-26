part of 'terminal.dart';

/// The first and last selected columns in a row, both inclusive.
typedef RowSelectionRange = ({int startCol, int endCol});

/// Reads rows from a [RenderState] snapshot.
///
/// Call [reset] after each [RenderState.update]. Use [next] to visit every
/// row or [nextDirty] to visit only rows that need repainting. Row properties
/// throw [StateError] before the first row and after the last row.
///
/// Moving or resetting this iterator invalidates any [CellIterator] reading
/// its row. Call [CellIterator.reset] before reading the next row's cells.
///
/// ```dart
/// final rows = RowIterator();
/// try {
///   rows.reset(renderState);
///   while (rows.nextDirty()) {
///     renderRow(rows.viewportY);
///   }
/// } finally {
///   rows.dispose();
/// }
/// ```
final class RowIterator() {
  static final _finalizer = Finalizer(bindings.render.rowIteratorFree);

  final LibGhosttyHandle _handle;
  var _disposed = false;
  RenderState? _renderState;
  var _renderGeneration = 0;
  var _positionGeneration = 0;
  var _positioned = false;
  RawRowSummary? _cachedSummary;
  var _index = -1;
  var _selectionGeneration = -1;
  RowSelectionRange? _selection;

  /// Creates an unbound row iterator.
  ///
  /// Throws [OutOfMemoryException] if the native allocation fails.
  this : _handle = bindings.render.rowIteratorNew() {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Whether the current row has been modified since its dirty flag was
  /// last cleared.
  bool get dirty {
    _ensurePositioned();
    return bindings.render.rowIteratorGetDirty(_handle);
  }

  /// Sets or clears the dirty flag for the current row.
  set dirty(bool value) {
    _ensurePositioned();
    bindings.render.rowIteratorSetDirty(_handle, dirty: value);
  }

  /// Whether any cell in the current row contains multiple code points.
  bool get hasGrapheme => _summary.grapheme;

  /// Whether any cell in the current row has a hyperlink (OSC 8).
  bool get hasHyperlink => _summary.hyperlink;

  /// Whether any cell in the current row has a Kitty virtual placeholder.
  bool get hasKittyVirtualPlaceholder => _summary.kittyVirtualPlaceholder;

  /// Whether any cell in the current row has non-default styling.
  bool get hasStyled => _summary.styled;

  /// Stable opaque identity for the current row across updates.
  ///
  /// Use the value for equality or as a cache key. Rebuild cached row data
  /// whenever [dirty] is true.
  RenderRowId get id {
    _ensurePositioned();
    return bindings.render.rowIteratorGetId(_handle);
  }

  /// Zero-based position among rows captured by the render state.
  int get index {
    _ensurePositioned();
    return _index;
  }

  /// Selected column range for the current row, or null when the row does
  /// not intersect the selection captured by the render state.
  ///
  /// The returned columns are row-local and inclusive.
  RowSelectionRange? get selection {
    _ensurePositioned();
    if (_selectionGeneration != _positionGeneration) {
      _selection = bindings.render.rowIteratorGetSelection(_handle);
      _selectionGeneration = _positionGeneration;
    }
    return _selection;
  }

  /// Semantic prompt state of the current row.
  RowSemanticPrompt get semanticPrompt => _summary.semanticPrompt;

  /// Row position relative to the viewport top.
  ///
  /// This can be negative for rows above the viewport when overscan is
  /// enabled. Rows below the viewport start at [RenderState.rows].
  int get viewportY {
    _ensurePositioned();
    return bindings.render.rowIteratorGetViewportY(_handle);
  }

  /// Whether the current row is soft-wrapped into the next row.
  bool get wrap => _summary.wrap;

  /// Whether the current row is a continuation of a soft-wrap from the
  /// previous row.
  bool get wrapContinuation => _summary.wrapContinuation;

  RawRowSummary get _summary {
    _ensurePositioned();
    return _cachedSummary ??= bindings.render.rowGetSummary(
      bindings.render.rowIteratorGetRawRow(_handle),
    );
  }

  /// Releases the iterator. Repeated calls are safe.
  void dispose() {
    if (_disposed) return;
    _clearPosition();
    _disposed = true;
    _renderState = null;
    bindings.render.rowIteratorFree(_handle);
    _finalizer.detach(this);
  }

  /// Advances to the next row and returns false at the end of the snapshot.
  bool next() {
    _ensureCurrent();
    _clearPosition();
    final bool hasNext;
    try {
      hasNext = bindings.render.rowIteratorNext(_handle);
    } on Object {
      _renderState = null;
      rethrow;
    }
    if (hasNext) {
      _index++;
      _positioned = true;
    }
    return hasNext;
  }

  /// Advances to the next row requiring a redraw.
  ///
  /// Rows are visited in top-to-bottom order. A clean render state produces
  /// no rows, a partially dirty state skips clean rows, and a fully dirty
  /// state visits every remaining row. The iterator remains positioned on the
  /// returned row, just like [next]. Use [viewportY] for its viewport-relative
  /// position when overscan is enabled.
  bool nextDirty() {
    _ensureCurrent();
    _clearPosition();
    final int? index;
    try {
      index = bindings.render.rowIteratorNextDirty(_handle);
    } on Object {
      _renderState = null;
      rethrow;
    }
    if (index case final value?) {
      _index = value;
      _positioned = true;
      return true;
    }
    return false;
  }

  /// Starts a new pass over the rows captured by [RenderState.update].
  void reset(RenderState renderState) {
    if (_disposed) throw StateError('RowIterator has been disposed');
    final renderHandle = renderState._requireHandle();
    _clearPosition();
    _renderState = null;
    _index = -1;
    bindings.render.rowIteratorInit(_handle, renderHandle);
    _renderState = renderState;
    _renderGeneration = renderState._generation;
  }

  void _ensureCurrent() {
    final renderState = _renderState;
    if (renderState == null) {
      if (_disposed) throw StateError('RowIterator has been disposed');
      throw StateError('RowIterator has not been bound to a RenderState');
    }
    if (_renderGeneration != renderState._generation) {
      if (renderState._disposed) {
        throw StateError('RenderState has been disposed');
      }
      throw StateError('RowIterator has been invalidated by a render update');
    }
  }

  void _clearPosition() {
    // Invalidate cells even if advancing the underlying iterator fails.
    _positionGeneration++;
    if (usesCellAddress) _renderState?._cellVersion.value++;
    _positioned = false;
    _cachedSummary = null;
  }

  void _ensurePositioned() {
    _ensureCurrent();
    if (!_positioned) {
      throw StateError('RowIterator is not positioned on a row');
    }
  }
}
