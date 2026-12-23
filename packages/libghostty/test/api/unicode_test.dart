import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('unicode utilities', () {
    test('out of range values cannot wrap to controls or combining marks', () {
      expect(unicodeCodepointWidth(0x100000000), 1);
      expect(unicodeGraphemeWidth([0x100000301]), (consumed: 1, width: 1));
      expect(unicodeGraphemeWidth([65, 0x100000301]), (consumed: 1, width: 1));
    });

    group('unicodeCodepointWidth', () {
      test('returns zero for combining marks', () {
        final width = unicodeCodepointWidth(0x0301);
        expect(width, 0);
      });

      test('returns two for wide codepoints', () {
        final width = unicodeCodepointWidth(0x1F600);
        expect(width, 2);
      });
    });

    group('unicodeGraphemeWidth', () {
      test('returns consumed count and width', () {
        final result = unicodeGraphemeWidth([0x1F469, 0x200D, 0x1F4BB]);
        expect(result.consumed, 3);
        expect(result.width, 2);
      });

      test('widens a text-default emoji with a skin tone modifier', () {
        expect(unicodeGraphemeWidth([0x261D]), (consumed: 1, width: 1));
        expect(unicodeGraphemeWidth([0x261D, 0x1F3FB]), (
          consumed: 2,
          width: 2,
        ));
      });
    });
  });
}
