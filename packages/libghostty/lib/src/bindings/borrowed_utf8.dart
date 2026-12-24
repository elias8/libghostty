import 'dart:convert';
import 'dart:typed_data';

/// Decodes borrowed UTF-8 without exposing its backing storage through errors.
String decodeBorrowedUtf8(Uint8List bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException catch (error, stack) {
    final source = error.source;
    if (source is! List<int>) rethrow;
    Error.throwWithStackTrace(
      FormatException(error.message, Uint8List.fromList(source), error.offset),
      stack,
    );
  }
}
