import 'package:flterm/src/foundation/surface_geometry.dart';
import 'package:flutter/painting.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart' show MouseEncoderSize;

void main() {
  group('SurfaceGeometry', () {
    SurfaceMeasurement measurement({
      int cols = 80,
      int rows = 24,
      double cellWidth = 8,
      double cellHeight = 16,
      EdgeInsets padding = const .fromLTRB(1, 2, 7, 2),
      double devicePixelRatio = 2,
    }) => SurfaceMeasurement(
      cols: cols,
      rows: rows,
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      padding: padding,
      devicePixelRatio: devicePixelRatio,
    );

    group('tryFrom', () {
      test('converts each inset and cell dimension to physical pixels', () {
        final geometry = SurfaceGeometry.tryFrom(measurement());
        expect(
          geometry?.pixels,
          const MouseEncoderSize(
            cellWidth: 16,
            cellHeight: 32,
            screenWidth: 1296,
            screenHeight: 776,
            paddingLeft: 2,
            paddingRight: 14,
            paddingTop: 4,
            paddingBottom: 4,
          ),
        );
      });

      for (final entry in {
        'empty grid': measurement(cols: 0),
        'grid beyond the native limit': measurement(rows: 0x10000),
        'zero width': measurement(cellWidth: 0),
        'non-finite height': measurement(cellHeight: double.nan),
        'negative padding': measurement(padding: const .only(top: -1)),
        'zero pixel ratio': measurement(devicePixelRatio: 0),
        'cell rounding to zero pixels': measurement(cellWidth: 0.1),
        'padding beyond the mouse limit': measurement(
          padding: const .only(right: 0x100000000),
        ),
        'screen beyond the mouse limit': measurement(
          cols: 0xffff,
          cellWidth: 0x10002,
          padding: .zero,
          devicePixelRatio: 1,
        ),
      }.entries) {
        test('rejects ${entry.key}', () {
          expect(SurfaceGeometry.tryFrom(entry.value), isNull);
        });
      }
    });

    test('logical changes still matter when the pixel grid is unchanged', () {
      final first = SurfaceGeometry.tryFrom(measurement())!;
      final same = SurfaceGeometry.tryFrom(measurement())!;
      final shifted = SurfaceGeometry.tryFrom(measurement(cellWidth: 8.1))!;
      final padded = SurfaceGeometry.tryFrom(
        measurement(padding: const .fromLTRB(7, 2, 1, 2)),
      )!;
      expect(same, first);
      expect(padded, isNot(first));
      expect(shifted.pixels, first.pixels);
      expect(shifted, isNot(first));
    });
  });
}
