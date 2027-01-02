// The first stroke compiles the kernels and the pool's: tens of seconds on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/import/clip_cel_raster.dart';
import 'package:anicel/src/services/import/clip_vector_raster.dart';

import '../../helpers/the_apps_engine_let_go.dart';
import 'clip_test_builder.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 — a .clip
/// vector layer's tiles are the engine's alone as it lands, their record
/// their copy (`ClipLayerLandsAgain`), and the device that goes then takes
/// them. Each reads as itself all the same once the app stands on another
/// engine: the layer's strokes drawn again from the file's bodies and
/// landed through its alpha and mask, byte for byte what it was.
///
/// On the app's own engine, which each test loses: the one after it finds
/// the next.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const side = 128;

  /// A canvas three tiles across and two down, its layer at [alpha].
  ClipCelTarget canvas({double alpha = 1}) => (
    left: 0,
    top: 0,
    wall: const CanvasSize(
      width: 384,
      height: 256,
    ).pasteboardAt(PasteboardReach.none),
    alpha: alpha,
    tileSize: side,
  );

  /// Two strokes of two colours, across four of the canvas's tiles, one of
  /// them bent.
  final bodies = [
    vectorStrokeBytes(
      [(20, 40, 1), (200, 60, 0.5), (360, 200, 1)],
      colour: (200, 40, 10),
      opacity: 0.8,
      radius: 6,
    ),
    vectorStrokeBytes(
      [(60, 220, 0.3), (300, 30, 1)],
      colour: (10, 90, 220),
      radius: 4,
      bends: [(150, 150), null],
    ),
  ];

  /// A mask that hides the canvas's first 100 columns, standing at its
  /// top-left; past its box its fill shows everything.
  ClipStoredMask hidingTheLeft() {
    final block = Uint8List(256 * 256);
    for (var y = 0; y < 256; y += 1) {
      for (var x = 100; x < 256; x += 1) {
        block[y * 256 + x] = 255;
      }
    }
    return (
      attribute: offscreenAttributeBytes(
        width: 256,
        height: 256,
        columns: 1,
        rows: 1,
        colourChannels: 0,
        fill: 1,
      ),
      blocks: blockRecordsBytes({0: block}),
      left: 0,
      top: 0,
    );
  }

  /// The layer drawn twice: the tiles read while their engine stands —
  /// what was shown — and the ones whose device goes with those the engine
  /// alone holds, read once the app stands on the next engine.
  Future<void> expectDrawnAgain(
    ClipCelTarget target, {
    ClipStoredMask? mask,
  }) async {
    Future<Map<TileCoord, BitmapTile>> drawn() async =>
        (await clipVectorTiles(bodies, (x: 4, y: -2), target, mask: mask))
            .tiles;
    final shown = {
      for (final MapEntry(:key, :value) in (await drawn()).entries)
        key: Uint8List.fromList(value.pixels),
    };
    final lost = {
      for (final MapEntry(:key, :value) in (await drawn()).entries)
        if (value.isOnlyOnEngine) key: value,
    };
    expect(lost, hasLength(greaterThan(1)), reason: '⛔premise: no copy here');
    expect(lost.keys, everyElement(isIn(shown.keys)));
    expect(
      shown.values.any((bytes) => bytes.any((byte) => byte != 0)),
      isTrue,
      reason: '⛔premise: the layer shows something',
    );
    final ledger = EngineTileLedger.instance;
    expect(
      [for (final tile in lost.values) ledger.madeBy(tile)],
      everyElement(isA<ClipLayerLandsAgain>()),
      reason: 'each keeps how it is drawn again',
    );

    theAppsEngineLostAndLetGo();

    for (final MapEntry(key: coord, value: tile) in lost.entries) {
      expect(tile.pixels, shown[coord], reason: 'the tile at $coord');
    }
  }

  test('a layer at its whole alpha is drawn again as it landed', () async {
    await expectDrawnAgain(canvas());
  });

  test('a fainter layer is drawn again as faint', () async {
    await expectDrawnAgain(canvas(alpha: 0.45));
  });

  test('a layer under its mask is drawn again under it', () async {
    await expectDrawnAgain(canvas(alpha: 0.7), mask: hidingTheLeft());
  });

  // F-627 (🗣️유저 2026-12-01 「RAM에 남는 그림 항목? 아직 뭐가 있는지
  // 확인하고」): what the record keeps here, to draw the layer again.
  test('a layer\'s record holds its strokes and its mask as the file '
      'stores them', () async {
    final mask = hidingTheLeft();
    final tiles = (await clipVectorTiles(
      bodies,
      (x: 4, y: -2),
      canvas(),
      mask: mask,
    )).tiles.values;
    final record = EngineTileLedger.instance.madeBy(
      tiles.firstWhere((tile) => tile.isOnlyOnEngine),
    )!;
    final held = <(Object, int)>[];
    record.countHeld((what, bytes) => held.add((what, bytes)));

    expect(held, [
      for (final body in bodies) (body, body.lengthInBytes),
      (mask.attribute, mask.attribute.lengthInBytes),
      (mask.blocks, mask.blocks.lengthInBytes),
    ]);
  });
}
