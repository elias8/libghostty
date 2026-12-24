part of '../terminal/terminal.dart';

/// Converts pointer events into mouse reports for a terminal program.
///
/// Set the grid and cell sizes with [setSize] and update them after each
/// resize. Call [sync] before each event to pick up changes to the terminal's
/// tracking mode and output format. You can also set both options directly.
///
/// ```dart
/// final encoder = MouseEncoder()
///   ..setTrackingMode(.normal)
///   ..setFormat(.sgr)
///   ..setSize(const MouseEncoderSize(
///     screenWidth: 640, screenHeight: 480,
///     cellWidth: 8, cellHeight: 16,
///   ));
///
/// final event = MouseEvent()
///   ..action = .press
///   ..button = .left
///   ..setPosition(x: 10.0, y: 20.0);
///
/// try {
///   final bytes = encoder.encodeBytes(event);
///   if (bytes.isNotEmpty) pty.write(bytes);
/// } finally {
///   event.dispose();
///   encoder.dispose();
/// }
/// ```
final class MouseEncoder() {
  static final _finalizer = Finalizer(bindings.mouse.mouseEncoderFree);

  final LibGhosttyHandle _handle;
  var _disposed = false;

  /// Creates a new mouse encoder with default options.
  ///
  /// All modes start disabled (no mouse tracking). Configure with [sync] or
  /// the typed setter methods, and call [setSize] before encoding.
  ///
  /// Throws [OutOfMemoryException] if the native allocation fails.
  this : _handle = bindings.mouse.mouseEncoderNew() {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Releases the native encoder handle.
  ///
  /// Calling [dispose] more than once is safe. Every other member throws a
  /// [StateError] after disposal.
  void dispose() {
    if (_disposed) return;
    bindings.mouse.mouseEncoderFree(_handle);
    _finalizer.detach(this);
    _disposed = true;
  }

  /// Returns the report for [event] as text, or an empty string if the event
  /// produces no report.
  ///
  /// Throws [FormatException] if the report contains invalid UTF-8. This can
  /// happen with legacy X10 reports. Use [encodeBytes] to preserve all bytes.
  ///
  /// Throws [OutOfMemoryException] if the internal buffer allocation fails.
  String encode(MouseEvent event) {
    final handle = _requireHandle();
    final eventHandle = event._requireHandle();
    return bindings.mouse.mouseEncoderEncode(handle, eventHandle);
  }

  /// Returns the bytes to send to the program for [event].
  ///
  /// The list is empty if the current tracking mode ignores the event or
  /// the encoder suppresses a repeated movement. You can keep or modify the
  /// bytes without affecting later reports.
  ///
  /// Both this method and [encode] update the last reported position.
  /// Call only one of them for each event.
  Uint8List encodeBytes(MouseEvent event) {
    final handle = _requireHandle();
    final eventHandle = event._requireHandle();
    return bindings.mouse.mouseEncoderEncodeBytes(handle, eventHandle);
  }

  /// Forgets the last cell reported for a mouse movement.
  ///
  /// Call this when the terminal is reset or the viewport changes to avoid
  /// suppressing motion events that should be re-reported.
  void reset() {
    final handle = _requireHandle();
    bindings.mouse.mouseEncoderReset(handle);
  }

  /// Sets whether any mouse button is currently pressed.
  ///
  /// The encoder uses this to distinguish drag events from plain motion.
  void setAnyButtonPressed({required bool pressed}) {
    final handle = _requireHandle();
    bindings.mouse.mouseEncoderSetBoolOpt(
      handle,
      .anyButtonPressed,
      value: pressed,
    );
  }

  /// Sets the mouse output format (X10, UTF-8, SGR, URxvt, or SGR-Pixels).
  ///
  /// Controls how mouse coordinates and buttons are encoded in the escape
  /// sequence. Typically synced from the terminal via [sync], but can be set
  /// directly.
  void setFormat(MouseFormat format) {
    final handle = _requireHandle();
    bindings.mouse.mouseEncoderSetFormat(handle, format);
  }

  /// Sets the dimensions used to convert pixel positions to cell coordinates.
  ///
  /// Both [encode] and [encodeBytes] need a size to produce a report. Setting
  /// the same size preserves the last reported cell.
  ///
  /// Cell dimensions must be positive. Screen dimensions and padding may
  /// be zero. Throws [RangeError] if a value is negative, exceeds 4294967295,
  /// or a cell dimension is zero.
  void setSize(MouseEncoderSize size) {
    final handle = _requireHandle();
    RangeError.checkValueInInterval(size.cellWidth, 1, 0xffffffff, 'cellWidth');
    RangeError.checkValueInInterval(
      size.cellHeight,
      1,
      0xffffffff,
      'cellHeight',
    );
    for (final value in [
      size.screenWidth,
      size.screenHeight,
      size.paddingTop,
      size.paddingBottom,
      size.paddingLeft,
      size.paddingRight,
    ]) {
      RangeError.checkValueInInterval(value, 0, 0xffffffff, 'size');
    }
    bindings.mouse.mouseEncoderSetSize(handle, size);
  }

  /// Sets the mouse tracking mode (none, X10, normal, button, or any).
  ///
  /// Controls which mouse events are reported. Typically synced from the
  /// terminal via [sync], but can be set directly.
  void setTrackingMode(MouseTrackingMode mode) {
    final handle = _requireHandle();
    bindings.mouse.mouseEncoderSetTrackingMode(handle, mode);
  }

  /// Whether to suppress repeated mouse movements within the same cell.
  ///
  /// When enabled, a motion event in the last reported cell is suppressed.
  /// Changes to tracking mode, output format, or size clear the remembered
  /// cell. Disabling deduplication or calling [reset] also clears it.
  /// SGR-Pixels continues to report motion within the same cell.
  void setTrackLastCell({required bool enabled}) {
    final handle = _requireHandle();
    bindings.mouse.mouseEncoderSetBoolOpt(
      handle,
      .trackLastCell,
      value: enabled,
    );
  }

  /// Copies the mouse tracking mode and output format from [terminal].
  ///
  /// Call this before [encodeBytes] or [encode]. If neither setting changed,
  /// the encoder remembers the last reported cell. Use [setSize] and
  /// [setAnyButtonPressed] to update the size and button state separately.
  void sync(Terminal terminal) {
    final handle = _requireHandle();
    final terminalHandle = terminal._requireHandle();
    bindings.mouse.mouseEncoderSetOptFromTerminal(handle, terminalHandle);
  }

  LibGhosttyHandle _requireHandle() {
    if (_disposed) throw StateError('MouseEncoder has been disposed');
    return _handle;
  }
}
