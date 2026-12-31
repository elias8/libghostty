import 'package:flutter/foundation.dart';
import 'package:libghostty/libghostty.dart' show Mods;

import '../foundation/terminal_gesture_settings.dart';

bool isSelectionModifierPressed(GestureModifier? modifier, Mods mods) =>
    switch (modifier) {
      .primary => switch (defaultTargetPlatform) {
        .macOS || .iOS => mods.hasSuper,
        _ => mods.hasCtrl,
      },
      .alt => mods.hasAlt,
      .meta => mods.hasSuper,
      .shift => mods.hasShift,
      .control => mods.hasCtrl,
      null => false,
    };
