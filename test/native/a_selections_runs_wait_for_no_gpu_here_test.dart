import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, debugWaitsHere;
import 'package:anicel/src/native/engine_selection_masks.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';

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
