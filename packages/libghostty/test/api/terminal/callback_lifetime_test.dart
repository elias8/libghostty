import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  group('Terminal', () {
    setUp(() => testEnvironment);

    test('retains self-capturing callbacks until replacement or clear', () {
      final terminal = Terminal(cols: 8, rows: 2);
      addTearDown(terminal.dispose);
      final titles = <String>[];

      terminal.onTitleChanged = () => titles.add(terminal.title);
      terminal.write(Uint8List.fromList('\x1b]2;first\x07'.codeUnits));
      terminal.onTitleChanged = () => titles.add('next ${terminal.title}');
      terminal.write(Uint8List.fromList('\x1b]2;second\x07'.codeUnits));
      terminal.onTitleChanged = null;
      terminal.write(Uint8List.fromList('\x1b]2;third\x07'.codeUnits));

      expect(titles, ['first', 'next second']);
      expect(terminal.title, 'third');
    });

    test('retains getter and value callbacks across repeated replies', () {
      final terminal = Terminal(cols: 8, rows: 2);
      addTearDown(terminal.dispose);
      final replies = <int>[];
      terminal.onWritePty = replies.addAll;

      terminal.onEnquiry = () => Uint8List.fromList([terminal.geometry.cols]);
      terminal.write(Uint8List.fromList([5, 5]));

      expect(replies, [8, 8]);

      terminal.onEnquiry = () => Uint8List.fromList([42]);
      terminal.write(Uint8List.fromList([5]));
      terminal.onEnquiry = null;
      terminal.write(Uint8List.fromList([5]));

      expect(replies, [8, 8, 42]);
    });

    test('preserves nested terminal callbacks and exception propagation', () {
      final outer = Terminal(cols: 8, rows: 2);
      final inner = Terminal(cols: 8, rows: 2);
      addTearDown(outer.dispose);
      addTearDown(inner.dispose);
      final events = <String>[];
      final failure = StateError('callback failure');
      inner.onBell = () {
        events.add('inner ${inner.geometry.cols}');
        throw failure;
      };
      outer.onBell = () {
        events.add('outer ${outer.geometry.cols}');
        inner.write(Uint8List.fromList([7]));
      };

      expect(
        () => outer.write(Uint8List.fromList([7])),
        throwsA(same(failure)),
      );
      expect(events, ['outer 8', 'inner 8']);

      inner.onBell = null;
      outer.write(Uint8List.fromList([7]));

      expect(events, ['outer 8', 'inner 8', 'outer 8']);
    });

    test('disposal rejects callback replacement and remains idempotent', () {
      final terminal = Terminal(cols: 8, rows: 2);
      terminal.onBell = () => terminal.title;
      terminal.dispose();

      expect(terminal.dispose, returnsNormally);
      expect(() => terminal.onBell = () {}, throwsStateError);
      expect(() => terminal.onBell = null, throwsStateError);
    });

    group('onWritePty', () {
      late Terminal terminal;
      late List<int> output;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
        output = [];
        terminal.onWritePty = output.addAll;
      });

      tearDown(() => terminal.dispose());

      test('uses a replacement enquiry handler in the same write', () {
        terminal.onEnquiry = () {
          terminal.onEnquiry = () {
            terminal.onEnquiry = null;
            return Uint8List.fromList([2, 3]);
          };
          return Uint8List.fromList([1]);
        };

        terminal.write(Uint8List.fromList([5, 5, 5]));

        expect(output, [1, 2, 3]);
      });

      test('reply registered during a write survives self clear', () {
        terminal.onBell = () {
          terminal.onEnquiry = () {
            terminal.onEnquiry = null;
            return Uint8List.fromList([0x61]);
          };
        };

        terminal.write(Uint8List.fromList([7, 5]));

        expect(output, [0x61]);

        terminal.write(Uint8List.fromList([5]));

        expect(output, [0x61]);
      });

      test('empty enquiry emits no PTY bytes', () {
        terminal.onEnquiry = () => Uint8List(0);

        terminal.write(Uint8List.fromList([5]));

        expect(output, isEmpty);
        terminal.onEnquiry = () => Uint8List.fromList([0x61]);

        terminal.write(Uint8List.fromList([5]));

        expect(output, [0x61]);
      });

      test('empty version reply uses the default version', () {
        final query = Uint8List.fromList('\x1b[>q'.codeUnits);

        terminal.write(query);
        final defaultReply = List<int>.of(output);
        expect(defaultReply, isNotEmpty);

        output.clear();
        terminal.onXtversion = () => '';

        terminal.write(query);

        expect(output, defaultReply);
      });

      for (final version in [false, true]) {
        final callback = version ? 'version' : 'enquiry';
        for (final replace in [false, true]) {
          final action = replace ? 'replaces' : 'clears';
          test('keeps reply when $callback callback $action itself', () {
            String reply() {
              if (version) {
                terminal.onXtversion = null;
                if (replace) terminal.onXtversion = () => 'second';
              } else {
                terminal.onEnquiry = null;
                if (replace) {
                  terminal.onEnquiry = () =>
                      Uint8List.fromList('second'.codeUnits);
                }
              }
              return 'first';
            }

            if (version) {
              terminal.onXtversion = reply;
            } else {
              terminal.onEnquiry = () => Uint8List.fromList(reply().codeUnits);
            }

            final query = Uint8List.fromList(
              version ? '\x1b[>q'.codeUnits : [5],
            );

            terminal.write(query);

            expect(
              output,
              (version ? '\x1bP>|first\x1b\\' : 'first').codeUnits,
            );
            if (replace) {
              output.clear();
              terminal.write(query);
              expect(
                output,
                (version ? '\x1bP>|second\x1b\\' : 'second').codeUnits,
              );
            }
          });
        }

        test('keeps a thrown error when $callback callback clears itself', () {
          final query = Uint8List.fromList(version ? '\x1b[>q'.codeUnits : [5]);

          terminal.write(query);
          final defaultReply = List<int>.of(output);

          output.clear();
          final error = StateError('reply failed');

          Never reply() {
            if (version) {
              terminal.onXtversion = null;
            } else {
              terminal.onEnquiry = null;
            }
            throw error;
          }

          if (version) {
            terminal.onXtversion = reply;
          } else {
            terminal.onEnquiry = reply;
          }
          expect(() => terminal.write(query), throwsA(same(error)));

          expect(output, defaultReply);

          output.clear();

          terminal.write(query);

          expect(output, defaultReply);
        });
      }
    });
  });
}
