import 'dart:ui' show Image;

import 'package:libghostty/libghostty.dart';

import '../sprite/sprite_face.dart';
import 'atlas_budget.dart';
import 'atlas_config.dart';
import 'atlas_entry.dart';
import 'atlas_lane.dart';
import 'shaped_paragraph_cache.dart';

export 'atlas_config.dart';
export 'atlas_entry.dart';

typedef TextAtlasKey = ({String text, bool bold, bool italic});

/// Caches glyphs in four textures. The atlas owns cached glyphs. Callers
/// must dispose any [DirectGlyph] returned when a glyph cannot be cached.
final class Atlas(AtlasConfig config, {AtlasBudget? budget}) {
  final double devicePixelRatio = config.devicePixelRatio;
  final paragraphs = ShapedParagraphCache(config);
  final AtlasBudget _budget = budget ?? AtlasBudget();
  final _spriteFace = SpriteFace();
  late final _textLane = TextLane(budget: _budget);
  late final _emojiLane = EmojiLane(budget: _budget);
  late final _spriteLane = SpriteLane(budget: _budget);
  late final _decorationLane = DecorationLane(budget: _budget);
  late final _lanes = [_textLane, _emojiLane, _spriteLane, _decorationLane];

  // An ASCII alias costs one index slot, just like a non-ASCII alias.
  // Four style variants for each printable character excluding space.
  static const _asciiCount = 94;
  final _ascii = List<AtlasEntry?>.filled(_asciiCount * 4, null);
  final _codepoints = <int, AtlasEntry>{};
  final _text = <(TextAtlasKey, int, bool), AtlasEntry>{};
  final _emoji = <(TextAtlasKey, int), AtlasEntry>{};

  // Box drawing and block elements form one dense range. Keep only their
  // single-cell entries here. Other sprites and spans use the sparse map.
  static const _firstBox = 0x2500;
  static const _lastBox = 0x259f;
  final _boxes = List<AtlasEntry?>.filled(_lastBox - _firstBox + 1, null);
  final _sprites = <int, AtlasEntry>{};
  final _decorations = <SgrUnderline, AtlasEntry>{};

  this {
    for (final lane in _lanes) {
      lane.configure(config);
    }
  }

  int get cacheSize =>
      _text.length +
      _emoji.length +
      _boxes.whereType<AtlasEntry>().length +
      _sprites.length +
      _decorations.length;

  Image? get decorationImage => _decorationLane.image;

  Image? get emojiImage => _emojiLane.image;

  Image? get spriteImage => _spriteLane.image;

  Image? get textImage => _textLane.image;

  Image? imageFor(AtlasEntry entry) => switch (entry.lane) {
    .text => textImage,
    .emoji => emojiImage,
    .sprite => spriteImage,
    .decoration => decorationImage,
  };

  bool hasSprite(int codepoint) => _spriteFace.hasCodepoint(codepoint);

  @pragma('wasm:prefer-inline')
  static bool isBoxOrBlock(int cp) => cp >= _firstBox && cp <= _lastBox;

  /// A single-cell box or block already rasterized in the sprite lane.
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline')
  AtlasEntry? cachedBox(int codepoint) => _boxes[codepoint - _firstBox];

  void ensureImage() {
    for (final lane in _lanes) {
      lane.ensureImage();
    }
  }

  void dispose() {
    paragraphs.dispose();
    clear();
  }

  void clear() {
    for (final lane in _lanes) {
      lane.clear();
    }
    _text.clear();
    _emoji.clear();
    _codepoints.clear();
    _sprites.clear();
    _boxes.fillRange(0, _boxes.length);
    _decorations.clear();
    _ascii.fillRange(0, _ascii.length);
    _budget.clearIndexes();
  }

  Glyph? resolve({
    required String? content,
    required int codepoint,
    required int graphemeLength,
    required Style style,
    required int span,
    bool borrowedCell = false,
  }) {
    if (graphemeLength == 0 ||
        codepoint == 0x10eeee ||
        content == '' ||
        content == ' ' ||
        (graphemeLength == 1 && codepoint == 0x20)) {
      return null;
    }
    final single = graphemeLength == 1;
    if (single) {
      return addCodepoint(
        codepoint,
        bold: style.bold,
        italic: style.italic,
        span: span,
        centerInFirstCell: borrowedCell,
        emoji: span == 2 && !borrowedCell && _isEmoji(codepoint),
      );
    }
    final text = content ?? String.fromCharCode(codepoint);
    return add(
      (text: text, bold: style.bold, italic: style.italic),
      span: span,
      emoji:
          text.contains('\uFE0F') ||
          (span == 2 &&
              !borrowedCell &&
              _isEmoji(codepoint) &&
              !text.contains('\uFE0E')),
      centerInFirstCell: borrowedCell,
    );
  }

  static int _variant({required bool bold, required bool italic}) =>
      (bold ? 1 : 0) | (italic ? 2 : 0);

  static int _asciiIndex(int codepoint, int variant) =>
      codepoint - 0x21 + variant * _asciiCount;

  AtlasEntry? cachedAscii(int codepoint, Style style) {
    assert(
      codepoint >= 0x21 && codepoint <= 0x7e,
      'Expected printable ASCII excluding space',
    );
    return _ascii[_asciiIndex(
      codepoint,
      _variant(bold: style.bold, italic: style.italic),
    )];
  }

  Glyph addCodepoint(
    int codepoint, {
    required bool bold,
    required bool italic,
    int span = 1,
    bool emoji = false,
    bool centerInFirstCell = false,
  }) {
    // ASCII needs only a single indexed read. For other characters put the
    // style and span above the 21 Unicode bits to avoid a record per hit.
    final style = _variant(bold: bold, italic: italic);
    final ascii =
        span == 1 &&
        !emoji &&
        !centerInFirstCell &&
        codepoint >= 0x21 &&
        codepoint <= 0x7e;
    if (codepoint >= _firstBox) {
      // Geometry depends on the codepoint and span, not the font style.
      // Check the atlas before consulting the sprite registry.
      final key = codepoint | (span << 21);
      final box = span == 1 && isBoxOrBlock(codepoint);
      final cached = box ? cachedBox(codepoint) : _sprites[key];
      if (cached != null) return cached;
      final sprite = _spriteFace.glyphFor(codepoint);
      if (sprite != null) {
        return _addSprite(
          key,
          span,
          sprite,
          box ? codepoint - _firstBox : null,
        );
      }
    }
    final index = ascii
        ? _asciiIndex(codepoint, style)
        : codepoint |
              (style << 21) |
              (centerInFirstCell ? 1 << 23 : 0) |
              (emoji ? 1 << 24 : 0) |
              (span << 25);
    final hit = ascii ? _ascii[index] : _codepoints[index];
    if (hit != null) return hit;
    final glyph = add(
      (text: String.fromCharCode(codepoint), bold: bold, italic: italic),
      span: span,
      emoji: emoji,
      centerInFirstCell: centerInFirstCell,
    );
    // The primary entry may have consumed the last available slot.
    if (glyph is AtlasEntry && _budget.canIndex(1, 0)) {
      if (ascii) {
        _ascii[index] = glyph;
      } else {
        _codepoints[index] = glyph;
      }
      _budget.addIndex(1, 0);
    }
    return glyph;
  }

  Glyph _addSprite(int key, int span, SpriteGlyph sprite, int? boxIndex) {
    final glyph = _spriteLane.rasterizeSprite(
      sprite,
      span: span,
      admit: _budget.canIndex(1, 0),
    );
    if (boxIndex == null) return _cache(_sprites, key, glyph);
    if (glyph is AtlasEntry) {
      _boxes[boxIndex] = glyph;
      _budget.addIndex(1, 0);
    }
    return glyph;
  }

  Glyph addDecoration(SgrUnderline style) =>
      _decorations[style] ??
      _cache(
        _decorations,
        style,
        _decorationLane.rasterizeDecoration(
          style,
          admit: _budget.canIndex(1, 0),
        ),
      );

  Glyph add(
    TextAtlasKey key, {
    int span = 1,
    bool emoji = false,
    bool centerInFirstCell = false,
  }) {
    final bytes = key.text.length * 2;
    if (emoji) {
      final index = (key, span);
      return _emoji[index] ??
          _cache(
            _emoji,
            index,
            _emojiLane.rasterizeEmoji(
              key.text,
              bold: key.bold,
              italic: key.italic,
              span: span,
              admit: _budget.canIndex(1, bytes),
            ),
            bytes: bytes,
          );
    }
    final index = (key, span, centerInFirstCell);
    return _text[index] ??
        _cache(
          _text,
          index,
          _textLane.rasterizeText(
            key.text,
            bold: key.bold,
            italic: key.italic,
            span: span,
            centerInFirstCell: centerInFirstCell,
            admit: _budget.canIndex(1, bytes),
          ),
          bytes: bytes,
        );
  }

  Glyph _cache<K>(
    Map<K, AtlasEntry> entries,
    K key,
    Glyph glyph, {
    int bytes = 0,
  }) {
    if (glyph is AtlasEntry) {
      entries[key] = glyph;
      _budget.addIndex(1, bytes);
    }
    return glyph;
  }
}

// Cell width alone cannot distinguish color emoji from wide text such as
// CJK extensions, Tangut and Kana. Limit the color lane to the Unicode
// symbol and pictograph ranges that contain wide emoji.
bool _isEmoji(int cp) =>
    cp >= 0x2300 && cp <= 0x2bff || cp >= 0x1f000 && cp <= 0x1faff;
