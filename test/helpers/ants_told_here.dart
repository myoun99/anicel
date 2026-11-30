import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';

/// Whose ants are up, for a selection layer a test mounts with no panel
/// to hand its own: asked as the panel asks, and let go with the test —
/// each region asked handed to [asked] first, where the test counts them.
AntsOnceTold antsToldHere({void Function(CanvasSelectionRegion)? asked}) {
  final told = AntsOnceTold((region) {
    asked?.call(region);
    return region.askRunsAhead();
  });
  addTearDown(told.dispose);
  return told;
}
