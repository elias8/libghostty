import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('DeviceAttributesSecondary', () {
    DeviceAttributesSecondary create({int firmwareVersion = 42}) =>
        DeviceAttributesSecondary(firmwareVersion: firmwareVersion);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(firmwareVersion: 43)));
    });
  });

  group('DeviceAttributesTertiary', () {
    DeviceAttributesTertiary create({int unitId = 42}) =>
        DeviceAttributesTertiary(unitId: unitId);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(unitId: 43)));
    });
  });
}
