import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart' show Offset;
import 'package:libghostty/libghostty.dart' show Mods, Position;

import '../foundation.dart';
import '../input/input_modifiers.dart';
import 'link_resolver.dart';
import 'link_settings.dart';
import 'link_snapshot.dart';
import 'logical_line.dart';

/// Finds links on demand and tracks which link the user pressed or hovered.
///
/// A style change only affects drawing. Changes to the text, viewport, or
/// matching rules discard the matches and cancel any pending press so a
/// release cannot open a different link.
@internal
final class LinkInteraction() extends ChangeNotifier {
  var _activationEnabled = false;
  LinkContext? _context;
  CellRange? _highlighted;
  var _idleStyle = const HyperlinkStyle();
  LinkSnapshot? _idleSnapshot;
  ({Offset position, CellMetrics metrics, Mods mods})? _hover;
  var _hoverDirty = false;
  Position? _lastHoverCell;
  ({Position cell, ActivatedLink link})? _pressCandidate;
  var _settings = const LinkSettings();
  LinkSnapshot? _snapshot;

  CellRange? get highlighted {
    if (_hoverDirty) _updateHover();
    return _highlighted;
  }

  /// Clears hover and press state without invalidating detected links.
  void cancel() {
    final changed = _highlighted != null || _pressCandidate != null;
    _clearInteraction();
    if (changed) notifyListeners();
  }

  void cancelHover() {
    final previous = _highlighted;
    _hover = null;
    _hoverDirty = false;
    _clearHoverHit();
    if (previous != _highlighted) notifyListeners();
  }

  CellRange? handleHover({
    required Offset localPosition,
    required CellMetrics metrics,
    required Mods virtualMods,
  }) {
    final previous = _highlighted;
    _hover = (position: localPosition, metrics: metrics, mods: virtualMods);
    final next = _updateHover();
    if (previous != next) notifyListeners();
    return next;
  }

  bool handlePress({
    required Offset localPosition,
    required CellMetrics metrics,
    required PointerDeviceKind pointerKind,
    required Mods virtualMods,
  }) {
    _pressCandidate = null;
    if (!_canActivate(pointerKind, virtualMods)) return false;

    final cell = metrics.cellAt(localPosition);
    final link = _context?.linkAt(cell, _settings);
    if (link == null) return false;

    _pressCandidate = (cell: cell, link: link);
    return true;
  }

  ActivatedLink? handleRelease({
    required Offset localPosition,
    required CellMetrics metrics,
  }) {
    final candidate = _pressCandidate;
    _pressCandidate = null;
    if (candidate == null) return null;

    final cell = metrics.cellAt(localPosition);
    return cell == candidate.cell ? candidate.link : null;
  }

  void invalidateContent() {
    _idleSnapshot = null;
    _snapshot = null;
    _pressCandidate = null;
    _lastHoverCell = null;
    _hoverDirty = _hover != null;
    if (!_hoverDirty) _clearHoverHit();
  }

  CellRange? refreshHover({
    required CellMetrics metrics,
    required Mods virtualMods,
  }) {
    final hover = _hover;
    if (hover == null) return _highlighted;
    return handleHover(
      localPosition: hover.position,
      metrics: metrics,
      virtualMods: virtualMods,
    );
  }

  /// Returns the current renderer snapshot, rebuilding it when needed.
  LinkSnapshot snapshot([LinkFrame? frame]) {
    if (_hoverDirty) _updateHover();
    return _snapshot ??= _buildSnapshot(frame);
  }

  void update({
    required LinkContext context,
    required LinkSettings settings,
    required bool activationEnabled,
    required HyperlinkStyle idleStyle,
  }) {
    final contextChanged = updateContext(context);
    final matchesChanged =
        !setEquals(_settings.types, settings.types) ||
        !listEquals(_settings.rules, settings.rules);
    final gestureChanged =
        _settings.modifier != settings.modifier ||
        _activationEnabled != activationEnabled;
    final styleChanged = _idleStyle != idleStyle;
    if (matchesChanged || styleChanged) {
      _idleSnapshot = _snapshot = null;
    }
    if (matchesChanged || gestureChanged) {
      _pressCandidate = null;
      _hoverDirty = _hover != null;
      _clearHoverHit();
    }
    _settings = settings;
    _activationEnabled = activationEnabled;
    _idleStyle = idleStyle;
    // Changing the terminal or its grid already schedules a repaint.
    if (!contextChanged && (matchesChanged || gestureChanged || styleChanged)) {
      notifyListeners();
    }
  }

  bool updateContext(LinkContext context) {
    if (_context == context) return false;
    _context = context;
    _idleSnapshot = _snapshot = null;
    _clearInteraction();
    return true;
  }

  LinkSnapshot _buildSnapshot(LinkFrame? frame) {
    final context = _context;
    if (context == null ||
        context.rows <= 0 ||
        context.cols <= 0 ||
        _settings.types.isEmpty) {
      return .empty;
    }
    if (!_needsIdleSnapshot()) {
      return LinkSnapshot.empty.withHighlighted(_highlighted);
    }
    final idle = _idleSnapshot ??= context.buildSnapshot(
      _settings,
      frame: frame,
    );
    return idle.withHighlighted(_highlighted);
  }

  bool _canActivate(PointerDeviceKind pointerKind, Mods virtualMods) {
    if (!_activationEnabled || _settings.types.isEmpty) return false;
    if (pointerKind != .mouse) return true;
    return _settings.modifier?.isPressed(virtualMods) ?? true;
  }

  void _clearHoverHit() {
    _lastHoverCell = null;
    if (_highlighted == null) return;
    _highlighted = null;
    _snapshot = null;
  }

  void _clearInteraction() {
    _pressCandidate = null;
    _hover = null;
    _hoverDirty = false;
    _clearHoverHit();
  }

  CellRange? _updateHover() {
    final hover = _hover!;
    _hoverDirty = false;
    if (!_canActivate(.mouse, hover.mods)) {
      _clearHoverHit();
      return null;
    }

    final cell = hover.metrics.cellAt(hover.position);
    if (cell == _lastHoverCell) return _highlighted;

    final range = _context?.linkAt(cell, _settings)?.range;
    _lastHoverCell = cell;
    if (range != _highlighted) _snapshot = null;
    return _highlighted = range;
  }

  bool _needsIdleSnapshot() {
    if (_idleStyle == const HyperlinkStyle()) return false;
    final Set<LinkType> types = _settings.types;
    if (types.contains(LinkType.osc8) || types.contains(LinkType.text)) {
      return true;
    }
    if (!types.contains(LinkType.custom)) return false;
    return _settings.rules.any((rule) => rule.highlightMode == .always);
  }
}
