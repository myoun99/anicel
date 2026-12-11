import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/paint_gaps.dart';
import 'package:anicel/src/services/tile_reads.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../helpers/a_fill_on_the_engine.dart' show celOfPixels;

/// 🗣️I-213 ③ (유저 2026-12-10, 「빈 틈 표시」) by -Q5 2 (「두께 — 닫힌 빈
/// 곳 중 가는 것」): the empty places of the cels laid together that the
/// canvas's edge does not reach and no square of (most + 1)² fits in, each
/// as its box.
void main() {
  opensTheEnginesScreens();

  /// A cel painted where [art] is `#`, its top left at ([left], [top]).
  BitmapSurface drawn(
    CanvasSize canvas,
    List<String> art, {
    int left = 0,
    int top = 0,
  }) => celOfPixels(canvas, {
    for (var y = 0; y < art.length; y += 1)
      for (var x = 0; x < art[y].length; x += 1)
        if (art[y][x] == '#') (left + x, top + y): const [0, 0, 0, 255],
  });

  Future<void> noWait() async {}

  Future<List<PaintGap>> gapsOf(
    List<BitmapSurface> cels,
    CanvasSize canvas, {
    int most = 2,
  }) => paintGapsOf(cels, canvas: canvas, most: most, giveWay: noWait);

  test('a pixel left unpainted inside paint is a gap, the paper around it '
      'none', () async {
    const canvas = CanvasSize(width: 7, height: 5);
    final cel = drawn(canvas, ['#####', '##.##', '#####'], left: 1, top: 1);

    expect(await gapsOf([cel], canvas), [
      (left: 3, top: 2, right: 4, bottom: 3),
    ]);
  });

  test('a band a pixel thick is a gap however long; a place a square of '
      'most + 1 fits in is none', () async {
    const canvas = CanvasSize(width: 14, height: 10);
    final cel = drawn(canvas, [
      '############',
      '#..........#',
      '############',
      '#...########',
      '#...########',
      '#...########',
      '#...########',
      '############',
    ], left: 1, top: 1);
    const band = (left: 2, top: 2, right: 12, bottom: 3);

    // A row past the square that fits joins the place it lies in after:
    // the place stays thick.
    expect(await gapsOf([cel], canvas, most: 2), [band]);
    expect(await gapsOf([cel], canvas, most: 3), [
      band,
      (left: 2, top: 4, right: 5, bottom: 8),
    ]);
  });

  test('a place no thicker than most is thin, however it turns', () async {
    const canvas = CanvasSize(width: 9, height: 8);
    final cel = drawn(canvas, [
      '#######',
      '#..####',
      '#..####',
      '#.....#',
      '#.....#',
      '#######',
    ], left: 1, top: 1);

    expect(await gapsOf([cel], canvas, most: 2), [
      (left: 2, top: 2, right: 7, bottom: 6),
    ]);
    expect(await gapsOf([cel], canvas, most: 1), isEmpty);
  });

  test('two arms a run below joins are one place', () async {
    const canvas = CanvasSize(width: 9, height: 7);
    final cel = drawn(canvas, [
      '#######',
      '#.###.#',
      '#.###.#',
      '#.....#',
      '#######',
    ], left: 1, top: 1);

    expect(await gapsOf([cel], canvas), [
      (left: 2, top: 2, right: 7, bottom: 5),
    ]);
  });

  test('a square is found past a row the place splits in two at', () async {
    const canvas = CanvasSize(width: 13, height: 7);
    final cel = drawn(canvas, [
      '###########',
      '#.........#',
      '#...#.....#',
      '#####.....#',
      '###########',
    ], left: 1, top: 1);

    // The square of three fits under the second of the middle row's two.
    expect(await gapsOf([cel], canvas, most: 2), isEmpty);
    expect(await gapsOf([cel], canvas, most: 3), [
      (left: 2, top: 2, right: 11, bottom: 5),
    ]);
  });

  test('an empty place the edge reaches is the paper\'s, however thin — '
      'at either side, the top or the bottom', () async {
    const canvas = CanvasSize(width: 7, height: 5);
    final sides = [
      ['#######', '...####', '#######'],
      ['#######', '####...', '#######'],
    ];
    for (final art in sides) {
      expect(await gapsOf([drawn(canvas, art, top: 1)], canvas), isEmpty);
    }
    const low = CanvasSize(width: 5, height: 2);
    expect(await gapsOf([drawn(low, ['#.#', '###'], left: 1)], low), isEmpty);
    expect(await gapsOf([drawn(low, ['###', '#.#'], left: 1)], low), isEmpty);
  });

  test('a place the edge reaches through the empty pixels above or beside '
      'it is the paper\'s too', () async {
    const canvas = CanvasSize(width: 5, height: 5);
    final above = drawn(canvas, ['#.#', '#.#', '#.#', '###'], left: 1);
    expect(await gapsOf([above], canvas), isEmpty);

    const wide = CanvasSize(width: 7, height: 4);
    final beside = drawn(wide, ['#######', '###....', '###.###', '#######']);
    expect(await gapsOf([beside], wide), isEmpty);
  });

  test('a square is asked of rows where they lie over each other, not '
      'where each has room for one across', () async {
    const canvas = CanvasSize(width: 11, height: 7);
    final rooms = [
      ['#########', '#.....###', '###.....#', '#...#####', '#########'],
      ['#########', '###.....#', '#.....###', '#####...#', '#########'],
    ];
    for (final art in rooms) {
      expect(await gapsOf([drawn(canvas, art, left: 1, top: 1)], canvas), [
        (left: 2, top: 2, right: 9, bottom: 5),
      ]);
    }
    const touching = CanvasSize(width: 9, height: 6);
    final edges = [
      ['#########', '###....##', '#....####', '#....####', '#########'],
      ['#########', '#....####', '###....##', '###....##', '#########'],
    ];
    for (final art in edges) {
      expect(await gapsOf([drawn(touching, art)], touching), [
        (left: 1, top: 1, right: 7, bottom: 4),
      ]);
    }
  });

  test('paint past the canvas\'s edge leaves the edge open', () async {
    const canvas = CanvasSize(width: 7, height: 5);
    final cel = drawn(canvas, ['#######', '#####...#', '#######'], top: 1);

    expect(await gapsOf([cel], canvas), isEmpty);
  });

  test('the boxes come top first, then left', () async {
    const canvas = CanvasSize(width: 7, height: 7);
    final cel = drawn(canvas, [
      '#####',
      '#.###',
      '#.#.#',
      '#.###',
      '#####',
    ], left: 1, top: 1);

    expect(await gapsOf([cel], canvas), [
      (left: 2, top: 2, right: 3, bottom: 5),
      (left: 4, top: 3, right: 5, bottom: 4),
    ]);
  });

  test('two holes that touch at a corner alone are two, as a fill spreads',
      () async {
    const canvas = CanvasSize(width: 6, height: 6);
    final falling = drawn(canvas, [
      '####',
      '#.##',
      '##.#',
      '####',
    ], left: 1, top: 1);
    final rising = drawn(canvas, [
      '####',
      '##.#',
      '#.##',
      '####',
    ], left: 1, top: 1);

    expect(await gapsOf([falling], canvas), [
      (left: 2, top: 2, right: 3, bottom: 3),
      (left: 3, top: 3, right: 4, bottom: 4),
    ]);
    expect(await gapsOf([rising], canvas), [
      (left: 3, top: 2, right: 4, bottom: 3),
      (left: 2, top: 3, right: 3, bottom: 4),
    ]);
  });

  test('a place stays thick past the square it holds, however thin what '
      'joins it after', () async {
    const canvas = CanvasSize(width: 7, height: 8);
    final cel = drawn(canvas, [
      '#####',
      '#...#',
      '#...#',
      '#...#',
      '##.##',
      '#####',
    ], left: 1, top: 1);

    expect(await gapsOf([cel], canvas), isEmpty);
  });

  test('what two cels paint together closes what neither does alone',
      () async {
    const canvas = CanvasSize(width: 7, height: 5);
    final lines = drawn(canvas, ['#####', '#...#', '#####'], left: 1, top: 1);
    // Over a line, and between two holes.
    final paint = drawn(canvas, ['#', '#'], left: 3, top: 1);

    expect(await gapsOf([lines], canvas), [
      (left: 2, top: 2, right: 5, bottom: 3),
    ]);
    expect(await gapsOf([paint], canvas), isEmpty);
    for (final cels in [
      [lines, paint],
      [paint, lines],
    ]) {
      expect(await gapsOf(cels, canvas), [
        (left: 2, top: 2, right: 3, bottom: 3),
        (left: 4, top: 2, right: 5, bottom: 3),
      ]);
    }
  });

  test('a hole across two tiles is one', () async {
    const canvas = CanvasSize(width: 260, height: 5);
    final cel = drawn(canvas, [
      '########',
      '#......#',
      '########',
    ], left: 125, top: 1);

    expect(await gapsOf([cel], canvas), [
      (left: 126, top: 2, right: 132, bottom: 3),
    ]);
  });

  test('a tile past the canvas is never read', () async {
    const canvas = CanvasSize(width: 128, height: 128);
    final cel = celOfPixels(canvas, {
      (-5, 5): const [0, 0, 0, 255],
      (5, -5): const [0, 0, 0, 255],
      (5, 133): const [0, 0, 0, 255],
      (133, 5): const [0, 0, 0, 255],
      (5, 5): const [0, 0, 0, 255],
    });
    debugTilesRead = 0;

    await gapsOf([cel], canvas);

    expect(debugTilesRead, 1);
  });

  test('the rows give way a slice at a time', () async {
    const canvas = CanvasSize(width: 4, height: gapRowsSlice * 2 + 1);
    var asked = 0;

    await paintGapsOf(
      [celOfPixels(canvas, {})],
      canvas: canvas,
      most: 2,
      giveWay: () async => asked += 1,
    );

    expect(asked, 3);
  });
}
