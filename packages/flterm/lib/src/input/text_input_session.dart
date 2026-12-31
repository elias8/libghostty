import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:meta/meta.dart';

/// Publishes editable-box geometry and its root transform for text input.
typedef TextInputGeometryChanged = void Function({
  required Size editableSize,
  required Matrix4 transform,
  required Rect caretRect,
  required Rect composingRect,
});

/// Translates platform text edits into terminal input.
///
/// The terminal has no editable text buffer. A placeholder gives the input
/// method a place to compose text. Reset it after each commit and never
/// send it to the terminal.
///
/// Some keyboards report Enter as both an action and an edit. Suppress
/// the matching event so each press sends one newline.
@internal
final class TextInputSession() with TextInputClient, DeltaTextInputClient {
  static const _newlineActionDedupeWindow = Duration(milliseconds: 100);
  static const _sentinel = TextEditingValue(
    selection: .collapsed(offset: 1),
    text: ' ',
  );
  static final _newlinePattern = RegExp(r'\r\n|[\n\r]');
  static final _onlyNewlinesPattern = RegExp(r'^(?:\r\n|[\n\r])+$');

  _CommittedCompositionEdit _committedCompositionEdit = .none;
  TextInputConnection? _connection;
  Brightness _keyboardAppearance = .dark;
  // Positive balance awaits actions, negative balance awaits deltas.
  var _newlines = 0;
  Timer? _newlineActionDedupeTimer;
  VoidCallback? onNewline;
  ValueChanged<int>? onDelete;
  ValueChanged<String>? onPreeditChanged;
  ValueChanged<String>? onTextCommitted;
  TextEditingValue _value = _sentinel;
  int? _viewId;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  TextEditingValue get currentTextEditingValue => _value;

  /// Whether the platform owns a composing range, even when no visible
  /// preedit text should be rendered.
  bool get hasActiveComposition => _value.hasTerminalComposingRange;

  /// Whether this client owns the platform text input connection.
  ///
  /// Text input accepts one client at a time. Another client can replace this
  /// connection without invoking [connectionClosed], so non-nullness alone
  /// does not prove ownership.
  bool get isAttached => _activeConnection != null;

  set keyboardAppearance(Brightness value) {
    if (_keyboardAppearance == value) return;
    _keyboardAppearance = value;
    _activeConnection?.updateConfig(_configuration);
  }

  /// The marked text to draw at the cursor, excluding the placeholder.
  String get preeditText => _value.terminalComposingText;

  /// Replaces an active connection because platform text input is view-bound.
  set viewId(int value) {
    if (_viewId == value) return;
    final wasAttached = isAttached;
    if (_connection != null) detach();
    _viewId = value;
    if (wasAttached) _openConnection();
  }

  TextInputConnection? get _activeConnection =>
      (_connection?.attached ?? false) ? _connection : null;

  TextInputConfiguration get _configuration {
    final viewId = _viewId;
    if (viewId == null) {
      throw StateError(
        'Text input requires an owning Flutter view before attachment.',
      );
    }
    return TextInputConfiguration(
      viewId: viewId,
      autocorrect: false,
      inputType: .multiline,
      inputAction: .newline,
      smartDashesType: .disabled,
      smartQuotesType: .disabled,
      // Browsers can report a new IME selection before the corresponding
      // insertion delta. Read the complete DOM edit atomically on the web.
      enableDeltaModel: !kIsWeb,
      enableSuggestions: false,
      enableInlinePrediction: false,
      enableInteractiveSelection: false,
      enableIMEPersonalizedLearning: false,
      keyboardAppearance: _keyboardAppearance,
    );
  }

  @override
  void connectionClosed() {
    _connection = null;
    final hadPreedit = _value.hasVisiblePreedit;
    _value = _sentinel;
    _clearNewlineActionSuppression();
    _committedCompositionEdit = .none;
    if (hadPreedit) onPreeditChanged?.call('');
  }

  /// Lets one plain desktop Backspace/Delete reach the platform IME after a
  /// candidate commit, while arming suppression for the matching edit delta.
  bool consumeCommittedCompositionEdit() {
    if (_committedCompositionEdit != .pending) return false;
    _committedCompositionEdit = .suppressNextDeletionDelta;
    return true;
  }

  void detach() {
    _connection?.close();
    connectionClosed();
  }

  void ensureAttached() {
    if (isAttached) return;
    if (_connection != null) detach();
    _openConnection();
  }

  @override
  void performAction(TextInputAction action) {
    if (action != .newline) return;
    _commitNewlines(-1);
  }

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  void show() {
    // A new web connection already sends show when it opens the DOM editor.
    final needsShow = !kIsWeb || isAttached;
    ensureAttached();
    if (needsShow) _connection?.show();
  }

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void updateEditingValue(TextEditingValue value) {
    final previous = _value;
    _value = value;
    if (_applyEdit(
      previous,
      null,
      fromComposition: previous.hasVisiblePreedit,
    )) {
      _finishBatch();
    }
  }

  @override
  void updateEditingValueWithDeltas(List<TextEditingDelta> deltas) {
    var fromCompositionInBatch = hasActiveComposition;
    for (final delta in deltas) {
      final previous = _value;
      _value = delta.apply(previous);
      if (!_applyEdit(
        previous,
        delta,
        fromComposition: fromCompositionInBatch,
      )) {
        return;
      }
      fromCompositionInBatch |= hasActiveComposition;
    }
    if (deltas.isNotEmpty) _finishBatch();
  }

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  /// Anchors native composing and candidate UI to the terminal cursor cell.
  void updateGeometry({
    required Size editableSize,
    required Matrix4 transform,
    required Rect caretRect,
    required Rect composingRect,
  }) {
    _activeConnection
      ?..setEditableSizeAndTransform(editableSize, transform)
      ..setCaretRect(caretRect)
      ..setComposingRect(composingRect);
  }

  // Input callbacks can close or replace the connection synchronously. Stop
  // the old batch before publishing preedit or resetting a new editor.
  bool _applyEdit(
    TextEditingValue previous,
    TextEditingDelta? delta, {
    required bool fromComposition,
  }) {
    final connection = _connection;
    if (_value.hasVisiblePreedit) {
      _committedCompositionEdit = .none;
      // Some IMEs advance the mark without first ending composition. Send
      // only the newly finalized prefix and leave the editing buffer intact.
      final end = _value.markedStart;
      if (previous.hasVisiblePreedit &&
          end > previous.markedStart &&
          (delta == null || delta.oldText == previous.text)) {
        final mark = _mappedMark(previous);
        if (mark != null && end <= mark.end) {
          _commitText(_value.text.substring(mark.start, end));
        }
      }
    } else {
      _applyUnmarkedEdit(previous, delta, fromComposition: fromComposition);
    }
    if (connection != _activeConnection) return false;
    final visible = preeditText;
    if (visible == previous.terminalComposingText) return true;
    onPreeditChanged?.call(visible);
    return connection == _activeConnection;
  }

  void _applyUnmarkedEdit(
    TextEditingValue previous,
    TextEditingDelta? delta, {
    required bool fromComposition,
  }) {
    final wasVisible = previous.hasVisiblePreedit;
    final finalMarkedText = wasVisible && !hasActiveComposition
        ? _finalMarkedText(previous, delta)
        : null;
    final inserted = _value.hasTerminalComposingRange
        ? null
        : switch (delta) {
            TextEditingDeltaInsertion(:final textInserted) => textInserted,
            TextEditingDeltaReplacement(:final replacementText) =>
              replacementText,
            _ => null,
          };
    if (inserted != null) {
      _commitInputText(
        finalMarkedText ?? inserted,
        fromComposition: fromComposition,
      );
    } else if (!wasVisible &&
        !hasActiveComposition &&
        (delta is TextEditingDeltaDeletion ||
            (delta == null &&
                previous.text == _sentinel.text &&
                _value.text.isEmpty &&
                _value.selection.isValid))) {
      final suppress = _committedCompositionEdit == .suppressNextDeletionDelta;
      _committedCompositionEdit = .none;
      _value = _sentinel;
      if (!suppress) {
        _clearNewlineActionSuppression();
        // The platform counts UTF-16 code units. A surrogate pair is one key.
        onDelete?.call(
          delta is TextEditingDeltaDeletion
              ? delta.textDeleted.runes.length
              : 1,
        );
      }
    } else if (wasVisible || delta == null) {
      final text =
          finalMarkedText ?? _value.text.substring(_value.contentStart);
      if (text.isNotEmpty) {
        _commitInputText(text, fromComposition: wasVisible);
      } else if (wasVisible) {
        _committedCompositionEdit = .none;
        if (!hasActiveComposition) _value = _sentinel;
      }
    }
  }

  void _clearNewlineActionSuppression() {
    _newlineActionDedupeTimer?.cancel();
    _newlineActionDedupeTimer = null;
    _newlines = 0;
  }

  void _commitInputText(String text, {required bool fromComposition}) {
    _committedCompositionEdit =
        text.isNotEmpty &&
            (fromComposition || text.codeUnits.any((unit) => unit > 0x7f))
        ? .pending
        : .none;
    _value = _sentinel;
    _commitText(text);
  }

  void _commitNewlines(int count) {
    final old = _newlines;
    _newlines += count;
    if (_newlines == 0) return _clearNewlineActionSuppression();
    // A partial duplicate must not extend the original deadline.
    if (_newlines.sign != count.sign) return;
    _newlineActionDedupeTimer?.cancel();
    _newlineActionDedupeTimer = Timer(
      _newlineActionDedupeWindow,
      _clearNewlineActionSuppression,
    );
    final emit = old.sign == count.sign ? count.abs() : _newlines.abs();
    final connection = _connection;
    for (var i = 0; i < emit; i++) {
      onNewline?.call();
      if (connection != _activeConnection) return;
    }
  }

  void _commitText(String text) {
    if (_onlyNewlinesPattern.hasMatch(text)) {
      _commitNewlines(_newlinePattern.allMatches(text).length);
      return;
    }

    _clearNewlineActionSuppression();

    if (text.isNotEmpty) {
      onTextCommitted?.call(
        text.contains('\n') ? text.replaceAll(_newlinePattern, '\r') : text,
      );
    }
  }

  // Delta normalization can omit unchanged parts of the old marked range.
  // Map only that range, not the whole editor buffer (which may include
  // already-committed text). A null result preserves explicit delta handling.
  String? _finalMarkedText(TextEditingValue previous, TextEditingDelta? delta) {
    final range = previous.composing;
    final start = previous.markedStart;
    final ownedBuffer =
        start == previous.contentStart && range.end == previous.text.length;
    if (delta == null) {
      final mark = _mappedMark(previous);
      // Some clients drop the placeholder on commit.
      return mark?.textInside(_value.text) ?? (ownedBuffer ? null : '');
    }
    final hasExplicitText =
        delta is TextEditingDeltaInsertion ||
        delta is TextEditingDeltaReplacement;
    if (delta.oldText != previous.text) {
      // A non-text finalization can carry a newer authoritative whole-buffer
      // value. Use it only if the prior mark owned the entire buffer.
      return hasExplicitText || ownedBuffer ? null : '';
    }
    final edited = switch (delta) {
      TextEditingDeltaInsertion(:final insertionOffset) => TextRange.collapsed(
        insertionOffset,
      ),
      TextEditingDeltaReplacement(:final replacedRange) => replacedRange,
      TextEditingDeltaDeletion(:final deletedRange) => deletedRange,
      _ => null,
    };
    if (edited == null) return previous.terminalComposingText;
    if (edited.start < start || edited.end > range.end) {
      return hasExplicitText ? null : '';
    }
    final end = range.end + _value.text.length - previous.text.length;
    return _value.text.substring(start, end);
  }

  void _finishBatch() {
    if (_committedCompositionEdit == .suppressNextDeletionDelta) {
      _committedCompositionEdit = .none;
    }
    // A later delta in this batch may have started a new composition. An
    // intermediate reset would erase that mark in the platform editor.
    if (!identical(_value, _sentinel)) return;
    _activeConnection?.setEditingState(_value);
  }

  // Prefixes and suffixes outside the mark can already have been committed.
  // Only reuse the old range when its surroundings still match the edit.
  TextRange? _mappedMark(TextEditingValue previous) {
    final start = previous.markedStart;
    final end =
        previous.composing.end + _value.text.length - previous.text.length;
    if (end < start ||
        !_value.text.startsWith(previous.text.substring(0, start)) ||
        !_value.text.endsWith(
          previous.text.substring(previous.composing.end),
        )) {
      return null;
    }
    return TextRange(start: start, end: end);
  }

  void _openConnection() {
    final connection = TextInput.attach(this, _configuration);
    _connection = connection;
    // The web engine only enables the DOM editor on TextInput.show.
    if (kIsWeb) connection.show();
    _value = _sentinel;
    connection.setEditingState(_value);
  }
}

enum _CommittedCompositionEdit() {
  none,
  pending,
  suppressNextDeletionDelta,
}

/// Extracts terminal-owned text from Flutter's sentinel editing value.
extension _EditingValue on TextEditingValue {
  int get contentStart => text.startsWith(TextInputSession._sentinel.text)
      ? TextInputSession._sentinel.text.length
      : 0;

  bool get hasTerminalComposingRange =>
      isComposingRangeValid && !composing.isCollapsed;

  bool get hasVisiblePreedit =>
      hasTerminalComposingRange && markedStart < composing.end;

  int get markedStart => composing.start == 0 ? contentStart : composing.start;

  String get terminalComposingText =>
      hasVisiblePreedit ? text.substring(markedStart, composing.end) : '';
}
