import 'package:flterm/src/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show Key;

void main() {
  test('maps physical keys across USB keyboard ranges', () {
    expect(keyFromPhysical(.keyA), Key.a);
    expect(keyFromPhysical(.keyZ), Key.z);
    expect(keyFromPhysical(.digit0), Key.digit0);
    expect(keyFromPhysical(.digit1), Key.digit1);
    expect(keyFromPhysical(.digit9), Key.digit9);
    expect(keyFromPhysical(.numpad0), Key.numpad0);
    expect(keyFromPhysical(.numpad1), Key.numpad1);
    expect(keyFromPhysical(.numpad9), Key.numpad9);
    expect(keyFromPhysical(.f1), Key.f1);
    expect(keyFromPhysical(.f12), Key.f12);
    expect(keyFromPhysical(.f13), Key.f13);
    expect(keyFromPhysical(.f24), Key.f24);
    expect(keyFromPhysical(.arrowUp), Key.arrowUp);
    expect(keyFromPhysical(.shiftLeft), Key.shiftLeft);
    expect(keyFromPhysical(.enter), Key.enter);
    expect(
      keyFromPhysical(const PhysicalKeyboardKey(0x999999)),
      Key.unidentified,
    );
  });

  test('shifted and unshifted characters map to the same key', () {
    for (final (key, characters) in [
      (Key.a, 'aA'),
      (Key.z, 'zZ'),
      (Key.digit0, '0)'),
      (Key.digit2, '2@'),
      (Key.digit9, '9('),
      (Key.bracketLeft, '[{'),
      (Key.backslash, r'\|'),
      (Key.slash, '/?'),
      (Key.space, ' '),
    ]) {
      expect(unshiftedCodepointForKey(key), characters.codeUnitAt(0));
      for (final codepoint in characters.codeUnits) {
        expect(keyFromCodepoint(codepoint), key);
      }
    }
  });

  test('returns null for unmapped codepoints', () {
    expect(keyFromCodepoint(0x00), isNull);
    expect(keyFromCodepoint(0x1b), isNull);
    expect(keyFromCodepoint(0x7f), isNull);
    expect(keyFromCodepoint(0x100), isNull);
  });

  test('returns zero for non-character keys', () {
    expect(unshiftedCodepointForKey(Key.enter), 0);
    expect(unshiftedCodepointForKey(Key.arrowUp), 0);
    expect(unshiftedCodepointForKey(Key.f1), 0);
  });
}
