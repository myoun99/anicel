import 'dart:ui' show Canvas;

import '../../models/canvas_viewport.dart';
import 'ants_on_texels.dart';

/// ANTS ON A CANVAS, white with black dashes ([antsDashes]) that march: of a
/// line in the hand (`AntsLine`), or round the pixels of a selection that
/// stands (`AntsRound`). Laid once, by the app's canvas and by the engine's
/// alike — the march moves the dashes and lays nothing.
abstract interface class Ants {
  /// Drawn as [view] shows them on the app's canvas, [phase] along the march.
  void paint(
    Canvas canvas, {
    required CanvasViewport view,
    required double phase,
  });

  /// Laid as they lie [on] a target of the engine's.
  LaidOnTexels laid({required OnTheTarget on});
}
