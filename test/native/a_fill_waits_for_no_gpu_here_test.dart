import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/a_fill_on_the_engine.dart';

/// 🚨★A PRESS OF THE BUCKET WAITS FOR NO GPU HERE (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3, 공통 2026-11-25):
/// its flood's rounds, its box and its mask are told
/// ([fillRangeAt] — `GpuFloods.filled`). ↩️Each was waited for on the
/// thread that asked — the UI's, at a press: a round trip to the GPU for
/// every eight rounds of its flood, one for its box and one for its mask,
/// and a gap close floods twice.
void main() {
  opensTheEnginesScreens();
  const page = CanvasSize(width: 160, height: 96);

  /// A frame round the page with a pixel out of its left wall, and a ring
  /// inside it: what a gap close floods twice, its rounds many.
  final pictureOver = fillPictureOfRows([
    fillRow(
      celOfPixels(page, {
        for (var y = 4; y <= 90; y += 1)
          for (var x = 4; x <= 150; x += 1)
            if ((x == 4 && y != 40) || x == 150 || y == 4 || y == 90)
              (x, y): const [0, 0, 0, 255],
        for (var y = 30; y <= 60; y += 1)
          for (var x = 60; x <= 100; x += 1)
            if (x == 60 || x == 100 || y == 30 || y == 60)
              (x, y): const [0, 0, 0, 255],
      }),
    ),
  ], canvasSize: page);

  test('🚨a fill is flooded, finished and read with no wait for the GPU '
      'here — every copy a symmetry makes, its gap closed', () async {
    final waits = debugWaitsHere;

    final range = await fillRangeAt(
      canvasSize: page,
      pictureOver: pictureOver,
      point: CanvasPoint(x: 20.5, y: 20.5),
      options: const FloodFillOptions(
        gapClosePx: 2,
        expandPx: 1,
        antiAlias: true,
      ),
      // Two seeds, a flood each.
      symmetry: SymmetryShape(
        axis: GuideAxis(origin: CanvasPoint(x: 80, y: 48), angleDegrees: 90),
      ),
    );

    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
    expect(range, isNotNull, reason: 'LIVENESS: it flooded');
    expect(
      range!.covers(CanvasPoint(x: 140.5, y: 80.5)),
      isTrue,
      reason: 'LIVENESS: what it reaches is the frame\'s inside',
    );
  });
}
