import 'dart:convert';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('Terminal', () {
    late Terminal terminal;

    setUp(() {
      terminal = Terminal(cols: 80, rows: 24);
    });

    tearDown(() {
      terminal.dispose();
    });

    group('argument bounds and viewport limits', () {
      test('rejects dimensions and limits that would wrap', () {
        expect(() => Terminal(cols: 65537, rows: 1), throwsRangeError);
        expect(() => terminal.resize(cols: 65537, rows: 1), throwsRangeError);
        expect(
          () => terminal.resize(cols: 2, rows: 1, cellWidthPx: 1 << 31),
          throwsRangeError,
        );
        expect(terminal.geometry.cols, 80);
        for (final limit in [-1, if (isBrowser) 0x100000000]) {
          expect(() => terminal.scrollbackMaxLines = limit, throwsRangeError);
          expect(() => terminal.scrollbackMaxBytes = limit, throwsRangeError);
          expect(
            () => terminal.clipboardWriteMaxBytes = limit,
            throwsRangeError,
          );
          expect(() => terminal.continuationMaxBytes = limit, throwsRangeError);
          expect(
            () => terminal.unknownSequenceMaxBytes = limit,
            throwsRangeError,
          );
          expect(() => terminal.setApcBufferLimit(limit), throwsRangeError);
          expect(
            () => terminal.setKittyApcBufferLimit(limit),
            throwsRangeError,
          );
        }
      });

      test('scrollback reserves the platform sentinel for null', () {
        if (isBrowser) {
          expect(
            () => terminal.scrollbackMaxBytes = 0xffffffff,
            throwsRangeError,
          );
        }
        terminal.scrollbackMaxBytes = null;
        expect(terminal.scrollbackMaxBytes, isNull);
      });

      test('large viewport moves saturate at either end of the history', () {
        final initial = terminal.scrollbar;
        expect((initial.total, initial.offset, initial.visible), (24, 0, 24));
        terminal.write(utf8.encode('line\r\n' * 100));
        const bottom = Scrollbar(total: 101, offset: 77, visible: 24);
        const top = Scrollbar(total: 101, offset: 0, visible: 24);
        expect(terminal.scrollbar, bottom);

        terminal.scrollViewport(-0x100000000);
        expect(terminal.scrollbar, top);
        terminal.scrollToRow(0x100000000);
        expect(terminal.scrollbar, bottom);
        terminal.scrollToTop();
        expect(terminal.scrollbar, top);
        terminal.scrollViewport(0x100000000);
        expect(terminal.scrollbar, bottom);
      });
    });

    group('reentrant input and callback safety', () {
      test('short writes isolate nested input and recover after errors', () {
        final other = Terminal(cols: 80, rows: 2);
        addTearDown(other.dispose);
        final bytes = Uint8List.fromList([0, 65, 7, 66, 0]);
        final single = Uint8List.sublistView(bytes, 1, 2);
        final failure = StateError('bell');
        terminal.onBell = () {
          // A shared scratch buffer would overwrite the unread B.
          other.write(utf8.encode('xyz'));
          bytes[3] = 90;
          throw failure;
        };
        expect(
          () => terminal.write(Uint8List.sublistView(bytes, 1, 4)),
          throwsA(same(failure)),
        );
        terminal.write(single);
        expect(_readCellAt(terminal, 0, 1).content, 'B');
        expect(_readCellAt(terminal, 0, 2).content, 'A');
        expect(_readCellAt(other, 0, 2).content, 'z');
      });

      test('a successful nested resize leaves the outer error alone', () {
        final failure = StateError('bell failed');
        var resized = false;
        terminal.onBell = () => throw failure;
        terminal.onTitleChanged = () {
          terminal.resize(cols: 40, rows: 2);
          resized = true;
        };
        expect(
          () => terminal.write(utf8.encode('\x07\x1b]2;nested\x07')),
          throwsA(same(failure)),
        );
        expect(resized, isTrue);
        terminal.write(utf8.encode('ok'));
      });

      test(
        'disposal and recursive writes fail without poisoning later writes',
        () {
          final bell = Uint8List.fromList([7]);
          for (final action in <void Function()>[
            terminal.dispose,
            () => terminal.write(utf8.encode('bad')),
            () => terminal.writeUntilGround(utf8.encode('bad')),
          ]) {
            terminal.onBell = action;
            expect(() => terminal.write(bell), throwsStateError);
            terminal.onBell = null;
            terminal.write(utf8.encode('a'));
          }
          expect(terminal.cursorPosition.col, 3);
        },
      );

      test('paste and continuation callbacks keep the handle live', () {
        terminal.onWritePty = (_) => terminal.dispose();
        expect(
          () => terminal.paste(PasteRequest.text('hello')),
          throwsStateError,
        );
        terminal.continuationMaxBytes = 100;
        terminal.write(utf8.encode('\x1b['));
        expect(
          () => terminal.writeContinuation((_) {
            terminal.dispose();
            return true;
          }),
          throwsStateError,
        );
        expect(
          () => terminal.writeContinuation((_) {
            terminal.reset();
            return true;
          }),
          throwsStateError,
        );
        expect(terminal.continuation, [27, 91]);
      });

      test('a VT callback cannot export partially processed input', () {
        terminal.continuationMaxBytes = 100;
        var called = false;
        terminal.onBell = () {
          called = true;
          expect(() => terminal.continuation, throwsStateError);
          expect(
            () => terminal.writeContinuation((_) => true),
            throwsStateError,
          );
          expect(terminal.encodeSnapshot, throwsStateError);
          expect(terminal.compress, throwsStateError);
        };

        terminal.write(utf8.encode('\x07\x1b['));

        expect(called, isTrue);
        expect(terminal.continuation, [27, 91]);
      });

      test(
        'a continuation writer cannot access the grid through other handles',
        () {
          terminal.continuationMaxBytes = 100;
          terminal.write(utf8.encode('text\x1b['));
          final formatter = Formatter(terminal: terminal, format: .plain);
          addTearDown(formatter.dispose);
          final tracked = TrackedGridRef.at(
            terminal,
            const Position(row: 0, col: 0),
          );
          addTearDown(tracked.dispose);
          final search = Search(terminal)..setNeedle('text');
          addTearDown(search.dispose);

          final bytes = <int>[];
          terminal.writeContinuation((chunk) {
            bytes.addAll(chunk);
            expect(formatter.format, throwsStateError);
            expect(tracked.snapshot, throwsStateError);
            expect(search.run, throwsStateError);
            expect(search.dispose, throwsStateError);
            return true;
          });

          expect(bytes, [27, 91]);
          expect(formatter.format(), startsWith('text'));
          expect(tracked.snapshot()?.content, 't');
          search.run();
          expect(search.totalMatches, 1);
        },
      );
    });

    group('borrowed handle lifetime', () {
      test('grid borrows expire between callbacks in a single write', () {
        GridRef? cell;
        var delivered = 0;
        terminal.onBell = () {
          delivered++;
          if (cell == null) {
            cell = GridRef.at(terminal, const Position(row: 0, col: 0));
            expect(cell!.content, 'a');
          } else {
            expect(() => cell!.content, throwsStateError);
          }
        };
        terminal.write(utf8.encode('a\x07more\x07'));
        expect(delivered, 2);
        expect(() => cell!.content, throwsStateError);
      });

      test('setting terminal options expires borrowed grid and image data', () {
        terminal.write(utf8.encode('text'));
        for (final change in <void Function()>[
          () => terminal.title = 'new title',
          () => terminal.background = const RgbColor(1, 2, 3),
          () => terminal.onBell = () {},
          () => terminal.onRenderHold = (_) {},
          () => terminal.continuationMaxBytes = 128,
          () => terminal.setKittyFileMedium(enabled: false),
        ]) {
          final selection = terminal.selectAll()!;
          final graphics = KittyGraphics.of(terminal)!;
          change();
          expect(() => selection.start.content, throwsStateError);
          expect(() => terminal.selection = selection, throwsStateError);
          expect(() => graphics.generation, throwsStateError);
          expect(terminal.selectAll()?.format(), 'text');
        }
      });

      test('scrolling expires old references before notifying listeners', () {
        terminal.write(utf8.encode('line\r\n' * 32));
        const origin = Position(row: 0, col: 0);
        final old = GridRef.at(terminal, origin);
        late GridRef current;
        terminal.addListener(() {
          expect(() => old.content, throwsStateError);
          current = GridRef.at(terminal, origin, pointTag: .viewport);
        });

        terminal.scrollToTop();

        expect(current.content, 'l');
        expect(() => terminal.selectWord(old), throwsStateError);
      });

      test('stale grid, selection and gesture handles fail before reuse', () {
        terminal.write(utf8.encode('text'));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 0));
        final selection = Selection.fromRefs(start: ref, end: ref);
        final gesture = SelectionGesture(terminal);
        final press = SelectionGestureEvent.press()..setRef(ref);
        addTearDown(gesture.dispose);
        addTearDown(press.dispose);
        final hash = ref.hashCode;
        terminal.resize(cols: 40, rows: 2);
        expect(ref.hashCode, hash);
        expect(() => ref.content, throwsStateError);
        expect(() => ref.positionIn(.active), throwsStateError);
        expect(() => terminal.selectWord(ref), throwsStateError);
        expect(selection.format, throwsStateError);
        expect(() => terminal.selection = selection, throwsStateError);
        expect(() => gesture.apply(press), throwsStateError);
        for (final position in [
          const Position(row: 0, col: 65536),
          const Position(row: 0x100000000, col: 0),
        ]) {
          expect(
            () => GridRef.at(terminal, position),
            throwsA(isA<InvalidValueException>()),
          );
          expect(
            () => TrackedGridRef.at(terminal, position),
            throwsA(isA<InvalidValueException>()),
          );
        }
      });
    });

    group('dispose', () {
      test('is idempotent for the terminal', () {
        terminal.dispose();

        expect(terminal.dispose, returnsNormally);
      });

      test('rejects all operations after terminal disposal', () {
        terminal.dispose();

        expect(() => terminal.scrollViewport(0), throwsStateError);
        expect(() => terminal.title, throwsStateError);
        expect(() => terminal.scrollToPrompt(0), throwsStateError);
        expect(() => terminal.scrollToPrompt(1), throwsStateError);
        expect(
          () => terminal.write(Uint8List.fromList([0x61])),
          throwsStateError,
        );
      });

      test('succeeds after a callback error', () {
        final error = StateError('bell failed');
        terminal.onBell = () => throw error;
        expect(
          () => terminal.write(Uint8List.fromList([0x07])),
          throwsA(same(error)),
        );

        expect(terminal.dispose, returnsNormally);
      });
    });

    group('mouseShiftCapture', () {
      test('reports the XTSHIFTESCAPE overrides until a full reset', () {
        void write(String value) =>
            terminal.write(Uint8List.fromList(value.codeUnits));

        expect(terminal.mouseShiftCapture, isNull);
        write('\x1b[>1s');
        expect(terminal.mouseShiftCapture, isTrue);
        write('\x1b[>9s');
        expect(terminal.mouseShiftCapture, isTrue);
        write('\x1b[?1049h\x1b[!p\x1b[?1049l');
        expect(terminal.mouseShiftCapture, isTrue);
        write('\x1b[>0s');
        expect(terminal.mouseShiftCapture, isFalse);
        write('\x1b[>1s\x1b[>s');
        expect(terminal.mouseShiftCapture, isFalse);
        write('\x1bc');
        expect(terminal.mouseShiftCapture, isNull);
        terminal.dispose();
        expect(() => terminal.mouseShiftCapture, throwsStateError);
      });
    });

    group('cursor state', () {
      test(
        'reads active coordinates, pending wrap, and visibility directly',
        () {
          expect(terminal.cursorPosition, const Position(row: 0, col: 0));
          expect(terminal.cursorPendingWrap, isFalse);
          expect(terminal.cursorVisible, isTrue);

          terminal.write(Uint8List.fromList('\x1b[3;5H'.codeUnits));
          expect(terminal.cursorPosition, const Position(row: 2, col: 4));

          terminal.write(Uint8List.fromList('\x1b[1;80HX\x1b[?25l'.codeUnits));
          expect(terminal.cursorPosition, const Position(row: 0, col: 79));
          expect(terminal.cursorPendingWrap, isTrue);
          expect(terminal.cursorVisible, isFalse);

          terminal.write(Uint8List.fromList('Y\x1b[?25h'.codeUnits));
          expect(terminal.cursorPosition, const Position(row: 1, col: 1));
          expect(terminal.cursorPendingWrap, isFalse);
          expect(terminal.cursorVisible, isTrue);

          terminal.dispose();
          expect(() => terminal.cursorPosition, throwsStateError);
          expect(() => terminal.cursorPendingWrap, throwsStateError);
          expect(() => terminal.cursorVisible, throwsStateError);
        },
      );
    });

    group('geometry', () {
      test('returns cell and pixel dimensions', () {
        terminal.resize(cols: 40, rows: 10, cellWidthPx: 8, cellHeightPx: 16);

        final result = terminal.geometry;

        expect(
          result,
          const TerminalGeometry(
            cols: 40,
            rows: 10,
            widthPx: 320,
            heightPx: 160,
          ),
        );
      });
    });

    group('VT parser state', () {
      test('tracks OSC 133 prompt boundaries and alternate screen', () {
        terminal.write(
          Uint8List.fromList([0x1b, 0x5d, 0x31, 0x33, 0x33, 0x3b, 0x41, 0x07]),
        );

        expect(terminal.isCursorAtPrompt, isTrue);

        terminal.write(
          Uint8List.fromList([0x1b, 0x5b, 0x3f, 0x31, 0x30, 0x34, 0x39, 0x68]),
        );

        expect(terminal.isCursorAtPrompt, isFalse);
      });

      test('reports ground and consumes through ground', () {
        expect(terminal.isVtGround, isTrue);

        terminal.write(Uint8List.fromList([0x1b, 0x5b]));

        expect(terminal.isVtGround, isFalse);
        expect(
          terminal.writeUntilGround(Uint8List.fromList('31mA'.codeUnits)),
          3,
        );

        terminal.write(Uint8List.fromList([0x41]));

        expect(terminal.isVtGround, isTrue);
      });

      test('returns null when all input is consumed before ground', () {
        terminal.write(Uint8List.fromList([0x1b, 0x5b]));

        expect(
          terminal.writeUntilGround(Uint8List.fromList('31'.codeUnits)),
          isNull,
        );
      });

      test('reaches ground after completing partial UTF-8', () {
        terminal.write(Uint8List.fromList([0xc2]));

        expect(terminal.isVtGround, isFalse);
        expect(terminal.writeUntilGround(Uint8List.fromList([0xa2, 0x41])), 1);
      });

      test('runs callbacks while completing input through ground', () {
        final error = StateError('status reply failed');
        terminal.onWritePty = (_) => throw error;
        terminal.write(Uint8List.fromList([0x1b, 0x5b]));

        expect(
          () => terminal.writeUntilGround(Uint8List.fromList('5n'.codeUnits)),
          throwsA(same(error)),
        );
        expect(terminal.isVtGround, isTrue);

        final output = <int>[];
        terminal.onWritePty = output.addAll;
        terminal.write(Uint8List.fromList([0x1b, 0x5b]));
        expect(
          terminal.writeUntilGround(Uint8List.fromList('5n'.codeUnits)),
          2,
        );
        expect(utf8.decode(output), '\x1b[0n');
      });

      test('returns zero when already in ground', () {
        expect(terminal.writeUntilGround(Uint8List.fromList([0x41])), 0);
        expect(terminal.isVtGround, isTrue);
      });
    });

    group('scrollToPrompt', () {
      test('scrolls by signed OSC 133 prompt groups', () {
        terminal.resize(cols: 80, rows: 2);
        terminal.write(
          Uint8List.fromList(
            utf8.encode(
              '\x1b]133;P;k=i\x07p1\r\n'
              '\x1b]133;B\x07cmd1\r\n'
              '\x1b]133;C\x07out1\r\n'
              '\x1b]133;P;k=i\x07p2\r\n'
              '\x1b]133;B\x07cmd2\r\n'
              '\x1b]133;C\x07out2\r\n'
              '\x1b]133;P;k=i\x07p3\r\n'
              '\x1b]133;B\x07cmd3\r\n'
              '\x1b]133;C\x07out3\r\n'
              '\x1b]133;P;k=i\x07p4',
            ),
          ),
        );

        expect(terminal.scrollToPrompt(-1), isTrue);
        expect(terminal.scrollbar.offset, 6);
        expect(terminal.scrollToPrompt(-1), isTrue);
        expect(terminal.scrollbar.offset, 3);
        expect(terminal.scrollToPrompt(1), isTrue);
        expect(terminal.scrollbar.offset, 6);
        expect(terminal.scrollToPrompt(0), isFalse);
        expect(terminal.scrollbar.offset, 6);

        expect(terminal.scrollToPrompt(100), isTrue);
        expect(terminal.scrollbar.offset, 8);
        expect(terminal.scrollToPrompt(1), isFalse);
        expect(terminal.scrollbar.offset, 8);
      });

      test('scrolls to the active area past a final prompt continuation', () {
        terminal.resize(cols: 80, rows: 3);
        terminal.write(
          Uint8List.fromList(
            utf8.encode(
              '\x1b]133;P;k=i\x07prompt\r\n'
              '\x1b]133;P;k=c\x07continued\r\n'
              'continued\r\ncontinued\r\ncontinued\r\ncontinued\r\ncontinued',
            ),
          ),
        );
        terminal.scrollToRow(1);

        expect(terminal.scrollbar.offset, 1);
        expect(terminal.scrollToPrompt(1), isTrue);
        expect(terminal.scrollbar.offset, 4);
        expect(terminal.isViewportActive, isTrue);
      });

      test('returns false without retained prompt markers', () {
        terminal.resize(cols: 80, rows: 2);
        terminal.write(utf8.encode('one\r\ntwo\r\nthree\r\nfour'));
        terminal.scrollToRow(0);

        expect(terminal.scrollToPrompt(1), isFalse);
        expect(terminal.scrollbar.offset, 0);
      });

      test('saturates oversized counts without wrapping direction', () {
        terminal.resize(cols: 80, rows: 2);
        terminal.write(
          Uint8List.fromList(
            utf8.encode(
              '\x1b]133;P;k=i\x07p1\r\n'
              '\x1b]133;B\x07cmd1\r\n'
              '\x1b]133;C\x07out1\r\n'
              '\x1b]133;P;k=i\x07p2\r\n'
              '\x1b]133;B\x07cmd2\r\n'
              '\x1b]133;C\x07out2\r\n'
              '\x1b]133;P;k=i\x07p3\r\n'
              '\x1b]133;B\x07cmd3\r\n'
              '\x1b]133;C\x07out3\r\n'
              '\x1b]133;P;k=i\x07p4',
            ),
          ),
        );

        terminal.scrollToTop();
        expect(terminal.scrollToPrompt(0x80000000), isTrue);
        expect(terminal.scrollbar.offset, 8);

        terminal.scrollToTop();
        expect(terminal.scrollToPrompt(0x100000000), isTrue);
        expect(terminal.scrollbar.offset, 8);

        terminal.scrollToBottom();
        expect(terminal.scrollToPrompt(-0x80000000), isTrue);
        expect(terminal.scrollbar.offset, 0);

        terminal.scrollToBottom();
        expect(terminal.scrollToPrompt(-0x100000000), isTrue);
        expect(terminal.scrollbar.offset, 0);
      });
    });

    group('onUnknownSequence', () {
      test('copies binary APC content and reports truncation', () {
        TerminalUnknownSequence? sequence;
        terminal.unknownSequenceMaxBytes = 2;
        terminal.onUnknownSequence = (value) => sequence = value;

        terminal.write(
          Uint8List.fromList([0x1b, 0x5f, 0x00, 0x01, 0x02, 0x1b, 0x5c]),
        );

        expect(sequence?.tag, TerminalUnknownSequenceTag.apc);
        expect(sequence?.content, Uint8List.fromList([0x00, 0x01]));
        expect(sequence?.truncated, isTrue);
      });

      test('copies unknown OSC content and its terminator', () {
        TerminalUnknownSequence? sequence;
        terminal.unknownSequenceMaxBytes = 32;
        terminal.onUnknownSequence = (value) => sequence = value;

        terminal.write(Uint8List.fromList('\x1b]7400;x\x1b\\'.codeUnits));

        expect(sequence?.tag, TerminalUnknownSequenceTag.osc);
        expect(sequence?.content, Uint8List.fromList('7400;x'.codeUnits));
        expect(sequence?.terminator, OscTerminator.st);
      });

      test('clears the callback and capture limit', () {
        var count = 0;
        terminal.unknownSequenceMaxBytes = 32;
        terminal.onUnknownSequence = (_) => count++;
        terminal.onUnknownSequence = null;
        terminal.unknownSequenceMaxBytes = null;

        terminal.write(Uint8List.fromList([0x1b, 0x5f, 0x61, 0x1b, 0x5c]));

        expect(count, 0);
      });
    });

    group('setKittyTempFileDirectory', () {
      test('sets and disables the temporary directory', () {
        terminal.setKittyTempFileDirectory('');
        expect(terminal.kittyTempFileDirectory, isEmpty);
        terminal.setKittyTempFileDirectory('/tmp/kitty');
        expect(terminal.kittyTempFileDirectory, '/tmp/kitty');
        terminal.setKittyTempFileDirectory(null);
        expect(terminal.kittyTempFileDirectory, isEmpty);
      });

      test('throws for a directory above the native capacity', () {
        final directory = List.filled(128 * 1024, 'a').join();

        expect(
          () => terminal.setKittyTempFileDirectory(directory),
          throwsA(isA<OutOfMemoryException>()),
        );
      });
    });

    group('terminfoName', () {
      test('answers and clears XTGETTCAP TN queries', () {
        final output = <Uint8List>[];
        terminal.terminfoName = 'xterm-256color';
        terminal.onWritePty = output.add;

        terminal.write(
          Uint8List.fromList([
            0x1b,
            0x50,
            0x2b,
            0x71,
            0x35,
            0x34,
            0x34,
            0x45,
            0x1b,
            0x5c,
          ]),
        );

        expect(
          String.fromCharCodes(output.single),
          contains('787465726D2D323536636F6C6F72'),
        );
        output.clear();
        terminal.terminfoName = null;

        terminal.write(
          Uint8List.fromList([
            0x1b,
            0x50,
            0x2b,
            0x71,
            0x35,
            0x34,
            0x34,
            0x45,
            0x1b,
            0x5c,
          ]),
        );

        expect(output, isEmpty);
      });

      test('maps the 128 UTF-8 byte limit to InvalidValueException', () {
        terminal.terminfoName = 'xterm-256color';

        expect(
          () => terminal.terminfoName = 'a' * 129,
          throwsA(isA<InvalidValueException>()),
        );
      });
    });

    group('scrollbackMaxLines', () {
      test('gets the value set through the setter', () {
        terminal.scrollbackMaxLines = 100;

        expect(terminal.scrollbackMaxLines, 100);
      });

      test('returns null when cleared', () {
        terminal.scrollbackMaxLines = null;

        expect(terminal.scrollbackMaxLines, isNull);
      });
    });

    group('scrollbackMaxBytes', () {
      test('gets the value set through the setter', () {
        terminal.scrollbackMaxBytes = 1024;

        expect(terminal.scrollbackMaxBytes, 1024);
      });

      test('switches between the default, zero, and unlimited', () {
        final defaultLimit = terminal.scrollbackMaxBytes;
        expect(defaultLimit, 10000);

        terminal.scrollbackMaxBytes = 0;
        expect(terminal.scrollbackMaxBytes, 0);
        terminal.scrollbackMaxBytes = null;
        expect(terminal.scrollbackMaxBytes, isNull);
        terminal.scrollbackMaxBytes = defaultLimit;
        expect(terminal.scrollbackMaxBytes, defaultLimit);
        terminal.scrollbackMaxBytes = null;
        expect(terminal.scrollbackMaxBytes, isNull);
      });

      test('unlimited retains history beyond the default byte limit', () {
        final limited = Terminal(cols: 80, rows: 24);
        addTearDown(limited.dispose);
        terminal.scrollbackMaxBytes = null;
        final data = Uint8List.fromList(
          utf8.encode('scrollback line\r\n' * 5000),
        );

        limited.write(data);
        terminal.write(data);

        expect(terminal.scrollbackRows, 5000 - 23);
        expect(limited.scrollbackRows, lessThan(terminal.scrollbackRows));
      });
    });

    group('continuationMaxBytes', () {
      test('gets the value set through the setter', () {
        terminal.continuationMaxBytes = 128;

        expect(terminal.continuationMaxBytes, 128);
      });

      test('rejects negative values', () {
        expect(() => terminal.continuationMaxBytes = -1, throwsRangeError);
      });
    });

    group('continuation', () {
      test('returns unfinished input after tracking is enabled', () {
        terminal.continuationMaxBytes = 128;

        terminal.write(Uint8List.fromList([0x1b, 0x5d]));

        expect(terminal.continuation, [0x1b, 0x5d]);
      });

      test('throws when tracking is disabled', () {
        expect(
          () => terminal.continuation,
          throwsA(isA<InvalidValueException>()),
        );
      });

      test('writes unfinished input to the callback', () {
        terminal.continuationMaxBytes = 128;
        terminal.write(Uint8List.fromList([0x1b, 0x5d]));
        final chunks = <int>[];

        terminal.writeContinuation((chunk) {
          chunks.addAll(chunk);
          return true;
        });

        expect(chunks, [0x1b, 0x5d]);
      });

      for (final fails in [false, true]) {
        test(
          'isolates nested continuation failure when writer fails $fails',
          () {
            final inner = Terminal(cols: 10, rows: 3);
            addTearDown(inner.dispose);
            inner.continuationMaxBytes = 128;
            inner.write(Uint8List.fromList([0x1b, 0x5d]));
            final outerError = StateError('outer bell failed');
            final innerError = StateError('inner writer failed');
            final chunks = <int>[];
            Object? nestedError;
            terminal.onBell = () => throw outerError;
            terminal.onTitleChanged = () {
              try {
                inner.writeContinuation((chunk) {
                  chunks.addAll(chunk);
                  if (fails) throw innerError;
                  return true;
                });
              } on Object catch (error) {
                nestedError = error;
              }
            };

            expect(
              () => terminal.write(
                Uint8List.fromList('\x07\x1b]2;title\x07'.codeUnits),
              ),
              throwsA(same(outerError)),
            );
            expect(chunks, [0x1b, 0x5d]);
            expect(nestedError, fails ? same(innerError) : isNull);
          },
        );
      }

      test('maps a rejected chunk to an IO exception', () {
        terminal.continuationMaxBytes = 128;
        terminal.write(Uint8List.fromList([0x1b, 0x5d]));

        expect(
          () => terminal.writeContinuation((_) => false),
          throwsA(isA<IoException>()),
        );
      });

      test('rethrows callback errors after the operation', () {
        terminal.continuationMaxBytes = 128;
        terminal.write(Uint8List.fromList([0x1b, 0x5d]));
        final error = StateError('continuation writer failed');

        expect(
          () => terminal.writeContinuation((_) => throw error),
          throwsA(same(error)),
        );
      });
    });

    group('onDesktopNotification', () {
      test('receives OSC 9 notifications', () {
        DesktopNotification? notification;
        terminal.onDesktopNotification = (value) => notification = value;

        terminal.write(
          Uint8List.fromList('\x1b]9;Build finished\x07'.codeUnits),
        );

        expect(
          notification,
          const DesktopNotification(title: '', body: 'Build finished'),
        );
      });
    });

    group('onProgressReport', () {
      test('receives determinate OSC 9;4 reports', () {
        TerminalProgress? report;
        terminal.onProgressReport = (value) => report = value;

        terminal.write(Uint8List.fromList('\x1b]9;4;1;42\x07'.codeUnits));

        expect(report, const TerminalProgress(state: .set, progress: 42));
      });

      test('maps omitted progress to null', () {
        TerminalProgress? report;
        terminal.onProgressReport = (value) => report = value;

        terminal.write(Uint8List.fromList('\x1b]9;4;3\x07'.codeUnits));

        expect(report, const TerminalProgress(state: .indeterminate));
      });
    });

    group('onProgramStatus', () {
      test('copies validated OSC 7501 report fields', () {
        final reports = <TerminalProgramStatus>[];
        terminal.onProgramStatus = reports.add;

        terminal.write(
          Uint8List.fromList(
            '\x1b]7501;state=blocked:kind=permission:progress=40:id=a/b'
                    ':app=terraform:title=UGxhbg==:msg=QXBwbHk/\x07'
                .codeUnits,
          ),
        );

        expect(
          reports.first,
          const TerminalProgramStatus(
            state: ProgramStatusState.blocked,
            kind: ProgramStatusKind.permission,
            progress: 40,
            id: 'a/b',
            app: 'terraform',
            title: 'Plan',
            message: 'Apply?',
          ),
        );

        terminal.write(
          Uint8List.fromList('\x1b]7501;state=done\x07'.codeUnits),
        );

        expect(reports.first.message, 'Apply?');
        expect(reports.last.state, ProgramStatusState.done);
      });
    });

    group('onSemanticPrompt', () {
      test('copies OSC 133 command lifecycle fields', () {
        final events = <TerminalSemanticPrompt>[];
        terminal.onSemanticPrompt = events.add;

        terminal.write(
          Uint8List.fromList('\x1b]133;D;-1;err=boom\x07'.codeUnits),
        );

        expect(
          events.first,
          const TerminalSemanticPrompt(
            kind: SemanticPromptKind.commandEnd,
            promptKind: SemanticPromptPromptKind.primary,
            exitCode: -1,
            command: '',
            error: 'boom',
          ),
        );

        terminal.write(Uint8List.fromList('\x1b]133;A\x07'.codeUnits));
        expect(events.first.error, 'boom');
        expect(events.last.kind, SemanticPromptKind.promptStart);
      });
    });

    group('onRenderHold', () {
      test('direct mode changes emit no render hold callbacks', () {
        final events = <bool>[];
        terminal.onRenderHold = events.add;
        terminal.modeSet(const .syncOutput(), value: true);
        terminal.modeSet(const .syncOutput(), value: false);
        expect(events, isEmpty);
      });

      test('rethrows release callback failures during explicit reset', () {
        final error = StateError('hold release failed');
        final events = <bool>[];
        terminal.onRenderHold = (held) {
          events.add(held);
          if (!held) throw error;
        };
        terminal.write(Uint8List.fromList('\x1b[?2026h'.codeUnits));

        expect(terminal.reset, throwsA(same(error)));
        expect(events, [true, false]);

        terminal.onRenderHold = events.add;
        terminal.write(Uint8List.fromList('\x1b[?2026h\x1b[?2026l'.codeUnits));
        expect(events, [true, false, true, false]);
      });

      test('uses the current callback at each boundary in one write', () {
        final events = <String>[];
        terminal.onRenderHold = (held) {
          events.add('first $held');
          terminal.onRenderHold = (held) {
            events.add('second $held');
            terminal.onRenderHold = null;
          };
        };
        terminal.write(utf8.encode('\x1b[?2026h\x1b[?2026l' * 2));

        expect(events, ['first true', 'second false']);
      });
    });

    group('onReset', () {
      test('reports full resets sent through RIS', () {
        var count = 0;
        terminal.onReset = () => count++;

        terminal.write(Uint8List.fromList('\x1bc'.codeUnits));

        expect(count, 1);
      });
    });

    group('onResizeWindow', () {
      test('reports unsigned grid requests without resizing the terminal', () {
        final original = terminal.geometry;
        final requests = <TerminalResizeWindowGrid>[];
        terminal.onResizeWindow = requests.add;

        terminal.write(
          utf8.encode('\x1b[8;30;100t\x1b[8;0;65535t\x1b[8;40000t'),
        );

        expect(requests, [
          (rows: 30, cols: 100),
          (rows: 0, cols: 65535),
          (rows: 40000, cols: 0),
        ]);
        expect(terminal.geometry, original);
      });

      test(
        'propagates errors and allows replacing and clearing the handler',
        () {
          final failure = StateError('resize');
          final request = utf8.encode('\x1b[8;30;100t');
          terminal.onResizeWindow = (_) => throw failure;
          expect(() => terminal.write(request), throwsA(same(failure)));

          var calls = 0;
          terminal.onResizeWindow = (_) => calls++;
          terminal.write(request);
          terminal.onResizeWindow = null;
          terminal.write(request);
          expect(calls, 1);
        },
      );
    });

    group('xtChecksumReport / xtChecksumExtension', () {
      test('enables reports and restores the default calculation', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        terminal.write(Uint8List.fromList('hello'.codeUnits));
        terminal.xtChecksumReport = true;
        terminal.xtChecksumExtension = 1;

        terminal.write(Uint8List.fromList('\x1b[1;1;1;1;1;5*y'.codeUnits));
        expect(output, Uint8List.fromList('\x1bP1!~0214\x1b\\'.codeUnits));

        output.clear();
        terminal.write(Uint8List.fromList('\x1b[0#y\x1bc'.codeUnits));
        terminal.write(Uint8List.fromList('hello'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[1;1;1;1;1;5*y'.codeUnits));
        expect(output, Uint8List.fromList('\x1bP1!~0214\x1b\\'.codeUnits));

        terminal.xtChecksumExtension = null;
        output.clear();
        terminal.write(Uint8List.fromList('\x1b[1;1;1;1;1;5*y'.codeUnits));
        expect(output, Uint8List.fromList('\x1bP1!~FDEC\x1b\\'.codeUnits));

        terminal.xtChecksumReport = false;
        output.clear();
        terminal.write(Uint8List.fromList('\x1b[1;1;1;1;1;5*y'.codeUnits));
        expect(output, isEmpty);
      });

      test('rejects checksum extension flags outside five bits', () {
        expect(() => terminal.xtChecksumExtension = 32, throwsRangeError);
      });
    });

    test('resize pull scrollback controls whether growth restores history', () {
      terminal.resize(cols: 5, rows: 3);
      terminal.resizePullScrollback = false;
      terminal.write(Uint8List.fromList('1\n2\n3\n4\n5'.codeUnits));
      terminal.resize(cols: 5, rows: 5);
      expect(terminal.scrollbackRows, greaterThan(0));

      terminal.resizePullScrollback = null;

      final defaultTerminal = Terminal(cols: 5, rows: 3);
      addTearDown(defaultTerminal.dispose);
      defaultTerminal.write(Uint8List.fromList('1\n2\n3\n4\n5'.codeUnits));
      defaultTerminal.resize(cols: 5, rows: 5);
      expect(defaultTerminal.scrollbackRows, 0);
    });

    test('mouseShape reports the active pointer shape', () {
      expect(terminal.mouseShape, MouseShape.text);

      terminal.write(Uint8List.fromList('\x1b]22;pointer\x07'.codeUnits));
      expect(terminal.mouseShape, MouseShape.pointer);

      terminal.write(Uint8List.fromList('\x1b]22;\x07'.codeUnits));
      expect(terminal.mouseShape, MouseShape.text);
    });

    test('memoryUsage reports coherent screen totals', () {
      final usage = terminal.memoryUsage;

      expect(usage.primaryPages, greaterThan(0));
      expect(
        usage.primaryVirtualBytes,
        greaterThanOrEqualTo(usage.primaryResidentBytes),
      );
      expect(
        usage.alternateVirtualBytes,
        greaterThanOrEqualTo(usage.alternateResidentBytes),
      );
    });

    group('write', () {
      Object captureError(void Function() operation) {
        try {
          operation();
        } on Object catch (error) {
          return error;
        }
        fail('Expected operation to throw');
      }

      test('notifies listeners before rethrowing callback errors', () {
        final error = StateError('bell failed');
        var notifications = 0;
        terminal.onBell = () => throw error;
        terminal.addListener(() => notifications++);

        expect(
          () => terminal.write(Uint8List.fromList([0x07])),
          throwsA(same(error)),
        );

        expect(notifications, 1);
      });

      test('allows a write from a resize callback', () {
        var callbackCalled = false;
        terminal.onWritePty = (_) {
          callbackCalled = true;
          terminal.write(Uint8List.fromList([0x61]));
        };
        terminal.modeSet(const TerminalMode.inBandResize(), value: true);

        terminal.resize(cols: 100, rows: 40);

        expect(callbackCalled, isTrue);
      });

      void checkCallbackError(
        String callback,
        String sequence,
        void Function(StateError error) install,
      ) {
        test('rethrows $callback callback errors', () {
          final error = StateError('$callback failed');
          install(error);

          expect(
            () => terminal.write(utf8.encode(sequence)),
            throwsA(same(error)),
          );
        });
      }

      checkCallbackError('PTY output', '\x1b[5n', (error) {
        terminal.onWritePty = (_) => throw error;
      });
      checkCallbackError('title change', '\x1b]0;Title\x07', (error) {
        terminal.onTitleChanged = () => throw error;
      });
      checkCallbackError('working directory', '\x1b]7;file:///tmp\x07', (
        error,
      ) {
        terminal.onPwdChanged = () => throw error;
      });
      checkCallbackError('enquiry', '\x05', (error) {
        terminal.onEnquiry = () => throw error;
      });
      checkCallbackError('version query', '\x1b[>q', (error) {
        terminal.onXtversion = () => throw error;
      });
      checkCallbackError('color scheme', '\x1b[?996n', (error) {
        terminal.onColorScheme = () => throw error;
      });
      checkCallbackError('size query', '\x1b[18t', (error) {
        terminal.onSize = () => throw error;
      });
      checkCallbackError('device attributes', '\x1b[c', (error) {
        terminal.onDeviceAttributes = () => throw error;
      });

      test('preserves an outer callback failure across a successful reset', () {
        final inner = Terminal(cols: 80, rows: 24);
        addTearDown(inner.dispose);
        final outerError = StateError('outer bell failed');
        var resetCalled = false;
        terminal.onBell = () => throw outerError;
        terminal.onTitleChanged = () {
          inner.reset();
          resetCalled = true;
        };

        expect(
          () => terminal.write(
            Uint8List.fromList('\x07\x1b]0;nested\x1b\\'.codeUnits),
          ),
          throwsA(same(outerError)),
        );
        expect(resetCalled, isTrue);
      });

      test('isolates a reset callback failure from the outer failure', () {
        final inner = Terminal(cols: 80, rows: 24);
        addTearDown(inner.dispose);
        inner.write(Uint8List.fromList('\x1b[?2026h'.codeUnits));
        final outerError = StateError('outer bell failed');
        final innerError = StateError('inner hold release failed');
        Object? nestedError;
        inner.onRenderHold = (_) => throw innerError;
        terminal.onBell = () => throw outerError;
        terminal.onTitleChanged = () {
          nestedError = captureError(inner.reset);
        };

        expect(
          () => terminal.write(
            Uint8List.fromList('\x07\x1b]0;nested\x1b\\'.codeUnits),
          ),
          throwsA(same(outerError)),
        );
        expect(nestedError, same(innerError));
        inner.onRenderHold = null;
        expect(inner.reset, returnsNormally);
      });

      test('rethrows failures for each operation across terminals', () {
        final inner = Terminal(cols: 80, rows: 24);
        addTearDown(inner.dispose);
        final outerError = StateError('outer failure');
        final innerError = StateError('inner failure');
        Object? nestedError;
        terminal.onBell = () => throw outerError;
        terminal.onTitleChanged = () {
          nestedError = captureError(() => inner.resize(cols: 100, rows: 40));
        };
        inner.onWritePty = (_) => throw innerError;
        inner.modeSet(const TerminalMode.inBandResize(), value: true);

        final outerThrown = captureError(
          () => terminal.write(
            Uint8List.fromList('\x07\x1b]0;nested\x1b\\'.codeUnits),
          ),
        );

        expect(
          (outer: outerThrown, inner: nestedError),
          (outer: outerError, inner: innerError),
        );
      });

      test('rethrows failures for each operation on the same terminal', () {
        final outerError = StateError('outer failure');
        final innerError = StateError('inner failure');
        Object? nestedError;
        terminal.onBell = () => throw outerError;
        terminal.onTitleChanged = () {
          nestedError = captureError(
            () => terminal.resize(cols: 100, rows: 40),
          );
        };
        terminal.onWritePty = (_) => throw innerError;
        terminal.modeSet(const TerminalMode.inBandResize(), value: true);

        final outerThrown = captureError(
          () => terminal.write(
            Uint8List.fromList('\x07\x1b]0;nested\x1b\\'.codeUnits),
          ),
        );

        expect(
          (outer: outerThrown, inner: nestedError),
          (outer: outerError, inner: innerError),
        );
      });

      test('runs the replacement handler and rethrows the first error', () {
        final first = StateError('first failure');
        var replacementCalls = 0;
        terminal.onBell = () {
          terminal.onBell = () {
            replacementCalls++;
            throw StateError('second failure');
          };
          throw first;
        };

        expect(
          () => terminal.write(Uint8List.fromList([0x07, 0x07])),
          throwsA(same(first)),
        );
        expect(replacementCalls, 1);
      });

      test('finishes terminal mutation before rethrowing', () {
        final error = StateError('bell failed');
        terminal.onBell = () => throw error;

        expect(
          () => terminal.write(Uint8List.fromList('A\x07B'.codeUnits)),
          throwsA(same(error)),
        );

        expect(_readRowText(terminal, 0), startsWith('AB'));
      });

      test('keeps the terminal usable after a callback error', () {
        final error = StateError('bell failed');
        terminal.onBell = () => throw error;
        expect(
          () => terminal.write(Uint8List.fromList([0x07])),
          throwsA(same(error)),
        );

        terminal.onBell = null;
        terminal.write(Uint8List.fromList('ready'.codeUnits));

        expect(_readRowText(terminal, 0), startsWith('ready'));
      });

      test('updates screen cells', () {
        terminal.write(Uint8List.fromList('Hello'.codeUnits));
        final h = _readCellAt(terminal, 0, 0);
        expect(h.content, 'H');
        final o = _readCellAt(terminal, 0, 4);
        expect(o.content, 'o');
      });

      test('applies SGR style to text', () {
        terminal.write(Uint8List.fromList('\x1b[1;31mBold Red'.codeUnits));
        final cell = _readCellAt(terminal, 0, 0);
        expect(cell.content, 'B');
        expect(cell.style.bold, isTrue);
        expect(cell.style.foreground, const PaletteColor(1));
      });

      test('decodes multi-byte UTF-8', () {
        terminal.write(Uint8List.fromList([0xC3, 0xA9]));
        final cell = _readCellAt(terminal, 0, 0);
        expect(cell.content, '\u00E9');
      });

      test('decodes split UTF-8 across writes', () {
        terminal.write(Uint8List.fromList([0xC3]));
        terminal.write(Uint8List.fromList([0xA9]));
        final cell = _readCellAt(terminal, 0, 0);
        expect(cell.content, '\u00E9');
      });

      test('updates row text content', () {
        terminal.write(Uint8List.fromList('Hello World'.codeUnits));
        final text = _readRowText(terminal, 0);
        expect(text, startsWith('Hello World'));
      });

      test('handles CRLF line breaks', () {
        terminal.write(Uint8List.fromList('Line1\r\nLine2'.codeUnits));
        final cell00 = _readCellAt(terminal, 0, 0);
        expect(cell00.content, 'L');
        final cell10 = _readCellAt(terminal, 1, 0);
        expect(cell10.content, 'L');
        final row0 = _readRowText(terminal, 0);
        expect(row0, startsWith('Line1'));
        final row1 = _readRowText(terminal, 1);
        expect(row1, startsWith('Line2'));
      });

      test('sets wide character width on leading and trailing cells', () {
        terminal.write(
          Uint8List.fromList([0xE6, 0x97, 0xA5, ...('A'.codeUnits)]),
        );
        final cell0 = _readCellAt(terminal, 0, 0);
        expect(cell0.wide, CellWide.wide);
        final cell1 = _readCellAt(terminal, 0, 1);
        expect(cell1.wide, CellWide.spacerTail);
        final cell2 = _readCellAt(terminal, 0, 2);
        expect(cell2.wide, CellWide.narrow);
      });

      test('wraps long lines across rows', () {
        final t = Terminal(cols: 5, rows: 3);
        final rs = RenderState();
        addTearDown(rs.dispose);
        addTearDown(t.dispose);
        t.write(Uint8List.fromList('ABCDEFGH'.codeUnits));

        rs.update(t);
        final cellE = _readCellAt(t, 0, 4);
        expect(cellE.content, 'E');
        expect(_isRowWrapped(t, 0), isTrue);
        final cellF = _readCellAt(t, 1, 0);
        expect(cellF.content, 'F');
        final cellH = _readCellAt(t, 1, 2);
        expect(cellH.content, 'H');
        expect(_isRowWrapped(t, 1), isFalse);
      });

      test('renders colored ls-like output', () {
        terminal.write(
          Uint8List.fromList('\x1b[1;34mdir/\x1b[0m  file.txt'.codeUnits),
        );

        final dirCell = _readCellAt(terminal, 0, 0);
        expect(dirCell.content, 'd');
        expect(dirCell.style.bold, isTrue);
        expect(dirCell.style.foreground, const PaletteColor(4));

        final fileCell = _readCellAt(terminal, 0, 6);
        expect(fileCell.content, 'f');
        expect(fileCell.style.bold, isFalse);
        expect(fileCell.style.foreground, isA<DefaultColor>());
      });

      test('CUP overwrites mid-line content', () {
        terminal.write(Uint8List.fromList('ABCDE'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[1;3H'.codeUnits));
        terminal.write(Uint8List.fromList('X'.codeUnits));
        final cellX = _readCellAt(terminal, 0, 2);
        expect(cellX.content, 'X');
        final cellA = _readCellAt(terminal, 0, 0);
        expect(cellA.content, 'A');
        final cellB = _readCellAt(terminal, 0, 1);
        expect(cellB.content, 'B');
      });

      test('erase display clears below cursor', () {
        terminal.write(Uint8List.fromList('Line1\r\nLine2\r\nLine3'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[2;1H'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[0J'.codeUnits));
        final cell00 = _readCellAt(terminal, 0, 0);
        expect(cell00.content, 'L');
        final cell10 = _readCellAt(terminal, 1, 0);
        expect(cell10.isEmpty, isTrue);
        final cell20 = _readCellAt(terminal, 2, 0);
        expect(cell20.isEmpty, isTrue);
      });

      test('scroll region preserves content outside region', () {
        terminal.write(
          Uint8List.fromList(
            'Row0\r\nRow1\r\nRow2\r\nRow3\r\nRow4\r\n'.codeUnits,
          ),
        );
        terminal.write(Uint8List.fromList('\x1b[2;4r'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[2;1H'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[S'.codeUnits));
        expect(
          [for (var row = 0; row < 5; row++) _readRowText(terminal, row)],
          ['Row0', 'Row2', 'Row3', '', 'Row4'],
        );
      });

      test('renders 256-color and RGB foreground colors', () {
        terminal.write(
          Uint8List.fromList(
            '\x1b[38;5;196mRed\x1b[38;2;0;255;0mGreen'.codeUnits,
          ),
        );
        final redCell = _readCellAt(terminal, 0, 0);
        expect(redCell.style.foreground, const PaletteColor(196));

        final greenCell = _readCellAt(terminal, 0, 3);
        expect(greenCell.style.foreground, const RgbColor(0, 255, 0));
      });

      test('combines multiple style attributes', () {
        terminal.write(Uint8List.fromList('\x1b[1;3;4;31;42mStyled'.codeUnits));
        final cell = _readCellAt(terminal, 0, 0);
        expect(cell.style.bold, isTrue);
        expect(cell.style.italic, isTrue);
        expect(cell.style.underline, SgrUnderline.single);
        expect(cell.style.foreground, const PaletteColor(1));
        expect(cell.style.background, const PaletteColor(2));
      });

      test('applies OSC 8 hyperlink to linked cells', () {
        terminal.write(
          Uint8List.fromList(
            '\x1b]8;;https://example.com\x1b\\Click\x1b]8;;\x1b\\'.codeUnits,
          ),
        );

        final linked = _readCellAt(terminal, 0, 0);
        expect(linked.content, 'C');
        expect(linked.hasHyperlink, isTrue);

        final lastLinked = _readCellAt(terminal, 0, 4);
        expect(lastLinked.content, 'k');
        expect(lastLinked.hasHyperlink, isTrue);

        final after = _readCellAt(terminal, 0, 5);
        expect(after.hasHyperlink, isFalse);
      });
    });

    group('colors', () {
      test(
        'OSC overrides change the current color, not the configured default',
        () {
          const red = RgbColor(255, 0, 0);
          const green = RgbColor(0, 255, 0);
          const blue = RgbColor(0, 0, 255);
          terminal
            ..foreground = red
            ..background = green
            ..cursorColor = blue;
          expect(
            (terminal.foreground, terminal.background, terminal.cursorColor),
            (red, green, blue),
          );

          terminal.write(utf8.encode('\x1b]10;#123456\x07'));
          expect(terminal.foreground, const RgbColor(0x12, 0x34, 0x56));
          expect(terminal.foregroundDefault, red);
          expect(terminal.backgroundDefault, green);
          expect(terminal.cursorColorDefault, blue);
          terminal.write(utf8.encode('\x1b]110\x07'));
          expect(terminal.foreground, red);

          terminal
            ..foreground = null
            ..background = null
            ..cursorColor = null;
          expect(
            (terminal.foreground, terminal.background, terminal.cursorColor),
            (null, null, null),
          );
        },
      );

      test('replaces all palette entries and restores the defaults', () {
        final original = terminal.palette;
        expect(original, hasLength(256));
        final palette = List.generate(256, (i) => RgbColor(i, 255 - i, i ~/ 2));

        terminal.palette = palette;
        expect(terminal.palette, palette);

        terminal.palette = null;
        expect(terminal.palette, original);
      });
    });

    group('modes', () {
      test('tracks default-off DEC private modes', () {
        expect(terminal.modeGet(const .cursorKeys()), isFalse);

        terminal.write(Uint8List.fromList('\x1b[?2004h'.codeUnits));
        expect(terminal.modeGet(const .bracketedPaste()), isTrue);

        terminal.write(Uint8List.fromList('\x1b[?2004l'.codeUnits));
        expect(terminal.modeGet(const .bracketedPaste()), isFalse);

        terminal.write(Uint8List.fromList('\x1b[?1h'.codeUnits));
        expect(terminal.modeGet(const .cursorKeys()), isTrue);

        terminal.write(Uint8List.fromList('\x1b[?1l'.codeUnits));
        expect(terminal.modeGet(const .cursorKeys()), isFalse);
      });

      test('tracks default-on DEC private modes', () {
        expect(terminal.modeGet(const .autoWrap()), isTrue);
        expect(terminal.modeGet(const .alternateScroll()), isTrue);

        terminal.write(Uint8List.fromList('\x1b[?7l'.codeUnits));
        expect(terminal.modeGet(const .autoWrap()), isFalse);

        terminal.write(Uint8List.fromList('\x1b[?7h'.codeUnits));
        expect(terminal.modeGet(const .autoWrap()), isTrue);

        terminal.write(Uint8List.fromList('\x1b[?1007l'.codeUnits));
        expect(terminal.modeGet(const .alternateScroll()), isFalse);

        terminal.write(Uint8List.fromList('\x1b[?1007h'.codeUnits));
        expect(terminal.modeGet(const .alternateScroll()), isTrue);
      });

      test('tracks ANSI modes', () {
        expect(terminal.modeGet(const .insert()), isFalse);

        terminal.write(Uint8List.fromList('\x1b[4h'.codeUnits));
        expect(terminal.modeGet(const .insert()), isTrue);

        terminal.write(Uint8List.fromList('\x1b[4l'.codeUnits));
        expect(terminal.modeGet(const .insert()), isFalse);
      });

      test('restores a configured default after reset', () {
        terminal.modeSetDefault(const .bracketedPaste(), value: true);
        terminal.modeSet(const .bracketedPaste(), value: false);

        terminal.reset();

        expect(terminal.modeGet(const .bracketedPaste()), isTrue);
      });

      test(
        'publishes changed current defaults without notifying on no-ops',
        () async {
          var notifications = 0;
          terminal.addListener(() => notifications++);
          final initial = terminal.modeGet(const .cursorKeys());
          terminal.modeSetDefault(const .cursorKeys(), value: initial);
          await Future<void>.value();
          expect(notifications, 0);

          terminal.modeSetDefault(const .cursorKeys(), value: !initial);
          terminal.modeSetDefault(const .bracketedPaste(), value: true);
          expect(terminal.modeGet(const .cursorKeys()), !initial);
          await Future<void>.value();
          expect(notifications, 1);
        },
      );

      group('mouseTracking', () {
        test('default is none', () {
          expect(terminal.mouseTracking, MouseTrackingMode.none);
        });

        test('tracks DECSET tracking modes', () {
          terminal.write(Uint8List.fromList('\x1b[?9h'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.x10);

          terminal.write(Uint8List.fromList('\x1b[?1000h'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.normal);

          terminal.write(Uint8List.fromList('\x1b[?1002h'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.button);

          terminal.write(Uint8List.fromList('\x1b[?1003h'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.any);
        });

        test('DECRST disables mouse tracking', () {
          terminal.write(Uint8List.fromList('\x1b[?1000h'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.normal);

          terminal.write(Uint8List.fromList('\x1b[?1000l'.codeUnits));
          expect(terminal.mouseTracking, MouseTrackingMode.none);
        });
      });
    });

    group('activeScreen', () {
      test('switches between primary and alternate screens', () {
        terminal.write(Uint8List.fromList('Primary'.codeUnits));
        terminal.write(Uint8List.fromList('\x1b[?1049h'.codeUnits));

        expect(terminal.activeScreen, TerminalScreen.alternate);
        final cell = _readCellAt(terminal, 0, 0);
        expect(cell.isEmpty, isTrue);

        terminal.write(Uint8List.fromList('\x1b[?1049l'.codeUnits));

        expect(terminal.activeScreen, TerminalScreen.primary);
        final pCell = _readCellAt(terminal, 0, 0);
        expect(pCell.content, 'P');
      });
    });

    group('isViewportActive', () {
      test('is true for the active area', () {
        expect(terminal.isViewportActive, isTrue);
      });

      test('is false after scrolling into history', () {
        final t = Terminal(cols: 5, rows: 2);
        addTearDown(t.dispose);
        t.write(Uint8List.fromList('one\r\ntwo\r\nthree'.codeUnits));

        t.scrollViewport(-1);

        expect(t.isViewportActive, isFalse);
      });
    });

    group('hasVtProcessingError', () {
      test('is false for a fresh terminal', () {
        expect(terminal.hasVtProcessingError, isFalse);
      });
    });

    group('addListener', () {
      test('notifies on write', () {
        var count = 0;
        terminal.addListener(() => count++);
        terminal.write(Uint8List.fromList('A'.codeUnits));
        expect(count, greaterThan(0));
      });

      test('notifies on resize', () {
        var count = 0;
        terminal.addListener(() => count++);
        terminal.resize(cols: 120, rows: 40);
        expect(count, 1);
      });
    });

    group('onPwdChanged', () {
      test('fires for OSC 7 pwd change', () {
        var count = 0;
        terminal.onPwdChanged = () => count++;

        terminal.write(Uint8List.fromList('\x1b]7;file:///tmp\x07'.codeUnits));

        expect(count, 1);
      });
    });

    group('compress', () {
      test('incremental storage maintenance preserves terminal state', () {
        terminal.scrollbackMaxBytes = null;
        final initialActivity = terminal.compressionActivity;
        final history = List.filled(4000, 'compressible history\r\n').join();
        terminal.write(Uint8List.fromList(history.codeUnits));
        expect(terminal.compressionActivity, isNot(initialActivity));
        terminal.scrollToRow(3);
        terminal.selection = Selection.fromRefs(
          start: GridRef.at(
            terminal,
            const Position(row: 0, col: 0),
            pointTag: .viewport,
          ),
          end: GridRef.at(
            terminal,
            const Position(row: 0, col: 11),
            pointTag: .viewport,
          ),
        );
        final formatter = Formatter(terminal: terminal, format: .plain);
        addTearDown(formatter.dispose);
        final text = formatter.format();
        final viewport = terminal.scrollbar;
        final selection = terminal.formatSelection();
        final activity = terminal.compressionActivity;
        final before = terminal.memoryUsage;
        expect(before.primaryPages, greaterThan(1));
        expect(selection, 'compressible');
        var notifications = 0;
        terminal.addListener(() => notifications++);

        var result = terminal.compress();
        for (
          var step = 0;
          result == .pending && step < before.primaryPages * 2;
          step++
        ) {
          result = terminal.compress();
        }

        if (before.compressionSupported) {
          expect(result, TerminalCompressionResult.complete);
          final after = terminal.memoryUsage;
          expect(
            after.primaryCompressedPages,
            greaterThan(before.primaryCompressedPages),
          );
        } else {
          expect(result, TerminalCompressionResult.unsupported);
        }
        expect(terminal.scrollbar, viewport);
        expect(terminal.formatSelection(), selection);
        expect(formatter.format(), text);
        expect(terminal.compressionActivity, activity);
        expect(notifications, 0);
      });

      test('reports the compression result for the target', () {
        final result = terminal.compress(mode: .full);

        expect(
          result,
          isBrowser
              ? TerminalCompressionResult.unsupported
              : TerminalCompressionResult.complete,
        );
      }, testOn: 'windows || linux || mac-os || android || ios');
    });

    group('onClipboardWrite', () {
      test('delivers decoded clipboard requests', () {
        ClipboardWrite? received;
        terminal.onClipboardWrite = (write) {
          received = write;
          return .success;
        };

        terminal.write(
          Uint8List.fromList('\x1b]52;c;aGVsbG8Ad29ybGQ=\x07'.codeUnits),
        );

        expect(
          received,
          isA<ClipboardWrite>()
              .having(
                (write) => write.location,
                'location',
                ClipboardLocation.standard,
              )
              .having(
                (write) => write.contents.single.mime,
                'MIME type',
                'text/plain',
              )
              .having((write) => write.contents.single.data, 'data', [
                104,
                101,
                108,
                108,
                111,
                0,
                119,
                111,
                114,
                108,
                100,
              ]),
        );
      });

      test('delivers clear requests without content', () {
        ClipboardWrite? received;
        terminal.onClipboardWrite = (write) {
          received = write;
          return .success;
        };

        terminal.write(Uint8List.fromList('\x1b]52;s;\x07'.codeUnits));

        expect(received?.contents, isEmpty);
      });

      test('delivers clipboard read requests and replies with content', () {
        ClipboardReadRequest? received;
        final output = <Uint8List>[];
        terminal.onWritePty = output.add;
        terminal.onClipboardRead = (read) {
          received = read;
          return ClipboardReadReply(
            result: .success,
            contents: [
              ClipboardContent(
                mime: 'text/plain',
                data: Uint8List.fromList('hello'.codeUnits),
              ),
            ],
          );
        };

        terminal.write(Uint8List.fromList('\x1b]52;c;?\x07'.codeUnits));

        expect(received?.location, ClipboardLocation.standard);
        expect(received?.mimes, ['text/plain']);
        expect(received?.list, isFalse);
        expect(output, hasLength(1));
        expect(utf8.decode(output.single), '\x1b]52;c;aGVsbG8=\x07');
      });

      test('uses the replacement callback', () {
        var first = 0;
        var second = 0;
        terminal.onClipboardWrite = (_) {
          first++;
          return .success;
        };
        terminal.onClipboardWrite = (_) {
          second++;
          return .success;
        };

        terminal.write(Uint8List.fromList('\x1b]52;c;aGVsbG8=\x07'.codeUnits));

        expect((first: first, second: second), (first: 0, second: 1));
      });

      test('stops delivery after callback removal', () {
        var count = 0;
        terminal.onClipboardWrite = (_) {
          count++;
          return .success;
        };
        terminal.onClipboardWrite = null;

        terminal.write(Uint8List.fromList('\x1b]52;c;aGVsbG8=\x07'.codeUnits));

        expect(count, 0);
      });

      test('rethrows callback exceptions', () {
        final error = StateError('clipboard failed');
        terminal.onClipboardWrite = (_) => throw error;

        expect(
          () => terminal.write(
            Uint8List.fromList('\x1b]52;c;aGVsbG8=\x07'.codeUnits),
          ),
          throwsA(same(error)),
        );
      });
    });

    group('clipboardWriteMaxBytes', () {
      test('gets, sets, and restores the clipboard limit', () {
        final defaultLimit = terminal.clipboardWriteMaxBytes;
        expect(defaultLimit, greaterThan(0));

        terminal.clipboardWriteMaxBytes = 1024;
        expect(terminal.clipboardWriteMaxBytes, 1024);

        terminal.clipboardWriteMaxBytes = null;
        expect(terminal.clipboardWriteMaxBytes, defaultLimit);
      });
    });

    group('paste', () {
      setUp(() {
        if (!isBrowser) return;
        LibGhostty.setRandomSecure((bytes) {
          for (var i = 0; i < bytes.length; i++) {
            bytes[i] = i;
          }
          return true;
        });
        addTearDown(LibGhostty.clearRandomSecure);
      });

      test('requires an output callback before reading representations', () {
        terminal.onWritePty = null;
        expect(
          () => terminal.paste(
            PasteRequest.mime(
              source: .clipboard,
              mimes: const ['text/plain'],
              read: (_, _) =>
                  fail('Unexpected read without an output callback'),
            ),
          ),
          throwsA(isA<InvalidValueException>()),
        );
      });

      for (final mime in [
        'text/plain',
        'text/plain;charset=utf-8',
        'UTF8_STRING',
        'TEXT',
        'STRING',
      ]) {
        test('reads the first exact text representation for $mime', () {
          final output = <int>[];
          final reads = <String>[];
          terminal.onWritePty = output.addAll;
          expect(
            terminal.paste(
              PasteRequest.mime(
                source: .text,
                mimes: ['image/png', 'Text/plain', mime, 'text/plain'],
                read: (selected, sink) {
                  reads.add(selected);
                  expect(
                    sink.write(Uint8List.fromList('chosen'.codeUnits)),
                    isTrue,
                  );
                  return true;
                },
              ),
            ),
            isTrue,
          );
          expect(reads, [mime]);
          expect(utf8.decode(output), 'chosen');
        });
      }

      test('does not read image-only fallback', () {
        terminal.onWritePty = (_) => fail('Unexpected output');
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .clipboard,
              mimes: const ['image/png', 'Text/plain'],
              read: (_, _) => fail('Unexpected read'),
            ),
          ),
          isFalse,
        );
      });

      test('does not fall through an empty selected representation', () {
        final reads = <String>[];
        terminal.onWritePty = (_) => fail('Unexpected output');
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .clipboard,
              mimes: const ['TEXT', 'text/plain'],
              read: (mime, sink) {
                reads.add(mime);
                expect(sink.write(Uint8List(0)), isTrue);
                return true;
              },
            ),
          ),
          isFalse,
        );
        expect(reads, ['TEXT']);
      });

      test('copies MIME names and owns immutable direct text bytes', () {
        final mimes = ['text/plain'];
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        final request = PasteRequest.mime(
          source: .text,
          mimes: mimes,
          read: (mime, sink) {
            expect(mime, 'text/plain');
            return sink.write(Uint8List.fromList([65]));
          },
        );
        mimes[0] = 'image/png';
        expect(terminal.paste(request), isTrue);
        expect(output, [65]);
        final text = PasteRequest.text('é') as TextPaste;
        expect(text.data, utf8.encode('é'));
        expect(() => text.data[0] = 0, throwsUnsupportedError);
      });

      test('reads multiple chunks and expires the borrowed sink', () {
        late PasteSink borrowed;
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .text,
              mimes: const ['text/plain'],
              read: (_, sink) {
                borrowed = sink;
                expect(sink.write(Uint8List.fromList([0xc3])), isTrue);
                expect(sink.write(Uint8List.fromList([0xa9])), isTrue);
                return true;
              },
            ),
          ),
          isTrue,
        );
        expect(utf8.decode(output), 'é');
        expect(() => borrowed.write(Uint8List(0)), throwsStateError);
        expect(
          () => borrowed.write(Uint8List.fromList([65])),
          throwsStateError,
        );
      });

      test('reader failure discards chunks and clears errors before retry', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        expect(
          () => terminal.paste(
            PasteRequest.mime(
              source: .text,
              mimes: const ['text/plain'],
              read: (_, sink) {
                sink.write(Uint8List.fromList([65]));
                return false;
              },
            ),
          ),
          throwsA(isA<IoException>()),
        );
        expect(output, isEmpty);
        final error = StateError('reader failed');
        late PasteSink borrowed;
        expect(
          () => terminal.paste(
            PasteRequest.mime(
              source: .text,
              mimes: const ['text/plain'],
              read: (_, sink) {
                borrowed = sink;
                sink.write(Uint8List.fromList([66]));
                throw error;
              },
            ),
          ),
          throwsA(same(error)),
        );
        expect(output, isEmpty);
        expect(() => borrowed.write(Uint8List(0)), throwsStateError);
        expect(terminal.paste(PasteRequest.text('later')), isTrue);
        expect(utf8.decode(output), 'later');
      });

      for (final sameTerminal in [true, false]) {
        test(
          'nested readers isolate failures with same terminal $sameTerminal',
          () {
            final inner = sameTerminal ? terminal : Terminal(cols: 10, rows: 2);
            if (!sameTerminal) addTearDown(inner.dispose);
            final outerOutput = <int>[];
            final innerOutput = sameTerminal ? outerOutput : <int>[];
            terminal.onWritePty = outerOutput.addAll;
            inner.onWritePty = innerOutput.addAll;
            final error = StateError('inner failure');
            expect(
              terminal.paste(
                PasteRequest.mime(
                  source: .text,
                  mimes: const ['text/plain'],
                  read: (_, sink) {
                    expect(
                      () => inner.paste(
                        PasteRequest.mime(
                          source: .text,
                          mimes: const ['text/plain'],
                          read: (_, _) => throw error,
                        ),
                      ),
                      throwsA(same(error)),
                    );
                    expect(inner.paste(PasteRequest.text('inner')), isTrue);
                    return sink.write(Uint8List.fromList('outer'.codeUnits));
                  },
                ),
              ),
              isTrue,
            );
            expect(
              utf8.decode(outerOutput),
              sameTerminal ? 'innerouter' : 'outer',
            );
            expect(
              utf8.decode(innerOutput),
              sameTerminal ? 'innerouter' : 'inner',
            );
          },
        );
      }

      test('clipboard falls back to text without a read handler', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        terminal.modeSet(const .pasteEvents(), value: true);
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .clipboard,
              mimes: const ['text/plain'],
              read: (_, sink) =>
                  sink.write(Uint8List.fromList('fallback'.codeUnits)),
            ),
          ),
          isTrue,
        );
        expect(utf8.decode(output), 'fallback');
      });

      test(
        'Kitty events fail without host entropy before reading or writing',
        () {
          LibGhostty.setRandomSecure((_) => false);
          terminal.onWritePty = (_) => fail('Unexpected output');
          terminal.onClipboardRead = (_) =>
              const ClipboardReadReply(result: .success);
          terminal.modeSet(const .pasteEvents(), value: true);
          expect(
            () => terminal.paste(
              PasteRequest.mime(
                source: .clipboard,
                mimes: const ['text/plain'],
                read: (_, _) => fail('Unexpected read'),
              ),
            ),
            throwsA(isA<IoException>()),
          );
        },
        skip: !isBrowser ? 'Native uses the OS entropy source.' : false,
      );

      test('empty MIME names remain metadata and have no text fallback', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        final request = PasteRequest.mime(
          source: .clipboard,
          mimes: const [''],
          read: (_, _) => fail('Unexpected read'),
        );
        expect(terminal.paste(request), isFalse);
        expect(output, isEmpty);
        terminal.onClipboardRead = (_) =>
            const ClipboardReadReply(result: .success);
        terminal.modeSet(const .pasteEvents(), value: true);
        expect(terminal.paste(request), isTrue);
        expect(utf8.decode(output), contains(';Cg==\x1b\\'));
      });

      for (final location in ClipboardLocation.values) {
        test(
          'Kitty paste advertises MIME names at $location without reading',
          () {
            final output = <int>[];
            terminal.onWritePty = output.addAll;
            terminal.onClipboardRead = (_) =>
                const ClipboardReadReply(result: .success);
            terminal.modeSet(const .pasteEvents(), value: true);
            final mimes = List.generate(18, (i) => 'application/x-item-$i');
            expect(
              terminal.paste(
                PasteRequest.mime(
                  source: .clipboard,
                  location: location,
                  mimes: mimes,
                  read: (_, _) => fail('Paste event must not read payloads'),
                ),
              ),
              isTrue,
            );
            final event = utf8.decode(output);
            final locationMetadata = location == ClipboardLocation.standard
                ? ''
                : ':loc=primary';
            expect(
              event,
              startsWith('\x1b]5522;type=read:status=OK$locationMetadata:pw='),
            );
            final listing = base64.encode(
              utf8.encode('${mimes.take(16).join(' ')}\n'),
            );
            expect(event, contains(';$listing\x1b\\'));
          },
        );
      }

      test('Kitty grant is consumed once and direct text bypasses events', () {
        final output = <int>[];
        final granted = <bool>[];
        terminal.onWritePty = output.addAll;
        terminal.onClipboardRead = (request) {
          granted.add(request.granted);
          return ClipboardReadReply(
            result: .success,
            contents: [
              ClipboardContent(
                mime: 'text/plain',
                data: Uint8List.fromList('clipboard'.codeUnits),
              ),
            ],
          );
        };
        terminal.modeSet(const .pasteEvents(), value: true);
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .clipboard,
              mimes: const [],
              read: (_, _) => fail('Paste event must not read payloads'),
            ),
          ),
          isTrue,
        );
        final event = utf8.decode(output);
        const prefix = '\x1b]5522;type=read:status=OK:pw=';
        expect(event, startsWith(prefix));
        final password = event.substring(
          prefix.length,
          event.indexOf('\x1b\\'),
        );
        final read =
            '\x1b]5522;type=read:pw=$password:name=VGVzdA==;dGV4dC9wbGFpbg==\x1b\\';
        terminal.write(Uint8List.fromList(read.codeUnits));
        terminal.write(Uint8List.fromList(read.codeUnits));
        expect(granted, [true, false]);
        output.clear();
        expect(terminal.paste(PasteRequest.text('direct')), isTrue);
        expect(
          terminal.paste(
            PasteRequest.mime(
              source: .text,
              mimes: const ['text/plain'],
              read: (_, sink) =>
                  sink.write(Uint8List.fromList('mime'.codeUnits)),
            ),
          ),
          isTrue,
        );
        expect(utf8.decode(output), 'directmime');
      });

      test(
        'rethrows callback failures after the callback unregisters itself',
        () {
          final error = StateError('paste output failed');
          terminal.onWritePty = (_) {
            terminal.onWritePty = null;
            throw error;
          };

          expect(
            () => terminal.paste(PasteRequest.text('hello')),
            throwsA(same(error)),
          );
        },
      );

      test('rethrows callback failures and clears them before later work', () {
        final error = StateError('paste output failed');
        terminal.onWritePty = (_) => throw error;

        expect(
          () => terminal.paste(PasteRequest.text('hello')),
          throwsA(same(error)),
        );

        final output = <int>[];
        terminal.onWritePty = output.addAll;
        terminal.paste(PasteRequest.text('again'));
        expect(utf8.decode(output), 'again');
        expect(
          () => terminal.write(Uint8List.fromList('usable'.codeUnits)),
          returnsNormally,
        );
      });

      test('writes a plain text paste', () {
        final output = <Uint8List>[];
        terminal.onWritePty = output.add;

        terminal.paste(PasteRequest.text('hello'));

        expect(utf8.decode(output.single), 'hello');
      });

      test('frames multiline text when bracketed paste is enabled', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        terminal.modeSet(const .bracketedPaste(), value: true);

        terminal.paste(PasteRequest.text('first\nsecond'));

        expect(utf8.decode(output), '\x1b[200~first\nsecond\x1b[201~');
      });

      test('rejects a bracket terminator in either paste mode', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;

        for (final bracketed in [false, true]) {
          terminal.modeSet(const .bracketedPaste(), value: bracketed);
          expect(
            () => terminal.paste(PasteRequest.text('text\x1b[201~')),
            throwsA(isA<RejectedException>()),
          );
          expect(output, isEmpty);
        }
      });

      test('strips unsafe controls and converts unbracketed newlines', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;

        terminal.paste(
          PasteRequest.text('A\x00\x1b\x7fB\nC', allowUnsafe: true),
        );

        expect(utf8.decode(output), 'A   B\rC');
      });

      test('preserves UTF-8 across output chunk boundaries', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;
        final text = '${List<String>.filled(4095, 'a').join()}é世界';

        terminal.paste(PasteRequest.text(text));

        expect(utf8.decode(output), text);
      });

      test('preserves empty and multibyte paste payloads', () {
        final output = <int>[];
        terminal.onWritePty = output.addAll;

        terminal.paste(PasteRequest.text(''));
        expect(output, isEmpty);
        terminal.paste(PasteRequest.text('café 世界 🦋'));
        expect(utf8.decode(output), 'café 世界 🦋');
      });

      test('keeps nested paste payloads independent', () {
        final nested = Terminal(cols: 10, rows: 2);
        addTearDown(nested.dispose);
        final outerOutput = <int>[];
        final innerOutput = <int>[];
        nested.onWritePty = innerOutput.addAll;
        terminal.onWritePty = (bytes) {
          nested.paste(PasteRequest.text('inner 世界'));
          outerOutput.addAll(bytes);
        };

        terminal.paste(PasteRequest.text('outer café'));

        expect(utf8.decode(outerOutput), 'outer café');
        expect(utf8.decode(innerOutput), 'inner 世界');
      });

      test('rejects unsafe text unless explicitly allowed', () {
        final output = <Uint8List>[];
        terminal.onWritePty = output.add;

        expect(
          () => terminal.paste(PasteRequest.text('rm -rf /\n')),
          throwsA(isA<RejectedException>()),
        );
        expect(output, isEmpty);

        terminal.paste(PasteRequest.text('rm -rf /\n', allowUnsafe: true));

        expect(utf8.decode(output.single), 'rm -rf /\r');
      });
    });

    group('resize', () {
      test('updates dimensions before rethrowing output callback errors', () {
        final error = StateError('resize output failed');
        terminal.onWritePty = (_) => throw error;
        terminal.modeSet(const TerminalMode.inBandResize(), value: true);

        expect(
          () => terminal.resize(cols: 100, rows: 40),
          throwsA(same(error)),
        );

        expect(
          terminal.geometry,
          const TerminalGeometry(cols: 100, rows: 40, widthPx: 0, heightPx: 0),
        );
      });

      test('emits in-band size report when mode 2048 is enabled', () {
        Uint8List? received;
        terminal.onWritePty = (data) => received = data;
        terminal.modeSet(const TerminalMode.inBandResize(), value: true);

        terminal.resize(cols: 100, rows: 40, cellWidthPx: 9, cellHeightPx: 18);

        expect(String.fromCharCodes(received!), '\x1B[48;40;100;720;900t');
      });

      test('clamps cursor', () {
        final renderState = RenderState();
        addTearDown(renderState.dispose);
        terminal.write(Uint8List.fromList('\x1b[24;80H'.codeUnits));

        terminal.resize(cols: 40, rows: 10);
        renderState.update(terminal);

        expect(renderState.cursor.viewportY, lessThan(10));
        expect(renderState.cursor.viewportX, lessThan(40));
      });

      test('a wide pair at the margin survives splitting and rejoining', () {
        terminal.write(utf8.encode('12345678界\r\nnext'));

        terminal.resize(cols: 10, rows: 24);
        expect(_readCellAt(terminal, 0, 8).wide, CellWide.wide);
        expect(_readCellAt(terminal, 0, 9).wide, CellWide.spacerTail);
        expect(_isRowWrapped(terminal, 0), isFalse);

        terminal.resize(cols: 9, rows: 24);
        expect(_isRowWrapped(terminal, 0), isTrue);
        expect(_readCellAt(terminal, 0, 8).wide, CellWide.spacerHead);
        expect(_readCellAt(terminal, 1, 0).content, '界');
        expect(_readCellAt(terminal, 1, 1).wide, CellWide.spacerTail);

        terminal.resize(cols: 80, rows: 24);
        final lines = _screenContent(terminal).map((line) => line.trimRight());
        expect(lines.where((line) => line.isNotEmpty), ['12345678界', 'next']);
        expect(terminal.cursorPosition, const Position(row: 1, col: 4));
      });

      test('width changes preserve styled graphemes and linked text', () {
        terminal.write(
          utf8.encode(
            'plain\r\n'
            '\x1b[1me\u0301\x1b[0m\r\n'
            '\x1b]8;;https://example.org\x1b\\link\x1b]8;;\x1b\\!\r\n'
            'end',
          ),
        );

        for (final cols in [16, 8, 17, 80]) {
          terminal.resize(cols: cols, rows: 24);
          final accent = _readCellAt(terminal, 1, 0);
          expect(accent.content, 'e\u0301');
          expect(accent.style.bold, isTrue);
          expect(_readCellAt(terminal, 2, 3).hasHyperlink, isTrue);
          expect(_readCellAt(terminal, 2, 4).hasHyperlink, isFalse);
          expect(_readRowText(terminal, 3), startsWith('end'));
        }
      });

      test('shrinking rows adjusts cursor position', () {
        final resizedTerminal = Terminal(cols: 10, rows: 5);
        final renderState = RenderState();
        addTearDown(renderState.dispose);
        addTearDown(resizedTerminal.dispose);
        resizedTerminal.write(
          Uint8List.fromList('A\r\nB\r\nC\r\nD\r\nE'.codeUnits),
        );
        renderState.update(resizedTerminal);

        resizedTerminal.resize(cols: 10, rows: 3);
        renderState.update(resizedTerminal);

        expect(renderState.cursor.viewportY, 2);
      });

      test('shrinking and growing restores the same screen rows', () {
        final t = Terminal(cols: 10, rows: 6);
        addTearDown(t.dispose);
        final lines = ['AAA', 'BBB', 'CCC', 'DDD', 'EEE', 'FFF'];
        t.write(utf8.encode(lines.join('\r\n')));

        t.resize(cols: 10, rows: 3);
        expect(_screenContent(t), ['DDD', 'EEE', 'FFF']);

        t.resize(cols: 10, rows: 6);
        expect(_screenContent(t), lines);
      });

      test('repeated resizes keep the trailing empty cursor row', () {
        final t = Terminal(cols: 10, rows: 8);
        addTearDown(t.dispose);
        t.write(utf8.encode(List.generate(8, (i) => 'Line$i\r\n').join()));

        t.resize(cols: 10, rows: 4);
        expect(_screenContent(t), ['Line5', 'Line6', 'Line7', '']);

        t.resize(cols: 10, rows: 6);
        expect(_screenContent(t), [
          'Line3',
          'Line4',
          'Line5',
          'Line6',
          'Line7',
          '',
        ]);

        t.resize(cols: 10, rows: 2);
        expect(_screenContent(t), ['Line7', '']);
      });

      test('column shrink preserves content within new width', () {
        final t = Terminal(cols: 10, rows: 3);
        addTearDown(t.dispose);
        t.write(Uint8List.fromList('ABCDEFGHIJ'.codeUnits));

        t.resize(cols: 5, rows: 3);
        final cellA = _readCellAt(t, 0, 0);
        expect(cellA.content, 'A');
        final cellE = _readCellAt(t, 0, 4);
        expect(cellE.content, 'E');
      });

      test('column grow pads with empty cells', () {
        final t = Terminal(cols: 5, rows: 3);
        addTearDown(t.dispose);
        t.write(Uint8List.fromList('ABCDE'.codeUnits));

        t.resize(cols: 10, rows: 3);
        final cellA = _readCellAt(t, 0, 0);
        expect(cellA.content, 'A');
        final cellE = _readCellAt(t, 0, 4);
        expect(cellE.content, 'E');
        final cell5 = _readCellAt(t, 0, 5);
        expect(cell5.isEmpty, isTrue);
        final cell9 = _readCellAt(t, 0, 9);
        expect(cell9.isEmpty, isTrue);
      });
    });

    group('screen', () {
      group('initialization', () {
        test('fresh terminal is clean', () {
          final t = Terminal(cols: 80, rows: 24);
          final rs = RenderState();
          addTearDown(rs.dispose);
          addTearDown(t.dispose);
          _expectAllCellsEmpty(t);
          rs.update(t);
          expect(rs.cursor.viewportY, 0);
          expect(rs.cursor.viewportX, 0);
        });

        test('multiple dispose-recreate cycles produce clean screens', () {
          final first = Terminal(cols: 40, rows: 10);
          _expectAllCellsEmpty(first);
          first.write(Uint8List.fromList('Cycle 1 data fill'.codeUnits));
          first.dispose();

          final second = Terminal(cols: 40, rows: 10);
          addTearDown(second.dispose);
          _expectAllCellsEmpty(second);
        });

        test(
          'recreated terminal with different dimensions has all empty cells',
          () {
            var t = Terminal(cols: 80, rows: 24);
            t.write(Uint8List.fromList('Fill the screen'.codeUnits));
            t.dispose();

            t = Terminal(cols: 120, rows: 40);
            addTearDown(t.dispose);
            _expectAllCellsEmpty(t);
          },
        );
      });

      group('multi-instance', () {
        test('concurrent terminals have independent state', () {
          final t1 = Terminal(cols: 80, rows: 24);
          addTearDown(t1.dispose);
          final t2 = Terminal(cols: 80, rows: 24);
          addTearDown(t2.dispose);

          t1.write(Uint8List.fromList('Terminal One'.codeUnits));
          final cell = _readCellAt(t1, 0, 9);
          expect(cell.content, 'O');
          _expectAllCellsEmpty(t2);
        });

        test('disposing one terminal does not affect the other', () {
          final t1 = Terminal(cols: 80, rows: 24);
          final t2 = Terminal(cols: 80, rows: 24);
          addTearDown(t2.dispose);

          t2.write(Uint8List.fromList('Still alive'.codeUnits));
          t1.dispose();

          final cellS = _readCellAt(t2, 0, 0);
          expect(cellS.content, 'S');
          t2.write(Uint8List.fromList('\r\nMore data'.codeUnits));
          final cellM = _readCellAt(t2, 1, 0);
          expect(cellM.content, 'M');
        });
      });
    });

    group('onWritePty', () {
      test('retains response bytes after terminal disposal', () {
        Uint8List? output;
        terminal.onWritePty = (data) => output = data;
        terminal.write(Uint8List.fromList('\x1b[5n'.codeUnits));

        terminal.dispose();

        expect(output, [0x1b, 0x5b, 0x30, 0x6e]);
      });
    });

    group('setTitleReports', () {
      test('does not report titles by default', () {
        Uint8List? output;
        terminal.title = 'example';
        terminal.onWritePty = (data) => output = data;

        terminal.write(Uint8List.fromList('\x1b[21t'.codeUnits));

        expect(output, isNull);
      });

      test('writes the title when reports are enabled', () {
        Uint8List? output;
        terminal.title = 'example';
        terminal.onWritePty = (data) => output = data;
        terminal.setTitleReports(enabled: true);

        terminal.write(Uint8List.fromList('\x1b[21t'.codeUnits));

        expect(String.fromCharCodes(output!), contains('example'));
      });
    });

    group('onDeviceAttributes', () {
      String responseFor(
        String request,
        DeviceAttributesResponse Function() callback,
      ) {
        Uint8List? received;
        terminal.onWritePty = (data) => received = data;
        terminal.onDeviceAttributes = callback;
        terminal.write(Uint8List.fromList(request.codeUnits));
        expect(received, isNotNull);
        return String.fromCharCodes(received!);
      }

      test('sends configured responses', () {
        final primary = responseFor(
          '\x1b[c',
          () => const DeviceAttributesResponse(
            primary: DeviceAttributesPrimary(
              conformanceLevel: 65,
              features: [1, 6, 22],
            ),
          ),
        );
        expect(primary, contains('\x1b[?65;1;6;22c'));

        final secondary = responseFor(
          '\x1b[>c',
          () => const DeviceAttributesResponse(
            secondary: DeviceAttributesSecondary(
              deviceType: 41,
              firmwareVersion: 10,
            ),
          ),
        );
        expect(secondary, contains('\x1b[>41;10;0c'));

        final tertiary = responseFor(
          '\x1b[=c',
          () => const DeviceAttributesResponse(
            tertiary: DeviceAttributesTertiary(unitId: 42),
          ),
        );
        expect(tertiary, contains('!|0000002A'));
      });

      test('uses default response when unset', () {
        Uint8List? received;
        terminal.onWritePty = (data) => received = data;
        terminal.onDeviceAttributes = null;
        terminal.write(Uint8List.fromList('\x1b[c'.codeUnits));
        final response = String.fromCharCodes(received!);
        expect(response, contains('\x1b[?62'));
      });
    });

    group('formatSelection', () {
      test('returns null without an active selection', () {
        final text = terminal.formatSelection();

        expect(text, isNull);
      });

      test('an explicit selection leaves the active one intact', () {
        terminal.write(Uint8List.fromList('ABCDE'.codeUnits));
        terminal.selection = terminal.selectAll();
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 1)),
          end: GridRef.at(terminal, const Position(row: 0, col: 3)),
        );

        expect(terminal.formatSelection(selection: selection), 'BCD');
        expect(terminal.formatSelection(), 'ABCDE');

        final other = Terminal(cols: 8, rows: 1)..write(utf8.encode('XYZ'));
        addTearDown(other.dispose);
        expect(other.formatSelection(selection: other.selectAll()), 'XYZ');
        expect(terminal.formatSelection(selection: selection), 'BCD');
        terminal.selection = null;
        expect(terminal.formatSelection(), isNull);
      });
    });

    group('selectAll', () {
      test('selects all screen content', () {
        terminal.write(Uint8List.fromList('ABC\r\nDEF'.codeUnits));

        final selection = terminal.selectAll();

        expect(
          terminal.formatSelection(selection: selection, trim: true),
          'ABC\nDEF',
        );
      });
    });

    group('selectLine', () {
      test('selects the line under a ref', () {
        terminal.write(Uint8List.fromList('ABC\r\nDEF'.codeUnits));
        final ref = GridRef.at(terminal, const Position(row: 1, col: 1));

        final selection = terminal.selectLine(ref);

        expect(
          terminal.formatSelection(selection: selection, trim: true),
          'DEF',
        );
      });
    });

    group('selectOutput', () {
      test('selects command output under a ref', () {
        terminal.write(
          Uint8List.fromList(
            '\x1b]133;A\x07\$ \x1b]133;B\x07ls\r\n'
                    '\x1b]133;C\x07ABC\r\nDEF\x1b]133;D\x07'
                .codeUnits,
          ),
        );
        final ref = GridRef.at(terminal, const Position(row: 1, col: 1));

        final selection = terminal.selectOutput(ref);

        expect(
          terminal.formatSelection(selection: selection, trim: true),
          'ABC\nDEF',
        );
      });
    });

    group('selectWord', () {
      test('returns the selected word', () {
        terminal.write(Uint8List.fromList('hello world'.codeUnits));
        final ref = GridRef.at(terminal, const Position(row: 0, col: 1));

        final selection = terminal.selectWord(ref);

        expect(terminal.formatSelection(selection: selection), 'hello');
      });

      test('rejects refs from another terminal', () {
        final other = Terminal(cols: 80, rows: 24);
        addTearDown(other.dispose);
        final ref = GridRef.at(other, const Position(row: 0, col: 0));

        expect(() => terminal.selectWord(ref), throwsA(isA<ArgumentError>()));
      });
    });

    group('selectWordBetween', () {
      test('selects the word between two refs', () {
        terminal.write(Uint8List.fromList('hello world'.codeUnits));
        final start = GridRef.at(terminal, const Position(row: 0, col: 1));
        final end = GridRef.at(terminal, const Position(row: 0, col: 3));

        final selection = terminal.selectWordBetween(start, end);

        expect(terminal.formatSelection(selection: selection), 'hello');
      });
    });

    group('selection', () {
      test('setter installs active selection', () {
        terminal.write(Uint8List.fromList('ABCDE'.codeUnits));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 2)),
        );

        terminal.selection = selection;

        expect(terminal.formatSelection(), 'ABC');
      });

      test('assignment copies endpoints and expires the input selection', () {
        terminal.write(Uint8List.fromList('ABCDE'.codeUnits));
        final selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 2)),
        );
        terminal.selection = selection;

        final active = terminal.selection!;
        expect(selection.format, throwsStateError);
        expect(() => active.equal(selection), throwsStateError);
        expect(() => terminal.selection = selection, throwsStateError);
        expect(active.format(), 'ABC');

        terminal.selection = null;
        expect(active.format, throwsStateError);
      });

      test('setter clears active selection', () {
        terminal.write(Uint8List.fromList('ABCDE'.codeUnits));
        terminal.selection = Selection.fromRefs(
          start: GridRef.at(terminal, const Position(row: 0, col: 0)),
          end: GridRef.at(terminal, const Position(row: 0, col: 2)),
        );

        terminal.selection = null;

        expect(terminal.selection, isNull);
      });

      test('setter rejects selections from another terminal', () {
        final other = Terminal(cols: 80, rows: 24);
        addTearDown(other.dispose);
        final selection = Selection.fromRefs(
          start: GridRef.at(other, const Position(row: 0, col: 0)),
          end: GridRef.at(other, const Position(row: 0, col: 2)),
        );

        expect(
          () => terminal.selection = selection,
          throwsA(isA<ArgumentError>()),
        );
      });
    });
  });

  group('Terminal.write', () {
    late Terminal terminal;

    setUp(() {
      terminal = Terminal(cols: 4, rows: 4);
    });

    tearDown(() {
      terminal.dispose();
    });

    test('erasing cells uses the current background only in the range', () {
      terminal.write(
        Uint8List.fromList(
          '\x1b[48;2;1;2;3mABCD\x1b[1;2H\x1b[48;2;4;5;6m\x1b[2X'.codeUnits,
        ),
      );

      for (final col in [0, 3]) {
        final cell = _readCellAt(terminal, 0, col);
        expect(cell.content, col == 0 ? 'A' : 'D');
        expect(cell.background, const RgbColor(1, 2, 3));
      }
      for (final col in [1, 2]) {
        final cell = _readCellAt(terminal, 0, col);
        expect(cell.isEmpty, isTrue);
        expect(cell.background, const RgbColor(4, 5, 6));
      }
    });

    test(
      'scrolling a region fills the exposed row with the current background',
      () {
        terminal.write(
          Uint8List.fromList(
            'A\r\nB\r\nC\r\nD\x1b[2;3r\x1b[3;1H\x1b[48;2;4;5;6m\n'.codeUnits,
          ),
        );

        expect(_readCellAt(terminal, 0, 0).content, 'A');
        expect(_readCellAt(terminal, 1, 0).content, 'C');
        expect(_readCellAt(terminal, 3, 0).content, 'D');
        for (var col = 0; col < 4; col++) {
          final cell = _readCellAt(terminal, 2, col);
          expect(cell.isEmpty, isTrue);
          expect(cell.background, const RgbColor(4, 5, 6));
        }
      },
    );
  });
}

void _expectAllCellsEmpty(Terminal terminal) {
  final rs = RenderState();
  final rowIter = RowIterator();
  final cellIter = CellIterator();
  try {
    rs.update(terminal);
    rowIter.reset(rs);
    var visitedRows = 0;
    while (rowIter.next()) {
      visitedRows++;
      var visitedCells = 0;
      cellIter.reset(rowIter);
      while (cellIter.next()) {
        visitedCells++;
        expect(
          cellIter.hasText,
          isFalse,
          reason: 'cell at (${rowIter.index}, ${cellIter.col}) should be empty',
        );
      }
      expect(visitedCells, terminal.geometry.cols);
    }
    expect(visitedRows, terminal.geometry.rows);
  } finally {
    cellIter.dispose();
    rowIter.dispose();
    rs.dispose();
  }
}

class const _CellSnapshot({
  required final String content,
  required final bool hasText,
  required final CellWide wide,
  required final Style style,
  required final bool hasHyperlink,
  required final RgbColor? background,
}) {
  bool get isEmpty => !hasText;
}

_CellSnapshot _readCellAt(Terminal terminal, int row, int col) {
  final rs = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index != row) continue;
      cells.reset(rows);
      while (cells.next()) {
        if (cells.col != col) continue;
        return _CellSnapshot(
          content: cells.content,
          hasText: cells.hasText,
          wide: cells.wide,
          style: cells.style,
          hasHyperlink: cells.hasHyperlink,
          background: cells.background,
        );
      }
    }
    throw StateError('Cell ($row, $col) not found');
  } finally {
    cells.dispose();
    rows.dispose();
    rs.dispose();
  }
}

bool _isRowWrapped(Terminal terminal, int row) {
  final rs = RenderState();
  final rows = RowIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index == row) return rows.wrap;
    }
    throw StateError('Row $row not found');
  } finally {
    rows.dispose();
    rs.dispose();
  }
}

String _readRowText(Terminal terminal, int row) {
  final rs = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();
  try {
    rs.update(terminal);
    rows.reset(rs);
    while (rows.next()) {
      if (rows.index != row) continue;
      final buffer = StringBuffer();
      cells.reset(rows);
      while (cells.next()) {
        buffer.write(cells.content);
      }
      return buffer.toString();
    }
    throw StateError('Row $row not found');
  } finally {
    cells.dispose();
    rows.dispose();
    rs.dispose();
  }
}

List<String> _screenContent(Terminal terminal) {
  final rs = RenderState();
  final rows = RowIterator();
  final cells = CellIterator();
  try {
    rs.update(terminal);
    final lines = <String>[];
    rows.reset(rs);
    while (rows.next()) {
      final buffer = StringBuffer();
      cells.reset(rows);
      while (cells.next()) {
        buffer.write(cells.content);
      }
      lines.add(buffer.toString());
    }
    return lines;
  } finally {
    cells.dispose();
    rows.dispose();
    rs.dispose();
  }
}
