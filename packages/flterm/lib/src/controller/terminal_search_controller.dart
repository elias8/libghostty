import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show ChangeNotifier, VoidCallback;
import 'package:libghostty/libghostty.dart'
    show Search, SearchScroll, SearchStatus, Selection, Terminal;

/// Finds text in a [Terminal] and updates the results as the terminal changes.
///
/// Listen to the controller to update a search field or match counter.
///
/// ```dart
/// final controller = TerminalSearchController(terminal: terminal);
/// controller.search('error');
/// controller.next();
/// ```
///
/// Read the results again after each notification. Output can move or remove
/// the cells in a [Selection]. Until the controller has searched the changed
/// text, it reports no matches or selection. Scrolling updates
/// [viewportMatches] without clearing the other results.
///
/// Notifications for output and scrolling can arrive together after the
/// current layout pass. You can use a `ListenableBuilder` to display results
/// even when the terminal resizes during layout.
///
/// If you create the controller, call [dispose] before disposing the terminal.
final class TerminalSearchController({required final Terminal _terminal})
    extends ChangeNotifier {
  final _search = Search(_terminal);
  final _pendingMoves = Queue<VoidCallback>();

  Timer? _searchTimer;
  int? _viewportOffset;
  var _disposed = false;
  var _isSelecting = false;
  var _notificationPending = false;

  this {
    _terminal.addListener(_handleTerminalChanged);
  }

  /// Whether the controller is still finding matches for [query].
  bool get isSearching => _hasQuery && _search.status != .complete;

  /// The current search text, or null when no search query is set.
  String? get query => _search.needle;

  /// The scroll policy applied by [next] and [previous].
  ///
  /// Defaults to [SearchScroll.ifNeeded].
  SearchScroll get scrollPolicy => _search.selectScroll;

  /// Sets the scroll policy applied by [next] and [previous].
  set scrollPolicy(SearchScroll value) {
    if (_search.selectScroll == value) return;
    _search.selectScroll = value;
    notifyListeners();
  }

  /// The zero-based index of the selected match, newest first, or null.
  int? get selectedIndex => _needsFeed ? null : _search.selectedIndex;

  /// The selected match, or null when none is selected.
  Selection? get selectedMatch => _needsFeed ? null : _search.selectedMatch;

  /// The number of matches discovered so far on the active screen.
  ///
  /// On the primary screen this includes matches in scrollback. Returns zero
  /// while the controller catches up with new output.
  int get totalMatches => _needsFeed ? 0 : _search.totalMatches;

  /// Matches in and around the current viewport.
  ///
  /// The list can include matches just outside the visible rows. Use
  /// `TerminalViewGeometry.selectionRects` to position highlights in an
  /// overlay.
  List<Selection> get viewportMatches =>
      _needsFeed ? const [] : _search.viewportMatches;

  bool get _hasQuery => _viewportOffset != null;

  bool get _needsFeed => _hasQuery && _search.status == .feedRequired;

  /// Clears the query, results, and selected match.
  void clear() {
    if (!_hasQuery) return;
    _cancelWork();
    _search.setNeedle(null);
    _viewportOffset = null;
    notifyListeners();
  }

  /// Stops pending work and releases the search. The terminal stays usable.
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelWork();
    _terminal.removeListener(_handleTerminalChanged);
    _viewportOffset = null;
    _search.dispose();
    super.dispose();
  }

  /// Selects the next older match, wrapping to the newest match.
  ///
  /// If the search is incomplete, navigation waits for its results without
  /// blocking the caller. Changing or clearing the query cancels pending moves.
  /// Use [SearchScroll.none] to leave the viewport in place.
  void next() => _selectMatch(_search.selectNext);

  /// Selects the next newer match, wrapping to the oldest match.
  ///
  /// Like [next], this waits for a complete search before moving.
  void previous() => _selectMatch(_search.selectPrevious);

  /// Searches for [query] as literal text, ignoring case for ASCII letters.
  ///
  /// An empty query calls [clear]. Repeating an equivalent query preserves
  /// the selected match. The controller searches the viewport first, then
  /// works through the remaining text asynchronously.
  ///
  /// Listeners are notified as results arrive and when the query, selection,
  /// scroll policy, or viewport changes.
  void search(String query) {
    if (query.isEmpty) {
      clear();
      return;
    }
    final previousQuery = _pendingMoves.isEmpty ? null : _search.needle;
    _search.setNeedle(query);
    if (previousQuery != null && _search.needle != previousQuery) {
      _pendingMoves.clear();
    }
    var status = _search.status;
    if (status == .feedRequired) status = _feed();
    if (status != .complete) _scheduleSearch();
    notifyListeners();
  }

  void _applyMove(VoidCallback select) {
    _isSelecting = true;
    try {
      select();
    } finally {
      _isSelecting = false;
    }
  }

  void _cancelWork() {
    _pendingMoves.clear();
    _searchTimer?.cancel();
    _searchTimer = null;
  }

  void _continueSearch() {
    _searchTimer = null;
    var status = _search.status;
    if (status == .feedRequired) status = _feed();
    if (status == .running) {
      status = _search.tick();
      if (status == .feedRequired) status = _feed();
    }
    if (status == .complete && _pendingMoves.isNotEmpty) {
      _applyMove(_pendingMoves.removeFirst());
    }
    if (!_hasQuery) return;
    if (_search.status != .complete || _pendingMoves.isNotEmpty) {
      _scheduleSearch();
    }
    notifyListeners();
  }

  SearchStatus _feed() {
    _viewportOffset = _terminal.scrollbar.offset;
    return _search.feed();
  }

  void _handleTerminalChanged() {
    if (!_hasQuery) return;
    if (_search.status != .feedRequired) {
      final offset = _terminal.scrollbar.offset;
      if (_viewportOffset == offset) return;
      if (_feed() != .complete) _scheduleSearch();
      if (_isSelecting) return;
    }
    // A resize can arrive during layout. Refresh once after the synchronous
    // terminal changes, before notifying widgets or painting the next frame.
    if (_notificationPending) return;
    _notificationPending = true;
    scheduleMicrotask(() {
      _notificationPending = false;
      if (!_hasQuery) return;
      if (_search.status == .feedRequired && _feed() != .complete) {
        _scheduleSearch();
      }
      notifyListeners();
    });
  }

  void _scheduleSearch() {
    _searchTimer ??= Timer(Duration.zero, _continueSearch);
  }

  void _selectMatch(VoidCallback select) {
    if (!_hasQuery) return;
    if (isSearching || _pendingMoves.isNotEmpty) {
      _pendingMoves.add(select);
      _scheduleSearch();
      return;
    }
    _applyMove(select);
    if (!_disposed) notifyListeners();
  }
}
