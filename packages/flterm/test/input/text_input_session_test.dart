import 'package:flterm/src/input/text_input_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TextInputSession', () {
    late TextInputSession handler;
    late List<String> commits;
    late List<int> deletes;
    late int newlineCount;

    List<MethodCall> recordTextInputCalls() {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.textInput, (call) async {
            calls.add(call);
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.textInput, null);
      });
      return calls;
    }

    List<MethodCall> textInputSetClientCalls(List<MethodCall> calls) {
      return calls
          .where((call) => call.method == 'TextInput.setClient')
          .toList();
    }

    Map<String, Object?> textInputConfig(List<MethodCall> calls) {
      final setClientCall = calls.singleWhere(
        (call) => call.method == 'TextInput.setClient',
      );
      final args = setClientCall.arguments as List<Object?>;
      return args[1]! as Map<String, Object?>;
    }

    Map<String, Object?> textInputCall(List<MethodCall> calls, String method) {
      final call = calls.singleWhere((call) => call.method == method);
      return call.arguments! as Map<String, Object?>;
    }

    setUp(() {
      handler = TextInputSession()..viewId = 0;
      commits = [];
      deletes = [];
      newlineCount = 0;
      handler.onTextCommitted = commits.add;
      handler.onDelete = deletes.add;
      handler.onNewline = () => newlineCount++;
    });

    tearDown(() => handler.detach());

    group('updateEditingValueWithDeltas', () {
      void enter() => handler.performAction(.newline);

      void insert(String text) {
        handler.updateEditingValueWithDeltas([
          TextEditingDeltaInsertion(
            oldText: '',
            textInserted: text,
            insertionOffset: 0,
            selection: .collapsed(offset: text.length),
            composing: TextRange.empty,
          ),
        ]);
      }

      void deletePlaceholder() {
        handler.updateEditingValueWithDeltas(const [
          TextEditingDeltaDeletion(
            oldText: ' ',
            deletedRange: TextRange(start: 0, end: 1),
            selection: .collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);
      }

      test(
        'a replacement connection does not inherit a pending edit batch',
        () {
          recordTextInputCalls();
          handler.ensureAttached();
          handler.onTextCommitted = (text) {
            commits.add(text);
            handler.detach();
            handler.ensureAttached();
          };

          handler.updateEditingValueWithDeltas(const [
            TextEditingDeltaInsertion(
              oldText: ' ',
              textInserted: '界',
              insertionOffset: 1,
              selection: .collapsed(offset: 2),
              composing: TextRange.empty,
            ),
            TextEditingDeltaInsertion(
              oldText: ' 界',
              textInserted: 'x',
              insertionOffset: 2,
              selection: .collapsed(offset: 3),
              composing: TextRange(start: 2, end: 3),
            ),
          ]);

          expect(commits, ['界']);
          expect(handler.isAttached, isTrue);
          expect(handler.hasActiveComposition, isFalse);
          expect(handler.currentTextEditingValue.text, ' ');
        },
      );

      test('detaching on Enter stops a grouped newline insertion', () {
        recordTextInputCalls();
        handler.ensureAttached();
        handler.onNewline = () {
          newlineCount++;
          handler.detach();
        };

        handler.updateEditingValueWithDeltas(const [
          TextEditingDeltaInsertion(
            oldText: ' ',
            textInserted: '\n\n',
            insertionOffset: 1,
            selection: .collapsed(offset: 3),
            composing: TextRange.empty,
          ),
        ]);

        expect(newlineCount, 1);
        expect(handler.isAttached, isFalse);
      });

      test('commits multi-character insertion', () {
        insert('hello');

        expect(commits, ['hello']);
      });

      test(
        'commits mixed text and normalizes newlines without key callbacks',
        () {
          insert('a\nb\rc');

          expect(commits, ['a\rb\rc']);
          expect(newlineCount, 0);
        },
      );

      test('does not commit an empty replacement', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'a',
            replacementText: '',
            replacedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(commits, isEmpty);
        expect(newlineCount, 0);
      });

      test('deduplicates burst newline insertions after actions', () {
        enter();
        enter();

        insert('\n');
        insert('\n');

        expect(newlineCount, 2);
      });

      test('deduplicates burst newline actions after insertions', () {
        insert('\n');
        insert('\n');

        enter();
        enter();

        expect(newlineCount, 2);
      });

      testWidgets('a partial duplicate keeps the original Enter deadline', (
        tester,
      ) async {
        enter();
        enter();
        await tester.pump(const Duration(milliseconds: 90));
        insert('\n');
        expect(newlineCount, 2);

        await tester.pump(const Duration(milliseconds: 20));
        insert('\n');
        expect(newlineCount, 3);
        enter();
        expect(newlineCount, 3);
      });

      test('deduplicates grouped newline insertion after actions', () {
        enter();
        enter();

        insert('\n\n');

        expect(newlineCount, 2);
      });

      test('deduplicates actions after grouped newline insertion', () {
        insert('\n\r\n');

        enter();
        enter();

        expect(newlineCount, 2);
      });

      test('committed text ends pending newline action suppression', () {
        insert('\n');
        insert('a');

        enter();

        expect(newlineCount, 2);
      });

      test('committed text ends pending newline delta suppression', () {
        enter();
        insert('a');

        insert('\n');

        expect(newlineCount, 2);
      });

      test('reports deletion character count', () {
        insert('ab');
        commits.clear();

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'ab',
            deletedRange: TextRange(start: 1, end: 2),
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, [1]);
      });

      test('reports multi-character deletion count', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'abc',
            deletedRange: TextRange(start: 0, end: 3),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, [3]);
      });

      test('deletion ends pending newline action suppression', () {
        insert('\n');
        deletePlaceholder();

        enter();

        expect(newlineCount, 2);
      });

      test('deletion ends pending newline delta suppression', () {
        enter();
        deletePlaceholder();

        insert('\n');

        expect(newlineCount, 2);
      });

      test('does not commit composing insertion', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'n',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);

        expect(commits, isEmpty);
      });

      test('does not commit sentinel-only composing insertion', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: ' ',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);

        expect(commits, isEmpty);
        expect(preedit, isEmpty);
        expect(handler.hasActiveComposition, isTrue);
      });

      for (final (mark, suffix) in [('日本', '🙂'), ('e\u0301', '界')]) {
        test('commits the full macOS composition when $mark is retained', () {
          final preedit = <String>[];
          handler.onPreeditChanged = preedit.add;

          // AppKit replaces the whole mark. Flutter can report just the
          // added suffix when the replacement keeps the original prefix.
          TextEditingDelta edit(
            String before,
            String after, {
            bool composing = false,
          }) => TextEditingDelta.fromJSON({
            'oldText': ' $before',
            'deltaText': after,
            'deltaStart': 1,
            'deltaEnd': 1 + before.length,
            'selectionBase': 1 + after.length,
            'selectionExtent': 1 + after.length,
            'composingBase': composing ? 1 : -1,
            'composingExtent': composing ? 1 + after.length : -1,
          });

          handler.updateEditingValueWithDeltas([
            edit('', 'に', composing: true),
            edit('に', mark, composing: true),
          ]);
          expect(commits, isEmpty);

          handler.updateEditingValueWithDeltas([edit(mark, '$mark$suffix')]);
          expect(commits, ['$mark$suffix']);
          expect(preedit, ['に', mark, '']);
        });
      }

      const surrounding = ' previous日本🙂tail';
      const markRange = TextRange(start: 9, end: 13);
      const finalized = TextSelection.collapsed(offset: 9);
      for (final (name, delta, expected) in [
        (
          'interior insertion',
          const TextEditingDeltaInsertion(
            oldText: surrounding,
            textInserted: 'X',
            insertionOffset: 10,
            selection: finalized,
            composing: TextRange.empty,
          ),
          '日X本🙂',
        ),
        (
          'suffix deletion',
          const TextEditingDeltaDeletion(
            oldText: surrounding,
            deletedRange: TextRange(start: 11, end: 13),
            selection: finalized,
            composing: TextRange.empty,
          ),
          '日本',
        ),
        (
          'partial replacement',
          const TextEditingDeltaReplacement(
            oldText: surrounding,
            replacementText: 'X',
            replacedRange: TextRange(start: 10, end: 13),
            selection: finalized,
            composing: TextRange.empty,
          ),
          '日X',
        ),
        (
          'full replacement',
          const TextEditingDeltaReplacement(
            oldText: surrounding,
            replacementText: 'e\u0301',
            replacedRange: markRange,
            selection: finalized,
            composing: TextRange.empty,
          ),
          'e\u0301',
        ),
        (
          'unchanged finalization',
          const TextEditingDeltaNonTextUpdate(
            oldText: surrounding,
            selection: finalized,
            composing: TextRange.empty,
          ),
          '日本🙂',
        ),
        (
          'full removal',
          const TextEditingDeltaDeletion(
            oldText: surrounding,
            deletedRange: markRange,
            selection: finalized,
            composing: TextRange.empty,
          ),
          '',
        ),
        (
          'outside insertion',
          const TextEditingDeltaInsertion(
            oldText: surrounding,
            textInserted: 'Y',
            insertionOffset: 17,
            selection: finalized,
            composing: TextRange.empty,
          ),
          'Y',
        ),
      ]) {
        test('finalizes only the owned text on $name', () {
          handler.updateEditingValue(
            const TextEditingValue(
              text: surrounding,
              selection: finalized,
              composing: markRange,
            ),
          );
          expect(commits, isEmpty);
          handler.updateEditingValueWithDeltas([delta]);
          expect(commits, expected.isEmpty ? isEmpty : [expected]);
          expect(deletes, isEmpty);
        });
      }

      test(
        'a batch that starts another composition keeps the editor intact',
        () {
          final calls = recordTextInputCalls();
          handler.ensureAttached();
          calls.clear();

          handler.updateEditingValueWithDeltas([
            const TextEditingDeltaInsertion(
              oldText: ' ',
              textInserted: '한',
              insertionOffset: 1,
              selection: TextSelection.collapsed(offset: 2),
              composing: TextRange.empty,
            ),
            const TextEditingDeltaInsertion(
              oldText: ' 한',
              textInserted: 'ㄱ',
              insertionOffset: 2,
              selection: TextSelection.collapsed(offset: 3),
              composing: TextRange(start: 2, end: 3),
            ),
          ]);

          expect(commits, ['한']);
          expect(handler.preeditText, 'ㄱ');
          expect(
            calls.where((call) => call.method == 'TextInput.setEditingState'),
            isEmpty,
          );
        },
      );

      test('an IME can commit a prefix and keep the next syllable marked', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: ' ',
            textInserted: '한',
            insertionOffset: 1,
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 1, end: 2),
          ),
          const TextEditingDeltaInsertion(
            oldText: ' 한',
            textInserted: 'ㄱ',
            insertionOffset: 2,
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 2, end: 3),
          ),
        ]);
        expect(commits, ['한']);
        expect(preedit, ['한', 'ㄱ']);
        expect(handler.currentTextEditingValue.text, ' 한ㄱ');

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: ' 한ㄱ',
            replacedRange: TextRange(start: 2, end: 3),
            replacementText: '글',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange.empty,
          ),
        ]);
        expect(commits, ['한', '글']);
        expect(preedit, ['한', 'ㄱ', '']);
      });

      test('commits final composing text', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'n',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'n',
            replacementText: 'ni',
            replacedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        ]);

        expect(commits, isEmpty);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'ni',
            replacementText: '\u4f60',
            replacedRange: TextRange(start: 0, end: 2),
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        expect(commits, ['\u4f60']);
      });

      test('commits composing text finalized by non-text update', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'ni',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        ]);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaNonTextUpdate(
            oldText: '\u4f60',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        expect(commits, ['\u4f60']);
        expect(preedit, ['ni', '']);
      });

      test('ignores deletion that clears preedit text before commit', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'ni',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        ]);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'ni',
            deletedRange: TextRange(start: 0, end: 2),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: '\u4f60',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, isEmpty);
        expect(commits, ['\u4f60']);
      });

      test('reports preedit updates', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'n',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);

        expect(preedit, ['n']);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'n',
            replacementText: 'ni',
            replacedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange(start: 0, end: 2),
          ),
        ]);

        expect(preedit, ['n', 'ni']);
      });

      test('reports empty preedit text after commit', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'a',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'a',
            replacementText: 'A',
            replacedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        expect(preedit, ['a', '']);
      });

      test('commits non-composing replacement text', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'ab',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange.empty,
          ),
        ]);
        commits.clear();

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'ab',
            replacementText: 'cd',
            replacedRange: TextRange(start: 0, end: 2),
            selection: TextSelection.collapsed(offset: 2),
            composing: TextRange.empty,
          ),
        ]);

        expect(commits, ['cd']);
      });

      test('ignores non-text updates', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaNonTextUpdate(
            oldText: '',
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(commits, isEmpty);
        expect(deletes, isEmpty);
        expect(newlineCount, 0);
      });
    });

    group('updateEditingValue', () {
      test('detaching on commit clears composition deletion suppression', () {
        recordTextInputCalls();
        handler.ensureAttached();
        handler.onTextCommitted = (_) => handler.detach();

        handler.updateEditingValue(const TextEditingValue(text: ' 界'));
        handler.ensureAttached();

        expect(handler.consumeCommittedCompositionEdit(), isFalse);
      });

      test('commits finalized composing text', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );

        expect(commits, isEmpty);
        expect(preedit, ['ni']);

        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );

        expect(commits, ['\u4f60']);
        expect(preedit, ['ni', '']);
      });

      test('full values commit only newly finalized marked text', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' previousにtail',
            composing: TextRange(start: 9, end: 10),
          ),
        );
        expect(commits, isEmpty);
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' previous日ほtail',
            composing: TextRange(start: 10, end: 11),
          ),
        );
        expect(commits, ['日']);
        handler.updateEditingValue(
          const TextEditingValue(text: ' previous日本tail'),
        );
        expect(commits, ['日', '本']);
      });

      test('deleting the sentinel in full-value mode sends one Backspace', () {
        handler.updateEditingValue(
          const TextEditingValue(selection: TextSelection.collapsed(offset: 0)),
        );

        expect(deletes, [1]);
        expect(commits, isEmpty);
        expect(handler.currentTextEditingValue.text, ' ');
      });

      test('keeps platform text input attached after candidate commit', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        calls.clear();

        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );

        expect(
          calls.where((call) => call.method == 'TextInput.clearClient'),
          isEmpty,
        );
        expect(calls.where((call) => call.method == 'TextInput.hide'), isEmpty);
      });

      test('strips sentinel from composing text', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 0, end: 3),
          ),
        );

        expect(preedit, ['ni']);
      });

      test('tracks sentinel-only composing range as active composition', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;

        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        );

        expect(handler.hasActiveComposition, isTrue);
        expect(preedit, isEmpty);
        expect(commits, isEmpty);
      });

      test(
        'preserves committed leading and trailing spaces after sentinel',
        () {
          handler.updateEditingValue(
            const TextEditingValue(
              text: '  a ',
              selection: TextSelection.collapsed(offset: 4),
            ),
          );

          expect(commits, [' a ']);
        },
      );
    });

    group('performAction', () {
      test('fires onNewline for newline action', () {
        handler.performAction(TextInputAction.newline);

        expect(newlineCount, 1);
      });
    });

    group('consumeCommittedCompositionEdit', () {
      test('returns true after a committed composition', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );

        final consumed = handler.consumeCommittedCompositionEdit();

        expect(consumed, isTrue);
      });

      test('returns false before a composition commits', () {
        final consumed = handler.consumeCommittedCompositionEdit();

        expect(consumed, isFalse);
      });

      test('does not detach text input', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        calls.clear();

        handler.consumeCommittedCompositionEdit();

        expect(
          calls.where((call) => call.method == 'TextInput.clearClient'),
          isEmpty,
        );
        expect(calls.where((call) => call.method == 'TextInput.hide'), isEmpty);
        expect(handler.isAttached, isTrue);
      });

      test('suppresses only one deletion delta', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        handler.consumeCommittedCompositionEdit();
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: '\u4f60',
            deletedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, isEmpty);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'x',
            deletedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, [1]);
      });

      test('expires suppression after a non-text delta', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        handler.consumeCommittedCompositionEdit();
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaNonTextUpdate(
            oldText: ' ',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange.empty,
          ),
        ]);

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'x',
            deletedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, [1]);
      });

      test(
        'suppresses deletion after a preceding non-text delta in same batch',
        () {
          handler.updateEditingValue(
            const TextEditingValue(
              text: ' \u4f60',
              selection: TextSelection.collapsed(offset: 2),
            ),
          );
          handler.consumeCommittedCompositionEdit();

          handler.updateEditingValueWithDeltas([
            const TextEditingDeltaNonTextUpdate(
              oldText: ' ',
              selection: TextSelection.collapsed(offset: 1),
              composing: TextRange.empty,
            ),
            const TextEditingDeltaDeletion(
              oldText: 'x',
              deletedRange: TextRange(start: 0, end: 1),
              selection: TextSelection.collapsed(offset: 0),
              composing: TextRange.empty,
            ),
          ]);

          expect(deletes, isEmpty);
        },
      );

      test('expires suppression after a no-op editing update', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        handler.consumeCommittedCompositionEdit();
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ',
            selection: TextSelection.collapsed(offset: 1),
          ),
        );

        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaDeletion(
            oldText: 'x',
            deletedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        expect(deletes, [1]);
      });

      test('keeps pending edit after an empty composing update', () {
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' \u4f60',
            selection: TextSelection.collapsed(offset: 2),
          ),
        );
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ',
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        );

        final consumed = handler.consumeCommittedCompositionEdit();

        expect(consumed, isTrue);
      });

      test('returns false after a canceled composition', () {
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaInsertion(
            oldText: '',
            textInserted: 'n',
            insertionOffset: 0,
            selection: TextSelection.collapsed(offset: 1),
            composing: TextRange(start: 0, end: 1),
          ),
        ]);
        handler.updateEditingValueWithDeltas([
          const TextEditingDeltaReplacement(
            oldText: 'n',
            replacementText: '',
            replacedRange: TextRange(start: 0, end: 1),
            selection: TextSelection.collapsed(offset: 0),
            composing: TextRange.empty,
          ),
        ]);

        final consumed = handler.consumeCommittedCompositionEdit();

        expect(consumed, isFalse);
      });
    });

    group('show', () {
      test('reuses an active connection', () {
        final calls = recordTextInputCalls();

        handler.show();
        handler.show();

        expect(textInputSetClientCalls(calls), hasLength(1));
        expect(
          calls.where((call) => call.method == 'TextInput.show'),
          hasLength(2),
        );
      });
    });

    group('ensureAttached', () {
      test('throws when no Flutter view is set', () {
        final client = TextInputSession();
        addTearDown(client.detach);

        expect(
          client.ensureAttached,
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'Text input requires an owning Flutter view before attachment.',
            ),
          ),
        );
      });

      test(
        'reuses the connection and preserves keyboard appearance on reopen',
        () {
          final calls = recordTextInputCalls();
          handler.keyboardAppearance = Brightness.light;
          handler.ensureAttached();
          handler.ensureAttached();
          expect(
            calls.map((call) => call.method),
            isNot(contains('TextInput.updateConfig')),
          );
          expect(textInputSetClientCalls(calls), hasLength(1));
          handler.detach();
          calls.clear();
          handler.ensureAttached();
          expect(
            textInputConfig(calls)['keyboardAppearance'],
            Brightness.light.toString(),
          );
        },
      );

      test('reopens an orphaned connection and clears its preedit', () {
        final calls = recordTextInputCalls();
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;
        handler.ensureAttached();
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        final other = TextInputSession()..viewId = 0;
        addTearDown(other.detach);
        other.ensureAttached();
        calls.clear();
        preedit.clear();

        handler.ensureAttached();

        expect(textInputSetClientCalls(calls), hasLength(1));
        expect(preedit, ['']);
      });

      test('uses terminal text input traits', () {
        final calls = recordTextInputCalls();

        handler.keyboardAppearance = Brightness.light;
        handler.ensureAttached();

        final config = textInputConfig(calls);
        expect(config['autocorrect'], isFalse);
        expect(config['enableSuggestions'], isFalse);
        expect(
          config['smartDashesType'],
          SmartDashesType.disabled.index.toString(),
        );
        expect(
          config['smartQuotesType'],
          SmartQuotesType.disabled.index.toString(),
        );
        expect(config['enableInteractiveSelection'], isFalse);
        expect(
          config['textCapitalization'],
          TextCapitalization.none.toString(),
        );
        expect(config['enableIMEPersonalizedLearning'], isFalse);
        expect(config['enableInlinePrediction'], isFalse);
        expect(config['enableDeltaModel'], !kIsWeb);
        expect(
          (config['inputType']! as Map<String, Object?>)['name'],
          'TextInputType.multiline',
        );
        expect(config['inputAction'], TextInputAction.newline.toString());
        expect(config['keyboardAppearance'], Brightness.light.toString());
        expect(config['autofill'], isNull);
      });
    });

    group('viewId', () {
      test('keeps the active connection when the view is unchanged', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        calls.clear();

        handler.viewId = 0;

        expect(calls, isEmpty);
      });

      test('replaces the active connection when the view changes', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        calls.clear();

        handler.viewId = 1;

        expect(calls.map((call) => call.method), [
          'TextInput.clearClient',
          'TextInput.setClient',
          if (kIsWeb) 'TextInput.show',
          'TextInput.setEditingState',
        ]);
        expect(textInputConfig(calls)['viewId'], 1);
      });
    });

    group('keyboardAppearance', () {
      test('updates the active config', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        calls.clear();

        handler.keyboardAppearance = Brightness.light;

        final config = textInputCall(calls, 'TextInput.updateConfig');
        expect(config['keyboardAppearance'], Brightness.light.toString());
      });
    });

    group('updateGeometry', () {
      test('reports active connection geometry', () {
        final calls = recordTextInputCalls();
        handler.ensureAttached();
        calls.clear();

        handler.updateGeometry(
          editableSize: const Size(80, 40),
          transform: Matrix4.identity()..translateByDouble(12.0, 24.0, 0, 1),
          caretRect: const Rect.fromLTWH(16, 18, 8, 18),
          composingRect: const Rect.fromLTWH(16, 18, 24, 18),
        );

        final editable = textInputCall(
          calls,
          'TextInput.setEditableSizeAndTransform',
        );
        expect(editable['width'], 80.0);
        expect(editable['height'], 40.0);
        expect(editable['transform'], hasLength(16));
        expect(textInputCall(calls, 'TextInput.setCaretRect'), {
          'x': 16.0,
          'y': 18.0,
          'width': 8.0,
          'height': 18.0,
        });
        expect(textInputCall(calls, 'TextInput.setMarkedTextRect'), {
          'x': 16.0,
          'y': 18.0,
          'width': 24.0,
          'height': 18.0,
        });
      });

      test('ignores detached connection geometry', () {
        final calls = recordTextInputCalls();

        handler.updateGeometry(
          editableSize: const Size(80, 40),
          transform: Matrix4.identity(),
          caretRect: const Rect.fromLTWH(16, 18, 8, 18),
          composingRect: const Rect.fromLTWH(16, 18, 24, 18),
        );

        expect(calls, isEmpty);
      });
    });

    group('detach', () {
      test('clears preedit text', () {
        final preedit = <String>[];
        handler.onPreeditChanged = preedit.add;
        handler.updateEditingValue(
          const TextEditingValue(
            text: ' ni',
            selection: TextSelection.collapsed(offset: 3),
            composing: TextRange(start: 1, end: 3),
          ),
        );
        preedit.clear();

        handler.detach();

        expect(preedit, ['']);
      });

      test('clears the active connection', () {
        handler.ensureAttached();

        handler.detach();

        expect(handler.isAttached, isFalse);
      });
    });
  });
}
