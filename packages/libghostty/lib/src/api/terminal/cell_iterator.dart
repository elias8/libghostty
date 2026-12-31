part of 'terminal.dart';

/// Reads the cells of one row in a [RenderState] snapshot.
///
/// Reuse the iterator across rows and frames. Call [reset] for each row,
/// then use [next] to walk the row or [select] to jump to a column. The
/// getters describe the current cell. You can read [contentEnd] as soon
/// as you call [reset], before moving to the first cell.
///
/// Moving the row iterator or updating the render state invalidates the
/// current cell. Reading it throws [StateError] until you call [reset]
/// and position the iterator again.
///
/// ```dart
/// final cells = CellIterator();
/// try {
///   rows.reset(renderState);
///   while (rows.next()) {
///     cells.reset(rows);
///     while (cells.next()) {
///       print('Column ${cells.col}: ${cells.content}');
///     }
///   }
/// } finally {
///   cells.dispose();
/// }
/// ```
final class CellIterator() {
  static const _styleSlots = 32;
  // A slot owns mutable style words only after its first styled read.
  static final _unusedStyle = CellStyleWords();
  // Packed rows only bind the cursor when a getter needs it.
  static const _unbound = -2;
  // The unbound counter stays at zero and can never match -1.
  static final _unboundVersion = _CellVersion();
  static final _finalizer = Finalizer(bindings.render.rowCellsFree);

  final LibGhosttyHandle _handle;
  var _disposed = false;
  RowIterator? _rowIterator;
  final _rawCells = RawCellsView();
  // A missing view and a valid, empty view must remain distinguishable.
  var _rawLength = -1;
  var _packedAddress = 0;
  var _cellAddress = 0;
  var _rowPositionGeneration = 0;
  var _cellVersion = _unboundVersion;
  var _checkedVersion = -1;
  final _rawCellData = RawCellData();
  RawCell? _fallbackCell;

  var _graphemeLen = 0;
  var _styleCacheValid = false;
  final _styleIds = Uint16List(_styleSlots);
  final _styles = List.filled(_styleSlots, _unusedStyle);

  var _col = -1;
  var _bindingCol = -1;
  bool? _isSelected;
  var _metadataCol = -1;

  /// Creates an unbound cell iterator.
  ///
  /// Throws [OutOfMemoryException] if the native allocation fails.
  this : _handle = bindings.render.rowCellsNew() {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// The cell's background color after looking up any palette index.
  ///
  /// A null value means the cell uses the terminal's default background.
  /// A blank cell can have a background even when [style] is the default.
  RgbColor? get background => _rgb(backgroundArgb);

  /// The [background] as `0xAARRGGBB`, or null for the default background.
  int? get backgroundArgb {
    if (_hasPackedCell && _packedCell.hasDefaultBackground) return null;
    if (_rawCellsAvailable && !_metadataValid) _refreshMetadata();
    if (_rawCellsAvailable) {
      if (_hasDefaultBackground) return null;
      if (_rawCellData.hasBackgroundRgb) {
        return 0xFF000000 |
            (_rawCellData.backgroundR << 16) |
            (_rawCellData.backgroundG << 8) |
            _rawCellData.backgroundB;
      }
    }
    _ensureBindingPosition();
    return bindings.render.rowCellsGetBgColorArgb(_handle);
  }

  /// The first Unicode code point in the cell, or zero if the cell is empty.
  @pragma('vm:prefer-inline')
  int get codepoint {
    return _hasPackedCell ? _packedCell.codepoint : _metadata.codepoint;
  }

  /// Column index of the current cell within the row (zero-based).
  ///
  /// Throws [StateError] until [next] or [select] succeeds.
  int get col {
    _ensurePositioned();
    return _col;
  }

  /// Full grapheme cluster of the current cell as a string, or empty if
  /// the cell has no text.
  String get content {
    final length = graphemeLength;
    if (length == 0) return '';
    if (length == 1) return String.fromCharCode(codepoint);
    _ensureBindingPosition();
    return String.fromCharCodes(
      bindings.render.rowCellsGetGraphemes(_handle, length),
    );
  }

  /// The column where you can stop scanning for content.
  ///
  /// Columns from this index to the end of the row are default blanks.
  /// Spaces, wide character spacers and explicit backgrounds are preserved.
  /// Selection and other overlays can extend beyond this bound.
  ///
  /// Read once per row after [reset]. Each call scans trailing blanks
  /// without moving the iterator. If the iterator cannot rule out content
  /// in the last column, it returns the full row width.
  int get contentEnd {
    _ensureCurrent();
    var end = _rowIterator!._renderState!._cols;
    if (_packedAddress == 0) return end;
    while (end > 0) {
      final col = end - 1;
      final address = _packedAddress + col * PackedCell.size;
      final cell = readCurrentCell(address, _rawCells.webCells, col);
      if (!cell.isDefaultBlank) break;
      end = col;
    }
    return end;
  }

  /// The cell's foreground color after looking up any palette index.
  ///
  /// A null value means the cell uses the terminal's default foreground.
  /// Apply any color changes for bold text separately.
  RgbColor? get foreground => _rgb(foregroundArgb);

  /// The [foreground] as `0xAARRGGBB`, or null for the default foreground.
  int? get foregroundArgb {
    _ensurePositioned();
    _ensureBindingPosition();
    return bindings.render.rowCellsGetFgColorArgb(_handle);
  }

  /// Number of Unicode code points in the cell, or zero for an empty cell.
  @pragma('vm:prefer-inline')
  int get graphemeLength {
    if (_hasPackedCell) {
      final cell = _packedCell;
      if (!cell.hasGrapheme) return cell.codepoint == 0 ? 0 : 1;
    }

    if (!_metadataValid) _refreshMetadata();
    // Packed clusters need a separate query only when their length is read.
    if (_graphemeLen < 0) {
      _ensureBindingPosition();
      _graphemeLen = bindings.render.rowCellsGetGraphemeLen(_handle);
    }
    return _graphemeLen;
  }

  /// Whether the current cell has a hyperlink (OSC 8).
  @pragma('vm:prefer-inline')
  bool get hasHyperlink {
    return _hasPackedCell ? _packedCell.hasHyperlink : _unpackedHasHyperlink;
  }

  /// Whether the current cell has non-default styling attributes.
  bool get hasStyling {
    if (_hasPackedCell) return _packedCell.styleId != 0;
    if (_rawCellsAvailable) return _metadata.styleId != 0;
    return bindings.render.rowCellsGetHasStyling(_handle);
  }

  /// Whether the current cell contains any text.
  bool get hasText => graphemeLength > 0;

  /// Whether the current cell is protected (DECSCA).
  @pragma('vm:prefer-inline')
  bool get isProtected {
    return _hasPackedCell ? _packedCell.isProtected : _unpackedIsProtected;
  }

  /// Whether the selection in the snapshot includes the current cell.
  bool get isSelected {
    _ensurePositioned();
    if (_rawCellsAvailable) {
      final range = _rowIterator!.selection;
      return range != null && _col >= range.startCol && _col <= range.endCol;
    }
    return _isSelected ??= bindings.render.rowCellsGetSelected(_handle);
  }

  /// Semantic content type of the current cell.
  @pragma('vm:prefer-inline')
  CellSemanticContent get semanticContent {
    if (_hasPackedCell) return _packedCell.semanticContent;
    final data = _metadata;
    if (_rawCellsAvailable) return data.semanticContent;
    return bindings.render.cellGetSemanticContent(_fallbackCell!);
  }

  /// An immutable snapshot of the current cell's text style.
  ///
  /// Palette colors retain their indices. Use [foreground] and [background]
  /// for resolved colors.
  @pragma('vm:prefer-inline')
  Style get style {
    final id = styleId;
    return id == 0 ? const Style() : _styleWords(id).value;
  }

  /// The style identifier within this row. Zero means the default style.
  ///
  /// Equal identifiers in other rows may refer to different styles.
  @pragma('vm:prefer-inline')
  int get styleId {
    return _hasPackedCell ? _packedCell.styleId : _metadata.styleId;
  }

  /// Whether the cell holds a narrow character, a wide character, or a spacer.
  ///
  /// [CellWide.spacerTail] follows a wide character. [CellWide.spacerHead]
  /// fills the last column when a wide character wraps to the next row.
  @pragma('vm:prefer-inline')
  CellWide get wide {
    return _hasPackedCell ? _packedCell.wide : _metadata.wide;
  }

  // Only text cells can infer the default background from style ID zero.
  // Other cells can store a palette index directly.
  bool get _hasDefaultBackground =>
      _rawCellData.styleId == 0 &&
      (_rawCellData.contentTag == .codepoint ||
          _rawCellData.contentTag == .codepointGrapheme);

  bool get _metadataValid => _metadataCol == _col;
  bool get _rawCellsAvailable => _rawLength >= 0;

  // Native and Wasm set an address only after positioning. JavaScript
  // indexes a copied row by column, so it must check the column directly.
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  bool get _hasPackedCell {
    _ensureCurrent();
    if (usesCellAddress && _cellAddress != 0) return true;
    _requireColumn();
    return !usesCellAddress && _packedAddress != 0;
  }

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  PackedCellReader get _packedCell =>
      readCurrentCell(_cellAddress, _rawCells.webCells, _col);

  /// Copies the foreground and background of plain truecolor text.
  ///
  /// On success, writes opaque `0xAARRGGBB` colors to `colors[0]` and
  /// `colors[1]`. A zero background means the terminal default.
  ///
  /// Returns false and leaves [colors] unchanged if the foreground is not
  /// RGB, the background uses the palette, or the style has other attributes.
  /// Read [style] in those cases.
  ///
  /// Throws [RangeError] if the colors fit this form but [colors] has
  /// fewer than two elements.
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  bool copyPlainRgb(Uint32List colors) {
    final id = styleId;
    return id != 0 && _styleWords(id).copyPlainRgb(colors);
  }

  /// Releases the iterator. Calling this more than once is safe.
  ///
  /// All other operations throw [StateError] after disposal.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _unbind();
    _rawCells.webCells = null;
    bindings.render.rowCellsFree(_handle);
    _finalizer.detach(this);
  }

  /// Advances to the next cell and returns false at the end of the row.
  ///
  /// When it returns false, the last cell remains readable until the row
  /// changes or the iterator is reset or disposed.
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  bool next() {
    _ensureCurrent();
    if (_col + 1 < _rawLength) {
      _moveTo(_col + 1);
      return true;
    }
    return _nextFromBindings();
  }

  /// Starts a new pass over the current row of [rowIterator].
  ///
  /// Call [next] to move to the first cell or [select] to choose a column.
  /// Throws [StateError] if [rowIterator] has no current row.
  void reset(RowIterator rowIterator) {
    if (_disposed) throw StateError('CellIterator has been disposed');
    rowIterator._ensurePositioned();
    _unbind();
    _styleCacheValid = false;
    _invalidate();
    final available = bindings.render.rowIteratorGetRawCells(
      rowIterator._handle,
      _rawCells,
    );
    // A partial view cannot account for every column. Use the scalar
    // iterator for the whole row in that case.
    final cols = rowIterator._renderState!._cols;
    _rawLength = available && _rawCells.length == cols ? cols : -1;
    _packedAddress = _rawCells.packedAddressFor(cols);
    if (_packedAddress != 0) {
      _bindingCol = _unbound;
    } else {
      bindings.render.rowCellsInit(_handle, rowIterator._handle);
      _bindingCol = -1;
    }
    _rowIterator = rowIterator;
    _rowPositionGeneration = rowIterator._positionGeneration;
    if (usesCellAddress) {
      final version = rowIterator._renderState!._cellVersion;
      _cellVersion = version;
      _checkedVersion = version.value;
    }
    _col = -1;
    _cellAddress = 0;
  }

  /// Moves to the zero-based column [col] in the current row.
  ///
  /// The next call to [next] advances from that column.
  ///
  /// Throws [InvalidValueException] if [col] is out of range.
  @pragma('vm:prefer-inline')
  void select(int col) {
    _ensureCurrent();
    if (col < 0 || col > 0xffff || (_packedAddress != 0 && col >= _rawLength)) {
      throw const InvalidValueException();
    }
    if (_packedAddress == 0) {
      bindings.render.rowCellsSelect(_handle, col);
      _bindingCol = col;
      _invalidate();
    }
    _moveTo(col);
  }

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _ensureCurrent() {
    if (usesCellAddress && _cellVersion.value == _checkedVersion) return;
    _validateCurrent();
  }

  // Advancing another iterator on the same snapshot also changes the
  // version. Only the original row and render generations decide validity.
  @pragma('vm:never-inline')
  @pragma('wasm:prefer-inline')
  @pragma('dart2js:tryInline')
  void _validateCurrent() {
    final rowIterator = _rowIterator;
    if (rowIterator == null ||
        rowIterator._positionGeneration != _rowPositionGeneration ||
        rowIterator._renderGeneration !=
            rowIterator._renderState!._generation) {
      _throwInvalidCurrent(rowIterator);
    }
    if (usesCellAddress) _checkedVersion = _cellVersion.value;
  }

  @pragma('vm:never-inline')
  @pragma('wasm:prefer-inline')
  RawCellData get _metadata {
    if (!_metadataValid) _refreshMetadata();
    return _rawCellData;
  }

  // Keep the metadata and binding fallbacks out of the packed getters so
  // dart2js can inline the packed flag reads in a cell scan.
  @pragma('vm:never-inline')
  bool get _unpackedHasHyperlink {
    final data = _metadata;
    if (_rawCellsAvailable) return data.hasHyperlink;
    return bindings.render.cellGetHasHyperlink(_fallbackCell!);
  }

  @pragma('vm:never-inline')
  bool get _unpackedIsProtected {
    final data = _metadata;
    if (_rawCellsAvailable) return data.isProtected;
    return bindings.render.cellGetProtected(_fallbackCell!);
  }

  @pragma('vm:prefer-inline')
  void _ensureBindingPosition() {
    if (_bindingCol == _col) return;
    if (_bindingCol == _unbound) {
      bindings.render.rowCellsInit(_handle, _rowIterator!._handle);
      _bindingCol = -1;
    }
    if (_bindingCol + 1 != _col || !bindings.render.rowCellsNext(_handle)) {
      bindings.render.rowCellsSelect(_handle, _col);
    }
    _bindingCol = _col;
  }

  @pragma('vm:prefer-inline')
  void _ensurePositioned() {
    _ensureCurrent();
    _requireColumn();
  }

  void _requireColumn() {
    if (_col < 0) throw StateError('CellIterator is not positioned on a cell');
  }

  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _moveTo(int col) {
    _col = col;
    if (usesCellAddress && _packedAddress != 0) {
      _cellAddress = _packedAddress + col * PackedCell.size;
    }
  }

  void _unbind() {
    _rowIterator = null;
    if (usesCellAddress) {
      _cellVersion = _unboundVersion;
      _checkedVersion = -1;
    }
  }

  void _invalidate() {
    _fallbackCell = null;
    _metadataCol = -1;
    _isSelected = null;
  }

  bool _nextFromBindings() {
    if (_rawCellsAvailable) return false;
    if (!bindings.render.rowCellsNext(_handle)) return false;
    _col++;
    _bindingCol = _col;
    _invalidate();
    return true;
  }

  void _refreshFallback() {
    _ensureBindingPosition();
    _rawLength = -1;
    _packedAddress = 0;
    _cellAddress = 0;
    final rowCell = bindings.render.rowCellsGetSummary(_handle);
    final rawCell = rowCell.rawCell;
    _graphemeLen = rowCell.graphemeLen;
    _isSelected = rowCell.selected;

    final cell = bindings.render.cellGetSummary(rawCell);
    _fallbackCell = rawCell;
    _rawCellData.styleId = cell.styleId;
    _rawCellData.codepoint = _graphemeLen > 0 ? cell.codepoint : 0;
    _rawCellData.wide = cell.wide;
    _metadataCol = _col;
  }

  void _refreshMetadata() {
    if (_rawCellsAvailable &&
        bindings.render.decodeRawCell(_rawCells, _col, _rawCellData)) {
      _graphemeLen = _rawCellData.hasGrapheme
          ? -1
          : _rawCellData.codepoint == 0
          ? 0
          : 1;
      _metadataCol = _col;
      return;
    }
    _refreshFallback();
  }

  @pragma('vm:prefer-inline')
  CellStyleWords _styleWords(int id) {
    if (!_styleCacheValid) {
      _styleIds.fillRange(0, _styleSlots, 0);
      _styleCacheValid = true;
    }
    // Compare the full row-local ID so a collision only costs a lookup.
    final slot = id & (_styleSlots - 1);
    if (_styleIds[slot] != id) {
      _ensureBindingPosition();
      // Set the ID last so a failed lookup leaves the previous entry intact.
      var words = _styles[slot];
      if (identical(words, _unusedStyle)) {
        words = CellStyleWords();
        _styles[slot] = words;
      }
      bindings.render.rowCellsGetStyle(_handle, words);
      _styleIds[slot] = id;
    }
    return _styles[slot];
  }

  Never _throwInvalidCurrent(RowIterator? rowIterator) {
    if (rowIterator == null) {
      if (_disposed) throw StateError('CellIterator has been disposed');
      throw StateError('CellIterator has not been bound to a row');
    }
    if (rowIterator._positionGeneration != _rowPositionGeneration) {
      if (rowIterator._disposed) {
        throw StateError('RowIterator has been disposed');
      }
      throw StateError('CellIterator has been invalidated by a row update');
    }
    if (rowIterator._renderState!._disposed) {
      throw StateError('RenderState has been disposed');
    }
    throw StateError('CellIterator has been invalidated by a render update');
  }

  static RgbColor? _rgb(int? argb) => argb == null
      ? null
      : RgbColor((argb >> 16) & 0xff, (argb >> 8) & 0xff, argb & 0xff);
}
