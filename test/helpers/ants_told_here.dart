import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';

/// Whose ants are up, for a selection layer a test mounts with no panel
/// to hand its own: asked as the panel asks, and let go with the test.
AntsOnceTold antsToldHere() {
  final told = AntsOnceTold((region) => region.askRunsAhead());
  addTearDown(told.dispose);
  return told;
}
