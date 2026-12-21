import 'package:flutter/rendering.dart';

/// THE BOXES STANDING OVER THE APP'S PAGE: every window, list and anchored
/// popup a press outside closes (`PressOutsideCloses`), and the window that
/// floats (`FloatingAppWindow`). Each says its own box while it is up.
///
/// Asked by the one press that goes through a window to the page under it —
/// a colour window's eyedropper on the canvas (`LentEyedropper`): it lands
/// where the canvas is what the hand sees, not where another window covers
/// it.
abstract final class OverThePage {
  static final Set<RenderBox? Function()> _boxes = {};

  static void stands(RenderBox? Function() box) => _boxes.add(box);

  static void goes(RenderBox? Function() box) => _boxes.remove(box);

  /// Whether any of them is at [global].
  static bool at(Offset global) => _boxes.any((box) => isAt(box(), global));

  /// Whether [box] takes a press at [global].
  static bool isAt(RenderBox? box, Offset global) =>
      box != null &&
      box.hasSize &&
      box.hitTest(BoxHitTestResult(), position: box.globalToLocal(global));
}
