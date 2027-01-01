import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';

import '../foundation/platform_map.dart';
import '../foundation/surface_geometry.dart';
import 'input_message.dart';

/// Converts key and pointer events to bytes for the running program.
///
/// Each encoder and its event object are created on first use and reused
/// until the session ends.
final class InputEncoder(final Terminal _terminal) {
  KeyEvent? _keyEvent;
  MouseEvent? _mouseEvent;
  KeyEncoder? _keyEncoder;
  MouseEncoder? _mouseEncoder;
  MouseEncoderSize? _mouseSize;
  SurfaceGeometry? _geometry;
  var _disposed = false;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _keyEvent?.dispose();
    _mouseEvent?.dispose();
    _keyEncoder?.dispose();
    _mouseEncoder?.dispose();
  }

  String encodeKey(KeyInput input) {
    _checkNotDisposed();
    final event = _keyEvent ??= KeyEvent();
    event
      ..key = input.key
      ..mods = input.mods
      ..action = input.action
      ..utf8 = input.character
      ..composing = input.composing
      ..consumedMods = input.consumedMods
      ..unshiftedCodepoint = input.unshiftedCodepoint;
    final encoder = _keyEncoder ??= KeyEncoder();
    encoder.sync(_terminal);
    return encoder.encode(event);
  }

  String encodeKeyPress(Key key, {required Mods mods}) {
    final codepoint = unshiftedCodepointForKey(key);
    return encodeKey((
      key: key,
      mods: mods,
      action: .press,
      consumedMods: const .none(),
      unshiftedCodepoint: codepoint,
      character: codepoint > 0 ? String.fromCharCode(codepoint) : null,
      composing: false,
    ));
  }

  Uint8List encodeMouse(MouseInput input) {
    _checkNotDisposed();
    final event = _mouseEvent ??= MouseEvent();
    final encoder = _mouseEncoder ??= MouseEncoder();
    event
      ..action = input.action
      ..mods = input.mods;
    final geometry = _geometry;
    if (geometry == null) {
      event.setPosition(x: input.pixelX, y: input.pixelY);
    } else {
      final size = _mouseGrid(geometry);
      if (_mouseSize != size) {
        encoder.setSize(size);
        _mouseSize = size;
      }
      event.setPosition(
        x:
            input.pixelX * size.cellWidth / geometry.cellWidth +
            size.paddingLeft,
        y:
            input.pixelY * size.cellHeight / geometry.cellHeight +
            size.paddingTop,
      );
    }
    if (input.button case final button?) {
      event.button = button;
    } else {
      event.clearButton();
    }
    encoder.sync(_terminal);
    encoder.setAnyButtonPressed(pressed: input.anyButtonPressed);
    return encoder.encodeBytes(event);
  }

  Uint8List encodeScrollButton(
    ScrollInput input, {
    required MouseButton button,
  }) {
    final geometry = _geometry;
    var x = input.pixelX;
    var y = input.pixelY;
    if (geometry != null) {
      final width = geometry.cols * geometry.cellWidth;
      final height = geometry.rows * geometry.cellHeight;
      final edge = 1 / geometry.devicePixelRatio;
      x = x.clamp(0.0, width > edge ? width - edge : 0.0);
      y = y.clamp(0.0, height > edge ? height - edge : 0.0);
    }
    return encodeMouse((
      action: .press,
      button: button,
      mods: input.mods,
      anyButtonPressed: false,
      pixelX: x,
      pixelY: y,
    ));
  }

  void updateGeometry(SurfaceGeometry geometry) {
    _checkNotDisposed();
    _geometry = geometry;
  }

  void _checkNotDisposed() {
    if (_disposed) throw StateError('InputEncoder has been disposed');
  }

  // Cell reports are relative to the displayed grid. Pixel reports must
  // agree with the size reported to the program, even on a scaled mirror.
  MouseEncoderSize _mouseGrid(SurfaceGeometry view) {
    if (!_terminal.modeGet(const .sgrPixelsMouse())) return view.pixels;
    final grid = _terminal.geometry;
    if (grid.widthPx == 0 || grid.heightPx == 0) return view.pixels;
    final previous = _mouseSize;
    final width = grid.widthPx ~/ grid.cols;
    final height = grid.heightPx ~/ grid.rows;
    if (previous != null &&
        previous.screenWidth == grid.widthPx &&
        previous.screenHeight == grid.heightPx &&
        previous.cellWidth == width &&
        previous.cellHeight == height) {
      return previous;
    }
    return MouseEncoderSize(
      screenWidth: grid.widthPx,
      screenHeight: grid.heightPx,
      cellWidth: width,
      cellHeight: height,
    );
  }
}
