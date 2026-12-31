import '../../models/brush_edit_canvas_input_settings.dart';
import '../../services/brush_stroke_dabs.dart';
import '../../services/input/pen_readings.dart';

/// WHERE ELSE THE HAND'S STROKE GOES, past what its own cel shows — told of
/// the line as the view draws it ([InteractiveBrushEditCanvasView.goesOn]):
/// one hand, steadied, pressed and thrown once, and the brush walked along
/// its line on every cel it crosses.
///
/// 🗣️F-756 (유저 2026-12-30): 「그냥 한 스트로크에서 다른칸. 더 넘어서
/// 그림칸까지 이어지게하고싶음 … 물론 언두한번에 돌아가고」.
abstract interface class StrokeGoesOn {
  /// The stroke begins at [from], or is laid again from nothing: what it
  /// laid goes. [from] and every place after are in its own cel's pixels.
  void begins(BrushEditCanvasInputSettings stroke, StrokeOpening from);

  /// Its first dab, under the press ([BrushStrokeDabs.press]).
  void presses(PenReadings readings, {double? directionDegrees});

  /// Its line goes on to [to].
  void goesTo(PenPoint to);

  /// Its line is shown to [to] meanwhile, whichever way it goes there
  /// ([BrushStrokeDabs.ahead]) — or, where [to] is null, stands where it is:
  /// asked again before each step.
  void looksAhead(PenPoint? to);

  /// Whether another cel has dabs not laid yet: the stroke's next step is
  /// asked for them too.
  bool get waits;

  /// The stroke's next step: what waits is laid.
  void lays();

  /// It landed on its own cel.
  void lands();

  /// It is over: what has not landed goes.
  void ends();
}
