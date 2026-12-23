import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../generated/libghostty.g.dart' as native;
import '../../generated/libghostty_enums.g.dart';
import '../../types/snapshot_progress.dart';
import '../native_scratch.dart';
import '../result_helpers.dart';
import '../types.dart';
import 'snapshot.dart';

final class FfiSnapshotBindings() implements SnapshotBindings {
  final Map<int, Pointer<Uint8>> _sources = {};
  static final _progress = ScratchBuffer(terminalScratch, _ProgressScratch.new);

  @override
  LibGhosttyHandle snapshotDecoderDecode(LibGhosttyHandle decoder) {
    final terminal = _decodeTerminal(decoder, ready: false);
    _releaseSource(decoder);
    return terminal;
  }

  @override
  void snapshotDecoderFree(LibGhosttyHandle decoder) {
    native.ghostty_snapshot_decoder_free(Pointer.fromAddress(decoder.value));
    _releaseSource(decoder);
  }

  // Keep the source alive until decoding finishes or the decoder is freed.
  void _releaseSource(LibGhosttyHandle decoder) {
    final source = _sources.remove(decoder.value);
    if (source != null) calloc.free(source);
  }

  @override
  int? snapshotDecoderHistoryRows(
    LibGhosttyHandle decoder,
    TerminalScreen screen,
  ) => _getOptionalUint64(
    decoder,
    screen == .primary ? .historyRowsPrimary : .historyRowsAlternate,
  );

  @override
  LibGhosttyHandle snapshotDecoderNew(
    Uint8List bytes, {
    int? maxContinuationBytes,
    bool retainContinuation = false,
    bool compressHistory = false,
  }) {
    final allocationLength = bytes.isEmpty ? 1 : bytes.length;
    final source = calloc<Uint8>(allocationLength);
    LibGhosttyHandle? handle;
    try {
      source.asTypedList(bytes.length).setAll(0, bytes);
      return using((arena) {
        final out = arena<Pointer<native.SnapshotDecoderImpl>>();
        final result = native.ghostty_snapshot_decoder_new_buf(
          nullptr,
          out,
          source,
          bytes.length,
        );
        checkResultCode(
          result.value,
          operation: 'ghostty_snapshot_decoder_new_buf',
        );
        final created = LibGhosttyHandle.fromAddress(out.value.address);
        handle = created;
        _sources[created.value] = source;
        _setOptions(
          created,
          maxContinuationBytes: maxContinuationBytes,
          retainContinuation: retainContinuation,
          compressHistory: compressHistory,
        );
        return created;
      });
    } catch (_) {
      final created = handle;
      if (created == null) {
        calloc.free(source);
      } else {
        snapshotDecoderFree(created);
      }
      rethrow;
    }
  }

  @override
  SnapshotProgress? snapshotDecoderNext(LibGhosttyHandle decoder) {
    final result = native.ghostty_snapshot_decoder_next(
      Pointer.fromAddress(decoder.value),
    );
    if (result == Result.noValue) {
      _releaseSource(decoder);
      return null;
    }
    checkResultCode(result.value, operation: 'ghostty_snapshot_decoder_next');
    final scratch = _progress.value;
    _get(decoder, SnapshotDecoderData.progressKind, scratch.kind.cast());
    final kind = SnapshotDecoderProgressKind.fromValue(scratch.kind.value);
    scratch.keys[0] = SnapshotDecoderData.progressScreen.value;
    switch (kind) {
      case .page:
        scratch.keys
          ..[1] = SnapshotDecoderData.progressRows.value
          ..[2] = SnapshotDecoderData.progressRemaining.value;
      case .image:
        scratch.keys
          ..[1] = SnapshotDecoderData.progressImageBytes.value
          ..[2] = SnapshotDecoderData.progressImageId.value
          ..[3] = SnapshotDecoderData.progressImageFrame.value;
    }
    final progressResult = native.ghostty_snapshot_decoder_get_multi(
      Pointer.fromAddress(decoder.value),
      kind == .page ? 3 : 4,
      scratch.keys,
      scratch.values,
      scratch.written,
    );
    checkResultCode(
      progressResult.value,
      operation: 'ghostty_snapshot_decoder_get_multi',
    );
    final screen = TerminalScreen.fromValue(scratch.screen.value);
    return switch (kind) {
      .page => SnapshotPageProgress(
        screen: screen,
        rows: scratch.rows.value,
        remaining: scratch.remaining.value,
      ),
      .image => SnapshotImageProgress(
        screen: screen,
        imageId: scratch.remaining.value,
        frame: scratch.frame.value,
        bytes: scratch.rows.value,
      ),
    };
  }

  @override
  LibGhosttyHandle snapshotDecoderReady(LibGhosttyHandle decoder) {
    return _decodeTerminal(decoder, ready: true);
  }

  @override
  bool snapshotDecoderRetainContinuation(LibGhosttyHandle decoder) {
    return _getBool(decoder, SnapshotDecoderData.retainContinuation);
  }

  @override
  bool snapshotDecoderCompressHistory(LibGhosttyHandle decoder) {
    return _getBool(decoder, SnapshotDecoderData.compressHistory);
  }

  @override
  int snapshotDecoderSourceOffset(LibGhosttyHandle decoder) {
    return _getSize(decoder, SnapshotDecoderData.sourceOffset);
  }

  @override
  Uint8List snapshotEncode(LibGhosttyHandle terminal) {
    final scratch = outputScratch.value;
    final handle = Pointer<native.TerminalImpl>.fromAddress(terminal.value);
    int? requiredCapacity;
    while (true) {
      final capacity = requiredCapacity ?? scratch.snapshot.capacity;
      final useTemporaryBuffer = capacity > OutputScratch.capacity;
      final buffer = useTemporaryBuffer
          ? malloc<Uint8>(capacity)
          : scratch.buffer;
      try {
        final result = native.ghostty_snapshot_encode_buf(
          handle,
          buffer,
          capacity,
          scratch.written,
        );
        if (requiredCapacity == null && result == Result.outOfSpace) {
          requiredCapacity = scratch.written.value;
          continue;
        }
        return _copyOutput(result.value, buffer, capacity);
      } finally {
        if (useTemporaryBuffer) malloc.free(buffer);
      }
    }
  }

  // Keeping the copy outside the retry loop lets the VM eliminate the
  // temporary typed-data view over the native buffer.
  Uint8List _copyOutput(int result, Pointer<Uint8> buffer, int capacity) {
    checkResultCode(result, operation: 'ghostty_snapshot_encode_buf');
    final scratch = outputScratch.value;
    final length = scratch.written.value;
    if (length < 0 || length > capacity) {
      throw StateError(
        'ghostty_snapshot_encode_buf returned an invalid length: $length',
      );
    }
    scratch.snapshot.recordLength(length);
    return Uint8List.fromList(buffer.asTypedList(length));
  }

  LibGhosttyHandle _decodeTerminal(
    LibGhosttyHandle decoder, {
    required bool ready,
  }) {
    return using((arena) {
      final out = arena<Pointer<native.TerminalImpl>>();
      final result = ready
          ? native.ghostty_snapshot_decoder_ready(
              Pointer.fromAddress(decoder.value),
              out,
            )
          : native.ghostty_snapshot_decoder_decode(
              Pointer.fromAddress(decoder.value),
              out,
            );
      checkResultCode(
        result.value,
        operation: ready
            ? 'ghostty_snapshot_decoder_ready'
            : 'ghostty_snapshot_decoder_decode',
      );
      retainTerminal();
      return LibGhosttyHandle.fromAddress(out.value.address);
    });
  }

  bool _get(
    LibGhosttyHandle decoder,
    SnapshotDecoderData data,
    Pointer<Void> out, {
    bool optional = false,
  }) {
    final result = native.ghostty_snapshot_decoder_get(
      Pointer.fromAddress(decoder.value),
      data,
      out,
    );
    return optional
        ? checkOptionalCode(
            result.value,
            operation: 'ghostty_snapshot_decoder_get',
          )
        : checkRequiredCode(
            result.value,
            operation: 'ghostty_snapshot_decoder_get',
          );
  }

  bool _getBool(LibGhosttyHandle decoder, SnapshotDecoderData data) {
    return using((arena) {
      final out = arena<Bool>();
      _get(decoder, data, out.cast());
      return out.value;
    });
  }

  int? _getOptionalUint64(LibGhosttyHandle decoder, SnapshotDecoderData data) {
    return using((arena) {
      final out = arena<Uint64>();
      return _get(decoder, data, out.cast(), optional: true) ? out.value : null;
    });
  }

  int _getSize(LibGhosttyHandle decoder, SnapshotDecoderData data) {
    return using((arena) {
      final out = arena<Size>();
      _get(decoder, data, out.cast());
      return out.value;
    });
  }

  void _set(
    LibGhosttyHandle decoder,
    SnapshotDecoderOption option,
    Pointer<Void> value,
  ) {
    final result = native.ghostty_snapshot_decoder_set(
      Pointer.fromAddress(decoder.value),
      option,
      value,
    );
    checkResultCode(result.value, operation: 'ghostty_snapshot_decoder_set');
  }

  void _setOptions(
    LibGhosttyHandle decoder, {
    required int? maxContinuationBytes,
    required bool retainContinuation,
    required bool compressHistory,
  }) {
    using((arena) {
      if (maxContinuationBytes != null) {
        final value = arena<Size>()..value = maxContinuationBytes;
        _set(decoder, SnapshotDecoderOption.maxContinuationBytes, value.cast());
      }
      if (retainContinuation) {
        final value = arena<Bool>()..value = true;
        _set(decoder, SnapshotDecoderOption.retainContinuation, value.cast());
      }
      if (compressHistory) {
        final value = arena<Bool>()..value = true;
        _set(decoder, SnapshotDecoderOption.compressHistory, value.cast());
      }
    });
  }
}

final class _ProgressScratch(Allocator alloc) {
  final Pointer<UnsignedInt> keys = alloc<UnsignedInt>(4);
  final Pointer<Pointer<Void>> values = alloc<Pointer<Void>>(4);
  final Pointer<Uint32> kind = alloc<Uint32>();
  final Pointer<Uint32> frame = alloc<Uint32>();
  final Pointer<Uint32> screen = alloc<Uint32>();
  final Pointer<Size> rows = alloc<Size>();
  final Pointer<Uint32> remaining = alloc<Uint32>();
  final Pointer<Size> written = alloc<Size>();

  this {
    values
      ..[0] = screen.cast()
      ..[1] = rows.cast()
      ..[2] = remaining.cast()
      ..[3] = frame.cast();
  }
}
