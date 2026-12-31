part of 'terminal.dart';

/// Searches the active screen, including scrollback on the primary screen.
///
/// For a one-time search, set the text with [setNeedle] and call [run].
///
/// ```dart
/// final search = Search(terminal);
/// try {
///   search.setNeedle('error');
///   search.run();
///   print(search.totalMatches);
/// } finally {
///   search.dispose();
/// }
/// ```
///
/// To spread the work over several frames, check [status] before each step.
/// Call [feed] for [SearchStatus.feedRequired] and [tick] for
/// [SearchStatus.running]. Stop at [SearchStatus.complete].
///
/// Terminal output can invalidate match locations. After the contents change,
/// call [feed] or [run] before reading match ranges. Reading a stale range
/// throws [StateError].
///
/// [selectNext] and [selectPrevious] refresh results before selecting a
/// match and notify the terminal's listeners synchronously. If the viewport
/// scrolls, call [feed] to refresh [viewportMatches].
///
/// Creating or disposing a search, changing the query, refreshing results,
/// navigating and reading match locations require exclusive terminal access.
/// They throw [StateError] during callbacks on the same terminal.
final class Search(Terminal terminal) {
  static final _finalizer = Finalizer(bindings.search.searchFree);

  Terminal? _terminal = terminal;
  int? _searchRevision;
  final _handle = bindings.search.searchNew(terminal._requireExclusiveHandle());

  /// Creates a search with no query for [terminal].
  ///
  /// Call [dispose] when you finish searching. The terminal stays usable.
  this {
    _finalizer.attach(this, _handle, detach: this);
  }

  /// Matches found so far on the active screen, from newest to oldest.
  ///
  /// Each [Selection] refers to the current terminal contents. Read the list
  /// again after refreshing the search.
  List<Selection> get matches => _mapSelections(
    bindings.search.searchGetMatches(_requireCurrentResults(), viewport: false),
  );

  /// The text to search for, or null if no query is set.
  String? get needle => bindings.search.searchGetNeedle(_requireHandle());

  /// The index of [selectedMatch] in [matches], or null if none is selected.
  ///
  /// Like [totalMatches], this reflects the last search until you refresh it.
  int? get selectedIndex =>
      bindings.search.searchGetSelectedIndex(_requireHandle());

  /// The selected match, or null when no match is selected.
  Selection? get selectedMatch {
    final value = bindings.search.searchGetSelectedMatch(
      _requireCurrentResults(),
    );
    return value == null ? null : Selection._fromRaw(_terminal!, value);
  }

  /// How [selectNext] and [selectPrevious] scroll the viewport.
  ///
  /// Defaults to [SearchScroll.ifNeeded].
  SearchScroll get selectScroll =>
      bindings.search.searchGetSelectScroll(_requireHandle());

  set selectScroll(SearchScroll value) {
    bindings.search.searchSetSelectScroll(_requireHandle(), value);
  }

  /// Progress of the current search.
  ///
  /// A new query or a change to the terminal contents makes the search
  /// report [SearchStatus.feedRequired]. With no query, the search reports
  /// [SearchStatus.complete].
  SearchStatus get status {
    final handle = _requireHandle();
    return _resultsAreStale
        ? .feedRequired
        : bindings.search.searchGetStatus(handle);
  }

  /// The number of matches found so far on the active screen.
  ///
  /// After new output, call [feed] or [run] to update the count.
  int get totalMatches =>
      bindings.search.searchGetTotalMatches(_requireHandle());

  /// Matches in and around the viewport as of the last [feed] or [run].
  ///
  /// After scrolling, call [feed] before reading this list. When drawing
  /// highlights, clip the results to the visible rows.
  List<Selection> get viewportMatches => _mapSelections(
    bindings.search.searchGetMatches(_requireCurrentResults(), viewport: true),
  );

  // Ghostty reports completion as of the last feed. A later mutation
  // can invalidate the grid references in that result.
  bool get _resultsAreStale =>
      _searchRevision != null && _searchRevision != _terminal!._contentRevision;

  /// Releases search resources. Calling this more than once is safe.
  void dispose() {
    final terminal = _terminal;
    if (terminal == null) return;
    if (!terminal._disposed) terminal._requireExclusiveHandle();
    bindings.search.searchFree(_handle);
    _finalizer.detach(this);
    _terminal = null;
  }

  /// Refreshes matches from the terminal and returns the new [status].
  ///
  /// This updates [viewportMatches] and prepares the next part of the
  /// scrollback for [tick].
  SearchStatus feed() {
    final handle = _requireHandle(exclusive: true);
    bindings.search.searchFeed(handle);
    _markCurrent();
    return bindings.search.searchGetStatus(handle);
  }

  /// Searches the current contents synchronously until the search is complete.
  ///
  /// For a large scrollback, use [feed] and [tick] to keep the UI responsive.
  void run() {
    bindings.search.searchRun(_requireHandle(exclusive: true));
    _markCurrent();
  }

  /// Selects the next older match, wrapping from the oldest to the newest.
  void selectNext() {
    bindings.search.searchSelectNext(_requireHandle(exclusive: true));
    _markCurrent();
    _terminal!._notifySearchSelectionChanged();
  }

  /// Selects the next newer match, wrapping from the newest to the oldest.
  void selectPrevious() {
    bindings.search.searchSelectPrevious(_requireHandle(exclusive: true));
    _markCurrent();
    _terminal!._notifySearchSelectionChanged();
  }

  /// Sets the literal text to find. ASCII letters match regardless of case.
  ///
  /// A different query clears the results. Repeating an equivalent query
  /// preserves the results and selected match. Pass null or an empty string
  /// to clear the search.
  void setNeedle(String? value) {
    bindings.search.searchSetNeedle(_requireHandle(exclusive: true), value);
    if (value == null || value.isEmpty) {
      _searchRevision = null;
    } else {
      _searchRevision ??= _terminal!._contentRevision;
    }
  }

  /// Searches part of the scrollback and returns the new [status].
  ///
  /// If the result is [SearchStatus.feedRequired], call [feed] before
  /// continuing.
  SearchStatus tick() {
    final handle = _requireHandle();
    return _resultsAreStale
        ? .feedRequired
        : bindings.search.searchTick(handle);
  }

  List<Selection> _mapSelections(List<RawSelection> values) => [
    for (final value in values) Selection._fromRaw(_terminal!, value),
  ];

  void _markCurrent() {
    if (_searchRevision != null) _searchRevision = _terminal!._contentRevision;
  }

  LibGhosttyHandle _requireCurrentResults() {
    final handle = _requireHandle(exclusive: true);
    if (_resultsAreStale) {
      throw StateError('Call feed or run after the terminal contents change');
    }
    return handle;
  }

  LibGhosttyHandle _requireHandle({bool exclusive = false}) {
    final terminal = _terminal;
    if (terminal == null) throw StateError('Search has been disposed');
    if (terminal._disposed) throw StateError('Search terminal is disposed');
    if (exclusive) terminal._requireExclusiveHandle();
    return _handle;
  }
}
