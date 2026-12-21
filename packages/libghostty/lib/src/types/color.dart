import 'package:meta/meta.dart';

/// A terminal cell color: [DefaultColor], [RgbColor], or [PaletteColor].
///
/// ```dart
/// switch (cell.foreground) {
///   case DefaultColor():
///     print('default');
///   case RgbColor(:final r, :final g, :final b):
///     print('rgb($r, $g, $b)');
///   case PaletteColor(:final index):
///     print('palette($index)');
/// }
/// ```
@immutable
sealed class const CellColor();

/// An RGB color with 8-bit components (0-255).
///
/// Used both as a cell color in rendered output and as the type for terminal
/// color configuration (foreground, background, cursor, palette).
///
/// ```dart
/// const red = RgbColor(255, 0, 0);
/// terminal.foreground = red;
/// ```
final class const RgbColor(
  /// The red component in the inclusive range 0-255.
  final int r,

  /// The green component in the inclusive range 0-255.
  final int g,

  /// The blue component in the inclusive range 0-255.
  final int b,
) extends CellColor {
  @override
  int get hashCode => Object.hash(RgbColor, r, g, b);

  /// Converts to a 32-bit ARGB int with full opacity.
  int get toArgb32 => 0xFF000000 | (r << 16) | (g << 8) | b;

  @override
  bool operator ==(Object other) =>
      other is RgbColor && other.r == r && other.g == g && other.b == b;

  @override
  String toString() => 'RgbColor($r, $g, $b)';
}

/// The terminal's default foreground or background color.
///
/// Indicates no explicit color was set by an SGR sequence, so the terminal
/// should use its configured default.
final class const DefaultColor() extends CellColor {
  @override
  int get hashCode => (DefaultColor).hashCode;

  @override
  bool operator ==(Object other) => other is DefaultColor;

  @override
  String toString() => 'DefaultColor()';
}

/// A color referenced by palette index (0-255).
///
/// Resolve against the terminal's active palette to obtain RGB values.
final class const PaletteColor(
  /// The palette entry in the inclusive range 0-255.
  final int index,
) extends CellColor {
  @override
  int get hashCode => Object.hash(PaletteColor, index);

  @override
  bool operator ==(Object other) =>
      other is PaletteColor && other.index == index;

  @override
  String toString() => 'PaletteColor($index)';
}

/// An X11 color name recognized by libghostty's color parser.
@immutable
final class const X11ColorName({
  /// Canonical color name.
  required final String name,

  /// RGB value associated with [name].
  required final RgbColor color,
}) {
  @override
  int get hashCode => Object.hash(name, color);

  @override
  bool operator ==(Object other) =>
      other is X11ColorName && other.name == name && other.color == color;
}

/// Standard ANSI terminal color palette indices (0-15).
///
/// Provides named constants for the 8 standard and 8 bright colors
/// defined by the terminal color palette.
extension type const NamedColor._(int index) implements int {
  const new black() : index = 0;

  const new red() : index = 1;

  const new green() : index = 2;

  const new yellow() : index = 3;

  const new blue() : index = 4;

  const new magenta() : index = 5;

  const new cyan() : index = 6;

  const new white() : index = 7;

  const new brightBlack() : index = 8;

  const new brightRed() : index = 9;

  const new brightGreen() : index = 10;

  const new brightYellow() : index = 11;

  const new brightBlue() : index = 12;

  const new brightMagenta() : index = 13;

  const new brightCyan() : index = 14;

  const new brightWhite() : index = 15;
}
