import 'package:flutter/foundation.dart' show immutable, internal, listEquals;
import 'package:libghostty/libghostty.dart' show Position;

import '../foundation/cell_range.dart';
import 'link_settings.dart';
import 'logical_line.dart';

typedef LinkSnapshotBuilder = LinkSnapshot Function(LinkFrame frame);

/// Link styling state for the visible viewport.
@internal
@immutable
final class const LinkSnapshot(
  final List<LinkMatch> matches, {
  final CellRange? highlighted,
}) {
  static const empty = LinkSnapshot([]);

  factory highlighted(CellRange range) {
    return LinkSnapshot(const [], highlighted: range);
  }

  @override
  int get hashCode => Object.hash(Object.hashAll(matches), highlighted);

  bool get isEmpty => matches.isEmpty && highlighted == null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkSnapshot &&
          listEquals(matches, other.matches) &&
          highlighted == other.highlighted;

  LinkSnapshot forRow(int row) {
    bool spans(CellRange range) =>
        range.start.row <= row && row <= range.end.row;
    if (matches.isEmpty) {
      return highlighted != null && spans(highlighted!) ? this : empty;
    }
    final local = [
      for (final match in matches)
        if (spans(match.link.range)) match,
    ];
    return local.isEmpty
        ? empty
        : LinkSnapshot(local, highlighted: highlighted);
  }

  /// Whether [position] is in a link with idle styling.
  bool contains(Position position) {
    return matches.any((match) => match.visibleAt(position));
  }

  /// Whether [position] should use highlighted link styling.
  bool isHighlighted(Position position) {
    final range = highlighted;
    if (range == null) return false;
    if (!range.contains(position)) return false;
    if (matches.isEmpty) return true;
    return matches.any((match) => match.contains(position));
  }

  LinkSnapshot frozen() {
    if (identical(matches, empty.matches)) {
      return highlighted == null ? empty : this;
    }
    return isEmpty
        ? empty
        : LinkSnapshot(List.unmodifiable(matches), highlighted: highlighted);
  }

  /// Returns this snapshot with a different highlighted range.
  LinkSnapshot withHighlighted(CellRange? range) {
    if (highlighted == range) return this;
    return matches.isEmpty && range == null
        ? empty
        : LinkSnapshot(matches, highlighted: range);
  }
}

/// A detected link candidate before overlap resolution.
///
/// Detectors can report more than one match for the same cells. Priority,
/// length, and source order decide which candidate survives.
@internal
@immutable
final class const LinkMatch({
  required final ActivatedLink link,
  required final int priority,
  required final bool hoverOnly,

  /// Stable tie-breaker for otherwise equivalent matches.
  ///
  /// Lower values win.
  required final int sourceOrder,
}) {
  @override
  int get hashCode => Object.hash(priority, hoverOnly, sourceOrder, link);

  int get length {
    final range = link.range;
    return range.isSingleRow ? range.end.col - range.start.col + 1 : 1 << 20;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkMatch &&
          priority == other.priority &&
          hoverOnly == other.hoverOnly &&
          sourceOrder == other.sourceOrder &&
          link == other.link;

  bool contains(Position position) => link.range.contains(position);

  bool overlaps(LinkMatch other) {
    return link.range.overlaps(other.link.range);
  }

  bool visibleAt(Position position) => contains(position) && !hoverOnly;

  /// Sorts [matches] in place and keeps the strongest non-overlapping links.
  static List<LinkMatch> resolveOverlaps(List<LinkMatch> matches) {
    final result = <LinkMatch>[];
    matches.sort(_compare);
    for (final match in matches) {
      if (result.any((existing) => existing.overlaps(match))) continue;
      result.add(match);
    }
    return result;
  }

  static int _compare(LinkMatch a, LinkMatch b) {
    final byPriority = b.priority.compareTo(a.priority);
    if (byPriority != 0) return byPriority;
    final byLength = b.length.compareTo(a.length);
    if (byLength != 0) return byLength;
    final bySourceOrder = a.sourceOrder.compareTo(b.sourceOrder);
    if (bySourceOrder != 0) return bySourceOrder;
    final byRow = a.link.range.start.row.compareTo(b.link.range.start.row);
    if (byRow != 0) return byRow;
    return a.link.range.start.col.compareTo(b.link.range.start.col);
  }
}
