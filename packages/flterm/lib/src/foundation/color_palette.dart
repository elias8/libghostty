import 'dart:collection';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:libghostty/libghostty.dart'
    show RgbColor, Terminal, defaultColorPalette, generateColorPalette;
import 'package:meta/meta.dart';

List<RgbColor> _basePalette(List<Color> ansiColors) {
  if (ansiColors.length != 16) {
    throw ArgumentError.value(
      ansiColors.length,
      'ansiColors',
      'must contain exactly 16 colors',
    );
  }
  final palette = defaultColorPalette();
  for (var i = 0; i < ansiColors.length; i++) {
    palette[i] = _toRgbColor(ansiColors[i]);
  }
  return palette;
}

Color _toColor(RgbColor color) => Color(color.toArgb32);

RgbColor _toRgbColor(Color color) {
  final rgb = color.withValues(colorSpace: ColorSpace.sRGB);
  return RgbColor(
    (rgb.r * 255.0).round().clamp(0, 255),
    (rgb.g * 255.0).round().clamp(0, 255),
    (rgb.b * 255.0).round().clamp(0, 255),
  );
}

/// The default background, foreground, and 256-color palette for a terminal.
///
/// The first 16 entries are the ANSI colors. By default the remaining
/// entries use the xterm color cube and grayscale ramp. Use
/// [ColorPalette.generated] to derive them from your theme instead.
///
/// ```dart
/// final palette = TerminalTheme.dark().palette.copyWith(
///   background: const Color(0xFF101010),
/// );
/// final red = palette[1];
/// ```
@immutable
final class const ColorPalette._({
  required final List<Color> _colors,

  /// Default canvas color used by cells with no explicit background.
  required final Color background,

  /// Default text color used by cells with no explicit foreground.
  required final Color foreground,
  required final bool _generated,
  required final bool _harmonious,
}) {
  /// Builds a palette with the xterm cube for indices 16–255.
  ///
  /// [ansiColors] must contain exactly 16 entries.
  factory({
    required List<Color> ansiColors,
    required Color background,
    required Color foreground,
  }) {
    return ColorPalette._(
      background: background,
      foreground: foreground,
      colors: List<Color>.unmodifiable(_basePalette(ansiColors).map(_toColor)),
      generated: false,
      harmonious: false,
    );
  }

  /// Builds a palette whose indices 16–255 are generated from [ansiColors],
  /// [background], and [foreground] using libghostty's terminal palette rules.
  ///
  /// Indices 0–15 are always preserved from [ansiColors]. For light themes,
  /// [harmonious] controls whether generated entries keep the theme's
  /// light-to-dark order. When false, the color cube and grayscale ramp
  /// run from dark to light.
  ///
  /// [ansiColors] must contain exactly 16 entries.
  factory generated({
    required List<Color> ansiColors,
    required Color background,
    required Color foreground,
    bool harmonious = false,
  }) {
    return ColorPalette._(
      background: background,
      foreground: foreground,
      colors: List<Color>.unmodifiable(
        generateColorPalette(
          base: _basePalette(ansiColors),
          background: _toRgbColor(background),
          foreground: _toRgbColor(foreground),
          harmonious: harmonious,
        ).map(_toColor),
      ),
      generated: true,
      harmonious: harmonious,
    );
  }

  this
    : assert(_colors.length == 256, 'palette must contain exactly 256 colors');

  /// The 16 ANSI base colors (indices 0–15) supplied at construction.
  List<Color> get ansiColors => UnmodifiableListView(_colors.take(16));

  @override
  int get hashCode =>
      Object.hash(background, foreground, Object.hashAll(_colors));

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ColorPalette &&
          background == other.background &&
          foreground == other.foreground &&
          listEquals(_colors, other._colors);

  /// Returns the [Color] at the given palette [index] (0–255).
  Color operator [](int index) => _colors[index];

  /// Sets the default foreground, background, and 256 colors of [terminal].
  ///
  /// Converts Flutter colors to opaque sRGB. Active program overrides and
  /// the cursor color stay intact.
  /// Call this when creating the terminal or changing its color scheme.
  ///
  /// ```dart
  /// theme.palette.applyTo(terminal);
  /// ```
  void applyTo(Terminal terminal) {
    terminal
      ..foreground = _toRgbColor(foreground)
      ..background = _toRgbColor(background)
      ..palette = _colors.map(_toRgbColor).toList(growable: false);
  }

  /// Returns a copy of this palette with the given fields replaced.
  ///
  /// A [ColorPalette.generated] copy keeps the same `harmonious` setting.
  /// A standard palette keeps the xterm color cube.
  ColorPalette copyWith({
    List<Color>? ansiColors,
    Color? background,
    Color? foreground,
  }) {
    if (ansiColors == null && background == null && foreground == null) {
      return ColorPalette._(
        background: this.background,
        foreground: this.foreground,
        colors: _colors,
        generated: _generated,
        harmonious: _harmonious,
      );
    }
    final newAnsi = ansiColors ?? this.ansiColors;
    final newBg = background ?? this.background;
    final newFg = foreground ?? this.foreground;
    if (_generated) {
      return ColorPalette.generated(
        ansiColors: newAnsi,
        background: newBg,
        foreground: newFg,
        harmonious: _harmonious,
      );
    }
    return ColorPalette(
      ansiColors: newAnsi,
      background: newBg,
      foreground: newFg,
    );
  }

  /// Linearly interpolates between two palettes.
  ///
  /// [background], [foreground], and each of the 256 entries are interpolated
  /// independently with [Color.lerp]. Changing an intermediate palette with
  /// [copyWith] uses the xterm cube even if the inputs were generated.
  static ColorPalette? lerp(ColorPalette? begin, ColorPalette? end, double t) {
    if (identical(begin, end) || t == 0) return begin;
    if (t == 1) return end;
    if (begin == null || end == null) return t < 0.5 ? begin : end;
    return ColorPalette._(
      background: Color.lerp(begin.background, end.background, t)!,
      foreground: Color.lerp(begin.foreground, end.foreground, t)!,
      colors: List<Color>.unmodifiable(
        List<Color>.generate(256, (i) => Color.lerp(begin[i], end[i], t)!),
      ),
      generated: false,
      harmonious: false,
    );
  }
}
