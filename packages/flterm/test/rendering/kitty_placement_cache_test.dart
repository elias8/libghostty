@Tags(['ffi'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui'
    show Image, ImageDecoderCallback, Rect, Size, decodeImageFromPixels;

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/foundation/terminal_theme.dart';
import 'package:flterm/src/rendering/kitty_image_cache.dart';
import 'package:flterm/src/rendering/kitty_placement_cache.dart';
import 'package:flterm/src/rendering/paint_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('KittyPlacementCache', () {
    group('sync', () {
      late RenderState snapshot;
      const metrics = CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12);
      late Terminal terminal;
      late PaintState state;
      late KittyImageCache images;
      late KittyPlacementCache placements;
      late List<ImageDecoderCallback> callbacks;

      void writePlacedImage({
        int id = 11,
        int width = 1,
        int columns = 1,
        int? placementId,
      }) {
        final payload = base64Encode(
          List<int>.generate(width * 3, (index) => index.isEven ? 0xff : 0),
        );
        final placement = placementId == null ? '' : ',p=$placementId';
        terminal.write(
          utf8.encode(
            '\x1b_Gf=24,s=$width,v=1,a=T,i=$id$placement,c=$columns,r=1;'
            '$payload\x1b\\',
          ),
        );
      }

      void sync() => placements.sync(terminal, snapshot..update(terminal));

      void placeImage() {
        writePlacedImage();
        sync();
      }

      void placePair(int left, int right) {
        terminal.write(utf8.encode('\x1b[1;1H'));
        writePlacedImage(id: left, placementId: left);
        terminal.write(utf8.encode('\x1b[1;2H'));
        writePlacedImage(id: right, placementId: right);
        sync();
      }

      Future<Image> testImage() {
        final completer = Completer<Image>();
        decodeImageFromPixels(
          Uint8List.fromList([0xff, 0xff, 0xff, 0xff]),
          1,
          1,
          .rgba8888,
          completer.complete,
        );
        return completer.future;
      }

      setUp(() {
        snapshot = RenderState();
        terminal = Terminal(cols: 8, rows: 2)
          ..kittyImageStorageLimit = 1 << 20
          ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16);
        state = PaintState(TerminalTheme.dark(), metrics)
          ..cols = 8
          ..rows = 2;
        callbacks = [];
        images = KittyImageCache(
          onImageReady: () {},
          decodeImage: (_, _, _, _, callback) => callbacks.add(callback),
        );
        placements = KittyPlacementCache(state: state, images: images);
      });

      tearDown(() {
        images.dispose();
        snapshot.dispose();
        terminal.dispose();
      });

      test('orders placements by depth and then image id across layers', () {
        final payload = base64Encode([0xff, 0x00, 0x00]);
        for (final (id, z) in [
          (41, 0),
          (42, -1073741824),
          (43, -1073741825),
          (11, 0),
          (2, 0),
        ]) {
          terminal.write(
            utf8.encode(
              '\x1b_Gf=24,s=1,v=1,a=T,i=$id,c=1,r=1,z=$z;$payload\x1b\\',
            ),
          );
        }
        sync();

        expect(placements.snapshots.map((s) => s.imageId), [43, 42, 2, 11, 41]);
        expect(placements.range(.belowBackground), (0, 1));
        expect(placements.range(.belowText), (1, 2));
        expect(placements.range(.aboveText), (2, 5));

        placements.clear();
        for (final layer in ImageLayer.values) {
          expect(placements.range(layer), (0, 0));
        }
      });

      test('a one-cell placement stays aligned across view densities', () {
        placeImage();
        expect(placements.snapshots.single.dst.size, const Size(8, 16));

        state.devicePixelRatio = 2;
        placements.sync(terminal, snapshot);
        expect(placements.snapshots.single.dst.size, const Size(8, 16));
      });

      test('mirrors scale offsets and sizes independently in each axis', () {
        writePlacedImage();
        terminal.resize(cols: 8, rows: 2, cellWidthPx: 16, cellHeightPx: 24);
        terminal.write(
          utf8.encode(
            '\x1b[2;2H'
            '\x1b_Ga=T,f=24,s=1,v=1,i=12,C=1,c=2,r=1,X=4,Y=6;/wAA\x1b\\',
          ),
        );
        sync();
        final image = placements.snapshots.last;
        expect(image.imageId, 12);
        expect(image.dst, const Rect.fromLTRB(10, 20, 24, 32));
        expect(image.src, const Rect.fromLTWH(0, 0, 1, 1));
      });

      test('native pixels occupy the same fraction of an owner cell', () {
        terminal.write(
          utf8.encode('\x1b[1;1H\x1b_Ga=T,f=24,s=1,v=1,i=12,C=1;/wAA\x1b\\'),
        );
        sync();
        expect(placements.snapshots.single.dst.size, const Size(1, 1));

        terminal.resize(cols: 8, rows: 2, cellWidthPx: 16, cellHeightPx: 32);
        sync();
        expect(placements.snapshots.single.dst.size, const Size(0.5, 0.5));
        expect(placements.snapshots.single.src.size, const Size(1, 1));
      });

      test('refreshes destination geometry after a physical resize', () async {
        placeImage();
        callbacks.single(await testImage());
        sync();
        state.metrics = const CellMetrics(
          cellWidth: 16,
          cellHeight: 32,
          baseline: 24,
        );
        terminal.resize(cols: 8, rows: 2, cellWidthPx: 16, cellHeightPx: 32);
        sync();
        expect(placements.snapshots.single.dst.size, const Size(16, 32));
      });

      test('does not request another decode after a physical resize', () {
        placeImage();
        state.metrics = const CellMetrics(
          cellWidth: 16,
          cellHeight: 32,
          baseline: 24,
        );
        terminal.resize(cols: 8, rows: 2, cellWidthPx: 16, cellHeightPx: 32);
        sync();
        expect(callbacks, hasLength(1));
      });

      test('an offscreen placement reappears without a storage mutation', () {
        placeImage();
        final generation = KittyGraphics.of(terminal)!.generation;
        expect(placements.snapshots.single.imageId, 11);

        terminal.write(utf8.encode('\x1b[2;1H\n'));
        sync();
        expect(placements.snapshots, isEmpty);

        final hidden = KittyGraphics.of(terminal)!.placements().single;
        expect(hidden.imageId, 11);
        expect(hidden.renderInfo.viewportVisible, isFalse);
        expect(KittyGraphics.of(terminal)!.generation, generation);

        terminal.scrollToTop();
        expect(KittyGraphics.of(terminal)!.generation, generation);
        sync();
        expect(placements.snapshots.single.imageId, 11);
      });

      test('an empty storage can gain a placement after a geometry change', () {
        placeImage();
        terminal.write(utf8.encode('\x1b_Ga=d,d=A\x1b\\'));
        sync();
        expect(placements.snapshots, isEmpty);

        state.devicePixelRatio = 2;
        sync();
        expect(placements.snapshots, isEmpty);

        terminal.resize(cols: 8, rows: 2, cellWidthPx: 16, cellHeightPx: 32);
        writePlacedImage(id: 27);
        sync();
        expect(placements.snapshots.single.imageId, 27);
      });

      test('keeps an incomplete chunked transmission non-drawable', () async {
        terminal.write(
          utf8.encode(
            '\x1b_Ga=t,f=24,s=1,v=2,i=31,m=1;/wAA\x1b\\'
            '\x1b_Ga=p,i=31,c=1,r=1\x1b\\',
          ),
        );
        sync();
        expect(placements.snapshots, isEmpty);
        expect(callbacks, isEmpty);

        terminal.write(utf8.encode('\x1b_Gm=0;AP8A\x1b\\'));
        terminal.write(utf8.encode('\x1b_Ga=p,i=31,c=1,r=1\x1b\\'));
        sync();
        callbacks.single(await testImage());
        sync();

        expect(placements.snapshots, hasLength(1));
        expect(images.lookupById(31), isA<KittyImageReady>());
      });

      test(
        'retains a complete frame while compatible replacement decodes',
        () async {
          placeImage();
          callbacks.single(await testImage());

          terminal.write(utf8.encode('\x1b_Ga=d,d=I,i=11\x1b\\'));
          terminal.write(utf8.encode('\x1b[1;1H'));
          writePlacedImage(id: 12);
          sync();
          expect(placements.snapshots.single.imageId, 11);
          expect(images.lookupById(11), isA<KittyImageReady>());

          callbacks.last(await testImage());
          sync();
          expect(placements.snapshots.single.imageId, 12);
          expect(images.lookupById(11), isNull);
        },
      );

      test(
        'retains same-id pixels while compatible replacement decodes',
        () async {
          placeImage();
          callbacks.single(await testImage());
          sync();
          final original = placements.snapshots.single;

          terminal.write(utf8.encode('\x1b[1;1H'));
          placeImage();
          expect(placements.snapshots.single, same(original));

          callbacks.last(await testImage());
          sync();
          expect(
            placements.snapshots.single.imageGeneration,
            isNot(original.imageGeneration),
          );
        },
      );

      test(
        'does not pair stale pixels with same-id replacement geometry',
        () async {
          placeImage();
          callbacks.single(await testImage());
          sync();
          final original = placements.snapshots.single;

          writePlacedImage(width: 2, columns: 2);
          sync();

          final replacement = placements.snapshots.single;
          final staleImage = images.lookupById(11)! as KittyImageReady;
          expect(original.dst.width, metrics.cellWidth);
          expect(replacement.dst.width, 2 * metrics.cellWidth);
          expect(staleImage.generation, isNot(replacement.imageGeneration));

          callbacks.last(await testImage());
          sync();

          expect(placements.snapshots.single.dst.width, 2 * metrics.cellWidth);
        },
      );

      test(
        'retains compatible multi-image geometry when replacement ids reorder',
        () async {
          placePair(11, 12);
          callbacks[0](await testImage());
          callbacks[1](await testImage());
          sync();

          terminal.write(
            utf8.encode('\x1b_Ga=d,d=I,i=11\x1b\\\x1b_Ga=d,d=I,i=12\x1b\\'),
          );
          placePair(20, 10);

          expect(placements.snapshots.map((snapshot) => snapshot.imageId), [
            11,
            12,
          ]);
        },
      );
    });
  });
}
