import 'package:flutter/foundation.dart' show Listenable;
import 'package:flutter/rendering.dart';

import '../../models/canvas_viewport.dart';
import '../../services/cel_text_laying.dart' show celSurfaceWithTextsLaid;
import '../brush/brush_tool_state.dart';
import '../canvas/shape_show.dart' show GradientRangeHold;
import '../canvas/text/cel_text_tool.dart' show CelTextCel;
import 'sheet_fill.dart' show SheetFillSeat;
import 'sheet_image_cache.dart' show SheetImageLookup;
import 'sheet_ink_strokes.dart';
import 'sheet_reads.dart';
import 'sheet_windows.dart';

/// What a sheet's ink is asked by the tools that mark it
/// (`SheetMarksOnTheInk`), beside what a fill coming out over it asks.
abstract interface class SheetMarksSeat implements SheetFillSeat {
  /// The box the ink is laid in — null while it is laid in none.
  RenderBox? get box;

  /// The view the panel shows the sheet through.
  CanvasViewport get viewport;

  /// The paper's pixels a unit of it takes on the panel.
  double get paperScale;

  /// The tool in hand.
  BrushToolState get tool;

  SheetReads? get reads;

  /// The pool files the photos are drawn from.
  SheetImageLookup? get photoFiles;

  Listenable get inkChanges;

  /// [window]'s cel, for a text — null where its picture would not read.
  CelTextCel? textCelOf(SheetWindow window);

  /// Told a step is landing on [window]'s cel, before it does.
  void beforeLanding(SheetWindow window);

  /// Where what a tool holds off the cels is shown from.
  SheetInkStrokes get strokes;

  /// [window]'s view's hold of a range for its gradient.
  GradientRangeHold? holdOn(SheetWindow window);

  /// The one of them that holds a range.
  GradientRangeHold? get heldRange;

  /// Whether a press at [global] is a photo's.
  bool isAPhotosPress(Offset global);
}

extension SheetCelsOfASeat on SheetMarksSeat {
  /// The sheet's ink as it shows, for what reads it: a letter is ink, where
  /// the bucket stops and what the eyedropper takes, as on the canvas.
  SheetCels get cels => (
    windows: fillWindows,
    celOf: (window) => celSurfaceWithTextsLaid(celOf(window)),
    photoFiles: photoFiles,
  );
}
