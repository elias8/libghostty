import '../generated/libghostty_enums.g.dart';
import '../types/color.dart';
import '../types/render.dart';

final _palette = List.generate(256, PaletteColor.new, growable: false);

/// Decodes three little-endian color words and the native flag value.
/// No references to Ghostty storage survive this call.
Style readStyleWords(
  int foreground,
  int background,
  int underlineColor,
  int flags,
) => Style(
  foreground: _color(foreground) ?? const DefaultColor(),
  background: _color(background) ?? const DefaultColor(),
  underlineColor: _color(underlineColor),
  bold: flags & (1 << 0) != 0,
  italic: flags & (1 << 1) != 0,
  faint: flags & (1 << 2) != 0,
  blink: flags & (1 << 3) != 0,
  inverse: flags & (1 << 4) != 0,
  invisible: flags & (1 << 5) != 0,
  strikethrough: flags & (1 << 6) != 0,
  overline: flags & (1 << 7) != 0,
  underline: .fromValue((flags >> 8) & 7),
);

// In vt/style.h each four-byte GhosttyStyleColor starts with a tag.
// The remaining bytes hold a palette index or the RGB channels.
CellColor? _color(int word) => switch (StyleColorTag.fromValue(word & 0xff)) {
  .none => null,
  .palette => _palette[(word >>> 8) & 0xff],
  .rgb => RgbColor((word >>> 8) & 0xff, (word >>> 16) & 0xff, word >>> 24),
};

/// A copy of the three colors and flags for one style in a row.
///
/// Keep the packed values so copying a style into a buffer can skip
/// constructing a [Style].
final class CellStyleWords() {
  var foreground = 0;
  var background = 0;
  var underlineColor = 0;
  var flags = 0;
  Style? _decoded;

  Style get value => _decoded ??= readStyleWords(
    foreground,
    background,
    underlineColor,
    flags,
  );

  void set(int foreground, int background, int underlineColor, int flags) {
    this.foreground = foreground;
    this.background = background;
    this.underlineColor = underlineColor;
    this.flags = flags;
    _decoded = null;
  }
}
