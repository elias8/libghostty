import 'dart:typed_data';
import 'dart:ui';

import 'package:libghostty/libghostty.dart'
    show RenderStateCursor, RgbColor, TerminalColors;

import '../foundation.dart' show CellMetrics, TerminalTheme;
import 'atlas/atlas.dart';

/// Mutable state shared by frame preparation and painters for one surface.
///
/// The terminal surface owns and mutates this object. Frame builders write
/// paint-ready values during synchronization, while painters only read them.
///
/// Contains grid dimensions, device pixel ratio, resolved terminal
/// colors, cursor state, IME preedit state, and faint text opacity.
final class PaintState(var TerminalTheme theme, var CellMetrics metrics) {
  var rows = 0;
  var cols = 0;
  var blinkVisible = true;

  /// Scale between Flutter's logical-pixel canvas and the physical
  /// pixels libghostty uses for size reports and Kitty graphics.
  var devicePixelRatio = 1.0;

  late int terminalForegroundArgb;
  late int terminalBackgroundArgb;
  List<RgbColor>? _terminalPalette;
  final terminalPaletteArgb = Uint32List(256);

  /// Alpha byte (0-255) applied to faint text foregrounds.
  int faintAlpha = (theme.faintOpacity * 255).ceil();

  var viewportOffset = 0;
  var cursor = const RenderStateCursor();
  var cursorWide = false;
  var cursorFocused = true;
  var cursorColorArgb = 0xFFFFFFFF;
  Glyph? cursorGlyph;
  final cursorGlyphPaint = Paint();

  /// Whether preedit text currently replaces cells at the cursor row.
  ///
  /// Cursor painting reads this to avoid drawing the normal terminal cursor
  /// over the active composing range.
  var preeditActive = false;

  this {
    terminalForegroundArgb = theme.foreground.toARGB32();
    terminalBackgroundArgb = theme.background.toARGB32();
    _updateThemePalette();
  }

  bool updateTerminalColors(TerminalColors colors) {
    final foreground = colors.foreground.toArgb32;
    final background = colors.background.toArgb32;
    if (!identical(_terminalPalette, colors.palette)) {
      _terminalPalette = colors.palette;
      for (var i = 0; i < terminalPaletteArgb.length; i++) {
        terminalPaletteArgb[i] = colors.palette[i].toArgb32;
      }
    } else if (terminalForegroundArgb == foreground &&
        terminalBackgroundArgb == background) {
      return false;
    }
    terminalForegroundArgb = foreground;
    terminalBackgroundArgb = background;
    return true;
  }

  void updateTheme(TerminalTheme newTheme) {
    theme = newTheme;
    faintAlpha = (newTheme.faintOpacity * 255).ceil();
    _updateThemePalette();
  }

  void _updateThemePalette() {
    _terminalPalette = null;
    final palette = theme.palette;
    for (var i = 0; i < terminalPaletteArgb.length; i++) {
      terminalPaletteArgb[i] = palette[i].toARGB32();
    }
  }
}
