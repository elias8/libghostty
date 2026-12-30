import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('KittyKeyFlags', () {
    test('maps each protocol flag to its own bit', () {
      const flags = [
        KittyKeyFlags.disambiguate(),
        KittyKeyFlags.reportEvents(),
        KittyKeyFlags.reportAlternates(),
        KittyKeyFlags.reportAll(),
        KittyKeyFlags.reportAssociated(),
      ];

      expect(flags.map((flag) => flag.value), [1, 2, 4, 8, 16]);
      expect(const KittyKeyFlags.disabled().isDisabled, isTrue);
      expect(const KittyKeyFlags.all().isDisabled, isFalse);
      expect(flags.reduce((a, b) => a | b), const KittyKeyFlags.all());
    });

    test('union and intersection preserve the requested flags', () {
      const disambiguate = KittyKeyFlags.disambiguate();
      const reportEvents = KittyKeyFlags.reportEvents();
      final combined = disambiguate | reportEvents;
      final reordered = reportEvents | disambiguate;

      expect(combined.value, 3);
      expect(combined, reordered);
      expect(combined.hashCode, reordered.hashCode);
      expect(combined & disambiguate, disambiguate);
      expect((combined & const KittyKeyFlags.reportAll()).isDisabled, isTrue);
    });
  });
}
