// Raw strings keep the regular expression fragments readable.
// ignore_for_file: unnecessary_raw_strings

import 'package:flutter/foundation.dart' show internal;

/// Built-in URL, URI, and file path patterns used for terminal links.
///
/// We keep these patterns close to Ghostty's URL and path matching behavior
/// where that behavior maps cleanly to Dart regular expressions.
@internal
abstract final class TextLinkPatterns() {
  /// Maximum logical-line length scanned by built-in and custom regex rules.
  static const maxLineLength = 8192;

  /// Maximum matches accepted from one logical line for each detector pass.
  static const maxMatchesPerLine = 256;

  /// Matches URLs, URIs, POSIX paths, Windows paths, and `.` or `..`.
  static Iterable<RegExpMatch> matches(String text) =>
      _marker.hasMatch(text) ? _link.allMatches(text) : const [];

  // Avoid the path alternatives on ordinary output, including timestamps.
  // Every built-in link has a path separator, a dot, or a known URI scheme.
  static final _marker = RegExp('[/\\\\.]|$_urlSchemes');
  static final _link = RegExp(_source);

  static const _urlSchemes =
      r'https?://|mailto:|ftp://|file:|ssh:|git://|ssh://|tel:|magnet:|ipfs://|ipns://|gemini://|gopher://|news:';
  static const _ipv6Url = r'\[[0-9a-fA-F:]+\](?::[0-9]+)?';
  static const _urlChars = r'[\w\-.~:/?#@!$&*+,;=%\[\]\(\)]';
  static const _pathChars = r'[\w\-.~:/$?#@!&*+;=%]';
  static const _posixRootedPrefix =
      r'(?:\.\./|\.\/|(?<!\w)~/|(?:[\w][\w\-.]*/)*(?<!\w)\$[A-Za-z_]\w*/|\.[\w][\w\-.]*/|(?<![\w~/])/(?!/))';
  static final _posixDottedPath = [
    r'(?=[\w\-.~:/$?#@!&*+;=%]*\.)',
    _pathChars,
    r'+(?:(?<!:) (?!\w+://)(?!\.{0,2}/)(?!~/)[\w\-.~:/$?#@!&*+;=%]*[/.])*(?<!:)',
  ].join();
  static final _posixUndottedPath = [
    r'(?![\w\-.~:/$?#@!&*+;=%]*\.)',
    _pathChars,
    r'+(?:(?<!:) (?!\w+://)(?!\.{0,2}/)(?!~/)[\w\-.~:/$?#@!&*+;=%]+)*(?<!:)',
  ].join();
  static const _posixBarePath =
      r'(?<![\w$~])[\w][\w\-.]*/[\w\-.~:/$?#@!&*+;=%]*\.[\w\-.~:/$?#@!&*+;=%]+';
  static final _windowsRootedPath = [
    r'(?:[A-Za-z]:[\\/]|\\\\[^\\/ ]+[\\/][^\\/ ]+[\\/]|\.{1,2}\\)',
    r'[\w\-.~:\\/$?#@!&*+;=%\\]+',
  ].join();
  static const _windowsBarePath =
      r'(?<![\w$~])[\w][\w\-.]*\\[\w\-.~:\\/$?#@!&*+;=%\\]*\.[\w\-.~:\\/$?#@!&*+;=%\\]+';
  static const _currentDirectoryPath = r'(?<![\w./$~-])\.{1,2}(?![\w./])';
  static final _source = [
    '(?<uri>(?:$_urlSchemes)(?:$_ipv6Url|$_urlChars+)+)',
    '$_posixRootedPrefix(?:$_posixDottedPath|$_posixUndottedPath)',
    _posixBarePath,
    _windowsRootedPath,
    _windowsBarePath,
    _currentDirectoryPath,
  ].join('|');

  /// Retain path spelling and parse only the URI alternative of [matches].
  static (String, Uri?) parse(RegExpMatch match) {
    final uri = match.namedGroup('uri');
    if (uri == null) return (_trimTrailingPathProse(match[0]!), null);
    final text = _trimTrailingPunctuation(uri);
    return (text, Uri.tryParse(text));
  }

  static String _trimTrailingPathProse(String text) {
    if (!text.contains(' ')) return text;

    final segments = text.split(' ');
    var end = segments.first.length;
    var foundPath = false;
    for (final segment in segments.skip(1)) {
      final fileLike =
          segment.contains('/') ||
          segment.contains(r'\') ||
          segment.contains('.');
      if (segment.isEmpty || (foundPath && !fileLike)) break;
      foundPath |= fileLike;
      end += segment.length + 1;
    }
    return text.substring(0, end);
  }

  static String _trimTrailingPunctuation(String text) {
    var end = text.length;
    while (end > 0) {
      final code = text.codeUnitAt(end - 1);
      if (code != 0x2E && code != 0x2C) break;
      end--;
    }
    if (end > 0 && text.codeUnitAt(end - 1) == 0x29) {
      final opens = '('.allMatches(text).length;
      final closes = ')'.allMatches(text).length;
      if (closes > opens) end--;
    }
    return text.substring(0, end);
  }
}
