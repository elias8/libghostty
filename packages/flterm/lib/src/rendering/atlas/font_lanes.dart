part of 'atlas_lane.dart';

/// Rasterizes full-color emoji glyphs into the emoji atlas.
class EmojiLane({super.initialSize, super.maxSize, super.budget})
    extends _ParagraphLane {
  static const _emojiLayoutWidthMultiplier = 8;
  static const _emojiFontFamilies = {
    'Apple Color Emoji',
    'Noto Color Emoji',
    'Segoe UI Emoji',
    'Noto Emoji',
  };

  String? _emojiFontFamily;
  List<String>? _emojiFontFamilyFallback;

  this : super(entryLane: .emoji);

  @override
  void configure(AtlasConfig config) {
    super.configure(config);

    final emojiFontFamily = [
      config.fontFamily,
      ...config.fontFamilyFallback,
    ].where(_emojiFontFamilies.contains).firstOrNull;
    _emojiFontFamily = emojiFontFamily;
    _emojiFontFamilyFallback = emojiFontFamily == null
        ? null
        : ({
            ...config.fontFamilyFallback,
            config.fontFamily,
          }..remove(emojiFontFamily)).toList();
  }

  /// Returns a cached glyph or a [DirectGlyph] the caller must dispose.
  ///
  /// Scales the emoji to fit its cells, preserving its colors and proportions.
  Glyph rasterizeEmoji(
    String text, {
    required bool bold,
    required bool italic,
    int span = 1,
    bool admit = true,
  }) {
    final pxSpanWidth = pxCellWidth * span;
    final pxSpanHeight = pxCellHeight;
    final size = min(pxCellHeight, pxCellWidth * span) * 0.95;

    // Keep the paragraph wider than the atlas span so emoji sequences do not
    // wrap before this lane applies its own fitting.
    final layoutWidthMultiplier = max(_emojiLayoutWidthMultiplier, text.length);
    final layoutWidth = max(pxSpanWidth, size * layoutWidthMultiplier);

    final paragraph = buildParagraph(
      text,
      bold: bold,
      italic: italic,
      size: size,
      width: layoutWidth,
      fontFamily: _emojiFontFamily,
      fontFamilyFallback: _emojiFontFamilyFallback,
    );

    final emojiWidth = max(paragraph.maxIntrinsicWidth, 1.0);
    final emojiHeight = max(paragraph.height, 1.0);
    final scale = min(
      1.0,
      min(pxSpanWidth / emojiWidth, pxSpanHeight / emojiHeight),
    );
    return _addRaster(
      _ParagraphRaster(
        paragraph,
        Size(pxSpanWidth, pxSpanHeight),
        paragraphOffset: Offset(
          (pxSpanWidth - emojiWidth * scale) / 2,
          (pxSpanHeight - emojiHeight * scale) / 2,
        ),
        scaleX: scale,
        scaleY: scale,
      ),
      admit: admit,
    );
  }
}

/// Rasterizes font-backed text glyphs into the text atlas.
class TextLane({super.initialSize, super.maxSize, super.budget})
    extends _ParagraphLane {
  this : super(entryLane: .text);

  /// Returns a cached glyph or a [DirectGlyph] the caller must dispose.
  /// [span] gives the glyph's cell width (2 for wide/CJK text).
  Glyph rasterizeText(
    String text, {
    required bool bold,
    required bool italic,
    int span = 1,
    bool centerInFirstCell = false,
    bool admit = true,
  }) {
    final pxCellWidth = this.pxCellWidth * span;
    final pxHeight = pxCellHeight;

    // Allow italic strokes to extend into the next cell without moving
    // the glyph's origin.
    final overhang = italic ? pxItalicOverhang : 0.0;

    final paragraph = buildParagraph(
      text,
      bold: bold,
      italic: italic,
      size: pxFontSize,
      width: double.infinity,
    );

    final isSingleCodepoint =
        text.length == 1 ||
        (text.length == 2 &&
            text.codeUnitAt(0) >= 0xD800 &&
            text.codeUnitAt(0) <= 0xDBFF &&
            text.codeUnitAt(1) >= 0xDC00 &&
            text.codeUnitAt(1) <= 0xDFFF);
    final textWidth = paragraph.maxIntrinsicWidth;
    final fallback = isSingleCodepoint && text.codeUnitAt(0) >= 0x80;
    // Snapping the grid down must not crop ordinary ASCII glyphs whose
    // natural advance (and ink) still reaches the next physical pixel.
    final sourceWidth = span == 1 && isSingleCodepoint && !fallback
        ? max(pxCellWidth, textWidth.ceilToDouble())
        : pxCellWidth;
    final pxWidth = sourceWidth + overhang;
    final sourcePadding = span == 1 && fallback ? 2.0 : 0.0;
    final fitsConstrainedGlyph = span > 1 || fallback;
    final widthConstraint = fitsConstrainedGlyph && textWidth > pxCellWidth
        ? pxCellWidth / textWidth
        : 1.0;
    final heightConstraint =
        centerInFirstCell && isSingleCodepoint && paragraph.height > pxHeight
        ? pxHeight / paragraph.height
        : 1.0;
    // Oversized fallback symbols must fit without distorting their shape.
    final widthScale = isSingleCodepoint
        ? min(widthConstraint, heightConstraint)
        : widthConstraint;
    final heightScale = isSingleCodepoint ? widthScale : 1.0;
    final alignmentWidth = centerInFirstCell ? this.pxCellWidth : pxCellWidth;
    final paintedWidth = textWidth * widthScale;
    final bearingX = span > 1 && paintedWidth > 0.0
        ? ((alignmentWidth - paintedWidth) / 2).clamp(0.0, double.infinity)
        : 0.0;
    final bearingY = pxBaseline - paragraph.alphabeticBaseline * heightScale;
    final paintOffset = Offset(
      sourcePadding + bearingX,
      sourcePadding + bearingY,
    );
    return _addRaster(
      _ParagraphRaster(
        paragraph,
        Size(pxWidth + sourcePadding * 2, pxHeight + sourcePadding * 2),
        bearing: Offset(-sourcePadding, -sourcePadding),
        paragraphOffset: paintOffset,
        scaleX: widthScale,
        scaleY: heightScale,
      ),
      admit: admit,
    );
  }
}

/// Shared paragraph setup for font-backed atlas lanes.
abstract class _ParagraphLane({
  required super.entryLane,
  super.initialSize,
  super.maxSize,
  super.budget,
}) extends AtlasLane {
  // Consecutive glyphs often use the same font. Reuse the styles while
  // laying out each glyph separately.
  double _size = 0;
  String? _family;
  List<String>? _fallback;
  FontWeight? _weight;
  FontStyle? _slant;
  ParagraphStyle? _paragraphStyle;
  TextStyle? _textStyle;

  double get pxBaseline => config.metrics.baseline * config.devicePixelRatio;

  double get pxFontSize => config.fontSize * config.devicePixelRatio;

  double get pxItalicOverhang => max(1.0, (pxFontSize * 0.15).ceilToDouble());

  Paragraph buildParagraph(
    String text, {
    required bool bold,
    required bool italic,
    required double size,
    required double width,

    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final resolvedFontFamily = fontFamily ?? config.fontFamily;
    final resolvedFontFamilyFallback =
        fontFamilyFallback ?? config.fontFamilyFallback;

    final weight = bold ? FontWeight.bold : config.fontWeight;
    final slant = italic ? FontStyle.italic : FontStyle.normal;
    var paragraphStyle = _paragraphStyle;
    var textStyle = _textStyle;
    if (paragraphStyle == null ||
        textStyle == null ||
        _size != size ||
        _family != resolvedFontFamily ||
        !identical(_fallback, resolvedFontFamilyFallback) ||
        _weight != weight ||
        _slant != slant) {
      paragraphStyle = ParagraphStyle(
        textAlign: .start,
        fontSize: size,
        fontFamily: resolvedFontFamily,
      );
      textStyle = TextStyle(
        color: const Color(0xFFFFFFFF),
        fontSize: size,
        fontFamily: resolvedFontFamily,
        fontFamilyFallback: resolvedFontFamilyFallback,
        decoration: TextDecoration.none,
        fontWeight: weight,
        fontStyle: slant,
      );
      _size = size;
      _family = resolvedFontFamily;
      _fallback = resolvedFontFamilyFallback;
      _weight = weight;
      _slant = slant;
      _paragraphStyle = paragraphStyle;
      _textStyle = textStyle;
    }
    return (ParagraphBuilder(paragraphStyle)
          ..pushStyle(textStyle)
          ..addText(text)
          ..pop())
        .build()
      ..layout(ParagraphConstraints(width: width));
  }

  @override
  void clear() {
    _clearStyles();
    super.clear();
  }

  @override
  void configure(AtlasConfig config) {
    _clearStyles();
    super.configure(config);
  }

  @override
  void dispose() {
    _clearStyles();
    super.dispose();
  }

  void _clearStyles() {
    _family = null;
    _fallback = null;
    _paragraphStyle = null;
    _textStyle = null;
  }
}
