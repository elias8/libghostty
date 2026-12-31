import 'dart:math' show max;

import '../../generated/libghostty_enums.g.dart';
import '../../types/types.dart';
import '../types.dart';

const rowCellsSummaryKeys = <RenderStateRowCellsData>[
  .raw,
  .graphemesLen,
  .selected,
];
const cellSummaryKeys = <CellData>[.codepoint, .styleId, .wide];
const rowSummaryKeys = <RowData>[
  .wrap,
  .wrapContinuation,
  .grapheme,
  .styled,
  .hyperlink,
  .semanticPrompt,
  .kittyVirtualPlaceholder,
];
const renderStateSummaryKeys = <RenderStateData>[.cols, .rows, .dirty];

// The generation occupies a whole 64-bit slot. The remaining fields use
// the first four bytes of each slot on both native and WebAssembly.
const imagePlacementKeys = <RenderStateImageData>[
  .imageGeneration,
  .kittyKind,
  .imageId,
  .kittyPlacementId,
  .layer,
  .z,
  .cellOffsetX,
  .cellOffsetY,
  .viewportCol,
  .viewportRow,
  .gridCols,
  .gridRows,
  .pixelWidth,
  .pixelHeight,
  .sourceX,
  .sourceY,
  .sourceWidth,
  .sourceHeight,
];

// Native and Wasm queries share output storage within each backend.
final renderQuerySlots = [
  rowCellsSummaryKeys.length,
  cellSummaryKeys.length,
  rowSummaryKeys.length,
  renderStateSummaryKeys.length,
  imagePlacementKeys.length,
].reduce(max);

RenderedKittyPlacement readKittyPlacement(
  int generation,
  int Function(int) word,
) => (
  imageGeneration: generation,
  kind: .fromValue(word(1)),
  imageId: word(2),
  placementId: word(3),
  layer: .fromValue(word(4)),
  z: word(5).toSigned(32),
  xOffset: word(6),
  yOffset: word(7),
  viewportCol: word(8).toSigned(32),
  viewportRow: word(9).toSigned(32),
  gridCols: word(10),
  gridRows: word(11),
  pixelWidth: word(12),
  pixelHeight: word(13),
  sourceX: word(14),
  sourceY: word(15),
  sourceWidth: word(16),
  sourceHeight: word(17),
);

abstract interface class RenderBindings() {
  bool cellGetHasHyperlink(RawCell cell);
  bool cellGetProtected(RawCell cell);
  CellSemanticContent cellGetSemanticContent(RawCell cell);
  RawCellSummary cellGetSummary(RawCell cell);
  CellWide cellGetWide(RawCell cell);
  bool decodeRawCell(RawCellsView view, int index, RawCellData output);

  RawCell gridRefCell(RawGridRef ref);
  List<int> gridRefGraphemes(RawGridRef ref);
  String? gridRefHyperlinkUri(RawGridRef ref);
  RawRow gridRefRow(RawGridRef ref);
  Style gridRefStyle(RawGridRef ref);

  void renderStateClean(LibGhosttyHandle state);
  void renderStateFree(LibGhosttyHandle state);
  TerminalColors renderStateGetColors(
    LibGhosttyHandle state, [
    TerminalColors? previous,
  ]);
  RenderStateCursor renderStateGetCursor(LibGhosttyHandle state);
  int renderStateGetImagePlacementsGeneration(LibGhosttyHandle state);
  List<RenderedKittyPlacement> renderStateGetKittyPlacements(
    LibGhosttyHandle state,
  );
  RenderOverscan renderStateGetOverscan(LibGhosttyHandle state);
  RenderOverscan renderStateGetOverscanRequest(LibGhosttyHandle state);
  RawRenderStateSummary renderStateGetSummary(LibGhosttyHandle state);
  LibGhosttyHandle renderStateNew();
  void renderStateSetDirty(LibGhosttyHandle state, RenderStateDirty dirty);
  void renderStateSetOverscanRequest(
    LibGhosttyHandle state,
    RenderOverscan overscan,
  );
  void renderStateUpdate(LibGhosttyHandle state, LibGhosttyHandle terminal);

  void rowCellsFree(LibGhosttyHandle cells);
  int? rowCellsGetBgColorArgb(LibGhosttyHandle cells);
  int? rowCellsGetFgColorArgb(LibGhosttyHandle cells);
  int rowCellsGetGraphemeLen(LibGhosttyHandle cells);
  List<int> rowCellsGetGraphemes(LibGhosttyHandle cells, int len);
  bool rowCellsGetHasStyling(LibGhosttyHandle cells);
  bool rowCellsGetSelected(LibGhosttyHandle cells);
  void rowCellsGetStyle(LibGhosttyHandle cells, CellStyleWords out);
  RawRowCellsSummary rowCellsGetSummary(LibGhosttyHandle cells);
  void rowCellsInit(LibGhosttyHandle cells, LibGhosttyHandle iterator);
  LibGhosttyHandle rowCellsNew();
  bool rowCellsNext(LibGhosttyHandle cells);
  void rowCellsSelect(LibGhosttyHandle cells, int x);

  RawRowSummary rowGetSummary(RawRow row);
  bool rowGetWrap(RawRow row);

  void rowIteratorFree(LibGhosttyHandle iterator);
  bool rowIteratorGetDirty(LibGhosttyHandle iterator);
  RenderRowId rowIteratorGetId(LibGhosttyHandle iterator);
  int rowIteratorGetViewportY(LibGhosttyHandle iterator);
  RawRow rowIteratorGetRawRow(LibGhosttyHandle iterator);
  ({int startCol, int endCol})? rowIteratorGetSelection(
    LibGhosttyHandle iterator,
  );

  bool rowIteratorGetRawCells(LibGhosttyHandle iterator, RawCellsView view);
  void rowIteratorInit(LibGhosttyHandle iterator, LibGhosttyHandle state);
  LibGhosttyHandle rowIteratorNew();
  bool rowIteratorNext(LibGhosttyHandle iterator);
  int? rowIteratorNextDirty(LibGhosttyHandle iterator);
  void rowIteratorSetDirty(LibGhosttyHandle iterator, {required bool dirty});

  RawGridRef terminalGridRef(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  );
  LibGhosttyHandle terminalGridRefTrack(
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  );
  Position? terminalPointFromGridRef(
    LibGhosttyHandle terminal,
    RawGridRef ref,
    PointTag pointTag,
  );
  void trackedGridRefFree(LibGhosttyHandle ref);
  bool trackedGridRefHasValue(LibGhosttyHandle ref);
  Position? trackedGridRefPoint(LibGhosttyHandle ref, PointTag pointTag);
  void trackedGridRefSet(
    LibGhosttyHandle ref,
    LibGhosttyHandle terminal,
    PointTag pointTag,
    Position position,
  );
  RawGridRef? trackedGridRefSnapshot(LibGhosttyHandle ref);
}

RgbColor unpackRgb(int argb) =>
    RgbColor((argb >>> 16) & 0xff, (argb >>> 8) & 0xff, argb & 0xff);

/// Builds a color snapshot without modifying an earlier one.
///
/// Pass null for [updatedPalette] when all entries match [previous].
TerminalColors snapshotColors(
  TerminalColors? previous,
  List<RgbColor>? updatedPalette, {
  required int foreground,
  required int background,
  required int? cursor,
}) {
  if (previous != null &&
      updatedPalette == null &&
      previous.foreground.toArgb32 == foreground &&
      previous.background.toArgb32 == background &&
      previous.cursor?.toArgb32 == cursor) {
    return previous;
  }
  return TerminalColors(
    foreground: unpackRgb(foreground),
    background: unpackRgb(background),
    cursor: cursor == null ? null : unpackRgb(cursor),
    palette: updatedPalette == null
        ? previous!.palette
        : List.unmodifiable(updatedPalette),
  );
}
