import 'dart:typed_data';

import '../generated/libghostty_enums.g.dart';
import 'raw_values.dart';
import 'result_helpers.dart';
import 'wasm/layouts.dart' show WebCells;

export 'raw_values.dart';
export 'style.dart' show CellStyleWords;
export 'wasm/layouts.dart' show PackedCell, RawCellData, usesCellAddress;

typedef RawOscUnknownCommandData = ({
  Uint8List content,
  bool truncated,
  OscTerminator terminator,
});

const defaultRawColor = (tag: StyleColorTag.none, palette: 0, r: 0, g: 0, b: 0);

/// Unwraps a C result, throwing on a non-success code.
T check<T>(CResult<T> result, {String? operation}) {
  checkCode(result.$1, operation: operation);
  return result.$2;
}

/// Throws when [code] is a non-success result.
@pragma('vm:prefer-inline')
void checkCode(Result code, {String? operation}) =>
    checkResultCode(code.value, operation: operation);

/// A C function result: the result code paired with a value.
typedef CResult<T> = (Result code, T value);

/// Scalar cell metadata captured by one boundary query.
typedef RawCellSummary = ({int codepoint, int styleId, CellWide wide});

/// C tagged union for a color.
typedef RawColor = ({StyleColorTag tag, int palette, int r, int g, int b});

/// An untracked native grid reference.
typedef RawGridRef = ({int node, int x, int y});

/// Render-state dimensions and dirty state returned by a batched query.
typedef RawRenderStateSummary = ({int cols, int rows, RenderStateDirty dirty});

/// Current render cell data captured by one boundary query.
typedef RawRowCellsSummary = ({
  RawCell rawCell,
  int graphemeLen,
  bool selected,
});

/// Scalar row metadata captured by one boundary query.
typedef RawRowSummary = ({
  bool wrap,
  bool wrapContinuation,
  bool grapheme,
  bool styled,
  bool hyperlink,
  RowSemanticPrompt semanticPrompt,
  bool kittyVirtualPlaceholder,
});

/// A native selection range using untracked grid references.
typedef RawSelection = ({RawGridRef start, RawGridRef end, bool rectangle});

/// Readable selection gesture state captured by one boundary query.
typedef RawSelectionGestureState = ({
  int clickCount,
  bool dragged,
  SelectionGestureAutoscroll autoscroll,
  SelectionGestureBehavior behavior,
  RawGridRef? anchor,
});

/// Row-local cell storage acquired from a render-state row.
///
/// This type is internal to the bindings. A view is reused by its owner rather
/// than allocated for every row. Contents must be reacquired after the row or
/// render state changes, including when the binding keeps an owned copy.
final class RawCellsView() {
  /// Reusable cursor for web bindings. Native reads the cell directly.
  WebCells? webCells;

  // The binding has validated the packed layout for direct reads.
  var _direct = false;
  var address = 0;
  var length = 0;

  void clear() => set(address: 0, length: 0);

  // Short views may have scalar cells beyond their last packed entry.
  int packedAddressFor(int columns) =>
      _direct && length == columns ? address : 0;

  void set({required int address, required int length, bool direct = false}) {
    _direct = direct;
    this.address = address;
    this.length = length;
  }
}

/// An opaque libghostty handle represented by its native address or Wasm
/// pointer.
extension type const LibGhosttyHandle._(int value) {
  const new fromAddress(int value) : this._(value);
}
