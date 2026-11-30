import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/bitmap_tile_image_cache.dart';
import 'package:anicel/src/ui/canvas/tile_picture_budget.dart';

BitmapTile _gradientTile({required TileCoord coord, int size = 4}) {
  final pixels = Uint8List(size * size * BitmapTile.bytesPerPixel);
  for (var y = 0; y < size; y += 1) {
    for (var x = 0; x < size; x += 1) {
      final offset = (y * size + x) * 4;
      pixels[offset] = (x * 60) % 256;
      pixels[offset + 1] = (y * 60) % 256;
      pixels[offset + 2] = 200;
      // Mix fully transparent, translucent, and opaque alphas so the
      // premultiply conversion is exercised on all three ranges.
      pixels[offset + 3] = x == 0 && y == 0
          ? 0
          : (x == 1 ? 128 : (y == 1 ? 77 : 255));
    }
  }
  return BitmapTile(size: size, pixels: pixels);
}

Future<Uint8List> _paintPixels(
  BitmapSurfacePainter painter, {
  required int width,
  required int height,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  painter.paint(canvas, Size(width.toDouble(), height.toDouble()));
  final image = await recorder.endRecording().toImage(width, height);
  final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return byteData!.buffer.asUint8List();
}

void main() {
  group('BitmapTileImageCache', () {
    test('decodes a tile image once and reuses it by identity', () async {
      final cache = BitmapTileImageCache();
      final tile = _gradientTile(coord: TileCoord(x: 0, y: 0));

      final first = cache.pictureFor(tile);
      cache.pictureFor(tile);
      final second = cache.heldFor(tile);

      expect(identical(first, second), isTrue);
      expect(first.image.width, tile.size);
      expect(first.image.height, tile.size);
    });

    test('🚨the screen standing again in a context made anew lets go of '
        'every picture held, and a tile asked again is pictured again', () {
      addTearDown(LostScreen.debugForget);
      final cache = BitmapTileImageCache();
      final tile = _gradientTile(coord: TileCoord(x: 0, y: 0));
      final other = _gradientTile(coord: TileCoord(x: 1, y: 0));
      final first = cache.pictureFor(tile);
      cache.pictureFor(other);
      expect(cache.heldFor(tile), same(first), reason: 'premise: held');

      LostScreen.debugStandAgain((
        reason: 0x300E,
        seenAt: DateTime(2026, 11, 26, 9, 15),
        by: ScreenGoneBy.engine,
      ));

      expect(cache.heldFor(tile), isNull, reason: 'made in what went');
      expect(cache.heldFor(other), isNull, reason: 'every one of them');
      final again = cache.pictureFor(tile);
      expect(again, isNot(same(first)));
      expect(cache.heldFor(tile), same(again), reason: 'and kept as before');
    });

    // 🗣️uniform-tiles-take-a-pool-slot-each (관제 2026-11-16): a tile of
    // one colour holds its colour's block, and the block is its picture's
    // key — as the engine's tile ledger keys its slot.
    test('🚨the tiles of one colour are one picture, made once — a twin of '
        'bytes of its own another', () {
      final cache = BitmapTileImageCache();
      final white = BitmapTile.ofOneColour(size: 4, word: 0xFFFFFFFF);
      final again = BitmapTile.ofOneColour(size: 4, word: 0xFFFFFFFF);

      final picture = cache.pictureFor(white);

      expect(cache.heldFor(again), same(picture));
      expect(cache.pictureFor(again), same(picture));
      expect(cache.pictured.alive(), hasLength(1));
      final tile = _gradientTile(coord: TileCoord(x: 0, y: 0));
      final twin = BitmapTile(size: tile.size, pixels: tile.pixels);
      expect(cache.pictureFor(twin), isNot(same(cache.pictureFor(tile))));
    });

    test("a colour's picture is let go through whichever tile of it", () {
      final cache = BitmapTileImageCache();
      final white = BitmapTile.ofOneColour(size: 4, word: 0xFFFFFFFF);
      final again = BitmapTile.ofOneColour(size: 4, word: 0xFFFFFFFF);
      cache.pictureFor(white);

      cache.releasePicture(again);

      expect(cache.heldFor(white), isNull);
    });

    test("🚨a colour's picture stays while a tile of it is shown, whichever, "
        'and goes once none is', () {
      final cache = BitmapTileImageCache();
      final budget = TilePictureBudget(cache: cache)..byteBudget = 0;
      final shown = BitmapTile.ofOneColour(size: 4, word: 0xFF102030);
      final pictured = BitmapTile.ofOneColour(size: 4, word: 0xFF102030);
      cache.pictureFor(pictured);

      budget.paintBegan('canvas');
      budget.shown('canvas', shown);

      expect(budget.letGo(), 0, reason: 'shown, through another tile of it');
      expect(cache.heldFor(pictured), isNotNull);
      for (var paint = 0; paint < TilePictureBudget.recentPaints; paint++) {
        budget.paintBegan('another canvas');
      }
      expect(budget.letGo(), 1);
      expect(cache.heldFor(shown), isNull);
    });

    test(
      'a tile pictured before the paint paints the pixels of one pictured '
      'inside it',
      () async {
        final tile = _gradientTile(coord: TileCoord(x: 0, y: 0));
        final surface = BitmapSurface(
          canvasSize: const CanvasSize(width: 4, height: 4),
          tileSize: 4,
          tiles: {TileCoord(x: 0, y: 0): tile},
        );

        // A fresh cache holds no picture: the paint makes it, inside the
        // call. ↩️Until 2026-09-17 this was the per-pixel fallback.
        final coldPixels = await _paintPixels(
          BitmapSurfacePainter(
            surface: surface,
            showTransparentBackground: false,
            tileImageCache: BitmapTileImageCache(),
          ),
          width: 4,
          height: 4,
        );

        // Pictured first, then painted through the same cache.
        final cache = BitmapTileImageCache();
        cache.pictureFor(tile);
        final warmPixels = await _paintPixels(
          BitmapSurfacePainter(
            surface: surface,
            showTransparentBackground: false,
            tileImageCache: cache,
          ),
          width: 4,
          height: 4,
        );

        expect(warmPixels, coldPixels);
      },
    );
  });
}
