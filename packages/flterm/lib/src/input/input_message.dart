import 'package:libghostty/libghostty.dart';
import 'package:meta/meta.dart';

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

/// Normalized mouse input for the terminal protocol.
final class const MouseInput({
  /// The mouse action being reported.
  required final MouseAction action,

  /// Whether any terminal-reportable pointer button remains pressed.
  required final bool anyButtonPressed,

  /// The button associated with [action], or null for unbuttoned motion.
  required final MouseButton? button,

  /// The complete physical and virtual modifier state for this event.
  required final Mods mods,

  /// The logical horizontal offset from the terminal grid origin.
  required final double pixelX,

  /// The logical vertical offset from the terminal grid origin.
  required final double pixelY,
});

/// Quantized terminal scroll input captured for one gesture target.
final class const ScrollInput({
  /// The modifier state captured when the scroll target was selected.
  required final Mods mods,

  /// The target's logical horizontal offset from the terminal grid origin.
  required final double pixelX,

  /// The target's logical vertical offset from the terminal grid origin.
  required final double pixelY,

  /// Signed vertical cell steps. Negative values scroll up.
  required final int vertical,

  /// Signed horizontal cell steps. Negative values scroll left.
  required final int horizontal,

  /// Whether to encode mouse reports instead of alternate-scroll keys.
  required final bool reportMouse,
});

/// Terminal state used to route pointer and scroll input.
@immutable
@internal
final class const TerminalInteractionState({
  required final TerminalScreen activeScreen,
  required final MouseTrackingMode mouseTracking,
  required final bool alternateScroll,
}) {
  @override
  int get hashCode => Object.hash(activeScreen, mouseTracking, alternateScroll);

  @override
  bool operator ==(Object other) {
    return other is TerminalInteractionState &&
        other.activeScreen == activeScreen &&
        other.mouseTracking == mouseTracking &&
        other.alternateScroll == alternateScroll;
  }
}
