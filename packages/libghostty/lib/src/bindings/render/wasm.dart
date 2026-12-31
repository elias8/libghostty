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

@JS('BigInt')
external JSBigInt _bigInt(JSNumber value);

final _zeroRaw = _bigInt(0.toJS);

const _wasmEnumSize = 4;
const _wasmOutputSlotSize = 8;
const _emptyRenderStateCursor = RenderStateCursor(visible: false);

final class WasmRenderBindings(GhosttyExports exports, Layouts layout)
    implements RenderBindings {
  final _raw = _WasmRenderRaw(exports, layout);

  @override
  bool cellGetHasHyperlink(RawCell h) =>
      _required(_raw.cellGetHasHyperlink(h), 'ghostty_cell_get');

  @override
  bool cellGetProtected(RawCell h) =>
      _required(_raw.cellGetProtected(h), 'ghostty_cell_get');

  @override
  CellSemanticContent cellGetSemanticContent(RawCell h) =>
      _required(_raw.cellGetSemanticContent(h), 'ghostty_cell_get');

  @override
  RawCellSummary cellGetSummary(RawCell h) => _raw.cellGetSummary(h);

  @override
  CellWide cellGetWide(RawCell h) =>
      _required(_raw.cellGetWide(h), 'ghostty_cell_get');

  @override
  bool decodeRawCell(RawCellsView view, int index, RawCellData output) =>
      _raw.decodeRawCell(view, index, output);

  @override
  RawCell gridRefCell(RawGridRef r) =>
      _required(_raw.gridRefCell(r), 'ghostty_grid_ref_cell');

  @override
  List<int> gridRefGraphemes(RawGridRef r) =>
      _required(_raw.gridRefGraphemes(r), 'ghostty_grid_ref_graphemes');

  @override
  String? gridRefHyperlinkUri(RawGridRef r) =>
      _optional(_raw.gridRefHyperlinkUri(r), 'ghostty_grid_ref_hyperlink_uri');

  @override
  RawRow gridRefRow(RawGridRef r) =>
      _required(_raw.gridRefRow(r), 'ghostty_grid_ref_row');

  @override
  Style gridRefStyle(RawGridRef r) =>
      _required(_raw.gridRefStyle(r), 'ghostty_grid_ref_style');

  @override
  void renderStateClean(LibGhosttyHandle s) =>
      _check(_raw.renderStateClean(s.value), 'ghostty_render_state_clean');

  @override
  void renderStateFree(LibGhosttyHandle state) =>
      _raw.renderStateFree(state.value);

  @override
  TerminalColors renderStateGetColors(
    LibGhosttyHandle s, [
    TerminalColors? previous,
  ]) => _raw.renderStateGetColors(s.value, previous);

  @override
  RenderStateCursor renderStateGetCursor(LibGhosttyHandle s) =>
      _required(_raw.renderStateGetCursor(s.value), 'ghostty_render_state_get');

  @override
  int renderStateGetImagePlacementsGeneration(LibGhosttyHandle s) =>
      _raw.renderStateGetImagePlacementsGeneration(s.value);

  @override
  List<RenderedKittyPlacement> renderStateGetKittyPlacements(
    LibGhosttyHandle s,
  ) => _raw.renderStateGetKittyPlacements(s.value);

  @override
  RenderOverscan renderStateGetOverscan(LibGhosttyHandle s) => _required(
    _raw.renderStateGetOverscan(s.value),
    'ghostty_render_state_get',
  );

  @override
  RenderOverscan renderStateGetOverscanRequest(LibGhosttyHandle s) => _required(
    _raw.renderStateGetOverscanRequest(s.value),
    'ghostty_render_state_get',
  );

  @override
  RawRenderStateSummary renderStateGetSummary(LibGhosttyHandle s) =>
      _raw.renderStateGetSummary(s.value);

  @override
  LibGhosttyHandle renderStateNew() => .fromAddress(
    _required(_raw.renderStateNew(), 'ghostty_render_state_new'),
  );

  @override
  void renderStateSetDirty(LibGhosttyHandle s, RenderStateDirty d) =>
      _check(_raw.renderStateSetDirty(s.value, d), 'ghostty_render_state_set');

  @override
  void renderStateSetOverscanRequest(
    LibGhosttyHandle s,
    RenderOverscan overscan,
  ) => _check(
    _raw.renderStateSetOverscanRequest(s.value, overscan),
    'ghostty_render_state_set',
  );

  @override
  void renderStateUpdate(LibGhosttyHandle s, LibGhosttyHandle t) => _check(
    _raw.renderStateUpdate(s.value, t.value),
    'ghostty_render_state_update',
  );

  @override
  void rowCellsFree(LibGhosttyHandle h) => _raw.rowCellsFree(h.value);

  @override
  int? rowCellsGetBgColorArgb(LibGhosttyHandle h) =>
      _optionalColor(_raw.rowCellsGetColorArgb(h.value, .bgColor));

  @override
  int? rowCellsGetFgColorArgb(LibGhosttyHandle h) =>
      _optionalColor(_raw.rowCellsGetColorArgb(h.value, .fgColor));

  @override
  int rowCellsGetGraphemeLen(LibGhosttyHandle h) => _required(
    _raw.rowCellsGetGraphemeLen(h.value),
    'ghostty_render_state_row_cells_get',
  );

  @override
  List<int> rowCellsGetGraphemes(LibGhosttyHandle h, int len) => _required(
    _raw.rowCellsGetGraphemes(h.value, len),
    'ghostty_render_state_row_cells_get',
  );

  @override
  bool rowCellsGetHasStyling(LibGhosttyHandle h) => _required(
    _raw.rowCellsGetHasStyling(h.value),
    'ghostty_render_state_row_cells_get',
  );

  @override
  bool rowCellsGetSelected(LibGhosttyHandle h) => _required(
    _raw.rowCellsGetSelected(h.value),
    'ghostty_render_state_row_cells_get',
  );

  @override
  void rowCellsGetStyle(LibGhosttyHandle h, CellStyleWords out) =>
      _raw.rowCellsGetStyle(h.value, out);

  @override
  RawRowCellsSummary rowCellsGetSummary(LibGhosttyHandle h) =>
      _raw.rowCellsGetSummary(h.value);

  @override
  void rowCellsInit(LibGhosttyHandle h, LibGhosttyHandle i) => _check(
    _raw.rowCellsInit(h.value, i.value),
    'ghostty_render_state_row_get',
  );

  @override
  LibGhosttyHandle rowCellsNew() => .fromAddress(
    _required(_raw.rowCellsNew(), 'ghostty_render_state_row_cells_new'),
  );

  @override
  bool rowCellsNext(LibGhosttyHandle h) => _raw.rowCellsNext(h.value);

  @override
  void rowCellsSelect(LibGhosttyHandle h, int x) => _check(
    _raw.rowCellsSelect(h.value, x),
    'ghostty_render_state_row_cells_select',
  );

  @override
  RawRowSummary rowGetSummary(RawRow h) => _raw.rowGetSummary(h);

  @override
  bool rowGetWrap(RawRow h) => _required(_raw.rowGetWrap(h), 'ghostty_row_get');

  @override
  void rowIteratorFree(LibGhosttyHandle h) => _raw.rowIteratorFree(h.value);

  @override
  bool rowIteratorGetDirty(LibGhosttyHandle h) => _required(
    _raw.rowIteratorGetDirty(h.value),
    'ghostty_render_state_row_get',
  );

  @override
  RenderRowId rowIteratorGetId(LibGhosttyHandle h) =>
      _required(_raw.rowIteratorGetId(h.value), 'ghostty_render_state_row_get');

  @override
  int rowIteratorGetViewportY(LibGhosttyHandle h) => _required(
    _raw.rowIteratorGetViewportY(h.value),
    'ghostty_render_state_row_get',
  );

  @override
  RawRow rowIteratorGetRawRow(LibGhosttyHandle h) => _required(
    _raw.rowIteratorGetRawRow(h.value),
    'ghostty_render_state_row_get',
  );

  @override
  ({int startCol, int endCol})? rowIteratorGetSelection(LibGhosttyHandle h) =>
      _optional(
        _raw.rowIteratorGetSelection(h.value),
        'ghostty_render_state_row_get',
      );

  @override
  bool rowIteratorGetRawCells(LibGhosttyHandle h, RawCellsView view) =>
      _raw.rowIteratorGetRawCells(h.value, view);

  @override
  void rowIteratorInit(LibGhosttyHandle h, LibGhosttyHandle s) => _check(
    _raw.rowIteratorInit(h.value, s.value),
    'ghostty_render_state_get',
  );

  @override
  LibGhosttyHandle rowIteratorNew() => .fromAddress(
    _required(_raw.rowIteratorNew(), 'ghostty_render_state_row_iterator_new'),
  );

  @override
  bool rowIteratorNext(LibGhosttyHandle h) => _raw.rowIteratorNext(h.value);

  @override
  int? rowIteratorNextDirty(LibGhosttyHandle h) =>
      _raw.rowIteratorNextDirty(h.value);

  @override
  void rowIteratorSetDirty(LibGhosttyHandle h, {required bool dirty}) => _check(
    _raw.rowIteratorSetDirty(h.value, dirty: dirty),
    'ghostty_render_state_row_set',
  );

  @override
  RawGridRef terminalGridRef(LibGhosttyHandle t, PointTag p, Position v) =>
      _required(
        _raw.terminalGridRef(t.value, p, v),
        'ghostty_terminal_grid_ref',
      );

  @override
  LibGhosttyHandle terminalGridRefTrack(
    LibGhosttyHandle t,
    PointTag p,
    Position v,
  ) => .fromAddress(
    _required(
      _raw.terminalGridRefTrack(t.value, p, v),
      'ghostty_terminal_grid_ref_track',
    ),
  );

  @override
  Position? terminalPointFromGridRef(
    LibGhosttyHandle t,
    RawGridRef r,
    PointTag p,
  ) => _optional(
    _raw.terminalPointFromGridRef(t.value, r, p),
    'ghostty_terminal_point_from_grid_ref',
  );

  @override
  void trackedGridRefFree(LibGhosttyHandle r) =>
      _raw.trackedGridRefFree(r.value);

  @override
  bool trackedGridRefHasValue(LibGhosttyHandle r) =>
      _raw.trackedGridRefHasValue(r.value);

  @override
  Position? trackedGridRefPoint(LibGhosttyHandle r, PointTag p) => _optional(
    _raw.trackedGridRefPoint(r.value, p),
    'ghostty_tracked_grid_ref_point',
  );

  @override
  void trackedGridRefSet(
    LibGhosttyHandle r,
    LibGhosttyHandle t,
    PointTag p,
    Position v,
  ) => _check(
    _raw.trackedGridRefSet(r.value, t.value, p, v),
    'ghostty_tracked_grid_ref_set',
  );

  @override
  RawGridRef? trackedGridRefSnapshot(LibGhosttyHandle r) => _optional(
    _raw.trackedGridRefSnapshot(r.value),
    'ghostty_tracked_grid_ref_snapshot',
  );

  void _check(Result code, String operation) =>
      checkResultCode(code.value, operation: operation);

  T? _optional<T>(CResult<T> result, String operation) {
    if (result.$1 == Result.noValue) return null;
    _check(result.$1, operation);
    return result.$2;
  }

  int? _optionalColor(CResult<int> result) {
    if (result.$1 == .noValue || result.$1 == .invalidValue) return null;
    _check(result.$1, 'ghostty_render_state_row_cells_get');
    return result.$2;
  }

  T _required<T>(CResult<T> result, String operation) {
    checkRequiredCode(result.$1.value, operation: operation);
    return result.$2;
  }
}

final class _WasmRenderRaw._(
  final GhosttyExports _exports,
  final Layouts _layout,
  WasmAllocationOwner owner,
) {
  final _memory = Memory(_exports);
  final _scratch = WasmScratchPool(
    WasmExportScratchAllocator(_exports),
    maxVariableLength: WasmScratchPool.defaultMaxVariableLength,
  );
  final _styleOut = owner.allocate(_layout.styleSize);
  late final int _imageKeys;
  late final int _rowKeys;
  late final int _renderStateKeys;
  late final int _rowCellsKeys;
  late final int _cellKeys;
  final _multiValues = owner.allocate(renderQuerySlots * wasm32PointerSize);
  // Summaries and iterator reads are synchronous and never call back into
  // Dart. Reuse the same space for the row view and iterator pointers.
  final _multiOut = owner.allocate(
    max(_layout.cellsViewSize, renderQuerySlots * _wasmOutputSlotSize),
  );
  final _multiWritten = owner.allocate(wasm32PointerSize);

  factory(GhosttyExports exports, Layouts layout) => WasmAllocationOwner.create(
    exports,
    (owner) => _WasmRenderRaw._(exports, layout, owner),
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

  CResult<bool> cellGetHasHyperlink(RawCell cell) =>
      _cellGetBool(cell, .hasHyperlink);

  CResult<bool> cellGetProtected(RawCell cell) =>
      _cellGetBool(cell, .protected);

  CResult<CellSemanticContent> cellGetSemanticContent(RawCell cell) {
    final raw = _cellGetI32(cell, .semanticContent);
    return (raw.$1, CellSemanticContent.fromValue(raw.$2));
  }

  RawCellSummary cellGetSummary(RawCell cell) {
    checkRequiredCode(
      _exports.ghostty_cell_get_multi(
        cell.opaque as JSBigInt,
        cellSummaryKeys.length,
        _cellKeys,
        _multiValues,
        _multiWritten,
      ),
      operation: 'ghostty_cell_get_multi',
    );
    return (
      codepoint: _memory.readU32(_multiOut),
      styleId: _memory.readU16(_multiOut + _wasmOutputSlotSize),
      wide: .fromValue(_memory.readI32(_multiOut + 2 * _wasmOutputSlotSize)),
    );
  }

  CResult<CellWide> cellGetWide(RawCell cell) {
    final raw = _cellGetI32(cell, .wide);
    return (raw.$1, CellWide.fromValue(raw.$2));
  }

  CResult<RawCell> gridRefCell(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, 8, alignment: 8);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_cell(refPtr, outPtr);
      if (result != 0) {
        return (.fromValue(result), RawCell.fromOpaque(_zeroRaw));
      }
      return (
        .fromValue(result),
        RawCell.fromOpaque(_memory.readU64BigInt(outPtr)),
      );
    } finally {
      frame.release();
    }
  }

  CResult<List<int>> gridRefGraphemes(RawGridRef ref) {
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
      var result = Result.fromValue(
        _exports.ghostty_grid_ref_graphemes(refPtr, buf, bufCount, outLen),
      );
      var len = result == .success || result == .outOfSpace
          ? _memory.readU32(outLen)
          : 0;

      if (result == .outOfSpace) {
        final bigSize = len * 4;
        buf = frame.variableAddress(2, bigSize, alignment: 4);
        result = Result.fromValue(
          _exports.ghostty_grid_ref_graphemes(refPtr, buf, len, outLen),
        );
        if (result == .success || result == .outOfSpace) {
          len = _memory.readU32(outLen);
        }
        if (result != .success) return (result, const []);
        return (
          result,
          [for (var i = 0; i < len; i++) _memory.readU32(buf + i * 4)],
        );
      }
      if (result != .success) return (result, const []);
      return (
        result,
        [for (var i = 0; i < len; i++) _memory.readU32(buf + i * 4)],
      );
    } finally {
      frame.release();
    }
  }

  CResult<String> gridRefHyperlinkUri(RawGridRef ref) {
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
      var result = Result.fromValue(
        _exports.ghostty_grid_ref_hyperlink_uri(refPtr, buf, initSize, outLen),
      );
      var len = result == .success || result == .outOfSpace
          ? _memory.readU32(outLen)
          : 0;

      if (result == .outOfSpace) {
        buf = frame.variableAddress(2, len);
        result = Result.fromValue(
          _exports.ghostty_grid_ref_hyperlink_uri(refPtr, buf, len, outLen),
        );
        if (result == .success || result == .outOfSpace) {
          len = _memory.readU32(outLen);
        }
        if (result != .success) return (result, '');
        return (
          result,
          len == 0 ? '' : decodeBorrowedUtf8(_memory.readBytes(buf, len)),
        );
      }
      if (result != .success) return (result, '');
      return (
        result,
        len == 0 ? '' : decodeBorrowedUtf8(_memory.readBytes(buf, len)),
      );
    } finally {
      frame.release();
    }
  }

  CResult<RawRow> gridRefRow(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, 8, alignment: 8);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_row(refPtr, outPtr);
      if (result != 0) return (.fromValue(result), RawRow.fromOpaque(_zeroRaw));
      return (
        .fromValue(result),
        RawRow.fromOpaque(_memory.readU64BigInt(outPtr)),
      );
    } finally {
      frame.release();
    }
  }

  CResult<Style> gridRefStyle(RawGridRef ref) {
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final stylePtr = frame.variableAddress(1, _layout.styleSize);
      _writeGridRef(refPtr, ref);
      final result = _exports.ghostty_grid_ref_style(refPtr, stylePtr);
      if (result != 0) return (.fromValue(result), const Style());
      return (
        .fromValue(result),
        readWasmStyle(_memory.view, _layout, stylePtr),
      );
    } finally {
      frame.release();
    }
  }

  Result renderStateClean(int state) {
    return .fromValue(_exports.ghostty_render_state_clean(state));
  }

  void renderStateFree(int handle) {
    _exports.ghostty_render_state_free(handle);
  }

  TerminalColors renderStateGetColors(int state, TerminalColors? previous) {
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
          state,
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

  CResult<RenderStateCursor> renderStateGetCursor(int state) {
    final frame = _scratch.acquire();
    try {
      final cursorPtr = frame.variableAddress(
        0,
        _layout.cursorSize,
        alignment: _layout.maxAlignment,
      );
      _memory.writeU32(cursorPtr, _layout.cursorSize);
      final result = Result.fromValue(
        _exports.ghostty_render_state_get(
          state,
          RenderStateData.cursor.value,
          cursorPtr,
        ),
      );
      if (result != .success) return (result, _emptyRenderStateCursor);

      final inViewport =
          _memory.readU8(cursorPtr + _layout.cursorViewportHasValue) != 0;
      final visible = _memory.readU8(cursorPtr + _layout.cursorVisible) != 0;
      final blinking = _memory.readU8(cursorPtr + _layout.cursorBlinking) != 0;
      final passwordInput =
          _memory.readU8(cursorPtr + _layout.cursorPasswordInput) != 0;
      final visualStyle = CursorStyle.fromValue(
        _memory.readI32(cursorPtr + _layout.cursorVisualStyle),
      );
      return (
        result,
        RenderStateCursor(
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
        ),
      );
    } finally {
      frame.release();
    }
  }

  int renderStateGetImagePlacementsGeneration(int state) {
    checkResultCode(
      _exports.ghostty_render_state_get(
        state,
        RenderStateData.imagePlacementsGeneration.value,
        _multiOut,
      ),
      operation: 'ghostty_render_state_get',
    );
    return _memory.readU64(_multiOut);
  }

  List<RenderedKittyPlacement> renderStateGetKittyPlacements(int state) {
    checkResultCode(
      _exports.ghostty_render_state_image_iterator_new(0, _multiOut),
      operation: 'ghostty_render_state_image_iterator_new',
    );
    final iterator = _memory.readPtr(_multiOut);
    try {
      checkResultCode(
        _exports.ghostty_render_state_get(
          state,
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
          _multiWritten,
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

  CResult<RenderOverscan> renderStateGetOverscan(int state) =>
      _renderStateGetOverscan(state, RenderStateData.overscan);

  CResult<RenderOverscan> renderStateGetOverscanRequest(int state) =>
      _renderStateGetOverscan(state, RenderStateData.overscanRequest);

  CResult<RenderOverscan> _renderStateGetOverscan(
    int state,
    RenderStateData data,
  ) {
    final size = _layout.renderOverscanSize;
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, size);
      _zero(outPtr, size);
      final result = Result.fromValue(
        _exports.ghostty_render_state_get(state, data.value, outPtr),
      );
      if (result != .success) {
        return (result, const RenderOverscan(above: 0, below: 0));
      }
      return (
        result,
        RenderOverscan(
          above: _memory.readU16(outPtr + _layout.renderOverscanAbove),
          below: _memory.readU16(outPtr + _layout.renderOverscanBelow),
        ),
      );
    } finally {
      frame.release();
    }
  }

  RawRenderStateSummary renderStateGetSummary(int state) {
    checkRequiredCode(
      _exports.ghostty_render_state_get_multi(
        state,
        renderStateSummaryKeys.length,
        _renderStateKeys,
        _multiValues,
        _multiWritten,
      ),
      operation: 'ghostty_render_state_get_multi',
    );
    return (
      cols: _memory.readU16(_multiOut),
      rows: _memory.readU16(_multiOut + _wasmOutputSlotSize),
      dirty: .fromValue(_memory.readI32(_multiOut + 2 * _wasmOutputSlotSize)),
    );
  }

  CResult<int> renderStateNew() {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = _exports.ghostty_render_state_new(0, outPtr);
      if (result != Result.success.value) return (.fromValue(result), 0);
      return (.fromValue(result), _exports.ghostty_wasm_take_opaque(outPtr));
    } finally {
      frame.release();
    }
  }

  Result renderStateSetDirty(int state, RenderStateDirty dirty) {
    final frame = _scratch.acquire();
    try {
      final valPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      _memory.writeI32(valPtr, dirty.value);
      final result = _exports.ghostty_render_state_set(
        state,
        RenderStateOption.dirty.value,
        valPtr,
      );
      return Result.fromValue(result);
    } finally {
      frame.release();
    }
  }

  Result renderStateSetOverscanRequest(int state, RenderOverscan overscan) {
    final size = _layout.renderOverscanSize;
    final frame = _scratch.acquire();
    try {
      final valuePtr = frame.variableAddress(0, size);
      _zero(valuePtr, size);
      _memory.writeU16(valuePtr + _layout.renderOverscanAbove, overscan.above);
      _memory.writeU16(valuePtr + _layout.renderOverscanBelow, overscan.below);
      return Result.fromValue(
        _exports.ghostty_render_state_set(
          state,
          RenderStateOption.overscan.value,
          valuePtr,
        ),
      );
    } finally {
      frame.release();
    }
  }

  Result renderStateUpdate(int state, int terminal) {
    return .fromValue(_exports.ghostty_render_state_update(state, terminal));
  }

  void rowCellsFree(int handle) {
    _exports.ghostty_render_state_row_cells_free(handle);
  }

  CResult<int> rowCellsGetColorArgb(int cells, RenderStateRowCellsData field) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, _layout.colorRgbSize);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_get(cells, field.value, outPtr),
      );
      if (result != .success) return (result, 0);
      return (result, _packedColor(_memory.view, outPtr));
    } finally {
      frame.release();
    }
  }

  CResult<int> rowCellsGetGraphemeLen(int cells) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_get(
          cells,
          RenderStateRowCellsData.graphemesLen.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, 0);
      return (result, _memory.readU32(outPtr));
    } finally {
      frame.release();
    }
  }

  CResult<List<int>> rowCellsGetGraphemes(int cells, int len) {
    if (len <= 0) return (Result.success, const []);
    final bufSize = len * 4;
    final frame = _scratch.acquire();
    try {
      final bufferPtr = frame.variableAddress(0, _layout.bufferSize);
      final buf = frame.variableAddress(1, bufSize, alignment: 4);
      _memory.writeU32(bufferPtr + _layout.bufferPtr, buf);
      _memory.writeU32(bufferPtr + _layout.bufferCap, len);
      _memory.writeU32(bufferPtr + _layout.bufferLen, 0);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_get(
          cells,
          RenderStateRowCellsData.graphemesBuf.value,
          bufferPtr,
        ),
      );
      if (result != .success) return (result, const []);
      final written = _memory.readU32(bufferPtr + _layout.bufferLen);
      return (
        result,
        [for (var i = 0; i < written; i++) _memory.readU32(buf + i * 4)],
      );
    } finally {
      frame.release();
    }
  }

  CResult<bool> rowCellsGetHasStyling(int cells) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 1);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_get(
          cells,
          RenderStateRowCellsData.hasStyling.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, false);
      return (result, _memory.readU8(outPtr) != 0);
    } finally {
      frame.release();
    }
  }

  CResult<bool> rowCellsGetSelected(int cells) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 1);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_get(
          cells,
          RenderStateRowCellsData.selected.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, false);
      return (result, _memory.readU8(outPtr) != 0);
    } finally {
      frame.release();
    }
  }

  void rowCellsGetStyle(int cells, CellStyleWords out) {
    // This selector has no callbacks, so a single output slot suffices.
    // Read through the current memory view in case the export grew memory.
    final code = _exports.ghostty_render_state_row_cells_get(
      cells,
      RenderStateRowCellsData.style.value,
      _styleOut,
    );
    checkResultCode(code, operation: 'ghostty_render_state_row_cells_get');
    copyWasmStyle(_memory.view, _layout, _styleOut, out);
  }

  RawRowCellsSummary rowCellsGetSummary(int cells) {
    checkRequiredCode(
      _exports.ghostty_render_state_row_cells_get_multi(
        cells,
        rowCellsSummaryKeys.length,
        _rowCellsKeys,
        _multiValues,
        _multiWritten,
      ),
      operation: 'ghostty_render_state_row_cells_get_multi',
    );
    return (
      rawCell: RawCell.fromOpaque(_memory.readU64BigInt(_multiOut)),
      graphemeLen: _memory.readU32(_multiOut + _wasmOutputSlotSize),
      selected: _memory.readU8(_multiOut + 2 * _wasmOutputSlotSize) != 0,
    );
  }

  Result rowCellsInit(int cells, int iterator) {
    _memory.writeU32(_multiOut, cells);
    final result = _exports.ghostty_render_state_row_get(
      iterator,
      RenderStateRowData.cells.value,
      _multiOut,
    );
    return Result.fromValue(result);
  }

  CResult<int> rowCellsNew() {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_cells_new(0, outPtr),
      );
      if (result != .success) return (result, 0);
      return (result, _exports.ghostty_wasm_take_opaque(outPtr));
    } finally {
      frame.release();
    }
  }

  bool rowCellsNext(int cells) =>
      _exports.ghostty_render_state_row_cells_next(cells) != 0;

  Result rowCellsSelect(int cells, int x) {
    return Result.fromValue(
      _exports.ghostty_render_state_row_cells_select(cells, x),
    );
  }

  RawRowSummary rowGetSummary(RawRow row) {
    checkRequiredCode(
      _exports.ghostty_row_get_multi(
        row.opaque as JSBigInt,
        rowSummaryKeys.length,
        _rowKeys,
        _multiValues,
        _multiWritten,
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

  CResult<bool> rowGetWrap(RawRow row) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 1);
      final result = _exports.ghostty_row_get(
        row.opaque as JSBigInt,
        RowData.wrap.value,
        outPtr,
      );
      if (result != 0) return (.fromValue(result), false);
      return (.fromValue(result), _memory.readU8(outPtr) != 0);
    } finally {
      frame.release();
    }
  }

  void rowIteratorFree(int handle) {
    _exports.ghostty_render_state_row_iterator_free(handle);
  }

  CResult<bool> rowIteratorGetDirty(int iterator) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 1);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_get(
          iterator,
          RenderStateRowData.dirty.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, false);
      return (result, _memory.readU8(outPtr) != 0);
    } finally {
      frame.release();
    }
  }

  CResult<RawRow> rowIteratorGetRawRow(int iterator) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 8, alignment: 8);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_get(
          iterator,
          RenderStateRowData.raw.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, RawRow.fromOpaque(_zeroRaw));
      return (result, RawRow.fromOpaque(_memory.readU64BigInt(outPtr)));
    } finally {
      frame.release();
    }
  }

  CResult<int> rowIteratorGetViewportY(int iterator) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 4, alignment: 4);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_get(
          iterator,
          RenderStateRowData.viewportY.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, 0);
      return (result, _memory.readI32(outPtr));
    } finally {
      frame.release();
    }
  }

  CResult<RenderRowId> rowIteratorGetId(int iterator) {
    final size = _layout.renderRowIdSize;
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, size, alignment: 8);
      _zero(outPtr, size);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_get(
          iterator,
          RenderStateRowData.id.value,
          outPtr,
        ),
      );
      if (result != .success) {
        return (result, RenderRowId(word0: BigInt.zero, word1: BigInt.zero));
      }
      BigInt readWord(int index) {
        final address = outPtr + _layout.renderRowIdBits + index * 8;
        return (BigInt.from(_memory.readU32(address + 4)) << 32) |
            BigInt.from(_memory.readU32(address));
      }

      return (result, RenderRowId(word0: readWord(0), word1: readWord(1)));
    } finally {
      frame.release();
    }
  }

  CResult<({int startCol, int endCol})> rowIteratorGetSelection(int iterator) {
    final size = _layout.renderRowSelectionSize;
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, size);
      _zero(outPtr, size);
      _memory.writeU32(outPtr, size);
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_get(
          iterator,
          RenderStateRowData.selection.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, (startCol: 0, endCol: 0));
      return (
        result,
        (
          startCol: _memory.readU16(outPtr + _layout.renderRowSelectionStartX),
          endCol: _memory.readU16(outPtr + _layout.renderRowSelectionEndX),
        ),
      );
    } finally {
      frame.release();
    }
  }

  bool rowIteratorGetRawCells(int iterator, RawCellsView view) {
    final result = Result.fromValue(
      _exports.ghostty_render_state_row_get(
        iterator,
        RenderStateRowData.cellsRaw.value,
        _multiOut,
      ),
    );
    if (result != .success) {
      view.clear();
      return false;
    }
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

  Result rowIteratorInit(int iterator, int renderState) {
    _memory.writeU32(_multiOut, iterator);
    final result = _exports.ghostty_render_state_get(
      renderState,
      RenderStateData.rowIterator.value,
      _multiOut,
    );
    return Result.fromValue(result);
  }

  CResult<int> rowIteratorNew() {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = Result.fromValue(
        _exports.ghostty_render_state_row_iterator_new(0, outPtr),
      );
      if (result != .success) return (result, 0);
      return (result, _exports.ghostty_wasm_take_opaque(outPtr));
    } finally {
      frame.release();
    }
  }

  bool rowIteratorNext(int iterator) {
    return _exports.ghostty_render_state_row_iterator_next(iterator) != 0;
  }

  int? rowIteratorNextDirty(int iterator) {
    final frame = _scratch.acquire();
    try {
      final outY = frame.variableAddress(0, 2, alignment: 2);
      final hasNext = _exports.ghostty_render_state_row_iterator_next_dirty(
        iterator,
        outY,
      );
      return hasNext == 0 ? null : _memory.readU16(outY);
    } finally {
      frame.release();
    }
  }

  Result rowIteratorSetDirty(int iterator, {required bool dirty}) {
    final frame = _scratch.acquire();
    try {
      final valPtr = frame.variableAddress(0, 1);
      _memory.writeU8(valPtr, dirty ? 1 : 0);
      final result = _exports.ghostty_render_state_row_set(
        iterator,
        RenderStateRowOption.dirty.value,
        valPtr,
      );
      return Result.fromValue(result);
    } finally {
      frame.release();
    }
  }

  CResult<RawGridRef> terminalGridRef(
    int terminal,
    PointTag pointTag,
    Position position,
  ) {
    final frame = _scratch.acquire();
    try {
      final pointPtr = frame.variableAddress(0, _layout.pointSize);
      final gridRefPtr = frame.variableAddress(1, _layout.gridRefSize);
      _writePoint(pointPtr, pointTag, position);
      final result = _exports.ghostty_terminal_grid_ref(
        terminal,
        pointPtr,
        gridRefPtr,
      );
      if (result != 0) return (.fromValue(result), (node: 0, x: 0, y: 0));
      return (.fromValue(result), _readGridRef(gridRefPtr));
    } finally {
      frame.release();
    }
  }

  CResult<int> terminalGridRefTrack(
    int terminal,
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
        terminal,
        pointPtr,
        outPtr,
      );
      if (result != Result.success.value) return (.fromValue(result), 0);
      return (.fromValue(result), _exports.ghostty_wasm_take_opaque(outPtr));
    } finally {
      frame.release();
    }
  }

  CResult<Position> terminalPointFromGridRef(
    int terminal,
    RawGridRef ref,
    PointTag pointTag,
  ) {
    final size = _layout.pointCoordinateSize;
    final frame = _scratch.acquire();
    try {
      final refPtr = frame.variableAddress(0, _layout.gridRefSize);
      final outPtr = frame.variableAddress(1, size);
      _writeGridRef(refPtr, ref);
      final result = Result.fromValue(
        _exports.ghostty_terminal_point_from_grid_ref(
          terminal,
          refPtr,
          pointTag.value,
          outPtr,
        ),
      );
      if (result != .success) return (result, const Position(row: 0, col: 0));
      final col = _memory.readU16(outPtr + _layout.pointCoordinateX);
      final row = _memory.readU32(outPtr + _layout.pointCoordinateY);
      return (result, Position(row: row, col: col));
    } finally {
      frame.release();
    }
  }

  void trackedGridRefFree(int ref) {
    _exports.ghostty_tracked_grid_ref_free(ref);
  }

  bool trackedGridRefHasValue(int ref) {
    return _exports.ghostty_tracked_grid_ref_has_value(ref) != 0;
  }

  CResult<Position> trackedGridRefPoint(int ref, PointTag pointTag) {
    final size = _layout.pointCoordinateSize;
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, size);
      final result = Result.fromValue(
        _exports.ghostty_tracked_grid_ref_point(ref, pointTag.value, outPtr),
      );
      if (result != .success) return (result, const Position(row: 0, col: 0));
      final col = _memory.readU16(outPtr + _layout.pointCoordinateX);
      final row = _memory.readU32(outPtr + _layout.pointCoordinateY);
      return (result, Position(row: row, col: col));
    } finally {
      frame.release();
    }
  }

  Result trackedGridRefSet(
    int ref,
    int terminal,
    PointTag pointTag,
    Position position,
  ) {
    final frame = _scratch.acquire();
    try {
      final pointPtr = frame.variableAddress(0, _layout.pointSize);
      _writePoint(pointPtr, pointTag, position);
      final result = _exports.ghostty_tracked_grid_ref_set(
        ref,
        terminal,
        pointPtr,
      );
      return .fromValue(result);
    } finally {
      frame.release();
    }
  }

  CResult<RawGridRef> trackedGridRefSnapshot(int ref) {
    final frame = _scratch.acquire();
    try {
      final gridRefPtr = frame.variableAddress(0, _layout.gridRefSize);
      final result = Result.fromValue(
        _exports.ghostty_tracked_grid_ref_snapshot(ref, gridRefPtr),
      );
      if (result != .success) return (result, (node: 0, x: 0, y: 0));
      return (result, _readGridRef(gridRefPtr));
    } finally {
      frame.release();
    }
  }

  int _callCellGet(RawCell cell, CellData data, int outPtr) =>
      _exports.ghostty_cell_get(cell.opaque as JSBigInt, data.value, outPtr);

  CResult<bool> _cellGetBool(RawCell cell, CellData data) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(0, 1);
      final result = _callCellGet(cell, data, outPtr);
      if (result != 0) return (.fromValue(result), false);
      return (.fromValue(result), _memory.readU8(outPtr) != 0);
    } finally {
      frame.release();
    }
  }

  CResult<int> _cellGetI32(RawCell cell, CellData data) {
    final frame = _scratch.acquire();
    try {
      final outPtr = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = _callCellGet(cell, data, outPtr);
      if (result != 0) return (.fromValue(result), 0);
      return (.fromValue(result), _memory.readI32(outPtr));
    } finally {
      frame.release();
    }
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

  void _zero(int ptr, int len) {
    for (var i = 0; i < len; i++) {
      _memory.writeU8(ptr + i, 0);
    }
  }
}
