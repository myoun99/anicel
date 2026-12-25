import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/selection_clip.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_fill_on_the_engine.dart';
import '../helpers/surface_rgba_in_place.dart';

/// 🚨★★★A FILL NOTHING CLOSES COVERS ALL UNDER ITS WALL, AND READS, MARKS,
/// LAYS AND KEEPS NO MORE FOR IT THAN WHAT IS DRAWN (F-747, 유저 2026-12-24:
/// 「페이스트보드 끝까지」 · 「서너배 느린건 개선해야할사항」).
void main() {
  opensTheEnginesScreens();

  // Its pasteboard is 480 × 450: whole tiles of it lie past what is drawn,
  // and tiles its walls cut.
  const canvas = CanvasSize(width: 160, height: 150);
  const side = defaultCelTileSize;
  final pasteboard = DirtyRegion(
    left: -160,
    top: -150,
    rightExclusive: 320,
    bottomExclusive: 300,
  );
  final page = DirtyRegion(
    left: 0,
    top: 0,
    rightExclusive: 160,
    bottomExclusive: 150,
  );

  /// A row of [ink] — of none, no row.
  FillReads readsOf(Set<(int, int)> ink) => fillReadsOfRows([
    if (ink.isNotEmpty)
      fillRow(
        celOfPixels(canvas, {
          for (final at in ink) at: const [0, 0, 0, 255],
        }),
      ),
  ], canvasSize: canvas);

  /// The line from ([x0], [y0]) to ([x1], [y1]), one of them alike.
  Iterable<(int, int)> line(int x0, int y0, int x1, int y1) => [
    for (var x = x0; x <= x1; x += 1)
      for (var y = y0; y <= y1; y += 1) (x, y),
  ];

  /// What a flood from [seeds] through all but [ink] under [wall] covers, a
  /// side at a time.
  Set<(int, int)> flooded(
    Set<(int, int)> ink,
    List<(int, int)> seeds,
    DirtyRegion wall,
  ) {
    final covered = <(int, int)>{};
    final next = [...seeds];
    while (next.isNotEmpty) {
      final (x, y) = next.removeLast();
      if (!wall.containsPixel(x: x, y: y) ||
          ink.contains((x, y)) ||
          !covered.add((x, y))) {
        continue;
      }
      next.addAll([(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]);
    }
    return covered;
  }

  const plain = FloodFillOptions(expandPx: 0, antiAlias: false);
  final past = plain.copyWith(extendBeyondCanvas: true);

  Future<FillRange> pressed(
    Set<(int, int)> ink,
    (int, int) at, {
    FloodFillOptions? options,
  }) async => (await fillRangeAt(
    canvasSize: canvas,
    reads: readsOf(ink),
    point: CanvasPoint(x: at.$1 + 0.5, y: at.$2 + 0.5),
    options: options ?? past,
  ))!;

  final legs = {
    ...line(40, 30, 100, 30),
    ...line(40, 31, 40, 200),
    ...line(100, 31, 100, 200),
  };
  final across = line(-160, 70, 319, 70).toSet();
  final drawings = {
    'legs open below': legs,
    // Two halves of the pasteboard, a side of each with nothing past it.
    'a line across the pasteboard': across,
    'a line down it, from wall to wall': line(70, -150, 70, 299).toSet(),
    'a corner shut off by the walls': {
      ...line(-100, -150, -100, -40),
      ...line(-160, -40, -100, -40),
    },
    'a box closed on the canvas': {
      ...line(20, 20, 120, 20),
      ...line(20, 120, 120, 120),
      ...line(20, 21, 20, 119),
      ...line(120, 21, 120, 119),
    },
    'a dot': {(5, 5)},
    // Each breaks a side of the pasteboard in two.
    'a dot by each of its walls': {(-150, 70), (310, 70), (70, -140), (70, 290)},
  };

  for (final MapEntry(key: name, value: ink) in drawings.entries) {
    test('$name: a fill lands on what a flood walked by hand covers, on the '
        'canvas and past it', () async {
      for (final (options, wall) in [(past, pasteboard), (plain, page)]) {
        for (final at in [(70, 60), (2, 2), (-150, -140), (310, 290), (70, 140)]) {
          if (!wall.containsPixel(x: at.$1, y: at.$2) || ink.contains(at)) {
            continue;
          }
          final range = await pressed(ink, at, options: options);
          final cel = materializeBrushDabSequenceOnBitmapSurface(
            surface: BitmapSurface(canvasSize: canvas),
            sequence: BrushDabSequence(range.dabsIn(0xFF336699)),
          ).surface;
          final want = flooded(ink, [at], wall);
          final wrong = [
            for (var y = -150; y < 300; y += 1)
              for (var x = -160; x < 320; x += 1)
                if (surfaceRgbaInPlace(cel, x, y) !=
                        (want.contains((x, y)) ? 0x336699FF : 0) ||
                    range.covers(CanvasPoint(x: x + 0.5, y: y + 0.5)) !=
                        want.contains((x, y)))
                  (x, y),
          ];
          expect(wrong.take(5), isEmpty, reason: 'pressed at $at under $wall');
        }
      }
    });
  }

  test('softened and grown, it is whole to the wall and at every edge of '
      'what was read, and ramps at the ink alone', () async {
    final range = await pressed(
      drawings['a dot']!,
      (90, 90),
      options: past.copyWith(expandPx: 0, antiAlias: true),
    );
    final bytes = range.region.bytesOver(pasteboard);
    final short = [
      for (var y = -150; y < 300; y += 1)
        for (var x = -160; x < 320; x += 1)
          if (bytes[(y + 150) * 480 + x + 160] != 255) (x, y),
    ];
    // The dot, its own four sides softened towards it.
    expect(short, unorderedEquals([(5, 5), (4, 5), (6, 5), (5, 4), (5, 6)]));
  });

  test('🚨what it holds of a pasteboard is what is drawn on it: its bytes, '
      'its mark\'s, and no tile of the engine\'s for one it covers whole', () async {
    final range = await pressed(drawings['a dot']!, (90, 90));
    expect(range.region.reach, pasteboard);
    // The dot's tile and two pixels round it.
    expect(range.region.mask.length, lessThanOrEqualTo(132 * 132));
    final (:cover, :outline) = range.coveredWithin(null);
    expect(cover.mask.length, range.region.mask.length);
    expect(cover.reach, pasteboard);
    expect(outline.path.getBounds(), pasteboard.rect);
    for (final past in const [
      Offset(300.5, 280.5),
      Offset(300.5, 5.5),
      Offset(-150.5, 5.5),
    ]) {
      expect(outline.path.contains(past), isTrue, reason: '$past');
    }
    expect(outline.path.contains(const Offset(5.5, 5.5)), isFalse);
    // No line where its bytes end: it is drawn as one that holds them all.
    List<double> lengths(FillRange range) => [
      for (final line in range.coveredWithin(null).outline.path.computeMetrics())
        line.length,
    ];
    expect(
      lengths(range),
      lengths(
        FillRange.over(
          FloodFillRegion.over(
            pasteboard,
            mask: range.region.bytesOver(pasteboard),
          ),
        ),
      ),
    );

    final dabs = range.dabsIn(0xFF336699);
    // Its walls' four sides — the upper and the lower with their corners —,
    // the whole tiles of the row over the dot's and of the one under it,
    // and the dot's tile with a whole one at each hand.
    final boxes = [
      for (final dab in dabs) dab.stamp!.landingRect(dab.center),
    ];
    expect(
      boxes,
      unorderedEquals([
        for (final (left, top, right, bottom) in const [
          (-160, -150, 320, -128),
          (-160, 256, 320, 300),
          (-160, -128, -128, 256),
          (256, -128, 320, 256),
          (-128, -128, 256, 0),
          (-128, 128, 256, 256),
          (-128, 0, 0, 128),
          (0, 0, 128, 128),
          (128, 0, 256, 128),
        ])
          DirtyRegion(
            left: left,
            top: top,
            rightExclusive: right,
            bottomExclusive: bottom,
          ),
      ]),
      reason: 'the GPU is waited for a piece at a time',
    );
    expect(
      [for (final dab in dabs) EngineStampPictures.bytesHere(dab.stamp!)]
          .reduce((a, b) => a + b),
      side * side,
      reason: 'the dot\'s tile alone keeps its bytes to be laid again of',
    );
    final cel = materializeBrushDabSequenceOnBitmapSurface(
      surface: BitmapSurface(canvasSize: canvas),
      sequence: BrushDabSequence(dabs),
    ).surface;
    final blue = BitmapTile.ofOneColour(size: side, word: 0xFF996633);
    // Of the pasteboard's 5 × 5 tiles the walls cut the outermost.
    final whole = [
      for (var y = -1; y < 2; y += 1)
        for (var x = -1; x < 2; x += 1)
          if ((x, y) != (0, 0)) TileCoord(x: x, y: y),
    ];
    for (final coord in whole) {
      expect(
        identical(cel.tileAt(coord)!.pixelsKey, blue.pixelsKey),
        isTrue,
        reason: '$coord is one colour, held once',
      );
    }
    expect(
      {
        for (final MapEntry(key: coord, value: tile) in cel.tiles.entries)
          if (tile.isOnlyOnEngine) coord,
      },
      {
        for (final coord in cel.tiles.keys)
          if (!whole.contains(coord)) coord,
      },
      reason: 'the engine lays the tiles the walls cut, and the dot\'s',
    );
  });

  test('with nothing drawn it holds a pixel, and lays its walls\' four sides '
      'and a run of each row of whole tiles', () async {
    final range = await pressed(const {}, (90, 90));
    expect(range.region.mask.length, 1);
    expect(range.region.reach, pasteboard);
    expect(
      [
        for (final dab in range.dabsIn(0xFF336699))
          if (dab.stamp!.landingRect(dab.center) case final box
              when box.width == 384 && box.height == side)
            box.top,
      ],
      [-128, 0, 128],
    );
    expect(range.dabsIn(0xFF336699), hasLength(3 + 4));
  });

  test('what lies past its box is whole though nothing in it is, by itself '
      'and joined to another', () {
    final reach = DirtyRegion(
      left: -20,
      top: -20,
      rightExclusive: 60,
      bottomExclusive: 60,
    );
    final hole = FillRange.over(
      FloodFillRegion.over(
        DirtyRegion.fromXYWH(x: 0, y: 0, width: 2, height: 2),
        mask: Uint8List(4),
        reach: reach,
      ),
    );
    final dot = FillRange.over(
      FloodFillRegion.over(
        DirtyRegion.fromXYWH(x: 3, y: 3, width: 2, height: 2),
        mask: Uint8List(4)..fillRange(0, 4, 255),
      ),
    );
    for (final range in [hole, hole.joining(dot), dot.joining(hole)]) {
      final cel = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(canvasSize: canvas),
        sequence: BrushDabSequence(range.dabsIn(0xFF336699)),
      ).surface;
      for (var y = -25; y < 65; y += 1) {
        for (var x = -25; x < 65; x += 1) {
          final covered =
              reach.containsPixel(x: x, y: y) && !(x >= 0 && x < 2 && y >= 0 && y < 2);
          expect(
            surfaceRgbaInPlace(cel, x, y),
            covered ? 0x336699FF : 0,
            reason: '($x, $y)',
          );
        }
      }
    }
  });

  test('a selection cuts it past what is drawn, and reads no farther than '
      'itself', () async {
    final range = await pressed(drawings['a dot']!, (90, 90));
    final clip = SelectionClip.outline(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 1, top: 3, right: 211, bottom: 40),
      ),
    );
    final (:cover, :outline) = range.coveredWithin(clip);
    expect(outline.path.getBounds(), const Rect.fromLTRB(1, 3, 211, 40));
    expect(cover.reach, cover.box);
    expect(cover.covers(200, 39), isTrue);
    expect(cover.covers(5, 5), isFalse);
    expect(cover.covers(5, 60), isFalse);
  });

  group('ranges joined as a press goes on', () {
    test('one nothing closes takes in one closed inside it', () async {
      final ink = drawings['a box closed on the canvas']!;
      final out = await pressed(ink, (2, 2));
      final inside = await pressed(ink, (70, 70));
      for (final both in [out.joining(inside), inside.joining(out)]) {
        final bytes = both.region.bytesOver(pasteboard);
        for (var y = -150; y < 300; y += 1) {
          for (var x = -160; x < 320; x += 1) {
            if (bytes[(y + 150) * 480 + x + 160] !=
                (ink.contains((x, y)) ? 0 : 255)) {
              fail('($x, $y)');
            }
          }
        }
        expect(both.region.mask.length, lessThan(200 * 200));
      }
    });

    test('and the two halves of a pasteboard are all of it', () async {
      final up = await pressed(across, (70, 60));
      final down = await pressed(across, (70, 140));
      final both = up.joining(down).region;
      expect(both.reach, pasteboard);
      expect(both.covers(-160, -150), isTrue);
      expect(both.covers(319, 299), isTrue);
      expect(both.covers(70, 70), isFalse);
    });
  });

  // 🚨THE SHORT WAY IS THE ENGINE'S ANSWER: a stamp said to cover its box
  // lands byte for byte what the same mask lands with nothing said of it.
  group('a stamp that covers its box whole', () {
    const left = -40;
    const top = -10;
    const width = 340;
    const height = 280;
    BrushDab stampOf(
      GpuPaint paint, {
      required bool everywhere,
      double opacity = 1,
      bool erase = false,
    }) => BrushDab(
      center: CanvasPoint(x: left + width / 2, y: top + height / 2),
      color: 0xFF336699,
      size: 340,
      opacity: opacity,
      flow: 1,
      hardness: 1,
      tipShape: BrushTipShape.square,
      pressure: 1,
      sequence: 0,
      erase: erase,
      stamp: EngineStampPictures.ofMask(
        id: 'whole-$everywhere',
        width: width,
        height: height,
        coverage: () => GpuMask(
          appGpuComposite,
          Uint8List(width * height)..fillRange(0, width * height, 255),
          x: left,
          y: top,
          width: width,
          height: height,
        ),
        coverageKeptFor: null,
        everywhere: everywhere,
        whole: false,
        paint: paint,
        rgba: () => throw StateError('no picture of it is made'),
      ),
    );

    /// A cel with ink of every alpha on tile (0, 0), one colour on (1, 0)
    /// and nothing on the rest.
    BitmapSurface cel() => BitmapSurface(
      canvasSize: canvas,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: side,
          pixels: Uint8List.fromList([
            for (var at = 0; at < side * side; at += 1) ...[
              at & 255,
              (at * 7) & 255,
              90,
              (at * 13) & 255,
            ],
          ]),
        ),
        TileCoord(x: 1, y: 0): BitmapTile.ofOneColour(
          size: side,
          word: 0x80404040,
        ),
      },
    );

    const red = GpuColour(0xFF102030);
    const graded = GpuGradient(
      shape: GpuGradientShape.line,
      from: (-40, -10),
      to: (300, 270),
      start: 0xFF102030,
      end: 0x40FFFFFF,
    );
    for (final (name, paint, opacity, erase, blend, short) in [
      ('its colour laid', red, 1.0, false, BrushBlendMode.color, true),
      ('erasing', red, 1.0, true, BrushBlendMode.color, true),
      ('half as strong', red, 0.5, false, BrushBlendMode.color, false),
      ('erasing half', red, 0.5, true, BrushBlendMode.color, false),
      ('under a gradient', graded, 1.0, false, BrushBlendMode.color, false),
      ('in a blend', red, 1.0, false, BrushBlendMode.multiply, false),
    ]) {
      test(name, () {
        BitmapSurface laid({required bool everywhere}) {
          final stroke = BrushDabSequence([
            stampOf(
              paint,
              everywhere: everywhere,
              opacity: opacity,
              erase: erase,
            ),
          ]);
          return (blend == BrushBlendMode.color
                  ? materializeBrushDabSequenceOnBitmapSurface(
                      surface: cel(),
                      sequence: stroke,
                    )
                  : stampInItsModeOnBitmapSurface(
                      surface: cel(),
                      stroke: stroke,
                      blendMode: blend,
                    ))
              .surface;
        }

        final want = laid(everywhere: false);
        final got = laid(everywhere: true);
        // The whole tiles of its box — before anything reads them here.
        expect(
          [
            for (var y = 0; y < 2; y += 1)
              for (var x = 0; x < 2; x += 1)
                if (got.tileAt(TileCoord(x: x, y: y))?.isOnlyOnEngine ?? false)
                  (x, y),
          ],
          short ? isEmpty : isNotEmpty,
          reason: 'laid by the engine',
        );
        expect(got.tiles.keys.toSet(), want.tiles.keys.toSet());
        for (final MapEntry(key: coord, value: tile) in want.tiles.entries) {
          expect(
            got.tileAt(coord)!.readPixels((_, bytes) => [...bytes]),
            tile.readPixels((_, bytes) => [...bytes]),
            reason: '$coord',
          );
        }
      });
    }

    test('laid with no wait for the GPU, it is what it is waited for', () async {
      final erased = await materializeStampOnceTold(
        surface: cel(),
        dab: stampOf(red, everywhere: true, erase: true),
        unput: () => fail('put after all'),
      );
      expect(erased.surface.tiles, isEmpty);
      final laid = await materializeStampOnceTold(
        surface: cel(),
        dab: stampOf(red, everywhere: true),
        unput: () => fail('put after all'),
      );
      expect(surfaceRgbaInPlace(laid.surface, 7, 9), 0x102030FF);
    });

    test('a selection with no straight side cuts it a pixel at a time', () {
      final clip = SelectionClip.outline(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape([
            CanvasPoint(x: -30, y: -5),
            CanvasPoint(x: 290, y: -5),
            CanvasPoint(x: -30, y: 260),
          ]),
        ),
      );
      final [want, got] = [
        for (final everywhere in [false, true])
          materializeBrushDabSequenceOnBitmapSurface(
            surface: cel(),
            sequence: BrushDabSequence([stampOf(red, everywhere: everywhere)]),
            selection: clip,
          ).surface,
      ];
      expect(got.tiles.keys.toSet(), want.tiles.keys.toSet());
      for (final MapEntry(key: coord, value: tile) in want.tiles.entries) {
        expect(
          got.tileAt(coord)!.readPixels((_, bytes) => [...bytes]),
          tile.readPixels((_, bytes) => [...bytes]),
          reason: '$coord',
        );
      }
    });

    test('erasing where nothing is, it changes nothing', () {
      final erased = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(canvasSize: canvas),
        sequence: BrushDabSequence([
          stampOf(red, everywhere: true, erase: true),
        ]),
      );
      expect(erased.hasChanges, isFalse);
    });

    test('laid again over what it left, it changes nothing', () {
      final once = materializeBrushDabSequenceOnBitmapSurface(
        surface: cel(),
        sequence: BrushDabSequence([stampOf(red, everywhere: true)]),
      ).surface;
      final again = materializeBrushDabSequenceOnBitmapSurface(
        surface: once,
        sequence: BrushDabSequence([stampOf(red, everywhere: true)]),
      );
      expect(again.hasChanges, isFalse);
    });
  });
}
