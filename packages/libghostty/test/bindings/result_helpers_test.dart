import 'package:libghostty/src/bindings/result_helpers.dart';
import 'package:libghostty/src/generated/libghostty_enums.g.dart';
import 'package:libghostty/src/types/exceptions.dart';
import 'package:test/test.dart';

void main() {
  group('checkResultCode', () {
    test('accepts success', () {
      expect(() => checkResultCode(Result.success.value), returnsNormally);
    });

    for (final (result, type) in [
      (Result.outOfMemory, isA<OutOfMemoryException>()),
      (Result.invalidValue, isA<InvalidValueException>()),
      (Result.outOfSpace, isA<OutOfSpaceException>()),
      (Result.noValue, isA<NoValueException>()),
      (Result.ioError, isA<IoException>()),
      (Result.limitExceeded, isA<LimitExceededException>()),
      (Result.rejected, isA<RejectedException>()),
      (Result.unsupported, isA<UnsupportedException>()),
    ]) {
      test('retains the code and operation for ${result.name}', () {
        expect(
          () => checkResultCode(result.value, operation: 'ghostty_test'),
          throwsA(
            type
                .having((error) => error.code, 'code', result.value)
                .having(
                  (error) => error.operation,
                  'operation',
                  'ghostty_test',
                ),
          ),
        );
      });
    }

    for (final code in [17, -99]) {
      test('preserves unknown result $code and its operation', () {
        expect(
          () => checkResultCode(code, operation: 'ghostty_test'),
          throwsA(
            isA<UnknownResultException>()
                .having((error) => error.code, 'code', code)
                .having(
                  (error) => error.operation,
                  'operation',
                  'ghostty_test',
                ),
          ),
        );
      });
    }
  });

  group('checkRequiredCode', () {
    test('has output only on success', () {
      expect(checkRequiredCode(Result.success.value), isTrue);
      expect(
        () => checkRequiredCode(Result.noValue.value),
        throwsA(isA<NoValueException>()),
      );
      expect(
        () => checkRequiredCode(Result.invalidValue.value),
        throwsA(isA<InvalidValueException>()),
      );
    });
  });

  group('checkOptionalCode', () {
    test('distinguishes absence from a native failure', () {
      expect(checkOptionalCode(Result.success.value), isTrue);
      expect(checkOptionalCode(Result.noValue.value), isFalse);
      expect(
        () => checkOptionalCode(Result.invalidValue.value),
        throwsA(isA<InvalidValueException>()),
      );
      expect(
        () => checkOptionalCode(Result.unsupported.value),
        throwsA(isA<UnsupportedException>()),
      );
    });
  });
}
