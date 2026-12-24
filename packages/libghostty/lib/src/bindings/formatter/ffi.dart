import 'dart:ffi';

import 'package:ffi/ffi.dart';

import '../../generated/libghostty.g.dart' hide String;
import '../../generated/libghostty_enums.g.dart';
import '../../types/types.dart';
import '../borrowed_utf8.dart';
import '../native_scratch.dart';
import '../result_helpers.dart';
import '../types.dart';
import 'formatter.dart';

final class FfiFormatterBindings() implements FormatterBindings {
  @override
  String formatterFormat(LibGhosttyHandle formatter) {
    final scratch = outputScratch.value;
    final handle = Pointer<FormatterImpl>.fromAddress(formatter.value);
    int? requiredCapacity;
    while (true) {
      final capacity = requiredCapacity ?? scratch.format.capacity;
      final useTemporaryBuffer = capacity > OutputScratch.capacity;
      final buffer = useTemporaryBuffer
          ? malloc<Uint8>(capacity)
          : scratch.buffer;
      try {
        final result = ghostty_formatter_format_buf(
          handle,
          buffer,
          capacity,
          scratch.written,
        ).value;
        if (requiredCapacity == null && result == Result.outOfSpace.value) {
          requiredCapacity = scratch.written.value;
          continue;
        }
        checkResultCode(result, operation: 'ghostty_formatter_format_buf');
        final length = scratch.written.value;
        if (length < 0 || length > capacity) {
          throw StateError(
            'ghostty_formatter_format_buf returned an invalid length: $length',
          );
        }
        scratch.format.recordLength(length);
        return length == 0
            ? ''
            : decodeBorrowedUtf8(buffer.asTypedList(length));
      } finally {
        if (useTemporaryBuffer) malloc.free(buffer);
      }
    }
  }

  @override
  void formatterFree(LibGhosttyHandle formatter) {
    ghostty_formatter_free(Pointer.fromAddress(formatter.value));
  }

  @override
  void formatterSetSelection(
    LibGhosttyHandle formatter,
    RawSelection? selection,
  ) {
    Pointer<Selection> selected = nullptr;
    if (selection != null) {
      // Ghostty copies the selection before formatting reuses the buffer.
      selected = outputScratch.value.buffer.cast<Selection>();
      assert(
        OutputScratch.capacity >= sizeOf<Selection>(),
        'Selection must fit in formatter scratch',
      );
      selected.ref.rectangle = selection.rectangle;
      _writeGridRef(selected.ref.start, selection.start);
      _writeGridRef(selected.ref.end, selection.end);
    }
    checkResultCode(
      ghostty_formatter_set(
        Pointer.fromAddress(formatter.value),
        .selection,
        selected.cast(),
      ).value,
      operation: 'ghostty_formatter_set',
    );
  }

  @override
  LibGhosttyHandle formatterTerminalNew(
    LibGhosttyHandle terminal,
    FormatterFormat format, {
    bool unwrap = false,
    bool trim = false,
    FormatterExtra extra = const FormatterExtra(),
  }) {
    return using((arena) {
      final out = arena<Pointer<FormatterImpl>>();
      final result = ghostty_formatter_terminal_new(
        nullptr,
        out,
        Pointer.fromAddress(terminal.value),
      );
      checkResultCode(
        result.value,
        operation: 'ghostty_formatter_terminal_new',
      );
      final formatter = out.value;
      try {
        void set(FormatterOption option, Pointer<Void> value) {
          checkResultCode(
            ghostty_formatter_set(formatter, option, value).value,
            operation: 'ghostty_formatter_set',
          );
        }

        final scalar = arena<Uint32>()..value = format.value;
        set(.emit, scalar.cast());
        final flag = arena<Bool>()..value = unwrap;
        set(.unwrap, flag.cast());
        flag.value = trim;
        set(.trim, flag.cast());
        scalar.value = formatterExtrasMask(extra);
        set(.extras, scalar.cast());
        return .fromAddress(formatter.address);
      } on Object {
        ghostty_formatter_free(formatter);
        rethrow;
      }
    });
  }

  static void _writeGridRef(GridRef target, RawGridRef value) {
    target
      ..node = Pointer<Void>.fromAddress(value.node)
      ..x = value.x
      ..y = value.y;
  }
}
