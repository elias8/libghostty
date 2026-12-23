import 'dart:typed_data';

import '../generated/libghostty_enums.g.dart';
import 'terminal.dart';

/// Returns a value on request.
typedef ValueGetter<T> = T Function();

/// Receives a value of type [T].
typedef ValueSetter<T> = void Function(T value);

/// Receives a notification without additional data.
typedef VoidCallback = void Function();

/// Accepts one Dart-owned continuation chunk and returns whether it was fully
/// consumed. Returning false aborts the operation with an I/O error.
typedef ContinuationWriter = bool Function(Uint8List data);

/// Handles an atomic clipboard write requested synchronously by terminal
/// content. The result answers protocols with write acknowledgements and is
/// ignored by protocols without them, including OSC 52 and iTerm2 OSC 1337
/// Copy.
typedef ClipboardWriteCallback = ClipboardWriteResult Function(
  ClipboardWrite write,
);

/// Handles a synchronous clipboard read requested by terminal content.
typedef ClipboardReadCallback = ClipboardReadReply Function(
  ClipboardReadRequest read,
);

/// Supplies cryptographically secure random bytes to libghostty.
typedef SysRandomSecureCallback = bool Function(Uint8List buffer);

/// Handles a desktop notification requested synchronously by terminal content.
typedef DesktopNotificationCallback = void Function(DesktopNotification value);

/// Handles a progress report requested synchronously by terminal content.
typedef TerminalProgressCallback = void Function(TerminalProgress value);

/// Receives a status update from the running program.
typedef TerminalProgramStatusCallback = ValueSetter<TerminalProgramStatus>;

/// Receives a shell prompt or command boundary.
typedef TerminalSemanticPromptCallback = ValueSetter<TerminalSemanticPrompt>;

/// Handles an unsupported terminal string sequence synchronously.
typedef TerminalUnknownSequenceCallback = ValueSetter<TerminalUnknownSequence>;

/// Callback invoked for each internal libghostty log message.
///
/// Scope and message bytes are decoded and copied before invocation.
typedef SysLogCallback = void Function(
  SysLogLevel level,
  String scope,
  String message,
);

/// Decodes PNG bytes into RGBA pixels, or returns null to reject the image.
///
/// The decoder receives its own copy of the input bytes. The library copies
/// the pixels from the returned [DecodedImage], so the decoder does not need
/// to retain them.
typedef PngDecoder = DecodedImage? Function(Uint8List pngBytes);
