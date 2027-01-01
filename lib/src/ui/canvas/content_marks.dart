import 'dart:ui' show Offset, Rect, VoidCallback;

import 'package:flutter/foundation.dart' show Listenable, ValueListenable;

import '../../models/bitmap_surface.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../services/canvas_selection.dart' show SelectionMaskOptions;
import '../../services/canvas_selection_region.dart';
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/selection_clip.dart';
import 'bitmap_surface_painter.dart' show RowFloat;
import 'landing_preview.dart';
import 'shape_show.dart';
import 'text/cel_text_tool.dart' show CelTextCel;

/// A view a shape or a drawn outline is laid in where the content is not
/// one cel — a sheet's window (F-420): its [show], its [hold] of a range, a
/// point on the screen ([Offset] global) on the cel that view draws, or null
/// where it maps to none, and what of that cel the view keeps ([clip]).
/// [takes] says whether a mark laid as far as [bounds] on that cel comes to
/// what it keeps, and may be made there; [cel] is that cel as it stands.
typedef ContentShapeTarget = ({
  ShapeShow show,
  GradientRangeHold? Function() hold,
  CanvasPoint? Function(Offset global) onTheCel,
  SelectionClip? Function() clip,
  bool Function(Rect? bounds) takes,
  BitmapSurface Function() cel,
});

/// Says why what takes no mark takes none, where [path] — a mark's, landing
/// — goes over it, or goes round it with its [inside] laid too: each once.
typedef ContentRefusals = void Function(
  List<Offset> path, {
  required bool inside,
});

/// WHERE ON THE CONTENT a tool stands: the [cel], and the [window] it is
/// seen through there. A drawing exposed twice is two pictures of one cel —
/// each its own place, and what is begun in one stands in that one.
typedef ContentPlace = ({BrushFrameKey cel, String window});

/// A cel of the content a text can be set on, the place it is seen [at], and
/// a point on the screen on it — null where it maps to none. [landIn] runs a
/// step written on it as the content lands a stroke there: what the cel
/// stands in is made first, in the step.
typedef ContentTextSeat = ({
  CelTextCel cel,
  ContentPlace at,
  CanvasPoint? Function(Offset global) onTheCel,
  void Function(VoidCallback land) landIn,
});

/// What a tool holds off the content's cels: a cel as it shows [under] what
/// is held — itself, where none of it is —, what of it floats [over] it, and
/// the [floats] carried there off any cel.
typedef ContentHeld = ({
  BitmapSurface Function(BrushFrameKey key, BitmapSurface cel) under,
  ValueListenable<LandingPreview?>? Function(BrushFrameKey key) over,
  ValueListenable<List<RowFloat>>? Function(BrushFrameKey key) floats,
});

/// WHERE A SELECTION ON THE CONTENT STANDS: on its paper, or on the canvas
/// of the picture it was begun in ([on]) — the space its outline is in and
/// what it lifts floats in, so a picture's pixels move there as they do on
/// the main canvas, through no grid but their own.
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q2): 「그림칸 안에서
/// 칠하는거랑 밖에서 칠하는건 나누는게 좋을듯. … 안에서 칠하는거면 … 평소처럼
/// 캔버스에서 하듯이」.
typedef ContentStage = ({
  ContentPlace? on,

  /// The stage through the panel's view.
  CanvasViewport Function(CanvasViewport panel) viewport,

  /// The wall of the picture's canvas — null on the paper, whose wall is
  /// the panel's own.
  PasteboardWall? wall,

  /// The cels that may be lifted here, bottom of the stack first.
  List<ContentLiftCel> cels,

  /// Where [cel] lies on the stage, once for every place it is seen at —
  /// none for one that shows nothing of what floats there.
  List<LayerPlacement> Function(BrushFrameKey cel) placementsOf,

  /// Lands what was lifted: each cel's hole, and the [stamps] on every cel
  /// they come to — as one step, with what [beside] writes in it. Null
  /// where a lift lands on its own cel alone, as the canvas's does.
  void Function(ContentLanding landing)? land,
});

/// A cel of a [ContentStage]: the [window] it is seen through, where it lies
/// there — null where the stage is its own canvas —, what of it its window
/// [keeps] — null for all of it — and how a step on it is landed
/// ([ContentTextSeat]).
typedef ContentLiftCel = ({
  CelTextCel cel,
  String window,
  LayerPlacement? placement,
  CanvasSelectionRegion? keeps,
  void Function(VoidCallback land) landIn,
});

typedef ContentLanding = ({
  Map<BrushFrameKey, BrushDab> holes,
  List<BrushDab> stamps,
  VoidCallback beside,
});

/// What is selected on the content: the [region] on the stage [on] names
/// ([ContentStage.on]), at the softness the tool gives it.
typedef ContentSelected = ({
  CanvasSelectionRegion region,
  ContentPlace? on,
  SelectionMaskOptions options,
});

/// WHERE A CANVAS PANEL'S OWN TOOLS MARK CONTENT THAT IS NOT ONE CEL — a
/// sheet's ink, over its paper. Every point is the screen's ([Offset]
/// global).
abstract interface class ContentMarks {
  /// The views a mark whose press lands at [global] is laid in — a shape, a
  /// stamp —, the one pressed first: none where nothing there takes it.
  /// Not [pressed], it is a hand passing over: nothing is refused aloud and
  /// nothing asked of a cel, and what it answers is only shown.
  ///
  /// 🗣️유저 2026-12-30 (F-756: 「그냥 한 스트로크에서 다른칸 … 더 넘어서
  /// 그림칸까지 이어지게」, Q1 · Q2 「칸마다 제 굵기로, 옆칸에만」): a shape
  /// goes on into the next box as a stroke does, each cel keeping what its
  /// own view shows and drawn there with the brush at that cel's pixels.
  /// ↩️It was the window's it began in from F-420 (H49).
  List<ContentShapeTarget> targetsAt(Offset global, {required bool pressed});

  /// The refusals of one mark, asked as it lands.
  ContentRefusals refusals();

  /// Told when a cel of the content moved: what is laid over it, not landed
  /// yet, was laid on another picture.
  Listenable get changes;

  /// The cel a press at [global] sets a text on or takes one from — null
  /// where none takes it. [pressed] as [targetsAt]'s.
  ContentTextSeat? textSeatAt(Offset global, {required bool pressed});

  /// The seat [at] a place as [textSeatAt] answers it — null once its cel is
  /// up nowhere.
  ContentTextSeat? textSeatOn(ContentPlace at);

  /// The picture a selection begun at [global] is in — null for the paper.
  ContentPlace? pictureAt(Offset global);

  /// The cel under [global], and where, for a lift with nothing selected;
  /// [pressed] as [targetsAt]'s.
  ContentPlace? placeAt(Offset global, {required bool pressed});

  /// The stage of the picture [on], or of the paper — null once that
  /// picture is up nowhere.
  ContentStage? stageOn(ContentPlace? on);

  /// Where what is selected is asked, whatever is drawn on the content kept
  /// inside it — null as the panel goes.
  void keepsInside(ContentSelected? Function()? selected);

  /// What the content shows of its cels while a tool holds something off
  /// them, not landed yet — told again as it is another; null for nothing.
  void shows(ContentHeld? held);

  /// The view that lands what is filled inside [outline] — where it was
  /// begun, and then its corners: the one under where it was begun, or the
  /// first it reaches — every other cel it covers takes its share there
  /// (`FillGoesOn`). None where it covers nothing that takes it.
  ContentShapeTarget? outlineTarget(List<Offset> outline);

  /// The view that holds a range for its gradient now — none while none
  /// does.
  GradientRangeHold? get heldRange;
}
