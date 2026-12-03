import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/a_landing_made_again.dart';
import '../helpers/the_apps_engine_let_go.dart';
import '../helpers/tiles_on_the_engine.dart';

// A cel, by the name a painter gives one.
const _cel = (1, 1);

/// The box a landing tells ([landedOn]'s `telling`), no scan's.
const _said = (left: 1, top: 2, rightExclusive: 3, bottomExclusive: 4);

/// A landing that, made again, leaves each tile as the one under it.
final class _LeavesAsItWas implements LandsAgain {
  @override
  List<LandedTile> again(List<TileAsk> asks) => [
    for (final _ in asks) (change: GpuChange.same, tile: null),
  ];

  @override
  void countHeld(void Function(Object what, int bytes) count) {}
}

/// 🗣️유저 2026-11-19 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q2):
/// 「픽셀 대신 「한 일의 기록」을 들고, 잃으면 다시 그린다」 — a tile whose
/// device went before its copy came, and whose landing said how it is made
/// (`LandsAgain`), reads as itself: that landing made once more, over the
/// tile it landed on, on the engine that stands then (`EngineTileLedger`).
/// With no such word it reads as the tile it landed on
/// (a_tile_lost_with_its_device_reads_as_what_it_landed_on_test.dart).
///
/// On engines and ledgers of the test's own — the one that goes, and the
/// one a landing is made again on — but where the law reads which ledger
/// is the app's: those are the last, and each loses the app's engine.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;
  late GpuEngine nextEngine;
  late EngineTileLedger next;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
    nextEngine = GpuEngine.onFirstAdapter();
    next = EngineTileLedger(nextEngine);
  });
  // Freed with their test: a tile collected after lets go of nothing
  // (`GpuPool.release`). ↩️Left, a pool kept its engine's device: 🔬+886 MB
  // a test of two (보드/인프라, 11-25 — card a-test-file-of-two-engines-a-
  // test-grows-past-the-8-gb-cut).
  tearDown(() {
    ledger.free();
    next.free();
    engine.close();
    nextEngine.close();
  });

  /// A tile of [value] at every byte, its bytes here.
  BitmapTile tileOf(int value) => BitmapTile(
    size: gpuTileSide,
    pixels: Uint8List(gpuTileBytes)..fillRange(0, gpuTileBytes, value),
  );

  test('its device gone before its copy came, a tile whose landing said how '
      'it is made reads as itself — that landing made again, of its place '
      'in it and over the tile it landed on — and keeps what its maker '
      'said of its ink', () {
    final adds = LandingThatAdds(2, () => next);
    final under = tileOf(7);
    final [_, second] = landedOn(
      ledger,
      [under, under],
      9,
      again: adds,
      telling: (left: 1, top: 2, right: 3, bottom: 4),
    );
    expect(second.isOnlyOnEngine, isTrue, reason: '⛔premise: no copy here');

    engine.debugLose();

    expect(second.pixels, everyElement(9));
    final (:column, :row, under: over) = adds.asked.single.first;
    expect((column, row), (1, 0));
    expect(over, same(under));
    expect(second.hasInk, isTrue);
    expect(second.inkBounds, _said);
  });

  test('a tile that landed on none is made again over none', () {
    final adds = LandingThatAdds(2, () => next);
    final tile = landedOn(ledger, [null], 2, again: adds).single;

    engine.debugLose();

    expect(tile.pixels, everyElement(2));
    expect(adds.asked.single.single.under, isNull);
  });

  test('a tile that landed on one whose own copy had not come is made '
      'again over that one, made again', () {
    final adds = LandingThatAdds(2, () => next);
    final first = landedOn(ledger, [tileOf(7)], 9, again: adds).single;
    final second = landedOn(ledger, [first], 11, again: adds).single;

    engine.debugLose();

    expect(second.pixels, everyElement(11));
    expect(first.pixels, everyElement(9));
  });

  // 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓐ
  // (브러시/렌더링 2026-12-01 08:56 ②): a rest made the tile it landed on
  // a shell in place — the same tile, kept as the one under it.
  test('a tile that landed on one made a shell is made again over that '
      'shell — read where its cel keeps it, not made again', () {
    final adds = LandingThatAdds(2, () => next);
    final first = landedOn(ledger, [tileOf(7)], 9, again: adds).single;
    BitmapSurface aCelOf(BitmapTile tile) => BitmapSurface(
      canvasSize: CanvasSize(width: gpuTileSide, height: gpuTileSide),
      tileSize: gpuTileSide,
      tiles: {TileCoord(x: 0, y: 0): tile},
    );
    var readsAgain = 0;
    ledger.shellOf(
      aCelOf(first),
      readAgain: () {
        readsAgain += 1;
        return aCelOf(tileOf(9));
      },
      lost: () {},
    );
    final second = landedOn(ledger, [first], 11, again: adds).single;

    engine.debugLose();

    expect(second.pixels, everyElement(11));
    expect(adds.asked.single.single.under, same(first));
    expect(readsAgain, greaterThan(0), reason: 'what its cel keeps was read');
    expect(first.pixels, everyElement(9));
    expect(adds.asked, hasLength(1), reason: 'the shell was not made again');
  });

  // 🔬Found by reading, before any run (2026-11-19): a tile made again
  // INSIDE the store that asked for its bytes lands on the ledger that is
  // storing — which stores the tile it lands on then and there —, and the
  // store around it, which had listed that tile as one with no slot, gave
  // it a second.
  for (final (order, named) in [
    ((int a, int b) => [a, b], 'the one it landed on first'),
    ((int a, int b) => [b, a], 'the one it landed on last'),
  ]) {
    test('asked their slots together by the ledger of the next engine — '
        '$named — a lost tile and the lost tile it landed on are each '
        'stored once', () {
      final adds = LandingThatAdds(2, () => next);
      final under = tileOf(7);
      final first = landedOn(ledger, [under], 9, again: adds).single;
      final second = landedOn(ledger, [first], 11, again: adds).single;
      final both = [first, second];

      engine.debugLose();
      final slots = next.held(
        (hold) => hold.slotsOf(_cel, [for (final at in order(0, 1)) both[at]]),
      );

      expect(slots.toSet(), hasLength(2));
      expect(second.pixels, everyElement(11));
      expect(first.pixels, everyElement(9));
      expect(adds.made, hasLength(2), reason: '⛔premise: both made again');
      // The tile under both, the two, and the two made to read them.
      expect(next.slotCount, 5);
    });
  }

  test('a landing that leaves a tile as it was, made again, gives the bytes '
      'of the tile under it', () {
    final tile = landedOn(
      ledger,
      [tileOf(7)],
      7,
      again: _LeavesAsItWas(),
      telling: (left: 1, top: 2, right: 3, bottom: 4),
    ).single;

    engine.debugLose();

    expect(tile.pixels, everyElement(7));
    expect(tile.inkBounds, _said, reason: 'made again: nothing is forgotten');
  });

  test('a tile read here keeps how it was made no longer', () {
    final adds = LandingThatAdds(2, () => next);
    final tile = landedOn(ledger, [tileOf(7)], 9, again: adds).single;

    expect(tile.pixels, everyElement(9));

    expect(ledger.madeBy(tile), isNull);
    expect(adds.asked, isEmpty);
  });

  test('made again on an engine that refuses in its turn, a tile reads as '
      'the tile it landed on, and forgets what its maker said of its ink', () {
    final refused = LandingRefused();
    final tile = landedOn(ledger, [tileOf(7)], 9, again: refused).single;
    const said = (left: 1, top: 2, rightExclusive: 3, bottomExclusive: 4);
    tile.rememberInkBounds(said);

    engine.debugLose();

    expect(tile.pixels, everyElement(7));
    expect(refused.asked, 1);
    expect(tile.inkBounds, tileOf(7).inkBounds);
  });

  // ⚠️Last, the two of the app's own engine: a device that is gone is gone
  // for its process, and the test after finds the next engine.
  test('while the app still stands on the engine that is gone there is '
      'nothing to make a tile on: it reads as the tile it landed on', () {
    final adds = LandingThatAdds(2, () => fail('made again on the engine that is gone'));
    final tile = landedOn(EngineTileLedger.instance, [
      tileOf(7),
    ], 9, again: adds).single;

    theAppsEngineLost();
    addTearDown(letTheGoneAppGpuEngineGo);

    expect(tile.pixels, everyElement(7));
    expect(adds.asked, isEmpty);
  });

  test('once the app stands on another engine, a tile of the one it let go '
      'is made again there', () {
    final adds = LandingThatAdds(2, () => EngineTileLedger.instance);
    final gone = EngineTileLedger.instance;
    final tile = landedOn(gone, [tileOf(7)], 9, again: adds).single;

    theAppsEngineLostAndLetGo();

    expect(tile.pixels, everyElement(9));
    expect(adds.asked, hasLength(1));
    expect(EngineTileLedger.instance, isNot(same(gone)));
  });
}
