@Tags(['ffi'])
library;

import 'package:libghostty/src/bindings/selection/ffi.dart';
import 'package:test/test.dart';

void main() {
  group('FfiSelectionBindings', () {
    test('creates and clears a selection gesture event', () {
      final selection = FfiSelectionBindings();
      final event = selection.selectionGestureEventNew(.press);
      addTearDown(() => selection.selectionGestureEventFree(event));

      selection.selectionGestureEventClear(event, .position);

      expect(event.value, isNonZero);
    });
  });
}
