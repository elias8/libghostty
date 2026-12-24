part of 'terminal.dart';

Position _checkedPosition(Position position) {
  if (position.col < 0 ||
      position.col > 0xffff ||
      position.row < 0 ||
      position.row > 0xffffffff) {
    throw const InvalidValueException();
  }
  return position;
}

/// A reference to one terminal cell.
///
/// Read the cell before changing the [Terminal]. Even an operation that
/// leaves the screen unchanged, such as [Terminal.compress], can invalidate
/// the reference. Reading a stale reference throws [StateError]. Use
/// [TrackedGridRef] to follow a position across changes.
///
/// For a whole frame, use [RenderState], [RowIterator], and [CellIterator].
///
/// ```dart
/// final ref = GridRef.at(terminal, const Position(row: 0, col: 0));
/// print(ref.content);
/// print(ref.style);
/// ```
@immutable
final class GridRef {
  final Terminal _terminal;
  final RawGridRef _raw;
  final int _generation;

  /// Resolves the grid cell at [position] in the coordinate space
  /// identified by [pointTag].
  ///
  /// [PointTag.active] and [PointTag.viewport] give direct access to cells.
  /// Looking up a [PointTag.screen] or [PointTag.history] position can
  /// require walking the entire scrollback.
  ///
  /// Throws [InvalidValueException] if the coordinates are out of range.
  new at(Terminal terminal, Position position, {PointTag pointTag = .active})
    : _terminal = terminal,
      _generation = terminal._generation,
      _raw = bindings.render.terminalGridRef(
        terminal._requireHandle(),
        pointTag,
        _checkedPosition(position),
      );

  new _fromValue(this._terminal, this._raw)
    : _generation = _terminal._generation;

  /// The cell's full grapheme cluster as a string, or empty if the cell
  /// has no text.
  String get content => String.fromCharCodes(graphemes);

  /// The Unicode code points that make up the cell's text, in order.
  ///
  /// Returns an empty list if the cell has no text.
  List<int> get graphemes => bindings.render.gridRefGraphemes(_value);

  @override
  int get hashCode => Object.hash(GridRef, _terminal, _raw, _generation);

  /// The hyperlink URI at this position, or null if the cell has no
  /// hyperlink.
  String? get hyperlinkUri {
    final uri = bindings.render.gridRefHyperlinkUri(_value);
    return uri?.isEmpty ?? true ? null : uri;
  }

  /// Whether the cell is the first cell of a wide character.
  bool get isWide => wide == CellWide.wide;

  /// Whether this row is soft-wrapped to the next row.
  bool get rowWrap =>
      bindings.render.rowGetWrap(bindings.render.gridRefRow(_value));

  /// The [Style] of the cell at this position.
  Style get style => bindings.render.gridRefStyle(_value);

  /// Whether this cell contains a narrow character, a wide one, or a spacer.
  ///
  /// [CellWide.spacerTail] follows a wide character. [CellWide.spacerHead]
  /// fills the last column when a wide character wraps to the next row.
  CellWide get wide =>
      bindings.render.cellGetWide(bindings.render.gridRefCell(_value));

  RawGridRef get _value {
    _terminal._checkGeneration(_generation);
    return _raw;
  }

  @override
  bool operator ==(Object other) =>
      other is GridRef &&
      identical(other._terminal, _terminal) &&
      other._generation == _generation &&
      other._raw == _raw;

  /// Converts this grid reference to coordinates in the given coordinate
  /// space. Returns null if the reference falls outside the requested
  /// system (e.g. a scrollback row cannot be expressed in active
  /// coordinates).
  Position? positionIn(PointTag pointTag) {
    return bindings.render.terminalPointFromGridRef(
      _terminal._handle,
      _value,
      pointTag,
    );
  }

  @override
  String toString() => 'GridRef(${_raw.x},${_raw.y})';
}
