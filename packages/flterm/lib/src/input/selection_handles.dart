import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:libghostty/libghostty.dart' show Mods;
import 'package:material_ui/material_ui.dart'
    show Theme, materialTextSelectionHandleControls;
import 'package:meta/meta.dart';

import '../foundation/cell_metrics.dart';
import '../foundation/terminal_gesture_settings.dart';
import 'input_modifiers.dart';
import 'selection_handle_target.dart';
import 'selection_magnifier.dart';
import 'selection_session.dart';

@internal
final class const TerminalSelectionHandles({
  super.key,
  required final bool visible,
  required final CellMetrics metrics,
  required final SelectionInteraction selection,
  final ValueChanged<bool>? onDragStateChanged,
  final ValueGetter<bool>? onContentInteraction,
  final TextMagnifierConfiguration? magnifierConfiguration,
  required final ValueGetter<Mods> readVirtualMods,
  required final Color terminalBackground,
  required final ValueChanged<int> onViewportRowChanged,
  final GestureModifier? blockSelectionModifier = .alt,
}) extends StatefulWidget {
  @override
  State<TerminalSelectionHandles> createState() => _SelectionHandlesState();
}

final class _SelectionHandlesState() extends State<TerminalSelectionHandles> {
  final _magnifierContext = GlobalKey();
  late final _magnifierHost = OverlayEntry(
    builder: (_) => SizedBox.expand(key: _magnifierContext),
  );
  late Offset _dragAnchor;
  late Offset _gesturePosition;
  late Offset _dragOffset;
  Offset _magnifierOverlayOrigin = .zero;
  SelectionEndpoint? _draggedEndpoint;
  SelectionMagnifier? _magnifier;

  MagnifierInfo get _magnifierInfo => SelectionMagnifier.geometry(
    context: context,
    gesture: _gesturePosition,
    anchor: _dragAnchor,
    metrics: widget.metrics,
    rows: widget.selection.rows,
  );

  @override
  Widget build(BuildContext context) {
    final scrollPosition = Scrollable.maybeOf(context)?.position;
    final changes = scrollPosition == null
        ? widget.selection
        : Listenable.merge([widget.selection, scrollPosition]);
    return LookupBoundary(
      child: Stack(
        clipBehavior: .none,
        children: [
          Positioned.fill(
            child: ListenableBuilder(
              listenable: changes,
              builder: _buildHandles,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Transform.translate(
                offset: -_magnifierOverlayOrigin,
                child: Overlay(
                  clipBehavior: .none,
                  initialEntries: [_magnifierHost],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHandles(BuildContext context, Widget? child) {
    final selection = widget.selection.selection;
    if (!widget.visible || selection == null) return const SizedBox.expand();
    final controls = switch (Theme.of(context).platform) {
      .android => materialTextSelectionHandleControls,
      .iOS => selectionCupertinoHandleControls,
      _ => null,
    };
    if (controls == null) return const SizedBox.expand();
    final layout = layoutSelectionHandles(selection, widget.metrics);
    Widget target(SelectionHandleLayout handle, SelectionHandleLayout? peer) =>
        SelectionHandleTarget(
          layout: handle,
          controls: controls,
          peerAnchor: peer?.anchor,
          lineHeight: widget.metrics.cellHeight,
          onDragStart: (details) => _startDrag(handle, details),
          onDragEnd: () => _endDrag(endpoint: handle.endpoint),
          onDragUpdate: (details) => _updateDrag(handle.endpoint, details),
        );
    return Stack(
      clipBehavior: .none,
      children: [
        if (layout.start case final start?) target(start, layout.end),
        if (layout.end case final end?) target(end, layout.start),
      ],
    );
  }

  @override
  void didUpdateWidget(TerminalSelectionHandles oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible ||
        widget.selection != oldWidget.selection ||
        widget.magnifierConfiguration != oldWidget.magnifierConfiguration ||
        widget.metrics != oldWidget.metrics ||
        widget.terminalBackground != oldWidget.terminalBackground) {
      _endDrag(owner: oldWidget.selection);
    }
  }

  @override
  void dispose() {
    _endDrag();
    _magnifierHost
      ..remove()
      ..dispose();
    super.dispose();
  }

  void _applyDrag() {
    if (widget.onContentInteraction?.call() ?? false) {
      _endDrag();
      return;
    }
    final endpoint = _draggedEndpoint;
    if (endpoint == null) return;
    final selection = widget.selection.selection;
    if (selection == null) return;
    final handles = layoutSelectionHandles(selection, widget.metrics);
    final moving = endpoint == .start ? handles.start : handles.end;
    if (moving == null) return;
    final position = positionForHandleDrag(
      anchor: _dragAnchor,
      leading: moving.leading,
      metrics: widget.metrics,
    );
    _magnifier?.update(_magnifierInfo);
    widget.selection.updateEndpoint(
      endpoint,
      position,
      rectangle:
          widget.blockSelectionModifier?.isPressed(widget.readVirtualMods()) ??
          false,
    );
  }

  int _autoScrollDirection() {
    if (_draggedEndpoint == null) return 0;
    final row = cellIndex(_dragAnchor.dy, widget.metrics.cellHeight);
    final rows = widget.selection.rows;
    if (row < 0) return -1;
    if (row >= rows) return 1;
    return 0;
  }

  void _autoScrollTick() {
    if (widget.onContentInteraction?.call() ?? false) {
      _endDrag();
      return;
    }
    final direction = _autoScrollDirection();
    final scrollbar = widget.selection.scrollbar;
    final maxOffset = scrollbar.total > scrollbar.visible
        ? scrollbar.total - scrollbar.visible
        : 0;
    final nextOffset = (scrollbar.offset + direction).clamp(0, maxOffset);
    if (nextOffset == scrollbar.offset) {
      widget.selection.stopAutoscroll(.handle);
      return;
    }
    widget.onViewportRowChanged(nextOffset);
    _applyDrag();
  }

  void _endDrag({SelectionEndpoint? endpoint, SelectionInteraction? owner}) {
    if (_draggedEndpoint == null) return;
    if (endpoint != null && endpoint != _draggedEndpoint) return;
    (owner ?? widget.selection).stopAutoscroll(.handle);
    HardwareKeyboard.instance.removeHandler(_handleModifierKey);
    _draggedEndpoint = null;
    _magnifier?.dispose();
    _magnifier = null;
    widget.onDragStateChanged?.call(false);
  }

  bool _handleModifierKey(KeyEvent _) {
    _applyDrag();
    return false;
  }

  void _startDrag(SelectionHandleLayout layout, DragStartDetails details) {
    if (_draggedEndpoint != null) return;
    if (widget.onContentInteraction?.call() ?? false) return;
    final box = context.findRenderObject()! as RenderBox;
    final overlayOrigin = box.localToGlobal(Offset.zero);
    if (overlayOrigin != _magnifierOverlayOrigin) {
      setState(() => _magnifierOverlayOrigin = overlayOrigin);
    }
    HardwareKeyboard.instance.addHandler(_handleModifierKey);
    _draggedEndpoint = layout.endpoint;
    _dragAnchor = layout.anchor;
    _dragOffset = layout.anchor - box.globalToLocal(details.globalPosition);
    _gesturePosition = details.globalPosition;
    widget.onDragStateChanged?.call(true);
    Focus.maybeOf(context)?.requestFocus();
    final magnifierContext = _magnifierContext.currentContext;
    if (magnifierContext == null) return;
    _magnifier = SelectionMagnifier(
      widget.magnifierConfiguration ??
          SelectionMagnifier.adaptive(context, widget.terminalBackground),
    )..show(magnifierContext, _magnifierInfo);
  }

  void _updateDrag(SelectionEndpoint endpoint, DragUpdateDetails details) {
    if (_draggedEndpoint != endpoint) return;
    final box = context.findRenderObject()! as RenderBox;
    _dragAnchor = box.globalToLocal(details.globalPosition) + _dragOffset;
    _gesturePosition = details.globalPosition;
    _applyDrag();
    if (_autoScrollDirection() == 0) {
      widget.selection.stopAutoscroll(.handle);
    } else {
      widget.selection.startAutoscroll(.handle, _autoScrollTick);
    }
  }
}
