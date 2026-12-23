part of 'terminal.dart';

/// Formats terminal content as plain text, VT sequences, or HTML.
///
/// Captures a reference to a [Terminal] and reads its current state on each
/// [format] call. The [Terminal] must outlive this formatter.
/// Calling [dispose] more than once is safe. [format] throws [StateError]
/// after either resource is disposed. Wait for the terminal's continuation
/// writer to finish before formatting.
///
/// ```dart
/// final formatter = Formatter(
///   terminal: terminal,
///   format: FormatterFormat.plain,
/// );
/// try {
///   print(formatter.format());
/// } finally {
///   formatter.dispose();
/// }
/// ```
final class Formatter._(
  var Terminal? _terminal,
  final LibGhosttyHandle _handle,
  final _FormatterSelection? _selection,
) {
  static final _finalizer = Finalizer(bindings.formatter.formatterFree);

  /// Creates a formatter for [terminal].
  ///
  /// Choose plain text, VT escape sequences, or HTML with [format].
  /// For [FormatterFormat.vt], [extra] can include additional state such as
  /// the cursor position, modes, and palette.
  ///
  /// By default, the formatter reads the entire active screen. To restrict
  /// output to a range, pass a current [selection] from [terminal]. The
  /// formatter tracks both endpoints across changes. Formatting throws
  /// [StateError] if the original screen is inactive or either endpoint
  /// has been discarded.
  ///
  /// Throws [OutOfMemoryException] when the allocation fails.
  factory({
    required Terminal terminal,
    required FormatterFormat format,
    bool unwrap = false,
    bool trim = false,
    FormatterExtra extra = const FormatterExtra(),
    Selection? selection,
  }) {
    final tracked = selection == null
        ? null
        : _FormatterSelection.create(terminal, selection);
    try {
      final handle = bindings.formatter.formatterTerminalNew(
        terminal._requireHandle(),
        format,
        unwrap: unwrap,
        trim: trim,
        extra: extra,
      );
      return Formatter._(terminal, handle, tracked);
    } on Object {
      tracked?.dispose();
      rethrow;
    }
  }

  this {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Releases the native formatter handle.
  void dispose() {
    final terminal = _terminal;
    if (terminal == null) return;
    bindings.formatter.formatterFree(_handle);
    _finalizer.detach(this);
    _selection?.dispose();
    _terminal = null;
  }

  /// Formats the terminal's current active screen content and returns the
  /// result as a string.
  ///
  /// Each call reads the terminal's current state, so calling [format]
  /// after a [Terminal.write] reflects the updated content.
  ///
  /// In HTML output, targets starting with `http://`, `https://`, `mailto:`, or
  /// `file://` keep their URLs. Prefix matching ignores case. Spaces and bytes
  /// outside printable ASCII are percent-encoded. Other links keep their text
  /// and use `#` as the target.
  ///
  /// Throws [OutOfMemoryException] if the output buffer allocation fails.
  String format() {
    final handle = _requireHandle();
    final selection = _selection;
    if (selection == null) return bindings.formatter.formatterFormat(handle);
    final raw = selection.snapshot(_terminal!);
    bindings.formatter.formatterSetSelection(handle, raw);
    try {
      return bindings.formatter.formatterFormat(handle);
    } finally {
      bindings.formatter.formatterSetSelection(handle, null);
    }
  }

  LibGhosttyHandle _requireHandle() {
    final terminal = _terminal;
    if (terminal == null) throw StateError('Formatter has been disposed');
    if (terminal._disposed) {
      throw StateError('Formatter terminal is disposed');
    }
    return _handle;
  }
}

final class _FormatterSelection(
  final TrackedGridRef start,
  final TrackedGridRef end,
  final TerminalScreen screen,
  final bool rectangle,
) {
  factory create(Terminal terminal, Selection selection) {
    if (!identical(selection.start._terminal, terminal)) {
      throw ArgumentError.value(
        selection,
        'selection',
        'must belong to formatter terminal',
      );
    }
    final screen = terminal.activeScreen;
    final startPosition = selection.start.positionIn(.screen);
    final endPosition = selection.end.positionIn(.screen);
    if (startPosition == null || endPosition == null) {
      throw ArgumentError.value(
        selection,
        'selection',
        'must be on the active screen',
      );
    }
    final start = TrackedGridRef.at(terminal, startPosition, pointTag: .screen);
    try {
      final end = TrackedGridRef.at(terminal, endPosition, pointTag: .screen);
      return _FormatterSelection(start, end, screen, selection.rectangle);
    } on Object {
      start.dispose();
      rethrow;
    }
  }

  void dispose() {
    start.dispose();
    end.dispose();
  }

  RawSelection snapshot(Terminal terminal) {
    if (terminal.activeScreen != screen) {
      throw StateError('Formatter selection screen is not active');
    }
    final first = start.snapshot();
    final last = end.snapshot();
    if (first == null || last == null) {
      throw StateError('Formatter selection has been invalidated');
    }
    return (start: first._value, end: last._value, rectangle: rectangle);
  }
}
