import 'dart:ui';

import 'package:flutter/foundation.dart' show VoidCallback, listEquals;
import 'package:flutter/rendering.dart' show BoxConstraints;
import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:libghostty/libghostty.dart' hide VoidCallback;

import '../foundation.dart';
import '../links/link_snapshot.dart';
import 'atlas/atlas.dart';
import 'atlas/sprite_buffer.dart';
import 'atlas_pool.dart';
import 'cursor_painter.dart';
import 'frame_builder.dart';
import 'kitty_image_cache.dart';
import 'kitty_placement_cache.dart';
import 'paint_state.dart';

typedef SurfaceGeometryCallback = SurfaceGeometry? Function(
  SurfaceMeasurement measurement,
);

typedef MeasuredTerminalGrid = ({int cols, int rows, Size size});

sealed class _PresentationState();

enum _PresentationPhase() implements _PresentationState {
  ready,
  awaitingFreshPaint,
  disposed,
}

final class _PendingHold(final CapturedFrame frame, final LinkSnapshot links)
    implements _PresentationState;

final class _RecordingHold() implements _PresentationState;

final class _HeldPicture(final Picture picture) implements _PresentationState;

final class TerminalSurface({
  required var AtlasPool _atlasPool,
  required TerminalTheme theme,
  required CellMetrics metrics,
  required double devicePixelRatio,
  var String _preeditText = '',
  bool focused = true,
  bool blinkVisible = true,
  required VoidCallback onImageReady,
}) {
  late AtlasLease _atlasLease;
  AtlasConfig? _cachedAtlasConfig;
  ({BoxConstraints constraints, MeasuredTerminalGrid grid})? _gridMeasurement;
  final _state = PaintState(theme, metrics);
  final SpriteBuffer _sprites;
  final _kittyImageCache = KittyImageCache(onImageReady: onImageReady);
  final _backgroundPaint = Paint();
  final _contentPaint = Paint();
  late final KittyPlacementCache _kittyPlacementCache;
  late CursorPainter _cursorPainter;
  late FrameBuilder _frameBuilder;
  SurfaceMeasurement? _lastGeometry;
  var _needsGeometryUpdate = false;
  var _needsTerminalSync = true;
  var _searchDirty = true;
  _PresentationState _presentation = _PresentationPhase.ready;

  this : _sprites = SpriteBuffer() {
    _state
      ..devicePixelRatio = devicePixelRatio
      ..cursorFocused = focused
      ..blinkVisible = blinkVisible;
    _atlasLease = _atlasPool.acquireAtlas(_atlasConfig);
    final atlas = _atlasLease.atlas;
    _frameBuilder = FrameBuilder(atlas, _sprites, _state);
    _cursorPainter = CursorPainter(_state, atlas);
    _kittyPlacementCache = KittyPlacementCache(
      state: _state,
      images: _kittyImageCache,
    );
  }

  bool get blinkVisible => _state.blinkVisible;

  int get cols => _state.cols;

  double get devicePixelRatio => _state.devicePixelRatio;

  bool get focused => _state.cursorFocused;

  String get preeditText => _preeditText;

  CellMetrics get metrics => _state.metrics;

  int get rows => _state.rows;

  bool get hasRenderHold =>
      _presentation is _PendingHold ||
      _presentation is _RecordingHold ||
      _presentation is _HeldPicture;

  bool get isContentInteractionReady =>
      _presentation == _PresentationPhase.ready;

  String readVisibleText(Size viewport) {
    final visibleCols = _visibleColumns(viewport.width);
    final visibleRows = accessiblePageRows(viewport.height);
    return _frameBuilder.readVisibleText(rows: visibleRows, cols: visibleCols);
  }

  int accessiblePageRows(double height) =>
      cellIndex(height, metrics.cellHeight).clamp(0, rows);

  int _visibleColumns(double width) =>
      cellIndex(width, metrics.cellWidth).clamp(0, cols);

  Rect get textInputCaretRect {
    final metrics = _state.metrics;
    final rows = _state.rows;
    final cols = _state.cols;
    final cursor = _state.cursor;
    if (rows <= 0 || cols <= 0 || !cursor.viewportHasValue) {
      return Offset.zero & Size(metrics.cellWidth, metrics.cellHeight);
    }

    final row = cursor.viewportY.clamp(0, rows - 1);
    final col = cursor.viewportX.clamp(0, cols - 1);
    return metrics.cellRect(Position(row: row, col: col), .zero);
  }

  TerminalTheme get theme => _state.theme;

  AtlasConfig get _atlasConfig => _cachedAtlasConfig ??= AtlasConfig.fromTheme(
    theme: _state.theme,
    metrics: _state.metrics,
    devicePixelRatio: _state.devicePixelRatio,
  );

  MeasuredTerminalGrid measureGrid(BoxConstraints constraints) {
    final previous = _gridMeasurement;
    if (previous != null && previous.constraints == constraints) {
      return previous.grid;
    }
    final metrics = _state.metrics;
    final maxW = constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
    final maxH = constraints.hasBoundedHeight ? constraints.maxHeight : 0.0;
    final (cols, rows) = metrics.gridSize(maxW, maxH);
    final grid = (
      cols: cols,
      rows: rows,
      size: constraints.constrain(
        Size(cols * metrics.cellWidth, rows * metrics.cellHeight),
      ),
    );
    _gridMeasurement = (constraints: constraints, grid: grid);
    return grid;
  }

  void dispose() {
    final presentation = _presentation;
    if (presentation == _PresentationPhase.disposed) return;
    _presentation = _PresentationPhase.disposed;
    if (presentation case _HeldPicture(:final picture)) picture.dispose();
    _kittyPlacementCache.clear();
    _kittyImageCache.dispose();
    _frameBuilder.dispose();
    _sprites.dispose();
    _atlasLease.release();
  }

  bool get _hasDrawableGrid =>
      (_lastGeometry?.rows ?? 0) > 0 &&
      (_lastGeometry?.cols ?? 0) > 0 &&
      _state.rows > 0 &&
      _state.cols > 0;

  void draw(
    Canvas canvas,
    Terminal terminal, {
    LinkSnapshotBuilder? links,
    List<Selection>? searchMatches,
    Selection? selectedSearchMatch,
  }) {
    if (_presentation == _PresentationPhase.disposed) return;
    completeRenderHold();
    if (_presentation is _RecordingHold) return;
    if (!_hasDrawableGrid) {
      return;
    }
    if (_presentation case _HeldPicture(:final picture)) {
      canvas.drawPicture(picture);
      return;
    }
    _prepare(
      terminal,
      links: links,
      searchMatches: searchMatches,
      selectedSearchMatch: selectedSearchMatch,
    );
    _paint(canvas);
    if (_presentation == _PresentationPhase.awaitingFreshPaint) {
      _presentation = _PresentationPhase.ready;
    }
  }

  void captureRenderHold(Terminal terminal, {LinkSnapshotBuilder? links}) {
    if (_presentation == _PresentationPhase.disposed ||
        hasRenderHold ||
        !_hasDrawableGrid) {
      return;
    }

    final graphics = KittyGraphics.of(terminal);
    if (_kittyPlacementCache.snapshots.isEmpty &&
        (graphics == null || graphics.generation == 0)) {
      try {
        final frame = _frameBuilder.capture(terminal);
        _presentation = _PendingHold(
          frame,
          _frameBuilder.resolveLinks(links).frozen(),
        );
        return;
      } on Object {
        _cancelCapturedHold();
        rethrow;
      }
    }
    _needsTerminalSync = true;
    _prepare(terminal, links: links);
    _presentation = _HeldPicture(_recordFrame());
  }

  Picture _recordFrame() {
    final recorder = PictureRecorder();
    try {
      _paint(Canvas(recorder));
      return recorder.endRecording();
    } finally {
      if (recorder.isRecording) recorder.endRecording().dispose();
    }
  }

  void completeRenderHold() {
    final pending = _presentation;
    if (pending is! _PendingHold) return;
    final recording = _RecordingHold();
    _presentation = recording;
    try {
      _frameBuilder.compose(
        pending.frame,
        forceFullRedraw: true,
        // Retain the painted highlight mask. Selection refs are invalid
        // once the write that started this hold mutates the terminal.
        searchMatches: null,
        selectedSearchMatch: null,
        preeditText: _preeditText,
        links: pending.links,
      );
      final picture = _recordFrame();
      if (identical(_presentation, recording)) {
        _presentation = _HeldPicture(picture);
      } else {
        picture.dispose();
      }
    } on Object {
      if (identical(_presentation, recording)) _cancelCapturedHold();
      rethrow;
    }
  }

  void _cancelCapturedHold() {
    final frame = switch (_presentation) {
      _PendingHold(:final frame) => frame,
      _ => null,
    };
    _presentation = _PresentationPhase.awaitingFreshPaint;
    _frameBuilder.discardCaptured(frame);
    _needsTerminalSync = true;
    if (frame == null) _searchDirty = true;
  }

  void _beforePresentationMutation() {
    if (_presentation is _RecordingHold) {
      throw StateError('Terminal surface mutation during hold materialization');
    }
    completeRenderHold();
  }

  void releaseRenderHold() {
    if (_presentation is _PendingHold || _presentation is _RecordingHold) {
      _cancelCapturedHold();
    } else if (_presentation case _HeldPicture(:final picture)) {
      _presentation = _PresentationPhase.awaitingFreshPaint;
      picture.dispose();
      _needsTerminalSync = true;
    }
  }

  void rebindTerminal() {
    _kittyPlacementCache.clear();
    invalidateGeometry();
  }

  void invalidateGeometry() {
    _needsGeometryUpdate = true;
    _needsTerminalSync = true;
  }

  bool layout({
    required Terminal terminal,
    required MeasuredTerminalGrid grid,
    required EdgeInsets surfacePadding,
    required SurfaceGeometryCallback onGeometryChanged,
  }) {
    if (_presentation == _PresentationPhase.disposed) return false;
    _beforePresentationMutation();
    final metrics = _state.metrics;
    final measuredCols = grid.cols;
    final measuredRows = grid.rows;
    final dpr = _state.devicePixelRatio;
    final atlasReconfigured = _ensureAtlas();
    final measurement = SurfaceMeasurement(
      cols: measuredCols,
      rows: measuredRows,
      cellWidth: metrics.cellWidth,
      cellHeight: metrics.cellHeight,
      padding: surfacePadding,
      devicePixelRatio: dpr,
    );
    final shouldSubmitGeometry =
        _needsGeometryUpdate || measurement != _lastGeometry;
    final acceptedGeometry =
        shouldSubmitGeometry && measuredCols > 0 && measuredRows > 0
        ? onGeometryChanged(measurement)
        : null;
    if (_presentation == _PresentationPhase.disposed) return false;
    _needsGeometryUpdate = false;
    late final nativeGeometry = terminal.geometry;
    final renderCols = acceptedGeometry?.cols ?? nativeGeometry.cols;
    final renderRows = acceptedGeometry?.rows ?? nativeGeometry.rows;
    final gridChanged = _updateGrid(renderRows, renderCols);
    _lastGeometry = measurement;
    final needsPaint = shouldSubmitGeometry || gridChanged || atlasReconfigured;
    if (needsPaint) _needsTerminalSync = true;
    return needsPaint;
  }

  bool get needsTerminalSync => _needsTerminalSync;

  void requestTerminalSync() => _needsTerminalSync = true;

  bool get needsSearchSync =>
      _searchDirty &&
      (_presentation == _PresentationPhase.ready ||
          _presentation == _PresentationPhase.awaitingFreshPaint);

  void requestSearchSync() => _searchDirty = true;

  bool updateAtlasPool(AtlasPool value) {
    if (_presentation == _PresentationPhase.disposed) return false;
    if (identical(value, _atlasPool)) return false;
    _beforePresentationMutation();
    _atlasPool = value;
    _rebindAtlas(_atlasPool.acquireAtlas(_atlasConfig));
    return true;
  }

  bool updateInput({
    required bool focused,
    required bool blinkVisible,
    required String preeditText,
  }) {
    final blinkChanged = _state.blinkVisible != blinkVisible;
    final focusChanged = _state.cursorFocused != focused;
    if (!blinkChanged && !focusChanged && preeditText == _preeditText) {
      return false;
    }
    _beforePresentationMutation();
    _state
      ..cursorFocused = focused
      ..blinkVisible = blinkVisible;
    _preeditText = preeditText;
    if (blinkChanged) _frameBuilder.markBlinkRowsDirty();
    if (blinkChanged || focusChanged) _frameBuilder.refreshCursorGlyph();
    return true;
  }

  bool updateDevicePixelRatio(double value) {
    if (_state.devicePixelRatio == value) return false;
    _beforePresentationMutation();
    _state.devicePixelRatio = value;
    _cachedAtlasConfig = null;
    return true;
  }

  bool updateMetrics(CellMetrics value) {
    if (_state.metrics == value) return false;
    _beforePresentationMutation();
    _state.metrics = value;
    _gridMeasurement = null;
    _cachedAtlasConfig = null;
    return true;
  }

  /// Updates the theme and returns whether atlas-affecting font data changed.
  bool updateTheme(TerminalTheme value) {
    if (_state.theme == value) return false;
    _beforePresentationMutation();
    final previous = _state.theme;
    final fontChanged =
        previous.fontSize != value.fontSize ||
        previous.fontWeight != value.fontWeight ||
        previous.fontFamily != value.fontFamily ||
        !listEquals(previous.fontFamilyFallback, value.fontFamilyFallback);
    _state.updateTheme(value);
    if (fontChanged) _cachedAtlasConfig = null;
    _frameBuilder.markAllRowsDirty();
    _needsTerminalSync = true;
    return fontChanged;
  }

  /// Returns whether the atlas changed.
  bool _ensureAtlas() {
    final config = _atlasConfig;
    final currentConfig = _atlasLease.config;
    if (_atlasLease.isCurrent &&
        (identical(config, currentConfig) || config == currentConfig)) {
      _cachedAtlasConfig = currentConfig;
      return false;
    }
    _rebindAtlas(_atlasPool.acquireAtlas(config));
    return true;
  }

  void _paint(Canvas canvas) {
    final atlas = _atlasLease.atlas;
    final inverseDpr = 1.0 / atlas.devicePixelRatio;
    final hasKitty = _kittyPlacementCache.snapshots.isNotEmpty;
    final size =
        _gridMeasurement?.grid.size ??
        Size(
          _state.cols * _state.metrics.cellWidth,
          _state.rows * _state.metrics.cellHeight,
        );
    _backgroundPaint.color = Color(_state.terminalBackgroundArgb)
        .withValues(alpha: _state.theme.backgroundOpacity);
    canvas.drawRect(Offset.zero & size, _backgroundPaint);
    if (hasKitty) _kittyPlacementCache.paintLayer(canvas, .belowBackground);
    _sprites.background.paint(canvas, _contentPaint);

    if (hasKitty) _kittyPlacementCache.paintLayer(canvas, .belowText);
    _sprites.underline.paint(
      canvas,
      atlas.decorationImage,
      inverseDpr,
      _contentPaint,
    );
    _sprites.paintText(canvas, atlas.textImage, inverseDpr);
    _sprites.paintSprites(canvas, atlas.spriteImage, inverseDpr);
    _cursorPainter.paint(canvas);
    _sprites.emoji.paint(
      canvas,
      atlas.emojiImage,
      inverseDpr,
      _contentPaint,
      tinted: false,
    );
    _sprites.decoration.paint(canvas, _contentPaint);
    if (hasKitty) _kittyPlacementCache.paintLayer(canvas, .aboveText);
  }

  void _prepare(
    Terminal terminal, {
    LinkSnapshotBuilder? links,
    List<Selection>? searchMatches,
    Selection? selectedSearchMatch,
  }) {
    final terminalDirty = _needsTerminalSync;
    _needsTerminalSync = false;
    if (searchMatches != null) _searchDirty = false;
    _frameBuilder.sync(
      terminal,
      terminalDirty: terminalDirty,
      searchMatches: searchMatches,
      selectedSearchMatch: selectedSearchMatch,
      preeditText: _preeditText,
      links: links,
    );
    _kittyPlacementCache.sync(terminal, _frameBuilder.renderState);
  }

  void _rebindAtlas(AtlasLease nextLease) {
    try {
      _beforePresentationMutation();
    } on Object {
      nextLease.release();
      rethrow;
    }
    final previousLease = _atlasLease;
    final previousBuilder = _frameBuilder;
    _atlasLease = nextLease;
    final atlas = nextLease.atlas;
    _frameBuilder = FrameBuilder(atlas, _sprites, _state);
    if (_state.rows > 0 && _state.cols > 0) {
      _frameBuilder
        ..configure(_state.rows, _state.cols)
        ..markAllRowsDirty();
    }
    _cursorPainter = CursorPainter(_state, atlas);
    previousBuilder.dispose();
    previousLease.release();
    _needsTerminalSync = true;
    _searchDirty = true;
  }

  bool _updateGrid(int rows, int cols) {
    if (_state.rows == rows && _state.cols == cols) return false;
    _beforePresentationMutation();
    _state
      ..rows = rows
      ..cols = cols;
    _frameBuilder
      ..configure(rows, cols)
      ..markAllRowsDirty();
    _needsTerminalSync = true;
    _searchDirty = true;
    return true;
  }
}
