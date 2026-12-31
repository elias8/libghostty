part of 'terminal.dart';

// The terminal owns the closures, including ones that capture it. The C
// callbacks keep only this weak reference so they cannot root their owner.
// Dropping the callback collection on dispose also releases the closures
// when JavaScript keeps a dereferenced terminal alive for the current job.
extension on WeakReference<Terminal> {
  _TerminalCallbacks? _enter() {
    final terminal = target;
    if (terminal == null) return null;
    // Ghostty can prune the grid between callbacks in one write.
    terminal._generation++;
    return terminal._callbackOwner;
  }

  void bell() => _enter()?._bell?.call();

  ClipboardReadReply clipboardRead(ClipboardReadRequest request) =>
      _enter()?._clipboardRead?.call(request) ??
      const ClipboardReadReply(result: .denied);

  ClipboardWriteResult clipboardWrite(ClipboardWrite request) =>
      _enter()?._clipboardWrite?.call(request) ?? ClipboardWriteResult.denied;

  ColorScheme? colorScheme() => _enter()?._colorScheme?.call();

  void desktopNotification(DesktopNotification notification) =>
      _enter()?._desktopNotification?.call(notification);

  DeviceAttributesResponse? deviceAttributes() =>
      _enter()?._deviceAttributes?.call();

  Uint8List enquiry() => _enter()?._enquiry?.call() ?? Uint8List(0);

  void programStatus(TerminalProgramStatus status) =>
      _enter()?._programStatus?.call(status);

  void progressReport(TerminalProgress progress) =>
      _enter()?._progressReport?.call(progress);

  void pwdChanged() => _enter()?._pwdChanged?.call();

  void renderHold(bool held) => _enter()?._renderHold?.call(held);

  void reset() => _enter()?._reset?.call();

  void resizeWindow(TerminalResizeWindowGrid grid) =>
      _enter()?._resizeWindow?.call(grid);

  void semanticPrompt(TerminalSemanticPrompt prompt) =>
      _enter()?._semanticPrompt?.call(prompt);

  TerminalSizeInfo? size() => _enter()?._size?.call();

  void titleChanged() => _enter()?._titleChanged?.call();

  void unknownSequence(TerminalUnknownSequence sequence) =>
      _enter()?._unknownSequence?.call(sequence);

  void writePty(Uint8List bytes) => _enter()?._writePty?.call(bytes);

  String xtversion() => _enter()?._xtversion?.call() ?? '';
}

final class _TerminalCallbacks(Terminal owner) {
  final _dispatch = WeakReference(owner);
  VoidCallback? _bell;
  ClipboardReadCallback? _clipboardRead;
  ClipboardWriteCallback? _clipboardWrite;
  ValueGetter<ColorScheme?>? _colorScheme;
  DesktopNotificationCallback? _desktopNotification;
  ValueGetter<DeviceAttributesResponse?>? _deviceAttributes;
  ValueGetter<Uint8List>? _enquiry;
  TerminalProgramStatusCallback? _programStatus;
  TerminalProgressCallback? _progressReport;
  VoidCallback? _pwdChanged;
  ValueSetter<bool>? _renderHold;
  VoidCallback? _reset;
  ValueSetter<TerminalResizeWindowGrid>? _resizeWindow;
  TerminalSemanticPromptCallback? _semanticPrompt;
  ValueGetter<TerminalSizeInfo?>? _size;
  VoidCallback? _titleChanged;
  TerminalUnknownSequenceCallback? _unknownSequence;
  ValueSetter<Uint8List>? _writePty;
  ValueGetter<String>? _xtversion;
}
