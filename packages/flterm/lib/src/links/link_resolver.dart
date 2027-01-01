import 'package:flutter/foundation.dart' show immutable, internal;
import 'package:libghostty/libghostty.dart' show Position, Terminal;

import 'link_settings.dart';
import 'link_snapshot.dart';
import 'logical_line.dart';
import 'text_link_patterns.dart';

/// Terminal and grid dimensions used to resolve viewport links.
@internal
@immutable
final class const LinkContext({
  required final Terminal terminal,
  required final int rows,
  required final int cols,
}) {
  @override
  int get hashCode => Object.hash(terminal, rows, cols);

  @override
  bool operator ==(Object other) =>
      other is LinkContext &&
      terminal == other.terminal &&
      rows == other.rows &&
      cols == other.cols;

  LinkSnapshot buildSnapshot(LinkSettings settings, {LinkFrame? frame}) {
    if (settings.types.isEmpty) return .empty;

    final lines = LogicalLine.visible(
      terminal,
      rows: rows,
      cols: cols,
      frame: frame,
    );
    return LinkSnapshot(_matches(lines, settings));
  }

  /// Hit testing scans only the logical line under [position].
  ActivatedLink? linkAt(Position position, LinkSettings settings) {
    if (settings.types.isEmpty) return null;

    final line = LogicalLine.atPosition(
      terminal,
      position,
      rows: rows,
      cols: cols,
    );
    if (line == null) return null;

    final matches = _matches([line], settings);
    for (final match in matches) {
      if (match.contains(position)) return match.link;
    }
    return null;
  }

  List<LinkMatch> _matches(List<LogicalLine> lines, LinkSettings settings) {
    final types = settings.types;
    return LinkMatch.resolveOverlaps([
      if (types.contains(LinkType.osc8)) ..._osc8Matches(lines),
      if (types.contains(LinkType.text)) ..._textMatches(lines),
      if (types.contains(LinkType.custom))
        for (final (index, rule) in settings.rules.indexed)
          ..._textMatches(lines, rule: rule, sourceOrder: index),
    ]);
  }
}

/// Groups adjacent visible cells carrying the same OSC 8 URI.
Iterable<LinkMatch> _osc8Matches(List<LogicalLine> lines) sync* {
  for (final line in lines) {
    final uris = line.uris;
    for (var start = 0; start < uris.length;) {
      final uri = uris[start];
      var end = start + 1;
      while (end < uris.length && uris[end] == uri) {
        end++;
      }
      if (uri != null) {
        yield LinkMatch(
          hoverOnly: false,
          priority: 1 << 30,
          sourceOrder: -2,
          link: ActivatedLink(
            type: .osc8,
            uri: Uri.tryParse(uri),
            text: line.textForCellRange(start, end - 1),
            range: line.rangeForCellRange(start, end - 1),
          ),
        );
      }
      start = end;
    }
  }
}

/// Built-in and custom rules use the same scan limits and coordinate mapping.
Iterable<LinkMatch> _textMatches(
  List<LogicalLine> lines, {
  LinkRule? rule,
  int sourceOrder = -1,
}) sync* {
  for (final line in lines) {
    if (line.text.isEmpty ||
        line.text.length > TextLinkPatterns.maxLineLength) {
      continue;
    }
    final matches =
        rule?.pattern.allMatches(line.text) ??
        TextLinkPatterns.matches(line.text);
    for (final match in matches.take(TextLinkPatterns.maxMatchesPerLine)) {
      final (text, uri) = rule == null
          ? TextLinkPatterns.parse(match)
          : (match[0]!, null);
      if (text.isEmpty) continue;
      final range = line.rangeForOffsets(
        match.start,
        match.start + text.length,
        rejectAdjacent: rule == null,
      );
      if (range == null) continue;
      yield LinkMatch(
        priority: rule?.priority ?? -1,
        hoverOnly: rule?.highlightMode == .hover,
        sourceOrder: sourceOrder,
        link: ActivatedLink(
          type: rule == null ? .text : .custom,
          id: rule?.id,
          text: text,
          uri: uri,
          range: range,
          captureGroups: rule == null
              ? const []
              : [for (var i = 1; i <= match.groupCount; i++) match.group(i)],
        ),
      );
    }
  }
}
