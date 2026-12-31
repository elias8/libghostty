import 'dart:convert';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  late Terminal terminal;

  setUp(() {
    terminal = Terminal(cols: 80, rows: 24);
    addTearDown(terminal.dispose);
    terminal.kittyImageStorageLimit = 1 << 20;
  });

  group('Terminal', () {
    group('kittyImageStorageLimit', () {
      test('image storage takes a 64-bit limit even on Wasm', () {
        expect(() => terminal.kittyImageStorageLimit = -1, throwsRangeError);
        terminal.kittyImageStorageLimit = 0x100000000;
        expect(
          terminal.kittyImageStorageLimit,
          isBrowser ? 0xffffffff : anyOf(0xffffffff, 0x100000000),
        );
        if (isBrowser) {
          terminal.kittyImageStorageLimit = double.maxFinite.toInt();
          expect(terminal.kittyImageStorageLimit, 0xffffffff);
        }
        terminal.kittyImageStorageLimit = null;
        expect(terminal.kittyImageStorageLimit, 10000000);
      });
    });

    group('tickKittyAnimations', () {
      test('advances playback only on the owner clock', () async {
        Duration? tick(int ms) =>
            terminal.tickKittyAnimations(Duration(milliseconds: ms));
        expect(tick(0), isNull);
        expect(() => tick(-1), throwsRangeError);
        terminal.write(
          utf8.encode(
            '\x1b_Ga=T,f=32,i=1,s=1,v=1,c=1,r=1;/wAA/w==\x1b\\'
            '\x1b_Ga=f,f=32,i=1,s=1,v=1,z=40;AAD//w==\x1b\\'
            '\x1b_Ga=a,i=1,r=1,z=30\x1b\\'
            '\x1b_Ga=a,i=1,s=3\x1b\\',
          ),
        );
        var notifications = 0;
        terminal.addListener(() => notifications++);
        final storage = KittyGraphics.of(terminal)!;
        final original = storage.image(1)!;
        final cell = GridRef.at(terminal, const Position(row: 0, col: 0));
        final content = cell.content;
        final generation = original.generation;
        expect(tick(1000), const Duration(milliseconds: 1030));
        expect(() => original.width, throwsStateError);
        expect(storage.image(1)!.generation, generation);
        expect(cell.content, content);
        expect(tick(1010), const Duration(milliseconds: 1030));
        await Future<void>.value();
        expect(notifications, 0);
        expect(tick(1030), const Duration(milliseconds: 1070));
        await Future<void>.value();
        expect(notifications, 1);
        expect(cell.content, content);
        final next = storage.image(1)!;
        expect(next.generation, isNot(generation));
        expect(next.expectedByteLength, 4);
        final pixel = Uint8List(next.expectedByteLength);
        next.copyPixelDataInto(pixel);
        expect(pixel, [0, 0, 255, 255]);
        terminal.write(utf8.encode('\x1b_Ga=a,i=1,s=1\x1b\\'));
        expect(tick(1100), isNull);
      });
    });

    test('setApcBufferLimit rejects oversized APCs until cleared', () {
      final payload = _transmitRedPixel();
      terminal.setApcBufferLimit(1);
      terminal.write(payload);
      expect(KittyGraphics.of(terminal)!.image(42), isNull);

      terminal.setApcBufferLimit(null);
      terminal.write(payload);
      expect(KittyGraphics.of(terminal)!.image(42), isNotNull);
    });

    test('setKittyApcBufferLimit rejects oversized APCs until cleared', () {
      final payload = _transmitRedPixel();
      terminal.setKittyApcBufferLimit(1);
      terminal.write(payload);
      expect(KittyGraphics.of(terminal)!.image(42), isNull);

      terminal.setKittyApcBufferLimit(null);
      terminal.write(payload);
      expect(KittyGraphics.of(terminal)!.image(42), isNotNull);
    });
  });

  group('KittyGraphics', () {
    group('of', () {
      test('storage and images expire when the terminal changes', () {
        terminal.write(_transmitRedPixel());
        final storage = KittyGraphics.of(terminal)!;
        final image = storage.image(42)!;
        terminal.reset();
        expect(() => storage.generation, throwsStateError);
        expect(() => image.width, throwsStateError);
      });

      test(
        'rejects borrowed storage and image reads after terminal disposal',
        () {
          terminal.write(_transmitRedPixel());
          final graphics = KittyGraphics.of(terminal)!;
          final image = graphics.image(42)!;
          expect(image.width, 1);
          final destination = Uint8List(3);
          expect(image.copyPixelDataInto(destination), 3);
          expect(destination, [255, 0, 0]);

          terminal.dispose();

          expect(() => graphics.generation, throwsStateError);
          expect(() => graphics.image(42), throwsStateError);
          expect(graphics.placements, throwsStateError);
          expect(() => image.width, throwsStateError);
          expect(() => image.copyPixelDataInto(destination), throwsStateError);
          expect(destination, [255, 0, 0]);
        },
      );
    });

    group('image', () {
      test('returns null for an unknown id', () {
        expect(KittyGraphics.of(terminal)!.image(99999), isNull);
      });

      test('rejects IDs that would wrap to a stored image', () {
        terminal.write(_transmitRedPixel());
        final graphics = KittyGraphics.of(terminal)!;
        expect(() => graphics.image(42 - 0x100000000), throwsRangeError);
        expect(() => graphics.image(42 + 0x100000000), throwsRangeError);
        expect(graphics.image(42)?.id, 42);
      });

      test('returns metadata after transmit APC', () {
        terminal.write(_transmitRedPixel());

        final image = KittyGraphics.of(terminal)?.image(42);
        expect(image, isNotNull);
        expect(image!.id, 42);
        expect(image.width, 1);
        expect(image.height, 1);
        expect(image.format, KittyImageFormat.rgb);
        expect(image.expectedByteLength, 3);
      });
    });

    group('placements', () {
      test('returns empty list when no placements exist', () {
        expect(KittyGraphics.of(terminal)?.placements(), isEmpty);
      });

      test('filters placements by image layer', () {
        for (final (id, z) in [(1, -1073741825), (2, -1), (3, 0)]) {
          terminal.write(
            Uint8List.fromList(
              '\x1b_Gf=24,s=1,v=1,a=T,i=$id,z=$z;/wAA\x1b\\'.codeUnits,
            ),
          );
        }
        final graphics = KittyGraphics.of(terminal)!;
        expect(
          graphics.placements().map((p) => p.imageId),
          unorderedEquals([1, 2, 3]),
        );
        for (final (layer, id) in [
          (ImageLayer.belowBackground, 1),
          (ImageLayer.belowText, 2),
          (ImageLayer.aboveText, 3),
        ]) {
          expect(graphics.placements(layer: layer).map((p) => p.imageId), [id]);
        }
      });

      test('captures placement emitted by transmit and display APC', () {
        terminal.write(
          Uint8List.fromList(
            '\x1b_Gf=24,s=1,v=1,a=T,i=11,c=2,r=1;/wAA\x1b\\'.codeUnits,
          ),
        );

        final placements = KittyGraphics.of(terminal)!.placements();
        expect(placements, hasLength(1));
        final p = placements.single;
        expect(p.imageId, 11);
        expect(p.isVirtual, isFalse);
        expect(p.renderInfo.viewportVisible, isTrue);
        expect(p.renderInfo.viewportCol, 0);
        expect(p.renderInfo.viewportRow, 0);
        expect(p.renderInfo.gridCols, 2);
        expect(p.renderInfo.gridRows, 1);
        expect(p.renderInfo.sourceWidth, 1);
        expect(p.renderInfo.sourceHeight, 1);
      });

      test('keeps a placement snapshot stable after terminal mutation', () {
        terminal.resize(cols: 80, rows: 24, cellWidthPx: 10, cellHeightPx: 20);
        terminal.write(
          Uint8List.fromList(
            '\x1b_Gf=24,s=1,v=1,a=T,i=12,c=2,r=1;/wAA\x1b\\'.codeUnits,
          ),
        );
        final placement = KittyGraphics.of(terminal)!.placements().single;
        terminal.resize(cols: 80, rows: 24, cellWidthPx: 20, cellHeightPx: 40);

        expect(placement.renderInfo.pixelWidth, 20);
        expect(placement.renderInfo.pixelHeight, 20);
        final resized = KittyGraphics.of(terminal)!.placements().single;
        expect(resized.renderInfo.pixelWidth, 40);
        expect(resized.renderInfo.pixelHeight, 40);
      });

      test(
        'reports a negative viewport row for a partially scrolled placement',
        () {
          final scrolled = Terminal(cols: 80, rows: 5);
          addTearDown(scrolled.dispose);
          scrolled.kittyImageStorageLimit = 1 << 20;
          scrolled.resize(cols: 80, rows: 5, cellWidthPx: 10, cellHeightPx: 20);
          scrolled.write(
            Uint8List.fromList(
              '\x1b_Ga=t,t=d,f=24,i=13,s=1,v=2;////////\x1b\\'
                      '\x1b_Ga=p,i=13,p=1,c=1,r=4,C=1;\x1b\\'
                  .codeUnits,
            ),
          );
          scrolled.write(Uint8List.fromList('\n\n\n\n\n\n'.codeUnits));

          final placement = KittyGraphics.of(scrolled)!.placements().single;

          expect(
            (
              placement.renderInfo.viewportVisible,
              placement.renderInfo.viewportRow,
            ),
            (true, -2),
          );
        },
      );

      test('sizes the destination from the clipped source rectangle', () {
        terminal.resize(cols: 80, rows: 24, cellWidthPx: 10, cellHeightPx: 20);
        final payload = base64Encode(Uint8List(64));
        terminal.write(
          Uint8List.fromList(
            '\x1b_Ga=t,t=d,f=32,i=14,s=4,v=4;$payload\x1b\\'.codeUnits,
          ),
        );
        terminal.write(
          Uint8List.fromList(
            '\x1b_Ga=p,i=14,p=1,x=3,y=3,w=10,h=10;\x1b\\'.codeUnits,
          ),
        );

        final renderInfo = KittyGraphics.of(terminal)!
            .placements()
            .single
            .renderInfo;

        expect(
          (
            renderInfo.pixelWidth,
            renderInfo.pixelHeight,
            renderInfo.sourceX,
            renderInfo.sourceY,
            renderInfo.sourceWidth,
            renderInfo.sourceHeight,
          ),
          (1, 1, 3, 3, 1, 1),
        );
      });
    });
  });

  group('KittyImage', () {
    group('copyPixelDataInto', () {
      test(
        'copies only the image bytes and keeps them across replacements',
        () {
          terminal.write(_transmitRedPixel(id: 8));
          final first = Uint8List.fromList([1, 1, 1, 37]);
          final image = KittyGraphics.of(terminal)!.image(8)!;
          expect(image.copyPixelDataInto(first), 3);
          expect(first, [255, 0, 0, 37]);

          terminal.write(utf8.encode('\x1b_Gf=24,s=1,v=1,a=t,i=8;AAD/\x1b\\'));
          final second = Uint8List(3);
          final replacement = KittyGraphics.of(terminal)!.image(8)!;
          expect(replacement.copyPixelDataInto(second), 3);
          expect(second, [0, 0, 255]);
          expect(first, [255, 0, 0, 37]);
        },
      );

      test('rejects insufficient pixel destination storage', () {
        terminal.write(_transmitRedPixel(id: 9));
        final image = KittyGraphics.of(terminal)!.image(9)!;
        final destination = Uint8List.fromList([1, 2]);

        expect(() => image.copyPixelDataInto(destination), throwsRangeError);
        expect(destination, [1, 2]);
      });
    });
  });

  group('LibGhostty', () {
    group('setPngDecoder', () {
      const onePixelPng =
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==';
      const twoPixelPng =
          'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4z8DwHwQBEPgD/U6VwW8AAAAASUVORK5CYII=';

      Uint8List transmitPng(int id, {String payload = onePixelPng}) =>
          Uint8List.fromList('\x1b_Gf=100,a=t,i=$id;$payload\x1b\\'.codeUnits);

      tearDown(LibGhostty.clearPngDecoder);

      test('uses callback result for PNG payload', () {
        final pngBytesSeen = <Uint8List>[];
        LibGhostty.setPngDecoder((bytes) {
          pngBytesSeen.add(Uint8List.fromList(bytes));
          return DecodedImage(
            width: 2,
            height: 1,
            rgba: Uint8List.fromList([
              0xff,
              0x00,
              0x00,
              0xff,
              0x00,
              0xff,
              0x00,
              0xff,
            ]),
          );
        });

        terminal.write(transmitPng(55, payload: twoPixelPng));

        expect(pngBytesSeen, [base64Decode(twoPixelPng)]);
        final image = KittyGraphics.of(terminal)!.image(55);
        expect(image, isNotNull);
        expect(image!.width, 2);
        expect(image.height, 1);
        expect(image.format, KittyImageFormat.rgba);
        final pixels = Uint8List(8);
        expect(image.copyPixelDataInto(pixels), 8);
        expect(pixels, [255, 0, 0, 255, 0, 255, 0, 255]);
      });

      test('setting a new decoder replaces the previous callback', () {
        var ownerCalls = 0;
        var replacementCalls = 0;
        LibGhostty.setPngDecoder((_) {
          ownerCalls++;
          return null;
        });
        LibGhostty.setPngDecoder((_) {
          replacementCalls++;
          return null;
        });

        terminal.write(transmitPng(55));
        expect(ownerCalls, 0);
        expect(replacementCalls, 1);
      });

      test('rejects payload when callback returns null', () {
        LibGhostty.setPngDecoder((_) => null);

        terminal.write(transmitPng(56));

        expect(KittyGraphics.of(terminal)!.image(56), isNull);
      });

      test('rejects payload when callback throws', () {
        LibGhostty.setPngDecoder((_) {
          throw StateError('decoder failed');
        });

        terminal.write(transmitPng(58));

        expect(KittyGraphics.of(terminal)!.image(58), isNull);
      });

      for (final (description, width, byteLength, payload) in [
        ('short RGBA data', 1, 3, onePixelPng),
        ('oversized RGBA data', 1, 5, onePixelPng),
        ('RGBA data inconsistent with decoded dimensions', 2, 4, twoPixelPng),
      ]) {
        test('rejects $description', () {
          var calls = 0;
          LibGhostty.setPngDecoder((_) {
            calls++;
            return DecodedImage(
              width: width,
              height: 1,
              rgba: Uint8List(byteLength),
            );
          });

          terminal.write(transmitPng(55, payload: payload));

          expect(calls, 1);
          expect(KittyGraphics.of(terminal)!.image(55), isNull);
        });
      }

      test('clearPngDecoder stops routing to callback', () {
        var called = 0;
        LibGhostty.setPngDecoder((_) {
          called++;
          return DecodedImage(width: 1, height: 1, rgba: Uint8List(4));
        });
        LibGhostty.clearPngDecoder();

        terminal.write(transmitPng(57));
        expect(called, 0);
        expect(KittyGraphics.of(terminal)!.image(57), isNull);
      });
    });
  });
}

Uint8List _transmitRedPixel({int id = 42}) {
  return Uint8List.fromList(
    '\x1b_Gf=24,s=1,v=1,a=t,i=$id;/wAA\x1b\\'.codeUnits,
  );
}
