import 'package:flterm/flterm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LinkSettings', () {
    test('enables all link types by default', () {
      const settings = LinkSettings();

      expect(settings.types, {LinkType.osc8, LinkType.text, LinkType.custom});
      expect(settings.modifier, ActivationModifier.primary);
      expect(settings.rules, isEmpty);
    });

    test('compares link types as a set', () {
      const first = LinkSettings(types: {LinkType.osc8, LinkType.text});
      const second = LinkSettings(types: {LinkType.text, LinkType.osc8});

      expect(first, second);
      expect(first.hashCode, second.hashCode);
    });
  });

  group('LinkRule', () {
    test('compares the regex pattern and matching flags by value', () {
      LinkRule rule({bool caseSensitive = true}) => LinkRule(
        id: 'issue',
        pattern: RegExp(r'ISSUE-(\d+)', caseSensitive: caseSensitive),
        priority: 10,
        highlightMode: LinkHighlightMode.always,
      );

      final first = rule();
      final second = rule();
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(rule(caseSensitive: false)));
    });
  });
}
