import 'package:meta/meta.dart';

import '../generated/libghostty_enums.g.dart';
import 'color.dart';

/// Number of extra rows requested or captured above and below the viewport.
@immutable
final class const RenderOverscan({
  /// Rows above the top of the viewport.
  required final int above,

  /// Rows below the bottom of the viewport.
  required final int below,
}) {
  @override
  int get hashCode => Object.hash(above, below);

  @override
  bool operator ==(Object other) =>
      other is RenderOverscan && other.above == above && other.below == below;

  @override
  String toString() => 'RenderOverscan(above: $above, below: $below)';
}

/// Identifies the same row across render updates.
///
/// Compare IDs for equality or use them as map keys. A row can keep its
/// ID when its contents change. Check the row's dirty flag before reusing
/// cached content.
@immutable
final class const RenderRowId({
  /// First opaque word of the row id.
  required final BigInt word0,

  /// Second opaque word of the row id.
  required final BigInt word1,
}) {
  /// Creates an opaque row id from its two unsigned 64-bit words.
  this;

  @override
  int get hashCode => Object.hash(word0, word1);

  @override
  bool operator ==(Object other) =>
      other is RenderRowId && other.word0 == word0 && other.word1 == word1;

  @override
  String toString() => 'RenderRowId($word0, $word1)';
}

/// Immutable cursor state from a render-state snapshot.
///
/// When [viewportHasValue] is false, [viewportX], [viewportY], and [wideTail]
/// contain placeholder values and must not be used.
@immutable
final class const RenderStateCursor({
  /// Whether the cursor has a position in the visible viewport.
  final bool viewportHasValue = false,

  /// Column within the viewport.
  final int viewportX = 0,

  /// Row within the viewport.
  final int viewportY = 0,

  /// Whether the cursor is on the tail of a wide character.
  final bool wideTail = false,

  /// Whether terminal modes make the cursor visible.
  final bool visible = true,

  /// Whether terminal modes make the cursor blink.
  final bool blinking = false,

  /// Whether the cursor is at a password input field.
  final bool passwordInput = false,

  /// Visual style of the cursor.
  final CursorStyle visualStyle = .block,
}) {
  /// Creates an immutable cursor state.
  ///
  /// [viewportX], [viewportY], and [wideTail] are meaningful only when
  /// [viewportHasValue] is true.
  this;

  @override
  int get hashCode => Object.hash(
    viewportHasValue,
    viewportX,
    viewportY,
    wideTail,
    visible,
    blinking,
    passwordInput,
    visualStyle,
  );

  @override
  bool operator ==(Object other) =>
      other is RenderStateCursor &&
      other.viewportHasValue == viewportHasValue &&
      other.viewportX == viewportX &&
      other.viewportY == viewportY &&
      other.wideTail == wideTail &&
      other.visible == visible &&
      other.blinking == blinking &&
      other.passwordInput == passwordInput &&
      other.visualStyle == visualStyle;

  /// Returns a copy with the given fields replaced.
  RenderStateCursor copyWith({
    bool? viewportHasValue,
    int? viewportX,
    int? viewportY,
    bool? wideTail,
    bool? visible,
    bool? blinking,
    bool? passwordInput,
    CursorStyle? visualStyle,
  }) {
    return RenderStateCursor(
      viewportHasValue: viewportHasValue ?? this.viewportHasValue,
      viewportX: viewportX ?? this.viewportX,
      viewportY: viewportY ?? this.viewportY,
      wideTail: wideTail ?? this.wideTail,
      visible: visible ?? this.visible,
      blinking: blinking ?? this.blinking,
      passwordInput: passwordInput ?? this.passwordInput,
      visualStyle: visualStyle ?? this.visualStyle,
    );
  }

  @override
  String toString() =>
      'RenderStateCursor(viewportHasValue: $viewportHasValue, '
      'viewportX: $viewportX, viewportY: $viewportY, visible: $visible, '
      'visualStyle: $visualStyle)';
}

/// A parsed SGR (Select Graphic Rendition) attribute.
///
/// Switch on [tag] to determine the attribute type, then access the
/// relevant field ([color], [paletteIndex], [underlineStyle]).
/// Attributes without data (e.g. bold, italic) are identified by [tag]
/// alone.
///
/// ```dart
/// for (final attr in parser.parse([1, 38, 2, 255, 0, 0])) {
///   switch (attr.tag) {
///     case .directColorFg:
///       print('fg: ${attr.color}');
///     case .bold:
///       print('bold');
///     default:
///       break;
///   }
/// }
/// ```
@immutable
final class const SgrAttribute({
  /// The attribute type.
  required final SgrAttributeTag tag,

  /// RGB color for direct color attributes ([SgrAttributeTag.directColorFg],
  /// [SgrAttributeTag.directColorBg], [SgrAttributeTag.underlineColor]).
  /// Null for non-color attributes.
  final RgbColor? color,

  /// Palette index for indexed color attributes ([SgrAttributeTag.fg8],
  /// [SgrAttributeTag.bg8], [SgrAttributeTag.fg256],
  /// [SgrAttributeTag.bg256], etc.). Zero for non-indexed attributes.
  final int paletteIndex = 0,

  /// Full SGR parameter list when [tag] is [SgrAttributeTag.unknown].
  /// Empty for recognized attributes.
  final List<int> unknownFull = const [],

  /// Partial parameter list where parsing stopped when [tag] is
  /// [SgrAttributeTag.unknown]. Empty for recognized attributes.
  final List<int> unknownPartial = const [],

  /// Underline style when [tag] is [SgrAttributeTag.underline].
  /// [SgrUnderline.none] for other attributes.
  final SgrUnderline underlineStyle = SgrUnderline.none,
});

/// The colors and text attributes of a terminal cell.
///
/// By default, text uses the terminal's foreground and background colors
/// with no underline or other attributes.
@immutable
final class const Style({
  bool bold = false,
  bool italic = false,
  bool faint = false,
  bool blink = false,
  bool inverse = false,
  bool invisible = false,
  bool strikethrough = false,
  bool overline = false,

  /// Foreground color. [DefaultColor] when no color is explicitly set.
  final CellColor foreground = const DefaultColor(),

  /// Background color. [DefaultColor] when no color is explicitly set.
  final CellColor background = const DefaultColor(),

  /// Underline style: none, single, double, curly, dotted, or dashed.
  final SgrUnderline underline = SgrUnderline.none,

  /// Underline color, or null when using the foreground color.
  final CellColor? underlineColor,
}) {
  // Keep the eight independent attributes in one word per style.
  final int _flags =
      (bold ? 1 : 0) |
      (italic ? 2 : 0) |
      (faint ? 4 : 0) |
      (blink ? 8 : 0) |
      (inverse ? 16 : 0) |
      (invisible ? 32 : 0) |
      (strikethrough ? 64 : 0) |
      (overline ? 128 : 0);

  /// Whether blink (SGR 5/6) is active.
  bool get blink => _flags & 8 != 0;

  /// Whether bold (SGR 1) is active.
  bool get bold => _flags & 1 != 0;

  /// Whether faint/dim (SGR 2) is active.
  bool get faint => _flags & 4 != 0;

  @override
  int get hashCode =>
      Object.hash(_flags, foreground, background, underline, underlineColor);

  /// Whether inverse/reverse video (SGR 7) is active.
  bool get inverse => _flags & 16 != 0;

  /// Whether invisible (SGR 8) is active.
  bool get invisible => _flags & 32 != 0;

  /// Whether italic (SGR 3) is active.
  bool get italic => _flags & 2 != 0;

  /// Whether overline (SGR 53) is active.
  bool get overline => _flags & 128 != 0;

  /// Whether strikethrough (SGR 9) is active.
  bool get strikethrough => _flags & 64 != 0;

  @override
  bool operator ==(Object other) =>
      other is Style &&
      other._flags == _flags &&
      other.foreground == foreground &&
      other.background == background &&
      other.underline == underline &&
      other.underlineColor == underlineColor;
}

/// Resolved terminal colors from the render state.
///
/// Contains the effective foreground, background, cursor color, and the
/// full 256-color palette after applying any OSC overrides.
@immutable
final class const TerminalColors({
  /// Cursor color, or null if no explicit cursor color is set. When null, the
  /// renderer should choose its own cursor color.
  final RgbColor? cursor,

  /// Effective foreground color.
  required final RgbColor foreground,

  /// Effective background color.
  required final RgbColor background,

  /// The active 256-color palette with OSC 4 overrides applied.
  required final List<RgbColor> palette,
});
