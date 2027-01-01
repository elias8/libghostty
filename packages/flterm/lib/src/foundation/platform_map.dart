import 'package:flutter/services.dart' show PhysicalKeyboardKey;
import 'package:libghostty/libghostty.dart' show Key;

// USB HID splits the function keys at F13 and places zero after nine.

final Map<PhysicalKeyboardKey, Key> _keyMap = {
  PhysicalKeyboardKey.backquote: Key.backquote,
  PhysicalKeyboardKey.backslash: Key.backslash,
  PhysicalKeyboardKey.bracketLeft: Key.bracketLeft,
  PhysicalKeyboardKey.bracketRight: Key.bracketRight,
  PhysicalKeyboardKey.comma: Key.comma,
  PhysicalKeyboardKey.equal: Key.equal,
  PhysicalKeyboardKey.minus: Key.minus,
  PhysicalKeyboardKey.period: Key.period,
  PhysicalKeyboardKey.quote: Key.quote,
  PhysicalKeyboardKey.semicolon: Key.semicolon,
  PhysicalKeyboardKey.slash: Key.slash,
  PhysicalKeyboardKey.intlBackslash: Key.intlBackslash,
  PhysicalKeyboardKey.intlRo: Key.intlRo,
  PhysicalKeyboardKey.intlYen: Key.intlYen,

  PhysicalKeyboardKey.digit0: Key.digit0,
  for (var i = 0; i < 9; i++)
    PhysicalKeyboardKey(PhysicalKeyboardKey.digit1.usbHidUsage + i):
        Key.values[Key.digit1.index + i],

  for (var i = 0; i < 26; i++)
    PhysicalKeyboardKey(PhysicalKeyboardKey.keyA.usbHidUsage + i):
        Key.values[Key.a.index + i],

  PhysicalKeyboardKey.altLeft: Key.altLeft,
  PhysicalKeyboardKey.altRight: Key.altRight,
  PhysicalKeyboardKey.controlLeft: Key.controlLeft,
  PhysicalKeyboardKey.controlRight: Key.controlRight,
  PhysicalKeyboardKey.metaLeft: Key.metaLeft,
  PhysicalKeyboardKey.metaRight: Key.metaRight,
  PhysicalKeyboardKey.shiftLeft: Key.shiftLeft,
  PhysicalKeyboardKey.shiftRight: Key.shiftRight,
  PhysicalKeyboardKey.capsLock: Key.capsLock,
  PhysicalKeyboardKey.numLock: Key.numLock,

  PhysicalKeyboardKey.backspace: Key.backspace,
  PhysicalKeyboardKey.enter: Key.enter,
  PhysicalKeyboardKey.space: Key.space,
  PhysicalKeyboardKey.tab: Key.tab,

  PhysicalKeyboardKey.arrowDown: Key.arrowDown,
  PhysicalKeyboardKey.arrowLeft: Key.arrowLeft,
  PhysicalKeyboardKey.arrowRight: Key.arrowRight,
  PhysicalKeyboardKey.arrowUp: Key.arrowUp,
  PhysicalKeyboardKey.delete: Key.delete,
  PhysicalKeyboardKey.end: Key.end,
  PhysicalKeyboardKey.home: Key.home,
  PhysicalKeyboardKey.insert: Key.insert,
  PhysicalKeyboardKey.pageDown: Key.pageDown,
  PhysicalKeyboardKey.pageUp: Key.pageUp,

  PhysicalKeyboardKey.escape: Key.escape,
  for (var i = 0; i < 12; i++)
    PhysicalKeyboardKey(PhysicalKeyboardKey.f1.usbHidUsage + i):
        Key.values[Key.f1.index + i],
  for (var i = 0; i < 12; i++)
    PhysicalKeyboardKey(PhysicalKeyboardKey.f13.usbHidUsage + i):
        Key.values[Key.f13.index + i],

  PhysicalKeyboardKey.numpad0: Key.numpad0,
  for (var i = 0; i < 9; i++)
    PhysicalKeyboardKey(PhysicalKeyboardKey.numpad1.usbHidUsage + i):
        Key.values[Key.numpad1.index + i],
  PhysicalKeyboardKey.numpadAdd: Key.numpadAdd,
  PhysicalKeyboardKey.numpadDecimal: Key.numpadDecimal,
  PhysicalKeyboardKey.numpadDivide: Key.numpadDivide,
  PhysicalKeyboardKey.numpadEnter: Key.numpadEnter,
  PhysicalKeyboardKey.numpadEqual: Key.numpadEqual,
  PhysicalKeyboardKey.numpadMultiply: Key.numpadMultiply,
  PhysicalKeyboardKey.numpadSubtract: Key.numpadSubtract,
  PhysicalKeyboardKey.numpadComma: Key.numpadComma,
  PhysicalKeyboardKey.numpadParenLeft: Key.numpadParenLeft,
  PhysicalKeyboardKey.numpadParenRight: Key.numpadParenRight,

  PhysicalKeyboardKey.contextMenu: Key.contextMenu,
  PhysicalKeyboardKey.printScreen: Key.printScreen,
  PhysicalKeyboardKey.scrollLock: Key.scrollLock,
  PhysicalKeyboardKey.pause: Key.pause,
  PhysicalKeyboardKey.fn: Key.fn,

  PhysicalKeyboardKey.convert: Key.convert,
  PhysicalKeyboardKey.nonConvert: Key.nonConvert,
  PhysicalKeyboardKey.kanaMode: Key.kanaMode,

  PhysicalKeyboardKey.audioVolumeDown: Key.audioVolumeDown,
  PhysicalKeyboardKey.audioVolumeMute: Key.audioVolumeMute,
  PhysicalKeyboardKey.audioVolumeUp: Key.audioVolumeUp,
};

/// Maps a Flutter [PhysicalKeyboardKey] to the corresponding libghostty [Key].
///
/// Covers the full US keyboard layout including function keys (F1-F24),
/// numpad, navigation keys, modifier keys, and international keys.
/// Returns [Key.unidentified] for unmapped physical keys.
Key keyFromPhysical(PhysicalKeyboardKey physical) {
  return _keyMap[physical] ?? .unidentified;
}

final Map<Key, int> _keyToCodepoint = {
  Key.backquote: 0x60,
  Key.backslash: 0x5c,
  Key.bracketLeft: 0x5b,
  Key.bracketRight: 0x5d,
  Key.comma: 0x2c,
  for (var i = 0; i < 26; i++) Key.values[Key.a.index + i]: 0x61 + i,
  for (var i = 0; i < 10; i++) Key.values[Key.digit0.index + i]: 0x30 + i,
  Key.equal: 0x3d,
  Key.minus: 0x2d,
  Key.period: 0x2e,
  Key.quote: 0x27,
  Key.semicolon: 0x3b,
  Key.slash: 0x2f,
  Key.space: 0x20,
};

// A US key's shifted and unshifted characters send the same key code.
const _shifted = r'!@#$%^&*()_+{}|:"<>?~';
const _plain = r"1234567890-=[]\;',./`";

final _codepointToKey = _buildCodepointMap();

Map<int, Key> _buildCodepointMap() {
  final keys = {
    for (final entry in _keyToCodepoint.entries) entry.value: entry.key,
    for (var i = 0; i < 26; i++) 0x41 + i: Key.values[Key.a.index + i],
  };
  for (var i = 0; i < _shifted.length; i++) {
    keys[_shifted.codeUnitAt(i)] = keys[_plain.codeUnitAt(i)]!;
  }
  return keys;
}

/// Maps a Unicode [codepoint] to the corresponding libghostty [Key].
///
/// Covers ASCII letters, digits, space, and US-layout punctuation. Shifted
/// characters map to the same physical key as their unshifted pair.
Key? keyFromCodepoint(int codepoint) => _codepointToKey[codepoint];

/// Returns the lowercase ASCII codepoint for [key], or 0 for non-character
/// keys. Punctuation keys report their US-layout unshifted codepoint.
///
/// Used by the key encoder to determine the unshifted codepoint that
/// libghostty expects for keyboard input encoding.
int unshiftedCodepointForKey(Key key) => _keyToCodepoint[key] ?? 0;
