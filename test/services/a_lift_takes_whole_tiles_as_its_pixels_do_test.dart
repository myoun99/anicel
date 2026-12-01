// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuSampling, debugWaitsHere;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/resample/resample_kernel.dart'
    show ResampleMode;
import 'package:anicel/src/services/selection_lift.dart';
import 'package:anicel/src/services/stamp_carry.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart'
    show floatSurfaceOf, floatSurfaceOfTiles;

import '../helpers/surface_rgba_in_place.dart';

/// 🎯A LIFT THAT TAKES EVERY INKED TILE WHOLE TAKES WHAT THE PIXELS' ROAD
/// TAKES (card opening-a-transform-box-holds-the-ui-over-half-a-second, 관제
/// 2026-11-25: 「선택이 타일을 다 덮으면 구멍 = 빈 타일 · 띄움 = 그 타일 그대로 —
/// 모든 선택에 같은 코드」). The tiles' road ([liftTakingWholeTiles]) works no
/// pixel and waits for no GPU; its hole, its float, its stamp and what its
/// confirm lands are held here to the pixels' road — the engine's doors —
/// pixel for pixel, over whatever selection takes them whole: a box opened
/// on nothing selected, a marquee, an ellipse, a lasso, at every softness.
/// A selection that crosses an inked tile is the pixels' road's alone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;
  const canvas = CanvasSize(width: 512, height: 512);

  /// A tile inked all over in a pattern — a quarter of its pixels clear,
  /// some of those with colour (what a stamp's pass leaves as it is).
  BitmapTile patterned(int seed) {
    final bytes = Uint8List(side * side * 4);
    for (var i = 0; i < side * side; i += 1) {
      final o = i * 4;
      if ((i + seed) % 5 == 0) {
        continue;
      }
      bytes
        ..[o] = (i * 31 + seed) % 256
        ..[o + 1] = (i * 17) % 256
        ..[o + 2] = (i * 13 + 5) % 256
        ..[o + 3] = (i * 7 + seed) % 256;
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  /// A tile inked only over `[20, 91)` each way: its ink box is not the
  /// tile, so what asks of the ink is told from what asks of the tile — and
  /// it is 71 × 71 pixels, so a scan of it four at a time leaves one over.
  BitmapTile inkedInside() {
    final bytes = Uint8List(side * side * 4);
    for (var y = 20; y < 91; y += 1) {
      for (var x = 20; x < 91; x += 1) {
        final o = (y * side + x) * 4;
        bytes
          ..[o] = (x * 3) % 256
          ..[o + 1] = (y * 5) % 256
          ..[o + 2] = 200
          ..[o + 3] = (x + y) % 2 == 0 ? 255 : 128;
      }
    }
    return BitmapTile(size: side, pixels: bytes);
  }

  /// The cel, its tiles knowing their ink — as the transform box's own ink
  /// scan leaves every tile under it (`EngineTileLedger.rememberInk`).
  BitmapSurface artwork() {
    final surface = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        TileCoord(x: 0, y: 0): patterned(0),
        TileCoord(x: 1, y: 0): patterned(3),
        TileCoord(x: 0, y: 1): patterned(7),
        TileCoord(x: -1, y: -1): patterned(11),
        TileCoord(x: 2, y: 2): inkedInside(),
      },
    );
    for (final tile in surface.tiles.values) {
      tile.inkBounds;
    }
    return surface;
  }

  CanvasSelectionRegion rect(num left, num top, num right, num bottom) =>
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: left.toDouble(),
          top: top.toDouble(),
          right: right.toDouble(),
          bottom: bottom.toDouble(),
        ),
      );

  final takenWhole = <String, CanvasSelectionRegion Function(BitmapSurface)>{
    'the whole picture, as a box opened on nothing selected frames it':
        (surface) => CanvasSelectionRegion.shape(
          CanvasSelectionShape.wholePicture(
            surface.pasteboard,
            bitmapSurfaceContentBounds(surface),
          ),
        ),
    'a marquee over every ink, short of the last tile': (_) =>
        rect(-140, -140, 360, 360),
    'an ellipse around it all': (_) => CanvasSelectionRegion.shape(
      CanvasSelectionShape.ellipse(
        left: -420,
        top: -420,
        right: 780,
        bottom: 780,
      ),
    ),
    'a lasso around it all': (_) => CanvasSelectionRegion.shape(
      CanvasSelectionShape([
        for (final (x, y) in [
          (-300, -310),
          (700, -250),
          (650, 720),
          (-280, 600),
        ])
          CanvasPoint(x: x.toDouble(), y: y.toDouble()),
      ]),
    ),
  };
  final crossing = <String, CanvasSelectionRegion>{
    'a marquee across a tile edge': rect(100, 20, 160, 40),
    'a marquee over the tile whose ink it cuts': rect(30, 30, 300, 300),
    'a marquee through the small ink': rect(290, 290, 320, 320),
    // Around every ink but the small ink's last pixel, (346, 346): the one
    // a scan four at a time leaves to the end.
    'a lasso around it all but the last pixel of the small ink':
        CanvasSelectionRegion.shape(
          CanvasSelectionShape([
            for (final (x, y) in [
              (-140, -140),
              (360, -140),
              (360, 346),
              (346, 346),
              (346, 360),
              (-140, 360),
            ])
              CanvasPoint(x: x.toDouble(), y: y.toDouble()),
          ]),
        ),
    // Its box holds every ink; its curve leaves the corners of the box out.
    'an ellipse whose box holds the ink, its curve cutting it':
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.ellipse(
            left: -140,
            top: -140,
            right: 360,
            bottom: 360,
          ),
        ),
  };
  const softnesses = [
    SelectionMaskOptions.none,
    SelectionMaskOptions(featherPx: 4),
    SelectionMaskOptions(growPx: 2, antiAlias: true),
  ];

  String labelOf(String name, SelectionMaskOptions options) =>
      '$name, grow ${options.growPx} feather ${options.featherPx} '
      'aa ${options.antiAlias}';

  /// [surface]'s straight RGBA over every pixel the test's tiles can hold,
  /// and the coordinates it holds a tile at.
  /// Where [seen], a clear pixel is read as clear whatever colour its bytes
  /// keep — as a picture shows it.
  ({List<int?> pixels, Set<TileCoord> held}) pictureOf(
    BitmapSurface surface, {
    bool seen = false,
  }) => (
    pixels: [
      for (var y = -side; y < 3 * side; y += 1)
        for (var x = -side; x < 3 * side; x += 1)
          switch (surfaceRgbaInPlace(surface, x, y)) {
            final rgba? when seen && rgba & 0xFF == 0 => 0,
            final rgba => rgba,
          },
    ],
    held: surface.tiles.keys.toSet(),
  );

  /// ⚖️[seen] for the float alone: the tiles' road floats the cel's very
  /// tiles, which keep the colour of a clear pixel where the stamp's
  /// gather — what the pixels' road floats — takes none. The float is only
  /// drawn, and the cel's row draws those very tiles at every frame already;
  /// what lands is the stamp, held here byte for byte.
  void expectSamePicture(
    BitmapSurface got,
    BitmapSurface want, {
    required String what,
    bool seen = false,
  }) {
    final (pixels: gotPixels, held: gotHeld) = pictureOf(got, seen: seen);
    final (pixels: wantPixels, held: wantHeld) = pictureOf(want, seen: seen);
    expect(gotHeld, wantHeld, reason: '$what: the tiles it holds');
    for (var i = 0; i < gotPixels.length; i += 1) {
      if (gotPixels[i] != wantPixels[i]) {
        fail(
          '$what at pixel $i: ${gotPixels[i]?.toRadixString(16)} where the '
          "pixels' road has ${wantPixels[i]?.toRadixString(16)}",
        );
      }
    }
  }

  BitmapSurface landed(BitmapSurface surface, List<BrushDab> dabs) =>
      materializeBrushDabSequenceOnBitmapSurface(
        surface: surface,
        sequence: BrushDabSequence(dabs),
      ).surface;

  /// The box [dab]'s stamp stands over on the canvas.
  ({int left, int top, int width, int height}) boxOf(BrushDab dab) {
    final stamp = dab.stamp!;
    final left = dab.center.x - stamp.width / 2;
    final top = dab.center.y - stamp.height / 2;
    expect(left, left.roundToDouble(), reason: 'a lift stands on whole pixels');
    expect(top, top.roundToDouble(), reason: 'a lift stands on whole pixels');
    return (
      left: left.round(),
      top: top.round(),
      width: stamp.width,
      height: stamp.height,
    );
  }

  /// The stamp a lift of [region]'s whole box carries — a cut piece's
  /// ([liftSelectionPixels]); a move's stands over the ink alone.
  BrushDab wholeBoxOf(
    CanvasSelectionRegion region,
    BitmapSurface surface,
    String id,
  ) => selectionStampDab(
    liftSelectionPixels(
      region: region,
      surface: surface,
      options: SelectionMaskOptions.none,
      stampId: id,
    )!,
  );

  /// 🎯THE STAMP OF TILES TAKEN WHOLE IS THEIR INK, AS FAR PAST IT AS A WARP
  /// READS, WITHIN THE SELECTION (H108, 브러시/렌더링 2026-12-01 03:11 ·
  /// 07:4x): the box of [taken]'s ink on the canvas, grown by the farthest
  /// any resample reads, cut to [selected].
  ({int left, int top, int width, int height}) cutToTheirInk(
    Map<TileCoord, BitmapTile> taken,
    ({int left, int top, int width, int height}) selected,
  ) {
    var (left, top, right, bottom) = (1 << 30, 1 << 30, -(1 << 30), -(1 << 30));
    for (final MapEntry(key: coord, value: tile) in taken.entries) {
      final ink = tile.inkBounds!;
      left = math.min(left, coord.x * side + ink.left);
      top = math.min(top, coord.y * side + ink.top);
      right = math.max(right, coord.x * side + ink.rightExclusive);
      bottom = math.max(bottom, coord.y * side + ink.bottomExclusive);
    }
    final reach = GpuSampling.values.map((s) => s.reach).reduce(math.max);
    left = math.max(left - reach, selected.left);
    top = math.max(top - reach, selected.top);
    right = math.min(right + reach, selected.left + selected.width);
    bottom = math.min(bottom + reach, selected.top + selected.height);
    return (left: left, top: top, width: right - left, height: bottom - top);
  }

  /// [dab]'s stamp over [box] alone, clear where it stands over none of it.
  Uint8List windowOf(
    BrushDab dab,
    ({int left, int top, int width, int height}) box,
  ) {
    final from = boxOf(dab);
    final rgba = dab.stamp!.rgba;
    final window = Uint8List(box.width * box.height * 4);
    for (var y = 0; y < box.height; y += 1) {
      for (var x = 0; x < box.width; x += 1) {
        final fromX = box.left + x - from.left;
        final fromY = box.top + y - from.top;
        if (fromX < 0 ||
            fromY < 0 ||
            fromX >= from.width ||
            fromY >= from.height) {
          continue;
        }
        window.setRange(
          (y * box.width + x) * 4,
          (y * box.width + x) * 4 + 4,
          rgba,
          (fromY * from.width + fromX) * 4,
        );
      }
    }
    return window;
  }

  /// [got] and [want] hold the same pixels — every tile either holds,
  /// where the other holds none read as clear.
  void expectSameLanding(
    BitmapSurface got,
    BitmapSurface want, {
    required String what,
  }) {
    Uint8List bytesOf(BitmapSurface surface, TileCoord coord) =>
        surface.tiles[coord]?.pixels ?? Uint8List(side * side * 4);
    var inked = 0;
    for (final coord in {...got.tiles.keys, ...want.tiles.keys}) {
      final (a, b) = (bytesOf(got, coord), bytesOf(want, coord));
      for (var i = 0; i < a.length; i += 1) {
        if (a[i] != b[i]) {
          fail(
            '$what: at tile $coord, pixel ${i ~/ 4} channel ${i % 4}, '
            '${a[i]} where $what lands ${b[i]}',
          );
        }
        if (i % 4 == 3 && a[i] != 0) {
          inked += 1;
        }
      }
    }
    expect(inked, greaterThan(0), reason: '⛔premise: $what lands ink');
  }

  for (final MapEntry(key: name, value: regionOf) in takenWhole.entries) {
    for (final options in softnesses) {
      // A feather fades the whole picture's edge, which is its ink's.
      if (name.startsWith('the whole picture') && options.featherPx > 0) {
        continue;
      }
      test("🎯${labelOf(name, options)}: the tiles' road takes what the "
          "pixels' road takes — hole, float, stamp and landing", () {
        final surface = artwork();
        final region = regionOf(surface);
        final tiles = liftTakingWholeTiles(
          region: region,
          surface: surface,
          liftId: 'tiles',
          options: options,
        );
        final pixels = buildSelectionLiftDabs(
          region: region,
          surface: surface,
          liftId: 'pixels',
          options: options,
        );
        expect(tiles, isNotNull, reason: 'every inked tile is taken whole');
        expect(pixels, isNotNull, reason: '⛔premise: it takes something');
        final lift = tiles!.lift!;
        expect(
          tiles.taken.keys.toSet(),
          surface.tiles.keys.toSet(),
          reason: 'it takes every inked tile',
        );
        for (final MapEntry(key: coord, value: tile) in tiles.taken.entries) {
          expect(
            identical(tile, surface.tiles[coord]),
            isTrue,
            reason: 'the very tile at $coord',
          );
        }

        final hole = surface.copyWith(
          tiles: {
            for (final MapEntry(key: coord, value: tile)
                in surface.tiles.entries)
              if (!tiles.taken.containsKey(coord)) coord: tile,
          },
        );
        expectSamePicture(
          hole,
          landed(surface, [pixels!.eraseDab]),
          what: 'the hole',
        );
        expectSamePicture(
          floatSurfaceOfTiles(tiles.taken, surface.pasteboard),
          floatSurfaceOf(pixels.stampDab, surface.pasteboard),
          what: 'the float',
          seen: true,
        );
        final cut = cutToTheirInk(tiles.taken, boxOf(pixels.eraseDab));
        expect(boxOf(lift.stampDab), cut, reason: 'it stands over their ink');
        expect(
          lift.stampDab.stamp!.rgba,
          windowOf(pixels.stampDab, cut),
          reason: "the pixels' road's stamp there",
        );
        expect(
          (lift.eraseDab.center, lift.eraseDab.size),
          (pixels.eraseDab.center, pixels.eraseDab.size),
          reason: "the erase is the selection's own",
        );
        expect(
          (lift.eraseDab.stamp!.width, lift.eraseDab.stamp!.height),
          (pixels.eraseDab.stamp!.width, pixels.eraseDab.stamp!.height),
          reason: "the erase is the selection's own",
        );
        expectSamePicture(
          landed(surface, [lift.eraseDab, lift.stampDab]),
          landed(surface, [pixels.eraseDab, pixels.stampDab]),
          what: 'a landing where it was lifted',
        );
      });
    }
  }

  // 🎯A MOVE LANDS THE STAMP CUT TO ITS INK AS IT LANDS THE SELECTION'S
  // WHOLE BOX, TO THE BYTE (H108, 브러시/렌더링 2026-12-01 03:11 — 「항등 ·
  // 이동은 바이트 같음」): a typed half-pixel move lands each picture's corner
  // rounded on its own (`BrushStampImage.landingRect`), and the two corners
  // stand whole pixels apart.
  for (final MapEntry(key: name, value: regionOf) in takenWhole.entries) {
    test('🎯$name, a typed half-pixel move: the stamp cut to its ink lands '
        "what the selection's whole box lands", () {
      final surface = artwork();
      final region = regionOf(surface);
      final cut = liftTakingWholeTiles(
        region: region,
        surface: surface,
        liftId: 'cut',
      )!.lift!.stampDab;
      final whole = wholeBoxOf(region, surface, 'whole');
      final move = AffineCarry(
        SelectionAffine(pivot: CanvasPoint(x: 0, y: 0), tx: 7.5, ty: -3.5),
        mode: ResampleMode.blend,
      );
      final ground = BitmapSurface(canvasSize: canvas, tileSize: side);
      expectSameLanding(
        landed(ground, [move.through(cut)]),
        landed(ground, [move.through(whole)]),
        what: "the selection's whole box",
      );
    });
  }

  // 🎯A WARP LANDS THE INK, NOT THE MARQUEE AROUND IT: every selection that
  // holds the ink, and as far past it as a warp reads, cuts the one stamp
  // and lands it as one.
  //
  // 🔬Not what the whole box lands to the byte — and that was never the
  // box's own either: R1 reads a picture from its corner, so where the
  // picture stands moves a tap by a hair. On master two selections around
  // this very ink, each lifting its whole box, landed apart (a turn and a
  // stretch, blended: 323–578 pixels by at most 2 · picked: 12–41 by up to
  // 255 · a perspective: 7,830–9,084 by up to 52 — the ellipse's box
  // against the lasso's and a marquee's), and the stamp cut to its ink
  // landed apart from its own whole box by as much (575 · 41 · 8,233 —
  // Surface Pro 11, 2026-12-01). Cut to the ink, those selections land as
  // one.
  final warps = <String, StampCarry Function(BrushDab whole)>{
    'a turn and a stretch, blended': (_) => AffineCarry(
      SelectionAffine(
        pivot: CanvasPoint(x: 110, y: 130),
        sx: 1.5,
        sy: 0.75,
        rotationDegrees: 20,
        tx: 12,
        ty: -7,
      ),
      mode: ResampleMode.blend,
    ),
    'a shrink, a tent many pixels wide': (_) => AffineCarry(
      SelectionAffine(
        pivot: CanvasPoint(x: 90, y: 60),
        sx: 0.3,
        sy: 0.4,
        rotationDegrees: -35,
      ),
      mode: ResampleMode.blend,
    ),
    'a turn, picked': (_) => AffineCarry(
      SelectionAffine(pivot: CanvasPoint(x: 64, y: 64), rotationDegrees: 33),
      mode: ResampleMode.pick,
    ),
    "a perspective of a selection's box": (whole) {
      final base = stampCornersOf(whole)!;
      return QuadCarry(
        base: base,
        corners: [
          CanvasPoint(x: base[0].x - 40, y: base[0].y - 25),
          base[1],
          CanvasPoint(x: base[2].x - 60, y: base[2].y - 30),
          base[3],
        ],
        mode: ResampleMode.blend,
      );
    },
  };
  for (final MapEntry(key: warp, value: carryOf) in warps.entries) {
    test('🎯$warp: every selection around the ink and as far past it as a '
        'warp reads lands it as one', () {
      final surface = artwork();
      final around = {
        for (final name in ['an ellipse around it all', 'a lasso around it all'])
          name: takenWhole[name]!(surface),
        'a marquee far around it all': rect(-300, -300, 700, 700),
      };
      final wholeBoxes = {
        for (final MapEntry(key: name, value: region) in around.entries)
          name: wholeBoxOf(region, surface, 'whole $name'),
      };
      expect(
        wholeBoxes.values.map(boxOf).toSet(),
        hasLength(around.length),
        reason: '⛔premise: each selection has a box of its own',
      );
      final carry = carryOf(wholeBoxes.values.first);
      final ground = BitmapSurface(canvasSize: canvas, tileSize: side);
      BitmapSurface landingOf(String name) => landed(ground, [
        carry.through(
          liftTakingWholeTiles(
            region: around[name]!,
            surface: surface,
            liftId: 'cut $name',
          )!.lift!.stampDab,
        ),
      ]);
      final first = landingOf(around.keys.first);
      for (final name in around.keys.skip(1)) {
        expectSameLanding(
          landingOf(name),
          first,
          what: '$name against ${around.keys.first}',
        );
      }
    });
  }

  test('⛔premise: a curve around it all cuts its stamp short of the '
      "selection's box", () {
    final surface = artwork();
    for (final name in ['an ellipse around it all', 'a lasso around it all']) {
      final region = takenWhole[name]!(surface);
      final cut = boxOf(
        liftTakingWholeTiles(
          region: region,
          surface: surface,
          liftId: 'cut',
        )!.lift!.stampDab,
      );
      final whole = boxOf(wholeBoxOf(region, surface, 'whole'));
      expect(
        cut.width * cut.height,
        lessThan(whole.width * whole.height),
        reason: name,
      );
    }
  });

  for (final MapEntry(key: name, value: region) in crossing.entries) {
    for (final options in softnesses) {
      // A grow fills the notch, and takes that pixel too.
      if (name.contains('last pixel') && options.growPx > 0) {
        continue;
      }
      test('${labelOf(name, options)}: crossing an inked tile, it is the '
          "pixels' road's", () {
        final surface = artwork();
        expect(
          buildSelectionLiftDabs(
            region: region,
            surface: surface,
            liftId: 'pixels',
            options: options,
          ),
          isNotNull,
          reason: '⛔premise: it takes something',
        );
        expect(
          liftTakingWholeTiles(
            region: region,
            surface: surface,
            liftId: 'tiles',
            options: options,
          ),
          isNull,
        );
      });
    }
  }

  // The edge x + y = 694.5, feathered by 2, fades the small ink's last
  // pixel, (346, 346), alone (🔬its byte 170, every other byte of the ink
  // 255): the one byte a scan four at a time leaves to the end.
  test('a lasso fading the last pixel of the small ink, feathered: '
      "crossing it, it is the pixels' road's", () {
    final surface = artwork();
    const options = SelectionMaskOptions(featherPx: 2);
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape([
        for (final (x, y) in [
          (-200.0, -200.0),
          (894.5, -200.0),
          (-200.0, 894.5),
        ])
          CanvasPoint(x: x, y: y),
      ]),
    );
    expect(
      buildSelectionLiftDabs(
        region: region,
        surface: surface,
        liftId: 'pixels',
        options: options,
      ),
      isNotNull,
      reason: '⛔premise: it takes something',
    );
    expect(
      liftTakingWholeTiles(
        region: region,
        surface: surface,
        liftId: 'tiles',
        options: options,
      ),
      isNull,
    );
  });

  test('the whole picture feathered fades the ink at its edge: the '
      "pixels' road's", () {
    final surface = artwork();
    expect(
      liftTakingWholeTiles(
        region: takenWhole.values.first(surface),
        surface: surface,
        liftId: 'tiles',
        options: const SelectionMaskOptions(featherPx: 4),
      ),
      isNull,
    );
  });

  test('a tile that does not know its ink yet is the pixels\' road\'s: the '
      "tiles' road reads no pixel to learn it", () {
    final surface = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {TileCoord(x: 0, y: 0): patterned(0)},
    );
    expect(
      liftTakingWholeTiles(
        region: rect(-50, -50, 400, 400),
        surface: surface,
        liftId: 'tiles',
      ),
      isNull,
    );
  });

  test('a selection over no ink takes nothing, and no tile', () {
    final surface = artwork();
    final tiles = liftTakingWholeTiles(
      region: rect(400, 0, 500, 100),
      surface: surface,
      liftId: 'tiles',
    );
    expect(tiles, isNotNull);
    expect(tiles!.lift, isNull);
    expect(tiles.taken, isEmpty);
  });

  test('🚨cels under one selection taken whole wait for the GPU once '
      "between them — the mask's reading — where the pixels' road waits for "
      'each', () {
    final surfaces = [artwork(), artwork(), artwork()];
    final region = rect(-140, -140, 360, 360);
    final before = debugWaitsHere;
    for (final (index, surface) in surfaces.indexed) {
      expect(
        liftTakingWholeTiles(
          region: region,
          surface: surface,
          liftId: 'tiles-$index',
        ),
        isNotNull,
      );
    }
    final waited = debugWaitsHere - before;
    final pixelsBefore = debugWaitsHere;
    for (final (index, surface) in surfaces.indexed) {
      buildSelectionLiftDabs(
        region: region,
        surface: surface,
        liftId: 'pixels-$index',
      );
    }
    expect(
      debugWaitsHere - pixelsBefore,
      greaterThanOrEqualTo(surfaces.length),
      reason: "⛔premise: the pixels' road waits for each cel",
    );
    expect(waited, lessThanOrEqualTo(1));
  });

  test("🎯what first asks for the picture of a lift taken whole — a box's "
      'first stretch — waits for no GPU, and has the pixels it took '
      '(the-first-stretch-of-a-box-waits-for-the-lift-to-answer)', () {
    final surface = artwork();
    final region = rect(-140, -140, 360, 360);
    final dab = liftTakingWholeTiles(
      region: region,
      surface: surface,
      liftId: 'first-stretch',
    )!.lift!.stampDab;
    final stamp = dab.stamp!;
    final before = debugWaitsHere;

    EngineStampPictures.of(stamp);

    expect(
      debugWaitsHere - before,
      0,
      reason: '↩️it lifted again through the waited door, and waited for '
          "the GPU's word on it (914–923 ms on S5_BA cut 352, 11-26)",
    );
    final pixels = buildSelectionLiftDabs(
      region: region,
      surface: surface,
      liftId: 'first-stretch-pixels',
    )!.stampDab;
    expect(
      stamp.rgba,
      windowOf(pixels, boxOf(dab)),
      reason: "the pixels the engine laid as it took it: the pixels' road's",
    );
  });
}
