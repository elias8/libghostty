import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

void main() {
  group('FormatterExtra', () {
    FormatterExtra create({bool modes = true, bool cursor = true}) =>
        FormatterExtra(cursor: cursor, modes: modes);

    test('compares and hashes by value', () {
      final value = create();
      final copy = create();

      expect(value, copy);
      expect(value.hashCode, copy.hashCode);
      expect(value, isNot(create(modes: false)));
      expect(value, isNot(create(cursor: false)));
    });
  });
}
