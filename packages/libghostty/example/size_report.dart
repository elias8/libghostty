import 'package:libghostty/libghostty.dart';

void main() {
  // Both report rows and columns. Mode 2048 also reports the size in pixels.
  for (final style in [SizeReportStyle.mode2048, SizeReportStyle.csi18T]) {
    final report = style.encode(
      rows: 24,
      columns: 80,
      cellWidth: 9,
      cellHeight: 18,
    );
    print('${style.name}: ${report.replaceAll('\x1b', 'ESC')}');
  }
}
