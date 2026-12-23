part of '../terminal/terminal.dart';

/// A mouse press, release, or movement over a terminal.
///
/// Use [setPosition] to specify the pointer's position in pixels relative
/// to the terminal surface. Pass the event to [MouseEncoder.encodeBytes]
/// to produce a report for the running program.
///
/// You can reuse the event by updating its properties between calls.
/// Call [dispose] when you finish using it.
final class MouseEvent() {
  static final _finalizer = Finalizer(bindings.mouse.mouseEventFree);

  final LibGhosttyHandle _handle;
  var _disposed = false;

  /// Creates a new mouse event with default values.
  ///
  /// Set the event properties ([action], [button], [mods], position via
  /// [setPosition]) before passing to [MouseEncoder.encodeBytes].
  ///
  /// Throws [OutOfMemoryException] if the native allocation fails.
  this : _handle = bindings.mouse.mouseEventNew() {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// The mouse action: [MouseAction.press], [MouseAction.release], or
  /// [MouseAction.motion].
  MouseAction get action {
    final handle = _requireHandle();
    return bindings.mouse.mouseEventGetAction(handle);
  }

  /// Sets the mouse action.
  set action(MouseAction value) {
    final handle = _requireHandle();
    bindings.mouse.mouseEventSetAction(handle, value);
  }

  /// The mouse button, or null if no button is set.
  ///
  /// Returns null for motion events with no button pressed. Use
  /// [clearButton] to represent "no button".
  MouseButton? get button {
    final handle = _requireHandle();
    return bindings.mouse.mouseEventGetButton(handle);
  }

  /// Sets a concrete button identity for the event.
  ///
  /// To represent "no button" (for motion events without a button held), use
  /// [clearButton] instead.
  set button(MouseButton value) {
    final handle = _requireHandle();
    bindings.mouse.mouseEventSetButton(handle, value);
  }

  /// Keyboard modifiers held during the mouse event.
  Mods get mods {
    final handle = _requireHandle();
    return Mods.fromValue(bindings.mouse.mouseEventGetMods(handle));
  }

  /// Sets the keyboard modifiers held during the event.
  set mods(Mods value) {
    final handle = _requireHandle();
    bindings.mouse.mouseEventSetMods(handle, value.value);
  }

  /// Surface-space pixel coordinates of the mouse event.
  (double x, double y) get position {
    final handle = _requireHandle();
    return bindings.mouse.mouseEventGetPosition(handle);
  }

  /// Clears the button to "none".
  ///
  /// Use this for motion events where no button is pressed. The [button]
  /// getter will return null after this call.
  void clearButton() {
    final handle = _requireHandle();
    bindings.mouse.mouseEventClearButton(handle);
  }

  /// Releases the native mouse event handle.
  ///
  /// Calling [dispose] more than once is safe. Every other member throws a
  /// [StateError] after disposal.
  void dispose() {
    if (_disposed) return;
    bindings.mouse.mouseEventFree(_handle);
    _finalizer.detach(this);
    _disposed = true;
  }

  /// Sets the pointer position in pixels relative to the terminal surface.
  ///
  /// Throws [RangeError] if either coordinate is infinite, is NaN, or
  /// exceeds the range of a 32-bit floating-point number.
  void setPosition({required double x, required double y}) {
    final handle = _requireHandle();
    // Coordinates are transported as finite 32-bit floats.
    const max = 3.4028234663852886e38;
    if (!(x.abs() <= max)) throw RangeError.value(x, 'x');
    if (!(y.abs() <= max)) throw RangeError.value(y, 'y');
    bindings.mouse.mouseEventSetPosition(handle, x, y);
  }

  LibGhosttyHandle _requireHandle() {
    if (_disposed) throw StateError('MouseEvent has been disposed');
    return _handle;
  }
}
