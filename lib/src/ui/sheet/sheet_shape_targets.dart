import 'package:flutter/widgets.dart';

import '../../models/brush_frame_key.dart';
import '../../models/cut_piece.dart';
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/last_stroke_slot.dart';
import '../canvas/content_marks.dart';
import '../canvas/shape_show.dart' show GradientRangeHold;
import 'sheet_cut.dart' show SheetCut;

/// A sheet's ink, as the canvas's own tools mark it.
abstract interface class SheetInkMarks implements ContentMarks {
  /// Whether a press at [global] is the sheet's own before any tool's — a
  /// photo's (I-97-Q3: 「브러시 허용이면 어느 도구든 사진을 누르면 집는다」).
  bool takesPressAt(Offset global);

  /// The colour an eyedropper takes at [paper], a point of the sheet, read
  /// by [source] — null where there is none, or none yet ([coloursComing]).
  int? colourAt(Offset paper, CanvasReadSource source);

  /// The colours of the paper asked last on their way — null once here.
  Future<void>? get coloursComing;

  /// What the cut tool takes through [outline], begun at [begunAt] — both of
  /// the sheet's units —, into [hand]: null where there is nothing to cut
  /// from.
  SheetCut? cutOf(
    CanvasSelectionRegion outline, {
    required Offset begunAt,
    required void Function(CutPiece piece) hand,
  });
}

/// What the canvas's own tools mark on a sheet (F-420): the sheet's ink
/// layer answers here while the brush is on, and the sheet's panel asks
/// ([SheetShapeScope]).
class SheetShapeTargets implements SheetInkMarks {
  SheetInkMarks? _ink;

  @override
  List<ContentShapeTarget> targetsAt(Offset global, {required bool pressed}) =>
      _ink?.targetsAt(global, pressed: pressed) ?? const [];

  @override
  ContentRefusals refusals() =>
      _ink?.refusals() ?? (_, {required inside}) {};

  @override
  ContentTextSeat? textSeatAt(Offset global, {required bool pressed}) =>
      _ink?.textSeatAt(global, pressed: pressed);

  @override
  ContentTextSeat? textSeatOn(ContentPlace at) => _ink?.textSeatOn(at);

  @override
  void shows(ContentHeld? held) => _ink?.shows(held);

  /// Lands the text in the panel's hand for a save, and says what it still
  /// waits for — null while its tools set none.
  Future<void>? Function()? landsText;

  /// The paper's pixels a unit of it takes on this panel.
  double paperScale = 1;

  @override
  ContentPlace? pictureAt(Offset global) => _ink?.pictureAt(global);

  @override
  BrushFrameKey? celAt(Offset global, {required bool pressed}) =>
      _ink?.celAt(global, pressed: pressed);

  @override
  ContentStage? stageOn(ContentPlace? on) => _ink?.stageOn(on);

  ContentSelected? Function()? _selected;

  @override
  void keepsInside(ContentSelected? Function()? selected) {
    _selected = selected;
    _ink?.keepsInside(selected);
  }

  @override
  Listenable get changes => _changes;

  final _Told _changes = _Told();

  /// The ink that answers here moved ([ContentMarks.changes]).
  void inkMoved() => _changes.tell();

  @override
  ContentShapeTarget? outlineTarget(List<Offset> outline) =>
      _ink?.outlineTarget(outline);

  @override
  GradientRangeHold? get heldRange => _ink?.heldRange;

  @override
  bool takesPressAt(Offset global) => _ink?.takesPressAt(global) ?? false;

  @override
  int? colourAt(Offset paper, CanvasReadSource source) =>
      _ink?.colourAt(paper, source);

  @override
  Future<void>? get coloursComing => _ink?.coloursComing;

  @override
  SheetCut? cutOf(
    CanvasSelectionRegion outline, {
    required Offset begunAt,
    required void Function(CutPiece piece) hand,
  }) => _ink?.cutOf(outline, begunAt: begunAt, hand: hand);

  /// [ink] answers from now on.
  void answerWith(SheetInkMarks ink) =>
      _ink = ink..keepsInside(_selected);

  /// [ink] stops answering — unless another has taken its place.
  void stopAnswering(SheetInkMarks ink) {
    if (identical(_ink, ink)) {
      _ink = null;
    }
  }
}

final class _Told extends ChangeNotifier {
  void tell() => notifyListeners();
}

/// A sheet panel's [SheetShapeTargets], over the content it lays on the
/// paper — where its ink layer finds them, and the app's [lastStroke] its
/// own is told to.
class SheetShapeScope extends InheritedWidget {
  const SheetShapeScope({
    super.key,
    required this.targets,
    required this.lastStroke,
    required super.child,
  });

  final SheetShapeTargets targets;
  final LastStrokeSlot? lastStroke;

  static SheetShapeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SheetShapeScope>();

  @override
  bool updateShouldNotify(SheetShapeScope oldWidget) =>
      !identical(oldWidget.targets, targets) ||
      !identical(oldWidget.lastStroke, lastStroke);
}
