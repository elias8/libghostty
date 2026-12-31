import 'package:flutter/foundation.dart';

import '../foundation/cell_range.dart';
import '../foundation/terminal_gesture_settings.dart';

/// Data reported when a terminal link is activated.
@immutable
final class const ActivatedLink({
  /// Source category that produced the link.
  required final LinkType type,

  /// Text covered by the activated link.
  ///
  /// File paths retain any line and column suffix. The application decides
  /// how to interpret the path in the context of the running program.
  required final String text,

  /// First and last viewport cells covered by the link, both inclusive.
  required final CellRange range,

  /// Stable identifier for custom links.
  ///
  /// Built-in link types leave this null. Custom regex rules use
  /// [LinkRule.id] so activation callbacks can route matches without
  /// inspecting the matched text.
  final String? id,

  /// Parsed URI for OSC 8 and URI-like text links.
  final Uri? uri,

  /// Capture groups for a custom regex rule.
  ///
  /// Entries are nullable because Dart reports an unmatched optional capture
  /// group as `null`.
  final List<String?> captureGroups = const [],
}) {
  @override
  int get hashCode =>
      Object.hash(type, id, text, uri, range, Object.hashAll(captureGroups));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ActivatedLink &&
          type == other.type &&
          id == other.id &&
          text == other.text &&
          uri == other.uri &&
          range == other.range &&
          listEquals(captureGroups, other.captureGroups);
}

/// Determines when a link rule contributes visible link styling.
enum LinkHighlightMode() {
  /// Highlights matching text whenever it is visible.
  ///
  /// This requires scanning the visible text as output arrives. Prefer
  /// [hover] for terminals that display large amounts of changing text.
  always,

  /// Highlights matching text only when it is under the pointer and the
  /// activation modifier is satisfied.
  hover,
}

/// A custom regex rule that turns matching terminal text into a link.
@immutable
final class const LinkRule({
  /// Stable identifier reported through [ActivatedLink.id].
  required final String id,

  /// Pattern matched against visible logical terminal lines.
  ///
  /// Capture groups are reported through
  /// [ActivatedLink.captureGroups].
  required final RegExp pattern,

  /// Higher values win when this rule overlaps another detected link.
  final int priority = 0,

  /// When matching ranges should be visibly styled.
  ///
  /// Use [LinkHighlightMode.always] to highlight links before pointer hover.
  final LinkHighlightMode highlightMode = .hover,
}) {
  @override
  int get hashCode => Object.hash(
    id,
    pattern.pattern,
    pattern.isCaseSensitive,
    pattern.isMultiLine,
    pattern.isUnicode,
    pattern.isDotAll,
    priority,
    highlightMode,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkRule &&
          id == other.id &&
          pattern.pattern == other.pattern.pattern &&
          pattern.isCaseSensitive == other.pattern.isCaseSensitive &&
          pattern.isMultiLine == other.pattern.isMultiLine &&
          pattern.isUnicode == other.pattern.isUnicode &&
          pattern.isDotAll == other.pattern.isDotAll &&
          priority == other.priority &&
          highlightMode == other.highlightMode;
}

/// Link detection, styling, and pointer handling configuration.
@immutable
final class const LinkSettings({
  final ValueChanged<ActivatedLink>? onActivate,

  /// Link categories that can be detected, styled, and activated.
  ///
  /// All link categories are enabled by default. Use an empty set to disable
  /// link detection.
  ///
  /// To change the categories, supply a new set in a new [LinkSettings].
  ///
  /// ```dart
  /// const links = LinkSettings(types: {.osc8, .text});
  /// ```
  final Set<LinkType> types = const {.osc8, .text, .custom},

  /// Modifier required to follow a link with the mouse.
  ///
  /// Set to null to allow a plain click. Touch never requires a modifier.
  final GestureModifier? modifier = .primary,

  /// Custom patterns to match against visible text, including wrapped lines.
  ///
  /// Each pattern checks up to 256 matches per line. Lines longer than
  /// 8,192 UTF-16 code units are skipped. Use [LinkHighlightMode.hover]
  /// to avoid scanning every visible line for idle highlighting.
  ///
  /// To change the rules, supply a new list in a new [LinkSettings].
  final List<LinkRule> rules = const [],
}) {
  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(types),
    modifier,
    Object.hashAll(rules),
    onActivate,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinkSettings &&
          onActivate == other.onActivate &&
          setEquals(types, other.types) &&
          modifier == other.modifier &&
          listEquals(rules, other.rules);
}

/// Source category for detected links.
enum LinkType() {
  /// Explicit OSC 8 hyperlink metadata attached to terminal cells.
  osc8,

  /// Built-in URL, URI, and file path detection from visible terminal text.
  text,

  /// Application-defined [LinkRule] matches.
  custom,
}
