import '../bindings/bindings.dart';
import '../generated/libghostty_enums.g.dart';

/// Encodes terminal color scheme reports.
extension ColorSchemeReportEncode on ColorScheme {
  /// Returns `ESC [ ? 997 ; 1 n` for [ColorScheme.dark] and
  /// `ESC [ ? 997 ; 2 n` for [ColorScheme.light].
  ///
  /// Send unsolicited reports only when reporting mode 2031 is enabled.
  String encode() => bindings.utility.colorSchemeReportEncode(this);
}

/// Encodes focus changes for programs that enable focus reporting (mode 1004).
extension FocusEventEncode on FocusEvent {
  /// Returns `CSI I` for [FocusEvent.gained] or `CSI O` for [FocusEvent.lost].
  String encode() => bindings.utility.focusEncode(this);
}

/// Encodes the terminal dimensions requested by a program.
extension SizeReportStyleEncode on SizeReportStyle {
  /// Returns a size report using the grid size and the size of one cell
  /// in pixels.
  ///
  /// [SizeReportStyle.mode2048] reports the grid and its pixel dimensions.
  /// [SizeReportStyle.csi14T] reports the grid in pixels,
  /// [SizeReportStyle.csi16T] reports one cell in pixels, and
  /// [SizeReportStyle.csi18T] reports the row and column counts.
  ///
  /// Throws [RangeError] unless [rows] and [columns] are between 0 and 65535
  /// and [cellWidth] and [cellHeight] are between 0 and 4294967295.
  ///
  /// ```dart
  /// final report = SizeReportStyle.csi18T.encode(
  ///   rows: 24, columns: 80, cellWidth: 8, cellHeight: 16,
  /// );
  /// ```
  String encode({
    required int rows,
    required int columns,
    required int cellWidth,
    required int cellHeight,
  }) {
    RangeError.checkValueInInterval(rows, 0, 0xffff, 'rows');
    RangeError.checkValueInInterval(columns, 0, 0xffff, 'columns');
    RangeError.checkValueInInterval(cellWidth, 0, 0xffffffff, 'cellWidth');
    RangeError.checkValueInInterval(cellHeight, 0, 0xffffffff, 'cellHeight');
    return bindings.utility.sizeReportEncode(
      this,
      rows,
      columns,
      cellWidth,
      cellHeight,
    );
  }
}
