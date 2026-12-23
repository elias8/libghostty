import '../bindings/bindings.dart';
import '../types/aliases.dart';

/// Receives diagnostics such as unknown control sequences and image errors.
///
/// Only debug builds of the library emit debug messages. On native platforms
/// the callback runs synchronously on the isolate that registered it. Errors
/// thrown by the callback go to the registration zone's uncaught error handler.
typedef LogCallback = SysLogCallback;

/// Settings shared by all terminals using the same library.
///
/// Set up callbacks before creating terminals that need them. On native
/// platforms the settings apply to the entire process. Use one long-lived
/// isolate to register and clear callbacks and to run operations that may
/// invoke them. Clearing a callback stops delivery to Dart, but native calls
/// may still be in progress. Clear callbacks before leaving that isolate.
/// Registered callbacks keep it running until cleared.
///
/// ```dart
/// LibGhostty.setLogger((level, scope, message) {
///   print('[$level] $scope: $message');
/// });
/// try {
///   await runTerminalSession();
/// } finally {
///   LibGhostty.clearLogger();
/// }
/// ```
abstract final class LibGhostty() {
  /// Full version of the loaded library, including any pre-release or build
  /// suffix.
  static String get version => bindings.utility.version();

  /// Stops forwarding log messages until another logger is installed.
  ///
  /// Calling this more than once is safe.
  static void clearLogger() => bindings.system.sysClearLogCallback();

  /// Removes the PNG decoder installed by [setPngDecoder].
  ///
  /// The library rejects PNG images until you install another decoder.
  /// Calling this more than once is safe.
  static void clearPngDecoder() => bindings.system.sysClearPngDecoder();

  /// Restores the platform-provided secure random source.
  static void clearRandomSecure() => bindings.system.sysClearRandomSecure();

  /// Sends internal log messages to [logger].
  ///
  /// Replaces any previous logger, including one installed by
  /// [useStderrLogger]. Call [clearLogger] to stop receiving messages.
  static void setLogger(LogCallback logger) {
    bindings.system.sysSetLogCallback(logger);
  }

  /// Registers [decoder] for PNG images sent via Kitty graphics.
  ///
  /// This replaces the decoder for all terminals using this library. Register
  /// it before the first image arrives. On the web, call `initializeForWeb`
  /// first and use a Wasm build that supports Kitty graphics.
  ///
  /// The decoder runs synchronously. Returning null or throwing an exception
  /// rejects the image. A valid image has positive dimensions and exactly
  /// four bytes per pixel.
  ///
  /// Call [clearPngDecoder] to remove the decoder. On native platforms,
  /// do this before shutting down the isolate that registered it.
  static void setPngDecoder(PngDecoder decoder) =>
      bindings.system.sysSetPngDecoder(decoder);

  /// Installs [callback] as libghostty's cryptographically secure random
  /// source. Fill the Dart-owned buffer completely and return true on
  /// success. Returning false discards the bytes.
  static void setRandomSecure(SysRandomSecureCallback callback) {
    bindings.system.sysSetRandomSecure(callback);
  }

  /// Installs the native library's built-in stderr log sink.
  ///
  /// Each message is formatted as `[level](scope): message` and written
  /// to stderr. Equivalent to registering a logger that delegates to
  /// `ghostty_sys_log_stderr`. Replaces any previously installed logger.
  static void useStderrLogger() => bindings.system.sysSetLogToStderr();
}
