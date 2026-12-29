import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/colour_census.dart';
import 'package:anicel/src/services/tile_reads.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../helpers/a_fill_on_the_engine.dart' show celOfPixels;
import '../helpers/tiles_on_the_engine.dart' show surfaceOnEngine;

/// 🗣️I-213 ⑤ (유저 2026-12-10, 「쓰인 색 목록」): how many pixels of each
/// colour a drawing holds — a colour as a colour key names one, red, green
/// and blue alone — its whole pixels and its faint ones apart, each tile
/// read back once for all its life.
void main() {
  opensTheEnginesScreens();

  Uint8List pixelsOf(List<List<int>> rgba) =>
      Uint8List.fromList([for (final pixel in rgba) ...pixel]);

  test('whole and faint pixels of a colour are counted apart, an empty '
      'pixel none', () {
    final census = ColourCensus.ofPixels(
      pixelsOf([
        [255, 0, 0, 255],
        [255, 0, 0, 255],
        [255, 0, 0, 128],
        [0, 0, 0, 0],
        [9, 9, 9, 0],
        [0, 0, 255, 255],
        [0, 0, 255, 1],
        [0, 0, 255, 254],
      ]),
    );

    expect(census.whole, {0xFF0000: 2, 0x0000FF: 1});
    expect(census.faint, {0xFF0000: 1, 0x0000FF: 2});
  });

  test('a run of one colour is counted to its last pixel', () {
    final census = ColourCensus.ofPixels(
      pixelsOf([
        for (var at = 0; at < 300; at += 1) [0x12, 0x34, 0x56, 255],
        [0x12, 0x34, 0x57, 255],
        for (var at = 0; at < 7; at += 1) [0x12, 0x34, 0x56, 255],
      ]),
    );

    expect(census.whole, {0x123456: 307, 0x123457: 1});
  });

  test('censuses together add their counts', () {
    final one = ColourCensus.ofPixels(
      pixelsOf([
        [1, 2, 3, 255],
        [1, 2, 3, 9],
      ]),
    );
    final other = ColourCensus.ofPixels(
      pixelsOf([
        [1, 2, 3, 255],
        [4, 5, 6, 255],
      ]),
    );

    final both = ColourCensus.of([one, other]);

    expect(both.whole, {0x010203: 2, 0x040506: 1});
    expect(both.faint, {0x010203: 1});
  });

  test('a tile is read back once for all its life, and a cel drawn on '
      'costs the tiles it laid', () async {
    const canvas = CanvasSize(width: 512, height: 8);
    const red = [255, 0, 0, 255];
    final cel = celOfPixels(canvas, {(1, 1): red, (300, 1): red});
    Future<void> noWait() async {}
    debugTilesRead = 0;

    final first = await censusOf([cel], giveWay: noWait);
    final again = await censusOf([cel, cel], giveWay: noWait);

    expect(first.whole, {0xFF0000: 2});
    expect(again.whole, {0xFF0000: 4}, reason: 'each cel counts its own');
    expect(debugTilesRead, 2);

    const blue = [0, 0, 255, 255];
    final laid = celOfPixels(canvas, {(2, 1): blue}).tiles.values.single;
    final drawn = BitmapSurface(
      canvasSize: canvas,
      tileSize: cel.tileSize,
      tiles: <TileCoord, BitmapTile>{
        ...cel.tiles,
        TileCoord(x: 0, y: 0): laid,
      },
    );

    final after = await censusOf([drawn], giveWay: noWait);

    expect(after.whole, {0xFF0000: 1, 0x0000FF: 1});
    expect(debugTilesRead, 3);
  });

  test('a census of what the engine alone holds waits for no GPU here',
      () async {
    const canvas = CanvasSize(width: 512, height: 8);
    final cel = surfaceOnEngine(
      celOfPixels(canvas, {
        (1, 1): [255, 0, 0, 255],
        (300, 1): [255, 0, 0, 255],
      }),
    );
    final waits = debugWaitsHere;

    final census = await censusOf([cel], giveWay: () async {});

    expect(census.whole, {0xFF0000: 2});
    expect(debugWaitsHere, waits);
  });

  test('a census gives way before each slice it reads', () async {
    const canvas = CanvasSize(width: 128 * 20, height: 8);
    final cel = celOfPixels(canvas, {
      for (var tile = 0; tile < 20; tile += 1) (tile * 128, 0): [7, 7, 7, 9],
    });
    var asked = 0;

    final census = await censusOf([cel], giveWay: () async => asked += 1);

    expect(census.faint, {0x070707: 20});
    expect(asked, (20 / tileReadSlice).ceil());
  });
}
