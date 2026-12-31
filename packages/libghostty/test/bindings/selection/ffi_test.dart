@Tags(['ffi'])
library;

import 'package:libghostty/src/bindings/selection/ffi.dart';
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';

void main() {
  group('FfiSelectionBindings', () {
    test('accepts a position clear but rejects an invalid option', () {
      final selection = FfiSelectionBindings();
      final event = selection.selectionGestureEventNew(.press);
      addTearDown(() => selection.selectionGestureEventFree(event));

      expect(event.value, isNonZero);
      selection.selectionGestureEventSetPosition(event, 12, 24);
      selection.selectionGestureEventClear(event, .position);
      expect(
        () => selection.selectionGestureEventClear(event, .invalid),
        throwsA(
          isA<InvalidValueException>().having(
            (error) => error.operation,
            'operation',
            'ghostty_selection_gesture_event_set',
          ),
        ),
      );
    });
  });
}
