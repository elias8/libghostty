import 'dart:async';
import 'dart:typed_data';

import 'package:listen/listen.dart' show ChangeNotifier;
import 'package:meta/meta.dart';

import '../../bindings/bindings.dart';
import '../../bindings/types.dart';
import '../../generated/libghostty_enums.g.dart';
import '../../types/snapshot_progress.dart';
import '../../types/types.dart';
import '../key/kitty_key_flags.dart';
import '../key/mods.dart';
import 'lifetime_native.dart' if (dart.library.js_interop) 'lifetime_web.dart';
import 'terminal_mode.dart';

export '../../types/snapshot_progress.dart';

part '../key/key_encoder.dart';
part '../key/key_event.dart';
part '../mouse/mouse_encoder.dart';
part '../mouse/mouse_event.dart';
part 'callback_lifetime.dart';
part 'cell_iterator.dart';
part 'formatter.dart';
part 'grid_ref.dart';
part 'kitty_graphics.dart';
part 'render_state.dart';
part 'row_iterator.dart';
part 'search.dart';
part 'selection.dart';
part 'selection_gesture.dart';
part 'snapshot.dart';
part 'tracked_grid_ref.dart';

/// A terminal's screen, scrollback, cursor, and input modes.
///
/// Pass the running program's output to [write]. To answer queries from the
/// program, forward bytes from [onWritePty] to its pseudoterminal (PTY).
/// Use [KeyEncoder] and [MouseEncoder] to send user input to the same PTY.
///
/// ```dart
/// final terminal = Terminal(cols: 80, rows: 24);
/// try {
///   terminal.onWritePty = pty.write;
///   await for (final bytes in pty.output) {
///     terminal.write(bytes);
///   }
/// } finally {
///   terminal.dispose();
/// }
/// ```
///
/// Use [RenderState] to draw the viewport, [GridRef.at] to inspect a cell,
/// [Formatter] to extract text, and [Search] to find matches in scrollback.
/// Call [dispose] when you finish using the terminal.
///
/// ## Reading cells and images
///
/// Read a [GridRef], [Selection], [KittyGraphics], or [KittyImage] before
/// changing the terminal. Mutating calls include writes, resets, resizes,
/// scrolling, setting options or callbacks, assigning [selection], [compress]
/// and incremental [SnapshotDecoder.next] calls. These also invalidate
/// references obtained in a callback while processing output.
/// [tickKittyAnimations] invalidates only [KittyImage] references.
///
/// Look up the data again after the operation finishes. Use [TrackedGridRef]
/// to follow a position as the screen scrolls or text wraps.
///
/// ## Observing changes
///
/// Register a listener with [addListener] to refresh a view. Writes, resizes,
/// resets, selection changes, and explicit scrolling notify listeners
/// synchronously. Changes to appearance settings such as palette entries
/// share one notification in a microtask.
///
/// ## Responding to the program
///
/// Assign callbacks such as [onBell] or [onTitleChanged] to handle requests
/// from the program. Set a callback to null to stop handling that request.
/// Title queries require both [setTitleReports] and [onWritePty].
///
/// Callbacks run synchronously. If a callback tries to write to or dispose
/// this terminal during [write] or [writeUntilGround], it gets a [StateError].
/// When [resize] sends a size report, [onWritePty] may call [write].
/// Operations requiring exclusive access, including [continuation],
/// [writeContinuation], [encodeSnapshot] and [compress], throw [StateError]
/// during terminal callbacks.
/// If callbacks throw, processing finishes before the first error is
/// rethrown with its original stack trace.
///
/// Byte and line limits for scrollback, clipboard writes, continuation,
/// unknown sequences and APC buffers must fit the platform size type.
/// On 32-bit targets, including WebAssembly, the maximum is 4294967295.
/// Scrollback reserves that value for unlimited storage, expressed as null.
/// Out-of-range values throw [RangeError].
///
/// ## Colors
///
/// Assign [foreground], [background], [cursorColor], and [palette] to set
/// defaults. Reading these properties includes any overrides the program
/// has made with escape sequences. To read the defaults alone, use
/// [foregroundDefault], [backgroundDefault], [cursorColorDefault], and
/// [paletteDefault].
final class Terminal._fromHandle(final LibGhosttyHandle _handle)
    with ChangeNotifier
    implements NativeFinalizable {
  static final _finalizer = Finalizer(bindings.terminal.terminalFree);

  _TerminalCallbacks? _callbackOwner;

  var _disposed = false;
  var _activeCalls = 0;
  var _writing = false;
  var _writingContinuation = false;
  var _generation = 0;
  var _imageTick = 0;
  var _appearanceNotificationPending = false;

  var _contentRevision = 0;

  this {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Creates a terminal with the given grid dimensions.
  ///
  /// Throws [RangeError] unless [cols] and [rows] are between 1 and 65535.
  ///
  /// Throws [OutOfMemoryException] if the native allocation fails.
  ///
  /// ```dart
  /// final terminal = Terminal(cols: 80, rows: 24);
  /// ```
  new({required int cols, required int rows})
    : this._fromHandle(
        bindings.terminal.terminalNew(
          RangeError.checkValueInInterval(cols, 1, 0xffff, 'cols'),
          RangeError.checkValueInInterval(rows, 1, 0xffff, 'rows'),
        ),
      );

  /// The active screen buffer (primary or alternate).
  ///
  /// Programs switch screens via DEC private mode 1049 (e.g. when entering
  /// full-screen editors like vim).
  TerminalScreen get activeScreen {
    return bindings.terminal.terminalGetActiveScreen(_requireHandle());
  }

  /// Effective background color (OSC override if active, otherwise default).
  ///
  /// Returns null if no color is configured (neither a default nor an OSC
  /// override).
  RgbColor? get background {
    return bindings.terminal.terminalGetColorBackground(_requireHandle());
  }

  /// Sets the default background color, or clears it if null.
  ///
  /// This sets the embedder default. Programs running in the terminal can
  /// still override it via OSC 11.
  set background(RgbColor? color) {
    bindings.terminal.terminalSetColorBackground(_mutatingHandle(), color);
    _scheduleAppearanceNotification();
  }

  /// Default background color, ignoring any OSC override.
  ///
  /// Returns null if no default has been configured.
  RgbColor? get backgroundDefault {
    return bindings.terminal.terminalGetColorBackgroundDefault(
      _requireHandle(),
    );
  }

  /// Maximum decoded bytes accepted in one Kitty clipboard write transaction.
  ///
  /// The default is 64 MiB. Setting this to null restores that default.
  int get clipboardWriteMaxBytes {
    return bindings.terminal.terminalGetClipboardWriteMaxBytes(
      _requireHandle(),
    );
  }

  set clipboardWriteMaxBytes(int? value) {
    _checkLimit(value);
    bindings.terminal.terminalSetClipboardWriteMaxBytes(
      _mutatingHandle(),
      value,
    );
  }

  /// Opaque token that changes when scrollback compression may have new work.
  ///
  /// Terminal operations such as writes, resizing, and viewport movement may
  /// change the token. Cache it and restart an idle delay whenever it changes.
  /// Only equality comparisons are meaningful, and compression itself does not
  /// change the token.
  ///
  /// ```dart
  /// final previous = terminal.compressionActivity;
  /// terminal.write(data);
  /// if (terminal.compressionActivity != previous) scheduleCompression();
  /// ```
  int get compressionActivity {
    return bindings.terminal.terminalCompressionActivity(_requireHandle());
  }

  /// Replay-safe bytes for the terminal's unfinished VT or UTF-8 input.
  ///
  /// This returns the exact byte suffix needed to reconstruct parser state in
  /// an equivalent terminal. It does not contain screen, cursor, mode, or
  /// scrollback state. Returns an empty list when input is complete.
  ///
  /// Throws [InvalidValueException] when tracking is disabled or the current
  /// unfinished input cannot be reconstructed. Throws
  /// [OutOfMemoryException] if the bytes cannot be allocated. Access this
  /// property serially with [write] and other terminal operations.
  Uint8List get continuation {
    return bindings.terminal.terminalContinuationGet(_requireExclusiveHandle());
  }

  /// Maximum number of unfinished VT or UTF-8 bytes retained for
  /// [continuation].
  ///
  /// A value of zero disables continuation tracking. Tracking must be enabled
  /// before the input that produces unfinished parser state is written.
  int get continuationMaxBytes {
    return bindings.terminal.terminalGetContinuationMaxBytes(_requireHandle());
  }

  /// Sets the maximum number of unfinished VT or UTF-8 bytes retained for
  /// [continuation].
  ///
  /// Set to zero to disable continuation tracking. Lowering the limit can
  /// make the current continuation unavailable. Enabling tracking after
  /// unfinished input has already been written does not recover it.
  set continuationMaxBytes(int value) {
    _checkLimit(value);
    bindings.terminal.terminalSetContinuationMaxBytes(_mutatingHandle(), value);
  }

  /// Effective cursor color (OSC override if active, otherwise default).
  ///
  /// Returns null if no color is configured.
  RgbColor? get cursorColor {
    return bindings.terminal.terminalGetColorCursor(_requireHandle());
  }

  /// Sets the default cursor color, or clears it if null.
  ///
  /// Programs running in the terminal can override this via OSC 12.
  set cursorColor(RgbColor? color) {
    bindings.terminal.terminalSetColorCursor(_mutatingHandle(), color);
    _scheduleAppearanceNotification();
  }

  /// Default cursor color, ignoring any OSC override.
  ///
  /// Returns null if no default has been configured.
  RgbColor? get cursorColorDefault {
    return bindings.terminal.terminalGetColorCursorDefault(_requireHandle());
  }

  /// Whether the next printed character will soft-wrap to the next row.
  bool get cursorPendingWrap =>
      bindings.terminal.terminalGetCursorPendingWrap(_requireHandle());

  /// Zero-based cursor position within the active screen area.
  ///
  /// This position is independent of the scrollback viewport.
  Position get cursorPosition {
    final handle = _requireHandle();
    return Position(
      row: bindings.terminal.terminalGetCursorY(handle),
      col: bindings.terminal.terminalGetCursorX(handle),
    );
  }

  /// The cursor's current SGR style (applied to newly printed characters).
  Style get cursorStyle =>
      bindings.terminal.terminalGetCursorStyle(_requireHandle());

  /// Whether DEC mode 25 enables cursor visibility.
  bool get cursorVisible =>
      bindings.terminal.terminalGetCursorVisible(_requireHandle());

  /// Sets whether DECSCUSR reset (CSI 0 q) restores a blinking cursor.
  set defaultCursorBlink(bool? value) {
    bindings.terminal.terminalSetDefaultCursorBlink(
      _mutatingHandle(),
      blinking: value,
    );
    _scheduleAppearanceNotification();
  }

  /// Sets the cursor shape restored by DECSCUSR reset (CSI 0 q).
  set defaultCursorShape(CursorStyle? value) {
    bindings.terminal.terminalSetDefaultCursorShape(_mutatingHandle(), value);
    _scheduleAppearanceNotification();
  }

  /// Effective foreground color (OSC override if active, otherwise default).
  ///
  /// Returns null if no color is configured (neither a default nor an OSC
  /// override).
  RgbColor? get foreground {
    return bindings.terminal.terminalGetColorForeground(_requireHandle());
  }

  /// Sets the default foreground color, or clears it if null.
  ///
  /// Programs running in the terminal can override this via OSC 10.
  set foreground(RgbColor? color) {
    bindings.terminal.terminalSetColorForeground(_mutatingHandle(), color);
    _scheduleAppearanceNotification();
  }

  /// Default foreground color, ignoring any OSC override.
  ///
  /// Returns null if no default has been configured.
  RgbColor? get foregroundDefault {
    return bindings.terminal.terminalGetColorForegroundDefault(
      _requireHandle(),
    );
  }

  /// Current terminal dimensions in cells and pixels.
  ///
  /// Pixel dimensions are zero when no cell pixel size has been configured.
  ///
  /// ```dart
  /// final geometry = terminal.geometry;
  /// final cellWidth = geometry.widthPx ~/ geometry.cols;
  /// ```
  TerminalGeometry get geometry =>
      bindings.terminal.terminalGetGeometry(_requireHandle());

  /// Whether VT processing encountered a non-gracefully handled error.
  ///
  /// The flag is informational and remains set for this terminal's lifetime,
  /// including after [reset]. Gracefully handled protocol errors, configured
  /// limits, malformed input, and unsupported input do not set it.
  ///
  /// ```dart
  /// if (terminal.hasVtProcessingError) {
  ///   reportDegradedTerminalState();
  /// }
  /// ```
  bool get hasVtProcessingError {
    return bindings.terminal.terminalGetVtProcessingError(_requireHandle());
  }

  /// Total terminal height in pixels (rows * cell height).
  int get heightPx => bindings.terminal.terminalGetHeightPx(_requireHandle());

  /// Whether the cursor is at the semantic prompt boundary.
  ///
  /// The value is false when prompt tracking is unavailable or when the
  /// cursor is on the alternate screen.
  bool get isCursorAtPrompt {
    return bindings.terminal.terminalGetCursorAtPrompt(_requireHandle());
  }

  /// Whether the file medium is enabled for Kitty image loading.
  /// Returns null when Kitty graphics are not compiled in.
  bool? get isKittyFileMedium {
    return bindings.terminal.terminalGetKittyImageMediumFile(_requireHandle());
  }

  /// Whether the shared memory medium is enabled for Kitty image loading.
  /// Returns null when Kitty graphics are not compiled in.
  bool? get isKittySharedMemMedium {
    return bindings.terminal.terminalGetKittyImageMediumSharedMem(
      _requireHandle(),
    );
  }

  /// Whether any mouse tracking mode is currently active.
  bool get isMouseTracking =>
      bindings.terminal.terminalGetMouseTracking(_requireHandle());

  /// Whether the viewport is at the active terminal area instead of scrollback.
  bool get isViewportActive {
    return bindings.terminal.terminalGetViewportActive(_requireHandle());
  }

  /// Whether the VT parser is in its ground state.
  ///
  /// This is true when no escape, control, or UTF-8 sequence is pending and
  /// the next byte can be processed from a stateless boundary.
  bool get isVtGround =>
      bindings.terminal.terminalGetVtGround(_requireHandle());

  /// The active screen's Kitty image storage limit in bytes.
  ///
  /// The setter applies to all initialized screens. Zero disables graphics
  /// and clears storage. Null restores the default. The library clamps
  /// limits larger than the address space to its maximum. Negative values
  /// throw [RangeError]. Setting the limit on a build without Kitty graphics
  /// throws [UnsupportedException].
  ///
  /// If the new limit evicts images from the active screen,
  /// listeners are notified in a microtask.
  ///
  /// Returns null if the library was built without Kitty graphics support.
  int? get kittyImageStorageLimit {
    return bindings.terminal.terminalGetKittyImageStorageLimit(
      _requireHandle(),
    );
  }

  set kittyImageStorageLimit(int? value) {
    if (value != null) RangeError.checkNotNegative(value, 'value');
    final previous = kittyImageStorageLimit;
    final generation = previous != null && (value == null || value < previous)
        ? KittyGraphics.of(this)?.generation
        : null;
    bindings.terminal.terminalSetKittyImageStorageLimit(
      _mutatingHandle(),
      value,
    );
    if (generation != null &&
        generation != 0 &&
        generation != KittyGraphics.of(this)?.generation) {
      _scheduleAppearanceNotification();
    }
  }

  /// Current Kitty keyboard protocol flags.
  ///
  /// Reflects the flags set by the program running in the terminal via the
  /// Kitty keyboard protocol. Use [KeyEncoder] to encode key events according
  /// to these flags.
  KittyKeyFlags get kittyKeyboardFlags => KittyKeyFlags.fromValue(
    bindings.terminal.terminalGetKittyKeyboardFlags(_requireHandle()),
  );

  /// Directory allowed for Kitty image loading through temporary files.
  ///
  /// An empty string means the medium is disabled. Returns null when Kitty
  /// graphics support is not compiled into the library.
  ///
  /// ```dart
  /// final directory = terminal.kittyTempFileDirectory;
  /// ```
  String? get kittyTempFileDirectory {
    return bindings.terminal.terminalGetKittyImageMediumTempFile(
      _requireHandle(),
    );
  }

  /// Screen and Kitty graphics memory held by this terminal.
  ///
  /// This reads every screen page and may take time for long scrollback
  /// histories. Query it when checking memory budgets instead of after every
  /// write.
  TerminalMemoryUsage get memoryUsage =>
      bindings.terminal.terminalGetMemoryUsage(_requireHandle());

  /// Mouse pointer shape requested by the running program through OSC 22.
  MouseShape get mouseShape =>
      bindings.terminal.terminalGetMouseShape(_requireHandle());

  /// The application's XTSHIFTESCAPE preference for Shift-click reporting.
  ///
  /// True requests reporting and false requests local selection. Null means
  /// the application has not set a preference or the loaded core predates it.
  /// The host decides whether to honor this preference.
  bool? get mouseShiftCapture =>
      bindings.terminal.terminalGetMouseShiftCapture(_requireHandle());

  /// Active mouse tracking mode derived from the current terminal modes.
  ///
  /// Returns [MouseTrackingMode.none] if no mouse tracking mode is enabled.
  /// Programs enable mouse tracking via DEC private modes (9, 1000, 1002,
  /// 1003).
  MouseTrackingMode get mouseTracking {
    if (modeGet(const .anyMouse())) return .any;
    if (modeGet(const .buttonMouse())) return .button;
    if (modeGet(const .normalMouse())) return .normal;
    if (modeGet(const .x10Mouse())) return .x10;
    return MouseTrackingMode.none;
  }

  /// Registers a callback for BEL character (0x07).
  ///
  /// Fires synchronously during [write]. Set to null to ignore bell events.
  set onBell(VoidCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._bell, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnBell(handle, _dispatchFor(value)?.bell);
    }
    _callbackOwner?._bell = value;
  }

  /// Registers a callback for clipboard reads requested by terminal content.
  ///
  /// The callback runs synchronously during [write]. Check whether the
  /// running program has permission to read the clipboard before returning
  /// a [ClipboardReadReply]. Include only the formats it may read. Set the
  /// callback to null to refuse all reads.
  set onClipboardRead(ClipboardReadCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._clipboardRead, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnClipboardRead(
        handle,
        _dispatchFor(value)?.clipboardRead,
      );
    }
    _callbackOwner?._clipboardRead = value;
  }

  /// Registers a callback for clipboard writes requested by terminal content.
  ///
  /// The callback receives a [ClipboardWrite] during [write] for OSC 52,
  /// iTerm2 OSC 1337 Copy, and Kitty OSC 5522 requests. Ghostty sends the
  /// result to the program if the protocol supports acknowledgements.
  /// Set the callback to null to deny all writes.
  ///
  /// ```dart
  /// terminal.onClipboardWrite = (request) {
  ///   if (!trustedSession) return .denied;
  ///   clipboard.replace(request);
  ///   return .success;
  /// };
  /// ```
  set onClipboardWrite(ClipboardWriteCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._clipboardWrite, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnClipboardWrite(
        handle,
        _dispatchFor(value)?.clipboardWrite,
      );
    }
    _callbackOwner?._clipboardWrite = value;
  }

  /// Registers a callback for color scheme queries (CSI ? 996 n).
  ///
  /// Return the current [ColorScheme], or null to silently ignore the query.
  /// Fires synchronously during [write].
  set onColorScheme(ValueGetter<ColorScheme?>? value) {
    final handle = _callbackHandle(_callbackOwner?._colorScheme, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnColorScheme(
        handle,
        _dispatchFor(value)?.colorScheme,
      );
    }
    _callbackOwner?._colorScheme = value;
  }

  /// Registers a callback for OSC 9 and OSC 777 desktop notifications.
  ///
  /// Requests are untrusted terminal content. The callback decides whether and
  /// how to display them. Fires synchronously during [write]. Set to null to
  /// ignore notifications.
  set onDesktopNotification(DesktopNotificationCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._desktopNotification, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnDesktopNotification(
        handle,
        _dispatchFor(value)?.desktopNotification,
      );
    }
    _callbackOwner?._desktopNotification = value;
  }

  /// Registers a callback for device attributes queries (CSI c / > c / = c).
  ///
  /// Return a [DeviceAttributesResponse], or null to silently ignore the query.
  /// Fires synchronously during [write].
  set onDeviceAttributes(ValueGetter<DeviceAttributesResponse?>? value) {
    final handle = _callbackHandle(_callbackOwner?._deviceAttributes, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnDeviceAttributes(
        handle,
        _dispatchFor(value)?.deviceAttributes,
      );
    }
    _callbackOwner?._deviceAttributes = value;
  }

  /// Registers a callback for ENQ character (0x05).
  ///
  /// Return the response bytes to write back to the PTY. Return an empty list
  /// to send no response. Fires synchronously during [write].
  set onEnquiry(ValueGetter<Uint8List>? value) {
    final handle = _callbackHandle(_callbackOwner?._enquiry, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnEnquiry(
        handle,
        _dispatchFor(value)?.enquiry,
      );
    }
    _callbackOwner?._enquiry = value;
  }

  /// Registers a callback for validated OSC 7501 program status reports.
  ///
  /// The strings in each report are copied and remain valid after the
  /// callback returns. Set to null to ignore reports.
  set onProgramStatus(TerminalProgramStatusCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._programStatus, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnProgramStatus(
        handle,
        _dispatchFor(value)?.programStatus,
      );
    }
    _callbackOwner?._programStatus = value;
  }

  /// Registers a callback for OSC 9;4 progress reports.
  ///
  /// Fires synchronously during [write]. Set to null to ignore reports.
  set onProgressReport(TerminalProgressCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._progressReport, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnProgressReport(
        handle,
        _dispatchFor(value)?.progressReport,
      );
    }
    _callbackOwner?._progressReport = value;
  }

  /// Called synchronously during [write] when the working directory changes.
  ///
  /// Read [pwd] in the callback. OSC 7 reports a URI. OSC 9 and OSC 1337
  /// typically report a path.
  set onPwdChanged(VoidCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._pwdChanged, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnPwdChanged(
        handle,
        _dispatchFor(value)?.pwdChanged,
      );
    }
    _callbackOwner?._pwdChanged = value;
  }

  /// Called when the program starts or ends synchronized output (mode 2026).
  ///
  /// A value of `true` asks the renderer to keep the previous frame visible
  /// while the program updates the screen. A value of `false` lets it draw
  /// the updated screen. The terminal continues to process output throughout.
  ///
  /// Calling [modeSet] directly does not invoke this callback.
  set onRenderHold(ValueSetter<bool>? value) {
    final handle = _callbackHandle(_callbackOwner?._renderHold, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnRenderHold(
        handle,
        _dispatchFor(value)?.renderHold,
      );
    }
    _callbackOwner?._renderHold = value;
  }

  /// Registers a callback after the program performs a full terminal reset.
  ///
  /// Fires synchronously during [write] when the program sends RIS (`ESC c`).
  /// It does not fire for [reset]. Set to null to ignore reset events.
  set onReset(VoidCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._reset, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnReset(handle, _dispatchFor(value)?.reset);
    }
    _callbackOwner?._reset = value;
  }

  /// Called synchronously when the program requests a new text area size
  /// in cells (`CSI 8 ; rows ; columns t`).
  ///
  /// Zero means to keep that dimension. The request leaves the window and
  /// terminal unchanged. Decide whether to honor it before calling [resize].
  /// Set to null to ignore requests.
  set onResizeWindow(ValueSetter<TerminalResizeWindowGrid>? value) {
    final handle = _callbackHandle(_callbackOwner?._resizeWindow, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnResizeWindow(
        handle,
        _dispatchFor(value)?.resizeWindow,
      );
    }
    _callbackOwner?._resizeWindow = value;
  }

  /// Registers a callback for shell integration events reported through
  /// OSC 133.
  ///
  /// Command and error strings are copied and remain valid after the callback
  /// returns. Set to null to ignore these events.
  set onSemanticPrompt(TerminalSemanticPromptCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._semanticPrompt, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnSemanticPrompt(
        handle,
        _dispatchFor(value)?.semanticPrompt,
      );
    }
    _callbackOwner?._semanticPrompt = value;
  }

  /// Registers a callback for XTWINOPS size queries (CSI 14/16/18 t).
  ///
  /// Return a [TerminalSizeInfo] with the current geometry, or null to
  /// silently ignore the query. Fires synchronously during [write].
  set onSize(ValueGetter<TerminalSizeInfo?>? value) {
    final handle = _callbackHandle(_callbackOwner?._size, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnSize(handle, _dispatchFor(value)?.size);
    }
    _callbackOwner?._size = value;
  }

  /// Registers a callback for title changes via OSC 0 or OSC 2.
  ///
  /// Read the new [title] inside the callback. Fires synchronously during
  /// [write].
  set onTitleChanged(VoidCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._titleChanged, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnTitleChanged(
        handle,
        _dispatchFor(value)?.titleChanged,
      );
    }
    _callbackOwner?._titleChanged = value;
  }

  /// Registers a callback for unsupported string sequences.
  ///
  /// Capture must be enabled with [unknownSequenceMaxBytes]. The callback
  /// receives copied, binary-safe content and runs synchronously during
  /// [write] or [writeUntilGround]. Only normally terminated sequences with
  /// unsupported identifiers are reported. Aborted sequences, malformed
  /// recognized commands, and disabled known protocols are ignored. The
  /// callback must not call [write] or [writeUntilGround] for this terminal.
  /// Set to null to ignore captured sequences.
  ///
  /// ```dart
  /// terminal.unknownSequenceMaxBytes = 4096;
  /// terminal.onUnknownSequence = (sequence) {
  ///   if (sequence.tag == TerminalUnknownSequenceTag.apc) {
  ///     inspectApc(sequence.content, truncated: sequence.truncated);
  ///   }
  /// };
  /// ```
  set onUnknownSequence(TerminalUnknownSequenceCallback? value) {
    final handle = _callbackHandle(_callbackOwner?._unknownSequence, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnUnknownSequence(
        handle,
        _dispatchFor(value)?.unknownSequence,
      );
    }
    _callbackOwner?._unknownSequence = value;
  }

  /// Receives bytes to send back to the running program.
  ///
  /// Forward the bytes unchanged to the pseudoterminal. You can keep them
  /// after the callback returns.
  ///
  /// This callback runs synchronously during [write], [writeUntilGround],
  /// [paste], and [resize] when the terminal has data to send. For example,
  /// the program can request a size report or query a mode. Title queries
  /// also require [setTitleReports].
  set onWritePty(ValueSetter<Uint8List>? value) {
    final handle = _callbackHandle(_callbackOwner?._writePty, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnWritePty(
        handle,
        _dispatchFor(value)?.writePty,
      );
    }
    _callbackOwner?._writePty = value;
  }

  /// Registers a callback for XTVERSION queries (CSI > q).
  ///
  /// Return the version string to report (e.g. "myterm 1.0"). Return an empty
  /// string to use the default "libghostty" identifier. Fires synchronously
  /// during [write].
  set onXtversion(ValueGetter<String>? value) {
    final handle = _callbackHandle(_callbackOwner?._xtversion, value);
    if (handle != null) {
      bindings.terminal.terminalSetOnXtversion(
        handle,
        _dispatchFor(value)?.xtversion,
      );
    }
    _callbackOwner?._xtversion = value;
  }

  /// Current 256-color palette with any active OSC 4 overrides applied.
  ///
  /// Always returns a 256-element list (the built-in default palette is used
  /// as a baseline).
  List<RgbColor> get palette {
    return bindings.terminal.terminalGetColorPalette(_requireHandle());
  }

  /// Sets the default 256-color palette, or resets to built-in defaults if
  /// null.
  ///
  /// Only updates indices that have not been overridden by OSC 4. Per-index
  /// OSC overrides are preserved.
  ///
  /// Throws [ArgumentError] when [colors] is non-null and does not contain
  /// exactly 256 entries.
  set palette(List<RgbColor>? colors) {
    bindings.terminal.terminalSetColorPalette(_mutatingHandle(), colors);
    _scheduleAppearanceNotification();
  }

  /// Default 256-color palette, ignoring any OSC 4 overrides.
  List<RgbColor> get paletteDefault {
    return bindings.terminal.terminalGetColorPaletteDefault(_requireHandle());
  }

  /// Current working directory as reported by OSC 7.
  ///
  /// The terminal stores the bytes reported by OSC 7, OSC 9, or OSC 1337
  /// without parsing them. OSC 7 values are therefore raw URIs, while the
  /// other forms are typically paths. The returned string is a Dart-owned
  /// snapshot and remains valid after subsequent terminal operations.
  String get pwd => bindings.terminal.terminalGetPwd(_requireHandle());

  /// Sets the working directory, or clears it if null.
  set pwd(String? value) {
    bindings.terminal.terminalSetPwd(_mutatingHandle(), value);
  }

  /// Controls whether a resize can pull rows from scrollback into the active
  /// grid.
  ///
  /// Set null to restore libghostty's default, which is true. Set false when
  /// the PTY keeps its own screen buffer without scrollback.
  set resizePullScrollback(bool? value) {
    bindings.terminal.terminalSetResizePullScrollback(
      _mutatingHandle(),
      value: value,
    );
  }

  /// Maximum bytes retained for scrollback, or null when unlimited.
  ///
  /// This limit and [scrollbackMaxLines] apply together. Ghostty prunes when
  /// either limit is reached, at page granularity.
  int? get scrollbackMaxBytes {
    return bindings.terminal.terminalGetScrollbackMaxBytes(_requireHandle());
  }

  /// Sets the maximum bytes retained for scrollback.
  ///
  /// Set to null for no byte limit or zero to clear retained history and
  /// disable scrollback by bytes.
  set scrollbackMaxBytes(int? value) {
    _checkLimit(value, scrollback: true);
    bindings.terminal.terminalSetScrollbackMaxBytes(_mutatingHandle(), value);
    _notifyContentChanged();
  }

  /// Maximum physical lines retained for scrollback, or null when unlimited.
  ///
  /// This limit and [scrollbackMaxBytes] apply together. Ghostty prunes when
  /// either limit is reached, at page granularity.
  int? get scrollbackMaxLines {
    return bindings.terminal.terminalGetScrollbackMaxLines(_requireHandle());
  }

  /// Sets the maximum physical lines retained for scrollback.
  ///
  /// Set to null for no line limit or zero to clear retained history and
  /// disable scrollback by lines.
  set scrollbackMaxLines(int? value) {
    _checkLimit(value, scrollback: true);
    bindings.terminal.terminalSetScrollbackMaxLines(_mutatingHandle(), value);
    _notifyContentChanged();
  }

  /// Number of rows in the scrollback buffer (excluding the active grid).
  int get scrollbackRows =>
      bindings.terminal.terminalGetScrollbackRows(_requireHandle());

  /// Scrollbar position and dimensions for rendering a scrollbar widget.
  ///
  /// The total is maintained incrementally and the viewport offset is cached.
  /// The first read after moving the viewport to an arbitrary non-row position
  /// may traverse the scrollback page list to compute the offset, after which
  /// it is cached again.
  ///
  /// There is no scroll-state notification. Callers building scrollbars should
  /// poll this once per frame or per write batch and diff the result.
  Scrollbar get scrollbar =>
      bindings.terminal.terminalGetScrollbar(_requireHandle());

  /// Active selection on the terminal screen, or null when none is active.
  ///
  /// Getting returns an untracked snapshot. Setting installs a copy as
  /// terminal-owned tracked state. Set null to clear the active selection.
  Selection? get selection {
    final raw = bindings.selection.terminalGetSelection(_requireHandle());
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Sets the active selection on the terminal screen.
  ///
  /// Assigning a selection installs a terminal-owned copy of its endpoints
  /// and invalidates the original references. Read [selection] again to
  /// obtain fresh endpoints.
  /// Assign null to clear the active selection. Non-null selections must belong
  /// to this terminal.
  set selection(Selection? value) {
    final raw = _checkedSelection(value);
    bindings.selection.terminalSetSelection(_mutatingHandle(), raw);
    notifyListeners();
  }

  /// Sets the terminfo name used to answer XTGETTCAP `TN` queries.
  ///
  /// The name is copied by libghostty. Set to null or an empty string to
  /// leave `TN` queries unanswered. Names longer than 128 UTF-8 bytes throw
  /// [InvalidValueException].
  set terminfoName(String? value) {
    bindings.terminal.terminalSetTerminfoName(_mutatingHandle(), value);
  }

  /// Terminal title as set by OSC 0 or OSC 2 sequences.
  ///
  /// The returned string is a Dart-owned snapshot and remains valid after
  /// subsequent terminal operations.
  String get title => bindings.terminal.terminalGetTitle(_requireHandle());

  /// Sets the terminal title, or clears it if null.
  set title(String? value) {
    bindings.terminal.terminalSetTitle(_mutatingHandle(), value);
  }

  /// Total number of rows: active grid rows plus scrollback rows.
  int get totalRows => bindings.terminal.terminalGetTotalRows(_requireHandle());

  /// Maximum bytes captured for unsupported string sequences.
  ///
  /// Set to null or zero to disable capture. The limit applies to sequence
  /// content. The callback reports truncation when the limit is exceeded or
  /// the complete content cannot be allocated.
  set unknownSequenceMaxBytes(int? value) {
    _checkLimit(value);
    bindings.terminal.terminalSetUnknownSequenceMaxBytes(
      _mutatingHandle(),
      value,
    );
  }

  /// Total terminal width in pixels (cols * cell width).
  int get widthPx => bindings.terminal.terminalGetWidthPx(_requireHandle());

  /// Sets DECRQCRA checksum calculation flags and the default used after a
  /// full terminal reset.
  ///
  /// The value must be between 0 and 31. Set null to restore the DEC default.
  set xtChecksumExtension(int? value) {
    if (value != null && (value < 0 || value > 31)) {
      throw RangeError.range(value, 0, 31, 'value');
    }
    bindings.terminal.terminalSetXtChecksumExtension(_mutatingHandle(), value);
  }

  /// Enables or disables DECRQCRA checksum replies.
  ///
  /// Checksum replies are disabled by default because a program could use
  /// them to read screen contents.
  set xtChecksumReport(bool enabled) {
    bindings.terminal.terminalSetXtChecksumReport(
      _mutatingHandle(),
      enabled: enabled,
    );
  }

  LibGhosttyHandle? get _handleOrNull => _disposed ? null : _handle;

  /// Compresses eligible scrollback storage without changing terminal data.
  ///
  /// The default mode compresses a limited amount of history per call.
  /// If the result is [TerminalCompressionResult.pending], schedule another
  /// call when idle, provided [compressionActivity] has not changed.
  /// Full compression can pause the caller for large histories.
  ///
  /// Compression leaves the content unchanged and does not notify listeners.
  /// It invalidates existing [GridRef] and [KittyGraphics] references.
  /// Wait for terminal callbacks to finish before calling [compress].
  /// Stop if the result is [TerminalCompressionResult.unsupported].
  ///
  /// Capture the activity when scheduling the first idle callback. Cancel
  /// any pending callback before disposing the terminal.
  ///
  /// ```dart
  /// final activity = terminal.compressionActivity;
  /// void compressWhenIdle() {
  ///   if (terminal.compressionActivity != activity) return;
  ///   if (terminal.compress() == .pending) scheduleIdle(compressWhenIdle);
  /// }
  /// scheduleIdle(compressWhenIdle);
  /// ```
  TerminalCompressionResult compress({
    TerminalCompressionMode mode = .incremental,
  }) {
    final handle = _requireExclusiveHandle();
    _generation++;
    return bindings.terminal.terminalCompress(handle, mode);
  }

  /// Releases the native terminal handle and clears registered callbacks.
  ///
  /// Throws [StateError] during a write, resize, reset, paste, or continuation
  /// callback. Repeated calls are safe. Operations that need the native
  /// terminal throw [StateError] after disposal.
  @override
  void dispose() {
    if (_disposed) return;
    bindings.terminal.terminalFree(_requireExclusiveHandle());
    _callbackOwner = null;
    _finalizer.detach(this);
    _disposed = true;
    super.dispose();
  }

  /// Encodes the complete terminal state into a portable snapshot.
  ///
  /// Returns a new, mutable byte list owned by the caller. Later calls to
  /// [encodeSnapshot] and [dispose] do not change the returned bytes.
  ///
  /// The snapshot includes screen contents, scrollback, terminal modes, and
  /// any tracked unfinished VT input. Encoding unfinished input requires
  /// [continuationMaxBytes] to have been enabled before that input was written.
  /// Do not mutate the terminal concurrently with this call.
  Uint8List encodeSnapshot() {
    return bindings.snapshot.snapshotEncode(_requireExclusiveHandle());
  }

  /// Formats an explicit or active selection.
  ///
  /// When [selection] is null, the terminal's active selection is used. Returns
  /// null if no active selection exists.
  String? formatSelection({
    FormatterFormat format = .plain,
    bool unwrap = false,
    bool trim = false,
    Selection? selection,
  }) {
    final terminal = _requireHandle();
    final selected =
        _checkedSelection(selection) ??
        bindings.selection.terminalGetSelection(terminal);
    if (selected == null) return null;
    final formatter = bindings.formatter.formatterTerminalNew(
      terminal,
      format,
      unwrap: unwrap,
      trim: trim,
    );
    try {
      bindings.formatter.formatterSetSelection(formatter, selected);
      return bindings.formatter.formatterFormat(formatter);
    } finally {
      bindings.formatter.formatterFree(formatter);
    }
  }

  /// Queries whether the given terminal [mode] is currently enabled.
  bool modeGet(TerminalMode mode) {
    return bindings.terminal.terminalModeGet(_requireHandle(), mode.value);
  }

  /// Enables or disables [mode] and schedules a listener notification.
  ///
  /// Turning off synchronized output notifies terminal listeners immediately
  /// so they can draw the completed frame before the next write. Other mode
  /// changes share a notification in a microtask.
  ///
  /// This method never calls [onRenderHold].
  void modeSet(TerminalMode mode, {required bool value}) {
    final releaseHold =
        !value && mode == const TerminalMode.syncOutput() && modeGet(mode);
    bindings.terminal.terminalModeSet(
      _mutatingHandle(),
      mode.value,
      value: value,
    );
    if (releaseHold) {
      notifyListeners();
      return;
    }
    _scheduleAppearanceNotification();
  }

  /// Sets the current and reset-default value of the given terminal [mode].
  ///
  /// Some transition or mirrored modes cannot be configured as reset defaults
  /// and throw [InvalidValueException].
  void modeSetDefault(TerminalMode mode, {required bool value}) {
    final changed = modeGet(mode) != value;
    bindings.terminal.terminalModeSetDefault(
      _mutatingHandle(),
      mode.value,
      value: value,
    );
    if (changed) _scheduleAppearanceNotification();
  }

  /// Pastes [request] according to the terminal's clipboard and text modes.
  ///
  /// Returns whether text or a paste event was written through [onWritePty].
  /// Returns false when no event or non-empty supported text was written.
  ///
  /// Clipboard events advertise the available formats and defer requests
  /// for their contents to [onClipboardRead]. Otherwise Ghostty selects a
  /// supported text format, checks the text, replaces unsafe control bytes,
  /// and adds bracketed paste markers when the program requests them.
  ///
  /// Throws [IoException] if the reader returns false or [RejectedException]
  /// if the text fails the safety check. Set [PasteRequest.allowUnsafe] only
  /// after the user approves the text.
  ///
  /// Reader and output callback exceptions are rethrown after the native call.
  /// A reader failure or safety rejection writes no paste payload. Output
  /// callback failures can occur after output has already been delivered.
  bool paste(PasteRequest request) {
    final handle = _mutatingHandle();
    _activeCalls++;
    final bool written;
    try {
      written = bindings.terminal.terminalPaste(handle, request);
    } finally {
      _generation++;
      _activeCalls--;
    }
    if (written) notifyListeners();
    return written;
  }

  /// Clears the screen and scrollback and restores the default modes and
  /// scrolling region without changing the grid size.
  ///
  /// This full reset (RIS) notifies listeners synchronously.
  void reset() => _changeContent(bindings.terminal.terminalReset);

  /// Resizes the terminal grid to the given cell dimensions.
  ///
  /// With autowrap enabled, text on the primary screen reflows to fit.
  /// The alternate screen keeps its existing line breaks. Resizing ends
  /// synchronized output and sends a size report through [onWritePty] if
  /// mode 2048 is enabled.
  ///
  /// [cellWidthPx] and [cellHeightPx] set the pixel dimensions per cell,
  /// used to compute [widthPx] and [heightPx] and to respond to pixel-based
  /// size queries. Notifies listeners synchronously after the resize completes.
  ///
  /// Throws [RangeError] if either grid dimension is outside 1 to 65535
  /// or either resulting pixel dimension exceeds an unsigned 32-bit value.
  /// Throws [OutOfMemoryException] if reflow allocation fails.
  /// If an effect callback throws, the resize completes and listeners are
  /// notified before the exception is rethrown.
  void resize({
    required int cols,
    required int rows,
    int cellWidthPx = 0,
    int cellHeightPx = 0,
  }) {
    RangeError.checkValueInInterval(cols, 1, 0xffff, 'cols');
    RangeError.checkValueInInterval(rows, 1, 0xffff, 'rows');
    RangeError.checkValueInInterval(
      cellWidthPx,
      0,
      0xffffffff ~/ cols,
      'cellWidthPx',
    );
    RangeError.checkValueInInterval(
      cellHeightPx,
      0,
      0xffffffff ~/ rows,
      'cellHeightPx',
    );
    _changeContent(
      (handle) => bindings.terminal.terminalResize(
        handle,
        cols,
        rows,
        cellWidthPx,
        cellHeightPx,
      ),
    );
  }

  /// Scrolls the viewport to the bottom (active area).
  void scrollToBottom() {
    _scrollViewport(.bottom, 0);
  }

  /// Scrolls between retained shell prompts relative to the viewport top.
  ///
  /// Negative [delta] values move toward older prompts and positive values move
  /// toward newer prompts. Zero leaves the viewport unchanged. Counts outside
  /// the target's signed integer range are clamped without changing direction.
  ///
  /// Requires OSC 133 semantic prompt markers from the shell. If fewer prompts
  /// remain than requested, this moves to the last matching prompt, clamped to
  /// the active area. Moving forward through a final prompt continuation can
  /// scroll to the active area even when there is no newer prompt.
  ///
  /// Returns true only when the viewport offset changes.
  bool scrollToPrompt(int delta) => _scrollViewport(.deltaPrompt, delta);

  /// Scrolls the viewport to an absolute row in the scrollable area.
  ///
  /// Row zero is the top of scrollback. The requested row becomes the first
  /// visible viewport row and is clamped so the viewport never scrolls beyond
  /// the active area. If the terminal has no scrollback, for example when the
  /// alternate screen is active, the viewport remains on the active area.
  ///
  /// This uses the same row space as [Scrollbar.offset], so a scrollbar value
  /// can be passed here to restore that viewport position.
  void scrollToRow(int row) {
    RangeError.checkNotNegative(row, 'row');
    _scrollViewport(.row, has32BitSize ? row.clamp(0, 0xffffffff) : row);
  }

  /// Scrolls the viewport to the top of the scrollback history.
  void scrollToTop() {
    _scrollViewport(.top, 0);
  }

  /// Scrolls the viewport by [delta] rows. Positive values scroll down
  /// (toward the active area), negative values scroll up (toward history).
  void scrollViewport(int delta) {
    _scrollViewport(
      .delta,
      has32BitSize ? delta.clamp(-0x7fffffff, 0x7fffffff) : delta,
    );
  }

  /// Derives a selection snapshot covering all selectable terminal content.
  ///
  /// The returned selection is not installed as the terminal's active
  /// selection. Assign it to [selection] to make it active.
  Selection? selectAll() {
    final raw = bindings.selection.terminalSelectAll(_requireHandle());
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Derives a line selection snapshot under [ref].
  ///
  /// The returned selection is not installed as the terminal's active
  /// selection. Assign it to [selection] to make it active.
  Selection? selectLine(
    GridRef ref, {
    List<int>? whitespace,
    bool semanticPromptBoundary = false,
  }) {
    final raw = bindings.selection.terminalSelectLine(
      _requireHandle(),
      _checkedRef(ref),
      whitespace: whitespace,
      semanticPromptBoundary: semanticPromptBoundary,
    );
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Derives a semantic command-output selection snapshot under [ref].
  ///
  /// The returned selection is not installed as the terminal's active
  /// selection. Assign it to [selection] to make it active.
  Selection? selectOutput(GridRef ref) {
    final raw = bindings.selection.terminalSelectOutput(
      _requireHandle(),
      _checkedRef(ref),
    );
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Derives a word selection snapshot under [ref].
  ///
  /// The returned selection is not installed as the terminal's active
  /// selection. Assign it to [selection] to make it active.
  Selection? selectWord(GridRef ref, {List<int>? boundaryCodepoints}) {
    final raw = bindings.selection.terminalSelectWord(
      _requireHandle(),
      _checkedRef(ref),
      boundaryCodepoints: boundaryCodepoints,
    );
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Derives the nearest word selection snapshot between two grid references.
  ///
  /// The returned selection is not installed as the terminal's active
  /// selection. Assign it to [selection] to make it active.
  Selection? selectWordBetween(
    GridRef start,
    GridRef end, {
    List<int>? boundaryCodepoints,
  }) {
    final raw = bindings.selection.terminalSelectWordBetween(
      _requireHandle(),
      _checkedRef(start, 'start'),
      _checkedRef(end, 'end'),
      boundaryCodepoints: boundaryCodepoints,
    );
    return raw == null ? null : Selection._fromRaw(this, raw);
  }

  /// Sets the maximum bytes the APC handler will buffer for all protocols.
  ///
  /// This replaces protocol-specific overrides. Pass null to remove all
  /// overrides and use the built-in defaults.
  void setApcBufferLimit(int? bytes) {
    _checkLimit(bytes);
    bindings.terminal.terminalSetApcBufferLimit(_mutatingHandle(), bytes);
  }

  /// Enables or disables Glyph Protocol APC handling.
  void setGlyphProtocol({required bool enabled}) {
    bindings.terminal.terminalSetGlyphProtocol(
      _mutatingHandle(),
      enabled: enabled,
    );
  }

  /// Sets the maximum bytes the APC handler will buffer for Kitty graphics
  /// protocol data.
  ///
  /// This overrides the general APC buffer limit for Kitty graphics payloads.
  /// Pass null to remove the Kitty-specific override and use the built-in
  /// Kitty graphics default.
  void setKittyApcBufferLimit(int? bytes) {
    _checkLimit(bytes);
    bindings.terminal.terminalSetKittyApcBufferLimit(_mutatingHandle(), bytes);
  }

  /// Enables or disables the file medium for Kitty image loading.
  ///
  /// Throws [UnsupportedException] if the build lacks Kitty graphics.
  void setKittyFileMedium({required bool enabled}) {
    bindings.terminal.terminalSetKittyImageMediumFile(
      _mutatingHandle(),
      enabled: enabled,
    );
  }

  /// Enables or disables the shared memory medium for Kitty image loading.
  ///
  /// Throws [UnsupportedException] if the build lacks Kitty graphics.
  void setKittySharedMemMedium({required bool enabled}) {
    bindings.terminal.terminalSetKittyImageMediumSharedMem(
      _mutatingHandle(),
      enabled: enabled,
    );
  }

  /// Restricts Kitty temporary-file image loading to [directory].
  ///
  /// Passing null disables the medium. An empty directory remains a value and
  /// does not disable it. The directory is copied, so callers do not need to
  /// retain the string. Throws [OutOfMemoryException] when the directory
  /// exceeds the native path capacity.
  ///
  /// ```dart
  /// terminal.setKittyTempFileDirectory('/tmp/terminal-images');
  /// ```
  ///
  /// Throws [UnsupportedException] if the build lacks Kitty graphics.
  void setKittyTempFileDirectory(String? directory) {
    bindings.terminal.terminalSetKittyImageMediumTempFile(
      _mutatingHandle(),
      directory,
    );
  }

  /// Enables or disables title reports in response to `CSI 21 t` queries.
  ///
  /// When enabled, the response containing the current title is sent through
  /// [onWritePty]. This is disabled by default because a program can set a
  /// title, query it, and inject the response into the PTY input stream.
  /// Enable it only for trusted terminal workloads.
  ///
  /// This setting is independent of [onTitleChanged], which observes title
  /// changes made by OSC 0 or OSC 2.
  void setTitleReports({required bool enabled}) {
    bindings.terminal.terminalSetTitleReport(
      _mutatingHandle(),
      enabled: enabled,
    );
  }

  /// Advances playing Kitty animations by at most one displayed frame.
  ///
  /// Pass a nonnegative [elapsed] time from the same monotonic clock for
  /// the lifetime of the terminal. The return value is the absolute time
  /// of the next frame on that clock, or null if nothing is playing or
  /// Kitty graphics are unavailable. Times have millisecond precision.
  ///
  /// Call once when preparing a frame after output and at the returned
  /// deadline. Look up [KittyImage] handles again after every tick. The
  /// grid, selections and [KittyGraphics] remain valid. When the displayed
  /// pixels change, listeners are notified in a microtask.
  Duration? tickKittyAnimations(Duration elapsed) {
    if (elapsed.isNegative) {
      throw RangeError.value(elapsed.inMicroseconds, 'elapsed');
    }
    final kitty = bindings.kittyGraphics;
    final graphics = kitty.kittyGraphicsGet(_requireHandle());
    if (graphics == null) return null;
    final previous = hasListeners
        ? kitty.kittyGraphicsGetGeneration(graphics)
        : null;
    final next = kitty.kittyGraphicsAnimationTick(
      graphics,
      elapsed.inMilliseconds,
    );
    _imageTick++;
    if (previous != null &&
        previous != kitty.kittyGraphicsGetGeneration(graphics)) {
      _scheduleAppearanceNotification();
    }
    return next == null ? null : Duration(milliseconds: next);
  }

  /// Processes [data] as output from the running program.
  ///
  /// You can split UTF-8 characters and escape sequences across writes.
  /// Malformed input is logged internally. Queries that require a reply are
  /// ignored unless you set [onWritePty].
  ///
  /// Callbacks run during processing and must not call [write] or
  /// [writeUntilGround] on this terminal. Listeners run synchronously after
  /// processing finishes. If callbacks throw, the first error is rethrown
  /// with its original stack trace after listeners run.
  ///
  /// ```dart
  /// terminal.write(utf8.encode('Hello\r\n'));
  /// ```
  void write(Uint8List data) {
    _write(data, untilGround: false);
  }

  /// Writes the replay-safe continuation to [writer].
  ///
  /// The continuation is the exact byte suffix needed to reconstruct
  /// unfinished VT or UTF-8 input. [writer] is called synchronously and may
  /// receive more than one non-empty chunk. Return `true` only after the
  /// complete chunk has been accepted. Returning `false` aborts the operation
  /// with [IoException]. The callback must not call operations on this
  /// terminal, and this method must be serialized with [write] and other
  /// terminal operations.
  ///
  /// Throws [InvalidValueException] when tracking is disabled or the current
  /// unfinished input cannot be reconstructed, [IoException] when [writer]
  /// rejects a chunk, and [LimitExceededException] when output accounting
  /// overflows. If [writer] throws, that exception is rethrown after the C
  /// operation completes.
  void writeContinuation(ContinuationWriter writer) {
    final handle = _requireExclusiveHandle();
    _writingContinuation = true;
    try {
      bindings.terminal.terminalContinuationWrite(handle, writer);
    } finally {
      _writingContinuation = false;
    }
  }

  /// Processes [data] until the parser finishes the current sequence.
  ///
  /// Returns the number of bytes consumed, or zero if [isVtGround] was
  /// already true. The remaining bytes are left for the caller to process.
  /// Returns null if the parser needs more data after consuming all bytes.
  ///
  /// Callbacks and listeners follow the same rules as [write].
  ///
  /// ```dart
  /// final consumed = terminal.writeUntilGround(data);
  /// if (consumed != null) {
  ///   handleGroundBoundary();
  ///   terminal.write(Uint8List.sublistView(data, consumed));
  /// }
  /// ```
  int? writeUntilGround(Uint8List data) => _write(data, untilGround: true);

  // Validate every assignment, even when the dispatcher stays installed.
  LibGhosttyHandle? _callbackHandle(Function? previous, Function? next) {
    final handle = _mutatingHandle();
    return (previous == null) == (next == null) ? null : handle;
  }

  void _changeContent(void Function(LibGhosttyHandle) operation) {
    final handle = _mutatingHandle();
    _activeCalls++;
    try {
      operation(handle);
    } on Object catch (error, stackTrace) {
      _activeCalls--;
      _contentChangeFailed(error, stackTrace);
    }
    _activeCalls--;
    _finishContentChange();
  }

  // Detached handles can outlive their terminal. While attached they still
  // access its storage, even when the C function takes only the child handle.
  void _checkAccess() {
    if (_writingContinuation) {
      throw StateError('Cannot use the terminal from its continuation writer');
    }
  }

  RawGridRef _checkedRef(GridRef ref, [String name = 'ref']) {
    if (!identical(ref._terminal, this)) {
      throw ArgumentError.value(ref, name, 'must belong to this terminal');
    }
    return ref._value;
  }

  RawSelection? _checkedSelection(Selection? selection) {
    if (selection == null) return null;
    if (!identical(selection.start._terminal, this)) {
      throw ArgumentError.value(
        selection,
        'selection',
        'must belong to this terminal',
      );
    }
    return selection._raw;
  }

  void _checkGeneration(int generation) {
    _requireHandle();
    if (generation != _generation) {
      throw StateError('Terminal data has been invalidated by a mutation');
    }
  }

  Never _contentChangeFailed(Object error, StackTrace stackTrace) {
    try {
      _finishContentChange();
    } finally {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  // A first registration creates the owner before the setter stores its
  // handler. Clearing an unset callback leaves the owner unallocated.
  WeakReference<Terminal>? _dispatchFor(Function? value) {
    if (value == null) return null;
    return (_callbackOwner ??= _TerminalCallbacks(this))._dispatch;
  }

  // References obtained in a callback may already be stale. Invalidate them
  // before notifying listeners, which may themselves write.
  void _finishContentChange() {
    _generation++;
    _notifyContentChanged();
  }

  // Ghostty borrows expire at the next mutating call, including terminal_set
  // options that leave the screen unchanged. Validate borrowed inputs first.
  LibGhosttyHandle _mutatingHandle() {
    final handle = _requireHandle();
    _generation++;
    return handle;
  }

  void _notifyContentChanged() {
    _contentRevision++;
    if (hasListeners) notifyListeners();
  }

  void _notifySearchSelectionChanged() {
    // Selecting a match can scroll the viewport.
    _generation++;
    notifyListeners();
  }

  LibGhosttyHandle _requireExclusiveHandle() {
    if (_writing || _activeCalls != 0) {
      throw StateError('This operation requires an idle terminal');
    }
    return _requireHandle();
  }

  LibGhosttyHandle _requireHandle() {
    if (_disposed) throw StateError('Terminal has been disposed');
    _checkAccess();
    return _handle;
  }

  // Coalesce changes to multiple defaults in one notification.
  void _scheduleAppearanceNotification() {
    if (_appearanceNotificationPending || !hasListeners) return;
    _appearanceNotificationPending = true;
    scheduleMicrotask(() {
      _appearanceNotificationPending = false;
      if (!_disposed) notifyListeners();
    });
  }

  bool _scrollViewport(TerminalScrollViewportTag target, int value) {
    final handle = _requireHandle();
    if (value == 0 && (target == .delta || target == .deltaPrompt)) {
      return false;
    }
    final previous = bindings.terminal.terminalGetScrollbar(handle).offset;
    bindings.terminal.terminalScrollViewport(handle, target, value);
    if (bindings.terminal.terminalGetScrollbar(handle).offset == previous) {
      return false;
    }
    _generation++;
    notifyListeners();
    return true;
  }

  int? _write(Uint8List data, {required bool untilGround}) {
    final handle = _requireHandle();
    if (_writing) {
      throw StateError('Cannot write recursively to the same terminal');
    }
    _writing = true;
    _generation++;
    int? consumed;
    try {
      if (untilGround) {
        consumed = bindings.terminal.terminalWriteUntilGround(handle, data);
      } else {
        bindings.terminal.terminalVtWrite(handle, data);
      }
    } on Object catch (error, stackTrace) {
      _writing = false;
      _contentChangeFailed(error, stackTrace);
    }
    _writing = false;
    _finishContentChange();
    return consumed;
  }

  static void _checkLimit(int? value, {bool scrollback = false}) {
    if (value == null) return;
    if (has32BitSize) {
      final max = scrollback ? 0xfffffffe : 0xffffffff;
      RangeError.checkValueInInterval(value, 0, max, 'value');
    } else {
      RangeError.checkNotNegative(value, 'value');
    }
  }
}
