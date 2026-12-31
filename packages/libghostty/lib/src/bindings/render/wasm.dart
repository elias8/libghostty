import 'dart:js_interop';
import 'dart:math' show max;
import 'dart:typed_data';

import '../../generated/libghostty_enums.g.dart';
import '../../generated/libghostty_wasm.g.dart';
import '../../types/types.dart';
import '../borrowed_utf8.dart';
import '../result_helpers.dart';
import '../types.dart';
import '../wasm/allocation_owner.dart';
import '../wasm/layouts.dart';
import '../wasm/memory.dart';
import '../wasm/scratch.dart';
import '../wasm/style.dart';
import 'render.dart';

const _wasmEnumSize = 4;
const _wasmOutputSlotSize = 8;

final class WasmRenderBindings._(
  final GhosttyExports _exports,
  final Layouts _layout,
  WasmAllocationOwner owner,
) implements RenderBindings {
  final _memory = Memory(_exports);
  final _scratch = WasmScratchPool(
    WasmExportScratchAllocator(_exports),
    maxVariableLength: WasmScratchPool.defaultMaxVariableLength,
  );
  late final int _imageKeys;
  late final int _rowKeys;
  late final int _renderStateKeys;
  late final int _rowCellsKeys;
  late final int _cellKeys;
  final _multiValues = owner.allocate(renderQuerySlots * wasm32PointerSize);
  // Synchronous render queries and setters never call back into Dart.
  // They can share one aligned buffer until each result is copied.
  final _multiOut = owner.allocate(
    max(
      max(renderQuerySlots * _wasmOutputSlotSize, _layout.styleSize),
      max(
        max(_layout.cellsViewSize, _layout.renderOverscanSize),
        max(_layout.renderRowIdSize, _layout.renderRowSelectionSize),
      ),
    ),
  );

  factory(GhosttyExports exports, Layouts layout) => WasmAllocationOwner.create(
    exports,
    (owner) => WasmRenderBindings._(exports, layout, owner),
  );

  this {
    for (var i = 0; i < renderQuerySlots; i++) {
      _memory.writePtr(
        _multiValues + i * wasm32PointerSize,
        _multiOut + i * _wasmOutputSlotSize,
      );
    }
    _imageKeys = _writeKeys(owner, imagePlacementKeys.map((key) => key.value));
    _rowKeys = _writeKeys(owner, rowSummaryKeys.map((key) => key.value));
    _renderStateKeys = _writeKeys(
      owner,
      renderStateSummaryKeys.map((key) => key.value),
    );
    _rowCellsKeys = _writeKeys(
      owner,
      rowCellsSummaryKeys.map((key) => key.value),
    );
    _cellKeys = _writeKeys(owner, cellSummaryKeys.map((key) => key.value));
  }

  @override
  bool cellGetHasHyperlink(RawCell cell) => _cellGetBool(cell, .hasHyperlink);

  @override
  bool cellGetProtected(RawCell cell) => _cellGetBool(cell, .protected);

  @override
  CellSemanticContent cellGetSemanticContent(RawCell cell) {
    return .fromValue(_cellGetI32(cell, .semanticContent));
  }

  @override
  RawCellSummary cellGetSummary(RawCell cell) {
    checkResultCode(
      _exports.ghostty_cell_get_multi(
        cell.opaque as JSBigInt,
        cellSummaryKeys.length,
        _cellKeys,
        _multiValues,
        0,
      ),
      operation: 'ghostty_cell_get_multi',
    );
    return (
      codepoint: _memory.readU32(_multiOut),
      styleId: _memory.readU16(_multiOut + _wasmOutputSlotSize),
      wide: .fromValue(_memory.readI32(_multiOut + 2 * _wasmOutputSlotSize)),
    );
  }

  @override
  CellWide cellGetWide(RawCell cell) {
    return .fromValue(_cellGetI32(cell, .wide));
  }

  @override
  RawCell gridRefCell(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, 8, alignment: 8);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_cell(refPtr, outPtr);
      checkResultCode(result, operation: 'ghostty_grid_ref_cell');
      return RawCell.fromOpaque(_memory.readU64BigInt(outPtr));
    } finally {
      frame.release();
    }
  }

  @override
  List<int> gridRefGraphemes(RawGridRef ref) {
    const bufCount = 32;
    const bufSize = bufCount * 4;
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outLen = frame.variableAddress(
        1,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      var buf = frame.variableAddress(2, bufSize, alignment: 4);
      _writeGridRef(refPtr, ref);
      var result = _exports.ghostty_grid_ref_graphemes(
        refPtr,
        buf,
        bufCount,
        outLen,
      );
      if (result == Result.outOfSpace.value) {
        final capacity = _memory.readU32(outLen);
        buf = frame.variableAddress(2, capacity * 4, alignment: 4);
        result = _exports.ghostty_grid_ref_graphemes(
          refPtr,
          buf,
          capacity,
          outLen,
        );
      }
      checkResultCode(result, operation: 'ghostty_grid_ref_graphemes');
      final len = _memory.readU32(outLen);
      return [for (var i = 0; i < len; i++) _memory.readU32(buf + i * 4)];
    } finally {
      frame.release();
    }
  }

  @override
  String? gridRefHyperlinkUri(RawGridRef ref) {
    const initSize = 256;
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outLen = frame.variableAddress(
        1,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      var buf = frame.variableAddress(2, initSize);
      _writeGridRef(refPtr, ref);
      var result = _exports.ghostty_grid_ref_hyperlink_uri(
        refPtr,
        buf,
        initSize,
        outLen,
      );
      if (result == Result.outOfSpace.value) {
        final capacity = _memory.readU32(outLen);
        buf = frame.variableAddress(2, capacity);
        result = _exports.ghostty_grid_ref_hyperlink_uri(
          refPtr,
          buf,
          capacity,
          outLen,
        );
      }
      if (result == Result.noValue.value) return null;
      checkResultCode(result, operation: 'ghostty_grid_ref_hyperlink_uri');
      final len = _memory.readU32(outLen);
      return len == 0 ? '' : decodeBorrowedUtf8(_memory.readBytes(buf, len));
    } finally {
      frame.release();
    }
  }

  @override
  RawRow gridRefRow(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, 8, alignment: 8);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_row(refPtr, outPtr);
      checkResultCode(result, operation: 'ghostty_grid_ref_row');
      return RawRow.fromOpaque(_memory.readU64BigInt(outPtr));
    } finally {
      frame.release();
    }
  }

  @override
  Style gridRefStyle(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final stylePtr = frame.variableAddress(1, _layout.styleSize);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_style(refPtr, stylePtr);
      checkResultCode(result, operation: 'ghostty_grid_ref_style');
      return readWasmStyle(_memory.view, _layout, stylePtr);
    } finally {
      frame.release();
    }
  }

  @override
  void renderStateClean(LibGhosttyHandle state) {
    checkResultCode(
      _exports.ghostty_render_state_clean(state.value),
      operation: 'ghostty_render_state_clean',
    );
  }

  @override
  void renderStateFree(LibGhosttyHandle handle) {
    _exports.ghostty_render_state_free(handle.value);
  }

  @override
  TerminalColors renderStateGetColors(
    LibGhosttyHandle state, [
    TerminalColors? previous,
  ]) {
    final frame = _scratch.acquire();
    try {
      final colorsPtr = frame.variableAddress(
        0,
        _layout.colorsSize,
        alignment: _layout.maxAlignment,
      );
      _memory.writeU32(colorsPtr, _layout.colorsSize);
      checkResultCode(
        _exports.ghostty_render_state_get(
          state.value,
          RenderStateData.colors.value,
          colorsPtr,
        ),
        operation: 'ghostty_render_state_get',
      );

      final bytes = _memory.view;
      final palette = previous?.palette;
      List<RgbColor>? updatedPalette;
      for (var i = 0; i < 256; i++) {
        final color = _packedColor(
          bytes,
          colorsPtr + _layout.colorsPalette + i * _layout.colorRgbSize,
        );
        if (palette != null && palette[i].toArgb32 == color) continue;
        updatedPalette ??= palette == null
            ? List.filled(256, const RgbColor(0, 0, 0))
            : List.of(palette, growable: false);
        updatedPalette[i] = unpackRgb(color);
      }
      return snapshotColors(
        previous,
        updatedPalette,
        foreground: _packedColor(bytes, colorsPtr + _layout.colorsFg),
        background: _packedColor(bytes, colorsPtr + _layout.colorsBg),
        cursor: bytes.getUint8(colorsPtr + _layout.colorsCursorHasValue) != 0
            ? _packedColor(bytes, colorsPtr + _layout.colorsCursor)
            : null,
      );
    } finally {
      frame.release();
    }
  }

  int _packedColor(ByteData bytes, int offset) =>
      0xFF000000 |
      (bytes.getUint8(offset + _layout.colorRgbR) << 16) |
      (bytes.getUint8(offset + _layout.colorRgbG) << 8) |
      bytes.getUint8(offset + _layout.colorRgbB);

  @override
  RenderStateCursor renderStateGetCursor(LibGhosttyHandle state) {
    final frame = _scratch.acquire();
    try {
      final cursorPtr = frame.variableAddress(
        0,
        _layout.cursorSize,
        alignment: _layout.maxAlignment,
      );
      _memory.writeU32(cursorPtr, _layout.cursorSize);
      final result = _exports.ghostty_render_state_get(
        state.value,
        RenderStateData.cursor.value,
        cursorPtr,
      );
      checkResultCode(result, operation: 'ghostty_render_state_get');

      final inViewport =
          _memory.readU8(cursorPtr + _layout.cursorViewportHasValue) != 0;
      final visible = _memory.readU8(cursorPtr + _layout.cursorVisible) != 0;
      final blinking = _memory.readU8(cursorPtr + _layout.cursorBlinking) != 0;
      final passwordInput =
          _memory.readU8(cursorPtr + _layout.cursorPasswordInput) != 0;
      final visualStyle = CursorStyle.fromValue(
        _memory.readI32(cursorPtr + _layout.cursorVisualStyle),
      );
      return RenderStateCursor(
        viewportHasValue: inViewport,
        viewportX: inViewport
            ? _memory.readU16(cursorPtr + _layout.cursorViewportX)
            : 0,
        viewportY: inViewport
            ? _memory.readU16(cursorPtr + _layout.cursorViewportY)
            : 0,
        wideTail:
            inViewport &&
            _memory.readU8(cursorPtr + _layout.cursorWideTail) != 0,
        visible: visible,
        blinking: blinking,
        passwordInput: passwordInput,
        visualStyle: visualStyle,
      );
    } finally {
      frame.release();
    }
  }

  @override
  int renderStateGetImagePlacementsGeneration(LibGhosttyHandle state) {
    checkResultCode(
      _exports.ghostty_render_state_get(
        state.value,
        RenderStateData.imagePlacementsGeneration.value,
        _multiOut,
      ),
      operation: 'ghostty_render_state_get',
    );
    return _memory.readU64(_multiOut);
  }

  @override
  List<RenderedKittyPlacement> renderStateGetKittyPlacements(
    LibGhosttyHandle state,
  ) {
    checkResultCode(
      _exports.ghostty_render_state_image_iterator_new(0, _multiOut),
      operation: 'ghostty_render_state_image_iterator_new',
    );
    final iterator = _memory.readPtr(_multiOut);
    try {
      checkResultCode(
        _exports.ghostty_render_state_get(
          state.value,
          RenderStateData.imageIterator.value,
          _multiOut,
        ),
        operation: 'ghostty_render_state_get',
      );
      final placements = <RenderedKittyPlacement>[];
      int word(int index) =>
          _memory.readU32(_multiOut + index * _wasmOutputSlotSize);
      while (_exports.ghostty_render_state_image_iterator_next(iterator) != 0) {
        final result = _exports.ghostty_render_state_image_get_multi(
          iterator,
          imagePlacementKeys.length,
          _imageKeys,
          _multiValues,
          0,
        );
        if (result == Result.noValue.value) continue;
        checkResultCode(
          result,
          operation: 'ghostty_render_state_image_get_multi',
        );
        placements.add(readKittyPlacement(_memory.readU64(_multiOut), word));
      }
      return placements;
    } finally {
      _exports.ghostty_render_state_image_iterator_free(iterator);
    }
  }

  @override
  RenderOverscan renderStateGetOverscan(LibGhosttyHandle state) =>
      _renderStateGetOverscan(state, RenderStateData.overscan);

  @override
  RenderOverscan renderStateGetOverscanRequest(LibGhosttyHandle state) =>
      _renderStateGetOverscan(state, RenderStateData.overscanRequest);

  RenderOverscan _renderStateGetOverscan(
    LibGhosttyHandle state,
    RenderStateData data,
  ) {
    final result = _exports.ghostty_render_state_get(
      state.value,
      data.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_get');
    return RenderOverscan(
      above: _memory.readU16(_multiOut + _layout.renderOverscanAbove),
      below: _memory.readU16(_multiOut + _layout.renderOverscanBelow),
    );
  }

  @override
  RawRenderStateSummary renderStateGetSummary(LibGhosttyHandle state) {
    checkResultCode(
      _exports.ghostty_render_state_get_multi(
        state.value,
        renderStateSummaryKeys.length,
        _renderStateKeys,
        _multiValues,
        0,
      ),
      operation: 'ghostty_render_state_get_multi',
    );
    return (
      cols: _memory.readU16(_multiOut),
      rows: _memory.readU16(_multiOut + _wasmOutputSlotSize),
      dirty: .fromValue(_memory.readI32(_multiOut + 2 * _wasmOutputSlotSize)),
    );
  }

  @override
  LibGhosttyHandle renderStateNew() {
    final result = _exports.ghostty_render_state_new(0, _multiOut);
    checkResultCode(result, operation: 'ghostty_render_state_new');
    return .fromAddress(_exports.ghostty_wasm_take_opaque(_multiOut));
  }

  @override
  void renderStateSetDirty(LibGhosttyHandle state, RenderStateDirty dirty) {
    _memory.writeI32(_multiOut, dirty.value);
    final result = _exports.ghostty_render_state_set(
      state.value,
      RenderStateOption.dirty.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_set');
  }

  @override
  void renderStateSetOverscanRequest(
    LibGhosttyHandle state,
    RenderOverscan overscan,
  ) {
    _memory.writeU16(_multiOut + _layout.renderOverscanAbove, overscan.above);
    _memory.writeU16(_multiOut + _layout.renderOverscanBelow, overscan.below);
    checkResultCode(
      _exports.ghostty_render_state_set(
        state.value,
        RenderStateOption.overscan.value,
        _multiOut,
      ),
      operation: 'ghostty_render_state_set',
    );
  }

  @override
  void renderStateUpdate(LibGhosttyHandle state, LibGhosttyHandle terminal) {
    checkResultCode(
      _exports.ghostty_render_state_update(state.value, terminal.value),
      operation: 'ghostty_render_state_update',
    );
  }

  @override
  void rowCellsFree(LibGhosttyHandle handle) {
    _exports.ghostty_render_state_row_cells_free(handle.value);
  }

  @override
  int? rowCellsGetBgColorArgb(LibGhosttyHandle cells) =>
      _color(cells, .bgColor);

  @override
  int? rowCellsGetFgColorArgb(LibGhosttyHandle cells) =>
      _color(cells, .fgColor);

  int? _color(LibGhosttyHandle cells, RenderStateRowCellsData field) {
    final result = _exports.ghostty_render_state_row_cells_get(
      cells.value,
      field.value,
      _multiOut,
    );
    if (result == Result.noValue.value) return null;
    checkResultCode(result, operation: 'ghostty_render_state_row_cells_get');
    return _packedColor(_memory.view, _multiOut);
  }

  @override
  int rowCellsGetGraphemeLen(LibGhosttyHandle cells) {
    final result = _exports.ghostty_render_state_row_cells_get(
      cells.value,
      RenderStateRowCellsData.graphemesLen.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_cells_get');
    return _memory.readU32(_multiOut);
  }

  @override
  List<int> rowCellsGetGraphemes(LibGhosttyHandle cells, int len) {
    if (len <= 0) return const [];
    final bufSize = len * 4;
    final frame = _scratch.acquire();
    try {
      final bufferPtr = frame.variableAddress(0, _layout.bufferSize);
      final buf = frame.variableAddress(1, bufSize, alignment: 4);
      _memory.writeU32(bufferPtr + _layout.bufferPtr, buf);
      _memory.writeU32(bufferPtr + _layout.bufferCap, len);
      _memory.writeU32(bufferPtr + _layout.bufferLen, 0);
      final result = _exports.ghostty_render_state_row_cells_get(
        cells.value,
        RenderStateRowCellsData.graphemesBuf.value,
        bufferPtr,
      );
      checkResultCode(result, operation: 'ghostty_render_state_row_cells_get');
      final written = _memory.readU32(bufferPtr + _layout.bufferLen);
      if (written > len) throw StateError('Invalid grapheme codepoint count.');
      return [for (var i = 0; i < written; i++) _memory.readU32(buf + i * 4)];
    } finally {
      frame.release();
    }
  }

  @override
  bool rowCellsGetHasStyling(LibGhosttyHandle cells) =>
      _cellFlag(cells, .hasStyling);

  @override
  bool rowCellsGetSelected(LibGhosttyHandle cells) =>
      _cellFlag(cells, .selected);

  bool _cellFlag(LibGhosttyHandle cells, RenderStateRowCellsData field) {
    final result = _exports.ghostty_render_state_row_cells_get(
      cells.value,
      field.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_cells_get');
    return _memory.readU8(_multiOut) != 0;
  }

  @override
  void rowCellsGetStyle(LibGhosttyHandle cells, CellStyleWords out) {
    // Read through the current memory view in case the export grew memory.
    final code = _exports.ghostty_render_state_row_cells_get(
      cells.value,
      RenderStateRowCellsData.style.value,
      _multiOut,
    );
    checkResultCode(code, operation: 'ghostty_render_state_row_cells_get');
    copyWasmStyle(_memory.view, _layout, _multiOut, out);
  }

  @override
  RawRowCellsSummary rowCellsGetSummary(LibGhosttyHandle cells) {
    checkResultCode(
      _exports.ghostty_render_state_row_cells_get_multi(
        cells.value,
        rowCellsSummaryKeys.length,
        _rowCellsKeys,
        _multiValues,
        0,
      ),
      operation: 'ghostty_render_state_row_cells_get_multi',
    );
    return (
      rawCell: RawCell.fromOpaque(_memory.readU64BigInt(_multiOut)),
      graphemeLen: _memory.readU32(_multiOut + _wasmOutputSlotSize),
      selected: _memory.readU8(_multiOut + 2 * _wasmOutputSlotSize) != 0,
    );
  }

  @override
  void rowCellsInit(LibGhosttyHandle cells, LibGhosttyHandle iterator) {
    _memory.writeU32(_multiOut, cells.value);
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.cells.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
  }

  @override
  LibGhosttyHandle rowCellsNew() {
    final result = _exports.ghostty_render_state_row_cells_new(0, _multiOut);
    checkResultCode(result, operation: 'ghostty_render_state_row_cells_new');
    return .fromAddress(_exports.ghostty_wasm_take_opaque(_multiOut));
  }

  @override
  bool rowCellsNext(LibGhosttyHandle cells) =>
      _exports.ghostty_render_state_row_cells_next(cells.value) != 0;

  @override
  void rowCellsSelect(LibGhosttyHandle cells, int x) {
    checkResultCode(
      _exports.ghostty_render_state_row_cells_select(cells.value, x),
      operation: 'ghostty_render_state_row_cells_select',
    );
  }

  @override
  RawRowSummary rowGetSummary(RawRow row) {
    checkResultCode(
      _exports.ghostty_row_get_multi(
        row.opaque as JSBigInt,
        rowSummaryKeys.length,
        _rowKeys,
        _multiValues,
        0,
      ),
      operation: 'ghostty_row_get_multi',
    );
    return (
      wrap: _memory.readU8(_multiOut) != 0,
      wrapContinuation: _memory.readU8(_multiOut + _wasmOutputSlotSize) != 0,
      grapheme: _memory.readU8(_multiOut + 2 * _wasmOutputSlotSize) != 0,
      styled: _memory.readU8(_multiOut + 3 * _wasmOutputSlotSize) != 0,
      hyperlink: _memory.readU8(_multiOut + 4 * _wasmOutputSlotSize) != 0,
      semanticPrompt: .fromValue(
        _memory.readI32(_multiOut + 5 * _wasmOutputSlotSize),
      ),
      kittyVirtualPlaceholder:
          _memory.readU8(_multiOut + 6 * _wasmOutputSlotSize) != 0,
    );
  }

  @override
  bool rowGetWrap(RawRow row) {
    final result = _exports.ghostty_row_get(
      row.opaque as JSBigInt,
      RowData.wrap.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_row_get');
    return _memory.readU8(_multiOut) != 0;
  }

  @override
  void rowIteratorFree(LibGhosttyHandle handle) {
    _exports.ghostty_render_state_row_iterator_free(handle.value);
  }

  @override
  bool rowIteratorGetDirty(LibGhosttyHandle iterator) {
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.dirty.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    return _memory.readU8(_multiOut) != 0;
  }

  @override
  RawRow rowIteratorGetRawRow(LibGhosttyHandle iterator) {
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.raw.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    return RawRow.fromOpaque(_memory.readU64BigInt(_multiOut));
  }

  @override
  int rowIteratorGetViewportY(LibGhosttyHandle iterator) {
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.viewportY.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    return _memory.readI32(_multiOut);
  }

  @override
  RenderRowId rowIteratorGetId(LibGhosttyHandle iterator) {
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.id.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    BigInt readWord(int index) {
      final address = _multiOut + _layout.renderRowIdBits + index * 8;
      return (BigInt.from(_memory.readU32(address + 4)) << 32) |
          BigInt.from(_memory.readU32(address));
    }

    return RenderRowId(word0: readWord(0), word1: readWord(1));
  }

  @override
  ({int startCol, int endCol})? rowIteratorGetSelection(
    LibGhosttyHandle iterator,
  ) {
    _memory.writeU32(_multiOut, _layout.renderRowSelectionSize);
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.selection.value,
      _multiOut,
    );
    if (result == Result.noValue.value) return null;
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    return (
      startCol: _memory.readU16(_multiOut + _layout.renderRowSelectionStartX),
      endCol: _memory.readU16(_multiOut + _layout.renderRowSelectionEndX),
    );
  }

  @override
  bool rowIteratorGetRawCells(LibGhosttyHandle iterator, RawCellsView view) {
    final result = _exports.ghostty_render_state_row_get(
      iterator.value,
      RenderStateRowData.cellsRaw.value,
      _multiOut,
    );
    view.clear();
    if (result == Result.unsupported.value) return false;
    checkResultCode(result, operation: 'ghostty_render_state_row_get');
    final address = _memory.readPtr(_multiOut + _layout.cellsViewPtr);
    final length = _memory.readU32(_multiOut + _layout.cellsViewLen);
    if (address == 0 && length != 0) {
      throw StateError('GhosttyCellsView has a null pointer with cells.');
    }
    final byteLength = length * _layout.cellLayout.size;
    if (usesCellAddress) {
      _memory.checkRange(address, byteLength);
      var reader = view.webCells;
      if (reader == null || !identical(reader.memory, _memory)) {
        reader = view.webCells = WebCells.borrowed(_memory);
      }
      reader.reset();
    } else {
      var reader = view.webCells;
      if (reader == null || reader.bytes!.length != byteLength) {
        final data = JSDataView(JSArrayBuffer(byteLength)).toDart;
        reader = view.webCells = WebCells.copied(data);
      }
      _memory.copyInto(address, reader.bytes!.toJS);
    }
    view.set(
      address: address,
      length: length,
      direct: _layout.cellLayout.supportsDirectRead,
    );
    return true;
  }

  @override
  bool decodeRawCell(RawCellsView view, int index, RawCellData output) {
    if (index < 0 || index >= view.length) return false;
    final address =
        (usesCellAddress ? view.address : 0) + index * _layout.cellLayout.size;
    final bytes = view.webCells!.data;
    _layout.cellLayout.decodeWordsInto(
      bytes.getUint32(address, Endian.little),
      bytes.getUint32(address + 4, Endian.little),
      output,
    );
    return true;
  }

  @override
  void rowIteratorInit(
    LibGhosttyHandle iterator,
    LibGhosttyHandle renderState,
  ) {
    _memory.writeU32(_multiOut, iterator.value);
    final result = _exports.ghostty_render_state_get(
      renderState.value,
      RenderStateData.rowIterator.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_get');
  }

  @override
  LibGhosttyHandle rowIteratorNew() {
    final result = _exports.ghostty_render_state_row_iterator_new(0, _multiOut);
    checkResultCode(result, operation: 'ghostty_render_state_row_iterator_new');
    return .fromAddress(_exports.ghostty_wasm_take_opaque(_multiOut));
  }

  @override
  bool rowIteratorNext(LibGhosttyHandle iterator) {
    return _exports.ghostty_render_state_row_iterator_next(iterator.value) != 0;
  }

  @override
  int? rowIteratorNextDirty(LibGhosttyHandle iterator) {
    final hasNext = _exports.ghostty_render_state_row_iterator_next_dirty(
      iterator.value,
      _multiOut,
    );
    return hasNext == 0 ? null : _memory.readU16(_multiOut);
  }

  @override
  void rowIteratorSetDirty(LibGhosttyHandle iterator, {required bool dirty}) {
    _memory.writeU8(_multiOut, dirty ? 1 : 0);
    final result = _exports.ghostty_render_state_row_set(
      iterator.value,
      RenderStateRowOption.dirty.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_render_state_row_set');
  }

  @override
  RawGridRef terminalGridRef(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    final frame = _scratch.acquire();
    try {
      final pointPtr = frame.variableAddress(0, _layout.pointSize);
      final gridRefPtr = frame.variableAddress(1, _layout.gridRefSize);
      _writePoint(pointPtr, pointTag, position);
      final result = _exports.ghostty_terminal_grid_ref(
        terminal.value,
        pointPtr,
        gridRefPtr,
      );
      checkResultCode(result, operation: 'ghostty_terminal_grid_ref');
      return _readGridRef(gridRefPtr);
    } finally {
      frame.release();
    }
  }

  @override
  LibGhosttyHandle terminalGridRefTrack(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    final frame = _scratch.acquire();
    try {
      final pointPtr = frame.variableAddress(0, _layout.pointSize);
      final outPtr = frame.variableAddress(
        1,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      _writePoint(pointPtr, pointTag, position);
      final result = _exports.ghostty_terminal_grid_ref_track(
        terminal.value,
        pointPtr,
        outPtr,
      );
      checkResultCode(result, operation: 'ghostty_terminal_grid_ref_track');
      return .fromAddress(_exports.ghostty_wasm_take_opaque(outPtr));
    } finally {
      frame.release();
    }
  }

  @override
  Position? terminalPointFromGridRef(
    LibGhosttyHandle terminal,
    RawGridRef ref,
    PointTag pointTag,
  ) {
    final size = _layout.pointCoordinateSize;
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, size);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_terminal_point_from_grid_ref(
        terminal.value,
        refPtr,
        pointTag.value,
        outPtr,
      );
      if (result == Result.noValue.value) return null;
      checkResultCode(
        result,
        operation: 'ghostty_terminal_point_from_grid_ref',
      );
      final col = _memory.readU16(outPtr + _layout.pointCoordinateX);
      final row = _memory.readU32(outPtr + _layout.pointCoordinateY);
      return Position(row: row, col: col);
    } finally {
      frame.release();
    }
  }

  @override
  void trackedGridRefFree(LibGhosttyHandle ref) {
    _exports.ghostty_tracked_grid_ref_free(ref.value);
  }

  @override
  bool trackedGridRefHasValue(LibGhosttyHandle ref) {
    return _exports.ghostty_tracked_grid_ref_has_value(ref.value) != 0;
  }

  @override
  Position? trackedGridRefPoint(LibGhosttyHandle ref, PointTag pointTag) {
    final size = _layout.pointCoordinateSize;
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, size);
      final result = _exports.ghostty_tracked_grid_ref_point(
        ref.value,
        pointTag.value,
        outPtr,
      );
      if (result == Result.noValue.value) return null;
      checkResultCode(result, operation: 'ghostty_tracked_grid_ref_point');
      final col = _memory.readU16(outPtr + _layout.pointCoordinateX);
      final row = _memory.readU32(outPtr + _layout.pointCoordinateY);
      return Position(row: row, col: col);
    } finally {
      frame.release();
    }
  }

  @override
  void trackedGridRefSet(
    LibGhosttyHandle ref,
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    final frame = _scratch.acquire();
    try {
      final pointPtr = frame.variableAddress(0, _layout.pointSize);
      _writePoint(pointPtr, pointTag, position);
      final result = _exports.ghostty_tracked_grid_ref_set(
        ref.value,
        terminal.value,
        pointPtr,
      );
      checkResultCode(result, operation: 'ghostty_tracked_grid_ref_set');
    } finally {
      frame.release();
    }
  }

  @override
  RawGridRef? trackedGridRefSnapshot(LibGhosttyHandle ref) {
    final frame = _scratch.acquire();
    try {
      final gridRefPtr = frame.variableAddress(0, _layout.gridRefSize);
      final result = _exports.ghostty_tracked_grid_ref_snapshot(
        ref.value,
        gridRefPtr,
      );
      if (result == Result.noValue.value) return null;
      checkResultCode(result, operation: 'ghostty_tracked_grid_ref_snapshot');
      return _readGridRef(gridRefPtr);
    } finally {
      frame.release();
    }
  }

  bool _cellGetBool(RawCell cell, CellData data) {
    final result = _exports.ghostty_cell_get(
      cell.opaque as JSBigInt,
      data.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_cell_get');
    return _memory.readU8(_multiOut) != 0;
  }

  int _cellGetI32(RawCell cell, CellData data) {
    final result = _exports.ghostty_cell_get(
      cell.opaque as JSBigInt,
      data.value,
      _multiOut,
    );
    checkResultCode(result, operation: 'ghostty_cell_get');
    return _memory.readI32(_multiOut);
  }

  RawGridRef _readGridRef(int ptr) {
    return (
      node: _memory.readPtr(ptr + _layout.gridRefNode),
      x: _memory.readU16(ptr + _layout.gridRefX),
      y: _memory.readU16(ptr + _layout.gridRefY),
    );
  }

  void _writeGridRef(int ptr, RawGridRef ref) {
    _memory.writeU32(ptr + _layout.gridRefNode, ref.node);
    _memory.writeU16(ptr + _layout.gridRefX, ref.x);
    _memory.writeU16(ptr + _layout.gridRefY, ref.y);
  }

  int _writeKeys(WasmAllocationOwner owner, Iterable<int> keys) {
    final pointer = owner.allocate(keys.length * _wasmEnumSize);
    var offset = pointer;
    for (final key in keys) {
      _memory.writeU32(offset, key);
      offset += _wasmEnumSize;
    }
    return pointer;
  }

  void _writePoint(int pointPtr, PointTag pointTag, Position position) {
    _memory.writeU32(pointPtr, pointTag.value);
    _memory.writeU16(pointPtr + _layout.pointX, position.col);
    _memory.writeU32(pointPtr + _layout.pointY, position.row);
  }
}
