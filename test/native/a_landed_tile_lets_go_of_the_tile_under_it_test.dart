@Tags(['gc'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/collect_garbage.dart';
import '../helpers/tiles_on_the_engine.dart';

/// A tile the engine alone holds keeps the tile it landed on — what it
/// reads as where a device goes with its pixels (🗣️gpu-canonical-store-Q11,
/// 유저 2026-11-10: 「RAM 에 사본을 두고 앱을 유지한다」) — and no longer
/// than that: once its copy is here, or its slot is let go, the tile under
/// it is whoever else's to keep. A stroke lands a tile at every frame, on
/// the cel's own; one kept past its use would be a cel's old picture held
/// for as long as the ledger stands.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
  });
  // The ledger is freed with its test: a tile collected after lets go of
  // nothing (`GpuPool.release`; card a-test-file-of-two-engines-a-test-
  // grows-past-the-8-gb-cut).
  tearDown(() {
    ledger.free();
    engine.close();
  });

  /// A tile landed on one of its own making, and that one held weakly. In
  /// a call of its own: a tile is Finalizable, and a method called on it
  /// in a test would keep it alive to the end of that test.
  (BitmapTile, WeakReference<BitmapTile>) landedOnOne() {
    final under = BitmapTile.blank(size: gpuTileSide);
    return (landedOn(ledger, [under], 9).single, WeakReference(under));
  }

  test('the tile under one the engine alone holds is kept', () async {
    final (landed, under) = landedOnOne();

    await collectGarbage();

    expect(landed.isOnlyOnEngine, isTrue, reason: '⛔premise');
    expect(under.target, isNotNull);
  });

  test('it is let go once the copy of what landed on it is here', () async {
    final (landed, under) = landedOnOne();

    await ledger.copyHereABatch();
    await collectGarbageUntil(() => under.target == null);

    expect(landed.isOnlyOnEngine, isFalse, reason: '⛔premise');
    expect(under.target, isNull);
  });

  test('it is let go once what landed on it is read here', () async {
    final (landed, under) = landedOnOne();

    expect(landed.pixels, everyElement(9));
    await collectGarbageUntil(() => under.target == null);

    expect(under.target, isNull);
  });

  // 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓐ
  // (관제 2026-12-01 07:40 · 브러시/렌더링 08:56): a rest makes a shell of
  // a tile the engine alone holds of a cel kept as it is, in place — and
  // its cel's kept bytes say all of it.
  test('it is let go once what landed on it is made a shell', () async {
    final (landed, under) = landedOnOne();

    ledger.shellOf(
      BitmapSurface(
        canvasSize: CanvasSize(width: gpuTileSide, height: gpuTileSide),
        tileSize: gpuTileSide,
        tiles: {TileCoord(x: 0, y: 0): landed},
      ),
      readAgain: () => fail('its slot stands: nothing read again'),
      lost: () {},
    );
    await collectGarbageUntil(() => under.target == null);

    expect(landed.isOnlyOnEngine, isFalse, reason: '⛔premise');
    expect(landed.hasItsBytesHere, isFalse, reason: '⛔premise: not read');
    expect(under.target, isNull);
  });

  test('it is let go with the slot of what landed on it', () async {
    final (landed, under) = landedOnOne();

    ledger.retire(landed);
    await collectGarbageUntil(() => under.target == null);

    expect(under.target, isNull);
  });

  // 🗣️관제 2026-12-01 (card a-transform-box-that-ended-keeps-its-mask-and-
  // pictures-alive): what is laid over a tile is kept beside it, keyed by
  // it — cel_text_laying's laid pairs. 🔬The Surface, S5_BA cut 352, a
  // transform box opened and cancelled five times: held by the slot of what
  // landed on it, the float's tile kept the very tile whose slot held it,
  // and neither went — nor the pictures and the mask the float's tile
  // keeps, 54–123 MB a box.
  test('what landed on it goes though it keeps that beside it', () async {
    // In a call of its own, so neither tile is alive past it.
    WeakReference<BitmapTile> keptBesideTheOneUnder() {
      final (landed, under) = landedOnOne();
      besideIt[under.target!] = landed;
      return WeakReference(landed);
    }

    final landed = keptBesideTheOneUnder();
    await collectGarbageUntil(() => landed.target == null);

    expect(landed.target, isNull);
  });
}

/// What a tile keeps beside it, keyed by it, as a laid text's tile is
/// (`cel_text_laying.dart`): alive for the whole file, so what goes is let
/// go by the tile it is keyed by, never with the table.
final Expando<BitmapTile> besideIt = Expando<BitmapTile>('beside it');
