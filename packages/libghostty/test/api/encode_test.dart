import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('ColorScheme', () {
    test('encodes dark and light scheme reports', () {
      expect(ColorScheme.dark.encode(), '\x1b[?997;1n');
      expect(ColorScheme.light.encode(), '\x1b[?997;2n');
    });
  });

  group('FocusEvent', () {
    test('encodes focus gained and lost', () {
      expect(FocusEvent.gained.encode(), '\x1b[I');
      expect(FocusEvent.lost.encode(), '\x1b[O');
    });
  });

  group('SizeReportStyle', () {
    test('rejects sizes that cannot be represented', () {
      expect(
        () => SizeReportStyle.mode2048.encode(
          rows: 65537,
          columns: 1,
          cellWidth: 1,
          cellHeight: 1,
        ),
        throwsRangeError,
      );
    });

    test('encodes each report style', () {
      const reports = {
        SizeReportStyle.mode2048: '\x1b[48;24;80;384;640t',
        SizeReportStyle.csi14T: '\x1b[4;384;640t',
        SizeReportStyle.csi16T: '\x1b[6;16;8t',
        SizeReportStyle.csi18T: '\x1b[8;24;80t',
      };
      for (final entry in reports.entries) {
        expect(
          entry.key.encode(rows: 24, columns: 80, cellWidth: 8, cellHeight: 16),
          entry.value,
          reason: entry.key.name,
        );
      }
    });
  });
}
