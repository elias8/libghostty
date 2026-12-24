part of 'terminal.dart';

/// Restores a [Terminal] from bytes produced by [Terminal.encodeSnapshot].
///
/// The decoder copies the bytes, so you can reuse the original buffer.
/// Each decoder supports one of two approaches.
///
/// * Call [decode] to load the entire snapshot before displaying it.
/// * Call [ready] to display the active screen first. Then call [next] until
///   it returns null to load scrollback and Kitty images.
///
/// Dispose the decoder when you finish. You own the returned terminal and
/// can keep using it after disposing the decoder. For incremental loading,
/// keep the terminal alive until loading ends or you dispose the decoder.
///
/// After a decoding error, you can still read [primaryHistoryRows] and
/// [alternateHistoryRows] if available. Use a new decoder to try again.
final class SnapshotDecoder(
  Uint8List bytes, {
  int? maxContinuationBytes,
  bool retainContinuation = false,
  bool compressHistory = false,
}) {
  static final _finalizer = Finalizer(bindings.snapshot.snapshotDecoderFree);

  final LibGhosttyHandle _handle = bindings.snapshot.snapshotDecoderNew(
    bytes,
    maxContinuationBytes: maxContinuationBytes == null
        ? null
        : RangeError.checkValueInInterval(
            maxContinuationBytes,
            0,
            0xffffffff,
            'maxContinuationBytes',
          ),
    retainContinuation: retainContinuation,
    compressHistory: compressHistory,
  );
  var _state = _SnapshotDecoderState.initial;
  Terminal? _terminal;
  ({int? primary, int? alternate})? _failedHistoryRows;

  /// Creates a decoder over an owned copy of [bytes].
  ///
  /// [maxContinuationBytes] limits unfinished VT input accepted from the
  /// snapshot. It must fit an unsigned 32-bit integer so the behavior is
  /// portable to WebAssembly. When null, libghostty's default limit is used.
  /// Set [retainContinuation] to keep continuation tracking enabled on the
  /// restored terminal. Set [compressHistory] to compress each scrollback
  /// page as it is restored during incremental decoding.
  this {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Declared alternate-screen history rows, or null when unavailable.
  int? get alternateHistoryRows => _historyRows(.alternate);

  /// Whether scrollback history is compressed while it is restored.
  bool get compressHistory {
    return bindings.snapshot.snapshotDecoderCompressHistory(_requireHandle());
  }

  /// Declared primary-screen history rows, or null before they are available.
  int? get primaryHistoryRows => _historyRows(.primary);

  /// Whether restored terminals retain continuation tracking.
  bool get retainContinuation {
    return bindings.snapshot.snapshotDecoderRetainContinuation(
      _requireHandle(),
    );
  }

  /// Number of source bytes consumed by the decoder.
  ///
  /// After successful completion, this points to the first byte following the
  /// snapshot and therefore permits snapshots embedded in a larger buffer.
  int get sourceOffset {
    return bindings.snapshot.snapshotDecoderSourceOffset(_requireHandle());
  }

  /// Decodes and validates the complete snapshot in one call.
  ///
  /// The returned terminal is caller-owned and remains valid after this
  /// decoder is disposed.
  Terminal decode() {
    _requireInitial('decode');
    try {
      final terminal = Terminal._fromHandle(
        bindings.snapshot.snapshotDecoderDecode(_handle),
      );
      _state = _SnapshotDecoderState.complete;
      return terminal;
    } catch (_) {
      _fail();
      rethrow;
    }
  }

  /// Releases decoder resources and its owned source-byte copy.
  ///
  /// Any terminal already returned by [decode] or [ready] remains usable.
  void dispose() {
    if (_state == _SnapshotDecoderState.disposed) return;
    if (_state != _SnapshotDecoderState.failed) _releaseHandle();
    _terminal = null;
    _failedHistoryRows = null;
    _state = _SnapshotDecoderState.disposed;
  }

  /// Restores one history page or Kitty image frame.
  ///
  /// Each successful step notifies listeners on the terminal returned by
  /// [ready] synchronously and returns the progress for that step. Returns
  /// null when the decoder confirms the end of the snapshot.
  ///
  /// Look up [GridRef] and [KittyGraphics] references again after each
  /// step, including the step that first returns null. Wait for terminal
  /// callbacks to finish before calling [next].
  ///
  /// Throws [StateError] if you start incremental loading without calling
  /// [ready] or dispose the terminal before loading finishes.
  SnapshotProgress? next() {
    final state = _state;
    if (state == _SnapshotDecoderState.complete) return null;
    if (state != _SnapshotDecoderState.ready) {
      throw StateError('ready() must be called before next()');
    }
    final terminal = _terminal!;
    if (terminal._disposed) {
      throw StateError('The terminal returned by ready() has been disposed');
    }
    final SnapshotProgress? progress;
    try {
      terminal._generation++;
      progress = bindings.snapshot.snapshotDecoderNext(_handle);
    } catch (_) {
      _fail();
      rethrow;
    }
    if (progress == null) {
      _terminal = null;
      _state = _SnapshotDecoderState.complete;
    } else {
      terminal._notifyContentChanged();
    }
    return progress;
  }

  /// Restores the active screen so you can display it immediately.
  ///
  /// Call [next] until it returns null. If a later step fails, you can keep
  /// using the partially restored terminal.
  Terminal ready() {
    _requireInitial('ready');
    try {
      final terminal = Terminal._fromHandle(
        bindings.snapshot.snapshotDecoderReady(_handle),
      );
      _terminal = terminal;
      _state = _SnapshotDecoderState.ready;
      return terminal;
    } catch (_) {
      _fail();
      rethrow;
    }
  }

  void _fail() {
    _state = _SnapshotDecoderState.failed;
    _terminal = null;
    try {
      final snapshot = bindings.snapshot;
      _failedHistoryRows = (
        primary: snapshot.snapshotDecoderHistoryRows(_handle, .primary),
        alternate: snapshot.snapshotDecoderHistoryRows(_handle, .alternate),
      );
    } on Object {
      // A metadata read must not replace the original decoding error.
    } finally {
      _releaseHandle();
    }
  }

  int? _historyRows(TerminalScreen screen) {
    if (_state == _SnapshotDecoderState.failed) {
      return screen == .primary
          ? _failedHistoryRows?.primary
          : _failedHistoryRows?.alternate;
    }
    return bindings.snapshot.snapshotDecoderHistoryRows(
      _requireHandle(),
      screen,
    );
  }

  void _releaseHandle() {
    bindings.snapshot.snapshotDecoderFree(_handle);
    _finalizer.detach(this);
  }

  LibGhosttyHandle _requireHandle() {
    return switch (_state) {
      _SnapshotDecoderState.failed => throw StateError(
        'SnapshotDecoder cannot be used after a decoding failure',
      ),
      _SnapshotDecoderState.disposed => throw StateError(
        'SnapshotDecoder has been disposed',
      ),
      _ => _handle,
    };
  }

  void _requireInitial(String operation) {
    _requireHandle();
    if (_state != _SnapshotDecoderState.initial) {
      throw StateError('$operation() requires a new SnapshotDecoder');
    }
  }
}

enum _SnapshotDecoderState() {
  initial,
  ready,
  complete,
  failed,
  disposed,
}
