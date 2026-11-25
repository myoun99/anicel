import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, debugWaitsHere;
import 'package:anicel/src/native/engine_selection_masks.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/poll_until.dart';

/// 🚨★A SELECTION'S RUNS TOLD WAIT FOR NO GPU HERE (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3 「선택 런」, 공통
/// 2026-11-25): folded, counted and read on the engine's thread
/// (`GpuSelectionMasks.toldRuns`), and the same runs the door its caller
/// waits at reads (`GpuSelectionMasks.runs`). ↩️That door was the only
/// one: a selection's ants, its mask for a lift or a clip and a shape's
/// fill each stood on the UI's thread for the GPU.
void main() {
  opensTheEnginesScreens();

  final region = CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(left: 10, top: 5, right: 50, bottom: 30),
  ).combinedWith(
    CanvasSelectionShape.rect(left: 20, top: 10, right: 40, bottom: 25),
    SelectionCombineMode.subtract,
  )!;
  const box = (left: 0, top: 0, width: 64, height: 40);

  Future<List<List<int>>> told(
    ({int left, int top, int width, int height}) box,
  ) async => [
    for (final row in await EngineSelectionMasks.kernels.toldRuns(
      program: region.spelled.program,
      points: region.spelled.points,
      x: box.left,
      y: box.top,
      width: box.width,
      height: box.height,
    ))
      [...row],
  ];

  test('🚨a selection\'s runs are told with no wait for the GPU here, and '
      'are the runs its waited door reads', () async {
    final waits = debugWaitsHere;

    final runs = await told(box);

    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
    expect(runs, [
      for (final row in EngineSelectionMasks.runs(region.spelled, box: box))
        [...row],
    ]);
    expect(runs[17], [10, 20, 40, 50], reason: 'LIVENESS: the hole splits it');
  });

  // 🚨card the-ui-isolate-still-waits-for-the-gpu-in-places-Q3 = A (관제
  // 2026-11-25, -Q1's law): a selection that stands asks its runs ahead,
  // and its readers — the ants, a lift's mask, a clip's, an area's pieces
  // — read them from the frame after, with no wait for the GPU here.
  group('a selection standing', () {
    final inverted = CanvasSelectionRegion.invertedWithin(
      region,
      const Rect.fromLTRB(0, 0, 64, 40),
    )!;
    const boxes = [
      (left: 0, top: 0, width: 64, height: 40),
      (left: 15, top: 8, width: 20, height: 10),
      (left: -5, top: -3, width: 20, height: 12),
      (left: 45, top: 20, width: 30, height: 30),
      (left: 100, top: 100, width: 4, height: 4),
    ];

    for (final (name, of) in [('a hole', region), ('an inverse', inverted)]) {
      test('$name: once it stands, its runs, mask and outline are read with '
          'no wait for the GPU here, as its waited door reads them', () async {
        // Equal and its own: nothing asks it ahead, so it reads as it did.
        final waited = CanvasSelectionRegion(of.steps);
        final standing = CanvasSelectionRegion(of.steps);
        final commands = CanvasSelectionCommands();
        addTearDown(commands.dispose);

        commands.setRegion(standing);
        await patiently(standing.debugRunsTold!);
        final waits = debugWaitsHere;
        final runs = [
          for (final (:left, :top, :width, :height) in boxes)
            standing.pixelRunsFor(
              left: left,
              top: top,
              width: width,
              height: height,
            ),
        ];
        final lift = standing.pixelBoxWithin(null)!;
        final mask = standing.maskFor(
          left: lift.left,
          top: lift.top,
          width: lift.width,
          height: lift.height,
        );
        final ants = standing.pixelContours.pointCount;

        expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
        expect(runs, [
          for (final (:left, :top, :width, :height) in boxes)
            [
              for (final row in waited.pixelRunsFor(
                left: left,
                top: top,
                width: width,
                height: height,
              ))
                [...row],
            ],
        ]);
        expect(
          mask,
          waited.maskFor(
            left: lift.left,
            top: lift.top,
            width: lift.width,
            height: lift.height,
          ),
        );
        expect(ants, waited.pixelContours.pointCount);
        expect(ants, greaterThan(0), reason: 'LIVENESS: it has an outline');
      });
    }

    test('what is read in the turn it stood in waits, as it did', () async {
      final standing = CanvasSelectionRegion(region.steps);
      final waits = debugWaitsHere;
      liveShapeOf(standing);

      standing.pixelRunsFor(left: 0, top: 0, width: 64, height: 40);

      expect(debugWaitsHere, waits + 1, reason: 'not told yet');
      await patiently(standing.debugRunsTold!);
    });

    test('runs it was refused ahead are asked as they were, and refused '
        'as they were', () async {
      // A point out past the reach: the engine spells no such selection.
      final past = CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 2, top: 2, right: 65536, bottom: 6),
      );
      liveShapeOf(past);
      await patiently(past.debugRunsTold!);

      expect(
        () => past.pixelRunsFor(left: 0, top: 0, width: 8, height: 8),
        throwsA(isA<GpuRefused>()),
      );
    });
  });

  test('a box past the reach is refused by name, told as the waited door '
      'throws', () async {
    const past = (left: 1 << 15, top: 0, width: 4, height: 4);
    await expectLater(told(past), throwsA(isA<GpuRefused>()));
    expect(
      () => EngineSelectionMasks.runs(region.spelled, box: past),
      throwsA(isA<GpuRefused>()),
    );
  });
}
