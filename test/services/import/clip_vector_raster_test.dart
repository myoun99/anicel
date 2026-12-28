// The first stroke compiles the executor and the stroke's kernels: 40 s on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_strokes.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_tip_stamp_cache.dart';
import 'package:anicel/src/services/import/clip_cel_raster.dart';
import 'package:anicel/src/services/import/clip_container.dart'
    show ClipFormatException;
import 'package:anicel/src/services/import/clip_vector_raster.dart';

import '../../helpers/collect_garbage.dart';
import 'clip_test_builder.dart';

/// A vector layer's strokes, read and drawn (card `csp-clip-import-analysis`
/// — 6-1 item 8: 「벡터 레이어는 래스터로 그려 넣는다」; 유저 10-07 「벡터같은
/// 불가능한건 냅두거나 래스터라이즈시켜서」). The one sample with vectors
/// stores a render beside them with no blocks in the file, so the strokes
/// ARE the picture.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List body(List<Uint8List> records) =>
      (BytesBuilder()..add([for (final record in records) ...record]))
          .toBytes();

  group('reading', () {
    test('a body is its strokes end to end — the colour, the opacity, and a '
        'width of radius × factor across, under either head', () {
      final read = parseClipVectorBody(
        body([
          vectorStrokeBytes(
            [(1, 2, 1), (3, 4, 0.5)],
            colour: (200, 100, 50),
            opacity: 0.75,
            radius: 3,
            head: 88,
          ),
          vectorStrokeBytes([(5, 6, 2)], radius: 1.5),
        ]),
      );

      expect(read.unread, 0);
      expect(read.strokes, hasLength(2));
      final (first, second) = (read.strokes[0], read.strokes[1]);
      expect(first.color, 0xFFC86432);
      expect(first.opacity, 0.75);
      expect(first.points, [
        (x: 1.0, y: 2.0, width: 6.0),
        (x: 3.0, y: 4.0, width: 3.0),
      ]);
      expect(second.color, 0xFF000000);
      expect(second.points, [(x: 5.0, y: 6.0, width: 6.0)]);
    });

    test('a curve tool\'s point bends toward its control point on its way '
        'to the next, the width going from one end\'s to the other\'s', () {
      final read = parseClipVectorBody(
        vectorStrokeBytes(
          [(0, 0, 1), (40, 0, 3)],
          bends: [(20, 20), null],
        ),
      );

      final points = read.strokes.single.points;
      expect(points.first, (x: 0.0, y: 0.0, width: 4.0));
      expect(points.last, (x: 40.0, y: 0.0, width: 12.0));
      expect(points.length, greaterThan(20), reason: 'a step a pixel or less');
      // Half way along the curve: ¼ p0 + ½ control + ¼ p1.
      final middle = points[points.length ~/ 2];
      expect(middle.x, closeTo(20, 1));
      expect(middle.y, closeTo(10, 1));
      expect(middle.width, closeTo(8, 0.5));
    });

    test('a 104-byte point whose control point is 0,0 steps straight', () {
      final read = parseClipVectorBody(
        vectorStrokeBytes(
          [(0, 0, 1), (40, 0, 1)],
          bends: [(0, 0), null],
        ),
      );
      expect(read.strokes.single.points, hasLength(2));
    });

    test('a record of a kind this reader does not draw is counted, not '
        'drawn — and the flags the sample carries are drawn', () {
      final read = parseClipVectorBody(
        body([
          vectorStrokeBytes([(1, 1, 1)], flags: 2),
          vectorStrokeBytes([(1, 1, 1)], flags: 385),
          vectorStrokeBytes([(1, 1, 1)], flags: 17),
        ]),
      );
      expect(read.unread, 1);
      expect(read.strokes, hasLength(2));
    });

    test('🚨a body that does not end at its last record is refused — and so '
        'is a head of a size nobody has seen', () {
      final stroke = vectorStrokeBytes([(1, 1, 1)]);
      expect(
        () => parseClipVectorBody(body([stroke, Uint8List(8)])),
        throwsA(isA<ClipFormatException>()),
      );
      expect(
        () => parseClipVectorBody(Uint8List.sublistView(stroke, 0, 100)),
        throwsA(isA<ClipFormatException>()),
      );
      // Four bytes longer, so the odd head still ends at the data's end and
      // only its size is what is refused.
      final oddHead = Uint8List.fromList([...stroke, 0, 0, 0, 0]);
      ByteData.sublistView(oddHead).setUint32(0, 96);
      expect(
        () => parseClipVectorBody(oddHead),
        throwsA(isA<ClipFormatException>()),
      );
      final oddPoint = Uint8List.fromList([...stroke, 0, 0, 0, 0, 0, 0, 0, 0]);
      ByteData.sublistView(oddPoint).setUint32(8, 96);
      expect(
        () => parseClipVectorBody(oddPoint),
        throwsA(isA<ClipFormatException>()),
      );
    });

    test('a point that is not a number is refused, not drawn into a crash', () {
      expect(
        () => parseClipVectorBody(vectorStrokeBytes([(double.nan, 1, 1)])),
        throwsA(isA<ClipFormatException>()),
      );
      expect(
        () => parseClipVectorBody(
          vectorStrokeBytes(
            [(0, 0, 1), (9, 0, 1)],
            bends: [(double.infinity, 0), null],
          ),
        ),
        throwsA(isA<ClipFormatException>()),
      );
    });
  });

  group('laying', () {
    // 🔬735 dabs of a 300 px stroke at 2.4–6 px were 735 sizes, and a round
    // tip is a table a size: 230–270 ms of the 300 ms the stroke took.
    test('🚨each dab is in the form a stroke\'s dab is laid in — its size '
        'on the steps a pen\'s is, not the width that made it', () {
      final stroke = parseClipVectorBody(
        vectorStrokeBytes([(10, 10, 1), (300, 40, 0.2)], radius: 3),
      ).strokes.single;

      final dabs = clipVectorDabs(stroke, (x: 0, y: 0));

      expect(dabs.length, greaterThan(100), reason: 'premise: a line');
      expect(
        {for (final dab in dabs) dab.size}.length,
        greaterThan(1),
        reason: 'premise: it narrows',
      );
      for (final dab in dabs) {
        expect(
          identical(BrushTipStampCache.instance.resolveDab(dab), dab),
          isTrue,
          reason: 'a dab ${dab.size} across',
        );
      }
    });
  });

  group('drawing', () {
    // The app's grid — the one the engine lays on.
    const side = 128;

    ClipCelTarget canvas({
      double alpha = 1,
      int across = 64,
      PasteboardReach reach = PasteboardReach.none,
    }) => (
      left: 0,
      top: 0,
      wall: CanvasSize(width: across, height: 64).pasteboardAt(reach),
      alpha: alpha,
      tileSize: side,
    );

    /// The pixel (x, y) of [tiles] — the one tile a 64 × 64 canvas has, or
    /// none.
    (int, int, int, int) pixel(Map<TileCoord, BitmapTile> tiles, int x, int y) {
      if (tiles.isEmpty) {
        return (0, 0, 0, 0);
      }
      final at = (y * side + x) * 4;
      final bytes = tiles.values.single.pixels;
      return (bytes[at], bytes[at + 1], bytes[at + 2], bytes[at + 3]);
    }
    /// The tiles read back from the engine while [draw] runs: none, where
    /// the picture is handed on as the strokes landed it.
    Future<List<BitmapTile>> readBackWhile(Future<void> Function() draw) async {
      final asked = <BitmapTile>[];
      EngineTileLedger.debugBeforeRead = asked.addAll;
      addTearDown(() => EngineTileLedger.debugBeforeRead = null);
      await draw();
      EngineTileLedger.debugBeforeRead = null;
      return asked;
    }

    test('🎯a stroke lands where the layer puts it, as wide as its pen, in '
        'its colour', () async {
      final drawn = await clipVectorTiles(
        [
          vectorStrokeBytes(
            [(5, 13, 1), (45, 13, 1)],
            colour: (0, 0, 255),
            radius: 3,
          ),
        ],
        (x: 5, y: 7),
        canvas(),
      );

      expect(drawn.unread, 0);
      // The stroke runs 10 … 50 across at row 20, six across — opaque to a
      // level: the brush lands it, and the brush's own rounding is its.
      final (r, g, b, a) = pixel(drawn.tiles, 30, 20);
      expect((r, g, b), (0, 0, 255));
      expect(a, closeTo(255, 1));
      // Its line is row 20's top edge: rows 19 and 20 are its core, and the
      // rows beyond them the pen's soft rim.
      expect(pixel(drawn.tiles, 30, 19).$4, closeTo(255, 1));
      expect(pixel(drawn.tiles, 30, 17).$4, greaterThan(0));
      expect(pixel(drawn.tiles, 30, 22).$4, greaterThan(0));
      expect(pixel(drawn.tiles, 30, 25).$4, 0, reason: 'past its width');
      expect(pixel(drawn.tiles, 30, 14).$4, 0, reason: 'past its width');
      expect(pixel(drawn.tiles, 30, 13).$4, 0, reason: 'not where it is '
          'stored — the layer\'s offset moves it');
      expect(pixel(drawn.tiles, 56, 20).$4, 0, reason: 'past its end');
    });

    // ↩️Till 2026-12-29 each stroke's landing was waited for here, and the
    // layer's own tiles told nothing: what asked first whether they show
    // anything — a cel's block, as a frame is built — read them back (card
    // opening-a-clip-stalls-the-ui-at-its-two-ends).
    test('🚨this isolate waits for the GPU nowhere in it, nor for what its '
        'tiles show after', () async {
      Future<({Map<TileCoord, BitmapTile> tiles, int unread})> draw() =>
          clipVectorTiles(
            [
              vectorStrokeBytes([(10, 20, 1), (150, 20, 1)], radius: 3),
              vectorStrokeBytes([(30, 5, 1), (30, 50, 1)], radius: 3),
            ],
            (x: 0, y: 0),
            canvas(across: 192, alpha: 0.5),
          );
      await draw();
      final strokes = EngineStrokes.debugIdle;
      final waits = debugWaitsHere;
      final drawn = await draw();
      expect(strokes, greaterThan(0), reason: '⛔premise: they are kept');
      expect(
        EngineStrokes.debugIdle,
        strokes,
        reason: 'the stroke its tiles were told by is given back',
      );

      expect(drawn.tiles, hasLength(2));
      for (final tile in drawn.tiles.values) {
        expect(tile.isOnlyOnEngine, isTrue, reason: '⛔premise');
        expect(tile.hasInk, isTrue);
        expect(tile.inkBounds, isNotNull);
      }
      expect(debugWaitsHere, waits);
    });

    test('a tile the layer leaves no ink in is none of its tiles', () async {
      // The mask shows the first tile and hides the second.
      final block = Uint8List(256 * 256);
      for (var y = 0; y < 256; y += 1) {
        block.fillRange(y * 256, y * 256 + side, 255);
      }
      await collectGarbage();
      final slots = EngineTileLedger.instance.slotCount;
      final drawn = await clipVectorTiles(
        [
          vectorStrokeBytes([(10, 20, 1), (180, 20, 1)], radius: 3),
        ],
        (x: 0, y: 0),
        canvas(across: 192),
        mask: (
          attribute: offscreenAttributeBytes(
            width: 192,
            height: 64,
            columns: 1,
            rows: 1,
            colourChannels: 0,
            fill: 0,
          ),
          blocks: blockRecordsBytes({0: block}),
          left: 0,
          top: 0,
        ),
      );

      expect(drawn.tiles.keys, [TileCoord(x: 0, y: 0)]);
      expect(drawn.tiles.values.single.hasInk, isTrue);
      expect(
        EngineTileLedger.instance.slotCount - slots,
        lessThanOrEqualTo(1),
        reason: 'the other keeps no slot',
      );
    });

    test('the layer\'s opacity is baked over the whole picture, and a '
        'stroke\'s own opacity is its ceiling, however its dabs '
        'overlap', () async {
      final stroke = vectorStrokeBytes(
        [(10, 20, 1), (50, 20, 1)],
        radius: 4,
        opacity: 0.5,
      );
      final full = await clipVectorTiles([stroke], (x: 0, y: 0), canvas());
      final faint = await clipVectorTiles(
        [stroke],
        (x: 0, y: 0),
        canvas(alpha: 0.5),
      );

      expect(pixel(full.tiles, 30, 20).$4, closeTo(128, 1));
      expect(pixel(faint.tiles, 30, 20).$4, closeTo(64, 1));
    });

    test('the picture is baked through the layer\'s mask as a stored one '
        'is — where the mask stands on the canvas', () async {
      // The mask stands from x 20, hiding its first 16 columns; past its
      // edges its fill shows everything.
      final block = Uint8List(256 * 256);
      for (var y = 0; y < 256; y += 1) {
        for (var x = 16; x < 256; x += 1) {
          block[y * 256 + x] = 255;
        }
      }
      final drawn = await clipVectorTiles(
        [
          vectorStrokeBytes([(10, 20, 1), (50, 20, 1)], radius: 3),
        ],
        (x: 0, y: 0),
        canvas(),
        mask: (
          attribute: offscreenAttributeBytes(
            width: 64,
            height: 64,
            columns: 1,
            rows: 1,
            colourChannels: 0,
            fill: 1,
          ),
          blocks: blockRecordsBytes({0: block}),
          left: 20,
          top: 0,
        ),
      );

      expect(pixel(drawn.tiles, 30, 20).$4, 0, reason: 'the mask\'s x 10');
      expect(pixel(drawn.tiles, 40, 20).$4, closeTo(255, 1));
      expect(
        pixel(drawn.tiles, 15, 20).$4,
        closeTo(255, 1),
        reason: 'left of the mask',
      );
    });

    test('a mask that hides what lies past its box hides it there — what is '
        'left of where it stands is not drawn in', () async {
      final block = Uint8List(256 * 256)..fillRange(0, 256 * 256, 255);
      final drawn = await clipVectorTiles(
        [
          vectorStrokeBytes([(10, 20, 1), (50, 20, 1)], radius: 3),
        ],
        (x: 0, y: 0),
        canvas(),
        mask: (
          attribute: offscreenAttributeBytes(
            width: 64,
            height: 64,
            columns: 1,
            rows: 1,
            colourChannels: 0,
            fill: 0,
          ),
          blocks: blockRecordsBytes({0: block}),
          left: 20,
          top: 0,
        ),
      );

      expect(pixel(drawn.tiles, 30, 20).$4, closeTo(255, 1));
      expect(pixel(drawn.tiles, 15, 20).$4, 0, reason: 'left of the mask');
    });

    test('a line narrows toward a thin point as a pressed pen\'s does — and '
        'a point with no width, or less, lays nothing', () async {
      final drawn = await clipVectorTiles(
        [
          body([
            vectorStrokeBytes([
              (10, 20, 2),
              (40, 20, 0),
              (55, 20, -0.5),
            ], radius: 3),
            // A stroke with no width anywhere — nothing to size a pen by.
            vectorStrokeBytes([(10, 50, 0), (50, 50, 0)], radius: 3),
          ]),
        ],
        (x: 0, y: 0),
        canvas(),
      );
      /// How many rows of column [x] carry ink.
      int across(int x) => [
        for (var y = 0; y < 64; y += 1) pixel(drawn.tiles, x, y).$4,
      ].where((alpha) => alpha > 0).length;

      expect(across(12), greaterThan(across(25)), reason: 'twelve wide here');
      expect(across(25), greaterThan(across(36)), reason: 'narrower on');
      expect(across(36), greaterThan(0), reason: 'still a line');
      expect(across(48), 0, reason: 'nothing past the point with no width');
    });

    // 🗣️size-rack-0-7-under-the-brush-floor (유저 2026-10-17 「다른부분
    // 발견되는거있으면 법 통일」): a stroke under a pixel lands as the brush
    // lands one.
    test('a stroke narrower than a pixel lands as the one-pixel stroke '
        'does, lighter by its width', () async {
      // Below row 20's centre by more than a 0.6 dab's reach — ↩️where a
      // stroke that thin landed nothing.
      Future<int Function(int, int)> drawn(double width) async {
        final tiles = (await clipVectorTiles(
          [
            vectorStrokeBytes([
              (10.2, 20.85, 1),
              (50.2, 20.85, 1),
            ], radius: width / 2),
          ],
          (x: 0, y: 0),
          canvas(),
        )).tiles;
        return (x, y) => pixel(tiles, x, y).$4;
      }

      final whole = await drawn(1);
      expect(whole(30, 20), greaterThan(0), reason: 'premise: it draws');
      for (final width in [0.2, 0.6]) {
        final thin = await drawn(width);
        for (var x = 12; x < 49; x += 1) {
          for (final y in [19, 20, 21]) {
            expect(
              thin(x, y),
              closeTo(whole(x, y) * width, 2),
              reason: '$width wide at $x, $y',
            );
          }
        }
      }
    });

    test('a stroke off the canvas lands nothing, takes no tile of the '
        'engine\'s — and the strokes it cannot read are counted', () async {
      late final ({Map<TileCoord, BitmapTile> tiles, int unread}) drawn;
      final readBack = await readBackWhile(() async {
        drawn = await clipVectorTiles(
          [
            body([
              // Off the canvas, on the pasteboard a cel's own picture has.
              vectorStrokeBytes([(-30, 10, 1), (-20, 10, 1)]),
              vectorStrokeBytes([(1, 1, 1)], flags: 2),
            ]),
          ],
          (x: 0, y: 0),
          canvas(),
        );
      });
      expect(drawn.tiles, isEmpty);
      expect(drawn.unread, 1);
      expect(readBack, isEmpty, reason: 'the picture is the canvas\'s alone');
    });

    // 🗣️clip-cels-cut-at-the-canvas-Q1 (유저 2026-11-17): 「벽까지 담는다 —
    // 앱의 다른 셀과 같은 자리」.
    test('🎯with a pasteboard, a stroke past the paper lands up to its wall '
        'and no further', () async {
      // A quarter's wall stands 16 left of a 64-wide paper.
      final drawn = await clipVectorTiles(
        [
          vectorStrokeBytes([(-40, 10, 1), (-8, 10, 1)], radius: 3),
        ],
        (x: 0, y: 0),
        canvas(reach: PasteboardReach.quarter),
      );

      expect(drawn.tiles.keys, [TileCoord(x: -1, y: 0)]);
      // The tile left of the paper: its column 128 + x is the canvas's x.
      expect(pixel(drawn.tiles, 128 - 12, 10).$4, greaterThan(0));
      expect(pixel(drawn.tiles, 128 - 16, 10).$4, greaterThan(0));
      expect(
        pixel(drawn.tiles, 128 - 17, 10).$4,
        0,
        reason: 'past the wall, where the stroke still runs',
      );
    });

    test('a mask that shows what lies past its box shows it past the paper '
        'too, on every side', () async {
      // The mask's box is the paper, hiding all of it; past its edges its
      // fill shows everything. A quarter's wall stands 16 past each edge.
      final drawn = await clipVectorTiles(
        [
          body([
            vectorStrokeBytes([(-12, 30, 1), (75, 30, 1)], radius: 3),
            vectorStrokeBytes([(-10, -12, 1), (-10, 75, 1)], radius: 3),
          ]),
        ],
        (x: 0, y: 0),
        canvas(reach: PasteboardReach.quarter),
        mask: (
          attribute: offscreenAttributeBytes(
            width: 64,
            height: 64,
            columns: 1,
            rows: 1,
            colourChannels: 0,
            fill: 1,
          ),
          blocks: blockRecordsBytes({0: Uint8List(256 * 256)}),
          left: 0,
          top: 0,
        ),
      );
      int alphaAt(int x, int y) {
        final tile = drawn.tiles[TileCoord(
          x: (x / side).floor(),
          y: (y / side).floor(),
        )];
        return tile == null
            ? 0
            : tile.pixels[((y % side) * side + x % side) * 4 + 3];
      }

      expect(alphaAt(30, 30), 0, reason: 'the mask hides the paper');
      expect(alphaAt(-3, 30), greaterThan(0), reason: 'left of the paper');
      expect(alphaAt(70, 30), greaterThan(0), reason: 'right of it');
      expect(alphaAt(-10, -8), greaterThan(0), reason: 'above it');
      expect(alphaAt(-10, 70), greaterThan(0), reason: 'below it');
    });

    // 🗣️clip-vector-import-draws-with-the-c-brush-Q1 (유저 2026-11-11), and
    // card a-clip-vector-layer-is-read-back-to-be-tiled-again (관제
    // 2026-11-15: 「리드백은 그때까지 쌓인 GPU 일 전부를 기다린다」).
    test('🚨the strokes land on the engine, and the picture is not read '
        'back: the cel\'s tiles are the engine\'s alone', () async {
      late final ({Map<TileCoord, BitmapTile> tiles, int unread}) drawn;
      final readBack = await readBackWhile(() async {
        drawn = await clipVectorTiles(
          [
            vectorStrokeBytes([(10, 20, 1), (50, 20, 1)], radius: 3),
          ],
          (x: 0, y: 0),
          canvas(),
        );
      });
      expect(readBack, isEmpty, reason: 'read back to be cut again');
      expect(drawn.tiles.values.single.isOnEngine, isTrue);
      expect(pixel(drawn.tiles, 30, 20).$4, closeTo(255, 1));
    });

    test('a later stroke lies over the ones before it, in the file\'s '
        'order', () async {
      final drawn = await clipVectorTiles(
        [
          body([
            vectorStrokeBytes(
              [(10, 30, 1), (50, 30, 1)],
              colour: (255, 0, 0),
              radius: 4,
            ),
            vectorStrokeBytes(
              [(30, 10, 1), (30, 50, 1)],
              colour: (0, 0, 255),
              radius: 4,
            ),
          ]),
        ],
        (x: 0, y: 0),
        canvas(),
      );
      final (r, g, b, _) = pixel(drawn.tiles, 30, 30);
      expect((r, g, b), (0, 0, 255), reason: 'where the two cross');
      expect(pixel(drawn.tiles, 15, 30).$1, 255, reason: 'the first, alone');
    });

    // 🔬6,000 strokes at half opacity held 38,750 slots — 2,432 MB of the
    // pool — for a picture of 247 tiles (main PC, 2340 × 1654): each tile
    // laid over stayed as long as the one over it was the engine's alone.
    test('🚨a tile a stroke lays over is let go then: a layer holds its '
        'picture\'s tiles of the pool, not a tile for each stroke', () async {
      final ledger = EngineTileLedger.instance;
      // What earlier tests left goes first: the slots counted are this
      // layer's.
      await collectGarbageUntil(() => ledger.slotCount == 0);

      final drawn = await clipVectorTiles(
        [
          body([
            for (var k = 0; k < 20; k += 1)
              vectorStrokeBytes(
                [(10, 12.0 + 2 * k, 1), (50, 12.0 + 2 * k, 1)],
                opacity: 0.5,
                radius: 3,
              ),
          ]),
        ],
        (x: 0, y: 0),
        canvas(),
      );

      expect(drawn.tiles, hasLength(1), reason: 'premise: one tile, drawn');
      expect(
        ledger.slotCount,
        1,
        reason: 'the slots the layer holds once its picture has landed',
      );
    });

    group('🚨on the road the app takes — planned on a worker of its own, '
        'laid on this isolate', () {
      setUp(() => debugWorkersRunHere = false);
      tearDown(() => debugWorkersRunHere = true);

      /// Twelve strokes, none over another, each inside one tile of a
      /// canvas four tiles across.
      List<Uint8List> twelve() => [
        body([
          for (var k = 0; k < 12; k += 1)
            vectorStrokeBytes([
              (k % 4 * side + 20.0, 15.0 + k ~/ 4 * 17, 1),
              (k % 4 * side + 90.0, 15.0 + k ~/ 4 * 17, 1),
            ], radius: 3),
        ]),
      ];

      test('the picture is the one drawn here', () async {
        Future<Map<TileCoord, BitmapTile>> drawn() async =>
            (await clipVectorTiles(
              twelve(),
              (x: 0, y: 0),
              canvas(across: 4 * side),
            )).tiles;

        final there = await drawn();
        debugWorkersRunHere = true;
        final here = await drawn();

        expect(there, hasLength(4), reason: 'premise: every tile is drawn in');
        expect(there.keys, here.keys);
        expect(
          [for (final tile in there.values) tile.pixels],
          [for (final tile in here.values) tile.pixels],
        );
      });

      test('the worker hands over a stroke at a time: the app has its turn '
          'between any two it lays', () async {
        // The first stroke of a run opens the engine's kernels: out of the
        // way, so the strokes counted land a turn each.
        await clipVectorTiles(twelve(), (x: 0, y: 0), canvas(across: 4 * side));
        final ledger = EngineTileLedger.instance;
        // A turn of this isolate's each time it has one, and how many slots
        // the ledger has then: the first stroke in a tile takes one, and a
        // stroke over it takes one as it lets one go.
        final turns = <int>[];
        var turning = true;
        void turn() {
          turns.add(ledger.slotCount);
          if (turning) {
            Timer.run(turn);
          }
        }

        turn();
        await clipVectorTiles(twelve(), (x: 0, y: 0), canvas(across: 4 * side));
        turning = false;

        final most = [
          for (var at = 1; at < turns.length; at += 1)
            turns[at] - turns[at - 1],
        ].reduce((a, b) => a > b ? a : b);
        expect(most, 1, reason: 'the most strokes laid between two turns');
      });

      test('strokes that would not read are refused by name', () async {
        await expectLater(
          clipVectorTiles(
            [
              body([vectorStrokeBytes([(1, 1, 1)]), Uint8List(8)]),
            ],
            (x: 0, y: 0),
            canvas(),
          ),
          throwsA(isA<ClipFormatException>()),
        );
      });
    });
  });
}
