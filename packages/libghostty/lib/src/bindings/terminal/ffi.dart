import 'dart:convert';
import 'dart:ffi' as ffi;
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../generated/libghostty.g.dart' as native;
import '../../generated/libghostty_enums.g.dart';
import '../../types/types.dart';
import '../borrowed_utf8.dart';
import '../native_scratch.dart';
import '../native_style.dart';
import '../result_helpers.dart';
import '../types.dart';
import 'terminal.dart';

void _invokeOpaqueReply(
  ffi.Pointer<
    ffi.NativeFunction<
      ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>)
    >
  >
  callback,
  ffi.Pointer<ffi.Void> request,
  ffi.Pointer<ffi.Void> reply,
) {
  callback
      .asFunction<
        void Function(ffi.Pointer<ffi.Void>, ffi.Pointer<ffi.Void>)
      >()(request, reply);
}

final class FfiTerminalBindings({final Allocator _callbackAllocator = calloc})
    implements TerminalBindings {
  final _scratch = ScratchBuffer(terminalScratch, _TerminalScratch.new);

  final _callbacks = <int, Map<TerminalOption, NativeCallable>>{};
  final _stringBuffers = <int, Map<TerminalOption, _StringBuffer>>{};
  List<_StringBuffer>? _retiredStringBuffers;
  var _replyWriteDepth = 0;

  final _errors = CallbackErrors();

  @override
  TerminalCompressionResult terminalCompress(
    LibGhosttyHandle terminal,
    TerminalCompressionMode mode,
  ) {
    final out = _scratch.value.outU32;
    final result = native.ghostty_terminal_compress(
      .fromAddress(terminal.value),
      mode,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_compress');
    return .fromValue(out.value);
  }

  @override
  int terminalCompressionActivity(LibGhosttyHandle terminal) {
    final out = _scratch.value.outU64;
    final result = native.ghostty_terminal_compression_activity(
      .fromAddress(terminal.value),
      out,
    );
    checkRequiredCode(
      result.value,
      operation: 'ghostty_terminal_compression_activity',
    );
    return out.value;
  }

  @override
  Uint8List terminalContinuationGet(LibGhosttyHandle terminal) {
    return using((arena) {
      final pointer = Pointer<native.TerminalImpl>.fromAddress(terminal.value);
      final written = arena<Size>();
      var result = native.ghostty_terminal_continuation_buf(
        pointer,
        nullptr.cast<Uint8>(),
        0,
        written,
      );
      if (result == .success) return Uint8List(0);
      if (result != .outOfSpace) {
        checkResultCode(
          result.value,
          operation: 'ghostty_terminal_continuation_buf',
        );
      }
      final capacity = written.value;
      if (capacity == 0) return Uint8List(0);
      final buffer = arena<Uint8>(capacity);
      result = native.ghostty_terminal_continuation_buf(
        pointer,
        buffer,
        capacity,
        written,
      );
      checkResultCode(
        result.value,
        operation: 'ghostty_terminal_continuation_buf',
      );
      return Uint8List.fromList(buffer.asTypedList(written.value));
    });
  }

  @override
  void terminalContinuationWrite(
    LibGhosttyHandle terminal,
    ContinuationWriter writer,
  ) {
    final callable = NativeCallable<native.WriterFnFunction>.isolateLocal((
      Pointer<Void> _,
      Pointer<Uint8> data,
      int length,
    ) {
      try {
        return writer(Uint8List.fromList(data.asTypedList(length)));
      } on Object catch (error, stackTrace) {
        _errors.capture(error, stackTrace);
        return false;
      }
    }, exceptionalReturn: false);
    try {
      using((arena) {
        final nativeWriter = native.Writer.$allocate(
          arena,
          write: callable.nativeFunction,
          userdata: nullptr,
        );
        final result = _errors.run(
          () => native.ghostty_terminal_continuation_write(
            .fromAddress(terminal.value),
            nativeWriter.ref,
          ),
        );
        checkResultCode(
          result.value,
          operation: 'ghostty_terminal_continuation_write',
        );
      });
    } finally {
      callable.close();
    }
  }

  @override
  void terminalFree(LibGhosttyHandle terminal) {
    native.ghostty_terminal_free(.fromAddress(terminal.value));
    releaseTerminal();
    if (_callbacks.isEmpty && _stringBuffers.isEmpty) return;
    final callbacks = _callbacks.remove(terminal.value);
    if (callbacks != null) {
      for (final callback in callbacks.values) {
        callback.close();
      }
    }
    final buffers = _stringBuffers.remove(terminal.value);
    if (buffers != null) {
      for (final buffer in buffers.values) {
        _disposeStringBuffer(buffer);
      }
    }
  }

  @override
  TerminalScreen terminalGetActiveScreen(LibGhosttyHandle terminal) {
    final out = _scratch.value.outI32;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      .activeScreen,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return .fromValue(out.value);
  }

  @override
  int terminalGetClipboardWriteMaxBytes(LibGhosttyHandle terminal) =>
      _getSize(terminal, .clipboardWriteMaxBytes, requiredValue: true)!;

  @override
  RgbColor? terminalGetColorBackground(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorBackground);

  @override
  RgbColor? terminalGetColorBackgroundDefault(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorBackgroundDefault);

  @override
  RgbColor? terminalGetColorCursor(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorCursor);

  @override
  RgbColor? terminalGetColorCursorDefault(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorCursorDefault);

  @override
  RgbColor? terminalGetColorForeground(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorForeground);

  @override
  RgbColor? terminalGetColorForegroundDefault(LibGhosttyHandle terminal) =>
      _getColor(terminal, .colorForegroundDefault);

  @override
  List<RgbColor> terminalGetColorPalette(LibGhosttyHandle terminal) =>
      _getPalette(terminal, .colorPalette);

  @override
  List<RgbColor> terminalGetColorPaletteDefault(LibGhosttyHandle terminal) =>
      _getPalette(terminal, .colorPaletteDefault);

  @override
  int terminalGetContinuationMaxBytes(LibGhosttyHandle terminal) =>
      _getSize(terminal, .continuationMaxBytes, requiredValue: true)!;

  @override
  bool terminalGetCursorAtPrompt(LibGhosttyHandle terminal) =>
      _getBool(terminal, .cursorAtPrompt);

  @override
  bool terminalGetCursorPendingWrap(LibGhosttyHandle terminal) =>
      _getBool(terminal, .cursorPendingWrap);

  @override
  Style terminalGetCursorStyle(LibGhosttyHandle terminal) {
    final out = _scratch.value.outStyle;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      .cursorSgrStyle,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return readNativeStyle(out);
  }

  @override
  bool terminalGetCursorVisible(LibGhosttyHandle terminal) =>
      _getBool(terminal, .cursorVisible);

  @override
  int terminalGetCursorX(LibGhosttyHandle terminal) =>
      _getU16(terminal, .cursorX);

  @override
  int terminalGetCursorY(LibGhosttyHandle terminal) =>
      _getU16(terminal, .cursorY);

  @override
  TerminalGeometry terminalGetGeometry(LibGhosttyHandle terminal) {
    final scratch = _scratch.value;
    const keys = <TerminalData>[.cols, .rows, .widthPx, .heightPx];
    for (var i = 0; i < keys.length; i++) {
      scratch.multiKeys[i] = keys[i].value;
      scratch.multiValues[i] = (scratch.multiOut + i).cast();
    }
    final result = native.ghostty_terminal_get_multi(
      .fromAddress(terminal.value),
      keys.length,
      scratch.multiKeys,
      scratch.multiValues,
      scratch.outSize,
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get_multi');
    return TerminalGeometry(
      cols: (scratch.multiOut + 0).cast<Uint16>().value,
      rows: (scratch.multiOut + 1).cast<Uint16>().value,
      widthPx: (scratch.multiOut + 2).cast<Uint32>().value,
      heightPx: (scratch.multiOut + 3).cast<Uint32>().value,
    );
  }

  @override
  int terminalGetHeightPx(LibGhosttyHandle terminal) =>
      _getU32(terminal, .heightPx);

  @override
  bool? terminalGetKittyImageMediumFile(LibGhosttyHandle terminal) =>
      terminalKittyOptional(
        () => _getBoolOptional(terminal, .kittyImageMediumFile),
      );

  @override
  bool? terminalGetKittyImageMediumSharedMem(LibGhosttyHandle terminal) =>
      terminalKittyOptional(
        () => _getBoolOptional(terminal, .kittyImageMediumSharedMem),
      );

  @override
  String? terminalGetKittyImageMediumTempFile(LibGhosttyHandle terminal) =>
      terminalKittyOptional(
        () => _getString(terminal, .kittyImageMediumTempFile),
      );

  @override
  int? terminalGetKittyImageStorageLimit(LibGhosttyHandle terminal) =>
      terminalKittyOptional(() => _getU64(terminal, .kittyImageStorageLimit));

  @override
  int terminalGetKittyKeyboardFlags(LibGhosttyHandle terminal) {
    final out = _scratch.value.outU8;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      .kittyKeyboardFlags,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return out.value;
  }

  @override
  bool terminalGetMouseTracking(LibGhosttyHandle terminal) =>
      _getBool(terminal, .mouseTracking);

  @override
  bool? terminalGetMouseShiftCapture(LibGhosttyHandle terminal) =>
      _getBoolOptional(terminal, .mouseShiftCapture);

  @override
  MouseShape terminalGetMouseShape(LibGhosttyHandle terminal) =>
      .fromValue(_getU32(terminal, .mouseShape));

  @override
  TerminalMemoryUsage terminalGetMemoryUsage(LibGhosttyHandle terminal) {
    return using((arena) {
      final value = arena<native.TerminalMemoryUsage>();
      value.ref.size = sizeOf<native.TerminalMemoryUsage>();
      final result = native.ghostty_terminal_get(
        .fromAddress(terminal.value),
        .memoryUsage,
        value.cast(),
      );
      checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
      final usage = value.ref;
      return TerminalMemoryUsage(
        compressionSupported: usage.compression_supported,
        primaryPages: usage.primary_pages,
        primaryVirtualBytes: usage.primary_virtual_bytes,
        primaryResidentBytes: usage.primary_resident_bytes,
        primaryCompressedPages: usage.primary_compressed_pages,
        primaryCompressedBytes: usage.primary_compressed_bytes,
        primaryImageBytes: usage.primary_image_bytes,
        alternatePages: usage.alternate_pages,
        alternateVirtualBytes: usage.alternate_virtual_bytes,
        alternateResidentBytes: usage.alternate_resident_bytes,
        alternateCompressedPages: usage.alternate_compressed_pages,
        alternateCompressedBytes: usage.alternate_compressed_bytes,
        alternateImageBytes: usage.alternate_image_bytes,
      );
    });
  }

  @override
  String terminalGetPwd(LibGhosttyHandle terminal) =>
      _getString(terminal, .pwd, requiredValue: true)!;

  @override
  int? terminalGetScrollbackMaxBytes(LibGhosttyHandle terminal) =>
      _getSize(terminal, .scrollbackMaxBytes);

  @override
  int? terminalGetScrollbackMaxLines(LibGhosttyHandle terminal) =>
      _getSize(terminal, .scrollbackMaxLines);

  @override
  int terminalGetScrollbackRows(LibGhosttyHandle terminal) =>
      _getSize(terminal, .scrollbackRows, requiredValue: true)!;

  @override
  Scrollbar terminalGetScrollbar(LibGhosttyHandle terminal) {
    final out = _scratch.value.outScrollbar;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      .scrollbar,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return Scrollbar(
      total: out.ref.total,
      offset: out.ref.offset,
      visible: out.ref.len,
    );
  }

  @override
  String terminalGetTitle(LibGhosttyHandle terminal) =>
      _getString(terminal, .title, requiredValue: true)!;

  @override
  int terminalGetTotalRows(LibGhosttyHandle terminal) =>
      _getSize(terminal, .totalRows, requiredValue: true)!;

  @override
  bool terminalGetViewportActive(LibGhosttyHandle terminal) =>
      _getBool(terminal, .viewportActive);

  @override
  bool terminalGetVtGround(LibGhosttyHandle terminal) =>
      _getBool(terminal, .vtGround);

  @override
  bool terminalGetVtProcessingError(LibGhosttyHandle terminal) =>
      _getBool(terminal, .vtProcessingError);

  @override
  int terminalGetWidthPx(LibGhosttyHandle terminal) =>
      _getU32(terminal, .widthPx);

  @override
  bool terminalModeGet(LibGhosttyHandle terminal, int mode) {
    final out = _scratch.value.outModeConfig;
    out.ref.mode = mode;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      .mode,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return out.ref.value;
  }

  @override
  void terminalModeSet(
    LibGhosttyHandle terminal,
    int mode, {
    required bool value,
  }) => _setMode(terminal, .mode, mode, value);

  @override
  void terminalModeSetDefault(
    LibGhosttyHandle terminal,
    int mode, {
    required bool value,
  }) => _setMode(terminal, .modeDefault, mode, value);

  @override
  LibGhosttyHandle terminalNew(int cols, int rows) {
    // The first terminal needs no persistent storage until its first query.
    // Subsequent creations reuse an output slot while the scope is live.
    final shared = terminalScratch.hasOwners;
    final out = shared
        ? _scratch.value.terminal
        : malloc<Pointer<native.TerminalImpl>>();
    try {
      final result = native.ghostty_terminal_new(nullptr, out, cols, rows);
      checkRequiredCode(result.value, operation: 'ghostty_terminal_new');
      retainTerminal();
      return .fromAddress(out.value.address);
    } finally {
      if (!shared) malloc.free(out);
    }
  }

  @override
  bool terminalPaste(LibGhosttyHandle terminal, PasteRequest request) {
    return using((arena) {
      final paste = arena<native.Paste>();
      paste.ref
        ..size = sizeOf<native.Paste>()
        ..allow_unsafe = request.allowUnsafe;
      final reader = paste.ref.reader;
      int? token;
      switch (request) {
        case TextPaste(:final data):
          final bytes = arena<Uint8>(data.isEmpty ? 1 : data.length);
          bytes.asTypedList(data.length).setAll(0, data);
          final mimeBytes = arena<Uint8>(10);
          mimeBytes.asTypedList(10).setAll(0, 'text/plain'.codeUnits);
          final mime = arena<native.String>();
          mime.ref
            ..ptr = mimeBytes
            ..len = 10;
          final content = arena<native.String>();
          content.ref
            ..ptr = bytes
            ..len = data.length;
          paste.ref
            ..location = ClipboardLocation.standard
            ..source = PasteSource.text
            ..mimes = mime
            ..mimes_len = 1;
          reader
            ..read = _pasteReader.cast()
            ..userdata = content.cast();
        case MimePaste(:final source, :final location, :final mimes):
          final descriptors = arena<native.String>(
            mimes.isEmpty ? 1 : mimes.length,
          );
          for (var i = 0; i < mimes.length; i++) {
            final encoded = utf8.encode(mimes[i]);
            final bytes = arena<Uint8>(encoded.isEmpty ? 1 : encoded.length);
            bytes.asTypedList(encoded.length).setAll(0, encoded);
            descriptors[i]
              ..ptr = bytes
              ..len = encoded.length;
          }
          token = _nextPasteToken++;
          paste.ref
            ..location = location
            ..source = source
            ..mimes = descriptors
            ..mimes_len = mimes.length;
          reader
            ..read = _mimePasteReader.cast()
            ..userdata = Pointer<Void>.fromAddress(token);
      }
      try {
        if (request case MimePaste(:final read)) {
          _pasteOperations[token!] = _PasteOperation(this, read);
        }
        final written = arena<Bool>();
        final result = _errors.run(
          () => native.ghostty_terminal_paste(
            .fromAddress(terminal.value),
            paste,
            written,
          ),
        );
        checkResultCode(result.value, operation: 'ghostty_terminal_paste');
        return written.value;
      } finally {
        if (token != null) _pasteOperations.remove(token);
      }
    });
  }

  static final _pasteReader = Pointer.fromFunction<native.MimeReaderFnFunction>(
    _readPaste,
    false,
  );

  static bool _readPaste(
    Pointer<Void> userdata,
    native.String mime,
    native.Writer writer,
  ) {
    final content = userdata.cast<native.String>().ref;
    if (content.len == 0) return true;
    final write = writer.write
        .asFunction<bool Function(Pointer<Void>, Pointer<Uint8>, int)>();
    return write(writer.userdata, content.ptr, content.len);
  }

  static var _nextPasteToken = 1;
  static final _pasteOperations = <int, _PasteOperation>{};
  static final _mimePasteReader =
      Pointer.fromFunction<native.MimeReaderFnFunction>(_readMimePaste, false);

  static bool _readMimePaste(
    Pointer<Void> userdata,
    native.String mime,
    native.Writer writer,
  ) {
    final operation = _pasteOperations[userdata.address];
    if (operation == null) return false;
    _NativePasteSink? sink;
    try {
      sink = _NativePasteSink(writer);
      final accepted = operation.read(_readString(mime), sink);
      return accepted && !sink._failed;
    } on Object catch (error, stackTrace) {
      operation.bindings._errors.capture(error, stackTrace);
      return false;
    } finally {
      sink?._close();
    }
  }

  @override
  void terminalReset(LibGhosttyHandle terminal) {
    _errors.run(
      () => native.ghostty_terminal_reset(.fromAddress(terminal.value)),
    );
  }

  @override
  void terminalResize(
    LibGhosttyHandle terminal,
    int cols,
    int rows,
    int cellWidthPx,
    int cellHeightPx,
  ) {
    final result = _errors.run(
      () => native.ghostty_terminal_resize(
        .fromAddress(terminal.value),
        cols,
        rows,
        cellWidthPx,
        cellHeightPx,
      ),
    );
    checkResultCode(result.value, operation: 'ghostty_terminal_resize');
  }

  @override
  void terminalScrollViewport(
    LibGhosttyHandle terminal,
    TerminalScrollViewportTag tag,
    int delta,
  ) {
    using((arena) {
      final viewport = arena<native.TerminalScrollViewport>();
      viewport.ref.tagAsInt = tag.value;
      switch (tag) {
        case .row:
          viewport.ref.value.row = delta;
        case .delta:
          viewport.ref.value.delta = delta;
        case .deltaPrompt:
          viewport.ref.value.delta_prompt = sizeOf<IntPtr>() == 4
              ? delta.clamp(-0x80000000, 0x7fffffff)
              : delta;
        case .top || .bottom:
          viewport.ref.value.delta = 0;
      }
      final result = native.ghostty_terminal_scroll_viewport(
        .fromAddress(terminal.value),
        viewport.ref,
      );
      checkResultCode(
        result.value,
        operation: 'ghostty_terminal_scroll_viewport',
      );
    });
  }

  @override
  void terminalSetApcBufferLimit(LibGhosttyHandle terminal, int? bytes) =>
      _setSize(terminal, .apcMaxBytes, bytes);

  @override
  void terminalSetClipboardWriteMaxBytes(
    LibGhosttyHandle terminal,
    int? bytes,
  ) => _setSize(terminal, .clipboardWriteMaxBytes, bytes);

  @override
  void terminalSetColorBackground(LibGhosttyHandle terminal, RgbColor? color) =>
      _setColor(terminal, .colorBackground, color);

  @override
  void terminalSetColorCursor(LibGhosttyHandle terminal, RgbColor? color) =>
      _setColor(terminal, .colorCursor, color);

  @override
  void terminalSetColorForeground(LibGhosttyHandle terminal, RgbColor? color) =>
      _setColor(terminal, .colorForeground, color);

  @override
  void terminalSetColorPalette(
    LibGhosttyHandle terminal,
    List<RgbColor>? palette,
  ) {
    if (palette == null) {
      _setOption(terminal, .colorPalette, nullptr.cast());
      return;
    }
    if (palette.length != 256) {
      throw ArgumentError.value(
        palette.length,
        'palette',
        'must contain 256 colors',
      );
    }
    using((arena) {
      final values = arena<native.ColorRgb>(256);
      for (var i = 0; i < 256; i++) {
        values[i]
          ..r = palette[i].r
          ..g = palette[i].g
          ..b = palette[i].b;
      }
      _setOption(terminal, .colorPalette, values.cast());
    });
  }

  @override
  void terminalSetContinuationMaxBytes(LibGhosttyHandle terminal, int? bytes) =>
      _setSize(terminal, .continuationMaxBytes, bytes);

  @override
  void terminalSetDefaultCursorBlink(
    LibGhosttyHandle terminal, {
    bool? blinking,
  }) => _setBool(terminal, .defaultCursorBlink, blinking);

  @override
  void terminalSetDefaultCursorShape(
    LibGhosttyHandle terminal,
    CursorStyle? shape,
  ) => _setI32(terminal, .defaultCursorStyle, shape?.value);

  @override
  void terminalSetGlyphProtocol(
    LibGhosttyHandle terminal, {
    required bool enabled,
  }) => _setBool(terminal, .glyphProtocol, enabled);

  @override
  void terminalSetKittyApcBufferLimit(LibGhosttyHandle terminal, int? bytes) =>
      _setSize(terminal, .apcMaxBytesKitty, bytes);

  @override
  void terminalSetKittyImageMediumFile(
    LibGhosttyHandle terminal, {
    bool? enabled,
  }) => terminalKittySet(
    () => _setBool(terminal, .kittyImageMediumFile, enabled),
  );

  @override
  void terminalSetKittyImageMediumSharedMem(
    LibGhosttyHandle terminal, {
    bool? enabled,
  }) => terminalKittySet(
    () => _setBool(terminal, .kittyImageMediumSharedMem, enabled),
  );

  @override
  void terminalSetKittyImageMediumTempFile(
    LibGhosttyHandle terminal,
    String? directory,
  ) => terminalKittySet(
    () => _setString(terminal, .kittyImageMediumTempFile, directory),
  );

  @override
  void terminalSetKittyImageStorageLimit(
    LibGhosttyHandle terminal,
    int? limit,
  ) =>
      terminalKittySet(() => _setU64(terminal, .kittyImageStorageLimit, limit));

  @override
  void terminalSetOnBell(LibGhosttyHandle terminal, VoidCallback? callback) =>
      _setVoidCallback(terminal, .bell, callback);

  @override
  void terminalSetOnClipboardRead(
    LibGhosttyHandle terminal,
    ClipboardReadCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalClipboardReadFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.ClipboardRead> pointer,
          ) {
            try {
              final read = pointer.ref;
              final request = ClipboardReadRequest(
                location: read.location,
                mimes: [
                  for (var i = 0; i < read.mimes_len; i++)
                    _readString(read.mimes[i]),
                ],
                list: read.list,
                name: _readString(read.name),
                granted: read.granted,
                canRemember: read.can_remember,
              );
              _replyClipboardRead(pointer, callback(request));
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
              _replyClipboardRead(
                pointer,
                const ClipboardReadReply(result: .ioError),
              );
            }
          });
    _replaceCallback(terminal, .clipboardRead, callable);
  }

  @override
  void terminalSetOnClipboardWrite(
    LibGhosttyHandle terminal,
    ClipboardWriteCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalClipboardWriteFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.ClipboardWrite> pointer,
          ) {
            try {
              final write = pointer.ref;
              final contents = [
                for (var i = 0; i < write.contents_len; i++)
                  ClipboardContent(
                    mime: decodeBorrowedUtf8(
                      write.contents[i].mime.ptr.asTypedList(
                        write.contents[i].mime.len,
                      ),
                    ),
                    data: Uint8List.fromList(
                      write.contents[i].data.ptr.asTypedList(
                        write.contents[i].data.len,
                      ),
                    ),
                  ),
              ];
              final result = callback(
                ClipboardWrite(
                  location: write.location,
                  contents: List.unmodifiable(contents),
                  name: _readString(write.name),
                  granted: write.granted,
                  canRemember: write.can_remember,
                ),
              );
              using((arena) {
                final reply = native.ClipboardWriteReply.$allocate(
                  arena,
                  size: sizeOf<native.ClipboardWriteReply>(),
                  result: result,
                  remember: false,
                );
                _invokeOpaqueReply(
                  write.reply.cast(),
                  pointer.cast(),
                  reply.cast(),
                );
              });
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
              using((arena) {
                final reply = native.ClipboardWriteReply.$allocate(
                  arena,
                  size: sizeOf<native.ClipboardWriteReply>(),
                  result: .ioError,
                  remember: false,
                );
                _invokeOpaqueReply(
                  pointer.ref.reply.cast(),
                  pointer.cast(),
                  reply.cast(),
                );
              });
            }
          });
    _replaceCallback(terminal, .clipboardWrite, callable);
  }

  @override
  void terminalSetOnColorScheme(
    LibGhosttyHandle terminal,
    ValueGetter<ColorScheme?>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalColorSchemeFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<UnsignedInt> output,
          ) {
            try {
              final scheme = callback();
              if (scheme == null) return false;
              output.value = scheme.value;
              return true;
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
              return false;
            }
          }, exceptionalReturn: false);
    _replaceCallback(terminal, .colorScheme, callable);
  }

  @override
  void terminalSetOnDesktopNotification(
    LibGhosttyHandle terminal,
    DesktopNotificationCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<
            native.TerminalDesktopNotificationFnFunction
          >.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.TerminalDesktopNotification> pointer,
          ) {
            try {
              final notification = pointer.ref;
              callback(
                DesktopNotification(
                  title: _readString(notification.title),
                  body: _readString(notification.body),
                ),
              );
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .desktopNotification, callable);
  }

  @override
  void terminalSetOnDeviceAttributes(
    LibGhosttyHandle terminal,
    ValueGetter<DeviceAttributesResponse?>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<
            native.TerminalDeviceAttributesFnFunction
          >.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.DeviceAttributes> output,
          ) {
            try {
              final attributes = callback();
              if (attributes == null) return false;
              final primary = attributes.primary;
              output.ref.primary.conformance_level = primary.conformanceLevel;
              final featureCount = primary.features.length.clamp(0, 64);
              for (var i = 0; i < featureCount; i++) {
                output.ref.primary.features[i] = primary.features[i];
              }
              output.ref.primary.num_features = featureCount;
              output.ref.secondary
                ..device_type = attributes.secondary.deviceType
                ..firmware_version = attributes.secondary.firmwareVersion
                ..rom_cartridge = attributes.secondary.romCartridge;
              output.ref.tertiary.unit_id = attributes.tertiary.unitId;
              return true;
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
              return false;
            }
          }, exceptionalReturn: false);
    _replaceCallback(terminal, .deviceAttributes, callable);
  }

  @override
  void terminalSetOnEnquiry(
    LibGhosttyHandle terminal,
    ValueGetter<Uint8List>? callback,
  ) {
    const option = TerminalOption.enquiry;
    if (callback == null) {
      _replaceCallback(terminal, option, null);
      _freeStringBuffer(terminal.value, option);
      return;
    }
    final buffer = _stringBuffer(terminal.value, option);
    final callable =
        NativeCallable<native.TerminalEnquiryFnFunction>.isolateLocal((
          native.Terminal terminal,
          Pointer<Void> userdata,
        ) {
          try {
            final bytes = callback();
            _replaceStringData(buffer, bytes);
            return buffer.string.ref;
          } on Object catch (error, stackTrace) {
            _errors.capture(error, stackTrace);
            buffer.string.ref
              ..ptr = nullptr
              ..len = 0;
            return buffer.string.ref;
          }
        });
    _replaceCallback(terminal, option, callable);
  }

  @override
  void terminalSetOnProgressReport(
    LibGhosttyHandle terminal,
    TerminalProgressCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalProgressReportFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.TerminalProgressReport> pointer,
          ) {
            try {
              final report = pointer.ref;
              callback(
                TerminalProgress(
                  state: report.state,
                  progress: report.progress < 0 ? null : report.progress,
                ),
              );
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .progressReport, callable);
  }

  @override
  void terminalSetOnProgramStatus(
    LibGhosttyHandle terminal,
    TerminalProgramStatusCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalProgramStatusFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.TerminalProgramStatus> pointer,
          ) {
            try {
              final value = pointer.ref;
              callback(
                TerminalProgramStatus(
                  state: .fromValue(value.stateAsInt),
                  kind: .fromValue(value.kindAsInt),
                  progress: value.progress < 0 ? null : value.progress,
                  id: _readString(value.id),
                  app: _readString(value.app),
                  title: _readString(value.title),
                  message: _readString(value.message),
                ),
              );
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .programStatus, callable);
  }

  @override
  void terminalSetOnSemanticPrompt(
    LibGhosttyHandle terminal,
    TerminalSemanticPromptCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalSemanticPromptFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.TerminalSemanticPrompt> pointer,
          ) {
            try {
              final value = pointer.ref;
              callback(
                TerminalSemanticPrompt(
                  kind: .fromValue(value.kindAsInt),
                  promptKind: .fromValue(value.prompt_kindAsInt),
                  exitCode: value.has_exit_code ? value.exit_code : null,
                  command: _readString(value.command),
                  error: _readString(value.error),
                ),
              );
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .semanticPrompt, callable);
  }

  @override
  void terminalSetOnRenderHold(
    LibGhosttyHandle terminal,
    ValueSetter<bool>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalRenderHoldFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            bool held,
          ) {
            try {
              callback(held);
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .renderHold, callable);
  }

  @override
  void terminalSetOnReset(LibGhosttyHandle terminal, VoidCallback? callback) =>
      _setVoidCallback(terminal, .reset, callback);

  @override
  void terminalSetOnResizeWindow(
    LibGhosttyHandle terminal,
    ValueSetter<TerminalResizeWindowGrid>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalResizeWindowFnFunction>.isolateLocal((
            native.Terminal _,
            Pointer<Void> _,
            Pointer<native.TerminalResizeWindow> pointer,
          ) {
            try {
              final request = pointer.ref;
              if (request.tagAsInt != TerminalResizeWindowTag.grid.value) {
                return;
              }
              final grid = request.value.grid;
              callback((rows: grid.rows, cols: grid.columns));
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .resizeWindow, callable);
  }

  @override
  void terminalSetOnPwdChanged(
    LibGhosttyHandle terminal,
    VoidCallback? callback,
  ) => _setVoidCallback(terminal, .pwdChanged, callback);

  @override
  void terminalSetOnSize(
    LibGhosttyHandle terminal,
    ValueGetter<TerminalSizeInfo?>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalSizeFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<native.SizeReportSize> output,
          ) {
            try {
              final size = callback();
              if (size == null) return false;
              output.ref
                ..rows = size.rows
                ..columns = size.columns
                ..cell_width = size.cellWidth
                ..cell_height = size.cellHeight;
              return true;
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
              return false;
            }
          }, exceptionalReturn: false);
    _replaceCallback(terminal, .size, callable);
  }

  @override
  void terminalSetOnTitleChanged(
    LibGhosttyHandle terminal,
    VoidCallback? callback,
  ) => _setVoidCallback(terminal, .titleChanged, callback);

  @override
  void terminalSetOnUnknownSequence(
    LibGhosttyHandle terminal,
    TerminalUnknownSequenceCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalUnknownSequenceFnFunction>.isolateLocal(
            (
              native.Terminal terminal,
              Pointer<Void> userdata,
              Pointer<native.TerminalUnknownSequence> pointer,
            ) {
              try {
                final sequence = pointer.ref;
                final payload = switch (sequence.tag) {
                  .apc => (
                    content: _readBytes(sequence.value.apc.content),
                    truncated: sequence.value.apc.truncated,
                    terminator: null,
                  ),
                  .osc => (
                    content: _readBytes(sequence.value.osc.content),
                    truncated: sequence.value.osc.truncated,
                    terminator: sequence.value.osc.terminator,
                  ),
                };
                callback(
                  TerminalUnknownSequence(
                    tag: sequence.tag,
                    content: payload.content,
                    truncated: payload.truncated,
                    terminator: payload.terminator,
                  ),
                );
              } on Object catch (error, stackTrace) {
                _errors.capture(error, stackTrace);
              }
            },
          );
    _replaceCallback(terminal, .unknownSequence, callable);
  }

  @override
  void terminalSetOnWritePty(
    LibGhosttyHandle terminal,
    ValueSetter<Uint8List>? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<native.TerminalWritePtyFnFunction>.isolateLocal((
            native.Terminal terminal,
            Pointer<Void> userdata,
            Pointer<Uint8> data,
            int length,
          ) {
            try {
              callback(Uint8List.fromList(data.asTypedList(length)));
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, .writePty, callable);
  }

  @override
  void terminalSetOnXtversion(
    LibGhosttyHandle terminal,
    ValueGetter<String>? callback,
  ) {
    const option = TerminalOption.xtversion;
    if (callback == null) {
      _replaceCallback(terminal, option, null);
      _freeStringBuffer(terminal.value, option);
      return;
    }
    final buffer = _stringBuffer(terminal.value, option);
    final callable =
        NativeCallable<native.TerminalXtversionFnFunction>.isolateLocal((
          native.Terminal terminal,
          Pointer<Void> userdata,
        ) {
          try {
            _replaceStringData(buffer, utf8.encode(callback()));
            return buffer.string.ref;
          } on Object catch (error, stackTrace) {
            _errors.capture(error, stackTrace);
            buffer.string.ref
              ..ptr = nullptr
              ..len = 0;
            return buffer.string.ref;
          }
        });
    _replaceCallback(terminal, option, callable);
  }

  @override
  void terminalSetPwd(LibGhosttyHandle terminal, String? pwd) =>
      _setString(terminal, .pwd, pwd);

  @override
  void terminalSetScrollbackMaxBytes(LibGhosttyHandle terminal, int? bytes) =>
      // Size truncates -1 to the platform's SIZE_MAX.
      _setSize(terminal, .scrollbackMaxBytes, bytes ?? -1);

  @override
  void terminalSetScrollbackMaxLines(LibGhosttyHandle terminal, int? lines) =>
      _setSize(terminal, .scrollbackMaxLines, lines);

  @override
  void terminalSetResizePullScrollback(
    LibGhosttyHandle terminal, {
    required bool? value,
  }) => _setBool(terminal, .resizePullScrollback, value);

  @override
  void terminalSetXtChecksumReport(
    LibGhosttyHandle terminal, {
    required bool enabled,
  }) => _setBool(terminal, .xtChecksumReport, enabled);

  @override
  void terminalSetXtChecksumExtension(LibGhosttyHandle terminal, int? value) {
    if (value == null) {
      _setOption(terminal, .xtChecksumExtension, nullptr.cast());
      return;
    }
    final out = _scratch.value.outU8;
    RangeError.checkValueInInterval(value, 0, 31, 'value');
    out.value = value;
    _setOption(terminal, .xtChecksumExtension, out.cast());
  }

  @override
  void terminalSetTerminfoName(LibGhosttyHandle terminal, String? name) =>
      _setString(terminal, .terminfoName, name);

  @override
  void terminalSetTitle(LibGhosttyHandle terminal, String? title) =>
      _setString(terminal, .title, title);

  @override
  void terminalSetTitleReport(
    LibGhosttyHandle terminal, {
    required bool enabled,
  }) => _setBool(terminal, .titleReport, enabled);

  @override
  void terminalSetUnknownSequenceMaxBytes(
    LibGhosttyHandle terminal,
    int? bytes,
  ) => _setSize(terminal, .unknownMaxBytes, bytes);

  @override
  void terminalVtWrite(LibGhosttyHandle terminal, Uint8List data) {
    if (data.isEmpty) return;

    if (_callbacks.isEmpty || !_callbacks.containsKey(terminal.value)) {
      _write(terminal, data);
      return;
    }
    _replyWriteDepth++;
    try {
      _errors.run(() => _write(terminal, data));
    } finally {
      _finishReplyWrite();
    }
  }

  void _write(LibGhosttyHandle terminal, Uint8List data) {
    final pointer = Pointer<native.TerminalImpl>.fromAddress(terminal.value);
    final length = data.length;
    // A nested write must not overwrite the outer call's unread bytes.
    if (length <= _TerminalScratch.inputCapacity) {
      final scratch = _scratch.value;
      if (!scratch.writing) {
        scratch.writing = true;
        try {
          if (length == 1) {
            scratch.input.value = data[0];
          } else {
            scratch.inputView.setAll(0, data);
          }
          native.ghostty_terminal_vt_write(pointer, scratch.input, length);
        } finally {
          scratch.writing = false;
        }
        return;
      }
    }
    final bytes = malloc<Uint8>(length);
    try {
      bytes.asTypedList(length).setAll(0, data);
      native.ghostty_terminal_vt_write(pointer, bytes, length);
    } finally {
      malloc.free(bytes);
    }
  }

  @override
  int? terminalWriteUntilGround(LibGhosttyHandle terminal, Uint8List data) {
    int? write() {
      return using((arena) {
        final bytes = data.isEmpty
            ? nullptr.cast<Uint8>()
            : arena<Uint8>(data.length);
        if (data.isNotEmpty) bytes.asTypedList(data.length).setAll(0, data);
        final stop = arena<native.TerminalWriteStop>();
        stop.ref.size = sizeOf<native.TerminalWriteStop>();
        final result = native.ghostty_terminal_vt_write_until(
          .fromAddress(terminal.value),
          bytes,
          data.length,
          TerminalBoundary.ground.value,
          stop,
        );
        if (result == .noValue) return null;
        checkResultCode(
          result.value,
          operation: 'ghostty_terminal_vt_write_until',
        );
        return stop.ref.consumed;
      });
    }

    if (_callbacks[terminal.value]?.isEmpty ?? true) {
      return write();
    }
    _replyWriteDepth++;
    try {
      return _errors.run(write);
    } finally {
      _finishReplyWrite();
    }
  }

  void _finishReplyWrite() {
    if (--_replyWriteDepth != 0) return;
    final retired = _retiredStringBuffers;
    if (retired == null) return;
    _retiredStringBuffers = null;
    for (final buffer in retired) {
      _disposeStringBuffer(buffer);
    }
  }

  void _disposeStringBuffer(_StringBuffer buffer) {
    if (buffer.data != nullptr) _callbackAllocator.free(buffer.data);
    _callbackAllocator.free(buffer.string);
  }

  void _freeStringBuffer(int handle, TerminalOption option) {
    final buffers = _stringBuffers[handle];
    final buffer = buffers?.remove(option);
    if (buffer != null) {
      if (_replyWriteDepth == 0) {
        _disposeStringBuffer(buffer);
      } else {
        // Native code consumes the returned string after the callback returns.
        (_retiredStringBuffers ??= []).add(buffer);
      }
    }
    if (buffers?.isEmpty ?? false) _stringBuffers.remove(handle);
  }

  bool _getBool(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outBool;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return out.value;
  }

  bool? _getBoolOptional(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outBool;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    if (result == .unsupported && data == .mouseShiftCapture) {
      return null;
    }
    return checkOptionalCode(result.value, operation: 'ghostty_terminal_get')
        ? out.value
        : null;
  }

  RgbColor? _getColor(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outColor;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    if (!checkOptionalCode(result.value, operation: 'ghostty_terminal_get')) {
      return null;
    }
    return RgbColor(out.ref.r, out.ref.g, out.ref.b);
  }

  List<RgbColor> _getPalette(LibGhosttyHandle terminal, TerminalData data) {
    return using((arena) {
      final values = arena<native.ColorRgb>(256);
      final result = native.ghostty_terminal_get(
        .fromAddress(terminal.value),
        data,
        values.cast(),
      );
      checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
      return [
        for (var i = 0; i < 256; i++)
          RgbColor(values[i].r, values[i].g, values[i].b),
      ];
    });
  }

  int? _getSize(
    LibGhosttyHandle terminal,
    TerminalData data, {
    bool requiredValue = false,
  }) {
    final out = _scratch.value.outSize;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    final present = requiredValue
        ? checkRequiredCode(result.value, operation: 'ghostty_terminal_get')
        : checkOptionalCode(result.value, operation: 'ghostty_terminal_get');
    return present ? out.value : null;
  }

  String? _getString(
    LibGhosttyHandle terminal,
    TerminalData data, {
    bool requiredValue = false,
  }) {
    final out = _scratch.value.outString;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    final present = requiredValue
        ? checkRequiredCode(result.value, operation: 'ghostty_terminal_get')
        : checkOptionalCode(result.value, operation: 'ghostty_terminal_get');
    if (!present) return null;
    return _readString(out.ref);
  }

  int _getU16(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outU16;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return out.value;
  }

  int _getU32(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outU32;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    checkRequiredCode(result.value, operation: 'ghostty_terminal_get');
    return out.value;
  }

  int? _getU64(LibGhosttyHandle terminal, TerminalData data) {
    final out = _scratch.value.outU64;
    final result = native.ghostty_terminal_get(
      .fromAddress(terminal.value),
      data,
      out.cast(),
    );
    return checkOptionalCode(result.value, operation: 'ghostty_terminal_get')
        ? out.value
        : null;
  }

  void _replaceCallback(
    LibGhosttyHandle terminal,
    TerminalOption option,
    NativeCallable? callable,
  ) {
    final map = _callbacks.putIfAbsent(terminal.value, () => {});
    final previous = map[option];
    final nativeCallback =
        callable?.nativeFunction.cast<Void>() ?? nullptr.cast<Void>();
    final result = native.ghostty_terminal_set(
      .fromAddress(terminal.value),
      option,
      nativeCallback,
    );
    try {
      checkResultCode(result.value, operation: 'ghostty_terminal_set');
    } on Object {
      callable?.close();
      rethrow;
    }
    previous?.close();
    if (callable == null) {
      map.remove(option);
      if (map.isEmpty) _callbacks.remove(terminal.value);
    } else {
      map[option] = callable;
    }
  }

  void _replaceStringData(_StringBuffer buffer, List<int> bytes) {
    final capacity = bytes.isEmpty ? 1 : bytes.length;
    if (capacity == buffer.capacity) {
      if (bytes.isNotEmpty) {
        buffer.data.asTypedList(bytes.length).setAll(0, bytes);
      }
      buffer.string.ref
        ..ptr = buffer.data
        ..len = bytes.length;
      return;
    }
    final data = _callbackAllocator<Uint8>(capacity);
    try {
      if (bytes.isNotEmpty) data.asTypedList(bytes.length).setAll(0, bytes);
    } on Object {
      _callbackAllocator.free(data);
      rethrow;
    }
    final previous = buffer.data;
    buffer
      ..data = data
      ..capacity = capacity;
    buffer.string.ref
      ..ptr = data
      ..len = bytes.length;
    if (previous != nullptr) _callbackAllocator.free(previous);
  }

  void _replyClipboardRead(
    Pointer<native.ClipboardRead> pointer,
    ClipboardReadReply value,
  ) {
    using((arena) {
      final contents = arena<native.ClipboardContent>(value.contents.length);
      for (var i = 0; i < value.contents.length; i++) {
        final content = value.contents[i];
        final mime = utf8.encode(content.mime);
        final mimePointer = arena<Uint8>(mime.isEmpty ? 1 : mime.length);
        if (mime.isNotEmpty) {
          mimePointer.asTypedList(mime.length).setAll(0, mime);
        }
        final dataPointer = arena<Uint8>(
          content.data.isEmpty ? 1 : content.data.length,
        );
        if (content.data.isNotEmpty) {
          dataPointer.asTypedList(content.data.length).setAll(0, content.data);
        }
        contents[i]
          ..mime = (native.String.$allocate(
            arena,
            ptr: mimePointer,
            len: mime.length,
          )).ref
          ..data = (native.String.$allocate(
            arena,
            ptr: dataPointer,
            len: content.data.length,
          )).ref;
      }
      final available = arena<native.String>(value.available.length);
      for (var i = 0; i < value.available.length; i++) {
        final bytes = utf8.encode(value.available[i]);
        final bytesPointer = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
        if (bytes.isNotEmpty) {
          bytesPointer.asTypedList(bytes.length).setAll(0, bytes);
        }
        available[i] = native.String.$allocate(
          arena,
          ptr: bytesPointer,
          len: bytes.length,
        ).ref;
      }
      final reply = native.ClipboardReadReply.$allocate(
        arena,
        size: sizeOf<native.ClipboardReadReply>(),
        result: value.result,
        contents: contents,
        contents_len: value.contents.length,
        available: available,
        available_len: value.available.length,
        remember: value.remember,
      );
      _invokeOpaqueReply(
        pointer.ref.reply.cast(),
        pointer.cast(),
        reply.cast(),
      );
    });
  }

  void _setBool(LibGhosttyHandle terminal, TerminalOption option, bool? value) {
    if (value == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    final out = _scratch.value.outBool;
    out.value = value;
    _setOption(terminal, option, out.cast());
  }

  void _setColor(
    LibGhosttyHandle terminal,
    TerminalOption option,
    RgbColor? color,
  ) {
    if (color == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    final out = _scratch.value.outColor;
    out.ref
      ..r = color.r
      ..g = color.g
      ..b = color.b;
    _setOption(terminal, option, out.cast());
  }

  void _setI32(LibGhosttyHandle terminal, TerminalOption option, int? value) {
    if (value == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    final out = _scratch.value.outI32;
    out.value = value;
    _setOption(terminal, option, out.cast());
  }

  void _setMode(
    LibGhosttyHandle terminal,
    TerminalOption option,
    int mode,
    bool value,
  ) {
    final out = _scratch.value.outModeConfig;
    out.ref
      ..mode = mode
      ..value = value;
    _setOption(terminal, option, out.cast());
  }

  void _setOption(
    LibGhosttyHandle terminal,
    TerminalOption option,
    Pointer<Void> value,
  ) {
    final result = native.ghostty_terminal_set(
      .fromAddress(terminal.value),
      option,
      value,
    );
    checkResultCode(result.value, operation: 'ghostty_terminal_set');
  }

  void _setSize(LibGhosttyHandle terminal, TerminalOption option, int? value) {
    if (value == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    final out = _scratch.value.outSize;
    out.value = value;
    _setOption(terminal, option, out.cast());
  }

  void _setString(
    LibGhosttyHandle terminal,
    TerminalOption option,
    String? value,
  ) {
    if (value == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    using((arena) {
      final encoded = utf8.encode(value);
      final bytes = arena<Uint8>(encoded.isEmpty ? 1 : encoded.length);
      bytes.asTypedList(encoded.length).setAll(0, encoded);
      final string = native.String.$allocate(
        arena,
        ptr: bytes,
        len: encoded.length,
      );
      _setOption(terminal, option, string.cast());
    });
  }

  void _setU64(LibGhosttyHandle terminal, TerminalOption option, int? value) {
    if (value == null) {
      _setOption(terminal, option, nullptr.cast());
      return;
    }
    final out = _scratch.value.outU64;
    out.value = value;
    _setOption(terminal, option, out.cast());
  }

  void _setVoidCallback(
    LibGhosttyHandle terminal,
    TerminalOption option,
    VoidCallback? callback,
  ) {
    final callable = callback == null
        ? null
        : NativeCallable<
            Void Function(native.Terminal, Pointer<Void>)
          >.isolateLocal((native.Terminal terminal, Pointer<Void> userdata) {
            try {
              callback();
            } on Object catch (error, stackTrace) {
              _errors.capture(error, stackTrace);
            }
          });
    _replaceCallback(terminal, option, callable);
  }

  _StringBuffer _stringBuffer(int handle, TerminalOption option) {
    final buffers = _stringBuffers.putIfAbsent(handle, () => {});
    return buffers[option] ??= _StringBuffer(
      native.String.$allocate(_callbackAllocator, ptr: nullptr.cast(), len: 0),
      nullptr.cast(),
    );
  }

  static Uint8List _readBytes(native.String value) {
    if (value.ptr == nullptr || value.len == 0) return Uint8List(0);
    return Uint8List.fromList(value.ptr.cast<Uint8>().asTypedList(value.len));
  }

  static String _readString(native.String value) {
    if (value.ptr == nullptr || value.len == 0) return '';
    return decodeBorrowedUtf8(value.ptr.cast<Uint8>().asTypedList(value.len));
  }
}

final class _StringBuffer(
  final Pointer<native.String> string,
  var Pointer<Uint8> data,
) {
  var capacity = 0;
}

final class _PasteOperation(
  final FfiTerminalBindings bindings,
  final PasteReader read,
);

final class _NativePasteSink(final native.Writer _writer) implements PasteSink {
  final bool Function(Pointer<Void>, Pointer<Uint8>, int) _write = _writer.write
      .asFunction<bool Function(Pointer<Void>, Pointer<Uint8>, int)>();
  Pointer<Uint8> _buffer = nullptr;
  var _capacity = 0;
  var _active = true;
  var _failed = false;

  @override
  bool write(Uint8List bytes) {
    if (!_active) throw StateError('The paste sink has expired.');
    if (_failed) return false;
    if (bytes.isEmpty) return true;
    try {
      if (bytes.length > _capacity) {
        final buffer = calloc<Uint8>(bytes.length);
        calloc.free(_buffer);
        _buffer = buffer;
        _capacity = bytes.length;
      }
      _buffer.asTypedList(bytes.length).setAll(0, bytes);
      final accepted = _write(_writer.userdata, _buffer, bytes.length);
      _failed = !accepted;
      return accepted;
    } on Object {
      _failed = true;
      rethrow;
    }
  }

  void _close() {
    _active = false;
    calloc.free(_buffer);
    _buffer = nullptr;
  }
}

final class _TerminalScratch(final Allocator _alloc) {
  static const inputCapacity = 4096;
  late final input = _alloc<Uint8>(inputCapacity);
  late final inputView = input.asTypedList(inputCapacity);
  var writing = false;

  late final terminal = _alloc<Pointer<native.TerminalImpl>>();
  late final outU8 = _alloc<Uint8>();
  late final outU16 = _alloc<Uint16>();
  late final outU32 = _alloc<Uint32>();
  late final outU64 = _alloc<Uint64>();
  late final outI32 = _alloc<Int32>();
  late final outBool = _alloc<Bool>();
  late final outModeConfig = _alloc<native.TerminalModeConfig>();
  late final outStyle = _alloc<native.Style>();
  late final outScrollbar = _alloc<native.TerminalScrollbar>();
  late final outSize = _alloc<Size>();
  late final outString = _alloc<native.String>();
  late final outColor = _alloc<native.ColorRgb>();

  late final multiKeys = _alloc<UnsignedInt>(4);
  late final multiValues = _alloc<Pointer<Void>>(4);
  late final multiOut = _alloc<Uint64>(4);
}
