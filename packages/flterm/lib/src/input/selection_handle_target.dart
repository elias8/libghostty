import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoTextSelectionControls, CupertinoTheme;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:libghostty/libghostty.dart' show Position, Selection;

import '../foundation/cell_metrics.dart';
import 'selection_session.dart';

final class const SelectionHandleTarget({
  super.key,
  required final SelectionHandleLayout layout,
  required final double lineHeight,
  required final TextSelectionControls controls,
  required final VoidCallback onDragEnd,
  required final GestureDragStartCallback onDragStart,
  required final GestureDragUpdateCallback onDragUpdate,
  required final Offset? peerAnchor,
}) extends StatelessWidget {
  static const _minimumInteractiveDimension = 48.0;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final visualSize = controls.getHandleSize(lineHeight);
          final size = Size(
            math.max(_minimumInteractiveDimension, visualSize.width),
            math.max(_minimumInteractiveDimension, visualSize.height),
          );
          final viewport = constraints.biggest;
          final origin = _targetOrigin(layout.anchor, size, viewport);
          final peerOrigin = peerAnchor == null
              ? null
              : _targetOrigin(peerAnchor!, size, viewport);
          final targetAnchor = layout.anchor - origin;
          final type = layout.leading
              ? TextSelectionHandleType.left
              : TextSelectionHandleType.right;
          final visualOrigin =
              targetAnchor - controls.getHandleAnchor(type, lineHeight);
          return Stack(
            clipBehavior: .none,
            children: [
              Positioned.fromRect(
                rect: origin & size,
                child: _ClosestHandleHitRegion(
                  anchor: targetAnchor,
                  peerAnchor: peerAnchor == null ? null : peerAnchor! - origin,
                  peerBounds: peerOrigin == null
                      ? null
                      : (peerOrigin - origin) & size,
                  child: RawGestureDetector(
                    key: ValueKey<SelectionEndpoint>(layout.endpoint),
                    behavior: .opaque,
                    gestures: {
                      _SelectionHandleDragRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                            _SelectionHandleDragRecognizer
                          >(
                            _SelectionHandleDragRecognizer.new,
                            (recognizer) => recognizer
                              ..dragStartBehavior = .down
                              ..onCancel = onDragEnd
                              ..onStart = onDragStart
                              ..onUpdate = onDragUpdate
                              ..onEnd = (_) => onDragEnd(),
                          ),
                    },
                    child: Stack(
                      clipBehavior: .none,
                      children: [
                        Positioned(
                          left: visualOrigin.dx,
                          top: visualOrigin.dy,
                          child: controls.buildHandle(
                            context,
                            type,
                            lineHeight,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Offset _targetOrigin(Offset anchor, Size target, Size viewport) => Offset(
    (anchor.dx - target.width / 2).clamp(
      0,
      math.max(0, viewport.width - target.width),
    ),
    (anchor.dy - target.height / 2).clamp(
      0,
      math.max(0, viewport.height - target.height),
    ),
  );
}

final class const _ClosestHandleHitRegion({
  required final Offset anchor,
  required final Offset? peerAnchor,
  required final Rect? peerBounds,
  required super.child,
}) extends SingleChildRenderObjectWidget {
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderClosestHandleHitRegion(anchor, peerAnchor, peerBounds);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderClosestHandleHitRegion renderObject,
  ) {
    renderObject
      ..anchor = anchor
      ..peerAnchor = peerAnchor
      ..peerBounds = peerBounds;
  }
}

final class _RenderClosestHandleHitRegion(
  var Offset anchor,
  var Offset? peerAnchor,
  var Rect? peerBounds,
) extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final peerAnchor = this.peerAnchor;
    if (peerAnchor != null &&
        peerBounds!.contains(position) &&
        (position - anchor).distanceSquared >
            (position - peerAnchor).distanceSquared) {
      return false;
    }
    return super.hitTest(result, position: position);
  }
}

final class _SelectionHandleDragRecognizer() extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(.accepted);
  }
}

typedef SelectionHandleLayout = ({
  bool leading,
  Offset anchor,
  SelectionEndpoint endpoint,
});

({SelectionHandleLayout? start, SelectionHandleLayout? end})
layoutSelectionHandles(Selection selection, CellMetrics metrics) {
  final startLeading = switch (selection.order) {
    .forward || .mirroredReverse => true,
    .reverse || .mirroredForward => false,
  };
  SelectionHandleLayout? layout(
    SelectionEndpoint endpoint,
    Position? position,
  ) {
    if (position == null) return null;
    final leading = endpoint == .start ? startLeading : !startLeading;
    return (
      endpoint: endpoint,
      leading: leading,
      anchor: Offset(
        (position.col + (leading ? 0 : 1)) * metrics.cellWidth,
        (position.row + 1) * metrics.cellHeight,
      ),
    );
  }

  return (
    start: layout(.start, selection.start.positionIn(.viewport)),
    end: layout(.end, selection.end.positionIn(.viewport)),
  );
}

Position positionForHandleDrag({
  required Offset anchor,
  required bool leading,
  required CellMetrics metrics,
}) {
  return Position(
    row: cellIndex(anchor.dy, metrics.cellHeight, trailing: true),
    col: cellIndex(anchor.dx, metrics.cellWidth, trailing: !leading),
  );
}

// The terminal uses a larger grabber than the stock Cupertino text field.
final selectionCupertinoHandleControls = _CupertinoHandleControls();
const _radius = 8.0;
const _stemTop = 2 * _radius - 2;

final class _CupertinoHandleControls() extends CupertinoTextSelectionControls {
  @override
  Size getHandleSize(double textLineHeight) =>
      Size(2 * _radius, textLineHeight + _stemTop);

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) {
    final size = getHandleSize(textLineHeight);
    return switch (type) {
      .left => size.bottomCenter(Offset.zero),
      .right => Offset(_radius, textLineHeight),
      .collapsed => size.center(Offset.zero),
    };
  }

  @override
  Widget buildHandle(
    BuildContext context,
    TextSelectionHandleType type,
    double textLineHeight, [
    VoidCallback? onTap,
  ]) {
    if (type == .collapsed) {
      return super.buildHandle(context, type, textLineHeight, onTap);
    }
    final handle = CustomPaint(
      size: getHandleSize(textLineHeight),
      painter: _CupertinoHandlePainter(
        CupertinoTheme.of(context).selectionHandleColor,
      ),
    );
    return type == .right
        ? Transform.rotate(angle: math.pi, child: handle)
        : handle;
  }
}

final class const _CupertinoHandlePainter(final Color color)
    extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.drawCircle(const Offset(_radius, _radius), _radius, paint);
    canvas.drawRect(
      Rect.fromLTRB(_radius - 1, _stemTop, _radius + 1, size.height),
      paint,
    );
  }

  @override
  bool shouldRepaint(_CupertinoHandlePainter oldDelegate) =>
      color != oldDelegate.color;
}
