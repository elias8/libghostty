import 'dart:convert';
import 'dart:typed_data';

import 'package:libghostty/libghostty.dart';
import 'package:test/test.dart';

import '../../helpers/setup.dart';

void main() {
  setUpAll(() => testEnvironment);

  group('Terminal', () {
    group('kittyImageStorageLimit', () {
      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
      });

      tearDown(() => terminal.dispose());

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

    group('kittyGraphics', () {
      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
        terminal.kittyImageStorageLimit = 1 << 20;
      });

      tearDown(() {
        terminal.dispose();
      });

      test('storage and images expire when the terminal changes', () {
        terminal.write(_transmitRedPixel());
        final storage = KittyGraphics.of(terminal)!;
        final image = storage.image(42)!;
        terminal.reset();
        expect(() => storage.generation, throwsStateError);
        expect(() => image.width, throwsStateError);
      });

      test('returns a handle when enabled at build time', () {
        expect(KittyGraphics.of(terminal), isNotNull);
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
          expect(() => image.compression, throwsStateError);
          expect(() => image.format, throwsStateError);
          expect(() => image.generation, throwsStateError);
          expect(() => image.id, throwsStateError);
          expect(() => image.number, throwsStateError);
          expect(() => image.width, throwsStateError);
          expect(() => image.height, throwsStateError);
          expect(() => image.copyPixelDataInto(destination), throwsStateError);
          expect(destination, [255, 0, 0]);
        },
      );

      group('image', () {
        test('returns null for an unknown id', () {
          expect(KittyGraphics.of(terminal)?.image(99999), isNull);
        });

        test('returns metadata after transmit APC', () {
          terminal.write(_transmitRedPixel());

          final image = KittyGraphics.of(terminal)?.image(42);
          expect(image, isNotNull);
          expect(image!.id, 42);
          expect(image.width, 1);
          expect(image.height, 1);
          expect(image.format, KittyImageFormat.rgb);
        });

        test('copies decoded RGB bytes', () {
          terminal.write(_transmitRedPixel(id: 7));
          final destination = Uint8List(3);

          final image = KittyGraphics.of(terminal)!.image(7)!;
          image.copyPixelDataInto(destination);

          expect(destination, [0xff, 0x00, 0x00]);
        });

        test('returns the copied RGB byte count', () {
          terminal.write(_transmitRedPixel(id: 8));
          final destination = Uint8List.fromList([1, 1, 1, 1]);

          final written = KittyGraphics.of(terminal)!
              .image(8)!
              .copyPixelDataInto(destination);

          expect(written, 3);
        });

        test('keeps copied RGB bytes stable after terminal mutation', () {
          terminal.write(_transmitRedPixel(id: 8));
          final destination = Uint8List(3);
          KittyGraphics.of(terminal)!.image(8)!.copyPixelDataInto(destination);

          terminal.write(_transmitRedPixel(id: 9));

          expect(destination, [0xff, 0x00, 0x00]);
        });

        test('rejects insufficient pixel destination storage', () {
          terminal.write(_transmitRedPixel(id: 9));
          final image = KittyGraphics.of(terminal)!.image(9)!;
          final destination = Uint8List.fromList([1, 2]);

          expect(() => image.copyPixelDataInto(destination), throwsRangeError);
          expect(destination, [1, 2]);
        });
      });

      group('setApcBufferLimit', () {
        test('rejects oversized payloads', () {
          terminal.setApcBufferLimit(1);

          terminal.write(_transmitRedPixel(id: 8));

          expect(KittyGraphics.of(terminal)!.image(8), isNull);
        });

        test('restores default limit when cleared', () {
          terminal.setApcBufferLimit(1);
          terminal.setApcBufferLimit(null);

          terminal.write(_transmitRedPixel(id: 9));

          expect(KittyGraphics.of(terminal)!.image(9), isNotNull);
        });
      });

      group('setKittyApcBufferLimit', () {
        test('rejects oversized payloads', () {
          terminal.setKittyApcBufferLimit(1);

          terminal.write(_transmitRedPixel(id: 10));

          expect(KittyGraphics.of(terminal)!.image(10), isNull);
        });

        test('restores default limit when cleared', () {
          terminal.setKittyApcBufferLimit(1);
          terminal.setKittyApcBufferLimit(null);

          terminal.write(_transmitRedPixel(id: 11));

          expect(KittyGraphics.of(terminal)!.image(11), isNotNull);
        });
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

      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
        terminal.kittyImageStorageLimit = 1 << 20;
      });

      tearDown(() {
        terminal.dispose();
        LibGhostty.clearPngDecoder();
      });

      test('rejects mismatched pixel dimensions before installation', () {
        LibGhostty.setPngDecoder(
          (_) => DecodedImage(width: 2, height: 1, rgba: Uint8List(4)),
        );
        terminal.write(transmitPng(55, payload: twoPixelPng));
        expect(KittyGraphics.of(terminal)!.image(55), isNull);
      });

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
        expect(image.copyPixelDataInto(Uint8List(8)), 8);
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

      test('rejects payload when callback returns short RGBA data', () {
        LibGhostty.setPngDecoder(
          (_) => DecodedImage(width: 1, height: 1, rgba: Uint8List(3)),
        );

        terminal.write(transmitPng(59));

        expect(KittyGraphics.of(terminal)!.image(59), isNull);
      });

      test('rejects payload when callback returns oversized RGBA data', () {
        LibGhostty.setPngDecoder(
          (_) => DecodedImage(width: 1, height: 1, rgba: Uint8List(5)),
        );

        terminal.write(transmitPng(60));

        expect(KittyGraphics.of(terminal)!.image(60), isNull);
      });

      test('rejects payload with mismatched dimensions', () {
        LibGhostty.setPngDecoder(
          (_) => DecodedImage(width: 2, height: 1, rgba: Uint8List(4)),
        );

        terminal.write(transmitPng(61, payload: twoPixelPng));

        expect(KittyGraphics.of(terminal)!.image(61), isNull);
      });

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

  group('KittyGraphics', () {
    group('placements', () {
      late Terminal terminal;

      setUp(() {
        terminal = Terminal(cols: 80, rows: 24);
        terminal.kittyImageStorageLimit = 1 << 20;
      });

      tearDown(() {
        terminal.dispose();
      });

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
        final snapshot = (
          imageId: placement.imageId,
          placementId: placement.placementId,
          isVirtual: placement.isVirtual,
          xOffset: placement.xOffset,
          yOffset: placement.yOffset,
          sourceX: placement.sourceX,
          sourceY: placement.sourceY,
          sourceWidth: placement.sourceWidth,
          sourceHeight: placement.sourceHeight,
          columns: placement.columns,
          rows: placement.rows,
          z: placement.z,
          renderInfo: placement.renderInfo,
        );

        terminal.resize(cols: 80, rows: 24, cellWidthPx: 20, cellHeightPx: 40);

        expect((
          imageId: placement.imageId,
          placementId: placement.placementId,
          isVirtual: placement.isVirtual,
          xOffset: placement.xOffset,
          yOffset: placement.yOffset,
          sourceX: placement.sourceX,
          sourceY: placement.sourceY,
          sourceWidth: placement.sourceWidth,
          sourceHeight: placement.sourceHeight,
          columns: placement.columns,
          rows: placement.rows,
          z: placement.z,
          renderInfo: placement.renderInfo,
        ), snapshot);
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
}

Uint8List _transmitRedPixel({int id = 42}) {
  return Uint8List.fromList(
    '\x1b_Gf=24,s=1,v=1,a=t,i=$id;/wAA\x1b\\'.codeUnits,
  );
}
