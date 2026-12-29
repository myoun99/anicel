import 'dart:async' show Timer, scheduleMicrotask, unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/laid_whole.dart';
import '../../core/neighbour_pairs.dart';
import '../../core/stroke_times.dart';
import '../../models/bitmap_surface.dart';
import '../../models/guide_transform.dart';
import '../../native/app_gpu_engine.dart'
    show StandsOnTheAppsEngine, appGpuEngineOpen;
import '../../native/qa_pen_ledger.dart';
import '../../services/input/modifier_keys.dart';
import '../../services/input/pen_path.dart';
import '../../services/input/pen_path_tally.dart';
import '../../services/input/pen_pose.dart';
import '../../services/input/pen_readings.dart';
import '../../services/input/pen_sidecars.dart';
import '../debug/input_inspector.dart';
import '../debug/pen_into_the_line.dart';
import '../debug/stroke_steps.dart';
import '../brush/brush_tool_state.dart' show CanvasTool;
import '../look_only_frames.dart' show askOnlyToLook;
import '../shortcuts/tool_modifier.dart';
import '../shortcuts/tool_modifier_held.dart';
import '../../models/app_input_settings.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_correction.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_input_source.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/dirty_region.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/tile_coord.dart';
import '../../services/brush_dab_interpolator.dart';
import '../../services/brush_ground_color_mixing.dart';
import '../../services/brush_in_and_out_along.dart';
import '../../services/brush_fill_promotion.dart';
import '../../services/canvas_flood_fill.dart' show FillRange, FillRangeAt;
import '../../services/fill_gradient.dart'
    show FillGradientBetween, FillGradientOptions;
import '../../services/brush_live_stroke_rasterizer.dart';
import '../../services/brush_second_stroke.dart';
import '../../services/brush_stroke_dynamics.dart';
import '../../services/brush_tip_stamp_cache.dart';
import '../../services/brush_pressure_dynamics.dart';
import '../../services/brush_stroke_commit_data.dart';
import '../../services/canvas_segment_clipper.dart';
import '../../services/selection_clip.dart';
import '../../models/drawing_guide.dart';
import '../../services/guide_geometry.dart';
import '../../services/history_run.dart';
import '../../services/guide_stroke_input.dart';
import '../../services/bezier_laying.dart';
import '../../services/stroke_bends.dart';
import '../../services/stroke_corners.dart';
import '../../services/stroke_opening_arc.dart';
import '../../services/stroke_post_correction.dart';
import '../../services/stroke_stabilizer.dart';
import 'active_stroke_overlay.dart';
import 'bitmap_tile_image_cache.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../models/brush_shape.dart';
import 'brush_edit_canvas_view.dart';
import 'canvas_press.dart';
import 'canvas_tool_holds.dart';
import 'canvas_touch_contacts.dart';
import 'fill_range_mark.dart';
import 'landed_now.dart';
import 'picture_up_view.dart' show PictureUpViewScope, PicturesUpTogether;
import 'shown_cels.dart';
import 'stroke_in_flight.dart';
import 'view_hand.dart';
import 'canvas_viewport_offset.dart';

part 'brush_edit/brush_edit_stroke.dart';
part 'brush_edit/brush_edit_path_stroke.dart';
part 'brush_edit/brush_edit_shape_show.dart';
part 'brush_edit/brush_edit_opening.dart';
part 'brush_edit/brush_edit_landing.dart';
part 'brush_edit/brush_edit_fill.dart';
part 'brush_edit/brush_edit_pressure.dart';
part 'brush_edit/brush_edit_overlay.dart';
part 'brush_edit/brush_edit_hold.dart';
part 'brush_edit/brush_edit_cel_press.dart';
part 'brush_edit/brush_edit_press.dart';

/// Every dab a stroke on this canvas LAYS, in order, the moment it lays it —
/// null records nothing. A test sets a list here to ask WHEN a sample
/// reached the canvas, which the committed stroke cannot say (H43: a press
/// that waits for nothing must not be held, and a stroke that waited lands
/// the moment its last reading comes).
@visibleForTesting
List<BrushDab>? debugStrokeDabsLaid;

/// Lands the stroke the pen is in the middle of, if any, and answers
/// whether anything landed — [BrushEditPress.landActiveStroke] handed out
/// so a caller that is not a pointer event can perform the same landing —
/// and the fill the hand let go of ([_BrushEditFill.landLetGo]).
///
/// ⚠️A FUNCTION rather than the press object: what leaves this view is the
/// one verb a save needs, not a handle onto its input state.
typedef StrokeLander = LandedNow Function();

/// How long one frame may spend laying a dragged shape before it hands the
/// rest of the frame back ([_BrushEditShapeShow]) — a quarter of a 60 Hz
/// frame, so the outline the hand drags is drawn in the rest of it. A test
/// sets it to zero to lay one piece a frame and watch the shape come up.
@visibleForTesting
Duration shapeShowFrameShare = const Duration(microseconds: 4000);

/// A shape the shape tool's drag hands this view to SHOW while it is
/// dragged and to LAND when it is let go (유저 답 I-69-Q4ⓒ): an area laid as
/// stamp pieces made one at a time — every call of [pieces] makes them
/// afresh — under [blend]. [shape] is what the pieces are OF, compared by
/// value: the same shape asked for again asks for nothing new.
///
/// 🚨A piece is cut ONCE, where it lands: [selection] is what the view lays
/// the pieces through, asked when it lays them — a held picture's ghost
/// answers with the selection the door reads for the cel on screen
/// (brush-fidelity-Q9: the ghost is what lands). ↩️The maker cut a shape's
/// too, so the dabs a shape landed with were cut ones: harmless at a hard
/// outline, but under a soft one the commit re-deriving them on a cel that
/// had moved, or 확정 laying them again, took the selection's ramp a second
/// time (brush-fidelity-Q11). ↩️Till 2026-11-14 the ghost's pieces came
/// through the door cut on the CPU, and laid through no selection.
///
/// 🚨[ready] says whether what the pieces read is at hand: a frame lays none
/// of them till it is, and asking it may be what asks for it (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places-Q4 = A — the area's
/// runs, told with no wait for the GPU here). The last whole shape stays up
/// meanwhile (I-69-Q4ⓒ: a LATE shape, never a half one); a landing lays
/// them all the same, waiting for what it reads.
typedef ShapeArea = ({
  Object shape,
  Iterable<BrushDab> Function() pieces,
  BrushBlendMode blend,
  SelectionClip? Function() selection,
  bool Function() ready,
});

/// The fill's gradient knobs and the sub colour — the rail swatch's back
/// slot — a gradient may run to (I-160-Q3).
typedef FillGradientInHand = ({FillGradientOptions options, int sub});

/// What lands over a held range's gradient, in the same step as it — the
/// shape tool's line over the inside it drew (🗣️I-190-Q4 「선 + 채움」 · Q6):
/// [show]n over the gradient as it is dragged, and over none (null) while
/// the range waits for its drag; [land]ed over it at the drag's lift.
typedef OverTheGradient = ({
  void Function(ShapeArea? gradient) show,
  void Function(ShapeArea gradient) land,
});

/// This view's hand for a RANGE HELD FOR ITS GRADIENT (I-160: 「올가미같은것도
/// 올가미로 범위고르고 그 다음 드래그」) — the fill's own hold
/// ([_BrushEditFill]) handed out, published as [ShapeShow] is. An outline
/// the shape fill closed is held here as the bucket's lift holds its flood,
/// and the press after it lays the gradient through the bucket's own press:
/// one hold, one drag, whoever picked the range.
abstract interface class GradientRangeHold {
  /// Holds [range] for its gradient, marked as the bucket's held range is
  /// — with what lands [over] it, in the same step as the gradient, shown
  /// over none while the range waits as the drag that closed it showed it.
  void hold(FillRange range, {OverTheGradient? over});

  /// Whether a range is held for its gradient now — the next press is its
  /// gradient's, whichever tool's layer would have heard it.
  bool get holdsARange;

  /// Lets go of the range, laying nothing.
  void letGo();
}

/// The line a gradient is dragged along — THE SHAPE TOOL'S LINE FROM
/// ANOTHER START, the press that drags it (F-641): its end kept to eight
/// ways as that line's is, and its ants drawn by the same painter. Both of
/// its ends are on the row this view draws.
///
/// 🗣️F-641 (유저 2026-12-03): 「긋는중의 선? 시작점부터 이어지는 선도
/// 라이브로 보여지게. 이는 개미행렬로? 도형도구의 직선그리기같은것처럼. 사실상
/// 같은규칙」.
abstract interface class GradientLine {
  /// Where a gradient dragged from [from] with the hand at [hand] runs to:
  /// the shape tool's line between them, Shift (or a finger beside
  /// [pointer], the press that drags it) keeping it to eight ways.
  CanvasPoint endOf(CanvasPoint from, CanvasPoint hand, {required int pointer});

  /// Shows [drag]'s line, from where it went down to where it runs to — or
  /// takes the one shown back, null.
  void show(({CanvasPoint from, CanvasPoint to})? drag);
}

/// This view's hand for a shape being dragged (I-69-Q4ⓒ) —
/// [_BrushEditShapeShow] handed out, published as [StrokeLander] is.
///
/// A shape is an AREA ([show], [land]) or a PATH drawn as ONE stroke of the
/// brush in hand ([showStroke], [landStroke]) — two or more points in the
/// view's own space, laid by the stroke's own code (I-69: 「브러시 상태를
/// 그대로 사용해서 도형그림」) — over an area where it has one (I-190-Q4).
abstract interface class ShapeShow {
  /// Lays [area] off screen and shows it when it is whole — the hand's
  /// newest shape once the one being laid is done.
  void show(ShapeArea area);

  /// Lands [area] as it is shown — or, when the hand moved on from it, as
  /// laid whole now — and answers whether anything landed.
  bool land(ShapeArea area);

  /// [show] for the stroke along [path], every dab of it at [pressure] —
  /// full where no pen pressed it, as a shape's is — laid over [under]
  /// where it is given: the area first, the stroke on it (🗣️I-190-Q4
  /// 「선 + 채움」).
  void showStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  });

  /// [land] for the stroke along [path] at [pressure] over [under]
  /// ([showStroke]) — laid and landed in one go when nothing of it was laid
  /// ahead, asking for the cel where there is none and nothing is under it
  /// — and answers whether it is drawn, or will be once that cel is there.
  ///
  /// [under] and the stroke land as two commits, the area's first, with
  /// the stroke in flight across both
  /// ([InteractiveBrushEditCanvasView.onActiveStrokeChanged]): a host
  /// whose history takes what lands while a stroke is in flight as one
  /// step takes them as one (a sheet's), and any other groups them itself.
  bool landStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  });

  /// Takes back whatever is shown or being laid: the drag ended without a
  /// shape.
  void drop();

  /// The pressure a stroke of this view reads off [press] — what the click
  /// that lands the line from the last stroke counts as pressed with
  /// (F-513).
  double pressureOf(PointerDownEvent press);
}

/// The view a shape lands in where the content is not one cel — a sheet's
/// window (F-420): its [show], and a point on the screen ([Offset] global)
/// on the cel that view draws, or null where it maps to none.
typedef ContentShapeTarget = ({
  ShapeShow show,
  CanvasPoint? Function(Offset global) onTheCel,
});

class InteractiveBrushEditCanvasView extends StatefulWidget {
  /// The commitment distance (the engine's lock slop — one number keeps
  /// the engine's navigate-lock and this view's cancel window agreeing).
  ///
  /// 🚨★★★HOW FAR A TOUCH MUST TRAVEL TO BE ITS OWN GESTURE, and the tap
  /// layer asks it too now — 유저 2026-08-27: 「손가락이 동시에 착지하는게
  /// 불가능하니까 … 그런 비슷한 방식으로 **통일**하는게 근본통일같은데」.
  /// It sat on the private State, which is why the third surface that
  /// needed it could not have it; it is the same number for all of them,
  /// so it lives where it can be asked rather than copied.
  static const double kTouchStrokeCommitSlop = 18;

  InteractiveBrushEditCanvasView({
    super.key,
    required this.celNow,
    required this.layerId,
    required this.pictureId,
    required this.inputSettings,
    required this.onSourceStrokeCommitted,
    this.showTransparentBackground = true,
    this.onActiveStrokeChanged,
    this.strokeLander,
    this.shapeShow,
    this.gradientRangeHold,
    this.gradientLine,
    this.onTemporaryToolHold,
    this.onTemporaryToolRelease,
    this.toolHolds,
    this.fillRangeAt,
    this.fillsContinuously,
    this.fillGradient,
    this.selectionNow,
    this.overlayModel,
    this.paintsContent = true,
    this.editable = true,
    this.rowAcceptsStrokes = true,
    this.onPressNeedsCel,
    this.drawOnceItsCelIsUp,
    this.beginRun,
    this.anEditMayBegin,
    this.markMakesItsOwnCel,
    CanvasViewport? viewport,
    CutGuides? guides,
    this.guideSpace = GuideSpace.canvas,
    this.shiftLine,
  }) : viewport = viewport ?? CanvasViewport(),
       guides = guides ?? CutGuides.empty;

  /// Whether the cel under the playhead can be drawn on at all.
  ///
  /// False = the playhead stands on an EMPTY frame. The view stays mounted
  /// and simply stands down: it takes no pointers (so the shell's refusal
  /// notice sees the press, exactly as it did when this widget was not
  /// built) and paints nothing.
  ///
  /// ★ It is a FLAG rather than an absent widget because mounting is the
  /// expensive part. Swapping this whole subtree for a blank box whenever
  /// the playhead crossed "no cel ↔ cel" cost a full mount + unmount per
  /// flip step — measured at ~35-40% of the crossing's excess, on top of
  /// the panel remount #861 removed. The sibling rule is already written
  /// above [key]: a frame flip must reset this view IN PLACE, never
  /// rebuild it.
  final bool editable;

  /// Whether the ROW the playhead stands on takes strokes — false on a
  /// property lane (`MainCanvasBrushHost.rowAcceptsStrokes`).
  ///
  /// 🗣️F-196 (유저 2026-09-27): 「fx행에 서있는데 그림이 그려지고 커밋시
  /// 사라짐. … 안그려져야 하는곳은 통일해서 선 안나오게」. H19 split this from
  /// [editable] one layer up, and this view only ever heard [editable] — so
  /// on a lane over a cel it began the stroke, drew the live line, and the
  /// commit was refused at pen-up.
  ///
  /// ★Two questions, two flags, as H19 has them: [editable] says whether
  /// there is a cel (what is PAINTED, and whether a press asks for one);
  /// this says whether a press may DRAW. ⛔Folding it into [editable] would
  /// stand the view down on a lane, and standing down paints nothing.
  final bool rowAcceptsStrokes;

  /// 🚨I-10 — WHOEVER HEARS THE PRESS IS THE ONLY ONE WHO CAN DRAW IT.
  ///
  /// 유저 (F-61): 「그릴때 자동생성은 되는데 **선이 안그려지고있음**」, against
  /// what the feature was asked for: 「빈 칸에서 펜다운하면 블록이 자동생성되고
  /// **그대로 스트로크 그려지기시작**」.
  ///
  /// ⛔The block used to be made by a `Listener` ABOVE this view, and a
  /// widget that appears afterwards can never draw the press that made it:
  /// Flutter routes the rest of a gesture to the hit path captured at
  /// pointer-DOWN, so the newly built view gets no moves and no up. The
  /// block appeared and the line never started — exactly the report.
  ///
  /// ⇒ The press lands HERE even while [editable] is false, and this is what
  /// it asks then: 「there is nothing under me — make a cel if you can」.
  /// True means one was made, and this view begins the stroke at that same
  /// down position the moment it becomes editable.
  ///
  /// ⚠️Null on the surfaces that have nothing to make (the conte, the
  /// timesheet, the cut envelope): they pass nothing and stand down exactly
  /// as before.
  final bool Function()? onPressNeedsCel;

  /// Runs `draw` in its turn, once this canvas stands on the cel the press
  /// made ([onPressNeedsCel]): the press was over before it did. Null where
  /// nothing tells when — such a press draws nothing.
  final void Function(VoidCallback draw)? drawOnceItsCelIsUp;

  /// A run of history begun where it stands now — what the press that makes
  /// a cel ([onPressNeedsCel]) begins for a mark that lands after its lift
  /// ([_BrushEditFill]). Null where there is no history.
  final HistoryRun? Function()? beginRun;

  /// Whether a mark on the cel that stands here may begin — false where its
  /// picture would not read, the shell's window up over it
  /// (`BrushCanvasPanel.anEditMayBegin`): asked by a press that would draw,
  /// after the row's own question (F-196). Null where nothing refuses.
  final bool Function()? anEditMayBegin;

  /// Whether a mark pressed NOW makes a cel of its own although one stands
  /// under the playhead — the 프레임 자동 생성 toggle answering a held cell
  /// as the ＋ does there.
  ///
  /// 🗣️I-113 (유저 2026-10-19): 「프레임 자동생성 버튼 동작 변경. 블록
  /// 홀드구간에서 그리면 해당부분에 프레임 추가하듯이 추가하도록 동작변경.
  /// 지금은 기존 같은 블록에 그림그려짐」.
  ///
  /// ⚠️Asked at the press, never kept from a build: a step inside one block
  /// takes the playhead off its head with no new cel to rebuild for. Null
  /// on the surfaces [onPressNeedsCel] is null on.
  final bool Function()? markMakesItsOwnCel;

  /// Whether a mark pressed now makes the cel it lands on first: none
  /// stands here, or one does and [markMakesItsOwnCel] has it give way — on
  /// a row that takes strokes, where alone a press of this view draws.
  bool get marksMakeTheirCel =>
      !editable ||
      (rowAcceptsStrokes && (markMakesItsOwnCel?.call() ?? false));

  /// The cut's drawing guides, as they stand on the CANVAS. Empty (the
  /// default) leaves the stroke path exactly as it was — the ink surfaces
  /// that reuse this view (conte, timesheet, cut envelope) are not the
  /// cut's drawing canvas and pass nothing.
  final CutGuides guides;

  /// Where this view's own coordinates lie on that canvas: the placement
  /// of the row it draws on, when the row carries one (the panel wraps the
  /// view in the same placement, and hit testing brings a press back
  /// through it). The canvas itself by default.
  final GuideSpace guideSpace;

  /// The line Shift holds past a stroke ([ShiftLine], I-121): a stroke
  /// pressed under the same hold starts on it and goes along it. Between
  /// strokes the line asks for itself whether Shift is still held, as its
  /// owner has it ask; this view says so at each press and at each point
  /// of a stroke. Null — a surface that keeps none — and each stroke's
  /// Shift is its own.
  final ShiftLine? shiftLine;

  /// The cel's pixels AS THEY STAND — asked at the moment they are used,
  /// never kept from the last build.
  ///
  /// 🚨★★★F-233 (유저 2026-09-29: 「언두 빠르게하면서 다시 빠르게
  /// 스트로크하면서 하다보면 … 언두된 스트로크가 다시 1프레임 보였다가
  /// 사라지는상황」). An undo, a redo or a stroke just landed changes the cel
  /// inside its own event, and this view learns of it at the next build. It
  /// used to hold the cel as a SNAPSHOT of that build, so a pen that landed
  /// in between began its stroke on the cel the last frame showed: the
  /// undone stroke came back inside every tile the new one touched until
  /// the pen lifted, and a stroke just lifted vanished under the next. The
  /// commit and the undo already read the cel as it stands
  /// (`BrushFrameEditingCoordinator.currentSurfaceOf`); a host hands this
  /// view the same question, and there is no snapshot left to read.
  final BitmapSurface Function() celNow;
  final LayerId layerId;
  final PictureId pictureId;

  /// The brush in hand, read AT THE MOMENT it is used — a stroke's first
  /// point snapshots it for the whole stroke, a fill and a pressure curve
  /// read it when they run.
  ///
  /// A getter and not a value (H40 ②, 2026-09-24): handed over as a value,
  /// every brush change — a preset pick, each frame of a settings slider
  /// drag, a colour notch — rebuilt this view and the whole panel around
  /// it, and relaid out the panel's shell, so the chrome over the canvas
  /// repainted for a number it does not show.
  final ValueGetter<BrushEditCanvasInputSettings> inputSettings;
  final ValueChanged<BrushStrokeCommitData> onSourceStrokeCommitted;
  final bool showTransparentBackground;

  /// The stroke this view has in flight, told as it goes up and as it
  /// lands ([StrokeInFlight.none]).
  final ValueChanged<StrokeInFlight>? onActiveStrokeChanged;

  /// Where this view holds up its [StrokeLander] while it is mounted, and
  /// takes it back when it goes — on the same route as
  /// [onActiveStrokeChanged].
  ///
  /// ⛔A [ViewHand], NOT A CALLBACK (F-419): a view built anew comes up
  /// before the one it replaces goes down, and a keeper handed a callback
  /// took the last word — the old view's null. The type leaves no keeper
  /// that can.
  ///
  /// 🚨★★★**A SAVE HAS TO BE ABLE TO LAND THE PEN.** Press Ctrl+S with the
  /// pen still down and the stroke reaches the cel AFTER the save took its
  /// snapshot, so the file the user just asked for does not have the line
  /// they were drawing when they asked (`BrushFrameStore.adoptSavedFile`
  /// keeps it dirty on purpose, so it is not lost — it is just not in
  /// THAT file). 유저 2026-09-10: 「그냥 스트로크 커밋시키고 저장로직
  /// 발동시키면 되는거아닌가?」
  ///
  /// ⛔The lander lands a stroke by [BrushEditPress.landActiveStroke] and
  /// nothing else — a save that ended the stroke its own way would be that
  /// four-step ordering written twice.
  final ViewHand<StrokeLander>? strokeLander;

  /// Where this view holds up its [ShapeShow] while it is mounted — held
  /// up the way [strokeLander] is.
  final ViewHand<ShapeShow>? shapeShow;

  /// Where this view holds up its [GradientRangeHold] while it is mounted
  /// — held up the way [strokeLander] is.
  final ViewHand<GradientRangeHold>? gradientRangeHold;

  /// The line a held range's gradient is dragged along ([GradientLine]);
  /// null = a gradient dragged to the hand as it is, no line shown.
  final GradientLine? gradientLine;

  /// PEN-7a mapped-hold session: the pen's tail, or a button mapped to the
  /// eraser, switched the tool temporarily — the shell mirrors it on the
  /// tool notifier so the cursor/panels follow, and restores (or keeps) on
  /// release.
  ///
  /// ↩️A held PICK and the history verbs came through this view too
  /// (`onHoldPick` — 🪦`onAltPick` before I-15 — and `onInvokeAction`,
  /// PEN-11). They draw nothing, and the view hears a press only while a
  /// drawing tool is armed over a cel, so a button mapped to the eyedropper
  /// was dead under every other tool (F-299). The panel reads them now,
  /// where every press on the canvas passes.
  final void Function(CanvasTool tool)? onTemporaryToolHold;
  final void Function({required bool keep})? onTemporaryToolRelease;

  /// Who holds the tool besides the hand on the keys ([CanvasToolHolds]) —
  /// the panel's, so its reader of mapped buttons and this view's reading
  /// of the pen's tail each see the other. Null = this view keeps its own
  /// (a sheet's ink: no button holds a pick there).
  final CanvasToolHolds? toolHolds;

  /// FILL mode (R22-A): non-null while the fill tool is active — a
  /// primary press floods its range here, marked while it is held
  /// (I-160), and the lift lays it as one stroke (`promoteFillDabs`): the
  /// overlay shows the result tiles the very next frame and the commit
  /// lands them through [onSourceStrokeCommitted] with their pictures
  /// already made — no tile-by-tile reveal on big fills.
  final FillRangeAt? fillRangeAt;

  /// Whether a held fill takes in every region its press passes over
  /// rather than moving its range (「연속 채우기」, I-160 —
  /// `FloodFillOptions.continuous`). Asked as the press moves, as
  /// [inputSettings] is; null = never.
  final ValueGetter<bool>? fillsContinuously;

  /// The fill's gradient knobs in hand and the sub colour they may run to
  /// (I-160 — `FloodFillOptions.gradient`): on, the lift holds the range
  /// for the next press, whose drag lays a gradient across it. Asked as
  /// the press lifts and as the drag moves, as [inputSettings] is; null =
  /// never on.
  final ValueGetter<FillGradientInHand>? fillGradient;

  /// R26 #18: what a stroke or a fill starting NOW is confined to, in this
  /// view's cel; null confines it to nothing. Asked at the start of each,
  /// as [celNow] and [inputSettings] are, so a selection or a softness
  /// changed since the last build has nothing to wait for. The clip goes to
  /// the RASTERIZER, which masks the accumulated stroke's alpha inside the
  /// pre-blend kernel, so
  /// the tiles the user sees and the tiles pen-up promotes are already
  /// clipped. (It used to be a painter clipPath over the overlay; that
  /// showed the right thing but cost the whole-coordinate replacement
  /// path — a clipped overlay cannot own a coordinate — so every selected
  /// stroke fell back to a per-frame isolation layer.)
  final SelectionClip? Function()? selectionNow;

  /// The live-stroke overlay. HOST-OWNED when non-null, which is what lets
  /// the editing canvas draw the active layer inside its composite tree: a
  /// folder composites into one offscreen, so the layer being drawn on has to
  /// be paintable by the same painter that opened it. Null keeps
  /// the view's own model (standalone hosts, tests).
  final ActiveStrokeOverlayModel? overlayModel;

  /// Whether this view PAINTS. False leaves it input-only — the merged
  /// stack painter draws the surface + overlay in tree order instead.
  /// Input is untouched either way: the Listener is this widget's.
  final bool paintsContent;

  /// Zoom/pan applied to the canvas display and input mapping. Viewport
  /// GESTURES (middle-drag pan, wheel zoom) live on the panel's
  /// [CanvasViewportGestureLayer], not here — this view only draws.
  final CanvasViewport viewport;

  @override
  State<InteractiveBrushEditCanvasView> createState() =>
      _InteractiveBrushEditCanvasViewState();
}

class _InteractiveBrushEditCanvasViewState
    extends State<InteractiveBrushEditCanvasView> {
  // ── what a pointer means: its own object, in its own file ────────────
  //
  // A collaborator (canvas/brush_edit/brush_edit_press.dart, a part of
  // this library). The four Listener callbacks below are its entry
  // points; the State keeps only the fields its siblings also read.
  late final _BrushEditPress _press = _BrushEditPress(this);

  int? _activeDrawingPointer;

  // The press that makes its cel first (Round 6).
  late final _BrushEditCelPress _celPress = _BrushEditCelPress(this);

  /// PEN-12 #4: the touch stroke's commitment tracking — sub-slop, a
  /// simultaneous second finger still converts the pair to navigation;
  /// committed, extra fingers are ignored (the mid-line vanish fix).
  Offset? _touchStrokeDownPosition;
  bool _touchStrokeCommitted = false;

  var _nextSequence = 0;
  final List<BrushDab> _collectedDabs = <BrushDab>[];
  var _breakCurrentVisibleSegment = false;
  CanvasPoint? _previousRawCanvasPosition;
  BrushEditCanvasInputSettings? _activeStrokeInputSettings;

  /// What the pen read at the latest pointer sample — ONE value, so it is
  /// saved and put back whole ([PenReadingsChange]).
  ///
  /// * pressure, 0..1. Devices without pressure report a zero range and are
  ///   treated as full pressure, so a mouse draws exactly as before.
  /// * lean: azimuth in degrees and a 0..1 altitude, or null when nothing
  ///   measured one. ⚠️ONE FIELD, not two. Azimuth without altitude is a
  ///   lean in a direction nothing reported, and `BrushDab` refuses that
  ///   pair outright — so the reading is present or absent as a whole. Null
  ///   is what a mouse and a finger report, and it is NOT the same as an
  ///   upright pen (유저 2026-09-09, `brush-tilt-no-device-Q1` 답 1).
  /// * twist: how far the pen was turned about its barrel, in degrees
  ///   clockwise — null when nothing measured one, which is NOT a pen
  ///   turned to 0° (F-176-Q9).
  /// * speed: how fast the pen travelled into the sample, 0..1 against the
  ///   ceiling the app fixes. A pen that has just landed — and every
  ///   stroke's first dab — rests at 0.0.
  PenReadings _readings = (
    pressure: 1.0,
    lean: null,
    twist: null,
    speed: 0.0,
  );

  // The held button (Round 6): a mapped button the eraser stands in for.
  late final _BrushEditHold _hold = _BrushEditHold(this);

  /// Placement dynamics (scatter/jitter/direction rotation) for the active
  /// stroke; created at pointer-down from the stroke's settings snapshot.
  BrushStrokeDynamics? _strokeDynamics;

  /// The active stroke's SECOND tip's stroke, walking its path
  /// ([BrushSecondStroke]); null for a brush with one tip. Made at
  /// pointer-down from the stroke's settings snapshot ([_BrushEditStroke]).
  BrushSecondStroke? _secondStroke;

  /// How far the active stroke has come, for its 入り抜き
  /// ([BrushInAndOutAlong]). Made with the stroke from its settings
  /// snapshot ([_BrushEditStroke]).
  BrushInAndOutAlong? _inAndOut;

  /// Latest known stroke direction (visual CCW degrees); kept across
  /// stationary events so direction-following tips do not snap back.
  double? _lastDirectionDegrees;

  /// Last dab of the UNTRANSFORMED interpolation chain. Interpolation must
  /// anchor on the base chain — anchoring on scattered/jittered dabs would
  /// wander the spacing.
  BrushDab? _previousBaseDab;

  /// Ground-colour mixing for the stroke in flight, or null when the brush
  /// paints its own colour flat: it numbers the stroke's steps, so it must
  /// see the dabs in stroke order. The ground they read is the cel as it
  /// stood when the stroke began ([BrushLiveStrokeRasterizer.mixOver]).
  BrushGroundColorMixer? _groundMixer;

  /// The pen's stroke's 손떨림 보정 (F-418): made at pointer-down from the
  /// brush's own, none when it steadies nothing; pen positions run through
  /// it BEFORE clipping and interpolation, so every downstream route sees
  /// the smoothed chain.
  StrokeStabilizer? _stabilizer;

  /// The line the pen's stroke has been laid along so far, each point with
  /// what it read there — what its 後補正 smooths and its 抜き ends at
  /// pen-up (F-418, brush-in-and-out). Null
  /// for a stroke the tool lays: it draws no line of the pen's.
  List<PenPoint>? _drawn;

  /// The stroke's dice ([_BrushEditStroke._armItsOwn]) — kept so a stroke
  /// laid again rolls its scatter and jitter as it first did.
  int _strokeDice = 0;

  /// The active stroke's lock — a snapping perspective's ray, or the eight
  /// ways while Shift is held (I-61): created at pointer-down, and fed
  /// AFTER the stabilizer — smoothing a snapped line would bend the
  /// straightness back out of it.
  StrokeLock? _strokeLock;

  /// The acting symmetry's copy transforms, frozen at pointer-down so an
  /// axis edited mid-stroke cannot tear the stroke in half. One identity
  /// entry (or none) means no replication.
  List<GuideTransform> _symmetryTransforms = const [];

  /// Live overlay state. Pointer moves blend new dabs into [_liveRasterizer]
  /// (the exact commit-rasterizer math) and picture the touched overlay
  /// tiles inside the same call; the model's notification repaints the
  /// canvas painter directly — no widget rebuild per move, and the pixels
  /// on screen are the pixels the commit will keep.
  ///
  /// OWNED here only when the host does not supply one. A host that draws
  /// the active layer inside its own composite tree owns it instead (see
  /// [InteractiveBrushEditCanvasView.overlayModel]) — the stroke path
  /// below is identical either way, it just writes into a model somebody
  /// else can also paint from.
  late final ActiveStrokeOverlayModel _ownedOverlayModel =
      ActiveStrokeOverlayModel();

  // ── the stroke overlay: its own object, in its own file ─────────────
  //
  // A collaborator (canvas/brush_edit/brush_edit_overlay.dart, a part of this library).
  // The State keeps the entry points its pointer handlers call.
  late final _BrushEditOverlay _overlay = _BrushEditOverlay(this);

  BrushLiveStrokeRasterizer? _liveRasterizer;

  /// Dabs collected since the last rasterized batch: one frame callback
  /// blends what a press, a path, a shape or a pen's samples queued. Dab
  /// generation, order and blend math are the same either way — the batch
  /// is byte-identical to per-event blending, and pen-up flushes
  /// synchronously before commit.
  ///
  /// ↩️Every pointer sample queued here until F-512 (rasterizing per event
  /// «multiplied the blend work for zero visible benefit», 2026-07-08).
  /// ↩️From F-512 (10-31) to F-600 (11-17) a pen's sample blended as it
  /// came ([_BrushEditStroke.takeSample]), so that a step asked late in a
  /// frame (`StepPace`) held what came in it. 🔬Main PC, 144 Hz, input at
  /// 1000 Hz: a frame every vsync still. That step went with the picture
  /// medium (5987bdfb1, 11-09): the picture is made at the paint, after
  /// this callback, so a sample blended as it comes is on no frame sooner
  /// — and each was a pile of its own, a GPU submission. A mouse reports
  /// at 1000 Hz, five times a pen, and a message a busy thread held hands
  /// on every point it missed: the piles went with the mouse's rate, and
  /// their work fed the load that made them (F-600, 유저: 「펜은 어느정도
  /// 빠른데 마우스는 심하게 느림」). 🔬Main PC, the measuring scene's band
  /// full, a stroke of 16 / 32 / 64 points a frame: a step's handling
  /// 4.7 / 6.8 / 10.2 ms at a pile a point, 1.0 ms at one
  /// a frame. ⛔Once a frame, not at every queue: a post-correcting brush
  /// lays its whole line again at the pen-up, a queue a point, and that
  /// held this thread 72 ms on the main PC and 144 on the Surface Pro 11.
  final List<BrushDab> _pendingOverlayDabs = <BrushDab>[];
  bool _overlayFlushScheduled = false;

  /// The canvas's pictures, going up together: what a stroke's step waits
  /// for while one is being drawn ([_heldForTheFramesDrawn]) — none where
  /// this view stands under no canvas's.
  PicturesUpTogether? _picturesUp;

  /// Whether a frame of the canvas's pictures is being drawn — and, where
  /// one is, [again] asked once every such frame is up. ONE STEP A FRAME
  /// SHOWN for whatever puts a step of the live drawing on the engine: a
  /// hand stroke's ([_BrushEditOverlay.stepPendingOverlayDabs], where the
  /// law and its measure are) and a dragged shape's ([_BrushEditShapeShow])
  /// alike.
  bool _heldForTheFramesDrawn(void Function() again) {
    final drawn = _picturesUp?.aStepWaitsFor;
    if (drawn == null) {
      return false;
    }
    unawaited(
      drawn.then((_) {
        if (mounted) {
          again();
        }
      }),
    );
    return true;
  }

  /// The keepers this view holds its hands up to — taken as it comes up,
  /// so it puts its own hands down there as it goes.
  late final ViewHand<StrokeLander>? _landerKeeper = widget.strokeLander;
  late final ViewHand<ShapeShow>? _shapeKeeper = widget.shapeShow;
  late final ViewHand<GradientRangeHold>? _holdKeeper =
      widget.gradientRangeHold;

  @override
  void initState() {
    super.initState();
    CanvasTouchContacts.addMultiTouchListener(_press.handleSharedMultiTouch);
    _landerKeeper?.up(_landForASave);
    _shapeKeeper?.up(_shapeShow);
    _holdKeeper?.up(_fill);
    _toolHolds.handOver = _door;
    _onTheEngine.start();
  }

  /// This view's [StrokeLander].
  LandedNow _landForASave() {
    final strokeLanded = _press.landActiveStroke();
    final fill = _fill.landLetGo();
    return (landed: strokeLanded || fill.landed, coming: fill.coming);
  }

  /// This view's door for a press it could not hear
  /// ([CanvasToolHolds.handOver]) — one closure, so the view takes down
  /// the door it put up and no other.
  late final void Function(PointerEvent event) _door = _press.handedOver;

  @override
  void didUpdateWidget(covariant InteractiveBrushEditCanvasView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A keeper named anew here would never hear this view's hands, and the
    // one it held them up to would keep them past its going (F-419).
    assert(
      identical(widget.strokeLander, _landerKeeper) &&
          identical(widget.shapeShow, _shapeKeeper) &&
          identical(widget.gradientRangeHold, _holdKeeper),
      'a view keeps the keepers it held its hands up to',
    );
    // The view no longer REMOUNTS per cel (R13-2): the old frameId-keyed
    // remount tore down and re-inflated this whole subtree on every frame
    // flip, and that element + render-tree rebuild summed to a 40-80ms
    // UI-thread hitch — the constant flip lag. A cel identity change now
    // resets the per-stroke state in place; everything else (session
    // state, lineage) flows through the ordinary rebuild.
    if (!identical(oldWidget.toolHolds, widget.toolHolds)) {
      final before = oldWidget.toolHolds ?? _ownToolHolds;
      if (identical(before.handOver, _door)) {
        before.handOver = null;
      }
      _toolHolds.handOver = _door;
    }
    // ⛔Not the fill tool put down: that is the panel's to say
    // (`_BrushCanvasPanelState._followStructure`, through
    // [InteractiveBrushEditCanvasView.gradientRangeHold]). ↩️This view let
    // its fill go whenever the bucket left the hand — a second copy of that
    // law, which took a tool held only while a key was down (Alt's
    // eyedropper) for the bucket put down
    // (a-lone-alt-tap-leaves-the-held-range-deaf-Q1, 유저 2026-12-11).
    if (oldWidget.layerId != widget.layerId ||
        oldWidget.pictureId != widget.pictureId) {
      _letGoOfWhatIsInFlight();
    }
  }

  /// Lets go of what is in flight on the cel, landing none of it — the
  /// stroke, what the fill holds, a shape laid, and the overlay they show
  /// on: the cel went from under them ([didUpdateWidget]), or the engine
  /// they are drawn on did ([_onTheEngine]).
  void _letGoOfWhatIsInFlight() {
    _endStrokeAfterTheFrame();
    _fill.letGo();
    // A shape laid on the cel that went is no shape of this one's.
    _shapeShow.drop();
    _overlay.resetOverlay();
    // clear() before dropping: the live tiles are native-backed (R21)
    // and return to the engine's free list through it.
    _liveRasterizer?.clear();
    _liveRasterizer = null;
  }

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다. 잃는 것은 그리던 획 정도다」 —
  /// what is in flight is drawn on the engine's stroke, which goes with its
  /// device: let go of as it is where its cel goes, and the next press
  /// draws on the next engine's.
  late final StandsOnTheAppsEngine _onTheEngine = StandsOnTheAppsEngine(
    letGo: _letGoOfWhatIsInFlight,
  );

  /// Ends a stroke in flight from OUTSIDE a pointer event — its cel changed
  /// under the pen, the engine it is drawn on went, or the view is going —
  /// and says so after the frame: one it asks for, where none is on its
  /// way.
  ///
  /// R13-4: this runs inside the build/update phase. The stroke-end
  /// callback reached ancestor setState (the panel's _strokeActive then;
  /// since 2026-09-26 the session's input flag, whose listeners still
  /// rebuild widgets) — firing it synchronously threw "setState during
  /// build" (the mid-stroke flip red screen). Reset silently, notify
  /// post-frame.
  ///
  /// 🚨F-232: the teardown reset silently and never said so, trusting the
  /// panel's own dispose to — but a view can go while its panel stays, and
  /// then the host kept 「the pen is down」 until some later stroke ended:
  /// every seek refused, and every undo whose edit lay on another frame
  /// walking nowhere.
  void _endStrokeAfterTheFrame() {
    final hadActiveStroke = _activeDrawingPointer != null;
    _stroke.clearStrokeInputState();
    if (hadActiveStroke) {
      final notify = widget.onActiveStrokeChanged;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notify?.call(StrokeInFlight.none);
      });
      // An engine goes between two frames, and a view that keeps the
      // input alone has no painter of its own to ask for the next.
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  @override
  void dispose() {
    // ⛔FIRST, and before anything this view owns is torn down: a lander
    // still published after that point would land a stroke into freed
    // rasterizer tiles. Putting it down is the only thing that says 「there
    // is no pen here any more」.
    _landerKeeper?.down(_landForASave);
    _shapeKeeper?.down(_shapeShow);
    _holdKeeper?.down(_fill);
    if (identical(_toolHolds.handOver, _door)) {
      _toolHolds.handOver = null;
    }
    _onTheEngine.stop();
    // A view taken away mid-stroke still hears the rest of the gesture —
    // Flutter routes it along the path the press found — and must not land
    // it: what it would land on is torn down right here.
    _endStrokeAfterTheFrame();
    ShownCels.instance.hide(this);
    // Only OUR model — a host-owned one outlives this view (it survives
    // the layer switches that rebuild us).
    if (widget.overlayModel == null) {
      _ownedOverlayModel.dispose();
    } else {
      _overlay._overlayModel.reset();
    }
    _liveRasterizer?.clear(); // Native tiles back to the engine (R21).
    // R26 #5: a view disposed mid-touch never sees its pointer-up — its
    // contacts must leave the app-wide census or ink stays blocked.
    _press.releaseTouchContacts();
    CanvasTouchContacts.removeMultiTouchListener(_press.handleSharedMultiTouch);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _picturesUp = PictureUpViewScope.togetherOf(context);
    // The canvas says which cel it draws — only while it draws one; the
    // merged stack draws it otherwise, and says so itself.
    if (widget.paintsContent && widget.editable) {
      ShownCels.instance.show(
        this,
        (widget.layerId, widget.pictureId),
        pictured: ShownCels.asItIs,
      );
    } else {
      ShownCels.instance.hide(this);
    }
    // ⚠️ONE TREE SHAPE, editable or not. It used to return a bare
    // `SizedBox.expand()` while standing down, and that is what made I-10's
    // second half impossible: a listener that appears only after the cel
    // exists cannot be in the hit path of the press that created it. The
    // listener is here either way now — TRANSLUCENT while standing down, so
    // what is under this view in the panel's Stack keeps receiving exactly
    // as it did when nothing was built at all.
    //
    // ⛔Still nothing PAINTED while standing down: the cel the playhead has
    // LEFT must not be drawn ([celNow] answers with it until the host
    // builds again), which is what the flag was written for.
    final canvasSize = widget.celNow().canvasSize;
    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportWidth = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : canvasSize.width.toDouble();
        final viewportHeight = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : canvasSize.height.toDouble();

        return SizedBox(
          width: viewportWidth,
          height: viewportHeight,
          child: Listener(
            key: const ValueKey<String>(
              'interactive-brush-edit-canvas-view-listener',
            ),
            behavior: widget.editable
                ? HitTestBehavior.opaque
                : HitTestBehavior.translucent,
            onPointerDown: _press.pointerDown,
            onPointerMove: _press.pointerMove,
            onPointerUp: _press.pointerUp,
            onPointerCancel: _press.pointerCancel,
            onPointerHover: _hold.handlePointerHover,
            // paintsContent false: the merged stack painter draws this
            // surface in TREE order (inside whatever folder buffer holds
            // it) — this view stays for input alone. The listener above is
            // untouched, so the stroke path is identical.
            child: widget.paintsContent && widget.editable
                ? ClipRect(
                    key: const ValueKey<String>(
                      'interactive-brush-edit-canvas-clip',
                    ),
                    // The viewport transform is applied inside the painter
                    // (not by a Transform widget) so the canvas rasterizes
                    // at final device resolution in one picture —
                    // pixel-stable at fractional zoom.
                    child: BrushEditCanvasView(
                      surface: widget.celNow(),
                      viewport: widget.viewport,
                      showTransparentBackground:
                          widget.showTransparentBackground,
                      overlayModel: _overlay._overlayModel,
                      lineage: (widget.layerId, widget.pictureId),
                    ),
                  )
                : const SizedBox.expand(),
          ),
        );
      },
    );
  }

  // ── the stroke: its own object, in its own file ─────────────────────
  //
  // A collaborator (canvas/brush_edit/brush_edit_stroke.dart, a part of this library).
  // The State keeps the entry points its pointer handlers call.
  late final _BrushEditStroke _stroke = _BrushEditStroke(this);

  late final _BrushEditPathStroke _pathStroke = _BrushEditPathStroke(this);

  /// The shape tool's shape while it is dragged (I-69-Q4ⓒ).
  late final _BrushEditShapeShow _shapeShow = _BrushEditShapeShow(this);

  /// What the stroke's contact has read so far, and what it holds until it
  /// has (H43).
  late final _BrushEditOpening _opening = _BrushEditOpening(this);

  /// Who holds the tool besides the hand on the keys — the host's when it
  /// handed one. [CanvasToolHolds.penTail] is this view's to write: whether
  /// the pen-tail mapping is engaged (the pen is turned tail-down). Not a
  /// button hold: it spans strokes until the pen is turned back over.
  late final CanvasToolHolds _ownToolHolds = CanvasToolHolds();
  CanvasToolHolds get _toolHolds => widget.toolHolds ?? _ownToolHolds;

  /// EVERY tool works anywhere on the pasteboard (Flash-style — the
  /// stage rectangle is a crop at composite time, not an input
  /// boundary): strokes, eyedropper picks and fill taps alike.
  bool _isInsidePasteboard(CanvasPoint localPosition) => widget
      .celNow()
      .pasteboard
      .containsPoint(x: localPosition.x, y: localPosition.y);

  CanvasPoint _canvasPositionFromLocal(Offset localPosition) =>
      widget.viewport.viewportOffsetToCanvas(localPosition);

  /// Builds a dab carrying the base tool size/opacity and the current input
  /// pressure. Pressure scaling is applied after interpolation (see
  /// [_pressure.withPressureDynamics]) so each inserted dab scales by its own
  /// interpolated pressure rather than the segment endpoint's.
  BrushDab _dabFromPosition(
    CanvasPoint localPosition, {
    required int sequence,
  }) {
    final settings = _activeStrokeInputSettings ?? widget.inputSettings();
    return BrushDab(
      center: localPosition,
      color: settings.color,
      size: settings.size,
      // F-12: a dab carries only its OWN variation (the pressure curve and
      // the jitter multiply this). The tool's opacity is the accumulated
      // stroke's ceiling and rides `BrushDabSequence.opacity` instead.
      // F-205 (유저 2026-09-28): the variation is a ceiling too — a dab
      // settles at its opacity where dabs pile up (`GpuDab.opacity`).
      // ↩️Per dab it multiplied like flow, and a light press piled up to the
      // full slider wherever the stroke crossed itself.
      opacity: 1,
      flow: settings.flow,
      hardness: settings.hardness,
      pressure: _readings.pressure,
      sequence: sequence,
      tiltAzimuthDegrees: _readings.lean?.azimuthDegrees ?? 0.0,
      tiltAltitude: _readings.lean?.altitude,
      twistDegrees: _readings.twist,
      speed: _readings.speed,
      roundness: settings.roundness,
      angleDegrees: settings.angleDegrees,
      tipMask: settings.tipMask,
      // The second tip is a stroke of its own ([_secondStroke]); every dab
      // of the stroke carries how the two show.
      dual: settings.shape.dualView,
      keepsDarkest: settings.shape.keepsDarkestDab,
      textureMask: settings.textureMask,
      textureScale: settings.textureScale,
      textureDensity: settings.textureDensity,
      textureMode: settings.textureMode,
      // 🚨THE EDGE STEP AND THE DUAL DENSITY WERE NOT HERE, and the panel
      // has been writing both for a while: 아웃 오브 the brush's settings,
      // into the shape, and no further. The only producer that ever carried
      // `antiAlias` onto a dab was `BrushDab.fromInputSample` — which
      // nothing in the app called — so the pin that watched it was green
      // while the canvas ignored the setting entirely.
      antiAlias: settings.antiAlias,
      erase: settings.erase,
      blurs: settings.blurs,
    );
  }

  /// Scales freshly interpolated dabs by their pressure per the active
  /// stroke's pressure curves (BB-3). Returns the input unchanged when no
  /// curve is set, so the common no-pressure path stays allocation-free.
  /// Resolves the colour a mixing brush deposits, after the dynamics have
  /// settled each dab's final position — scatter moves dabs, and the ground
  /// has to be read where the dab actually lands.
  List<BrushDab> _withGroundMixing(List<BrushDab> dabs) =>
      _groundMixer?.apply(dabs) ?? dabs;

  // ── pressure and the stamp: their own object ────────────────────────
  //
  // A collaborator (canvas/brush_edit/brush_edit_pressure.dart, a part of this library).
  // The State keeps the entry points its pointer handlers call.
  late final _BrushEditPressure _pressure = _BrushEditPressure(this);

  /// Rolled from the stroke's press, as [_inputRandom] is.
  math.Random _spacingRandom = math.Random();

  /// The ランダム row's dice for every per-dab setting (F-176-Q2), rolled
  /// from the stroke's press like the others.
  math.Random _inputRandom = math.Random();

  /// Creates or recycles the live stroke rasterizer for the current canvas.
  void _prepareLiveRasterizer() {
    final surface = widget.celNow();
    final pasteboard = surface.pasteboard;
    final existing = _liveRasterizer;
    // The stroke grid IS the cel grid (the promotion round's premise: a
    // result tile stands in for the committed tile at its coordinate).
    if (existing == null ||
        existing.pasteboard != pasteboard ||
        existing.tileSize != surface.tileSize) {
      existing?.clear(); // Native tiles return to the engine (R21).
      _liveRasterizer = BrushLiveStrokeRasterizer(
        pasteboard: pasteboard,
        tileSize: surface.tileSize,
      );
    } else {
      existing.clear();
    }
    // R26 #18: the selection reaches the KERNEL through the rasterizer.
    // Captured once per stroke — it cannot change mid-stroke (the
    // selection layer is not mounted while a painting tool is active).
    _liveRasterizer!.selectionClip = widget.selectionNow?.call();
    // F-12: and so does the opacity ceiling, by the same route and with
    // the same "captured once per stroke" rule — the dabs carry only their
    // own variation now, so this is the only place the tool's opacity
    // enters the live pixels.
    final settings = _activeStrokeInputSettings ?? widget.inputSettings();
    _liveRasterizer!.strokeOpacity = settings.opacity;
    // I-75: a blur stroke rewrites the cel as the stroke finds it — the
    // same cel the overlay pre-blends against ([_BrushEditStroke._openOverlay]).
    if (settings.blurs) {
      _liveRasterizer!.blurOver(surface);
    }
    // A mixing brush reads the same cel under its dabs, on the engine.
    if (settings.shape.picksUpGround) {
      _liveRasterizer!.mixOver(surface);
    }
  }

  /// A fill shown and not yet committed: its stamp pieces, the surface its
  /// result tiles were made against, and those tiles ([_BrushEditFill]).
  /// The post-frame commit lands them; a second tap while this is set is
  /// the busy case.
  ({List<BrushDab> dabs, BitmapSurface base, List<PromotedStrokeTile> tiles})?
  _pendingFill;

  /// The press that holds the fill ([_FillPress]). The lift lays its range
  /// ([_BrushEditFill.lift]).
  ///
  /// One value — see the second-finger branch, which is where a press stops
  /// being this fill's gesture.
  _FillPress? _fillPress;

  /// A range picked with the gradient on (I-160), held for the press that
  /// lays its gradient — and that press's drag, from where it landed to
  /// where it runs to, once it is down.
  ///
  /// 🚨The drag's line is shown from HERE ([GradientLine.show]), as the
  /// drag is set: every way a drag ends — the lift, a press given up, the
  /// fill let go — sets it, so none leaves its line up (F-641).
  _HeldForGradient? get _heldForGradient => _held;
  set _heldForGradient(_HeldForGradient? held) {
    _held = held;
    widget.gradientLine?.show(held?.drag);
  }

  _HeldForGradient? _held;

  // ── the fill: its own object, in its own file ───────────────────────
  //
  // A collaborator (canvas/brush_edit/brush_edit_fill.dart, a part of this library).
  // The State keeps the entry points its pointer handlers call.
  late final _BrushEditFill _fill = _BrushEditFill(this);
}
