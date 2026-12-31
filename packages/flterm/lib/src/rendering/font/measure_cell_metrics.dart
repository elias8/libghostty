import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ChangeNotifier, listEquals;
import 'package:flutter/painting.dart' show PaintingBinding;

import '../../foundation.dart' show CellMetrics;
import 'font_table_metrics.dart';

/// Measures cell dimensions by laying out reference characters with
/// the given font configuration.
///
/// Returns a [CellMetrics] with:
/// - Cell width: the widest printable ASCII advance, rounded to the nearest
///   physical pixel.
/// - Cell height and baseline: the face Flutter uses for M, including a
///   fallback face if needed, measured at the physical font size used to
///   rasterize glyphs.
/// - Underline and strikethrough positions and thicknesses read from the
///   font's `post` and `OS/2` tables when [fontData] (raw TTF/OTF bytes)
///   is provided. Heuristic fallbacks are used otherwise.
///
/// Pass a [geometryCache] to reuse exact geometry for matching font
/// configurations. Font table decorations are always computed per call.
///
/// ```dart
/// final metrics = measureCellMetrics(
///   fontFamily: 'JetBrains Mono',
///   fontSize: 14.0,
///   fontData: File('JetBrainsMono-Regular.ttf').readAsBytesSync(),
/// );
/// final (cols, rows) = metrics.gridSize(viewWidth, viewHeight);
/// ```
CellMetrics measureCellMetrics({
  required double fontSize,
  required String fontFamily,
  FontWeight fontWeight = .normal,
  List<String>? fontFamilyFallback,
  Uint8List? fontData,
  double devicePixelRatio = 1.0,
  FontGeometryCache? geometryCache,
}) {
  assert(devicePixelRatio > 0, 'devicePixelRatio must be positive');

  final pxSize = fontSize * devicePixelRatio;
  final (:width, :height, :baseline, :ascent) = geometryCache == null
      ? _measureGeometry(pxSize, fontFamily, fontWeight, fontFamilyFallback)
      : geometryCache._measure(
          pxSize,
          fontFamily,
          fontWeight,
          fontFamilyFallback,
        );

  final face = fontData == null ? null : parseFontTableMetrics(fontData);
  final unit = face == null ? 0.0 : pxSize / face.unitsPerEm;
  double? pixels(int? units) => units == null ? null : units * unit;
  final capHeight = pixels(face?.capHeight) ?? 0.75 * ascent;
  final exHeight = pixels(face?.exHeight) ?? 0.75 * capHeight;
  final underline = pixels(face?.underlineThickness) ?? 0.15 * exHeight;
  final strike = pixels(face?.strikethroughThickness) ?? underline;
  final underlineTop =
      baseline - (pixels(face?.underlinePosition) ?? -underline);
  final strikeTop =
      baseline -
      (pixels(face?.strikethroughPosition) ?? (exHeight + strike) / 2);
  final underlineThickness = underline.ceilToDouble().clamp(1.0, height);
  final strikeThickness = strike.ceilToDouble().clamp(1.0, height);

  return CellMetrics(
    cellWidth: width / devicePixelRatio,
    cellHeight: height / devicePixelRatio,
    baseline: baseline / devicePixelRatio,
    underlinePosition:
        underlineTop.roundToDouble().clamp(0.0, height - underlineThickness) /
        devicePixelRatio,
    underlineThickness: underlineThickness / devicePixelRatio,
    strikethroughPosition:
        strikeTop.roundToDouble().clamp(0.0, height - strikeThickness) /
        devicePixelRatio,
    strikethroughThickness: strikeThickness / devicePixelRatio,
  );
}

typedef _Geometry = ({
  double width,
  double height,
  double baseline,
  double ascent,
});

_Geometry _measureGeometry(
  double pxSize,
  String fontFamily,
  FontWeight fontWeight,
  List<String>? fontFamilyFallback,
) {
  final paragraph =
      (ParagraphBuilder(
              ParagraphStyle(fontFamily: fontFamily, fontSize: pxSize),
            )
            ..pushStyle(
              TextStyle(
                fontSize: pxSize,
                fontFamily: fontFamily,
                fontWeight: fontWeight,
                fontFamilyFallback: fontFamilyFallback,
              ),
            )
            ..addText(_asciiProbe)
            ..pop())
          .build()
        ..layout(const ParagraphConstraints(width: .infinity));
  final width = max(1.0, paragraph.longestLine.roundToDouble());
  final line = paragraph.getLineMetricsAt(0)!;
  final faceHeight = line.ascent + line.descent;
  final height = max(1.0, faceHeight.roundToDouble());
  // Ghostty rounds the bottom-referenced baseline after accounting for the
  // rounded cell height. Convert it to a top-referenced layout coordinate.
  final baseline =
      (height - (line.descent - (height - faceHeight) / 2).roundToDouble())
          .clamp(0.0, height);
  paragraph.dispose();

  return (
    width: width,
    height: height,
    baseline: baseline,
    ascent: line.ascent,
  );
}

typedef _GeometryEntry = ({
  double size,
  String family,
  FontWeight weight,
  List<String>? fallback,
  _Geometry geometry,
});

/// Reuses exact font geometry across terminal views sharing a font setup.
///
/// Owns one bounded cache per active painting binding. Font bytes never enter
/// the cache: [measureCellMetrics] reads decoration metrics on each call.
/// The cache must clear before views are told to remeasure.
final class FontGeometryCache._() extends ChangeNotifier {
  this {
    PaintingBinding.instance.systemFonts.addListener(_invalidate);
  }

  // This cache shares Flutter's binding lifetime (one per isolate).
  static final _shared = FontGeometryCache._();

  factory shared() => _shared;

  static const _capacity = 16;
  final _recent = <_GeometryEntry>[];

  _Geometry _measure(
    double size,
    String family,
    FontWeight weight,
    List<String>? fallback,
  ) {
    final index = _recent.indexWhere(
      (entry) =>
          entry.size == size &&
          entry.family == family &&
          entry.weight == weight &&
          listEquals(entry.fallback, fallback),
    );
    if (index >= 0) {
      final entry = _recent.removeAt(index);
      _recent.add(entry);
      return entry.geometry;
    }

    final geometry = _measureGeometry(size, family, weight, fallback);
    if (_recent.length == _capacity) _recent.removeAt(0);
    _recent.add((
      size: size,
      family: family,
      weight: weight,
      fallback: fallback == null ? null : List.unmodifiable(fallback),
      geometry: geometry,
    ));
    return geometry;
  }

  void _invalidate() {
    _recent.clear();
    notifyListeners();
  }
}

// Each glyph gets its own line: no kerning or ligatures between probes.
// Start with M so the first line supplies the actual M face's metrics.
final _asciiProbe = [
  'M',
  for (var c = 0x20; c <= 0x7e; c++)
    if (c != 0x4d) String.fromCharCode(c),
].join('\n');
