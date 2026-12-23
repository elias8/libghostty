import 'dart:typed_data';

import '../../generated/libghostty_enums.g.dart';
import '../../generated/libghostty_wasm.g.dart';
import '../../types/exceptions.dart';
import '../../types/snapshot_progress.dart';
import '../output_size.dart';
import '../result_helpers.dart';
import '../types.dart';
import '../wasm/allocation_owner.dart';
import '../wasm/allocator.dart';
import '../wasm/memory.dart';
import 'snapshot.dart';

final class WasmSnapshotBindings._(
  final GhosttyExports _exports,
  WasmAllocationOwner owner,
) implements SnapshotBindings {
  final _memory = Memory(_exports);
  final Map<int, (int, int)> _sources = {};
  final _outputSize = OutputSize();
  final _encodeBuffer = owner.allocate(OutputSize.scratchCapacity);
  // Snapshot calls are synchronous. Copy out each scalar before the next call.
  // The largest is a 64-bit history row count.
  final _scalar = owner.allocate(8);
  // Four wasm32 keys, four output pointers and four 32-bit results.
  final _progressKeys = owner.allocate(48);
  int get _progressPointers => _progressKeys + 16;
  int get _progressValues => _progressKeys + 32;

  factory(GhosttyExports exports) => WasmAllocationOwner.create(
    exports,
    (owner) => WasmSnapshotBindings._(exports, owner),
  );

  this {
    for (var i = 0; i < 4; i++) {
      _memory.writePtr(_progressPointers + 4 * i, _progressValues + 4 * i);
    }
    _memory.writeU32(_progressKeys, SnapshotDecoderData.progressScreen.value);
    _memory.writeU32(
      _progressKeys + 12,
      SnapshotDecoderData.progressImageFrame.value,
    );
  }

  @override
  LibGhosttyHandle snapshotDecoderDecode(LibGhosttyHandle decoder) {
    final terminal = _decodeTerminal(decoder, ready: false);
    _releaseSource(decoder);
    return terminal;
  }

  @override
  void snapshotDecoderFree(LibGhosttyHandle decoder) {
    _exports.ghostty_snapshot_decoder_free(decoder.value);
    _releaseSource(decoder);
  }

  // Keep the source alive until decoding finishes or the decoder is freed.
  void _releaseSource(LibGhosttyHandle decoder) {
    final source = _sources.remove(decoder.value);
    if (source != null) _exports.freeBytes(source.$1, source.$2);
  }

  @override
  int? snapshotDecoderHistoryRows(
    LibGhosttyHandle decoder,
    TerminalScreen screen,
  ) {
    final field = screen == .primary
        ? SnapshotDecoderData.historyRowsPrimary
        : SnapshotDecoderData.historyRowsAlternate;
    return _get(decoder, field, optional: true)
        ? _memory.readU64(_scalar)
        : null;
  }

  @override
  LibGhosttyHandle snapshotDecoderNew(
    Uint8List bytes, {
    int? maxContinuationBytes,
    bool retainContinuation = false,
    bool compressHistory = false,
  }) {
    final allocationLength = bytes.isEmpty ? 1 : bytes.length;
    final source = _allocate(allocationLength);
    LibGhosttyHandle? handle;
    try {
      _memory.writeBytes(source, bytes);
      final result = _exports.ghostty_snapshot_decoder_new_buf(
        0,
        _scalar,
        source,
        bytes.length,
      );
      checkResultCode(result, operation: 'ghostty_snapshot_decoder_new_buf');
      handle = LibGhosttyHandle.fromAddress(_memory.readPtr(_scalar));
      _sources[handle.value] = (source, allocationLength);
      if (maxContinuationBytes != null) {
        _memory.writeU32(_scalar, maxContinuationBytes);
        _set(handle, .maxContinuationBytes);
      }
      if (retainContinuation || compressHistory) {
        _memory.writeU8(_scalar, 1);
        if (retainContinuation) _set(handle, .retainContinuation);
        if (compressHistory) _set(handle, .compressHistory);
      }
      return handle;
    } catch (_) {
      final created = handle;
      if (created == null) {
        _exports.freeBytes(source, allocationLength);
      } else {
        snapshotDecoderFree(created);
      }
      rethrow;
    }
  }

  @override
  SnapshotProgress? snapshotDecoderNext(LibGhosttyHandle decoder) {
    final result = _exports.ghostty_snapshot_decoder_next(decoder.value);
    if (result == Result.noValue.value) {
      _releaseSource(decoder);
      return null;
    }
    checkResultCode(result, operation: 'ghostty_snapshot_decoder_next');
    _get(decoder, .progressKind);
    final kind = SnapshotDecoderProgressKind.fromValue(
      _memory.readU32(_scalar),
    );
    final isPage = kind == .page;
    _memory
      ..writeU32(
        _progressKeys + 4,
        isPage
            ? SnapshotDecoderData.progressRows.value
            : SnapshotDecoderData.progressImageBytes.value,
      )
      ..writeU32(
        _progressKeys + 8,
        isPage
            ? SnapshotDecoderData.progressRemaining.value
            : SnapshotDecoderData.progressImageId.value,
      );
    checkResultCode(
      _exports.ghostty_snapshot_decoder_get_multi(
        decoder.value,
        isPage ? 3 : 4,
        _progressKeys,
        _progressPointers,
        _scalar,
      ),
      operation: 'ghostty_snapshot_decoder_get_multi',
    );
    final screen = TerminalScreen.fromValue(_memory.readU32(_progressValues));
    return switch (kind) {
      .page => SnapshotPageProgress(
        screen: screen,
        rows: _memory.readU32(_progressValues + 4),
        remaining: _memory.readU32(_progressValues + 8),
      ),
      .image => SnapshotImageProgress(
        screen: screen,
        imageId: _memory.readU32(_progressValues + 8),
        frame: _memory.readU32(_progressValues + 12),
        bytes: _memory.readU32(_progressValues + 4),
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
    _get(decoder, .sourceOffset);
    return _memory.readU32(_scalar);
  }

  @override
  Uint8List snapshotEncode(LibGhosttyHandle terminal) {
    final handle = terminal.value;
    int? requiredCapacity;
    while (true) {
      final capacity = requiredCapacity ?? _outputSize.capacity;
      final useTemporaryBuffer = capacity > OutputSize.scratchCapacity;
      final buffer = useTemporaryBuffer ? _allocate(capacity) : _encodeBuffer;
      try {
        final result = _exports.ghostty_snapshot_encode_buf(
          handle,
          buffer,
          capacity,
          _scalar,
        );
        if (requiredCapacity == null && result == Result.outOfSpace.value) {
          requiredCapacity = _memory.readU32(_scalar);
          continue;
        }
        checkResultCode(result, operation: 'ghostty_snapshot_encode_buf');
        final length = _memory.readU32(_scalar);
        if (length > capacity) {
          throw StateError(
            'ghostty_snapshot_encode_buf returned an invalid length: $length',
          );
        }
        _outputSize.recordLength(length);
        return Uint8List.fromList(_memory.readBytes(buffer, length));
      } finally {
        if (useTemporaryBuffer) _exports.freeBytes(buffer, capacity);
      }
    }
  }

  int _allocate(int length) {
    final pointer = _exports.allocateBytes(length);
    if (pointer == 0) throw const OutOfMemoryException();
    return pointer;
  }

  LibGhosttyHandle _decodeTerminal(
    LibGhosttyHandle decoder, {
    required bool ready,
  }) {
    final result = ready
        ? _exports.ghostty_snapshot_decoder_ready(decoder.value, _scalar)
        : _exports.ghostty_snapshot_decoder_decode(decoder.value, _scalar);
    checkResultCode(
      result,
      operation: ready
          ? 'ghostty_snapshot_decoder_ready'
          : 'ghostty_snapshot_decoder_decode',
    );
    return LibGhosttyHandle.fromAddress(_memory.readPtr(_scalar));
  }

  bool _get(
    LibGhosttyHandle decoder,
    SnapshotDecoderData data, {
    bool optional = false,
  }) {
    final result = _exports.ghostty_snapshot_decoder_get(
      decoder.value,
      data.value,
      _scalar,
    );
    return optional
        ? checkOptionalCode(result, operation: 'ghostty_snapshot_decoder_get')
        : checkRequiredCode(result, operation: 'ghostty_snapshot_decoder_get');
  }

  bool _getBool(LibGhosttyHandle decoder, SnapshotDecoderData data) {
    _get(decoder, data);
    return _memory.readU8(_scalar) != 0;
  }

  void _set(LibGhosttyHandle decoder, SnapshotDecoderOption option) {
    checkResultCode(
      _exports.ghostty_snapshot_decoder_set(
        decoder.value,
        option.value,
        _scalar,
      ),
      operation: 'ghostty_snapshot_decoder_set',
    );
  }
}
