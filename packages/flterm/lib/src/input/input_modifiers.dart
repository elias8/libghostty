import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:libghostty/libghostty.dart' show Mods;
import 'package:meta/meta.dart';

import '../foundation/terminal_gesture_settings.dart';

@internal
Mods consumedModifiersFor(
  String? character, {
  required int unshiftedCodepoint,
  required Mods mods,
}) {
  if (character == null || unshiftedCodepoint == 0) return const .none();

  final codepoints = character.runes.iterator;
  if (!codepoints.moveNext()) return const .none();
  final codepoint = codepoints.current;
  if (codepoints.moveNext() || codepoint == unshiftedCodepoint) {
    return const .none();
  }

  var consumedMods = const Mods.none();
  if (mods.hasShift) consumedMods |= const .shift();

  final keyboard = HardwareKeyboard.instance;
  final rightAltPressed = keyboard.isLogicalKeyPressed(.altRight);
  if (mods.hasAlt && rightAltPressed) {
    consumedMods |= const .alt();
    if (keyboard.isControlPressed) consumedMods |= const .ctrl();
  }
  return consumedMods;
}

@internal
Mods readPointerModifiers(Mods virtualMods) {
  var mods = virtualMods;
  final keyboard = HardwareKeyboard.instance;
  if (keyboard.isShiftPressed) mods |= const .shift();
  if (keyboard.isControlPressed) mods |= const .ctrl();
  if (keyboard.isAltPressed) mods |= const .alt();
  if (keyboard.isMetaPressed) mods |= const .superKey();
  return mods;
}

@internal
extension GestureModifierState on GestureModifier {
  bool isPressed(Mods virtualMods) {
    final keyboard = HardwareKeyboard.instance;
    return switch (this) {
      .primary => switch (defaultTargetPlatform) {
        .macOS || .iOS => keyboard.isMetaPressed || virtualMods.hasSuper,
        _ => keyboard.isControlPressed || virtualMods.hasCtrl,
      },
      .alt => keyboard.isAltPressed || virtualMods.hasAlt,
      .meta => keyboard.isMetaPressed || virtualMods.hasSuper,
      .shift => keyboard.isShiftPressed || virtualMods.hasShift,
      .control => keyboard.isControlPressed || virtualMods.hasCtrl,
    };
  }
}
