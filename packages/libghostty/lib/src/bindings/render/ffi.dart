import 'dart:convert';
import 'dart:ffi';
import 'dart:math' show max;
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

// These synchronous grid queries return copied Dart values, not pointers
// into the binding's shared scalar-output buffer. The C getters do not
// call back into Dart.
final class _GridQuery() extends Struct {
  external GridRef grid;
  external Point point;
}

final class _RenderScratch(Allocator alloc) {
  final Pointer<Uint16> outU16 = alloc<Uint16>();
  final Pointer<Uint32> outU32 = alloc<Uint32>();
  final Pointer<Uint64> outU64 = alloc<Uint64>();
  final Pointer<Int32> outI32 = alloc<Int32>();
  final Pointer<Bool> outBool = alloc<Bool>();
  final Pointer<native.Style> outStyle = alloc<native.Style>();
  // NativeScratch aligns each allocation to eight bytes. Cache the view
  // with its backing storage so every cell can reuse the same pointer.
  late final styleWords = outStyle.cast<Uint32>();
  final Pointer<RenderStateColors> outColors = alloc<RenderStateColors>();
  final Pointer<native.RenderStateCursor> outCursor =
      alloc<native.RenderStateCursor>();
  final Pointer<RenderStateRowSelection> outSelection =
      alloc<RenderStateRowSelection>();
  final Pointer<native.RenderStateOverscan> outOverscan =
      alloc<native.RenderStateOverscan>();
  final Pointer<native.RenderStateRowId> outRowId =
      alloc<native.RenderStateRowId>();
  final Pointer<Size> outSize = alloc<Size>();
  final Pointer<ColorRgb> outColorRgb = alloc<ColorRgb>();
  // Synchronous grapheme and URI getters copy their results before returning.
  static const inlineCodepoints = 64;
  static const inlineUriBytes = inlineCodepoints * 4;
  final Pointer<Uint32> textBuffer = alloc<Uint32>(inlineCodepoints);
  final Pointer<CodepointBuffer> graphemeBuffer = alloc<CodepointBuffer>();
  final imageKeys = _writeKeys(alloc, imagePlacementKeys.map((k) => k.value));
  final rowKeys = _writeKeys(alloc, rowSummaryKeys.map((k) => k.value));
  final renderStateKeys = _writeKeys(
    alloc,
    renderStateSummaryKeys.map((k) => k.value),
  );
  final rowCellsKeys = _writeKeys(
    alloc,
    rowCellsSummaryKeys.map((k) => k.value),
  );
  final cellKeys = _writeKeys(alloc, cellSummaryKeys.map((k) => k.value));

  // Synchronous getters copy their results before the next query reuses
  // the same output slots, including grid references and row views.
  final multiValues = alloc<Pointer<Void>>(renderQuerySlots);
  final multiOut = alloc.allocate<Uint64>(
    max(
      renderQuerySlots * sizeOf<Uint64>(),
      max(sizeOf<_GridQuery>(), sizeOf<native.CellsView>()),
    ),
  );

  this {
    outSelection.ref.size = sizeOf<RenderStateRowSelection>();
    outColors.ref.size = sizeOf<RenderStateColors>();
    outCursor.ref.size = sizeOf<native.RenderStateCursor>();
    for (var i = 0; i < renderQuerySlots; i++) {
      multiValues[i] = (multiOut + i).cast();
    }
  }

  static Pointer<UnsignedInt> _writeKeys(Allocator alloc, Iterable<int> keys) {
    final pointer = alloc<UnsignedInt>(keys.length);
    var i = 0;
    for (final key in keys) {
      pointer[i++] = key;
    }
    return pointer;
  }
}

final class FfiRenderBindings() implements RenderBindings {
  final _scratch = ScratchBuffer(renderScratch, _RenderScratch.new);

  @override
  bool cellGetHasHyperlink(RawCell cell) {
    return _cellGetBool(cell, .hasHyperlink);
  }

  @override
  bool cellGetProtected(RawCell cell) => _cellGetBool(cell, .protected);

  @override
  CellSemanticContent cellGetSemanticContent(RawCell cell) {
    return .fromValue(_cellGetI32(cell, .semanticContent));
  }

  @override
  RawCellSummary cellGetSummary(RawCell cell) {
    final scratch = _scratch.value;
    final result = ghostty_cell_get_multi(
      cell.value,
      cellSummaryKeys.length,
      scratch.cellKeys,
      scratch.multiValues,
      scratch.outSize,
    );
    checkResultCode(result.value, operation: 'ghostty_cell_get_multi');
    return (
      codepoint: (scratch.multiOut + 0).cast<Uint32>().value,
      styleId: (scratch.multiOut + 1).cast<Uint16>().value,
      wide: .fromValue((scratch.multiOut + 2).cast<Int32>().value),
    );
  }

  @override
  CellWide cellGetWide(RawCell cell) {
    return .fromValue(_cellGetI32(cell, .wide));
  }

  static Pointer<GridRef> _writeGridRef(
    Pointer<Uint64> buffer,
    RawGridRef ref,
  ) {
    return buffer.cast<GridRef>()
      ..ref.node = Pointer<Void>.fromAddress(ref.node)
      ..ref.x = ref.x
      ..ref.y = ref.y;
  }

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
  RawCell gridRefCell(RawGridRef ref) {
    final scratch = _scratch.value;
    final result = ghostty_grid_ref_cell(
      _writeGridRef(scratch.multiOut, ref),
      scratch.outU64.cast(),
    );
    checkCode(result, operation: 'ghostty_grid_ref_cell');
    return RawCell(scratch.outU64.value);
  }

  @override
  List<int> gridRefGraphemes(RawGridRef ref) {
    final scratch = _scratch.value;
    final grid = _writeGridRef(scratch.multiOut, ref);
    var buffer = scratch.textBuffer;
    var capacity = _RenderScratch.inlineCodepoints;
    var result = ghostty_grid_ref_graphemes(
      grid,
      buffer,
      capacity,
      scratch.outSize,
    );
    Pointer<Uint32>? overflow;
    try {
      if (result == .outOfSpace) {
        capacity = scratch.outSize.value;
        buffer = overflow = calloc<Uint32>(capacity);
        result = ghostty_grid_ref_graphemes(
          grid,
          buffer,
          capacity,
          scratch.outSize,
        );
      }
      checkCode(result, operation: 'ghostty_grid_ref_graphemes');
      return _copyCodepoints(buffer, scratch.outSize.value, capacity);
    } finally {
      if (overflow != null) calloc.free(overflow);
    }
  }

  static List<int> _copyCodepoints(
    Pointer<Uint32> buffer,
    int written,
    int capacity,
  ) {
    if (written < 0 || written > capacity) {
      throw StateError('Invalid grapheme codepoint count.');
    }
    return List<int>.generate(written, (i) => buffer[i]);
  }

  @override
  String? gridRefHyperlinkUri(RawGridRef ref) {
    final scratch = _scratch.value;
    final grid = _writeGridRef(scratch.multiOut, ref);
    var buffer = scratch.textBuffer.cast<Uint8>();
    var result = ghostty_grid_ref_hyperlink_uri(
      grid,
      buffer,
      _RenderScratch.inlineUriBytes,
      scratch.outSize,
    );
    Pointer<Uint8>? overflow;
    try {
      if (result == .outOfSpace) {
        final capacity = scratch.outSize.value;
        buffer = overflow = calloc<Uint8>(capacity);
        result = ghostty_grid_ref_hyperlink_uri(
          grid,
          buffer,
          capacity,
          scratch.outSize,
        );
      }
      if (result == .noValue) return null;
      checkCode(result, operation: 'ghostty_grid_ref_hyperlink_uri');
      final length = scratch.outSize.value;
      return length == 0 ? '' : decodeBorrowedUtf8(buffer.asTypedList(length));
    } finally {
      if (overflow != null) calloc.free(overflow);
    }
  }

  @override
  RawRow gridRefRow(RawGridRef ref) {
    final scratch = _scratch.value;
    final result = ghostty_grid_ref_row(
      _writeGridRef(scratch.multiOut, ref),
      scratch.outU64.cast(),
    );
    checkCode(result, operation: 'ghostty_grid_ref_row');
    return RawRow(scratch.outU64.value);
  }

  @override
  Style gridRefStyle(RawGridRef ref) {
    final scratch = _scratch.value;
    final result = ghostty_grid_ref_style(
      _writeGridRef(scratch.multiOut, ref),
      scratch.outStyle,
    );
    checkCode(result, operation: 'ghostty_grid_ref_style');
    return readNativeStyle(scratch.outStyle);
  }

  @override
  void renderStateClean(LibGhosttyHandle state) => checkCode(
    ghostty_render_state_clean(.fromAddress(state.value)),
    operation: 'ghostty_render_state_clean',
  );

  @override
  void renderStateFree(LibGhosttyHandle state) {
    ghostty_render_state_free(.fromAddress(state.value));
    renderScratch.release();
  }

  @override
  TerminalColors renderStateGetColors(
    LibGhosttyHandle state, [
    TerminalColors? previous,
  ]) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state.value),
      .colors,
      scratch.outColors.cast(),
    );
    checkResultCode(result.value, operation: 'ghostty_render_state_get');
    final ref = scratch.outColors.ref;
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

  @override
  RenderStateCursor renderStateGetCursor(LibGhosttyHandle state) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state.value),
      .cursor,
      scratch.outCursor.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_get');
    final ref = scratch.outCursor.ref;
    return RenderStateCursor(
      viewportHasValue: ref.viewport_has_value,
      viewportX: ref.viewport_has_value ? ref.viewport_x : 0,
      viewportY: ref.viewport_has_value ? ref.viewport_y : 0,
      wideTail: ref.viewport_has_value && ref.wide_tail,
      visible: ref.visible,
      blinking: ref.blinking,
      passwordInput: ref.password_input,
      visualStyle: ref.visual_style,
    );
  }

  @override
  int renderStateGetImagePlacementsGeneration(LibGhosttyHandle state) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state.value),
      .imagePlacementsGeneration,
      scratch.outU64.cast(),
    );
    checkResultCode(result.value, operation: 'ghostty_render_state_get');
    return scratch.outU64.value;
  }

  @override
  List<RenderedKittyPlacement> renderStateGetKittyPlacements(
    LibGhosttyHandle state,
  ) {
    final scratch = _scratch.value;
    final out = scratch.outU64.cast<RenderStateImageIterator>();
    checkResultCode(
      ghostty_render_state_image_iterator_new(nullptr, out).value,
      operation: 'ghostty_render_state_image_iterator_new',
    );
    final iterator = out.value;
    try {
      checkResultCode(
        ghostty_render_state_get(
          Pointer.fromAddress(state.value),
          .imageIterator,
          out.cast(),
        ).value,
        operation: 'ghostty_render_state_get',
      );
      final placements = <RenderedKittyPlacement>[];
      int word(int index) => (scratch.multiOut + index).cast<Uint32>().value;
      while (ghostty_render_state_image_iterator_next(iterator)) {
        final result = ghostty_render_state_image_get_multi(
          iterator,
          imagePlacementKeys.length,
          scratch.imageKeys,
          scratch.multiValues,
          nullptr,
        );
        if (result == .noValue) continue;
        checkResultCode(
          result.value,
          operation: 'ghostty_render_state_image_get_multi',
        );
        placements.add(readKittyPlacement(scratch.multiOut.value, word));
      }
      return placements;
    } finally {
      ghostty_render_state_image_iterator_free(iterator);
    }
  }

  @override
  RenderOverscan renderStateGetOverscan(LibGhosttyHandle state) =>
      _renderStateGetOverscan(state, RenderStateData.overscan);

  @override
  RenderOverscan renderStateGetOverscanRequest(LibGhosttyHandle state) =>
      _renderStateGetOverscan(state, RenderStateData.overscanRequest);

  @override
  RawRenderStateSummary renderStateGetSummary(LibGhosttyHandle state) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_get_multi(
      Pointer.fromAddress(state.value),
      renderStateSummaryKeys.length,
      scratch.renderStateKeys,
      scratch.multiValues,
      scratch.outSize,
    );
    checkCode(result, operation: 'ghostty_render_state_get_multi');
    return (
      cols: (scratch.multiOut + 0).cast<Uint16>().value,
      rows: (scratch.multiOut + 1).cast<Uint16>().value,
      dirty: .fromValue((scratch.multiOut + 2).cast<Int32>().value),
    );
  }

  @override
  LibGhosttyHandle renderStateNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateImpl>>();
      final result = ghostty_render_state_new(nullptr, ptr);
      checkCode(result, operation: 'ghostty_render_state_new');
      renderScratch.retain();
      return LibGhosttyHandle.fromAddress(ptr.value.address);
    });
  }

  @override
  void renderStateSetDirty(LibGhosttyHandle state, RenderStateDirty dirty) {
    final scratch = _scratch.value;
    scratch.outI32.value = dirty.value;
    final result = ghostty_render_state_set(
      Pointer.fromAddress(state.value),
      .dirty,
      scratch.outI32.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_set');
  }

  @override
  void renderStateSetOverscanRequest(
    LibGhosttyHandle state,
    RenderOverscan overscan,
  ) {
    final scratch = _scratch.value;
    scratch.outOverscan.ref
      ..above = overscan.above
      ..below = overscan.below;
    final result = ghostty_render_state_set(
      Pointer.fromAddress(state.value),
      RenderStateOption.overscan,
      scratch.outOverscan.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_set');
  }

  @override
  void renderStateUpdate(LibGhosttyHandle state, LibGhosttyHandle terminal) =>
      checkCode(
        ghostty_render_state_update(
          .fromAddress(state.value),
          .fromAddress(terminal.value),
        ),
        operation: 'ghostty_render_state_update',
      );

  @override
  void rowCellsFree(LibGhosttyHandle cells) {
    ghostty_render_state_row_cells_free(.fromAddress(cells.value));
    if (_cells.address == cells.value) _cells = nullptr;
  }

  // Reuse only the pointer wrapper. Interleaved iterators still pass
  // their own address to every call.
  RenderStateRowCells _cells = nullptr;
  RenderStateRowCells _cellPointer(LibGhosttyHandle cells) {
    if (_cells.address != cells.value) _cells = .fromAddress(cells.value);
    return _cells;
  }

  @override
  int? rowCellsGetBgColorArgb(LibGhosttyHandle cells) =>
      _color(cells, .bgColor);

  @override
  int? rowCellsGetFgColorArgb(LibGhosttyHandle cells) =>
      _color(cells, .fgColor);

  int? _color(LibGhosttyHandle cells, RenderStateRowCellsData field) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells.value),
      field,
      scratch.outColorRgb.cast(),
    );
    if (result == .noValue) return null;
    checkCode(result, operation: 'ghostty_render_state_row_cells_get');
    return _packedColor(scratch.outColorRgb.ref);
  }

  @override
  int rowCellsGetGraphemeLen(LibGhosttyHandle cells) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells.value),
      .graphemesLen,
      scratch.outU32.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_cells_get');
    return scratch.outU32.value;
  }

  @override
  List<int> rowCellsGetGraphemes(LibGhosttyHandle cells, int len) {
    final scratch = _scratch.value;
    if (len <= 0) return const [];
    final buf = len <= _RenderScratch.inlineCodepoints
        ? scratch.textBuffer
        : calloc<Uint32>(len);
    try {
      scratch.graphemeBuffer.ref
        ..ptr = buf
        ..cap = len
        ..len = 0;
      final result = ghostty_render_state_row_cells_get(
        Pointer.fromAddress(cells.value),
        .graphemesBuf,
        scratch.graphemeBuffer.cast(),
      );
      checkCode(result, operation: 'ghostty_render_state_row_cells_get');
      return _copyCodepoints(buf, scratch.graphemeBuffer.ref.len, len);
    } finally {
      if (len > _RenderScratch.inlineCodepoints) calloc.free(buf);
    }
  }

  @override
  bool rowCellsGetHasStyling(LibGhosttyHandle cells) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells.value),
      .hasStyling,
      scratch.outBool.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_cells_get');
    return scratch.outBool.value;
  }

  @override
  bool rowCellsGetSelected(LibGhosttyHandle cells) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_cells_get(
      Pointer.fromAddress(cells.value),
      .selected,
      scratch.outBool.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_cells_get');
    return scratch.outBool.value;
  }

  @override
  void rowCellsGetStyle(LibGhosttyHandle cells, CellStyleWords out) {
    final scratch = _scratch.value;
    final code = _getCellStyle(
      _cellPointer(cells),
      RenderStateRowCellsData.style.value,
      scratch.outStyle,
    );
    checkResultCode(code, operation: 'ghostty_render_state_row_cells_get');
    if (Endian.host != Endian.little) {
      copyNativeStyleBytes(scratch.outStyle, out);
      return;
    }
    final words = scratch.styleWords;
    out.set(words[0], words[1], words[2], words[3]);
  }

  @override
  RawRowCellsSummary rowCellsGetSummary(LibGhosttyHandle cells) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_cells_get_multi(
      Pointer.fromAddress(cells.value),
      rowCellsSummaryKeys.length,
      scratch.rowCellsKeys,
      scratch.multiValues,
      scratch.outSize,
    );
    checkResultCode(
      result.value,
      operation: 'ghostty_render_state_row_cells_get_multi',
    );
    return (
      rawCell: RawCell((scratch.multiOut + 0).value),
      graphemeLen: (scratch.multiOut + 1).cast<Uint32>().value,
      selected: (scratch.multiOut + 2).cast<Bool>().value,
    );
  }

  @override
  void rowCellsInit(LibGhosttyHandle cells, LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final ptr = scratch.outU64.cast<RenderStateRowCells>();
    ptr.value = Pointer.fromAddress(cells.value);
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      .cells,
      ptr.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_get');
  }

  @override
  LibGhosttyHandle rowCellsNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateRowCellsImpl>>();
      final result = ghostty_render_state_row_cells_new(nullptr, ptr);
      checkCode(result, operation: 'ghostty_render_state_row_cells_new');
      return LibGhosttyHandle.fromAddress(ptr.value.address);
    });
  }

  @override
  bool rowCellsNext(LibGhosttyHandle cells) =>
      ghostty_render_state_row_cells_next(_cellPointer(cells));

  @override
  void rowCellsSelect(LibGhosttyHandle cells, int x) => checkCode(
    ghostty_render_state_row_cells_select(_cellPointer(cells), x),
    operation: 'ghostty_render_state_row_cells_select',
  );

  @override
  RawRowSummary rowGetSummary(RawRow row) {
    final scratch = _scratch.value;
    final result = ghostty_row_get_multi(
      row.value,
      rowSummaryKeys.length,
      scratch.rowKeys,
      scratch.multiValues,
      scratch.outSize,
    );
    checkCode(result, operation: 'ghostty_row_get_multi');
    return (
      wrap: (scratch.multiOut + 0).cast<Bool>().value,
      wrapContinuation: (scratch.multiOut + 1).cast<Bool>().value,
      grapheme: (scratch.multiOut + 2).cast<Bool>().value,
      styled: (scratch.multiOut + 3).cast<Bool>().value,
      hyperlink: (scratch.multiOut + 4).cast<Bool>().value,
      semanticPrompt: .fromValue((scratch.multiOut + 5).cast<Int32>().value),
      kittyVirtualPlaceholder: (scratch.multiOut + 6).cast<Bool>().value,
    );
  }

  @override
  bool rowGetWrap(RawRow row) {
    final scratch = _scratch.value;
    final result = ghostty_row_get(row.value, .wrap, scratch.outBool.cast());
    checkCode(result, operation: 'ghostty_row_get');
    return scratch.outBool.value;
  }

  @override
  void rowIteratorFree(LibGhosttyHandle iterator) =>
      ghostty_render_state_row_iterator_free(.fromAddress(iterator.value));

  @override
  bool rowIteratorGetDirty(LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      .dirty,
      scratch.outBool.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_get');
    return scratch.outBool.value;
  }

  @override
  RenderRowId rowIteratorGetId(LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      RenderStateRowData.id,
      scratch.outRowId.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_get');
    final words = scratch.outRowId.ref.bits;
    BigInt readWord(int index) {
      final bits = words[index];
      final word = BigInt.from(bits);
      return bits < 0 ? word & _rowIdWordMask : word;
    }

    return RenderRowId(word0: readWord(0), word1: readWord(1));
  }

  @override
  bool rowIteratorGetRawCells(LibGhosttyHandle iterator, RawCellsView view) {
    final scratch = _scratch.value;
    view.clear();
    final cellsOut = scratch.multiOut.cast<native.CellsView>();
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      RenderStateRowData.cellsRaw,
      cellsOut.cast(),
    );
    if (result == .unsupported) return false;
    checkCode(result, operation: 'ghostty_render_state_row_get');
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

  @override
  RawRow rowIteratorGetRawRow(LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      .raw,
      scratch.outU64.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_get');
    return RawRow(scratch.outU64.value);
  }

  @override
  ({int startCol, int endCol})? rowIteratorGetSelection(
    LibGhosttyHandle iterator,
  ) {
    final scratch = _scratch.value;
    final selection = scratch.outSelection;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      .selection,
      selection.cast(),
    );
    if (result == .noValue) return null;
    checkCode(result, operation: 'ghostty_render_state_row_get');
    return (startCol: selection.ref.start_x, endCol: selection.ref.end_x);
  }

  @override
  int rowIteratorGetViewportY(LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_row_get(
      Pointer.fromAddress(iterator.value),
      RenderStateRowData.viewportY,
      scratch.outI32.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_get');
    return scratch.outI32.value;
  }

  @override
  void rowIteratorInit(
    LibGhosttyHandle iterator,
    LibGhosttyHandle renderState,
  ) {
    final scratch = _scratch.value;
    final ptr = scratch.outU64.cast<RenderStateRowIterator>();
    ptr.value = Pointer.fromAddress(iterator.value);
    final result = ghostty_render_state_get(
      Pointer.fromAddress(renderState.value),
      .rowIterator,
      ptr.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_get');
  }

  @override
  LibGhosttyHandle rowIteratorNew() {
    return using((arena) {
      final ptr = arena<Pointer<RenderStateRowIteratorImpl>>();
      final result = ghostty_render_state_row_iterator_new(nullptr, ptr);
      checkCode(result, operation: 'ghostty_render_state_row_iterator_new');
      return LibGhosttyHandle.fromAddress(ptr.value.address);
    });
  }

  @override
  bool rowIteratorNext(LibGhosttyHandle iterator) =>
      ghostty_render_state_row_iterator_next(.fromAddress(iterator.value));

  @override
  int? rowIteratorNextDirty(LibGhosttyHandle iterator) {
    final scratch = _scratch.value;
    final hasNext = ghostty_render_state_row_iterator_next_dirty(
      Pointer.fromAddress(iterator.value),
      scratch.outU16,
    );
    return hasNext ? scratch.outU16.value : null;
  }

  @override
  void rowIteratorSetDirty(LibGhosttyHandle iterator, {required bool dirty}) {
    final scratch = _scratch.value;
    scratch.outBool.value = dirty;
    final result = ghostty_render_state_row_set(
      Pointer.fromAddress(iterator.value),
      .dirty,
      scratch.outBool.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_row_set');
  }

  @override
  RawGridRef terminalGridRef(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    final scratch = _scratch.value;
    final point = scratch.multiOut.cast<_GridQuery>().ref.point;
    final grid = scratch.multiOut.cast<GridRef>();
    _writePoint(point, pointTag, position);
    final result = ghostty_terminal_grid_ref(
      Pointer.fromAddress(terminal.value),
      point,
      grid,
    );
    checkCode(result, operation: 'ghostty_terminal_grid_ref');
    return _readGridRef(grid.ref);
  }

  @override
  LibGhosttyHandle terminalGridRefTrack(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    return using((arena) {
      final point = arena<Point>();
      final out = arena<Pointer<TrackedGridRefImpl>>();
      _writePoint(point.ref, pointTag, position);
      final result = ghostty_terminal_grid_ref_track(
        Pointer.fromAddress(terminal.value),
        point.ref,
        out,
      );
      checkCode(result, operation: 'ghostty_terminal_grid_ref_track');
      return LibGhosttyHandle.fromAddress(out.value.address);
    });
  }

  @override
  Position? terminalPointFromGridRef(
    LibGhosttyHandle terminal,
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
        Pointer.fromAddress(terminal.value),
        gridRef,
        pointTag,
        out,
      );
      if (result == .noValue) return null;
      checkCode(result, operation: 'ghostty_terminal_point_from_grid_ref');
      return Position(row: out.ref.y, col: out.ref.x);
    });
  }

  @override
  void trackedGridRefFree(LibGhosttyHandle ref) =>
      ghostty_tracked_grid_ref_free(.fromAddress(ref.value));

  @override
  bool trackedGridRefHasValue(LibGhosttyHandle ref) =>
      ghostty_tracked_grid_ref_has_value(.fromAddress(ref.value));

  @override
  Position? trackedGridRefPoint(LibGhosttyHandle ref, PointTag pointTag) {
    return using((arena) {
      final out = arena<PointCoordinate>();
      final result = ghostty_tracked_grid_ref_point(
        Pointer.fromAddress(ref.value),
        pointTag,
        out,
      );
      if (result == .noValue) return null;
      checkCode(result, operation: 'ghostty_tracked_grid_ref_point');
      return Position(row: out.ref.y, col: out.ref.x);
    });
  }

  @override
  void trackedGridRefSet(
    LibGhosttyHandle ref,
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  ) {
    return using((arena) {
      final point = arena<Point>();
      _writePoint(point.ref, pointTag, position);
      final result = ghostty_tracked_grid_ref_set(
        Pointer.fromAddress(ref.value),
        Pointer.fromAddress(terminal.value),
        point.ref,
      );
      checkCode(result, operation: 'ghostty_tracked_grid_ref_set');
    });
  }

  @override
  RawGridRef? trackedGridRefSnapshot(LibGhosttyHandle ref) {
    return using((arena) {
      final gridRef = arena<GridRef>();
      final result = ghostty_tracked_grid_ref_snapshot(
        Pointer.fromAddress(ref.value),
        gridRef,
      );
      if (result == .noValue) return null;
      checkCode(result, operation: 'ghostty_tracked_grid_ref_snapshot');
      return _readGridRef(gridRef.ref);
    });
  }

  bool _cellGetBool(RawCell cell, CellData data) {
    final scratch = _scratch.value;
    final result = ghostty_cell_get(cell.value, data, scratch.outBool.cast());
    checkCode(result, operation: 'ghostty_cell_get');
    return scratch.outBool.value;
  }

  int _cellGetI32(RawCell cell, CellData data) {
    final scratch = _scratch.value;
    final result = ghostty_cell_get(cell.value, data, scratch.outI32.cast());
    checkCode(result, operation: 'ghostty_cell_get');
    return scratch.outI32.value;
  }

  RenderOverscan _renderStateGetOverscan(
    LibGhosttyHandle state,
    RenderStateData data,
  ) {
    final scratch = _scratch.value;
    final result = ghostty_render_state_get(
      Pointer.fromAddress(state.value),
      data,
      scratch.outOverscan.cast(),
    );
    checkCode(result, operation: 'ghostty_render_state_get');
    return RenderOverscan(
      above: scratch.outOverscan.ref.above,
      below: scratch.outOverscan.ref.below,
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
