import 'dart:typed_data';

import '../bindings/bindings.dart';

/// Prepares [data] to send to the running program.
///
/// Replaces unsafe control bytes with spaces. With [bracketed] enabled,
/// wraps the text in the terminal's bracketed paste markers. Otherwise,
/// converts newlines to carriage returns.
///
/// Check [pasteIsSafe] before sending clipboard text. If you have a
/// `Terminal`, use `Terminal.paste` to follow the program's current mode.
///
/// ```dart
/// final bytes = pasteEncode('hello', bracketed: true);
/// pty.write(bytes);
/// ```
Uint8List pasteEncode(String data, {required bool bracketed}) {
  return bindings.utility.pasteEncode(data, bracketed: bracketed);
}

/// Whether [data] passes Ghostty's checks for pasting without confirmation.
///
/// Ask for confirmation when this returns false. A newline can submit a
/// command, and an embedded end marker can terminate a bracketed paste.
/// The check is independent of the terminal's current paste mode.
///
/// ```dart
/// pasteIsSafe('hello world');        // true
/// pasteIsSafe('first\nsecond');      // false
/// pasteIsSafe('\x1b[201~more');      // false
/// ```
bool pasteIsSafe(String data) => bindings.utility.pasteIsSafe(data);
