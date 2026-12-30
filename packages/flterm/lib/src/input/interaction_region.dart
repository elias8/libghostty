import 'package:flutter/foundation.dart' show ValueGetter, ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:libghostty/libghostty.dart'
    show Mods, MouseAction, MouseButton, Position, Selection;
import 'package:meta/meta.dart';

import '../foundation.dart';
import '../links/link_interaction.dart';
import '../links/link_settings.dart';
import 'input_message.dart';
import 'input_modifiers.dart';
import 'primitive_gesture_detector.dart';
import 'scroll_gesture_region.dart';
import 'selection_handles.dart';
import 'selection_modifier.dart';
import 'selection_session.dart';

_MouseTarget _mouseTarget(InteractionRegion value) =>
    (send: value.onMouseInput, readVirtualMods: value.readVirtualMods);

typedef _MouseTarget = ({
  ValueChanged<MouseInput> send,
  ValueGetter<Mods> readVirtualMods,
});

typedef _SelectionSnapshot = ({Position? start, Position? end, bool rectangle});

/// Owns pointer-sequence arbitration for one terminal view.
///
/// It keeps mouse reporting, selection, link activation, and cancellation on
/// the same pointer identity. Terminal-directed wheel, touch, and trackpad
/// motion is delegated to [ScrollGestureRegion]. All resulting terminal
/// actions cross focused input and selection modules as normalized values.
///
/// Pointer ownership is decided once per sequence. Modifier changes may alter
/// the shape of an active selection, but they do not transfer the sequence to
/// link activation or terminal mouse reporting. Cancellation releases every
/// owned interaction before another pointer can claim it.
@internal
final class const InteractionRegion({
  super.key,
  final ValueChanged<ActivatedLink>? onLinkActivate,
  final ValueGetter<bool>? onContentInteraction,
  required final Widget child,
  required final LinkInteraction links,
  required final CellMetrics metrics,
  required final SelectionInteraction selection,
  required final ValueListenable<TerminalInteractionState> interaction,
  required final ValueChanged<MouseInput> onMouseInput,
  required final ValueChanged<ScrollInput> onScrollInput,
  required final ValueGetter<Mods> readVirtualMods,
  required final ValueGetter<bool?> readMouseShiftCapture,
  required final Color terminalBackground,
  required final ValueChanged<int> onViewportRowChanged,
  final TerminalGestureSettings settings = const TerminalGestureSettings(),
  final ScrollPhysics scrollPhysics = const ClampingScrollPhysics(),
}) extends StatefulWidget {
  @override
  State<InteractionRegion> createState() => _InteractionRegionState();
}

final class _InteractionRegionState() extends State<InteractionRegion> {
  static const _mouseButtons = <int, MouseButton>{
    kPrimaryMouseButton: .left,
    kMiddleMouseButton: .middle,
    kSecondaryMouseButton: .right,
    kBackMouseButton: .eight,
    kForwardMouseButton: .nine,
  };
  static const _supportedMouseButtons =
      kPrimaryMouseButton |
      kMiddleMouseButton |
      kSecondaryMouseButton |
      kBackMouseButton |
      kForwardMouseButton;

  final _activePointers = <int, _TrackedPointer>{};
  _TwoFingerTap? _twoFingerTap;
  _DragState? _drag;
  int? _interactionPointer;
  Duration? _interactionTimeStamp;
  var _linkPressActive = false;
  Position? _pressCell;
  var _selectionGestureUpdate = false;
  var _selectionHandleDragActive = false;
  _SelectionSnapshot? _visibleHandleSelectionSnapshot;
  var _selectionHandlesVisible = false;
  var _terminalDragActive = false;
  var _terminalOwnsInteraction = false;
  var _consumeTap = false;

  Mods get _currentMods => readPointerModifiers(widget.readVirtualMods());

  @override
  Widget build(BuildContext context) {
    final interaction = RawGestureDetector(
      gestures: {
        _ContentInputGateRecognizer:
            GestureRecognizerFactoryWithHandlers<_ContentInputGateRecognizer>(
              () => _ContentInputGateRecognizer(
                debugOwner: this,
                consume: _consumeContentInteraction,
              ),
              (recognizer) => recognizer.consume = _consumeContentInteraction,
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _handleTrackedDown,
        onPointerMove: _handleTrackedMove,
        onPointerHover: _handleTrackedHover,
        onPointerUp: _handleTrackedUp,
        onPointerCancel: _handleTrackedCancel,
        child: ScrollGestureRegion(
          metrics: widget.metrics,
          readVirtualMods: widget.readVirtualMods,
          onScrollInput: widget.onScrollInput,
          physics: widget.scrollPhysics,
          interaction: widget.interaction,
          onScrollStart: _handleScrollStart,
          onContentInteraction: _consumeContentInteraction,
          child: PrimitiveGestureDetector(
            onTapDown: _handleTapDown,
            onTapUp: _handleTapUp,
            onDragStart: _handleDragStart,
            onDragUpdate: _handleDragUpdate,
            onDragEnd: _endDrag,
            onLongPressStart: _handleLongPressStart,
            onLongPressMoveUpdate: _handleLongPressMoveUpdate,
            onLongPressUp: _endDrag,
            child: widget.child,
          ),
        ),
      ),
    );
    return Stack(
      clipBehavior: .none,
      children: [
        interaction,
        Positioned.fill(
          child: TerminalSelectionHandles(
            selection: widget.selection,
            readVirtualMods: widget.readVirtualMods,
            onViewportRowChanged: widget.onViewportRowChanged,
            metrics: widget.metrics,
            visible:
                _selectionHandlesVisible &&
                widget.settings.touchSelectionHandles,
            magnifierConfiguration: widget.settings.magnifierConfiguration,
            onDragStateChanged: (active) => _selectionHandleDragActive = active,
            onContentInteraction: _consumeContentInteraction,
            terminalBackground: widget.terminalBackground,
            blockSelectionModifier: widget.settings.blockSelectionModifier,
          ),
        ),
      ],
    );
  }

  @override
  void didUpdateWidget(InteractionRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selectionChanged = widget.selection != oldWidget.selection;
    final inputChanged =
        widget.readVirtualMods != oldWidget.readVirtualMods ||
        widget.onMouseInput != oldWidget.onMouseInput ||
        widget.onScrollInput != oldWidget.onScrollInput;
    if (selectionChanged) {
      oldWidget.selection.removeListener(_handleSelectionChanged);
      widget.selection.addListener(_handleSelectionChanged);
      _interactionPointer = null;
      _interactionTimeStamp = null;
      _terminalDragActive = false;
      _terminalOwnsInteraction = false;
    }
    if (widget.links != oldWidget.links && _linkPressActive) {
      _linkPressActive = false;
      oldWidget.links.cancel();
    }
    if (widget.metrics != oldWidget.metrics ||
        selectionChanged ||
        inputChanged) {
      _selectionHandleDragActive = false;
      _visibleHandleSelectionSnapshot = null;
      _selectionHandlesVisible = false;
      final selection = selectionChanged
          ? oldWidget.selection
          : widget.selection;
      _cancelSelectionInteraction(selection);
      if (!selectionChanged && !inputChanged) widget.selection.invalidate();
    }
    if (inputChanged) {
      _releaseTrackedPointers();
    }
    if (!widget.settings.touchSelectionHandles) {
      _visibleHandleSelectionSnapshot = null;
      _selectionHandlesVisible = false;
    }
  }

  @override
  void dispose() {
    widget.selection.removeListener(_handleSelectionChanged);
    _cancelSelectionInteraction(widget.selection);
    _releaseTrackedPointers();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    widget.selection.addListener(_handleSelectionChanged);
  }

  void _autoScrollTick() {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _clearDrag();
      return;
    }
    if (Scrollable.maybeOf(context) == null) {
      _stopAutoScroll();
      return;
    }

    final drag = _drag;
    if (drag == null) {
      _stopAutoScroll();
      return;
    }

    _updateSelection(
      () => widget.selection.handleAutoscroll(
        SelectionPointerInput(
          pixelX: drag.localPosition.dx,
          pixelY: drag.localPosition.dy,
          rectangle: drag.lastRectangle,
        ),
      ),
    );
  }

  MouseButton? _buttonForDownEvent(PointerDownEvent event) {
    return switch (event.kind) {
      .touch => .left,
      .mouse => _mouseButtonForBit(
        smallestButton(event.buttons & _supportedMouseButtons),
      ),
      .stylus || .invertedStylus => _stylusButtonForMask(event.buttons),
      _ => null,
    };
  }

  void _cancelLinkPress() {
    if (!_linkPressActive) return;
    _linkPressActive = false;
    widget.links.cancel();
  }

  void _cancelSelectionInteraction(
    SelectionInteraction selection, {
    bool clearSelection = false,
  }) {
    if (clearSelection || _drag != null || _pressCell != null) {
      selection.cancelGesture();
    }
    _cancelLinkPress();
    _clearDrag();
    _pressCell = null;
  }

  void _cancelSelectionPress() {
    if (_pressCell == null) return;
    widget.selection.cancelGesture();
    _pressCell = null;
  }

  void _clearDrag() {
    if (_drag == null) return;
    HardwareKeyboard.instance.removeHandler(_handleModifierKey);
    _stopAutoScroll();
    _drag = null;
  }

  void _endDrag() {
    if (_terminalDragActive) {
      _terminalDragActive = false;
      _terminalOwnsInteraction = false;
      return;
    }
    final drag = _drag;
    if (drag == null) return;
    _releaseSelectionPress(drag.cell);
    _clearDrag();
    _cancelLinkPress();
    _terminalOwnsInteraction = false;
  }

  void _handleDragStart(DragStartDetails details) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      return;
    }
    Focus.maybeOf(context)?.requestFocus();
    _cancelLinkPress();
    if (_terminalOwnsInteraction) {
      _terminalDragActive = true;
      return;
    }
    if (!widget.settings.dragSelection) {
      _cancelSelectionPress();
      return;
    }

    _startDrag(
      details.localPosition,
      beginPress: _pressCell == null,
      timeStamp: details.sourceTimeStamp ?? _interactionTimeStamp,
    );
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _clearDrag();
      return;
    }
    if (_drag != null) _updateDrag(details.localPosition);
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _clearDrag();
      return;
    }
    if (_drag != null) _updateDrag(details.localPosition);
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      return;
    }
    Focus.maybeOf(context)?.requestFocus();
    if (_terminalOwnsInteraction) return;
    if (!widget.settings.longPressSelection) {
      _cancelSelectionPress();
      return;
    }
    _startDrag(
      details.localPosition,
      rectangle: widget.settings.longPressSelectionShape == .rectangle,
      beginPress: _pressCell == null,
      timeStamp: _interactionTimeStamp,
    );
    if (widget.settings.touchSelectionHandles && !_selectionHandlesVisible) {
      _visibleHandleSelectionSnapshot = _selectionSnapshotOf(
        widget.selection.selection,
      );
      setState(() => _selectionHandlesVisible = true);
    }
  }

  bool _handleModifierKey(KeyEvent _) {
    final drag = _drag;
    if (drag != null) _updateDrag(drag.localPosition);
    return false;
  }

  void _handleScrollStart(PointerDeviceKind kind) {
    _hideSelectionHandles();
    _cancelSelectionInteraction(widget.selection, clearSelection: true);
    if (kind == .touch) {
      Focus.maybeOf(context)?.requestFocus();
      _activePointers.removeWhere((_, pointer) => pointer.kind == .touch);
    }
  }

  bool _consumeContentInteraction() =>
      widget.onContentInteraction?.call() ?? false;

  void _handleSelectionChanged() {
    if (!_selectionHandlesVisible) return;
    final selectionSnapshot = _selectionSnapshotOf(widget.selection.selection);
    if (_selectionGestureUpdate || _selectionHandleDragActive) {
      _visibleHandleSelectionSnapshot = selectionSnapshot;
      return;
    }
    if (selectionSnapshot != _visibleHandleSelectionSnapshot) {
      _hideSelectionHandles();
    }
  }

  void _handleSelectionPress(Offset position, Duration? timeStamp) {
    final settings = widget.settings;
    final cell = widget.metrics.cellAt(position);
    _updateSelection(
      () => widget.selection.handlePress(
        SelectionPressInput(
          pixelX: position.dx,
          pixelY: position.dy,
          behaviors: settings.selectionBehaviors,
          wordBoundaries: settings.wordBoundaries,
          repeatDistance: kDoubleTapSlop,
          repeatInterval: kDoubleTapTimeout,
          timeStamp: timeStamp ?? Duration.zero,
          fullWidthLine: settings.lineSelectMode == .full,
        ),
      ),
    );
    _pressCell = cell;
  }

  void _handleTapDown(TapDownDetails details, Duration timeStamp) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      return;
    }
    _hideSelectionHandles();
    Focus.maybeOf(context)?.requestFocus();
    if (_terminalOwnsInteraction) return;
    if (widget.links.handlePress(
      localPosition: details.localPosition,
      metrics: widget.metrics,
      pointerKind: details.kind ?? .mouse,
      virtualMods: widget.readVirtualMods(),
    )) {
      _linkPressActive = true;
      _cancelSelectionPress();
      return;
    }
    _handleSelectionPress(details.localPosition, timeStamp);
  }

  void _handleTapUp(TapUpDetails details) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = false;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      _terminalOwnsInteraction = false;
      return;
    }
    if (_linkPressActive) {
      _linkPressActive = false;
      final link = widget.links.handleRelease(
        localPosition: details.localPosition,
        metrics: widget.metrics,
      );
      if (link != null) widget.onLinkActivate?.call(link);
      _terminalOwnsInteraction = false;
      return;
    }
    if (_terminalOwnsInteraction) {
      _terminalOwnsInteraction = false;
      return;
    }
    if (_pressCell == null && _tracksMouseButtons()) {
      return;
    }
    _releaseSelectionPress(widget.metrics.cellAt(details.localPosition));
  }

  void _handleTrackedCancel(PointerCancelEvent event) {
    _consumeTap = false;
    final tap = _twoFingerTap;
    if (tap != null) {
      tap.cancel(event.pointer);
      if (tap.done) _twoFingerTap = null;
    }
    final pointer = _activePointers[event.pointer];
    if (pointer != null && pointer.kind != .touch) {
      _cancelTrackedPointer(event.pointer, event.localPosition);
    } else {
      _activePointers.remove(event.pointer);
    }
    if (_interactionPointer != event.pointer) return;
    _interactionPointer = null;
    _interactionTimeStamp = null;
    _terminalDragActive = false;
    _terminalOwnsInteraction = false;
    _cancelSelectionPress();
    _cancelLinkPress();
    _clearDrag();
  }

  void _handleTrackedDown(PointerDownEvent event) {
    if (_activePointers.containsKey(event.pointer)) return;
    if (_consumeContentInteraction()) {
      _consumeTap = true;
      _interactionPointer = event.pointer;
      _interactionTimeStamp = event.timeStamp;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      return;
    }
    final button = _tracksMouseButtons() ? _buttonForDownEvent(event) : null;
    if (_interactionPointer == null) {
      _interactionPointer = event.pointer;
      _interactionTimeStamp = event.timeStamp;
      _terminalOwnsInteraction = button != null;
    }
    if (button == null) return;
    if (event.kind == .touch && _interactionPointer != event.pointer) {
      _handleSecondTouchDown(event);
      return;
    }

    final pointer = _TrackedPointer(
      button: button,
      kind: event.kind,
      position: event.localPosition,
      tapCandidate: event.kind == .touch,
      target: _mouseTarget(widget),
    );
    _activePointers[event.pointer] = pointer;
    if (event.kind == .mouse) {
      _updateMouseButtons(pointer, event.buttons, event.localPosition);
      return;
    }
    if (event.kind == .stylus || event.kind == .invertedStylus) {
      _updateStylusButton(pointer, event.buttons, event.localPosition);
    }
  }

  void _handleTrackedHover(PointerHoverEvent event) {
    if (widget.interaction.value.mouseTracking == .none) return;
    if (!_isHoverKind(event.kind)) return;
    _sendMouseEvent(.motion, event.localPosition, target: _mouseTarget(widget));
  }

  void _handleTrackedMove(PointerMoveEvent event) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      _cancelTrackedPointer(event.pointer, event.localPosition);
      return;
    }
    _twoFingerTap?.move(event.pointer, event.localPosition);
    final pointer = _activePointers[event.pointer];
    if (pointer == null) return;
    if (pointer.tapCandidate &&
        (event.localPosition - pointer.downPosition).distance > kTouchSlop) {
      pointer.tapCandidate = false;
    }
    if (pointer.kind == .touch) {
      pointer.position = event.localPosition;
      return;
    }
    final moved = pointer.position != event.localPosition;
    final reportPressed = _tracksMouseButtons();
    if (pointer.kind == .mouse) {
      _updateMouseButtons(
        pointer,
        event.buttons,
        event.localPosition,
        reportPress: reportPressed,
      );
    } else {
      _updateStylusButton(
        pointer,
        event.buttons,
        event.localPosition,
        reportPress: reportPressed,
      );
    }
    if (!moved || (event.buttons != 0 && !reportPressed)) return;
    _sendMouseEvent(
      .motion,
      event.localPosition,
      button: pointer.buttons == 0 ? null : pointer.button,
      target: pointer.target,
    );
  }

  void _handleTrackedUp(PointerUpEvent event) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = false;
      _cancelTrackedPointer(event.pointer, event.localPosition);
      if (_interactionPointer == event.pointer) {
        _interactionPointer = null;
        _interactionTimeStamp = null;
      }
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      return;
    }
    _releaseTwoFingerTap(event.pointer);
    _releaseTrackedPointer(event.pointer, event.localPosition);
    if (_interactionPointer == event.pointer) {
      _interactionPointer = null;
      _interactionTimeStamp = null;
    }
  }

  /// A second finger on a touch screen turns the tap into a right click, the
  /// way a trackpad's two-finger click does. The first finger's left click is
  /// withdrawn; travel or a third finger leaves the pair to scroll and pinch.
  void _handleSecondTouchDown(PointerDownEvent event) {
    final first = _activePointers[_interactionPointer];
    final tap = _twoFingerTap;
    if (tap != null) {
      tap.add(event.pointer, event.localPosition);
      return;
    }
    if (first == null || first.kind != .touch) return;
    first.tapCandidate = false;
    _twoFingerTap = _TwoFingerTap(first.downPosition, target: first.target)
      ..add(_interactionPointer!, first.position)
      ..add(event.pointer, event.localPosition);
  }

  void _releaseTwoFingerTap(int pointer) {
    final tap = _twoFingerTap;
    if (tap == null || !tap.release(pointer)) return;
    if (!tap.aborted && !tap.fired) {
      tap.fired = true;
      final mods = readPointerModifiers(tap.target.readVirtualMods());
      for (final action in const [MouseAction.press, MouseAction.release]) {
        tap.target.send(
          MouseInput(
            action: action,
            anyButtonPressed: action == .press,
            button: .right,
            mods: mods,
            pixelX: tap.anchor.dx,
            pixelY: tap.anchor.dy,
          ),
        );
      }
    }
    if (tap.done) _twoFingerTap = null;
  }

  void _hideSelectionHandles() {
    if (!_selectionHandlesVisible) return;
    _visibleHandleSelectionSnapshot = null;
    setState(() => _selectionHandlesVisible = false);
  }

  bool _isBlockModifierPressed() {
    return isSelectionModifierPressed(
      widget.settings.blockSelectionModifier,
      _currentMods,
    );
  }

  bool _isHoverKind(PointerDeviceKind kind) => switch (kind) {
    .mouse || .stylus || .invertedStylus => true,
    _ => false,
  };

  bool _tracksMouseButtons() {
    if (widget.interaction.value.mouseTracking == .none) return false;
    if (!HardwareKeyboard.instance.isShiftPressed &&
        !widget.readVirtualMods().hasShift) {
      return true;
    }
    return switch (widget.settings.mouseShiftCapture) {
      .alwaysLocal => false,
      .alwaysApplication => true,
      .preferLocal => widget.readMouseShiftCapture() ?? false,
      .preferApplication => widget.readMouseShiftCapture() ?? true,
    };
  }

  MouseButton? _mouseButtonForBit(int button) => _mouseButtons[button];

  void _releaseSelectionPress([Position? cell]) {
    final releaseCell = cell ?? _pressCell;
    if (releaseCell == null) return;
    _updateSelection(() => widget.selection.handleRelease(releaseCell));
    _pressCell = null;
  }

  void _releaseTrackedPointer(int pointerId, Offset position) {
    final pointer = _activePointers[pointerId];
    if (pointer == null) return;
    pointer.position = position;
    if (pointer.kind == .mouse) {
      _updateMouseButtons(pointer, 0, position);
    } else if (pointer.kind == .stylus || pointer.kind == .invertedStylus) {
      _updateStylusButton(pointer, 0, position);
    } else if (pointer.kind == .touch && pointer.tapCandidate) {
      pointer.buttons = kPrimaryButton;
      _sendMouseEvent(
        .press,
        position,
        button: pointer.button,
        target: pointer.target,
      );
      pointer.buttons = 0;
      _sendMouseEvent(
        .release,
        position,
        button: pointer.button,
        target: pointer.target,
      );
    }
    _activePointers.remove(pointerId);
  }

  void _cancelTrackedPointer(int pointerId, Offset position) {
    final pointer = _activePointers[pointerId];
    if (pointer == null) return;
    if (pointer.kind == .touch) {
      _activePointers.remove(pointerId);
    } else {
      _releaseTrackedPointer(pointerId, position);
    }
  }

  void _releaseTrackedPointers() {
    _activePointers.removeWhere((_, pointer) => pointer.kind == .touch);
    while (_activePointers.isNotEmpty) {
      final entry = _activePointers.entries.first;
      _releaseTrackedPointer(entry.key, entry.value.position);
    }
  }

  _SelectionSnapshot? _selectionSnapshotOf(Selection? selection) {
    if (selection == null) return null;
    return (
      start: selection.start.positionIn(.viewport),
      end: selection.end.positionIn(.viewport),
      rectangle: selection.rectangle,
    );
  }

  void _sendMouseEvent(
    MouseAction action,
    Offset position, {
    MouseButton? button,
    required _MouseTarget target,
  }) {
    target.send(
      MouseInput(
        action: action,
        anyButtonPressed: _activePointers.values.any(
          (pointer) => pointer.buttons != 0,
        ),
        button: button,
        mods: readPointerModifiers(target.readVirtualMods()),
        pixelX: position.dx,
        pixelY: position.dy,
      ),
    );
  }

  void _startAutoScroll() {
    if (Scrollable.maybeOf(context) == null) return;
    widget.selection.startAutoscroll(.pointer, _autoScrollTick);
  }

  void _startDrag(
    Offset position, {
    bool rectangle = false,
    bool beginPress = false,
    required Duration? timeStamp,
  }) {
    final cell = widget.metrics.cellAt(position);
    final block = rectangle || _isBlockModifierPressed();
    if (_drag == null) HardwareKeyboard.instance.addHandler(_handleModifierKey);
    _drag = _DragState(
      cell,
      position,
      fixedRectangle: rectangle,
      lastRectangle: block,
    );
    if (beginPress) _handleSelectionPress(position, timeStamp);
  }

  void _stopAutoScroll() {
    widget.selection.stopAutoscroll(.pointer);
  }

  MouseButton? _stylusButtonForMask(int buttons) {
    const supported =
        kStylusContact | kPrimaryStylusButton | kSecondaryStylusButton;
    if (buttons & ~supported != 0) return null;
    final barrel = buttons & (kPrimaryStylusButton | kSecondaryStylusButton);
    return switch (barrel) {
      0 when buttons == kStylusContact => .left,
      kPrimaryStylusButton => .right,
      kSecondaryStylusButton => .middle,
      _ => null,
    };
  }

  void _updateDrag(Offset position) {
    if (_consumeTap || _consumeContentInteraction()) {
      _consumeTap = true;
      _cancelLinkPress();
      _cancelSelectionInteraction(widget.selection, clearSelection: true);
      _clearDrag();
      return;
    }
    final drag = _drag;
    if (drag == null) return;
    final cell = widget.metrics.cellAt(position);
    drag.cell = cell;
    drag.localPosition = position;

    final visibleRows = widget.selection.rows;
    if (visibleRows > 0) {
      if (cell.row < 0 || cell.row >= visibleRows) {
        _startAutoScroll();
      } else {
        _stopAutoScroll();
      }
    }

    final clampedRow = visibleRows > 0
        ? cell.row.clamp(0, visibleRows - 1)
        : cell.row;
    final clampedCell = Position(row: clampedRow, col: cell.col);
    final rectangle = drag.fixedRectangle || _isBlockModifierPressed();
    if (clampedCell == drag.lastCell && rectangle == drag.lastRectangle) {
      return;
    }
    drag.lastCell = clampedCell;
    drag.lastRectangle = rectangle;

    _updateSelection(
      () => widget.selection.handleDrag(
        SelectionPointerInput(
          pixelX: position.dx,
          pixelY: position.dy,
          rectangle: rectangle,
        ),
      ),
    );
  }

  void _updateMouseButtons(
    _TrackedPointer pointer,
    int buttons,
    Offset position, {
    bool reportPress = true,
  }) {
    final nextPhysical = buttons & _supportedMouseButtons;
    final previousButtons = pointer.buttons;
    final removed = previousButtons & ~nextPhysical;
    final added = reportPress ? nextPhysical & ~pointer.physicalButtons : 0;
    pointer.physicalButtons = nextPhysical;
    pointer.buttons = (previousButtons & nextPhysical) | added;

    for (final entry in _mouseButtons.entries) {
      if (removed & entry.key == 0) continue;
      _sendMouseEvent(
        .release,
        position,
        button: entry.value,
        target: pointer.target,
      );
    }

    for (final entry in _mouseButtons.entries) {
      if (added & entry.key == 0) continue;
      pointer.button = entry.value;
      _sendMouseEvent(
        .press,
        position,
        button: entry.value,
        target: pointer.target,
      );
    }

    if (pointer.buttons != 0 &&
        !_mouseButtons.entries.any(
          (entry) =>
              entry.value == pointer.button && pointer.buttons & entry.key != 0,
        )) {
      pointer.button = _mouseButtonForBit(smallestButton(pointer.buttons))!;
    }
    pointer.position = position;
  }

  void _updateSelection(VoidCallback update) {
    _selectionGestureUpdate = true;
    try {
      update();
    } finally {
      _selectionGestureUpdate = false;
    }
  }

  void _updateStylusButton(
    _TrackedPointer pointer,
    int buttons,
    Offset position, {
    bool reportPress = true,
  }) {
    final previousButton = pointer.buttons == 0 ? null : pointer.button;
    final previousPhysical = _stylusButtonForMask(pointer.physicalButtons);
    final nextPhysical = _stylusButtonForMask(buttons);
    final nextButton = previousPhysical == nextPhysical
        ? previousButton
        : reportPress
        ? nextPhysical
        : null;
    pointer.physicalButtons = buttons;
    pointer.buttons = nextButton == null ? 0 : kPrimaryButton;

    if (previousButton != nextButton) {
      if (previousButton != null) {
        _sendMouseEvent(
          .release,
          position,
          button: previousButton,
          target: pointer.target,
        );
      }
      if (nextButton != null) {
        pointer.button = nextButton;
        _sendMouseEvent(
          .press,
          position,
          button: nextButton,
          target: pointer.target,
        );
      }
    }
    pointer.position = position;
  }
}

final class _ContentInputGateRecognizer({
  required Object debugOwner,
  required var ValueGetter<bool> consume,
}) extends OneSequenceGestureRecognizer {
  this : super(debugOwner: debugOwner);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (!consume()) return;
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    if (!consume()) return;
    startTrackingPointer(event.pointer);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'content input gate';
}

final class _DragState(
  var Position cell,
  var Offset localPosition, {
  required final bool fixedRectangle,
  required var bool lastRectangle,
}) {
  Position? lastCell;
}

final class _TrackedPointer({
  required var MouseButton button,
  required final PointerDeviceKind kind,
  required var Offset position,
  required var bool tapCandidate,
  required final _MouseTarget target,
}) {
  final downPosition = position;
  var buttons = 0;
  // A locally routed chord must not turn into a delayed press when Shift lifts.
  var physicalButtons = 0;
}

final class _TwoFingerTap {
  static const _moveSlop = 16.0;

  /// Where the first finger landed: the click goes where a left tap would
  /// have.
  final Offset anchor;
  final _MouseTarget target;
  final _downs = <int, Offset>{};

  /// The pair travelled, or a third finger joined: no click.
  var aborted = false;

  /// The first finger to lift already reported the click.
  var fired = false;

  _TwoFingerTap(this.anchor, {required this.target});

  bool get done => _downs.isEmpty;

  void add(int pointer, Offset position) {
    _downs[pointer] = position;
    if (_downs.length > 2) aborted = true;
  }

  void cancel(int pointer) {
    _downs.remove(pointer);
    aborted = true;
  }

  void move(int pointer, Offset position) {
    final down = _downs[pointer];
    if (down != null && (position - down).distance > _moveSlop) {
      aborted = true;
    }
  }

  /// Forgets [pointer]; false when it is not one of this tap's fingers.
  bool release(int pointer) => _downs.remove(pointer) != null;
}
