import 'package:flutter/painting.dart' show Offset;

import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../services/canvas_selection_region.dart';

/// WHERE THE SELECTION LAYER'S REGION AND WHAT IT LIFTS STAND, on content
/// that is not one cel: a canvas of its own under the layer, taken by the
/// press a selection begins with. The host answers; the layer reads it
/// wherever it reads its view and its wall.
abstract interface class SelectionStage {
  /// The stage's canvas, seen as [panel] sees the host's.
  CanvasViewport through(CanvasViewport panel);

  /// The wall of the stage's canvas — [panel] where it is the host's.
  PasteboardWall wallOr(PasteboardWall panel);

  /// Whether [region] is on this stage: one left on another stands there
  /// still, and nothing is drawn or folded of it here.
  bool holds(CanvasSelectionRegion region);

  /// Whether anything can be lifted here.
  bool get lifts;

  /// Takes the stage a press at [position], a point of the layer, is on.
  void takenAt(Offset position);
}
