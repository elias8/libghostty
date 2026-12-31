import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  String plainText(Terminal terminal) {
    final formatter = Formatter(
      terminal: terminal,
      format: FormatterFormat.plain,
    );
    addTearDown(formatter.dispose);
    return formatter.format();
  }

  group('Terminal', () {
    group('encodeSnapshot', () {
      test('keeps earlier snapshot bytes after encoding and disposal', () {
        final source = Terminal(cols: 8, rows: 2);
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('ab'.codeUnits));
        final first = source.encodeSnapshot();
        final original = Uint8List.fromList(first);

        source.write(Uint8List.fromList('cd'.codeUnits));
        final second = source.encodeSnapshot();
        expect(first, orderedEquals(original));
        source.dispose();
        expect(first, orderedEquals(original));

        String restoreText(Uint8List snapshot) {
          final decoder = SnapshotDecoder(snapshot);
          addTearDown(decoder.dispose);
          final terminal = decoder.decode();
          addTearDown(terminal.dispose);
          return plainText(terminal).trimRight();
        }

        expect(restoreText(first), 'ab');
        expect(restoreText(second), 'abcd');
      });

      test('rejects unfinished input without continuation tracking', () {
        final terminal = Terminal(cols: 8, rows: 2);
        addTearDown(terminal.dispose);
        terminal.write(Uint8List.fromList('\x1b['.codeUnits));

        final encode = terminal.encodeSnapshot;

        expect(encode, throwsA(isA<InvalidValueException>()));
      });
    });
  });

  group('SnapshotDecoder', () {
    Terminal terminalWithHistory() {
      final terminal = Terminal(cols: 6, rows: 2);
      terminal.scrollbackMaxLines = 20000;
      final content = List.generate(
        10000,
        (index) => 'line$index',
      ).join('\r\n');
      terminal.write(Uint8List.fromList(content.codeUnits));
      return terminal;
    }

    List<SnapshotProgress> drainProgress(SnapshotDecoder decoder) {
      final pages = <SnapshotProgress>[];
      SnapshotProgress? page;
      while ((page = decoder.next()) != null) {
        pages.add(page!);
      }
      return pages;
    }

    group('SnapshotDecoder.new', () {
      test('does not compress history by default', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);

        expect(decoder.compressHistory, isFalse);
      });

      test('copies source bytes at construction', () {
        final source = Terminal(cols: 8, rows: 2);
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('copy'.codeUnits));
        final bytes = source.encodeSnapshot();
        final decoder = SnapshotDecoder(bytes);
        addTearDown(decoder.dispose);
        bytes.fillRange(0, bytes.length, 0);

        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(plainText(restored), startsWith('copy'));
      });

      test('rejects a continuation limit below zero', () {
        SnapshotDecoder create() =>
            SnapshotDecoder(Uint8List(0), maxContinuationBytes: -1);

        expect(create, throwsRangeError);
      });

      test('rejects a continuation limit above the uint32 maximum', () {
        SnapshotDecoder create() =>
            SnapshotDecoder(Uint8List(0), maxContinuationBytes: 0x100000000);

        expect(create, throwsRangeError);
      });
    });

    group('decode', () {
      test('restores terminal geometry', () {
        final source = Terminal(cols: 12, rows: 3);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);

        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(restored.geometry, source.geometry);
      });

      test('restores terminal content', () {
        final source = Terminal(cols: 12, rows: 3);
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('hello'.codeUnits));
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);

        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(plainText(restored), startsWith('hello'));
      });

      test('preserves the working directory and primary modes', () {
        final source = Terminal(cols: 16, rows: 2)..pwd = 'file:///tmp/session';
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('\x1b[?7l\x1b[?1049h'.codeUnits));
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(restored.pwd, source.pwd);
        restored.write(Uint8List.fromList('\x1b[?1049l'.codeUnits));
        expect(restored.modeGet(const .autoWrap()), isFalse);
      });

      test('resumes split UTF-8 without retaining continuation by default', () {
        final source = Terminal(cols: 8, rows: 2)..continuationMaxBytes = 1024;
        addTearDown(source.dispose);
        source.write(Uint8List.fromList([0xe7, 0x95]));
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(restored.encodeSnapshot, throwsA(isA<InvalidValueException>()));
        restored.write(Uint8List.fromList([0x8c]));
        expect(plainText(restored), startsWith('界'));
      });

      test('rejects reuse after successful decoding', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        final decode = decoder.decode;

        expect(decode, throwsStateError);
      });

      test('retains unfinished input when requested', () {
        final source = Terminal(cols: 8, rows: 2)..continuationMaxBytes = 1024;
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('\x1b['.codeUnits));
        final decoder = SnapshotDecoder(
          source.encodeSnapshot(),
          maxContinuationBytes: 1024,
          retainContinuation: true,
        );
        addTearDown(decoder.dispose);

        final restored = decoder.decode();
        addTearDown(restored.dispose);

        expect(restored.continuation, Uint8List.fromList('\x1b['.codeUnits));
      });

      test('rejects unfinished input over the configured limit', () {
        final source = Terminal(cols: 8, rows: 2)..continuationMaxBytes = 1024;
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('\x1b['.codeUnits));
        final decoder = SnapshotDecoder(
          source.encodeSnapshot(),
          maxContinuationBytes: 0,
        );
        addTearDown(decoder.dispose);

        final decode = decoder.decode;

        expect(decode, throwsA(isA<LimitExceededException>()));
      });

      test('rejects malformed snapshot data', () {
        final decoder = SnapshotDecoder(Uint8List.fromList([1, 2, 3]));
        addTearDown(decoder.dispose);

        final decode = decoder.decode;

        expect(decode, throwsA(isA<InvalidValueException>()));
      });

      test('leaves the restored terminal usable after decoder disposal', () {
        final source = Terminal(cols: 8, rows: 2);
        addTearDown(source.dispose);
        source.write(Uint8List.fromList('alive'.codeUnits));
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        decoder.dispose();

        expect(plainText(restored), startsWith('alive'));
      });
    });

    group('ready', () {
      test('returns a snapshot of the grid before history pages', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);

        final restored = decoder.ready();
        addTearDown(restored.dispose);

        expect(restored.geometry, source.geometry);
        final partial = SnapshotDecoder(restored.encodeSnapshot());
        addTearDown(partial.dispose);
        final copy = partial.decode();
        addTearDown(copy.dispose);
        expect(copy.scrollbackRows, restored.scrollbackRows);
        expect(copy.scrollbackRows, lessThan(source.scrollbackRows));
      });

      test('rejects restoration after the returned terminal is disposed', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        decoder.ready().dispose();

        final next = decoder.next;

        expect(next, throwsStateError);
      });
    });

    group('next', () {
      test('rejects callback reentry without consuming a history page', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);
        final offset = decoder.sourceOffset;
        restored.onBell = decoder.next;

        expect(() => restored.write(Uint8List.fromList([7])), throwsStateError);

        expect(decoder.sourceOffset, offset);
        expect(decoder.next(), isA<SnapshotPageProgress>());
      });

      test('rejects calls before ready', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);

        final next = decoder.next;

        expect(next, throwsStateError);
      });

      test('restores history pages incrementally', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);

        final initialRows = restored.scrollbackRows;
        final notifiedRows = <int>[];
        restored.addListener(() => notifiedRows.add(restored.scrollbackRows));
        final pages = drainProgress(decoder);

        expect(pages, isNotEmpty);
        expect(notifiedRows, hasLength(pages.length));
        expect(notifiedRows.last, source.scrollbackRows);
        expect(pages.every((page) => page is SnapshotPageProgress), isTrue);
        final historyPages = pages.cast<SnapshotPageProgress>();
        expect(historyPages.last.remaining, 0);
        expect(
          historyPages.map((page) => page.rows).reduce((a, b) => a + b),
          source.scrollbackRows - initialRows,
        );
        expect(restored.scrollbackRows, source.scrollbackRows);
      });

      test('reports restored Kitty image pixels', () {
        if (!LibGhosttyBuildInfo.instance.kittyGraphics) {
          markTestSkipped('Kitty graphics is unavailable in this build');
          return;
        }
        final source = Terminal(cols: 8, rows: 2)
          ..kittyImageStorageLimit = 1024;
        addTearDown(source.dispose);
        source.write(
          Uint8List.fromList(
            '\x1b_Gf=24,s=1,v=1,a=t,i=42;/wAA\x1b\\'.codeUnits,
          ),
        );
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);

        final pending = KittyGraphics.of(restored)!.image(42)!;
        expect(pending.expectedByteLength, 3);
        final pixels = Uint8List(pending.expectedByteLength);
        expect(
          () => pending.copyPixelDataInto(pixels),
          throwsA(isA<NoValueException>()),
        );

        final events = drainProgress(decoder);

        expect(events, [
          const SnapshotImageProgress(
            screen: TerminalScreen.primary,
            imageId: 42,
            frame: 1,
            bytes: 3,
          ),
        ]);
        expect(() => pending.expectedByteLength, throwsStateError);
        final image = KittyGraphics.of(restored)!.image(42)!;
        expect(image.copyPixelDataInto(pixels), image.expectedByteLength);
        expect(pixels, [255, 0, 0]);
      });

      test('restores image and history events in the same snapshot', () {
        if (!LibGhosttyBuildInfo.instance.kittyGraphics) {
          markTestSkipped('Kitty graphics is unavailable in this build');
          return;
        }
        final source = terminalWithHistory()..kittyImageStorageLimit = 1024;
        addTearDown(source.dispose);
        source.write(
          Uint8List.fromList(
            '\x1b_Gf=24,s=1,v=1,a=t,i=42;/wAA\x1b\\'.codeUnits,
          ),
        );
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);

        final events = drainProgress(decoder);

        expect(events.whereType<SnapshotPageProgress>(), isNotEmpty);
        expect(events.whereType<SnapshotImageProgress>(), [
          const SnapshotImageProgress(
            screen: TerminalScreen.primary,
            imageId: 42,
            frame: 1,
            bytes: 3,
          ),
        ]);
        expect(restored.scrollbackRows, source.scrollbackRows);
      });

      test('reports zero bytes when live input deletes an image', () {
        if (!LibGhosttyBuildInfo.instance.kittyGraphics) {
          markTestSkipped('Kitty graphics is unavailable in this build');
          return;
        }
        final source = Terminal(cols: 8, rows: 2)
          ..kittyImageStorageLimit = 1024;
        addTearDown(source.dispose);
        source.write(
          Uint8List.fromList(
            '\x1b_Gf=24,s=1,v=1,a=t,i=42;/wAA\x1b\\'.codeUnits,
          ),
        );
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);
        restored.write(
          Uint8List.fromList('\x1b_Ga=d,d=I,i=42\x1b\\'.codeUnits),
        );

        final events = drainProgress(decoder);

        expect(events, [
          const SnapshotImageProgress(
            screen: TerminalScreen.primary,
            imageId: 42,
            frame: 1,
            bytes: 0,
          ),
        ]);
        expect(KittyGraphics.of(restored)!.image(42), isNull);
      });

      test('compresses history while restoring pages when requested', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(
          source.encodeSnapshot(),
          compressHistory: true,
        );
        addTearDown(decoder.dispose);

        final restored = decoder.ready();
        addTearDown(restored.dispose);
        final pages = drainProgress(decoder);

        expect(pages, isNotEmpty);
        expect(decoder.compressHistory, isTrue);
        expect(restored.scrollbackRows, source.scrollbackRows);
        expect(plainText(restored), plainText(source));
      });

      test('returns null after the final history page', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);
        drainProgress(decoder);

        final progress = decoder.next();

        expect(progress, isNull);
      });

      test('preserves primary history metadata after history failure', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final snapshot = source.encodeSnapshot();
        snapshot[snapshot.length - 1] ^= 0xff;
        final decoder = SnapshotDecoder(snapshot);
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);
        final historyRows = decoder.primaryHistoryRows;
        expect(
          () => drainProgress(decoder),
          throwsA(isA<InvalidValueException>()),
        );

        final metadata = decoder.primaryHistoryRows;

        expect(metadata, historyRows);
        expect(decoder.next, throwsStateError);
        decoder.dispose();
        restored.write(Uint8List.fromList('\r\nafter'.codeUnits));
        expect(plainText(restored), contains('after'));
      });
    });

    group('metadata', () {
      test('reports primary history rows after ready', () {
        final source = terminalWithHistory();
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);

        final rows = decoder.primaryHistoryRows;

        expect(rows, source.scrollbackRows);
      });

      test('reports no alternate history rows when absent', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        addTearDown(decoder.dispose);
        final restored = decoder.ready();
        addTearDown(restored.dispose);

        final rows = decoder.alternateHistoryRows;

        expect(rows, isNull);
      });

      test('reports whether continuation retention was requested', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(
          source.encodeSnapshot(),
          retainContinuation: true,
        );
        addTearDown(decoder.dispose);
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        final retained = decoder.retainContinuation;

        expect(retained, isTrue);
      });
    });

    group('sourceOffset', () {
      test('reports the first byte after the snapshot', () {
        final source = Terminal(cols: 8, rows: 2);
        addTearDown(source.dispose);
        final snapshot = source.encodeSnapshot();
        final decoder = SnapshotDecoder(
          Uint8List.fromList([...snapshot, 1, 2, 3]),
        );
        addTearDown(decoder.dispose);
        final restored = decoder.decode();
        addTearDown(restored.dispose);

        final offset = decoder.sourceOffset;

        expect(offset, snapshot.length);
      });

      test('rejects access after decoding fails', () {
        final decoder = SnapshotDecoder(Uint8List.fromList([1, 2, 3]));
        addTearDown(decoder.dispose);
        expect(decoder.decode, throwsA(isA<InvalidValueException>()));

        int read() => decoder.sourceOffset;

        expect(read, throwsStateError);
      });

      test('rejects access after disposal', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        decoder.dispose();

        int read() => decoder.sourceOffset;

        expect(read, throwsStateError);
      });
    });

    group('dispose', () {
      test('is idempotent', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        decoder.dispose();

        final dispose = decoder.dispose;

        expect(dispose, returnsNormally);
      });

      test('rejects decode after disposal', () {
        final source = Terminal(cols: 4, rows: 1);
        addTearDown(source.dispose);
        final decoder = SnapshotDecoder(source.encodeSnapshot());
        decoder.dispose();

        final decode = decoder.decode;

        expect(decode, throwsStateError);
      });
    });
  });
}
