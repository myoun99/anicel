// The first stroke compiles the kernels and the pool's: tens of seconds on
// a machine this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuStand;

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart' show appGpuEngine;
import 'package:anicel/src/services/import/clip_cel_raster.dart';
import 'package:anicel/src/services/import/clip_vector_raster.dart';

import 'clip_test_builder.dart';

/// 🚨A VECTOR LAYER'S PICTURE LANDS WITH NO TURN OF THE ENGINE'S THREAD
/// WAITED FOR HERE (card opening-a-clip-stalls-the-ui-at-its-two-ends,
/// 2026-12-29): its slots are told at once and the picture laid in them on
/// the engine's thread, behind the strokes it is made of
/// (`GpuComposite.landOnItsWay`), and what reads it reads what was laid.
///
/// ↩️Its landing asked the GPU nothing, and still waited there for every
/// stroke the layers beside it had handed over: a .clip's layers open eight
/// at a time.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Two tiles of the app's grid across, one down.
  const target = (
    left: 0,
    top: 0,
    wall: PasteboardWall(
      CanvasSize(width: 256, height: 128),
      PasteboardReach.none,
    ),
    alpha: 0.5,
    tileSize: 128,
  );

  /// Hides the canvas's first 100 columns.
  ClipStoredMask hidingTheLeft() {
    final block = Uint8List(256 * 256);
    for (var y = 0; y < 256; y += 1) {
      block.fillRange(y * 256 + 100, (y + 1) * 256, 255);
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

  /// The bytes of the layer's tiles, drawn through its alpha and its mask.
  Future<Map<TileCoord, Uint8List>> drawn() async {
    final (:tiles, unread: _) = await clipVectorTiles(
      [
        vectorStrokeBytes(
          [(20, 40, 1), (230, 90, 1)],
          colour: (200, 40, 10),
          radius: 9,
        ),
      ],
      (x: 0, y: 0),
      target,
      mask: hidingTheLeft(),
    );
    return {
      for (final MapEntry(:key, :value) in tiles.entries)
        key: Uint8List.fromList(value.pixels),
    };
  }

  test('🚨a layer\'s picture lands with the engine\'s thread standing still, '
      'and is the picture it lands as with none', () async {
    // The kernels compiled, and the pool's page made: the engine's thread's
    // work, which stands still below.
    final shown = await drawn();
    int alphaAt(int x, int y) =>
        shown[TileCoord(x: x ~/ 128, y: 0)]![(y * 128 + x % 128) * 4 + 3];
    expect(shown, hasLength(2), reason: '⛔premise: over both tiles');
    expect(alphaAt(60, 52), 0, reason: '⛔premise: behind the mask');
    expect(alphaAt(180, 77), closeTo(128, 1), reason: '⛔premise: at half');
    await appGpuEngine.done();

    late final GpuStand stand;
    bool? stood;
    debugBeforeTheLayerLands = () {
      stand = appGpuEngine.debugStandHold();
      // Once the turn that lands it is over.
      scheduleMicrotask(() => stood = stand.letGo());
    };
    addTearDown(() => debugBeforeTheLayerLands = null);
    final standing = await drawn();

    expect(stood, isNotNull, reason: '⛔premise: the thread stood as it landed');
    expect(stood, isTrue, reason: 'a turn of the engine\'s thread waited for');
    expect(standing, shown);
  });
}
