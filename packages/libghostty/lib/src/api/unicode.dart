import '../bindings/bindings.dart';

/// Returns the terminal display width of [codepoint] in grid cells.
///
/// A code point occupies zero, one, or two cells. Control characters and
/// combining marks can have zero width. Wide characters and many emoji
/// occupy two cells. Values above U+10FFFF return one. Negative values
/// throw [RangeError].
///
/// When mode 2027 is enabled, use [unicodeGraphemeWidth] to account for
/// characters that combine into a single displayed symbol.
int unicodeCodepointWidth(int codepoint) {
  RangeError.checkNotNegative(codepoint, 'codepoint');
  if (codepoint > 0x10ffff) return 1;
  return bindings.utility.unicodeCodepointWidth(codepoint);
}

/// Measures the first grapheme cluster in [codepoints].
///
/// Returns the number of code points consumed and the width in cells.
/// An empty list returns `(consumed: 0, width: 0)`. A value above U+10FFFF
/// counts as a single cell on its own. Negative values throw [RangeError].
///
/// This follows terminal mode 2027, including emoji sequences, skin tone
/// modifiers, and combining marks. With that mode disabled, sum the results
/// of [unicodeCodepointWidth] instead. Neither approach interprets control
/// sequences.
///
/// Supply the entire first cluster. If input arrives in chunks and `consumed`
/// would reach the end of a chunk, wait for more input or the end of the
/// stream. The next code point could change the cluster's width.
({int consumed, int width}) unicodeGraphemeWidth(List<int> codepoints) {
  var end = codepoints.length;
  for (var i = 0; i < codepoints.length; i++) {
    final codepoint = codepoints[i];
    if (codepoint > 0x10ffff && i < end) end = i;
    RangeError.checkNotNegative(codepoint, 'codepoints');
  }
  if (end == 0 && codepoints.isNotEmpty) return (consumed: 1, width: 1);
  return bindings.utility.unicodeGraphemeWidth(
    end == codepoints.length ? codepoints : codepoints.sublist(0, end),
  );
}
