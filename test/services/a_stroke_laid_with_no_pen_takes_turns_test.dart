import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, debugWaitsHere;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/placed_tile.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_stroke_landing.dart';
import 'package:anicel/src/services/step_aside.dart';

import '../helpers/collect_garbage.dart';

/// 🗣️관제 2026-11-15 (card clip-vector-import-draws-with-the-c-brush):
/// 「획을 조각내 여러 턴에 쌓고 마지막에 한 번 착지」 — a stroke laid with
/// no pen, a vector layer's an import draws, piles its dabs over turns of
/// the app's isolate and is told what its landing changed, the isolate
/// waiting for no GPU ([strokeLandedOverTurns]): what it lands is what the
/// one door lands ([strokeLandedOn]).
void main() {
  const canvasSize = CanvasSize(width: 512, height: 256);

  // The turns of the event loop are what these watch; a test steps aside
  // by a microtask unless it asks ([stepsAsideToTheEventLoop]).
  setUp(() => stepsAsideToTheEventLoop = true);
  tearDown(() => stepsAsideToTheEventLoop = false);

  BitmapSurface empty() => BitmapSurface(
    canvasSize: canvasSize,
    pasteboardReach: PasteboardReach.none,
    tileSize: 128,
  );

  /// 1,300 dabs, back and forth over the canvas: three turns' piles.
  BrushDabSequence long() => BrushDabSequence([
    for (var i = 0; i < 1300; i += 1)
      BrushDab(
        center: CanvasPoint(
          x: 20 + (i % 470).toDouble(),
          y: 30 + (i ~/ 470) * 80.0,
        ),
        color: 0xFF2266AA,
        size: 9,
        opacity: 1,
        flow: 0.4,
        hardness: 0.8,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: i,
      ),
  ]);

  Map<String, List<int>> bytesOf(List<PlacedTile> tiles) => {
    for (final (:coord, :tile) in tiles) '$coord': tile.pixels.toList(),
  };

  test('🚨a long stroke gives the app its turns between its piles, a '
      'turn\'s dabs each', () async {
    final first = BrushLiveStrokeRasterizer.debugPiles;
    int piled() => BrushLiveStrokeRasterizer.debugPiles - first;
    final seen = <int>{};
    var going = true;
    void turn() {
      if (going) {
        seen.add(piled());
        Timer.run(turn);
      }
    }

    Timer.run(turn);
    await strokeLandedOverTurns(empty(), long());
    going = false;
    expect(piled(), 3, reason: '1,300 dabs, 512 a turn');
    expect(seen, containsAll([1, 2]), reason: 'the app\'s turns between');
  });

  test('🚨a stroke whose tips are new to the app makes them over turns, '
      'before its first pile', () async {
    // Eighty small circles never laid before — a quarter pixel apart, at
    // four hardnesses no other stroke here lays — each read by area, so
    // each a table the size of its square made anew: tens of
    // milliseconds of this isolate's on any machine that runs these.
    final fresh = BrushDabSequence([
      for (var i = 0; i < 80; i += 1)
        BrushDab(
          center: CanvasPoint(x: 20 + i * 5.0, y: 60),
          color: 0xFF2266AA,
          size: 0.25 + (i % 20) * 0.25,
          opacity: 1,
          flow: 0.4,
          hardness: 0.6137 + (i ~/ 20) * 0.01,
          tipShape: BrushTipShape.round,
          pressure: 1,
          sequence: i,
        ),
    ]);
    final first = BrushLiveStrokeRasterizer.debugPiles;
    final seen = <int>[];
    var going = true;
    void turn() {
      if (going) {
        seen.add(BrushLiveStrokeRasterizer.debugPiles - first);
        Timer.run(turn);
      }
    }

    Timer.run(turn);
    await strokeLandedOverTurns(empty(), fresh);
    going = false;
    expect(
      seen.takeWhile((piled) => piled == 0).length,
      greaterThan(1),
      reason: 'turns of the app\'s between its tips, and none piled yet',
    );
  });

  // ↩️Till 2026-12-29 the piles alone were waited for off this isolate, and
  // the landing compared on it (card opening-a-clip-stalls-the-ui-at-its-
  // two-ends).
  test('🚨this isolate waits for the GPU nowhere in it', () async {
    final before = debugWaitsHere;
    strokeLandedOn(empty(), long());
    final waited = debugWaitsHere;
    expect(waited, greaterThan(before), reason: '⛔premise: the one door does');

    expect(await strokeLandedOverTurns(empty(), long()), isNotEmpty);
    expect(debugWaitsHere, waited);
  });

  /// A line of dabs from [from] to [to], [erase] or not.
  BrushDabSequence line(
    ({double x, double y}) from,
    ({double x, double y}) to, {
    double size = 40,
    double hardness = 1,
    double flow = 1,
    bool erase = false,
  }) => BrushDabSequence([
    for (var i = 0; i <= 60; i += 1)
      BrushDab(
        center: CanvasPoint(
          x: from.x + (to.x - from.x) * i / 60,
          y: from.y + (to.y - from.y) * i / 60,
        ),
        color: 0xFF2266AA,
        size: size,
        opacity: 1,
        flow: flow,
        hardness: hardness,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: i,
        erase: erase,
      ),
  ]);

  /// A band across the first tile and just into the second, a spot in the
  /// tile below the second, and a band in the last two.
  BitmapSurface inked() {
    var surface = empty();
    for (final stroke in [
      line((x: 40, y: 60), (x: 125, y: 60)),
      line((x: 150, y: 200), (x: 160, y: 204), size: 12),
      line((x: 300, y: 200), (x: 480, y: 200)),
    ]) {
      surface = surface.putMaterializedTiles(strokeLandedOn(surface, stroke));
    }
    return surface;
  }

  for (final (name, base, stroke, lands) in [
    (
      'a long one over nothing',
      empty,
      long(),
      [(0, 0), (1, 0), (2, 0), (3, 0), (0, 1), (1, 1), (2, 1)],
    ),
    (
      'one inside the ink of one tile, and past it into the next',
      inked,
      line((x: 45, y: 60), (x: 200, y: 60), size: 8),
      [(1, 0)],
    ),
    (
      'one inside the ink that is there: nothing changed',
      inked,
      line((x: 45, y: 60), (x: 100, y: 60), size: 8),
      <(int, int)>[],
    ),
    (
      'an eraser that takes a tile\'s last ink, part of another\'s, and '
          'crosses one with none',
      inked,
      line((x: 155, y: 202), (x: 60, y: 85), erase: true),
      [(0, 0), (1, 1)],
    ),
    (
      'one whose rim reaches a tile, and leaves no ink in it',
      empty,
      line((x: 108.05, y: 60), (x: 108.05, y: 61), hardness: 0, flow: 0.02),
      [(0, 0)],
    ),
  ]) {
    test('what it lands is what the one door lands, tile for tile and byte '
        'for byte: $name', () async {
      final once = strokeLandedOn(base(), stroke);
      expect(
        {for (final (:coord, tile: _) in once) (coord.x, coord.y)},
        lands.toSet(),
        reason: '⛔premise: the scene is what it says',
      );
      final under = base();
      await collectGarbage();
      final slots = EngineTileLedger.instance.slotCount;
      final overTurns = await strokeLandedOverTurns(under, stroke);
      expect(
        EngineTileLedger.instance.slotCount - slots,
        // At most: what an earlier test left may be collected meanwhile.
        lessThanOrEqualTo(
          overTurns.where((one) => one.tile.isOnlyOnEngine).length,
        ),
        reason: 'a tile it changed nothing of keeps no slot',
      );
      expect(bytesOf(overTurns), bytesOf(once));
    });
  }

  test('🚨a stroke the engine puts none of fails as the one door\'s does, '
      'never as tiles with nothing in them', () async {
    addTearDown(letTheGoneAppGpuEngineGo);
    final landing = strokeLandedOverTurns(empty(), long());
    // It has piled its first turn's and steps aside.
    Timer.run(appGpuEngine.debugLose);
    await expectLater(landing, throwsA(isA<GpuRefused>()));
  });
}
