part of 'atlas_lane.dart';

/// Rasterizes built-in geometry glyphs into the sprite atlas.
class SpriteLane({super.initialSize, super.maxSize, super.budget})
    extends AtlasLane {
  // Extra atlas pixels outside the sampled source rect. The sampled source
  // may itself extend beyond the cell so sprites can draw cell-overflowing
  // geometry while keeping cell coordinates stable.
  static const _sourceGutter = 1.0;

  late final _paintContext = SpriteContext();

  this : super(entryLane: .sprite);

  Glyph rasterizeSprite(SpriteGlyph glyph, {int span = 1, bool admit = true}) {
    final width = pxCellWidth * span;
    final height = pxCellHeight;
    final cell = Rect.fromLTWH(0, 0, width, height);
    final padding = (_paintContext.thickness(cell) * 1.5).ceilToDouble();
    return _addRaster(
      _SpriteRaster(_paintContext, glyph, Size(width, height), padding),
      admit: admit,
    );
  }
}

final class _SpriteRaster(
  final SpriteContext _spriteContext,
  final SpriteGlyph glyph,
  Size cellExtent,
  double padding,
) extends _GlyphRaster {
  final cell = Rect.fromLTWH(
    padding,
    padding,
    cellExtent.width,
    cellExtent.height,
  );
  static const _sourceGutter = SpriteLane._sourceGutter;

  this
    : super(
        Size(cellExtent.width + padding * 2, cellExtent.height + padding * 2),
        bearing: Offset(-padding, -padding),
        gutter: _sourceGutter,
      );

  @override
  void paintSource(Canvas canvas) {
    _paintGlyph(canvas);
    _paintSourceGutter(canvas, Offset.zero & extent);
  }

  void _copyGutter(Canvas canvas, Rect clip, double dx, double dy) {
    canvas.save();
    canvas.clipRect(clip, doAntiAlias: false);
    canvas.translate(dx, dy);
    _paintGlyph(canvas);
    canvas.restore();
  }

  void _paintGlyph(Canvas canvas) {
    _spriteContext.reset();
    glyph.paint(canvas, cell, _spriteContext);
  }

  void _paintSourceGutter(Canvas canvas, Rect source) {
    const g = _sourceGutter;
    final l = source.left;
    final t = source.top;
    final r = source.right;
    final b = source.bottom;
    final w = source.width;
    final h = source.height;

    // Keep sprite geometry tied to the sampled cell. Painting once into an
    // inflated cell would move fractional block and mosaic boundaries.
    _copyGutter(canvas, .fromLTWH(l - g, t, g, h), -g, 0);
    _copyGutter(canvas, .fromLTWH(r, t, g, h), g, 0);
    _copyGutter(canvas, .fromLTWH(l, t - g, w, g), 0, -g);
    _copyGutter(canvas, .fromLTWH(l, b, w, g), 0, g);
    _copyGutter(canvas, .fromLTWH(l - g, t - g, g, g), -g, -g);
    _copyGutter(canvas, .fromLTWH(r, t - g, g, g), g, -g);
    _copyGutter(canvas, .fromLTWH(l - g, b, g, g), -g, g);
    _copyGutter(canvas, .fromLTWH(r, b, g, g), g, g);
  }
}

/// Rasterizes underline decoration geometry into the decoration atlas.
class DecorationLane({super.initialSize, super.maxSize, super.budget})
    extends AtlasLane {
  late final _fill = Paint()..color = const Color(0xFFFFFFFF);
  late final _stroke = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = .stroke
    ..strokeJoin = .round;
  late final _wave = Path();

  var _pxUnderlinePosition = 0.0;
  var _pxUnderlineThickness = 1.0;

  // Bottom padding for decoration sprites (cell height / 4). Allows
  // curly and double underlines to extend below the cell boundary.
  var _pxDecorationPadding = 0.0;

  this : super(entryLane: .decoration);

  @override
  void configure(AtlasConfig config) {
    super.configure(config);
    _pxUnderlinePosition =
        (config.metrics.underlinePosition * config.devicePixelRatio)
            .roundToDouble();
    _pxUnderlineThickness = max(
      1.0,
      (config.metrics.underlineThickness * config.devicePixelRatio)
          .roundToDouble(),
    );
    _pxDecorationPadding = (pxCellHeight / 4).floorToDouble();
  }

  Glyph rasterizeDecoration(SgrUnderline style, {bool admit = true}) {
    return _addRaster(
      _DecorationRaster(
        this,
        style,
        Size(pxCellWidth, pxCellHeight + _pxDecorationPadding),
        _pxUnderlinePosition,
        _pxUnderlineThickness,
      ),
      admit: admit,
    );
  }
}

final class _DecorationRaster(
  final DecorationLane _lane,
  final SgrUnderline style,
  super.extent,
  final double underlinePosition,
  final double thickness,
) extends _GlyphRaster {
  @override
  void paintSource(Canvas canvas) {
    final width = extent.width;
    final bottom = extent.height;
    switch (style) {
      case SgrUnderline.none:
        break;

      case SgrUnderline.single:
        // Clamp underline to stay within the sprite (cell + padding).
        _paintBar(canvas, 0, min(underlinePosition, bottom - thickness), width);

      case SgrUnderline.double:
        // Fit both lines in the padded atlas cell.
        final underlineY = min(underlinePosition, bottom - 2 * thickness);
        _paintBar(canvas, 0, max(0.0, underlineY - thickness), width);
        _paintBar(canvas, 0, underlineY + thickness, width);

      case SgrUnderline.dotted:
        // Dot radius derived from line thickness (sqrt(1/2) gives area-
        // equivalent circle). Dot count is bounded: at least 1 dot,
        // at most enough to fit with 2-radius spacing, and at least
        // 1-radius gaps between dots so they don't merge.
        final radius = sqrt1_2 * thickness;
        final centerY = min(
          underlinePosition + 0.5 * thickness,
          bottom - radius.ceilToDouble(),
        );
        final dotCount = max(
          1.0,
          min(
            (width / (4 * radius)).ceilToDouble(),
            min(
              (width / (3 * radius)).floorToDouble(),
              (width / (2 * radius + 1)).floorToDouble(),
            ),
          ),
        );
        final spacing = width / dotCount;
        for (var i = 0; i < dotCount.toInt(); i++) {
          canvas.drawCircle(
            Offset(spacing / 2 + spacing * i, centerY),
            radius,
            _lane._fill,
          );
        }

      case SgrUnderline.dashed:
        final y = min(underlinePosition, bottom - thickness);
        final intWidth = width.toInt();
        final dashWidth = intWidth ~/ 3 + 1;
        final dashCount = intWidth ~/ dashWidth + 1;
        for (var i = 0; i < dashCount; i += 2) {
          _paintBar(
            canvas,
            (i * dashWidth).toDouble(),
            y,
            dashWidth.toDouble(),
          );
        }

      case SgrUnderline.curly:
        // S-shaped cubic Bezier: starts at bottom-left, curves up to center,
        // then back down to bottom-right. controlRatio (0.4) flattens the
        // curve slightly for a smooth wave that tiles seamlessly across
        // adjacent cells (butt stroke caps prevent overlap at seams).
        final amplitude = width / pi;
        final top = min(underlinePosition, bottom - amplitude - thickness);
        final trough = top + amplitude;
        final center = width / 2;
        final control = 0.4 * center;
        final path = _lane._wave
          ..reset()
          ..moveTo(0, trough)
          ..cubicTo(control, trough, center - control, top, center, top)
          ..cubicTo(
            center + control,
            top,
            width - control,
            trough,
            width,
            trough,
          );
        canvas.drawPath(path, _lane._stroke..strokeWidth = thickness);
    }
  }

  void _paintBar(Canvas canvas, double x, double y, double width) {
    canvas.drawRect(Rect.fromLTWH(x, y, width, thickness), _lane._fill);
  }
}
