import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../generated/libghostty.g.dart'
    as native
    show
        CellsView,
        RenderStateCursor,
        RenderStateOverscan,
        RenderStateRowId,
        Style,
        ghostty_type_json;
import '../../generated/libghostty.g.dart'
    hide
        Allocator,
        ClipboardContent,
        ClipboardWrite,
        MouseEncoderSize,
        RenderStateCursor,
        RenderStateOverscan,
        RenderStateRowId,
        SgrAttribute,
        String,
        Style;
import '../../generated/libghostty_enums.g.dart';
import '../../types/types.dart';
import '../borrowed_utf8.dart';
import '../native_scratch.dart';
import '../native_style.dart';
import '../result_helpers.dart';
import '../types.dart';
import '../wasm/layouts.dart' show PackedCellLayout;
import 'render.dart';

// The style selector copies 16 bytes without allocating or calling back.
// Keep the general binding non-leaf for variable-length grapheme copies.
@Native<Int Function(RenderStateRowCells, UnsignedInt, Pointer<native.Style>)>(
  symbol: 'ghostty_render_state_row_cells_get',
  assetId: 'package:libghostty/libghostty.dart',
  isLeaf: true,
)
external int _getCellStyle(
  RenderStateRowCells cells,
  int data,
  Pointer<native.Style> out,
);

final PackedCellLayout _packedCellLayout = _loadPackedCellLayout();
final _rowIdWordMask = (BigInt.one << 64) - BigInt.one;

PackedCellLayout _loadPackedCellLayout() {
  final root = jsonDecode(
    native.ghostty_type_json().cast<Utf8>().toDartString(),
  );
  if (root is! Map<String, dynamic> || root['types'] is! Map<String, dynamic>) {
    throw const FormatException('Invalid libghostty type metadata.');
  }
  return PackedCellLayout.fromTypes(root['types'] as Map<String, dynamic>);
}

const RawRenderStateSummary _emptyRenderStateSummary = (
  cols: 0,
  rows: 0,
  dirty: .false$,
);
const _emptyRenderStateCursor = RenderStateCursor(visible: false);
const RawRowSummary _emptyRowSummary = (
  wrap: false,
  wrapContinuation: false,
  grapheme: false,
  styled: false,
  hyperlink: false,
  semanticPrompt: .none,
  kittyVirtualPlaceholder: false,
);

final class FfiRenderBindings() implements RenderBindings {
  final _scratch = ScratchBuffer(renderScratch, _FfiRenderRaw.new);
  _FfiRenderRaw get _raw => _scratch.value;

  @override
  bool cellGetHasHyperlink(RawCell h) =>
      _required(_raw.cellGetHasHyperlink(h.value), 'ghostty_cell_get');

  @override
  bool cellGetProtected(RawCell h) =>
      _required(_raw.cellGetProtected(h.value), 'ghostty_cell_get');

  @override
  CellSemanticContent cellGetSemanticContent(RawCell h) =>
      _required(_raw.cellGetSemanticContent(h.value), 'ghostty_cell_get');

  @override
  RawCellSummary cellGetSummary(RawCell h) => _raw.cellGetSummary(h.value);

  @override
  CellWide cellGetWide(RawCell h) =>
      _required(_raw.cellGetWide(h.value), 'ghostty_cell_get');

  @override
  @pragma('vm:prefer-inline')
  bool decodeRawCell(RawCellsView view, int index, RawCellData output) {
    if (index < 0 || index >= view.length || view.address == 0) return false;
    final raw = Pointer<Uint64>.fromAddress(
      view.address + index * _packedCellLayout.size,
    ).value;
    _packedCellLayout.decodeInto(raw, output);
    return true;
  }

  @override
  RawCell gridRefCell(RawGridRef r) =>
      RawCell(_required(_raw.gridRefCell(r), 'ghostty_grid_ref_cell'));

  @override
  List<int> gridRefGraphemes(RawGridRef r) =>
      _required(_raw.gridRefGraphemes(r), 'ghostty_grid_ref_graphemes');

  @override
  String? gridRefHyperlinkUri(RawGridRef r) =>
      _optional(_raw.gridRefHyperlinkUri(r), 'ghostty_grid_ref_hyperlink_uri');

  @override
  RawRow gridRefRow(RawGridRef r) =>
      RawRow(_required(_raw.gridRefRow(r), 'ghostty_grid_ref_row'));

  @override
  Style gridRefStyle(RawGridRef r) =>
      _required(_raw.gridRefStyle(r), 'ghostty_grid_ref_style');

  @override
  void renderStateClean(LibGhosttyHandle s) => _check(
    ghostty_render_state_clean(.fromAddress(s.value)),
    'ghostty_render_state_clean',
  );

  @override
  void renderStateFree(LibGhosttyHandle state) {
    ghostty_render_state_free(.fromAddress(state.value));
    renderScratch.release();
  }

  @override
  TerminalColors renderStateGetColors(
    LibGhosttyHandle s, [
    TerminalColors? previous,
  ]) => _raw.renderStateGetColors(s.value, previous);

  @override
  RenderStateCursor renderStateGetCursor(LibGhosttyHandle s) =>
      _required(_raw.renderStateGetCursor(s.value), 'ghostty_render_state_get');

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
  RawRenderStateSummary renderStateGetSummary(LibGhosttyHandle s) => _required(
    _raw.renderStateGetSummary(s.value),
    'ghostty_render_state_get_multi',
  );

  @override
  LibGhosttyHandle renderStateNew() => .fromAddress(
    _required(_FfiRenderRaw.renderStateNew(), 'ghostty_render_state_new'),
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
    ghostty_render_state_update(.fromAddress(s.value), .fromAddress(t.value)),
    'ghostty_render_state_update',
  );

  @override
  void rowCellsFree(LibGhosttyHandle h) {
    ghostty_render_state_row_cells_free(.fromAddress(h.value));
    if (_cells.address == h.value) _cells = nullptr;
  }

  // Reuse only the pointer wrapper. Interleaved iterators still pass
  // their own address to every call.
  RenderStateRowCells _cells = nullptr;
  RenderStateRowCells _cellPointer(LibGhosttyHandle h) {
    if (_cells.address != h.value) _cells = .fromAddress(h.value);
    return _cells;
  }

  @override
  int? rowCellsGetBgColorArgb(LibGhosttyHandle h) {
    return _optionalColor(_raw.rowCellsGetColorArgb(h.value, .bgColor));
  }

  @override
  int? rowCellsGetFgColorArgb(LibGhosttyHandle h) {
    return _optionalColor(_raw.rowCellsGetColorArgb(h.value, .fgColor));
  }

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
      _raw.rowCellsGetStyle(_cellPointer(h), out);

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
    _required(
      _FfiRenderRaw.rowCellsNew(),
      'ghostty_render_state_row_cells_new',
    ),
  );

  @override
  bool rowCellsNext(LibGhosttyHandle h) =>
      ghostty_render_state_row_cells_next(_cellPointer(h));

  @override
  void rowCellsSelect(LibGhosttyHandle h, int x) => _check(
    ghostty_render_state_row_cells_select(_cellPointer(h), x),
    'ghostty_render_state_row_cells_select',
  );

  @override
  RawRowSummary rowGetSummary(RawRow h) =>
      _required(_raw.rowGetSummary(h.value), 'ghostty_row_get_multi');

  @override
  bool rowGetWrap(RawRow h) =>
      _required(_raw.rowGetWrap(h.value), 'ghostty_row_get');

  @override
  void rowIteratorFree(LibGhosttyHandle h) =>
      ghostty_render_state_row_iterator_free(.fromAddress(h.value));

  @override
  bool rowIteratorGetDirty(LibGhosttyHandle h) => _required(
    _raw.rowIteratorGetDirty(h.value),
    'ghostty_render_state_row_get',
  );

  @override
  RenderRowId rowIteratorGetId(LibGhosttyHandle h) =>
      _required(_raw.rowIteratorGetId(h.value), 'ghostty_render_state_row_get');

  @override
  bool rowIteratorGetRawCells(LibGhosttyHandle h, RawCellsView view) =>
      _raw.rowIteratorGetRawCells(h.value, view);

  @override
  RawRow rowIteratorGetRawRow(LibGhosttyHandle h) => RawRow(
    _required(
      _raw.rowIteratorGetRawRow(h.value),
      'ghostty_render_state_row_get',
    ),
  );

  @override
  ({int startCol, int endCol})? rowIteratorGetSelection(LibGhosttyHandle h) =>
      _optional(
        _raw.rowIteratorGetSelection(h.value),
        'ghostty_render_state_row_get',
      );

  @override
  int rowIteratorGetViewportY(LibGhosttyHandle h) => _required(
    _raw.rowIteratorGetViewportY(h.value),
    'ghostty_render_state_row_get',
  );

  @override
  void rowIteratorInit(LibGhosttyHandle h, LibGhosttyHandle s) => _check(
    _raw.rowIteratorInit(h.value, s.value),
    'ghostty_render_state_get',
  );

  @override
  LibGhosttyHandle rowIteratorNew() => .fromAddress(
    _required(
      _FfiRenderRaw.rowIteratorNew(),
      'ghostty_render_state_row_iterator_new',
    ),
  );

  @override
  bool rowIteratorNext(LibGhosttyHandle h) =>
      ghostty_render_state_row_iterator_next(.fromAddress(h.value));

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
      _FfiRenderRaw.terminalGridRefTrack(t.value, p, v),
      'ghostty_terminal_grid_ref_track',
    ),
  );

  @override
  Position? terminalPointFromGridRef(
    LibGhosttyHandle t,
    RawGridRef r,
    PointTag p,
  ) => _optional(
    _FfiRenderRaw.terminalPointFromGridRef(t.value, r, p),
    'ghostty_terminal_point_from_grid_ref',
  );

  @override
  void trackedGridRefFree(LibGhosttyHandle r) =>
      ghostty_tracked_grid_ref_free(.fromAddress(r.value));

  @override
  bool trackedGridRefHasValue(LibGhosttyHandle r) =>
      ghostty_tracked_grid_ref_has_value(.fromAddress(r.value));

  @override
  Position? trackedGridRefPoint(LibGhosttyHandle r, PointTag p) => _optional(
    _FfiRenderRaw.trackedGridRefPoint(r.value, p),
    'ghostty_tracked_grid_ref_point',
  );

  @override
  void trackedGridRefSet(
    LibGhosttyHandle r,
    LibGhosttyHandle t,
    PointTag p,
    Position v,
  ) => _check(
    _FfiRenderRaw.trackedGridRefSet(r.value, t.value, p, v),
    'ghostty_tracked_grid_ref_set',
  );

  @override
  RawGridRef? trackedGridRefSnapshot(LibGhosttyHandle r) => _optional(
    _FfiRenderRaw.trackedGridRefSnapshot(r.value),
    'ghostty_tracked_grid_ref_snapshot',
  );

  void _check(Result code, String operation) =>
      checkResultCode(code.value, operation: operation);

  T? _optional<T>(CResult<T> result, String operation) {
    if (result.$1 == .noValue) return null;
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

// These synchronous grid queries return copied Dart values, not pointers
// into the binding's shared scalar-output buffer. The C getters do not
// call back into Dart.
final class _GridQuery() extends Struct {
  external GridRef grid;
  external Point point;
}

final class _RenderQueryScratch() extends Union {
  @Array(12)
  external Array<Uint64> words;
  external _GridQuery query;
  external native.CellsView cellsView;
}

final class _FfiRenderRaw(Allocator alloc) {
  final Pointer<Uint16> _outU16 = alloc<Uint16>();
  final Pointer<Uint32> _outU32 = alloc<Uint32>();
  final Pointer<Uint64> _outU64 = alloc<Uint64>();
  final Pointer<Int32> _outI32 = alloc<Int32>();
  final Pointer<Bool> _outBool = alloc<Bool>();
  final Pointer<native.Style> _outStyle = alloc<native.Style>();
  // NativeScratch aligns each allocation to eight bytes. Cache the view
  // with its backing storage so every cell can reuse the same pointer.
  late final _styleWords = _outStyle.cast<Uint32>();
  final Pointer<RenderStateColors> _outColors = alloc<RenderStateColors>();
  final Pointer<native.RenderStateCursor> _outCursor =
      alloc<native.RenderStateCursor>();
  final Pointer<RenderStateRowSelection> _outSelection =
      alloc<RenderStateRowSelection>();
  final Pointer<native.RenderStateOverscan> _outOverscan =
      alloc<native.RenderStateOverscan>();
  final Pointer<native.RenderStateRowId> _outRowId =
      alloc<native.RenderStateRowId>();
  final Pointer<Size> _outSize = alloc<Size>();
  final Pointer<ColorRgb> _outColorRgb = alloc<ColorRgb>();
  // Synchronous grapheme and URI getters copy their results before returning.
  static const _inlineUriBytes = 256;
  final Pointer<Uint32> _textBuffer = alloc<Uint32>(_inlineUriBytes ~/ 4);
  final Pointer<CodepointBuffer> _graphemeBuffer = alloc<CodepointBuffer>();
  final Pointer<UnsignedInt> _multiKeys = alloc<UnsignedInt>(12);
  final Pointer<Pointer<Void>> _multiValues = alloc<Pointer<Void>>(12);
  final Pointer<Uint64> _multiOut = alloc<_RenderQueryScratch>().cast<Uint64>();
  final Pointer<UnsignedInt> _renderStateSummaryMultiKeys = alloc<UnsignedInt>(
    renderStateSummaryKeys.length,
  );
  final Pointer<Pointer<Void>> _renderStateSummaryMultiValues =
      alloc<Pointer<Void>>(renderStateSummaryKeys.length);
  final Pointer<Uint64> _renderStateSummaryMultiOut = alloc<Uint64>(
    renderStateSummaryKeys.length,
  );
  final Pointer<UnsignedInt> _rowCellsMultiKeys = alloc<UnsignedInt>(
    rowCellsSummaryKeys.length,
  );
  final Pointer<Pointer<Void>> _rowCellsMultiValues = alloc<Pointer<Void>>(
    rowCellsSummaryKeys.length,
  );
  final Pointer<Uint64> _rowCellsMultiOut = alloc<Uint64>(
    rowCellsSummaryKeys.length,
  );
  final Pointer<UnsignedInt> _cellMultiKeys = alloc<UnsignedInt>(
    cellSummaryKeys.length,
  );
  final Pointer<Pointer<Void>> _cellMultiValues = alloc<Pointer<Void>>(
    cellSummaryKeys.length,
  );
  final Pointer<Uint64> _cellMultiOut = alloc<Uint64>(cellSummaryKeys.length);

  this {
    _outSelection.ref.size = sizeOf<RenderStateRowSelection>();
    _outColors.ref.size = sizeOf<RenderStateColors>();
    _outCursor.ref.size = sizeOf<native.RenderStateCursor>();
    for (var i = 0; i < renderStateSummaryKeys.length; i++) {
      _renderStateSummaryMultiKeys[i] = renderStateSummaryKeys[i].value;
      _renderStateSummaryMultiValues[i] = (_renderStateSummaryMultiOut + i)
          .cast();
    }
    for (var i = 0; i < rowCellsSummaryKeys.length; i++) {
      _rowCellsMultiKeys[i] = rowCellsSummaryKeys[i].value;
      _rowCellsMultiValues[i] = (_rowCellsMultiOut + i).cast();
    }
    for (var i = 0; i < cellSummaryKeys.length; i++) {
      _cellMultiKeys[i] = cellSummaryKeys[i].value;
      _cellMultiValues[i] = (_cellMultiOut + i).cast();
    }
  }

  CResult<bool> cellGetHasHyperlink(int cell) {
    return _cellGetBool(cell, .hasHyperlink);
  }

  CResult<bool> cellGetProtected(int cell) => _cellGetBool(cell, .protected);

  CResult<CellSemanticContent> cellGetSemanticContent(int cell) {
    final raw = _cellGetI32(cell, .semanticContent);
    return (raw.$1, .fromValue(raw.$2));
  }

  RawCellSummary cellGetSummary(int cell) {
    final result = ghostty_cell_get_multi(
      cell,
      cellSummaryKeys.length,
      _cellMultiKeys,
      _cellMultiValues,
      _outSize,
    );
    checkRequiredCode(result.value, operation: 'ghostty_cell_get_multi');
    return (
      codepoint: (_cellMultiOut + 0).cast<Uint32>().value,
      styleId: (_cellMultiOut + 1).cast<Uint16>().value,
      wide: .fromValue((_cellMultiOut + 2).cast<Int32>().value),
    );
  }

  CResult<CellWide> cellGetWide(int cell) {
    final raw = _cellGetI32(cell, .wide);
    return (raw.$1, .fromValue(raw.$2));
  }

  Pointer<GridRef> _writeGridRef(RawGridRef ref) {
    return _multiOut.cast<GridRef>()
      ..ref.node = Pointer<Void>.fromAddress(ref.node)
      ..ref.x = ref.x
      ..ref.y = ref.y;
  }

  CResult<int> gridRefCell(RawGridRef ref) {
    final result = ghostty_grid_ref_cell(_writeGridRef(ref), _outU64.cast());
    if (result != .success) return (result, 0);
    return (result, _outU64.value);
  }

  CResult<List<int>> gridRefGraphemes(RawGridRef ref) {
    final grid = _writeGridRef(ref);
    final result = ghostty_grid_ref_graphemes(grid, _textBuffer, 32, _outSize);
    if (result == .outOfSpace) {
      final capacity = _outSize.value;
      final buffer = calloc<Uint32>(capacity);
      try {
        final retry = ghostty_grid_ref_graphemes(
          grid,
          buffer,
          capacity,
          _outSize,
        );
        if (retry != .success) return (retry, const []);
        final written = _outSize.value;
        return (retry, [for (var i = 0; i < written; i++) buffer[i]]);
      } finally {
        calloc.free(buffer);
      }
    }
    if (result != .success) return (result, const []);
    final written = _outSize.value;
    return (result, [for (var i = 0; i < written; i++) _textBuffer[i]]);
  }

  CResult<String> gridRefHyperlinkUri(RawGridRef ref) {
    final grid = _writeGridRef(ref);
    var buffer = _textBuffer.cast<Uint8>();
    var result = ghostty_grid_ref_hyperlink_uri(
      grid,
      buffer,
      _inlineUriBytes,
      _outSize,
    );
    Pointer<Uint8>? overflow;
    try {
      if (result == .outOfSpace) {
        final capacity = _outSize.value;
        buffer = overflow = calloc<Uint8>(capacity);
        result = ghostty_grid_ref_hyperlink_uri(
          grid,
          buffer,
          capacity,
          _outSize,
        );
      }
      if (result != .success) return (result, '');
      final length = _outSize.value;
      return (
        result,
        length == 0 ? '' : decodeBorrowedUtf8(buffer.asTypedList(length)),
      );
    } finally {
      if (overflow != null) calloc.free(overflow);
    }
  }

  CResult<int> gridRefRow(RawGridRef ref) {
    final result = ghostty_grid_ref_row(_writeGridRef(ref), _outU64.cast());
    if (result != .success) return (result, 0);
    return (result, _outU64.value);
  }

  CResult<Style> gridRefStyle(RawGridRef ref) {
    final result = ghostty_grid_ref_style(_writeGridRef(ref), _outStyle);
    if (result != .success) return (result, const Style());
    return (result, readNativeStyle(_outStyle));
  }

  TerminalColors renderStateGetColors(int state, TerminalColors? previous) {
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state),
      .colors,
      _outColors.cast(),
    );
    checkResultCode(result.value, operation: 'ghostty_render_state_get');
    final ref = _outColors.ref;
    final nativePalette = ref.palette;
    final palette = previous?.palette;
    List<RgbColor>? updatedPalette;
    for (var i = 0; i < 256; i++) {
      final color = _packedColor(nativePalette[i]);
      if (palette != null && palette[i].toArgb32 == color) continue;
      updatedPalette ??= palette == null
          ? List.filled(256, const RgbColor(0, 0, 0))
          : List.of(palette, growable: false);
      updatedPalette[i] = unpackRgb(color);
    }
    return snapshotColors(
      previous,
      updatedPalette,
      foreground: _packedColor(ref.foreground),
      background: _packedColor(ref.background),
      cursor: ref.cursor_has_value ? _packedColor(ref.cursor) : null,
    );
  }

  int _packedColor(ColorRgb color) =>
      0xFF000000 | (color.r << 16) | (color.g << 8) | color.b;

  CResult<RenderStateCursor> renderStateGetCursor(int state) {
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state),
      .cursor,
      _outCursor.cast(),
    );
    if (result != .success) {
      return (result, _emptyRenderStateCursor);
    }
    final ref = _outCursor.ref;
    return (
      result,
      RenderStateCursor(
        viewportHasValue: ref.viewport_has_value,
        viewportX: ref.viewport_has_value ? ref.viewport_x : 0,
        viewportY: ref.viewport_has_value ? ref.viewport_y : 0,
        wideTail: ref.viewport_has_value && ref.wide_tail,
        visible: ref.visible,
        blinking: ref.blinking,
        passwordInput: ref.password_input,
        visualStyle: ref.visual_style,
      ),
    );
  }

  CResult<RenderOverscan> renderStateGetOverscan(int state) =>
      _renderStateGetOverscan(state, RenderStateData.overscan);

  CResult<RenderOverscan> renderStateGetOverscanRequest(int state) =>
      _renderStateGetOverscan(state, RenderStateData.overscanRequest);

  CResult<RawRenderStateSummary> renderStateGetSummary(int state) {
    final result = ghostty_render_state_get_multi(
      Pointer.fromAddress(state),
      renderStateSummaryKeys.length,
      _renderStateSummaryMultiKeys,
      _renderStateSummaryMultiValues,
      _outSize,
    );
    if (result != .success) return (result, _emptyRenderStateSummary);
    return (
      result,
      (
        cols: (_renderStateSummaryMultiOut + 0).cast<Uint16>().value,
        rows: (_renderStateSummaryMultiOut + 1).cast<Uint16>().value,
        dirty: .fromValue(
          (_renderStateSummaryMultiOut + 2).cast<Int32>().value,
        ),
      ),
    );
  }

  static CResult<int> renderStateNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateImpl>>();
      final result = ghostty_render_state_new(nullptr, ptr);
      if (result == .success) renderScratch.retain();
      return (result, ptr.value.address);
    });
  }

  Result renderStateSetDirty(int state, RenderStateDirty dirty) {
    _outI32.value = dirty.value;
    return ghostty_render_state_set(
      Pointer.fromAddress(state),
      .dirty,
      _outI32.cast(),
    );
  }

  Result renderStateSetOverscanRequest(int state, RenderOverscan overscan) {
    _outOverscan.ref
      ..above = overscan.above
      ..below = overscan.below;
    return ghostty_render_state_set(
      Pointer.fromAddress(state),
      RenderStateOption.overscan,
      _outOverscan.cast(),
    );
  }

  CResult<int> rowCellsGetColorArgb(int cells, RenderStateRowCellsData field) {
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells),
      field,
      _outColorRgb.cast(),
    );
    if (result != .success) return (result, 0);
    return (result, _packedColor(_outColorRgb.ref));
  }

  CResult<int> rowCellsGetGraphemeLen(int cells) {
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells),
      .graphemesLen,
      _outU32.cast(),
    );
    if (result != .success) return (result, 0);
    return (result, _outU32.value);
  }

  CResult<List<int>> rowCellsGetGraphemes(int cells, int len) {
    if (len <= 0) return (.success, const []);
    final buf = len <= 32 ? _textBuffer : calloc<Uint32>(len);
    try {
      _graphemeBuffer.ref
        ..ptr = buf
        ..cap = len
        ..len = 0;
      final result = ghostty_render_state_row_cells_get(
        Pointer.fromAddress(cells),
        .graphemesBuf,
        _graphemeBuffer.cast(),
      );
      if (result != .success) return (result, const <int>[]);
      final written = _graphemeBuffer.ref.len;
      if (written < 0 || written > len) {
        throw StateError('Invalid grapheme codepoint count.');
      }
      return (result, List<int>.generate(written, (i) => buf[i]));
    } finally {
      if (len > 32) calloc.free(buf);
    }
  }

  CResult<bool> rowCellsGetHasStyling(int cells) {
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells),
      .hasStyling,
      _outBool.cast(),
    );
    if (result != .success) return (result, false);
    return (result, _outBool.value);
  }

  CResult<bool> rowCellsGetSelected(int cells) {
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells),
      .selected,
      _outBool.cast(),
    );
    if (result != .success) return (result, false);
    return (result, _outBool.value);
  }

  void rowCellsGetStyle(RenderStateRowCells cells, CellStyleWords out) {
    final code = _getCellStyle(
      cells,
      RenderStateRowCellsData.style.value,
      _outStyle,
    );
    checkResultCode(code, operation: 'ghostty_render_state_row_cells_get');
    if (Endian.host != Endian.little) {
      copyNativeStyleBytes(_outStyle, out);
      return;
    }
    final words = _styleWords;
    out.set(words[0], words[1], words[2], words[3]);
  }

  RawRowCellsSummary rowCellsGetSummary(int cells) {
    final result = ghostty_render_state_row_cells_get_multi(
      Pointer.fromAddress(cells),
      rowCellsSummaryKeys.length,
      _rowCellsMultiKeys,
      _rowCellsMultiValues,
      _outSize,
    );
    checkRequiredCode(
      result.value,
      operation: 'ghostty_render_state_row_cells_get_multi',
    );
    return (
      rawCell: RawCell((_rowCellsMultiOut + 0).value),
      graphemeLen: (_rowCellsMultiOut + 1).cast<Uint32>().value,
      selected: (_rowCellsMultiOut + 2).cast<Bool>().value,
    );
  }

  Result rowCellsInit(int cells, int iterator) {
    final ptr = _outU64.cast<RenderStateRowCells>();
    ptr.value = Pointer.fromAddress(cells);
    return ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      .cells,
      ptr.cast(),
    );
  }

  static CResult<int> rowCellsNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateRowCellsImpl>>();
      final result = ghostty_render_state_row_cells_new(nullptr, ptr);
      return (result, ptr.value.address);
    });
  }

  CResult<RawRowSummary> rowGetSummary(int row) {
    const keys = rowSummaryKeys;
    for (var i = 0; i < keys.length; i++) {
      _multiKeys[i] = keys[i].value;
      _multiValues[i] = (_multiOut + i).cast();
    }
    final result = ghostty_row_get_multi(
      row,
      keys.length,
      _multiKeys,
      _multiValues,
      _outSize,
    );
    if (result != .success) return (result, _emptyRowSummary);
    return (
      result,
      (
        wrap: (_multiOut + 0).cast<Bool>().value,
        wrapContinuation: (_multiOut + 1).cast<Bool>().value,
        grapheme: (_multiOut + 2).cast<Bool>().value,
        styled: (_multiOut + 3).cast<Bool>().value,
        hyperlink: (_multiOut + 4).cast<Bool>().value,
        semanticPrompt: .fromValue((_multiOut + 5).cast<Int32>().value),
        kittyVirtualPlaceholder: (_multiOut + 6).cast<Bool>().value,
      ),
    );
  }

  CResult<bool> rowGetWrap(int row) {
    final result = ghostty_row_get(row, .wrap, _outBool.cast());
    return (result, result == .success && _outBool.value);
  }

  CResult<bool> rowIteratorGetDirty(int iterator) {
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      .dirty,
      _outBool.cast(),
    );
    if (result != .success) return (result, false);
    return (result, _outBool.value);
  }

  CResult<RenderRowId> rowIteratorGetId(int iterator) {
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      RenderStateRowData.id,
      _outRowId.cast(),
    );
    if (result != .success) {
      return (result, RenderRowId(word0: BigInt.zero, word1: BigInt.zero));
    }
    final words = _outRowId.ref.bits;
    BigInt readWord(int index) {
      final bits = words[index];
      final word = BigInt.from(bits);
      return bits < 0 ? word & _rowIdWordMask : word;
    }

    return (result, RenderRowId(word0: readWord(0), word1: readWord(1)));
  }

  bool rowIteratorGetRawCells(int iterator, RawCellsView view) {
    view.clear();
    final cellsOut = _multiOut.cast<native.CellsView>();
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      RenderStateRowData.cellsRaw,
      cellsOut.cast(),
    );
    if (result != .success) return false;
    final cells = cellsOut.ref;
    final address = cells.ptr.address;
    final length = cells.len;
    if (address == 0 && length != 0) {
      throw StateError('GhosttyCellsView has a null pointer with cells.');
    }
    view.set(
      address: address,
      length: length,
      direct: _packedCellLayout.supportsDirectRead,
    );
    return true;
  }

  CResult<int> rowIteratorGetRawRow(int iterator) {
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      .raw,
      _outU64.cast(),
    );
    if (result != .success) return (result, 0);
    return (result, _outU64.value);
  }

  CResult<({int startCol, int endCol})> rowIteratorGetSelection(int iterator) {
    final selection = _outSelection;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      .selection,
      selection.cast(),
    );
    if (result != .success) return (result, (startCol: 0, endCol: 0));
    return (
      result,
      (startCol: selection.ref.start_x, endCol: selection.ref.end_x),
    );
  }

  CResult<int> rowIteratorGetViewportY(int iterator) {
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator),
      RenderStateRowData.viewportY,
      _outI32.cast(),
    );
    if (result != .success) return (result, 0);
    return (result, _outI32.value);
  }

  Result rowIteratorInit(int iterator, int renderState) {
    final ptr = _outU64.cast<RenderStateRowIterator>();
    ptr.value = Pointer.fromAddress(iterator);
    return ghostty_render_state_get(
      Pointer.fromAddress(renderState),
      .rowIterator,
      ptr.cast(),
    );
  }

  static CResult<int> rowIteratorNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateRowIteratorImpl>>();
      final result = ghostty_render_state_row_iterator_new(nullptr, ptr);
      return (result, ptr.value.address);
    });
  }

  int? rowIteratorNextDirty(int iterator) {
    final hasNext = ghostty_render_state_row_iterator_next_dirty(
      Pointer.fromAddress(iterator),
      _outU16,
    );
    return hasNext ? _outU16.value : null;
  }

  Result rowIteratorSetDirty(int iterator, {required bool dirty}) {
    _outBool.value = dirty;
    return ghostty_render_state_row_set(
      Pointer.fromAddress(iterator),
      .dirty,
      _outBool.cast(),
    );
  }

  CResult<RawGridRef> terminalGridRef(
    int terminal,
    PointTag pointTag,
    Position position,
  ) {
    final point = _multiOut.cast<_GridQuery>().ref.point;
    final grid = _multiOut.cast<GridRef>();
    _writePoint(point, pointTag, position);
    final result = ghostty_terminal_grid_ref(
      Pointer.fromAddress(terminal),
      point,
      grid,
    );
    if (result != .success) return (result, (node: 0, x: 0, y: 0));
    return (result, _readGridRef(grid.ref));
  }

  static CResult<int> terminalGridRefTrack(
    int terminal,
    PointTag pointTag,
    Position position,
  ) {
    return using((arena) {
      final point = arena<Point>();
      final out = arena<Pointer<TrackedGridRefImpl>>();
      _writePoint(point.ref, pointTag, position);
      final result = ghostty_terminal_grid_ref_track(
        Pointer.fromAddress(terminal),
        point.ref,
        out,
      );
      return (result, out.value.address);
    });
  }

  static CResult<Position> terminalPointFromGridRef(
    int terminal,
    RawGridRef ref,
    PointTag pointTag,
  ) {
    return using((arena) {
      final out = arena<PointCoordinate>();
      final gridRef = GridRef.$allocate(
        arena,
        node: Pointer<Void>.fromAddress(ref.node),
        x: ref.x,
        y: ref.y,
      );
      final result = ghostty_terminal_point_from_grid_ref(
        Pointer.fromAddress(terminal),
        gridRef,
        pointTag,
        out,
      );
      if (result != .success) return (result, const Position(row: 0, col: 0));
      return (result, Position(row: out.ref.y, col: out.ref.x));
    });
  }

  static CResult<Position> trackedGridRefPoint(int ref, PointTag pointTag) {
    return using((arena) {
      final out = arena<PointCoordinate>();
      final result = ghostty_tracked_grid_ref_point(
        Pointer.fromAddress(ref),
        pointTag,
        out,
      );
      if (result != .success) return (result, const Position(row: 0, col: 0));
      return (result, Position(row: out.ref.y, col: out.ref.x));
    });
  }

  static Result trackedGridRefSet(
    int ref,
    int terminal,
    PointTag pointTag,
    Position position,
  ) {
    return using((arena) {
      final point = arena<Point>();
      _writePoint(point.ref, pointTag, position);
      return ghostty_tracked_grid_ref_set(
        Pointer.fromAddress(ref),
        Pointer.fromAddress(terminal),
        point.ref,
      );
    });
  }

  static CResult<RawGridRef> trackedGridRefSnapshot(int ref) {
    return using((arena) {
      final gridRef = arena<GridRef>();
      final result = ghostty_tracked_grid_ref_snapshot(
        Pointer.fromAddress(ref),
        gridRef,
      );
      if (result != .success) return (result, (node: 0, x: 0, y: 0));
      return (result, _readGridRef(gridRef.ref));
    });
  }

  CResult<bool> _cellGetBool(int cell, CellData data) {
    final result = ghostty_cell_get(cell, data, _outBool.cast());
    if (result != .success) return (result, false);
    return (result, _outBool.value);
  }

  CResult<int> _cellGetI32(int cell, CellData data) {
    final result = ghostty_cell_get(cell, data, _outI32.cast());
    if (result != .success) return (result, 0);
    return (result, _outI32.value);
  }

  CResult<RenderOverscan> _renderStateGetOverscan(
    int state,
    RenderStateData data,
  ) {
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state),
      data,
      _outOverscan.cast(),
    );
    if (result != .success) {
      return (result, const RenderOverscan(above: 0, below: 0));
    }
    return (
      result,
      RenderOverscan(
        above: _outOverscan.ref.above,
        below: _outOverscan.ref.below,
      ),
    );
  }

  static RawGridRef _readGridRef(GridRef ref) {
    return (node: ref.node.address, x: ref.x, y: ref.y);
  }

  static void _writePoint(Point target, PointTag pointTag, Position position) {
    target.tagAsInt = pointTag.value;
    target.value.coordinate.x = position.col;
    target.value.coordinate.y = position.row;
  }
}
