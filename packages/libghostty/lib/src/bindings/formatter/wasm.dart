import '../../generated/libghostty_enums.g.dart';
import '../../generated/libghostty_wasm.g.dart';
import '../../types/types.dart';
import '../borrowed_utf8.dart';
import '../output_size.dart';
import '../result_helpers.dart';
import '../types.dart';
import '../wasm/allocation_owner.dart';
import '../wasm/allocator.dart';
import '../wasm/layouts.dart';
import '../wasm/memory.dart';
import '../wasm/scratch.dart';
import 'formatter.dart';

final class WasmFormatterBindings._(
  final GhosttyExports _exports,
  final Layouts _layout,
  WasmAllocationOwner owner,
) implements FormatterBindings {
  final _memory = Memory(_exports);
  final _scratch = WasmScratchPool(
    WasmExportScratchAllocator(_exports),
    maxVariableLength: WasmScratchPool.defaultMaxVariableLength,
  );
  final _outputSize = OutputSize();
  final _formatBuffer = owner.allocate(OutputSize.scratchCapacity);
  final _written = owner.allocate(4);

  factory(GhosttyExports exports, Layouts layout) => WasmAllocationOwner.create(
    exports,
    (owner) => WasmFormatterBindings._(exports, layout, owner),
  );

  @override
  String formatterFormat(LibGhosttyHandle formatter) {
    final handle = formatter.value;
    int? requiredCapacity;
    while (true) {
      final capacity = requiredCapacity ?? _outputSize.capacity;
      final useTemporaryBuffer = capacity > OutputSize.scratchCapacity;
      final buffer = useTemporaryBuffer
          ? _allocateBytes(capacity)
          : _formatBuffer;
      try {
        final result = _exports.ghostty_formatter_format_buf(
          handle,
          buffer,
          capacity,
          _written,
        );
        if (requiredCapacity == null && result == Result.outOfSpace.value) {
          requiredCapacity = _memory.readU32(_written);
          continue;
        }
        checkResultCode(result, operation: 'ghostty_formatter_format_buf');
        final length = _memory.readU32(_written);
        if (length > capacity) {
          throw StateError(
            'ghostty_formatter_format_buf returned an invalid length: $length',
          );
        }
        _outputSize.recordLength(length);
        return length == 0
            ? ''
            : decodeBorrowedUtf8(_memory.readBytes(buffer, length));
      } finally {
        if (useTemporaryBuffer) _exports.freeBytes(buffer, capacity);
      }
    }
  }

  @override
  void formatterFree(LibGhosttyHandle formatter) {
    _exports.ghostty_formatter_free(formatter.value);
  }

  @override
  void formatterSetSelection(
    LibGhosttyHandle formatter,
    RawSelection? selection,
  ) {
    final frame = _scratch.acquire();
    try {
      var selected = 0;
      if (selection != null) {
        selected = frame.variableAddress(
          0,
          _layout.selectionSize,
          alignment: wasm32PointerSize,
        );
        _writeGridRef(selected + _layout.selectionStart, selection.start);
        _writeGridRef(selected + _layout.selectionEnd, selection.end);
        _memory.writeU8(
          selected + _layout.selectionRectangle,
          selection.rectangle ? 1 : 0,
        );
      }
      checkResultCode(
        _exports.ghostty_formatter_set(
          formatter.value,
          FormatterOption.selection.value,
          selected,
        ),
        operation: 'ghostty_formatter_set',
      );
    } finally {
      frame.release();
    }
  }

  @override
  LibGhosttyHandle formatterTerminalNew(
    LibGhosttyHandle terminal,
    FormatterFormat format, {
    bool unwrap = false,
    bool trim = false,
    FormatterExtra extra = const FormatterExtra(),
  }) {
    final frame = _scratch.acquire();
    try {
      final out = frame.variableAddress(
        0,
        wasm32PointerSize,
        alignment: wasm32PointerSize,
      );
      final result = _exports.ghostty_formatter_terminal_new(
        0,
        out,
        terminal.value,
      );
      checkResultCode(result, operation: 'ghostty_formatter_terminal_new');
      final formatter = _exports.ghostty_wasm_take_opaque(out);
      try {
        final value = frame.variableAddress(1, 4, alignment: 4);
        void set(FormatterOption option) {
          checkResultCode(
            _exports.ghostty_formatter_set(formatter, option.value, value),
            operation: 'ghostty_formatter_set',
          );
        }

        _memory.writeU32(value, format.value);
        set(.emit);
        _memory.writeU8(value, unwrap ? 1 : 0);
        set(.unwrap);
        _memory.writeU8(value, trim ? 1 : 0);
        set(.trim);
        _memory.writeU32(value, formatterExtrasMask(extra));
        set(.extras);
        return .fromAddress(formatter);
      } on Object {
        _exports.ghostty_formatter_free(formatter);
        rethrow;
      }
    } finally {
      frame.release();
    }
  }

  int _allocateBytes(int length) {
    final pointer = _exports.allocateBytes(length);
    if (pointer == 0) throw const OutOfMemoryException();
    return pointer;
  }

  void _writeGridRef(int pointer, RawGridRef value) {
    _memory.writeU32(pointer + _layout.gridRefNode, value.node);
    _memory.writeU16(pointer + _layout.gridRefX, value.x);
    _memory.writeU16(pointer + _layout.gridRefY, value.y);
  }
}
