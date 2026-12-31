import 'dart:typed_data' show Uint32List;

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

class const CellSnapshot({
  final String content = '',
  final bool hasText = false,
  final CellWide wide = CellWide.narrow,
  final Style style = const Style(),
  final CellColor foreground = const DefaultColor(),
  final CellColor background = const DefaultColor(),
  final SgrUnderline underlineStyle = SgrUnderline.none,
  final bool hasHyperlink = false,
}) {
  bool get isEmpty => !hasText;
}

CellSnapshot readCellAt(Terminal terminal, int row, int col) {
  final rs = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index != row) continue;
      cells.reset(rows);
      while (cells.next()) {
        if (cells.col != col) continue;
        return CellSnapshot(
          content: cells.content,
          hasText: cells.hasText,
          wide: cells.wide,
          style: cells.style,
          foreground: cells.style.foreground,
          background: cells.style.background,
          underlineStyle: cells.style.underline,
          hasHyperlink: cells.hasHyperlink,
        );
      }
    }
    return const CellSnapshot();
  } finally {
    cells.dispose();
    rows.dispose();
    rs.dispose();
  }
}

/// Queries the dirty flag for [row] from an already-updated [renderState].
///
/// Takes a [RenderState] (instead of allocating a fresh one) because the
/// first [RenderState.update] on a freshly allocated render state marks
/// every row dirty unconditionally; using the caller's render state keeps
/// the flag consistent with whatever per-row clearing the caller has done.
bool isRowDirty(RenderState renderState, int row) {
  final rows = RowIterator();
  try {
    rows.reset(renderState);
    while (rows.next()) {
      if (rows.index == row) return rows.dirty;
    }
    return false;
  } finally {
    rows.dispose();
  }
}

bool isRowWrapped(Terminal terminal, int row) {
  final rs = RenderState();
  final rows = RowIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index == row) return rows.wrap;
    }
    return false;
  } finally {
    rows.dispose();
    rs.dispose();
  }
}

String readRowText(Terminal terminal, int row) {
  final rs = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index != row) continue;
      final buffer = StringBuffer();
      cells.reset(rows);
      while (cells.next()) {
        buffer.write(cells.content);
      }
      return buffer.toString();
    }
    return '';
  } finally {
    cells.dispose();
    rows.dispose();
    rs.dispose();
  }
}

final cellReads = <String, Object? Function(CellIterator)>{
  'background': (cells) => cells.background,
  'backgroundArgb': (cells) => cells.backgroundArgb,
  'codepoint': (cells) => cells.codepoint,
  'col': (cells) => cells.col,
  'content': (cells) => cells.content,
  'contentEnd': (cells) => cells.contentEnd,
  'copyPlainRgb': (cells) => cells.copyPlainRgb(Uint32List(2)),
  'foreground': (cells) => cells.foreground,
  'foregroundArgb': (cells) => cells.foregroundArgb,
  'graphemeLength': (cells) => cells.graphemeLength,
  'hasHyperlink': (cells) => cells.hasHyperlink,
  'hasStyling': (cells) => cells.hasStyling,
  'hasText': (cells) => cells.hasText,
  'isProtected': (cells) => cells.isProtected,
  'isSelected': (cells) => cells.isSelected,
  'semanticContent': (cells) => cells.semanticContent,
  'style': (cells) => cells.style,
  'styleId': (cells) => cells.styleId,
  'wide': (cells) => cells.wide,
};

void expectInvalidCells(CellIterator cells) {
  for (final read in cellReads.entries) {
    expect(() => read.value(cells), throwsStateError, reason: read.key);
  }
  expect(cells.next, throwsStateError);
  expect(() => cells.select(0), throwsStateError);
}
