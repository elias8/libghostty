import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:libghostty/libghostty.dart';

import 'color_palette.dart';
import 'dynamic_color.dart';

/// Default dark ANSI palette using the Tomorrow Night color scheme.
const _darkAnsiColors = [
  Color(0xFF1D1F21), // 0: black
  Color(0xFFCC6666), // 1: red
  Color(0xFFB5BD68), // 2: green
  Color(0xFFF0C674), // 3: yellow
  Color(0xFF81A2BE), // 4: blue
  Color(0xFFB294BB), // 5: magenta
  Color(0xFF8ABEB7), // 6: cyan
  Color(0xFFC5C8C6), // 7: white
  Color(0xFF666666), // 8: bright black
  Color(0xFFD54E53), // 9: bright red
  Color(0xFFB9CA4A), // 10: bright green
  Color(0xFFE7C547), // 11: bright yellow
  Color(0xFF7AA6DA), // 12: bright blue
  Color(0xFFC397D8), // 13: bright magenta
  Color(0xFF70C0B1), // 14: bright cyan
  Color(0xFFEAEAEA), // 15: bright white
];

const _defaultFontFamilyFallback = [
  'Symbols Nerd Font',
  'Symbols Nerd Font Mono',
  'JetBrains Mono',
  'Menlo',
  'Consolas',
  'Ubuntu Mono',
  'DejaVu Sans Mono',
  'Courier New',
  'Apple Color Emoji',
  'Noto Color Emoji',
  'Noto Emoji',
  'Segoe UI Emoji',
];

const _lightAnsiColors = [
  Color(0xFF383A42), // 0: black
  Color(0xFFE45649), // 1: red
  Color(0xFF50A14F), // 2: green
  Color(0xFFC18401), // 3: yellow
  Color(0xFF0184BC), // 4: blue
  Color(0xFFA626A4), // 5: magenta
  Color(0xFF0997B3), // 6: cyan
  Color(0xFFA0A1A7), // 7: white
  Color(0xFF4F525E), // 8: bright black
  Color(0xFFE06C75), // 9: bright red
  Color(0xFF98C379), // 10: bright green
  Color(0xFFE5C07B), // 11: bright yellow
  Color(0xFF61AFEF), // 12: bright blue
  Color(0xFFC678DD), // 13: bright magenta
  Color(0xFF56B6C2), // 14: bright cyan
  Color(0xFFFFFFFF), // 15: bright white
];

/// The visual style of the terminal cursor.
///
/// ```dart
/// const cursor = CursorTheme(shape: CursorStyle.bar);
/// ```
@immutable
final class const CursorTheme({
  /// Shape to use when the terminal reports a block cursor.
  ///
  /// Other shapes requested by the running program take precedence.
  final CursorStyle shape = CursorStyle.block,

  /// Fill color when the terminal has no explicit cursor color.
  ///
  /// Defaults to the terminal foreground.
  final DynamicColor? color,

  /// Character color under a block cursor. When null, defaults to the
  /// terminal background. See [DynamicColor] for per-cell variants.
  final DynamicColor? textColor,

  /// Time between changes in cursor visibility while blinking is enabled.
  ///
  /// A zero or negative interval keeps the cursor steady. The view also
  /// respects the platform's reduced motion setting.
  final Duration blinkInterval = const Duration(milliseconds: 600),

  /// Cursor opacity from 0.0 (invisible) to 1.0 (fully opaque).
  final double opacity = 1.0,
}) {
  @override
  int get hashCode =>
      Object.hash(shape, color, textColor, blinkInterval, opacity);

  @override
  bool operator ==(Object other) =>
      other is CursorTheme &&
      other.shape == shape &&
      other.color == color &&
      other.textColor == textColor &&
      other.blinkInterval == blinkInterval &&
      other.opacity == opacity;

  @override
  String toString() =>
      'CursorTheme(shape: $shape, color: $color, textColor: $textColor, '
      'blinkInterval: $blinkInterval, opacity: $opacity)';

  /// Linearly interpolates between two cursor themes.
  ///
  /// [shape], [color], and [textColor] switch at `t >= 0.5`.
  static CursorTheme? lerp(CursorTheme? a, CursorTheme? b, double t) {
    if (identical(a, b)) return a;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return CursorTheme(
      shape: t < 0.5 ? a.shape : b.shape,
      color: t < 0.5 ? a.color : b.color,
      textColor: t < 0.5 ? a.textColor : b.textColor,
      blinkInterval: Duration(
        microseconds: lerpDouble(
          a.blinkInterval.inMicroseconds.toDouble(),
          b.blinkInterval.inMicroseconds.toDouble(),
          t,
        )!.round(),
      ),
      opacity: lerpDouble(a.opacity, b.opacity, t)!,
    );
  }
}

/// Visual properties for hyperlinks in a single interaction state.
///
/// ```dart
/// const style = HyperlinkStyle(underline: SgrUnderline.single);
/// ```
@immutable
final class const HyperlinkStyle({
  /// Underline decoration for hyperlinked cells.
  ///
  /// Only applied when the cell has no explicit underline of its own.
  final SgrUnderline underline = .none,

  /// Explicit underline color. When null, the text foreground color is used.
  final Color? underlineColor,

  /// Override text color for hyperlinked cells. When null, the cell's
  /// resolved foreground color is used.
  final Color? textColor,
}) {
  @override
  int get hashCode => Object.hash(underline, underlineColor, textColor);

  @override
  bool operator ==(Object other) =>
      other is HyperlinkStyle &&
      other.underline == underline &&
      other.underlineColor == underlineColor &&
      other.textColor == textColor;

  @override
  String toString() =>
      'HyperlinkStyle(underline: $underline, '
      'underlineColor: $underlineColor, textColor: $textColor)';

  /// Interpolates the colors and switches the underline style halfway through.
  static HyperlinkStyle? lerp(HyperlinkStyle? a, HyperlinkStyle? b, double t) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return HyperlinkStyle(
      underline: t < 0.5 ? a.underline : b.underline,
      underlineColor: Color.lerp(a.underlineColor, b.underlineColor, t),
      textColor: Color.lerp(a.textColor, b.textColor, t),
    );
  }
}

/// Hyperlink appearance for idle and highlighted states.
///
/// ```dart
/// const theme = HyperlinkTheme(
///   highlighted: HyperlinkStyle(underline: SgrUnderline.single),
/// );
/// ```
@immutable
final class const HyperlinkTheme({
  /// Appearance when the hyperlink is not highlighted.
  ///
  /// Non-empty idle styling keeps visible links styled outside hover. This can
  /// be expensive for high-throughput terminals because visible text must be
  /// scanned after content changes. Leave this as `HyperlinkStyle()` for best
  /// throughput.
  final HyperlinkStyle idle = const HyperlinkStyle(),

  /// Appearance when the hyperlink is highlighted.
  final HyperlinkStyle highlighted = const HyperlinkStyle(underline: .single),
}) {
  @override
  int get hashCode => Object.hash(idle, highlighted);

  @override
  bool operator ==(Object other) =>
      other is HyperlinkTheme &&
      other.idle == idle &&
      other.highlighted == highlighted;

  @override
  String toString() => 'HyperlinkTheme(idle: $idle, highlighted: $highlighted)';

  /// Interpolates the idle and highlighted styles independently.
  static HyperlinkTheme? lerp(HyperlinkTheme? a, HyperlinkTheme? b, double t) {
    if (identical(a, b)) return a;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return HyperlinkTheme(
      idle: HyperlinkStyle.lerp(a.idle, b.idle, t)!,
      highlighted: HyperlinkStyle.lerp(a.highlighted, b.highlighted, t)!,
    );
  }
}

/// Search highlight colors for ordinary and selected matches.
///
/// Both styles use [SelectionTheme] so foreground and background colors can
/// be fixed or resolved against each matched cell. A null color preserves the
/// matched cell's corresponding color. The selected style paints above
/// terminal selection. Ordinary matches paint below it.
///
/// ```dart
/// final theme = TerminalTheme.dark().copyWith(
///   search: const SearchTheme(
///     match: SelectionTheme(background: DynamicColor.fixed(Colors.amber)),
///     selectedMatch: SelectionTheme(
///       background: DynamicColor.fixed(Colors.orange),
///     ),
///   ),
/// );
/// ```
@immutable
final class const SearchTheme({
  /// Appearance of every visible search match except the selected match.
  final SelectionTheme match = const SelectionTheme(
    background: DynamicColor.fixed(Color(0x99F0C674)),
    foreground: DynamicColor.fixed(Color(0xFF1D1F21)),
  ),

  /// Appearance of the match selected by search navigation.
  final SelectionTheme selectedMatch = const SelectionTheme(
    background: DynamicColor.fixed(Color(0xFFF09A54)),
    foreground: DynamicColor.fixed(Color(0xFF1D1F21)),
  ),
}) {
  @override
  int get hashCode => Object.hash(match, selectedMatch);

  @override
  bool operator ==(Object other) =>
      other is SearchTheme &&
      other.match == match &&
      other.selectedMatch == selectedMatch;

  @override
  String toString() =>
      'SearchTheme(match: $match, selectedMatch: $selectedMatch)';

  /// Linearly interpolates between two search themes.
  ///
  /// Dynamic colors snap at `t >= 0.5` through [SelectionTheme.lerp].
  static SearchTheme? lerp(SearchTheme? a, SearchTheme? b, double t) {
    if (identical(a, b)) return a;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return SearchTheme(
      match: SelectionTheme.lerp(a.match, b.match, t)!,
      selectedMatch: SelectionTheme.lerp(a.selectedMatch, b.selectedMatch, t)!,
    );
  }
}

/// Selection highlight colors. See [DynamicColor] for per-cell variants.
@immutable
final class const SelectionTheme({
  /// Selection highlight fill. When null, uses the terminal foreground.
  final DynamicColor? background,

  /// Color of selected text. When null, selected text keeps its original
  /// foreground.
  final DynamicColor? foreground,
}) {
  @override
  int get hashCode => Object.hash(background, foreground);

  @override
  bool operator ==(Object other) =>
      other is SelectionTheme &&
      other.background == background &&
      other.foreground == foreground;

  @override
  String toString() =>
      'SelectionTheme(background: $background, foreground: $foreground)';

  /// Linearly interpolates between two selection themes.
  ///
  /// [background] and [foreground] snap at `t >= 0.5` since DynamicColor
  /// variants don't interpolate meaningfully.
  static SelectionTheme? lerp(SelectionTheme? a, SelectionTheme? b, double t) {
    if (identical(a, b)) return a;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return SelectionTheme(
      background: t < 0.5 ? a.background : b.background,
      foreground: t < 0.5 ? a.foreground : b.foreground,
    );
  }
}

/// The appearance of one terminal view.
///
/// Use [TerminalTheme.dark] or [TerminalTheme.light] as a starting point.
/// Change the font, cursor, or highlights with [copyWith].
///
/// ```dart
/// final theme = TerminalTheme.dark().copyWith(
///   fontSize: 16,
///   cursor: const CursorTheme(blinkInterval: Duration.zero),
/// );
/// ```
///
/// The theme supplies the view background and fallback colors. The grid
/// uses the terminal's active colors, including changes made by the running
/// program. To change the default colors, call
/// [ColorPalette.applyTo] on the terminal.
@immutable
// ignore: prefer_const_constructors_in_immutables
final class TerminalTheme({
  /// Background, foreground, and the 256-color palette as a single bundle.
  /// See [ColorPalette] for how indices 16–255 are produced.
  required final ColorPalette palette,

  /// Cursor appearance settings.
  final CursorTheme cursor = const CursorTheme(),

  /// Hyperlink appearance for idle and highlighted states.
  final HyperlinkTheme hyperlink = const HyperlinkTheme(),

  /// Font size in logical pixels. Must be positive.
  final double fontSize = 14.0,

  /// Base font weight for regular (non-bold) terminal text.
  final FontWeight fontWeight = FontWeight.normal,

  /// Font family name for rendering terminal text.
  final String fontFamily = 'JetBrains Mono',

  List<String> fontFamilyFallback = _defaultFontFamilyFallback,

  /// Selection highlight colors.
  final SelectionTheme selection = const SelectionTheme(),

  /// Search match and selected-match highlight colors.
  final SearchTheme search = const SearchTheme(),

  /// When true, bold text uses bright palette colors (indices 8-15).
  final bool boldIsBright = false,

  /// Overrides the foreground color of bold text, including [boldIsBright].
  final Color? boldColor,

  /// Opacity multiplier for faint (dim) text, from 0.0 to 1.0.
  final double faintOpacity = 0.5,

  /// Opacity multiplier for the default terminal background, from 0.0
  /// (fully transparent) to 1.0 (fully opaque).
  ///
  /// Set [applyOpacityToCellBackgrounds] to include cells with an explicit
  /// background color. Inverse cells and the selection highlight always stay
  /// opaque. Requires a host surface that allows transparency (a
  /// translucent Flutter window, or placement over other widgets) for
  /// the effect to be visible.
  final double backgroundOpacity = 1.0,

  /// Whether [backgroundOpacity] also applies to cells with an explicit
  /// (non-default) background color.
  ///
  /// Defaults to false so that programs such as Neovim and tmux can draw
  /// opaque panels over a translucent terminal background.
  final bool applyOpacityToCellBackgrounds = false,
}) {
  this
    : assert(fontSize > 0, 'fontSize must be positive'),
      assert(
        backgroundOpacity >= 0.0 && backgroundOpacity <= 1.0,
        'backgroundOpacity must be >= 0.0 && <= 1.0',
      );

  /// Fallback font families tried when a glyph is missing from [fontFamily].
  ///
  /// Defaults to common monospace fonts followed by platform emoji fonts. Emoji
  /// fonts are kept last so text-like glyphs, including digits and symbols,
  /// stay grid-aligned when a monospace fallback can render them.
  /// The theme stores an unmodifiable copy. Pass a new list to [copyWith]
  /// to change fallback families.
  final List<String> fontFamilyFallback = List.unmodifiable(fontFamilyFallback);

  static final _darkPalette = ColorPalette(
    ansiColors: _darkAnsiColors,
    background: const Color(0xFF1D1F21),
    foreground: const Color(0xFFC5C8C6),
  );

  static final _lightPalette = ColorPalette(
    ansiColors: _lightAnsiColors,
    background: const Color(0xFFFAFAFA),
    foreground: const Color(0xFF383A42),
  );

  /// A dark-background terminal theme using the Tomorrow Night color scheme.
  factory dark() => TerminalTheme(palette: _darkPalette.copyWith());

  /// A light-background terminal theme using the Atom One Light color scheme.
  factory light() => TerminalTheme(palette: _lightPalette.copyWith());

  /// Default background color when a cell uses [DefaultColor].
  ///
  /// Shorthand for `palette.background`.
  Color get background => palette.background;

  /// Default foreground color when a cell uses [DefaultColor].
  ///
  /// Shorthand for `palette.foreground`.
  Color get foreground => palette.foreground;

  @override
  int get hashCode => Object.hash(
    palette,
    cursor,
    hyperlink,
    fontSize,
    fontWeight,
    fontFamily,
    Object.hashAll(fontFamilyFallback),
    selection,
    search,
    boldIsBright,
    boldColor,
    faintOpacity,
    backgroundOpacity,
    applyOpacityToCellBackgrounds,
  );

  @override
  bool operator ==(Object other) =>
      other is TerminalTheme &&
      other.palette == palette &&
      other.cursor == cursor &&
      other.hyperlink == hyperlink &&
      other.fontSize == fontSize &&
      other.fontWeight == fontWeight &&
      other.fontFamily == fontFamily &&
      listEquals(other.fontFamilyFallback, fontFamilyFallback) &&
      other.selection == selection &&
      other.search == search &&
      other.boldIsBright == boldIsBright &&
      other.boldColor == boldColor &&
      other.faintOpacity == faintOpacity &&
      other.backgroundOpacity == backgroundOpacity &&
      other.applyOpacityToCellBackgrounds == applyOpacityToCellBackgrounds;

  /// Returns a copy of this theme with the given fields replaced.
  ///
  /// To change colors, build a new [palette] (often via
  /// `palette.copyWith(...)`) and pass it here.
  TerminalTheme copyWith({
    ColorPalette? palette,
    CursorTheme? cursor,
    HyperlinkTheme? hyperlink,
    double? fontSize,
    FontWeight? fontWeight,
    String? fontFamily,
    List<String>? fontFamilyFallback,
    SelectionTheme? selection,
    SearchTheme? search,
    bool? boldIsBright,
    Color? boldColor,
    double? faintOpacity,
    double? backgroundOpacity,
    bool? applyOpacityToCellBackgrounds,
  }) => TerminalTheme(
    palette: palette ?? this.palette,
    cursor: cursor ?? this.cursor,
    hyperlink: hyperlink ?? this.hyperlink,
    fontSize: fontSize ?? this.fontSize,
    fontWeight: fontWeight ?? this.fontWeight,
    fontFamily: fontFamily ?? this.fontFamily,
    fontFamilyFallback: fontFamilyFallback ?? this.fontFamilyFallback,
    selection: selection ?? this.selection,
    search: search ?? this.search,
    boldIsBright: boldIsBright ?? this.boldIsBright,
    boldColor: boldColor ?? this.boldColor,
    faintOpacity: faintOpacity ?? this.faintOpacity,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
    applyOpacityToCellBackgrounds:
        applyOpacityToCellBackgrounds ?? this.applyOpacityToCellBackgrounds,
  );

  @override
  String toString() =>
      'TerminalTheme(foreground: $foreground, '
      'background: $background, fontFamily: $fontFamily, fontSize: $fontSize)';

  /// Linearly interpolates between two terminal themes.
  ///
  /// Non-interpolable fields ([fontFamily]) snap at `t >= 0.5`.
  static TerminalTheme? lerp(TerminalTheme? a, TerminalTheme? b, double t) {
    if (identical(a, b) || t == 0) return a;
    if (t == 1) return b;
    if (a == null || b == null) return t < 0.5 ? a : b;
    return TerminalTheme(
      palette: ColorPalette.lerp(a.palette, b.palette, t)!,
      cursor: CursorTheme.lerp(a.cursor, b.cursor, t)!,
      hyperlink: HyperlinkTheme.lerp(a.hyperlink, b.hyperlink, t)!,
      fontSize: lerpDouble(a.fontSize, b.fontSize, t)!,
      fontWeight: FontWeight.lerp(a.fontWeight, b.fontWeight, t)!,
      fontFamily: t < 0.5 ? a.fontFamily : b.fontFamily,
      fontFamilyFallback: t < 0.5 ? a.fontFamilyFallback : b.fontFamilyFallback,
      selection: SelectionTheme.lerp(a.selection, b.selection, t)!,
      search: SearchTheme.lerp(a.search, b.search, t)!,
      boldIsBright: t < 0.5 ? a.boldIsBright : b.boldIsBright,
      boldColor: Color.lerp(a.boldColor, b.boldColor, t),
      faintOpacity: lerpDouble(a.faintOpacity, b.faintOpacity, t)!,
      backgroundOpacity: lerpDouble(
        a.backgroundOpacity,
        b.backgroundOpacity,
        t,
      )!,
      applyOpacityToCellBackgrounds: t < 0.5
          ? a.applyOpacityToCellBackgrounds
          : b.applyOpacityToCellBackgrounds,
    );
  }
}
