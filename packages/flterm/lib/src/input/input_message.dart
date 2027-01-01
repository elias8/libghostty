import 'package:libghostty/libghostty.dart';

/// A keystroke with its physical key and the text produced by the layout.
typedef KeyInput = ({
  KeyAction action,
  String? character,
  bool composing,
  Mods consumedMods,
  Key key,
  Mods mods,
  int unshiftedCodepoint,
});

/// A mouse event in logical pixels relative to the terminal grid.
typedef MouseInput = ({
  MouseAction action,
  bool anyButtonPressed,
  MouseButton? button,
  Mods mods,
  double pixelX,
  double pixelY,
});

/// Signed wheel steps at the pointer position where the gesture started.
///
/// Positive values scroll down or right. [ScrollInput] uses logical pixels.
typedef ScrollInput = ({
  Mods mods,
  double pixelX,
  double pixelY,
  int vertical,
  int horizontal,
  bool reportMouse,
});

/// Terminal modes that determine how the view handles pointer gestures.
typedef TerminalInteractionState = ({
  TerminalScreen activeScreen,
  MouseTrackingMode mouseTracking,
  bool alternateScroll,
});
