@Tags(['ffi'])
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui'
    show
        Canvas,
        Image,
        ImageDecoderCallback,
        Paint,
        PictureRecorder,
        Rect,
        Size,
        decodeImageFromPixels;

import 'package:flterm/src/foundation/cell_metrics.dart';
import 'package:flterm/src/foundation/terminal_theme.dart';
import 'package:flterm/src/rendering/kitty_image_cache.dart';
import 'package:flterm/src/rendering/kitty_placement_cache.dart';
import 'package:flterm/src/rendering/paint_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libghostty/libghostty.dart';

const _id = 11;
const _placement = 19;
const _blackPixel = 0x000000ff;
const _redPixel = 0xff0000ff;
const _bluePixel = 0x0000ffff;
const _enter = '\x1b[?1049h';
const _leave = '\x1b[?1049l';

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

      Future<Image> testImage([int gray = 0xff]) {
        final completer = Completer<Image>();
        decodeImageFromPixels(
          Uint8List.fromList([gray, gray, gray, 0xff]),
          1,
          1,
          .rgba8888,
          completer.complete,
        );
        return completer.future;
      }

      Future<List<int>> samples() async {
        final recorder = PictureRecorder();
        placements.paint(Canvas(recorder), placements.snapshots);
        final picture = recorder.endRecording();
        try {
          final frame = await picture.toImage(64, 32);
          try {
            final pixels = (await frame.toByteData())!;
            return [
              for (final x in [4, 12]) pixels.getUint32((8 * 64 + x) * 4),
            ];
          } finally {
            frame.dispose();
          }
        } finally {
          picture.dispose();
        }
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
        'a second replacement before paint keeps the displayed image',
        () async {
          void replace() {
            terminal.write(utf8.encode('\x1b[1;1H'));
            placeImage();
          }

          placeImage();
          final first = await testImage();
          callbacks.single(first);
          sync();
          expect((await samples()).first, 0xffffffff);
          replace();
          expect((await samples()).first, 0xffffffff);
          callbacks[1](await testImage(0x80));
          // A third transmission arrives before the gray frame is presented.
          replace();
          expect((await samples()).first, 0xffffffff);
          callbacks[2](await testImage(0));
          sync();
          expect((await samples()).first, _blackPixel);
          expect(first.debugGetOpenHandleStackTraces(), isEmpty);
        },
      );

      test(
        'keeps both prior pixels until the compatible frame is ready',
        () async {
          placePair(11, 12);
          final first = await testImage();
          callbacks[0](first);
          callbacks[1](await testImage());
          sync();
          final frame = await samples();
          expect(frame, [0xffffffff, 0xffffffff]);

          placePair(11, 12);
          callbacks[2](await testImage(0));
          sync();
          expect(await samples(), frame);

          callbacks[3](await testImage(0));
          sync();
          expect(await samples(), [_blackPixel, _blackPixel]);
          expect(first.debugGetOpenHandleStackTraces(), isEmpty);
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

    group('screen transitions', () {
      late Terminal terminal;
      late _Reader reader;

      setUp(() {
        terminal = Terminal(cols: 8, rows: 2)
          ..kittyImageStorageLimit = 1 << 20
          ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16);
        addTearDown(terminal.dispose);
        reader = _Reader();
        addTearDown(reader.images.dispose);
        addTearDown(reader.frame.dispose);
      });

      Future<_CorePlacement> paintPrimary() async {
        _writeImage(terminal, blue: false);
        final placement = _corePlacement(terminal);
        expect(terminal.activeScreen, TerminalScreen.primary);
        reader.sync(terminal);
        expect(reader.pending, hasLength(1));
        await reader.complete();
        reader.sync(terminal);
        expect(await reader.pixel(), _redPixel);
        return placement;
      }

      for (final paintAlternate in [false, true]) {
        test(
          paintAlternate
              ? 'restores the image after painting an empty alternate screen'
              : 'keeps the image when the alternate screen is never painted',
          () async {
            final primary = await paintPrimary();
            terminal.write(utf8.encode(_enter));
            expect(terminal.activeScreen, TerminalScreen.alternate);
            final emptyAlt = KittyGraphics.of(terminal)!;
            expect(emptyAlt.placements(), isEmpty);
            expect(emptyAlt.image(_id), isNull);
            if (paintAlternate) {
              reader.sync(terminal);
              expect(await reader.pixel(), _blackPixel);
            }

            terminal.write(utf8.encode(_leave));
            expect(terminal.activeScreen, TerminalScreen.primary);
            expect(_corePlacement(terminal), primary);
            reader.sync(terminal);
            if (paintAlternate && reader.pending.isNotEmpty) {
              await reader.complete();
              reader.sync(terminal);
            }
            expect(reader.pending, isEmpty);
            expect(await reader.pixel(), _redPixel);
          },
        );
      }

      test(
        'does not paint the other screen during a same-geometry decode',
        () async {
          final primary = await paintPrimary();
          terminal.write(utf8.encode(_enter));
          _writeImage(terminal, blue: true);
          final alternate = _corePlacement(terminal);
          expect(terminal.activeScreen, TerminalScreen.alternate);
          expect(alternate.placement, primary.placement);
          expect(alternate.imageGeneration, isNot(primary.imageGeneration));
          expect(alternate.storageGeneration, isNot(primary.storageGeneration));
          reader.sync(terminal);
          expect(reader.pending, hasLength(1));
          expect(await reader.pixel(), _blackPixel);
          await reader.complete();
          reader.sync(terminal);
          expect(await reader.pixel(), _bluePixel);

          terminal.write(utf8.encode(_leave));
          expect(terminal.activeScreen, TerminalScreen.primary);
          expect(_corePlacement(terminal), primary);
          reader.sync(terminal);
          expect(await reader.pixel(), anyOf(_redPixel, _blackPixel));
          if (reader.pending.isNotEmpty) await reader.complete();
          reader.sync(terminal);
          expect(await reader.pixel(), _redPixel);
        },
      );

      test(
        'does not paint the prior terminal when the reader rebinds',
        () async {
          final original = await paintPrimary();
          final replacement = Terminal(cols: 8, rows: 2)
            ..kittyImageStorageLimit = 1 << 20
            ..resize(cols: 8, rows: 2, cellWidthPx: 8, cellHeightPx: 16);
          addTearDown(replacement.dispose);
          _writeImage(replacement, blue: true);
          final next = _corePlacement(replacement);
          expect(replacement.activeScreen, TerminalScreen.primary);
          expect(next.placement, original.placement);
          expect(next.imageGeneration, isNot(original.imageGeneration));

          reader.sync(replacement);
          expect(reader.pending, hasLength(1));
          expect(await reader.pixel(), _blackPixel);
          await reader.complete();
          reader.sync(replacement);
          expect(await reader.pixel(), _bluePixel);
        },
      );

      test(
        'a late alternate decode cannot enter the restored primary frame',
        () async {
          final primary = await paintPrimary();
          terminal.write(utf8.encode(_enter));
          _writeImage(terminal, blue: true);
          final alternate = _corePlacement(terminal);
          expect(alternate.imageGeneration, isNot(primary.imageGeneration));
          reader.sync(terminal);
          expect(reader.pending, hasLength(1));

          terminal.write(utf8.encode(_leave));
          expect(_corePlacement(terminal), primary);
          reader.sync(terminal);
          await reader.complete();
          reader.sync(terminal);
          expect(await reader.pixel(), isNot(_bluePixel));
          if (reader.pending.isNotEmpty) await reader.complete();
          reader.sync(terminal);
          expect(await reader.pixel(), _redPixel);
          expect(reader.pending, isEmpty);
        },
      );
    });
  });
}

void _writeImage(Terminal terminal, {required bool blue}) {
  final payload = base64Encode(blue ? [0, 0, 255, 255] : [255, 0, 0]);
  final format = blue ? 32 : 24;
  terminal.write(
    utf8.encode(
      '\x1b[1;1H\x1b_Ga=T,f=$format,s=1,v=1,i=$_id,p=$_placement,'
      'c=1,r=1,C=1,z=0;$payload\x1b\\',
    ),
  );
}

typedef _CorePlacement = ({
  int storageGeneration,
  int imageGeneration,
  KittyPlacement placement,
});

_CorePlacement _corePlacement(Terminal terminal) {
  final graphics = KittyGraphics.of(terminal)!;
  final placement = graphics.placements().single;
  expect(placement.imageId, _id);
  expect(placement.placementId, _placement);
  expect(placement.renderInfo.viewportVisible, isTrue);
  final image = graphics.image(_id)!;
  return (
    storageGeneration: graphics.generation,
    imageGeneration: image.generation,
    placement: placement,
  );
}

final class _Reader() {
  final frame = RenderState();
  final pending = Queue<Future<void> Function()>();
  late final images = KittyImageCache(
    onImageReady: () {},
    decodeImage: (pixels, width, height, format, callback) {
      pending.add(() async {
        final decoded = Completer<Image>();
        decodeImageFromPixels(pixels, width, height, format, decoded.complete);
        callback(await decoded.future);
      });
    },
  );
  late final placements = KittyPlacementCache(
    state:
        PaintState(
            TerminalTheme.dark(),
            const CellMetrics(cellWidth: 8, cellHeight: 16, baseline: 12),
          )
          ..cols = 8
          ..rows = 2,
    images: images,
  );

  Future<void> complete() => pending.removeFirst()();

  void sync(Terminal terminal) {
    placements.sync(terminal, frame..update(terminal));
  }

  Future<int> pixel() async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawRect(const Rect.fromLTWH(0, 0, 64, 32), Paint());
    placements.paintLayer(canvas, ImageLayer.aboveText);
    final picture = recorder.endRecording();
    try {
      final rendered = await picture.toImage(64, 32);
      try {
        final bytes = (await rendered.toByteData())!;
        return bytes.getUint32((8 * 64 + 4) * 4);
      } finally {
        rendered.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}
