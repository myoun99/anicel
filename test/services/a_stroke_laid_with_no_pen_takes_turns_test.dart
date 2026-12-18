import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/placed_tile.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/brush_stroke_landing.dart';
import 'package:anicel/src/services/step_aside.dart';

/// 🗣️관제 2026-11-15 (card clip-vector-import-draws-with-the-c-brush):
/// 「획을 조각내 여러 턴에 쌓고 마지막에 한 번 착지」 — a stroke laid with
/// no pen, a vector layer's an import draws, piles its dabs over turns of
/// the app's isolate and lands once the GPU is through with them, waited
/// for off the isolate ([strokeLandedOverTurns]): what it lands is what
/// the one door lands ([strokeLandedOn]).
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
    int? piledAtDone;
    await strokeLandedOverTurns(
      empty(),
      long(),
      done: () async => piledAtDone = piled(),
    );
    going = false;
    expect(piledAtDone, 3, reason: '1,300 dabs, 512 a turn');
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
    await strokeLandedOverTurns(empty(), fresh, done: () async {});
    going = false;
    expect(
      seen.takeWhile((piled) => piled == 0).length,
      greaterThan(1),
      reason: 'turns of the app\'s between its tips, and none piled yet',
    );
  });

  test('🚨it lands once the GPU is through with its piles, not before',
      () async {
    final through = Completer<void>();
    var landed = false;
    final landing = strokeLandedOverTurns(
      empty(),
      long(),
      done: () => through.future,
    ).then((tiles) {
      landed = true;
      return tiles;
    });
    await pumpEventQueue();
    expect(landed, isFalse);

    through.complete();
    expect(await landing, isNotEmpty);
  });

  test('what it lands is what the one door lands, byte for byte', () async {
    final once = strokeLandedOn(empty(), long());
    final overTurns = await strokeLandedOverTurns(
      empty(),
      long(),
      done: () async {},
    );
    expect(once, isNotEmpty, reason: '⛔premise: the stroke lays ink');
    expect(bytesOf(overTurns), bytesOf(once));
  });
}
