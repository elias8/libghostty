import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show TextMagnifierConfiguration;
import 'package:libghostty/libghostty.dart' show SelectionGestureBehaviors;

/// A modifier key used to trigger gesture behaviors.
///
/// Used by [TerminalGestureSettings.blockSelectionModifier] to choose
/// which held key switches from normal to block selection during drag.
enum GestureModifier { alt, control, meta, shift }

/// How Shift affects mouse-button reporting while terminal tracking is active.
///
/// The running terminal application can request local selection or reporting
/// with XTSHIFTESCAPE. Only the two preference policies honor that request.
/// Wheel and trackpad scroll reports do not use this policy.
enum MouseShiftCapture {
  /// Keep shifted button gestures local unless the application requests them.
  preferLocal,

  /// Report shifted button gestures unless the application opts out.
  preferApplication,

  /// Always keep shifted button gestures local.
  alwaysLocal,

  /// Always report shifted button gestures to the application.
  alwaysApplication,
}

/// Whether a line-wise selection includes its surrounding whitespace.
///
/// Used by [TerminalGestureSettings.lineSelectMode].
enum LineSelectMode {
  /// Trim leading and trailing whitespace.
  content,

  /// Keep the entire logical line, including indentation and trailing blanks.
  full,
}

/// Controls terminal selection affordances and Shift-modified mouse buttons.
///
/// Passed to [TerminalView.gestureSettings]. Unmodified terminal mouse
/// tracking and focus behavior are independent of selection settings.
///
/// ```dart
/// TerminalView(
///   controller: controller,
///   gestureSettings: TerminalGestureSettings(
///     selectionBehaviors: SelectionGestureBehaviors(
///       singleClick: .cell,
///       doubleClick: .line,
///       tripleClick: .word,
///     ),
///     blockSelectionModifier: .meta,
///     wordBoundaries: '/.',
///     dragSelection: false,
///   ),
/// )
/// ```
@immutable
final class TerminalGestureSettings {
  /// Whether mouse drag can extend terminal selection.
  ///
  /// Defaults to true. When false, drag gestures still request focus and mouse
  /// tracking still works, but they do not apply text selection.
  final bool dragSelection;

  /// Whether touch long press can start terminal selection.
  ///
  /// Defaults to true. When false, long press gestures still request focus, but
  /// they do not apply text selection.
  final bool longPressSelection;

  /// Whether touch selections show draggable endpoint handles.
  ///
  /// Defaults to true. Android and iOS handles follow their platform selection
  /// styles. Desktop mouse and trackpad selections never show handles. This
  /// setting does not disable long-press selection itself.
  final bool touchSelectionHandles;

  /// Magnifier shown while a touch selection handle is dragged.
  ///
  /// When null, flterm uses Flutter's [TextMagnifier] on Android and a
  /// terminal-themed, borderless lens on iOS. Both platforms include the local
  /// selection handle in the magnified content. Pass
  /// [TextMagnifierConfiguration.disabled] to disable only the magnifier.
  final TextMagnifierConfiguration? magnifierConfiguration;

  /// Whether the select-all keyboard shortcut can select terminal contents.
  ///
  /// Defaults to true. This only controls the shortcut; calling
  /// [TerminalController.selectAll] still selects programmatically.
  final bool selectAllShortcut;

  /// How a mouse gesture configured for line selection treats whitespace.
  ///
  /// [LineSelectMode.full] (default) includes whitespace and blank lines.
  /// [LineSelectMode.content] trims leading and trailing whitespace from
  /// endpoint lines while keeping blank lines spanned by a drag.
  /// Both respect Ghostty's semantic prompt boundaries.
  final LineSelectMode lineSelectMode;

  /// Modifier key that switches drag selection to block (rectangular) mode.
  ///
  /// Defaults to [GestureModifier.alt], matching most desktop terminals.
  /// Set to null to disable modifier-based block selection.
  /// This modifier also switches selection shape during touch-handle drags.
  ///
  /// In a tracked terminal, Shift may be captured by the application
  /// before it can switch local selection shape.
  final GestureModifier? blockSelectionModifier;

  /// Host policy for Shift-modified mouse-button gestures.
  final MouseShiftCapture mouseShiftCapture;

  /// Selection shape used for long-press gestures on touch devices.
  ///
  /// Defaults to [TerminalSelectionShape.normal] for linear text selection.
  /// Set to [TerminalSelectionShape.rectangle] to start a rectangular
  /// selection on long press.
  final TerminalSelectionShape longPressSelectionShape;

  /// Selection behavior table for press gestures.
  ///
  /// Defaults to standard terminal behavior: single-click cell selection,
  /// double-click word selection, and triple-click line selection.
  final SelectionGestureBehaviors selectionBehaviors;

  /// Characters that split words during word selection.
  ///
  /// Used when resolving double-click word selection and word-granular drags.
  /// Each Unicode scalar value in the string is treated as one word-boundary
  /// codepoint. When null, the terminal's default word boundaries are used.
  /// Passing an empty string explicitly makes every non-empty run selectable
  /// as one word.
  final String? wordBoundaries;

  const TerminalGestureSettings({
    this.dragSelection = true,
    this.selectAllShortcut = true,
    this.longPressSelection = true,
    this.touchSelectionHandles = true,
    this.magnifierConfiguration,
    this.lineSelectMode = .full,
    this.blockSelectionModifier = .alt,
    this.mouseShiftCapture = .preferLocal,
    this.selectionBehaviors = .standard,
    this.longPressSelectionShape = .normal,
    this.wordBoundaries,
  });

  @override
  int get hashCode => Object.hash(
    selectionBehaviors.singleClick,
    selectionBehaviors.doubleClick,
    selectionBehaviors.tripleClick,
    blockSelectionModifier,
    mouseShiftCapture,
    longPressSelectionShape,
    lineSelectMode,
    dragSelection,
    longPressSelection,
    touchSelectionHandles,
    magnifierConfiguration,
    selectAllShortcut,
    wordBoundaries,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TerminalGestureSettings &&
          selectionBehaviors.singleClick ==
              other.selectionBehaviors.singleClick &&
          selectionBehaviors.doubleClick ==
              other.selectionBehaviors.doubleClick &&
          selectionBehaviors.tripleClick ==
              other.selectionBehaviors.tripleClick &&
          blockSelectionModifier == other.blockSelectionModifier &&
          mouseShiftCapture == other.mouseShiftCapture &&
          longPressSelectionShape == other.longPressSelectionShape &&
          lineSelectMode == other.lineSelectMode &&
          dragSelection == other.dragSelection &&
          longPressSelection == other.longPressSelection &&
          touchSelectionHandles == other.touchSelectionHandles &&
          magnifierConfiguration == other.magnifierConfiguration &&
          selectAllShortcut == other.selectAllShortcut &&
          wordBoundaries == other.wordBoundaries;
}

/// Selection shape used for gestures that start without a keyboard modifier.
enum TerminalSelectionShape {
  /// Selects contiguous terminal text.
  normal,

  /// Selects a rectangular cell block.
  rectangle,
}
