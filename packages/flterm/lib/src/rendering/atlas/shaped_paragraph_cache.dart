import 'dart:ui';

import 'atlas_config.dart';

typedef _ParagraphKey = (String, int, bool, bool);

final class _ParagraphEntry(
  final _ParagraphKey key,
  final Paragraph paragraph,
  final Offset origin,
) {
  var borrowers = 0;
}

/// A shaped text run that must be painted through Flutter's paragraph shaper.
///
/// Used for terminal text where ligatures matter. These runs are not atlas
/// entries because Flutter does not expose glyph IDs, and caching arbitrary
/// source strings as atlas images causes unbounded native image growth.
final class const ShapedRun({
  required final Paragraph paragraph,
  required final Offset offset,
  required final Rect clip,
  final double scale = 1,
}) {
  void dispose() => paragraph.dispose();
}

final class _BorrowedRun(
  final ShapedParagraphCache _cache,
  _ParagraphEntry entry,
  Offset offset,
  Rect clip,
  double scale,
) extends ShapedRun {
  _ParagraphEntry? _entry = entry;

  this
    : super(
        paragraph: entry.paragraph,
        offset: offset,
        clip: clip,
        scale: scale,
      );

  @override
  void dispose() {
    final entry = _entry;
    if (entry == null) return;
    _entry = null;
    _cache._release(entry);
  }
}

/// Retains shaped paragraphs for one atlas's font configuration and generation.
/// Borrowed paragraphs survive disposal until their last row releases them.
final class ShapedParagraphCache(final AtlasConfig _config) {
  final _scale = 1.0 / _config.devicePixelRatio;
  final _pxFontSize = _config.fontSize * _config.devicePixelRatio;
  late final _paragraphStyle = ParagraphStyle(
    fontSize: _pxFontSize,
    fontFamily: _config.fontFamily,
    textAlign: .start,
    textDirection: TextDirection.ltr,
  );
  // Separate lines prevent ligatures and kerning from affecting the probe.
  static final _operatorProbe = [
    for (var cp = 0x21; cp <= 0x7e; cp++)
      if (!(cp >= 0x30 && cp <= 0x39 ||
          cp >= 0x41 && cp <= 0x5a ||
          cp >= 0x61 && cp <= 0x7a))
        String.fromCharCode(cp),
  ].join('\n');
  static const _maxIdleEntries = 128;
  static const _maxIdleCodeUnits = 32768;
  final _entries = <_ParagraphKey, _ParagraphEntry>{};
  final _operatorSpacings = List<double?>.filled(4, null);
  final _idle = <_ParagraphKey, _ParagraphEntry>{};
  var _idleCodeUnits = 0;
  var _disposed = false;

  /// Physical-pixel letter spacing, or NaN for variable-width punctuation.
  double operatorSpacing({required bool bold, required bool italic}) {
    if (_disposed) throw StateError('ShapedParagraphCache is disposed');
    final variant = (bold ? 2 : 0) + (italic ? 1 : 0);
    return _operatorSpacings[variant] ??= _measureSpacing(bold, italic);
  }

  double _measureSpacing(bool bold, bool italic) {
    final probe = _shape(_operatorProbe, 0xffffffff, bold, italic, 0);
    try {
      final lines = probe.computeLineMetrics();
      final pitch = lines.first.width;
      // Float position arithmetic can vary by a few ULPs between lines.
      final tolerance = pitch * 0.00001;
      return pitch > 0 &&
              lines.every((line) => (line.width - pitch).abs() < tolerance)
          ? _config.metrics.cellWidth * _config.devicePixelRatio - pitch
          : double.nan;
    } finally {
      probe.dispose();
    }
  }

  Paragraph _shape(
    String text,
    int foreground,
    bool bold,
    bool italic,
    double spacing,
  ) =>
      (ParagraphBuilder(_paragraphStyle)
            ..pushStyle(
              TextStyle(
                color: Color(foreground),
                fontSize: _pxFontSize,
                fontFamily: _config.fontFamily,
                fontWeight: bold ? .bold : _config.fontWeight,
                fontStyle: italic ? .italic : .normal,
                fontFamilyFallback: _config.fontFamilyFallback,
                decoration: TextDecoration.none,
                letterSpacing: spacing,
                fontFeatures: const [
                  FontFeature.enable('liga'),
                  FontFeature.enable('calt'),
                  FontFeature.disable('kern'),
                ],
              ),
            )
            ..addText(text)
            ..pop())
          .build()
        ..layout(const ParagraphConstraints(width: .infinity));

  ShapedRun acquire(
    String text, {
    required int foreground,
    required bool bold,
    required bool italic,
    required double x,
    required double baselineY,
    required Rect clip,
  }) {
    if (_disposed) throw StateError('ShapedParagraphCache is disposed');
    final key = (text, foreground, bold, italic);
    var entry = _entries[key];
    if (entry == null) {
      final spacing = operatorSpacing(bold: bold, italic: italic);
      assert(!spacing.isNaN, 'Only fixed pitch text may be acquired');
      final paragraph = _shape(text, foreground, bold, italic, spacing);
      // Flutter places half the letter spacing before the first glyph.
      entry = _ParagraphEntry(
        key,
        paragraph,
        Offset(-spacing * _scale / 2, -paragraph.alphabeticBaseline * _scale),
      );
      _entries[key] = entry;
    }
    if (entry.borrowers == 0 && _idle.remove(key) != null) {
      _idleCodeUnits -= text.length;
    }
    entry.borrowers++;
    return _BorrowedRun(
      this,
      entry,
      Offset(x + entry.origin.dx, baselineY + entry.origin.dy),
      clip,
      _scale,
    );
  }

  void _release(_ParagraphEntry entry) {
    entry.borrowers--;
    if (entry.borrowers != 0) return;
    if (_disposed) {
      entry.paragraph.dispose();
      return;
    }
    _idle[entry.key] = entry;
    _idleCodeUnits += entry.key.$1.length;
    while (_idle.length > _maxIdleEntries ||
        _idleCodeUnits > _maxIdleCodeUnits) {
      final key = _idle.keys.first;
      final evicted = _idle.remove(key)!;
      _idleCodeUnits -= key.$1.length;
      _entries.remove(key);
      evicted.paragraph.dispose();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final entry in _idle.values) {
      entry.paragraph.dispose();
    }
    _idle.clear();
    _entries.clear();
    _idleCodeUnits = 0;
  }
}
