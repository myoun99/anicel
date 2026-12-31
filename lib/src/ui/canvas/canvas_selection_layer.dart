import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/identity_memo.dart';
import '../../core/point_bounds.dart';
import '../../core/stroke_by_the_span.dart';
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart' show BitmapTile;
import '../../models/brush_dab.dart';
import '../../models/brush_dab_sequence.dart';
import '../../models/brush_stamp_image.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_shape_kind.dart';
import '../../models/canvas_viewport.dart';
import '../../models/drawing_guide.dart';
import '../../models/guide_transform.dart';
import '../../models/shape_tool_options.dart' show ShapeToolOptions;
import '../../models/tile_coord.dart';
import '../../models/transform_values.dart';
import '../../models/viewport_point.dart';
import 'dart:math' as math;

import '../../models/app_input_settings.dart';
import '../../services/bitmap_surface_brush_commit.dart';
import '../../services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/command.dart' show WorkAhead;
import '../../services/guide_geometry.dart';
import '../../services/guide_stroke_input.dart' show ShiftLine;
import '../../services/input/pen_path.dart';
import '../../services/resample/resample_kernel.dart';
import '../../services/stamp_carry.dart';
import '../../services/transform_box_law.dart';
import '../../models/pasteboard_bounds.dart';
import '../../native/beneath_the_window.dart';
import '../brush/canvas_selection_commands.dart';
import '../brush/transform_tool_options.dart';
import '../dashed_path.dart' show antsDashes;
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/behind_the_wait_window.dart';
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../shortcuts/tool_modifier.dart';
import '../shortcuts/tool_modifier_held.dart';
import '../text/app_strings.dart' show AppText;
import '../timeline/memo_token.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/flip_glyph.dart';
import '../widgets/handle_mark.dart';
import 'box_chrome.dart' show SelectionTransformChrome;
import 'box_on_screen.dart';
import 'box_press.dart' show boxHandleAt;
import 'canvas_drag_in_flight.dart';
import 'canvas_touch_contacts.dart';
import 'float_warp.dart';
import 'interactive_brush_edit_canvas_view.dart'
    show InteractiveBrushEditCanvasView;
import 'line_in_hand.dart' show linesInHand;
import 'outline_in_hand.dart';
import 'picture_up_view.dart';
import 'selection_ants_painter.dart';
import 'selection_drag.dart';
import 'selection_stage.dart';
import 'transform_box.dart';
import 'selection_float_overlay.dart';
import '../effective_device_pixel_ratio.dart';
import '../input/value_control_pointers.dart';
import '../listenable_rebind.dart';
import '../told_outside_the_build.dart';
import 'canvas_press.dart';
import 'canvas_target_pill.dart';
import 'canvas_viewport_offset.dart';

/// One picture a lift takes up: the stamp that floats, and where it shows.
///
/// [showsOn] is where its pixels go (TS1): the composite that draws the row
/// it was lifted from reads it and draws them at that row's depth, so the
/// rows above occlude the live preview exactly as they occlude the
/// committed result. Null = no composite behind this layer (the conte, the
/// timesheet, the cut envelope, and tests that mount the layer alone): the
/// float then draws itself here, from the same description — the mount
/// point differs, the drawing does not.
///
/// 🗣️유저 2026-10-02 (I-37): 「폴더 전체를 하나로 들도록」 — a folder's lift
/// takes one up from each row it holds, each shown in its own row, and so
/// does a frame range's across rows (F-329); a cel's lift takes one.
///
/// [landsOn] is the cel it lands on, for the row that shows it
/// ([SelectionFloatPaint.shownOn]) — null where nothing shows it in a row.
///
/// [surface] is [stampDab] laid on a surface of its own ahead of the lift
/// ([floatSurfaceOf]) — by a box at rest; null: the layer lays it when it
/// floats.
typedef LiftedFloat = ({
  BrushDab stampDab,
  SelectionFloatOverlay? showsOn,
  FloatLandsOn? landsOn,
  BitmapSurface? surface,
});

/// What [CanvasSelectionLayer.contentBoundsProvider] answers, asked.
typedef _InkOf =
    ({int left, int top, int rightExclusive, int bottomExclusive})?
    Function();

/// [dab] laid on a surface of its own on [pasteboard] — the floating copy
/// of a lift's pixels the box draws, made at the lift or ahead of it
/// (🗣️opening-a-transform-box-holds-the-ui-over-half-a-second-Q1, 「상자가
/// 뜰 때 미리 들기」: by a box at rest, as its cuts are).
BitmapSurface floatSurfaceOf(BrushDab dab, PasteboardWall pasteboard) {
  debugFloatSurfacesMade += 1;
  return materializeBrushDabSequenceOnBitmapSurface(
    surface: _floatGround(pasteboard),
    sequence: BrushDabSequence([dab]),
  ).surface;
}

/// [floatSurfaceOf] with no wait for the GPU
/// ([materializeStampOnceTold]): the float a box at rest lays ahead of
/// the press. [unput] is called where the surface's tiles were not put
/// after all: it is forgotten there, and the press lays its own.
Future<BitmapSurface> floatSurfaceOnceTold(
  BrushDab dab,
  PasteboardWall pasteboard, {
  required void Function() unput,
}) async {
  debugFloatSurfacesMade += 1;
  final laid = await materializeStampOnceTold(
    surface: _floatGround(pasteboard),
    dab: dab,
    unput: unput,
  );
  return laid.surface;
}

/// [floatSurfaceOf] of a lift that took [tiles] whole, where they lie on
/// the canvas: those very tiles on a surface of their own on [pasteboard]
/// — what their stamp lands as there, with no pixel laid
/// (`liftTakingWholeTiles`).
BitmapSurface floatSurfaceOfTiles(
  Map<TileCoord, BitmapTile> tiles,
  PasteboardWall pasteboard,
) {
  debugFloatSurfacesMade += 1;
  return _floatGround(pasteboard).copyWith(tiles: tiles);
}

/// What a float is laid on: a surface of its own on [pasteboard], bare.
BitmapSurface _floatGround(PasteboardWall pasteboard) => BitmapSurface(
  canvasSize: pasteboard.canvas,
  pasteboardReach: pasteboard.reach,
);

/// How many floats' surfaces [floatSurfaceOf] — or [floatSurfaceOfTiles] —
/// laid: a test's count of what a press lays that a box at rest laid
/// already.
@visibleForTesting
int debugFloatSurfacesMade = 0;

/// The shape tool's settings of a host that has none
/// ([CanvasSelectionLayer.shapeOptions]): as nobody has set them — no kept
/// ratio, from a corner, the eight ways, sharp corners.
ShapeToolOptions _noShapeOptions() => const ShapeToolOptions();

/// [CanvasSelectionLayer.polygonCorners] as nobody has set it.
int _freshPolygonCorners() => RegularPolygonCorners.fresh;

/// A finished outline handed to a tool that takes one, and where the hand
/// began it, [begunAt] — a box's corners are laid from its top left,
/// whichever way it was dragged.
typedef OutlineDrawn =
    void Function(CanvasSelectionRegion outline, CanvasPoint begunAt);

/// The P9 selection interaction layer, mounted over the canvas while a
/// selection tool is active (Photoshop/CSP language):
///
/// - Dragging on empty ground draws a NEW region — rectangle marquee or
///   freehand lasso — shown as marching ants.
/// - Dragging INSIDE the region moves the selection's PIXELS (R19 pixel
///   model): the shape's raster lifts once (erase lands raw, the stamp
///   floats), every drag/Ctrl+T only moves the float, and the CONFIRM
///   adopts the whole session as ONE history entry.
/// - A click (degenerate drag) deselects; Ctrl+D arrives through
///   [selectionCommands].
/// - A move to another frame, row or cut KEEPS the region (F-86); the next
///   move lifts it afresh from the cel it then stands on.
///
/// All region geometry lives in CANVAS coordinates, so the ants stay
/// glued to the artwork through pan/zoom/rotation.
class CanvasSelectionLayer extends StatefulWidget {
  const CanvasSelectionLayer({
    super.key,
    required this.tool,
    this.shapeKind = CanvasShapeKind.rect,
    required this.viewport,
    required this.pasteboard,
    this.stage,
    required this.frameToken,
    this.onShapeCommitted,
    this.onCutOutline,
    this.onFillOutline,
    this.onDrawMask,
    this.onDrawShape,
    this.onDrawShapeDragged,
    this.shapeOptions = _noShapeOptions,
    this.polygonCorners = _freshPolygonCorners,
    this.onPressNeedsCel,
    this.guides,
    this.shiftLine,
    this.selectionCommands,
    this.onDragActiveChanged,
    this.onModifierTouchDragActiveChanged,
    this.onLiftRequested,
    this.onBoxAtRest,
    this.onLiftConfirmed,
    this.onLiftReverted,
    this.confirmLandsOn,
    this.confirmAhead,
    this.contentBoundsProvider,
    this.transformOptions = TransformToolOptions.defaults,
    this.onTransformOptionsChanged,
    this.combineMode,
    this.selectionPill,
    this.oneFingerAction,
    required this.antsTold,
  });

  /// Whose ants are up — the host's, so the ants it draws while this layer
  /// is not mounted hand over to this layer's and back with no asking
  /// again.
  final AntsOnceTold antsTold;

  /// The host's own one-finger answer — a finger drives this layer only
  /// where that answer is draw ([AppInput.toolAcceptsPointer]). Null = the
  /// user's slot.
  final CanvasTouchDragAction? oneFingerAction;

  /// The transform tool's knobs: which of 일반/퍼스/메쉬 the box is in, how
  /// the resample turns pixels into other pixels (the tent mean that
  /// smooths, or the coverage argmax that copies source words through
  /// untouched so a two-value drawing stays two-valued), and the mesh grid
  /// size.
  ///
  /// All of it is a property of the TOOL, not a declaration about the
  /// layer's content — nothing here inspects the picture to decide.
  final TransformToolOptions transformOptions;

  /// Where the box's pill turns [transformOptions]' 안티앨리어스 — the
  /// transform settings' switch's own value (I-165). Null: that button is
  /// refused.
  final ValueChanged<TransformToolOptions>? onTransformOptionsChanged;

  /// How the next drag folds into what is selected (R26 #16) — the select
  /// tile's own (I-190-Q8), asked at the fold. Null: 추가, the default.
  final SelectionCombineMode Function()? combineMode;

  /// The pill under a finished selection ([CanvasSelectionPill]), which the
  /// host makes — it stands on the host's canvas under every other tool too.
  /// Null: none.
  final Widget Function(CanvasSelectionRegion selection)? selectionPill;

  ResampleMode get _resampleMode => transformOptions.resampleMode;

  /// R26 #13 follow-up: the active cel's tight ink bounds (canvas
  /// coordinates, exclusive right/bottom) — the implicit whole-picture
  /// box frames exactly the picture, PS-style, instead of the canvas
  /// rect. Null (or a null result) falls back to the canvas rect.
  final ({int left, int top, int rightExclusive, int bottomExclusive})?
  Function()?
  contentBoundsProvider;

  /// What a finished drag DOES with its outline — select, move, or cut.
  ///
  /// R17-U (이동+Ctrl+T 통합, 핸들 상시): with [CanvasSelectionTool.move] a
  /// selection shows its transform box immediately — grabbing a scale/rotate
  /// handle opens the session on the spot (the lift happens at that first
  /// interaction, never on mere display). Ctrl+T still works everywhere.
  final CanvasSelectionTool tool;

  /// Which outline a drag traces. Ignored by [CanvasSelectionTool.move],
  /// which drags an existing region rather than tracing a new one.
  final CanvasShapeKind shapeKind;

  final CanvasViewport viewport;

  /// The wall of the canvas being edited (I-23, I-109): nothing a selection
  /// lands or lifts reaches past it.
  final PasteboardWall pasteboard;

  /// Where the region stands, on content that is not one cel — null on one
  /// cel, whose canvas is [viewport]'s and [pasteboard]'s own.
  final SelectionStage? stage;

  /// Changes when the edited frame changes — the selection resets (a
  /// region has no meaning on another frame's pixels).
  final Object frameToken;

  /// A committed region change — marquee release, click-away, Ctrl+D —
  /// as (before, after); the host wraps it into the selection-shape
  /// history command (R11-⑧: selecting is undoable). Null applies changes
  /// directly with no history (focused tests).
  final void Function(
    CanvasSelectionRegion? before,
    CanvasSelectionRegion? after,
  )?
  onShapeCommitted;

  /// A finished CUT outline, with every copy the symmetry guide makes of
  /// it, as ONE region ([_outlineWithCopies] — the copies the drag's
  /// preview showed). Raised instead of [onShapeCommitted] while a cut
  /// variant is armed — the host lifts the pixels under it into the cut
  /// slot, ONE piece holding every side, and the committed selection is not
  /// touched at all.
  ///
  /// 🗣️the-cut-preview-shows-copies-it-does-not-cut-Q1 (유저 10-09: 「잘라내기도
  /// 대칭을 따른다」) — ↩️it lifted the original alone while the drag showed
  /// the copies too.
  ///
  /// Deliberately not routed through [onShapeCommitted] with a flag: a cut
  /// is not a selection change, so it must not reach the selection history
  /// either. Ctrl+Z after a cut should undo whatever the user last DREW,
  /// not silently swallow one press.
  final OutlineDrawn? onCutOutline;

  /// A finished SHAPE FILL outline, with every copy the symmetry guide makes
  /// of it, as one region — as [onCutOutline] hands it, and for the same
  /// reason: the host paints the outline, and the committed selection is
  /// not touched. The undo it leaves behind is the fill itself, arriving
  /// through the stroke funnel like any other mark.
  final OutlineDrawn? onFillOutline;

  /// A finished MASK shape: its outline, and the box it was drawn in — a
  /// regular polygon's reaches past its corners, every other shape's is its
  /// bounds. The one the hand drew alone: a mask is one outline, so the
  /// symmetry guide makes no copy of it.
  final void Function(CanvasSelectionShape outline, Rect box)? onDrawMask;

  /// A finished SHAPE-TOOL drag (I-69): the path the host draws as the
  /// tool is set to — a stroke of the brush in hand, the tool's own plain
  /// line, or the shape's inside — with every copy the symmetry guide makes
  /// of it, the original first ([drawnCopiesOf]). The
  /// selection is not touched, and the undo it leaves behind is that one
  /// mark's.
  ///
  /// ⚠️A PATH, not an outline: the line is two ends with no inside, so it
  /// is no [CanvasSelectionShape] at all ([MarqueeDrag.path]).
  final ValueChanged<List<DrawnShapePath>>? onDrawShape;

  /// A SHAPE-TOOL drag's path SO FAR, with every copy the guide makes of it
  /// as [onDrawShape] hands them — after every move that changes it — and
  /// null when the drag ends with no shape to draw (a cancel, or a release
  /// on nothing). A release on a shape is [onDrawShape]'s alone. The host
  /// shows the actual result under the outline while the hand drags it
  /// (유저 답 I-69-Q4ⓒ: 「윤곽선은 손을 따라오고, 실제 결과는 따라 그린다」).
  final ValueChanged<List<DrawnShapePath>?>? onDrawShapeDragged;

  /// The shape tool's settings that say how a shape being DRAWN goes
  /// ([_shapeDrawnAsNow]): its 「비율 고정」 (유저 답 I-69-Q5, 2026-10-08:
  /// 「설정 스위치 + Shift」 — a square, a circle, a line on one of the eight
  /// 45° ways, the modifier — Shift, or a finger laid on the glass — turning
  /// it the other way round while held; read by no other verb: a
  /// selection's Shift held at the press is its combine mode, and a lasso's
  /// pressed during the drag its 45° lock), the step a kept line takes
  /// (H118), 「중심에서」 (I-190-Q2, Alt held turning it over) and the
  /// rectangle's corners (I-190-Q1).
  ///
  /// 🚨ASKED AS THE SHAPE IS DRAWN, NOT HANDED AS IT STOOD (H117, 유저
  /// 2026-11-30 on a Galaxy Tab: 「각도스냅 체크해도 스냅안되고 다시
  /// 체크해제하면 오히려 되고」). ↩️It was a value the host read at its
  /// build, and the canvas panel rebuilds for its tool and shape alone
  /// (H40 ②, `BrushCanvasPanel.structureOf`): the first shape after the
  /// switch moved was drawn by the switch as it had stood.
  ///
  /// ↩️One question for them all: it was one question a switch (the ratio
  /// lock, the line's step, from the centre), and the corners would have
  /// been the fourth of one form (I-190-Q1).
  final ShapeToolOptions Function() shapeOptions;

  /// How many corners a regular polygon dragged now has — the tile of the
  /// verb in hand's ([_shapeDrawnAsNow]), whichever verb: select, cut and
  /// fill drag it as the shape tool does (🗣️I-190-Q3 「선택 · 자르기 ·
  /// 채우기 타일 줄에도 같은 한 줄로」). Asked as the shape is drawn, for
  /// [shapeOptions]' reason.
  final int Function() polygonCorners;

  /// Asks the host for a cel to draw on, for a press of the SHAPE tool on a
  /// frame that has none: true when one was made, false when none could be
  /// — and then the host has said why. Null where a cel is already there,
  /// or the host makes none.
  ///
  /// 🚨WHOEVER HEARS THE PRESS ASKS FOR THE CEL, AND ONLY ONE DOES (I-10).
  /// The shape tool's drag is this layer's, and this layer lies over the
  /// drawing view — which stands down on an empty frame and would have
  /// asked — so it asks in the view's stead, AT THE PRESS, as the text
  /// tool's layer does. The cel is there by the release, so the shape lands
  /// inside the event that lifts the pen and takes the block made for it
  /// into its own step of undo; asked at the release, the block would be
  /// settled as a step of its own before the shape could claim it.
  ///
  /// [at] is the press on the canvas: where the content is not one cel, it
  /// says WHICH cel the press draws on — a sheet's, the window the press
  /// lands in (F-420).
  final bool Function(CanvasPoint at)? onPressNeedsCel;

  /// The cut's guides, in CANVAS coordinates — an outline drawn here is
  /// copied by the acting symmetry, and a lasso traced here is locked by
  /// the snapping perspectives (I-110-Q2), the same way a stroke is.
  ///
  /// ⚠️Canvas space, not the artwork space the drawing view's guides are
  /// mapped into: this layer's geometry never leaves canvas coordinates
  /// (see the class doc), so the guides must not either.
  final CutGuides? guides;

  /// The line Shift holds past a stroke ([ShiftLine], I-121), the drawing
  /// view's own: a lasso pressed under the same hold starts on it and goes
  /// along it. Between drags the line asks for itself whether Shift is
  /// still held, as its owner has it ask; this layer says so at a drag's
  /// press and at each point of it. Null — each lasso's Shift is its own.
  final ShiftLine? shiftLine;

  final CanvasSelectionCommands? selectionCommands;

  /// Raised while a selection drag is in progress (the panel holds
  /// viewport gestures exactly like during a stroke).
  final ValueChanged<bool>? onDragActiveChanged;

  /// Raised while a drag that reads a finger as its MODIFIER is in progress
  /// — a transform handle's, a move's, a marquee's — which is where touch
  /// must also stand down: see the touch branch of [_handlePointerDown] for
  /// why an extra finger there neither cancels nor navigates.
  /// ↩️It was `onTransformDragActiveChanged` while the transform handle was
  /// the one such drag.
  final ValueChanged<bool>? onModifierTouchDragActiveChanged;

  /// R14-④/R15-④ bitmap lift: called ONCE per selection shape when the
  /// Move tool first drags it. The host commits the shape's
  /// ERASE (origin pixels vanish immediately) and returns that command's
  /// id plus the lifted STAMP dabs — one per cel it took pixels up from,
  /// never none ([LiftedFloat]) — which the layer floats until the session
  /// confirms, so the original is never visible while moving and a
  /// reverted/zero-move session restores it exactly. Null return = the
  /// shape covers no pixels: the move is a no-op. R19 pixel model: every
  /// session lifts fresh from the CURRENT raster (a confirmed move's next
  /// move re-lifts the landed pixels — byte-identical by construction).
  ///
  /// 🪦Until 2026-09-17 the answer also carried `preLift`, the surface the
  /// lift copied from — the predecessor of every tile of the float built
  /// from this stamp (F-68), which was how that float painted on its first
  /// frame. A float's tiles picture themselves inside the paint now.
  final ({int liftToken, List<LiftedFloat> floats})? Function(
    CanvasSelectionRegion region,
  )?
  onLiftRequested;

  /// What the box at rest frames — the region a press on it would lift
  /// ([_restingBox]) — told at every build, null with none: the host cuts
  /// its cels ahead of that press (🗣️opening-a-transform-box-holds-the-ui-
  /// over-half-a-second-Q1, 「상자가 뜰 때 미리 들기」).
  final ValueChanged<CanvasSelectionRegion?>? onBoxAtRest;

  /// CONFIRM of a move session (R16-①): the host lands [stampDabs] — one
  /// per float, in the order the lift gave them — and adopts the whole
  /// session (raw lift + landed stamps) as ONE history entry
  /// (BrushLiftMoveHistoryCommand).
  /// ⚠️The TRANSFORM travels with the stamp ([StampCarry]): the cels a
  /// range confirm reaches never floated anything, so they need the whole
  /// of it to apply to their own pixels — a displacement read off the stamp
  /// loses the scale and the rotation entirely (유저 2026-09-22, 실기), and
  /// the affine alone loses a quad's or a mesh's warp.
  final void Function(
    int liftToken,
    List<BrushDab> stampDabs,
    StampCarry? carry,
  )?
  onLiftConfirmed;

  /// REVERT (R17-①): the host restores the pre-lift picture byte-exactly;
  /// nothing lands in history.
  final void Function(int liftToken)? onLiftReverted;

  /// The cels a confirm of the open session would land on, asked as 확정 is
  /// pressed: its wait window's measure (F-566). Null for a host that lands
  /// on the one cel it shows.
  final Iterable<Object> Function()? confirmLandsOn;

  /// 🗣️F-615: the work a confirm of the session [liftToken] has ahead of
  /// it, given what the open box does to the canvas ([StampCarry]) and the
  /// stamps its floats land as with the box folded in — the ones
  /// [onLiftConfirmed] is handed — asked beside [confirmLandsOn] as 확정 is
  /// pressed, and worked behind the same wait window before the confirm
  /// lands. Null for a host with nothing to work out ahead.
  final WorkAhead? Function(
    int liftToken,
    StampCarry? carry,
    List<BrushDab> stampDabs,
  )?
  confirmAhead;

  @override
  State<CanvasSelectionLayer> createState() => _CanvasSelectionLayerState();
}

/// What the layer DOES with a finished drag — the verb, never the shape.
///
/// Which outline the drag traces is [CanvasSelectionLayer.shapeKind], a
/// separate axis: [select] and [cut] each draw every shape, and they differ
/// only in where the outline goes afterwards.
enum CanvasSelectionTool {
  /// Folds the finished outline into the selection region.
  select,

  /// Drags the selected content (R11-⑧: selection and move are separate
  /// tools — a marquee drag never moves strokes anymore). It traces no
  /// outline, so it wears no shape.
  move,

  /// Hands the finished outline to [CanvasSelectionLayer.onCutOutline] and
  /// leaves the committed region exactly as the drag found it.
  ///
  /// Riding this layer rather than a second one of its own is deliberate —
  /// the marquee/lasso geometry, the viewport mapping and the pointer
  /// arbitration here are the trickiest input code in the app, and a
  /// parallel copy would be the kind that drifts.
  cut,

  /// Hands the finished outline to [CanvasSelectionLayer.onFillOutline] to
  /// be painted, and — like [cut] — leaves the selection alone. Filling a
  /// shape you drew is not selecting it.
  fillShape,

  /// Hands the finished drag's PATH to [CanvasSelectionLayer.onDrawShape]
  /// to be stroked, and leaves the selection alone (I-69, the shape tool).
  drawShape,

  /// Hands the finished outline to [CanvasSelectionLayer.onDrawMask] — a
  /// mask's shape, its 「作成」 pressed — and leaves the selection alone. The
  /// one verb no tool holds: the canvas takes it whatever is in hand
  /// ([CanvasShapeAsked]).
  drawMask,
}

/// A shape the canvas is asked for whatever tool is in hand — a mask's, its
/// 「作成」 pressed (fx-masks-and-mattes): what to trace ([shape], null while
/// none is asked for; [changes] tells it was asked for, or is no more),
/// where the finished outline goes ([drawn],
/// [CanvasSelectionLayer.onDrawMask]), and what lets go of the asking.
typedef CanvasShapeAsked = ({
  Listenable changes,
  CanvasShapeKind? Function() shape,
  void Function(CanvasSelectionShape outline, Rect box) drawn,
  VoidCallback letGo,
});

/// Why a move session ended. ⛔Not a flag: the three are three different
/// things to tell the HOST, and the whole of F-164 was one of them being
/// told nothing.
enum _SessionEnd {
  /// The float lands and the session becomes ONE history entry.
  confirm,

  /// The user took it back — the picture returns to what it was.
  revert,

  /// The float is dropped without landing: its pixels belong to a cel the
  /// panel is no longer standing on (유저 확정 2026-09-17: a frame walk
  /// 「착지안하고 편집중 그대로 유지」), or nothing was done to them and they
  /// are the cel as it stands ([_CanvasSelectionLayerState._endLanded]).
  letGo,
}

/// One open move session, as ONE value.
///
/// ⛔Its floats' stamps are mutable because a fold changes them while the
/// session stays the same session; [token] is what the session
/// IS and cannot change without it being a different one.
class _MoveSession {
  _MoveSession({required this.token, required this.floats});

  /// The lift command owning this selection's pixels (R15-④).
  final int token;

  /// What floats — one per cel the lift took pixels up from, in the order
  /// the lift gave them. Never empty.
  final List<_Float> floats;

  /// Whether any float is anything but the pixels that were lifted — a
  /// session that holds none lands nothing
  /// ([_CanvasSelectionLayerState._endLanded]).
  ///
  /// ⛔Asked of the floats themselves. [landed] is written by the same fold
  /// and would read the same today, but it answers another question — what
  /// the range's other cels are to be put through — and one flag answering
  /// two is how a third writer breaks one of them.
  bool get holdsAChange => floats.any((float) => float.holdsAChange);

  /// What the confirm landed with, as a mapping of the canvas — for the
  /// cels the confirm reaches that this session never floated.
  ///
  /// 🚨★★★**THE OTHER CELS NEED THE WHOLE TRANSFORM, NOT ITS SHADOW.**
  /// 유저 2026-09-22, from a hands-on run: 「이동+확대하고 둘다 동시적용
  /// 해봤는데 **한쪽 값의 확대가 사라졌어. 이동은 남아있는데**」. The host
  /// could only read a DISPLACEMENT off the stamp it was handed — the
  /// scale and the rotation live in the affine and never travelled — so a
  /// pure ×2 moved the other cels by nothing at all.
  ///
  /// ↩️It was the box's AFFINE until 2026-10-06 — the whole of an 일반
  /// transform and the shadow of the other two: under 퍼스 and 메쉬 the
  /// affine is the identity while the corners or the grid carry the warp,
  /// so a warp confirmed over a range bent the cel you stood on and left
  /// the rest as they were (`a-warp-over-a-frame-range-lands-on-one-cel`).
  /// A [StampCarry] is whichever of the three the box was doing.
  ///
  /// ⚠️Recorded at the confirm because the box is cleared before the host
  /// hears about it, and the pivot has to be the box's — 유저: 「확대/축소의
  /// 기준점은 **항상 상자의 중심**」, and with a range live that is the one
  /// box on screen.
  StampCarry? landed;
}

/// One picture an open move session floats: its stamp, what draws it, and
/// where it shows ([LiftedFloat]).
///
/// 🗣️유저 2026-10-02 (I-37): 「폴더 전체를 하나로 들도록」. A folder's lift
/// floats one per row it holds and a cel's lift one, and every one of them
/// rides the one box ([FloatWarp.base]) — ⛔ONE CODE: a cel's lift is a
/// session with one float, not a second mechanism.
///
/// 🚨★★★**ITS PICTURES ARE THE SESSION'S, SO THEY END WITH IT.** The
/// surface and the resample lived on the layer while there was one float,
/// and outlived the session they were made from: a box walked onto a cel
/// with nothing to lift went on showing the cel it had left
/// (`a-box-walked-onto-an-empty-cel-floats-the-old-picture`, measured
/// 2026-10-09).
class _Float {
  _Float({
    required this.stamp,
    required this.showsOn,
    required this.landsOn,
    required this.preview,
  }) : _lifted = stamp;

  /// The stamp dab currently FLOATING — removed from the command so the
  /// base never shows it (no double image).
  BrushDab stamp;

  /// The float as it was lifted, to ask [holdsAChange] of.
  final BrushDab _lifted;

  /// Whether this float is anything but the pixels that were lifted.
  bool get holdsAChange => !identical(stamp, _lifted);

  /// Where it shows ([LiftedFloat.showsOn]).
  final SelectionFloatOverlay? showsOn;

  /// The cel it lands on ([LiftedFloat.landsOn]).
  final FloatLandsOn? landsOn;

  /// It through the open warp, resampled for the screen — see
  /// [FloatResamplePreview]. Empty outside a warp.
  final FloatResamplePreview preview;

  /// The floating copy of its pixels (built once at drag start).
  BitmapSurface? surface;

  /// Canvas-space centre [surface]'s pixels were materialized at.
  CanvasPoint? surfaceCentre;

  /// The stamp IMAGE [surface] was materialized from — the identity
  /// [_CanvasSelectionLayerState._buildFloatSurface] reuses the surface by.
  BrushStampImage? surfaceStamp;

  /// Where [stamp]'s picture holds anything, on the canvas: the ink of
  /// [surface], that picture laid where [surfaceCentre] stood, carried to
  /// where [stamp] stands now — null where [stamp] carries another picture,
  /// none is laid, or a tile of it does not know its ink yet (nothing is
  /// asked of the GPU for it): then all of the picture is resampled
  /// (`FloatWarp.ink`).
  StampRect? get ink {
    final picture = stamp.stamp;
    final laid = surface;
    final laidAt = surfaceCentre;
    if (picture == null ||
        laid == null ||
        laidAt == null ||
        !identical(picture, surfaceStamp)) {
      return null;
    }
    final read = _inkRead;
    final inked = identical(read?.of, laid)
        ? read!.ink
        : (_inkRead = (of: laid, ink: _inkKnownOf(laid))).ink;
    if (inked == null) {
      return null;
    }
    return (
      left: inked.left + stamp.center.x - laidAt.x,
      top: inked.top + stamp.center.y - laidAt.y,
      width: (inked.rightExclusive - inked.left).toDouble(),
      height: (inked.bottomExclusive - inked.top).toDouble(),
    );
  }

  /// What [ink] last read, and off which surface.
  ({BitmapSurface of, _Ink? ink})? _inkRead;
}

/// A surface's ink, on the canvas ([bitmapSurfaceContentBounds]).
typedef _Ink = ({int left, int top, int rightExclusive, int bottomExclusive});

/// [surface]'s ink where every tile of it knows its own — else null: what
/// a tile does not know yet is not asked of the GPU here.
_Ink? _inkKnownOf(BitmapSurface surface) =>
    surface.tiles.values.every((tile) => tile.inkBoundsKnown)
    ? bitmapSurfaceContentBounds(surface)
    : null;

/// The open transform box as this layer holds it: the box, and the move
/// session riding it — or none, when a walk carried the box onto a cel
/// with nothing under its outline.
///
/// 🚨★★★**A SESSION RIDES ITS BOX, AND HAS NO OTHER HOME.** Every lift
/// opens a box or rides the one a walk carried
/// (a-lift-is-a-shape-with-no-session, 2026-10-18), so 「a session with no
/// box」 was never a state anyone meant the layer to be in — and holding
/// the session here makes it one the layer cannot be in.
///
/// ↩️The session was a field of its own beside the box, and the box closed
/// a line before the session ended: the fold, a confirm over an untouched
/// box and 취소 each left a session with no box over it for that line, and
/// every reader asked both (`_movePending || _transform != null`).
///
/// ⛔So closing the box is not a way to end a session. The session ends
/// first, through the one door that tells the host
/// ([_CanvasSelectionLayerState._endSession]), and the box closes after
/// ([_CanvasSelectionLayerState._clearTransform] holds it to that).
class _OpenBox extends TransformBox {
  _OpenBox({
    required super.affine,
    required super.baseWidth,
    required super.baseHeight,
  });

  /// The lift command owning this selection's pixels (R15-④), the stamp
  /// dab currently FLOATING (removed from the command so the base never
  /// shows it — no double image), and the command's dabs as they stood
  /// before the session opened (the transform `before` for re-opened
  /// sessions).
  ///
  /// R16-① (TVP-style): the stamp stays floating through EVERY drag —
  /// nothing lands and nothing is undoable until the user CONFIRMS
  /// (button, Enter, tool switch, deselect, undo/redo hook), which adopts
  /// the whole session as ONE history entry.
  /// 🚨★★★**THE SESSION IS ONE VALUE, AND THIS IS THE ONLY FIELD THAT HOLDS
  /// IT.** There is no such thing as half a session: the token, the float,
  /// whether it moved and the shape it started from begin together and end
  /// together.
  ///
  /// ↩️They were four fields, and the END was spelled in FOUR places that
  /// did not agree — one of them cleared three of the four and told the HOST
  /// nothing at all. That is F-164 (유저 2026-09-18): the host holds the
  /// hole this cel is drawn through, so a session it is never told about
  /// leaves that cel drawn through a hole for the rest of the run — 「돌아가면
  /// 그림사라져있는데 … **새로 선을 그어도 긋고나서 커밋하면 사라짐**」.
  ///
  /// ⛔So ending one goes through [_CanvasSelectionLayerState._endSession]
  /// and nowhere else, and `a_move_session_has_one_owner_test` reads this
  /// file to keep it that way. 유저: 「절대로 낡지않을 구조로 튼튼하게」.
  _MoveSession? session;
}

/// 🚨★★★**WHAT AN INTERRUPTION DOES TO AN OPEN EDIT. THERE ARE TWO.**
///
/// 🗣️유저 2026-09-17: 「**프레임이동이나 레이어이동등은 착지시킬 이유가
/// 없는것들은 착지안하고 편집중 그대로 유지**. 근데 여기서 **다른 도구
/// 선택하는 등만 착지**시키는거고」 — and again on 09-22, because it was
/// still not true: 「변형중 프레임 이동 등 **가능한동작이면 가능하게 냅두고,
/// 불가능한 동작이면 마지막 변형대로 커밋**하라고 내가 말하지않았냐? **두개로
/// 딱 나누라고**?」 · 「**입구도 하나로 나누고 거기서 분기시키는게 깔끔**할거
/// 같긴한데 그런부분 맡길테니」.
///
/// ⛔**THE ENUM IS THE POINT, NOT THE NAMES.** An interruption cannot be
/// handled without picking one of these two, so a situation nobody has
/// thought of yet — a new panel, a new shortcut, a new host — still has to
/// say which it is, and there is no third thing for it to do by accident.
/// 유저: 「절대 다른 상황 생겨도 대처가능하게해」.
///
/// ⚠️`the_session_ends_two_ways_test` holds the other half: nothing may
/// end a session except through [_CanvasSelectionLayerState._interrupted].
enum SessionInterruption {
  /// The edit TRAVELS with the user — walking frames, layers or cuts.
  ///
  /// Nothing lands, because there is nothing to protect: a session writes
  /// to no cel until it is confirmed, and the box, its numbers and its
  /// region are what the user is still working on.
  carry,

  /// The edit CANNOT travel, so it lands exactly as the box shows it.
  ///
  /// 🚨★★★**IT LANDS, IT DOES NOT ASK.** ↩️A tool change over a pending
  /// move used to open a 확정/되돌리기 dialog (R17-①, `c5e7b8a7`, the CSP
  /// grammar) — a THIRD answer, and the one the user struck down twice on
  /// 09-22 with 「두개로 딱 나누라고」. The dialog also disagreed with the
  /// very same switch reaching this layer as a DISPOSE, which always
  /// landed silently: select→move asked, select→brush did not.
  land,
}

class _CanvasSelectionLayerState extends State<CanvasSelectionLayer>
    with SingleTickerProviderStateMixin
    implements FloatWarpHost {
  /// The live shape, mirrored from [CanvasSelectionCommands.liveShape]
  /// (R28-S: the channel OWNS it, so it survives this layer unmounting on
  /// a tool switch — see the channel's own note).
  ///
  /// ⛔**THE SHAPE AND WHETHER IT IS A SELECTION, TAKEN AS ONE** (F-401).
  /// They were two fields, and mounting again after a painting tool copied
  /// the shape from the channel and started the flag at false — the move
  /// tool's whole-picture box came back as a selection, with its ants.
  LiveShape? _shape;

  /// The live shape's outline, selection or not.
  CanvasSelectionRegion? get _region => _shape?.region;

  /// The view and the wall of the canvas the shape stands on
  /// ([CanvasSelectionLayer.stage]).
  CanvasViewport get _viewport =>
      widget.stage?.through(widget.viewport) ?? widget.viewport;
  PasteboardWall get _wall =>
      widget.stage?.wallOr(widget.pasteboard) ?? widget.pasteboard;

  /// Whether a lift can be asked for where the shape stands.
  bool get _mayLift =>
      widget.onLiftRequested != null && (widget.stage?.lifts ?? true);

  bool _isOnTheStage(CanvasSelectionRegion region) =>
      widget.stage?.holds(region) ?? true;

  /// The channel's live shape as it stands here — null for a selection left
  /// on another stage.
  LiveShape? get _channelShape {
    final selected = widget.selectionCommands?.region;
    return selected != null && !_isOnTheStage(selected)
        ? null
        : widget.selectionCommands?.liveShape;
  }

  /// The region an outline begun now folds into, or replaces: the one
  /// standing here, else the one left on another stage.
  CanvasSelectionRegion? get _regionStanding => widget.stage == null
      ? _region
      : _region ?? widget.selectionCommands?.region;

  /// A press at [position] takes the stage it is on, where it begins
  /// something of its own: nothing is open, and no selection stands that it
  /// works in, or takes away from. A press on the box at rest is that
  /// box's, wherever its handles reach.
  ///
  /// ⚠️An outline that ADDS begins one too: the tool adds unless told
  /// otherwise ([SelectionCombineMode.defaultMode]), and one drawn in the
  /// next picture would add to the last picture's canvas, past its wall —
  /// nothing at all to the hand that drew it. On the stage it is on already
  /// it folds as it always does.
  void _takeTheStage(Offset position) {
    final stage = widget.stage;
    final commands = widget.selectionCommands;
    if (stage == null ||
        _box != null ||
        (commands?.hasOpenPolygon ?? false)) {
      return;
    }
    final begins =
        _toolFolds &&
        switch (_foldModeNow()) {
          SelectionCombineMode.replace || SelectionCombineMode.add => true,
          SelectionCombineMode.subtract ||
          SelectionCombineMode.intersect => false,
        };
    if (commands?.region != null && !begins) {
      return;
    }
    final resting = _mayLift ? _restingBox() : null;
    if (resting != null &&
        switch (_onScreen(resting.box).grabAt(position)) {
          null || HandleGrab(handle: TransformHandle.rotate) => false,
          _ => true,
        }) {
      return;
    }
    setState(() {
      stage.takenAt(position);
      _shape = _channelShape;
    });
  }

  /// Assigns the region and pushes it to the app-level channel. Callers
  /// wrap in setState; the channel's setter is idempotent, so the round
  /// trip back through [applyCommittedRegion] settles immediately.
  /// Installs [region] as the live shape, here and on the channel that
  /// owns it (R28-S).
  ///
  /// 🚨★★★[implicit] is the MOVE tool's whole-picture box — a shape the
  /// tool synthesized because nothing was selected (R26 #13). It draws and
  /// lifts like any other shape and **it is not a selection**, which the
  /// channel now says for every reader at once (F-108,
  /// `CanvasSelectionCommands.region`).
  ///
  /// ⛔The flag is SET HERE and nowhere else. It used to be a second line
  /// beside each call, and it went stale exactly the way a second line
  /// does: the confirm cleared it, and the undo that came afterwards then
  /// had nothing left to tell it the restored shape had never been chosen.
  void _setRegion(CanvasSelectionRegion? region, {bool implicit = false}) {
    _shape = liveShapeOf(region, implicit: implicit);
    widget.selectionCommands?.setRegion(region, implicit: implicit);
  }

  /// The SAME shape, somewhere else.
  ///
  /// 🚨★★★**WHETHER A SHAPE IS A SELECTION IS A FACT ABOUT THE SHAPE, NOT
  /// ABOUT WHERE IT IS** (F-108). Every one of these callers is a transform
  /// landing the outline where the pixels went, and each of them called
  /// [_setRegion] with the default — so the MOVE TOOL's implicit
  /// whole-picture box was reinstalled as a REAL selection the moment the
  /// transform committed, right before the confirm that was supposed to end
  /// it. 🔬Measured: pending `region=null`, confirmed `region=4pts`.
  ///
  /// 🚨And it lands through the stage door (I-23): whatever a transform
  /// carries past the pasteboard wall is cut there, as the landing already
  /// cuts the pixels it carried. Only the LANDING — the box, its affine and
  /// the outline riding it keep their absolute values until then (the
  /// tool law: 「편집값은 절대값」).
  void _moveRegion(CanvasSelectionRegion region) => _setRegion(
    region.clippedTo(_wall.rect),
    implicit: _shapeIsImplicitWholePicture,
  );

  /// R26 #13: true while [_region] is the IMPLICIT whole-canvas target the
  /// MOVE tool synthesized because no selection existed ("선택하지 않은
  /// 상황이어도 그림 전체를 이동"). The box closing — whatever closes it —
  /// returns to NO selection ([_clearTransform]), and the implicit shape
  /// never records a selection history entry (the user never selected
  /// anything).
  bool get _shapeIsImplicitWholePicture => _shape?.implicit ?? false;

  /// The implicit whole-picture shape of the cel you stand on
  /// ([CanvasSelectionShape.wholePicture], from the host's ink bounds).
  /// Lifting it lifts the whole picture — and on a cel with no picture at
  /// all it is the canvas, a box at rest whose handles a press takes
  /// nothing by ([_canEditTransform], the quiet refusal of 피드백 ⑦).
  ///
  /// 🗣️the-first-stretch-of-a-box-waits-for-the-lift-to-answer-Q1 (유저
  /// 2026-11-26, 「지금 그대로」): that box stays — its handles shown, and
  /// grown under the hand, a drag moving nothing. ⛔Not its handles drawn
  /// flat, nor the box drawn not at all: the answer's two others.
  /// ↩️「The tool guard upstream refuses the MOVE tool when the cel has no
  /// picture」 — so said until #971 (fb6931336, 08-13) moved that refusal
  /// off the tool switch onto the edit, and this box came within reach.
  ///
  /// [ink] is the host's ink bounds as a build asked them once — else they
  /// are asked here.
  CanvasSelectionShape _wholeCanvasShape({_InkOf? ink}) =>
      CanvasSelectionShape.wholePicture(
        _wall,
        (ink ?? widget.contentBoundsProvider)?.call(),
      );

  /// Installs [shape] as the live implicit whole-picture selection.
  /// Callers wrap in setState.
  CanvasSelectionRegion _adoptImplicitWholePictureShape(
    CanvasSelectionShape shape,
  ) {
    final region = CanvasSelectionRegion.shape(shape);
    _setRegion(region, implicit: true);
    return region;
  }

  /// An implicit shape whose lift found nothing rolls back to
  /// no-selection (no stray ants around an empty canvas).
  void _clearFailedImplicitShape() {
    if (!_shapeIsImplicitWholePicture) {
      return;
    }
    _setRegion(null);
  }

  /// The open session — the one riding the open box ([_OpenBox.session]),
  /// or null.
  _MoveSession? get _session => _box?.session;

  /// The session whose landing 확정 pressed, till that press is taken
  /// ([_landBehindTheWaitWindow]): a walk carries it nowhere
  /// ([didUpdateWidget]) — its step lands it as it stood.
  _MoveSession? _pressedLanding;

  /// What floats now — nothing outside a session.
  List<_Float> get _floats => _session?.floats ?? const [];

  bool get _movePending => _session != null;

  /// 🚨★★★**THE ONLY PLACE A SESSION ENDS.** Whatever the reason — a
  /// confirm, a revert, or simply letting go because the panel walked to
  /// another cel — the HOST hears about it, because the host is what holds
  /// the hole the origin cel is being drawn through
  /// ([CanvasPanelLift.holedSurfaceFor]).
  ///
  /// ⛔This is the invariant made unrepresentable rather than remembered:
  /// the field is dropped HERE and nowhere else in this file, so
  /// there is no way to forget a session quietly. F-164 is what forgetting
  /// one cost — the cel kept drawing its hole, and everything drawn there
  /// afterwards was masked away on commit.
  ///
  /// Returns the session that ended, or null when there was none. The box
  /// it rode stays open: closing that is its caller's, once this is done
  /// ([_OpenBox]).
  _MoveSession? _endSession(_SessionEnd how) {
    final box = _box;
    final session = box?.session;
    if (box == null || session == null) {
      return null;
    }
    box.session = null;
    // Its pictures go with it ([_Float]) — a resample is the size of the
    // selection, and its picture, where one was made, a GPU allocation.
    for (final float in session.floats) {
      float.preview.discard();
    }
    final stamps = [for (final float in session.floats) float.stamp];
    _tellHost(() {
      switch (how) {
        case _SessionEnd.confirm:
          // 🪦A raw-landing door (`onLiftLanded`) answered here for a host
          // with no confirm, and no host was one: the panel always handed
          // both, so it went unreached and went (I-37, 2026-10-10).
          widget.onLiftConfirmed?.call(session.token, stamps, session.landed);
        case _SessionEnd.revert:
        case _SessionEnd.letGo:
          // The same call, and they are the same fact: a session writes
          // nothing to the cel until it lands (`314aa6e8`), so ending one
          // without landing is only ever 「close it」. ⛔Letting go used to
          // do this silently, which is the whole of F-164.
          widget.onLiftReverted?.call(session.token);
      }
    });
    return session;
  }

  /// 🚨★★★**TELLING THE HOST REBUILDS IT, AND ONE ENDING HAPPENS DURING A
  /// BUILD.** A frame walk lets go from inside `didUpdateWidget`
  /// ([_carrySessionToAnotherCel]), and a `setState` on the panel from
  /// there is the framework's own 「called during build」 error.
  ///
  /// ⚠️This is why the silent version looked like it worked: saying nothing
  /// cannot be mistimed. ⛔So the wait lives HERE, at the one door, rather
  /// than in each caller — a caller that had to remember is a caller that
  /// will forget, which is the shape F-164 already was.
  /// Tells the host what the box at rest frames now
  /// ([CanvasSelectionLayer.onBoxAtRest]) — the host keeps what it was
  /// told last, so a build that changed nothing costs it a comparison.
  void _tellTheBoxAtRest(CanvasSelectionRegion? region) {
    final tell = widget.onBoxAtRest;
    if (tell != null) {
      _tellHost(() => tell(region));
    }
  }

  void _tellHost(VoidCallback say) {
    if (_disposing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => say());
      return;
    }
    tellOutsideTheBuild(say);
  }

  /// This state is going away. ⚠️It is not 「is the session ending」 — it is
  /// 「can the host be told NOW」: dispose can run inside a build, so the
  /// history execute has to wait a frame either way.
  bool _disposing = false;

  /// REVERT (R17-①): the pixels — and the ants — return exactly to where
  /// the session found them; nothing lands in history.
  ///
  /// ↩️It put the session's start shape back as well, from when a drag's
  /// release moved the region (R17, 07-13). The move is the box's now and
  /// only the landing moves the region ([_foldOpenBox]), so a revert finds
  /// the outline where the session found it — the put-back wrote the shape
  /// over itself, and a mutant deleting it lived (2026-10-19).
  ///
  /// ⚠️An implicit whole-picture shape goes back to NO selection when the
  /// box closes, as it does under every ending ([_clearTransform]).
  void _revertMoveSession() {
    if (_endSession(_SessionEnd.revert) == null) {
      return;
    }
    _syncAnts();
  }

  /// LETTING GO: the float is dropped without landing, because its pixels
  /// belong to the cel being left behind.
  ///
  /// ⛔It is not a quieter revert — it is the same ending, and the host is
  /// told either way.
  void _letGoOfSession() => _endSession(_SessionEnd.letGo);

  /// A press that begins a NEW outline — a marquee's drag, a polygon's
  /// first point — meets no session: a box open takes every press before
  /// it ([_pressOnImplicitBox] hands the press the box), and a session
  /// lives in its box ([_session]). So it lands nothing, and nothing is
  /// left for it to land.
  ///
  /// F-615-Q1 asked what this press does with a range open (🗣️유저
  /// 2026-11-19: 「누름은 착지만」): it never meets one — measured 11-19,
  /// 3,073 selection tests with a probe here, none reached it holding a
  /// session.
  /// R16-① (never revert, always confirm) is kept where a session does
  /// end: a switch of tool lands it behind 확정's door first (F-615-Q2), and
  /// a committed region confirms it ([applyCommittedRegion]). ↩️Both
  /// presses confirmed the session here, a no-op since the box took them.
  void _noSessionUnderANewOutline() {
    assert(_session == null, 'a box open takes every press');
  }

  /// CONFIRM (R16-①): lands the floating stamp and adopts the whole
  /// session as ONE history entry. Safe to call from any event context;
  /// never called inside a build phase (the tool-switch and dispose
  /// triggers defer post-frame). Afterwards the shape needs a fresh lift
  /// (R19 pixel model: the landed raster IS the content to move next).
  void _confirmMoveSession() {
    // 🚨★★★**EVERY CONFIRM FOLDS THE BOX IN FIRST, AND REMEMBERS IT.**
    //
    // ⛔Not only the box's own Enter. A confirm also arrives from a
    // deselect, from Ctrl+D and from a region that undo/redo put back —
    // and since the move became the affine's tx/ty there is no longer
    // anything in the STAMP for those paths to land. They used to work by
    // accident, because the drag had already walked the stamp over.
    //
    // ↩️A `landedWith` argument stood here for the one caller that had
    // folded and closed the box itself; the fold is one function now and
    // leaves what it landed with on the session ([_foldOpenBox]).
    final folded = _endLanded();
    if (folded == null) {
      return;
    }
    // The box that folded is spent: its transform is in the landing now,
    // and the floats went with the session ([_endSession]). A box that
    // changed nothing is the caller's to close — and an implicit
    // whole-picture shape ends with whichever box closes ([_clearTransform]).
    if (folded) {
      if (mounted) {
        setState(_clearTransform);
      } else {
        _clearTransform();
      }
    }
    _syncAnts();
  }

  /// Ends the session as LANDED, with whatever the open box shows folded
  /// into it first ([_foldOpenBox]): one undo entry when that leaves it
  /// holding a change, and simply let go when it does not.
  ///
  /// A float that was lifted and never changed is the picture as it stood —
  /// a session writes nothing to the cel until it lands — so there is
  /// nothing to land and nothing for an undo to step back to. ↩️Every
  /// landing confirmed, changed or not: opening a box and changing tool
  /// without touching it left an undo step that stepped back to the same
  /// picture, and a confirm taken just before an undo (the history's own
  /// hook) handed that undo an entry of nothing to consume (measured
  /// 2026-10-06, an untouched box under each ending).
  ///
  /// 🚨★★★**THE FOLD AND THE END ARE ONE STEP.** The fold leaves the box
  /// open over stamps that already carry its transform — a state that would
  /// draw that transform twice, and fold it twice — so nothing may come
  /// between the two, and no caller may fold on its own. ↩️The fold closed
  /// the box itself while the session rode beside it; the session rides
  /// the box now ([_OpenBox]), so it ends first and the box closes after.
  ///
  /// Null when no session was open; otherwise whether the box folded
  /// anything into it.
  bool? _endLanded() {
    final folded = _foldOpenBox();
    final ended = _endSession(
      _session?.holdsAChange ?? false ? _SessionEnd.confirm : _SessionEnd.letGo,
    );
    return ended == null ? null : folded;
  }

  /// The drag running right now, or null — the ONE field that says which
  /// mode owns the pointer and what that mode is holding. See
  /// [SelectionDrag] for why it is one field and not three.
  SelectionDrag? _drag;

  /// The live drag when it is the marquee, for the three sites that want
  /// its outline. A projection of [_drag], never a second copy of it.
  MarqueeDrag? get _marqueeDrag {
    final drag = _drag;
    return drag is MarqueeDrag ? drag : null;
  }

  /// The move drag's screen-space delta, or zero when no move drag is live
  /// — which is also what the field this replaced held at rest.
  Offset get _moveScreenDelta => switch (_drag) {
    MoveDrag(:final screenDelta) => screenDelta,
    _ => Offset.zero,
  };

  /// The drag so far in WHOLE CANVAS PIXELS — what a move can actually
  /// land on (TP5).
  ///
  /// 🚨The confirm rounds: the stamp lands at
  /// `(center - size/2).round()` (`bitmap_surface_brush_commit`), so a
  /// fractional centre snaps at commit time and the artwork stepped by up
  /// to half a pixel the moment you confirmed — 유저: *"확정하면 그림이
  /// 미세하게 바뀌거든? 살짝 움직이거나?"*. Invisible at 100% zoom and two
  /// screen pixels at 400%, which is why it read as "미세".
  ///
  /// So the rounding happens HERE, once, and everything that shows or
  /// commits the move reads this same value: the float, the ants, the
  /// confirm button and the landing. 유저 확정 A — *"바이트단위로 동일해야
  /// 하니까"*: a whole-pixel translation is a copy, and the preview is then
  /// showing the exact bytes the commit will write, at the exact place.
  ///
  /// The cost is deliberate: zoomed in, the drag steps by canvas pixels
  /// instead of gliding. That is the truth about where pixels can go.
  ///
  /// Kept to one way on the CANVAS while Shift is held (I-136,
  /// [TransformBoxLaw.oneWay]) — after the view's turn is taken off, so a
  /// turned view still keeps it across or down the picture.
  CanvasPoint get _moveCanvasDelta {
    final travel = _viewport.viewportDeltaToCanvasDelta(
      dx: _moveScreenDelta.dx,
      dy: _moveScreenDelta.dy,
    );
    return TransformBoxLaw.wholePixels(
      _constrainHeld ? TransformBoxLaw.oneWay(travel) : travel,
    );
  }

  // Ctrl+T free-transform session (P9b): the open box and the session
  // riding it, or none — see [TransformBox] and [_OpenBox]. The per-drag
  // solving context is NOT here — it lives on [TransformDrag] and dies with
  // the gesture.
  _OpenBox? _box;

  /// The open box's affine; null when no box is up.
  SelectionAffine? get _transform => _box?.affine;


  late final AnimationController _ants = AnimationController(
    vsync: this,
    duration: _aPeriod,
  );

  /// How long the ants take to come where the next of them were.
  static const Duration _aPeriod = Duration(milliseconds: 600);

  /// The march of a line only the canvas's picture draws ([_keepTheMarch]).
  ///
  /// ⛔Not by [_ants]: a ticker asks the app for a frame at each of the
  /// display's, and those keep the picture's own waiting. 🔬Surface Pro 11,
  /// 2027-01-01, a lasso in the hand: 10 ms behind the pen with the ticker
  /// and 6.9 without, a line of 2,000 points 9.4 and 8.1 — and with it a
  /// picture in ten was not seen at all.
  Timer? _marchBeneath;
  static const Duration _aStepBeneath = Duration(milliseconds: 16);
  static final double _onAStep =
      antsDashes.period *
      (_aStepBeneath.inMicroseconds / _aPeriod.inMicroseconds);

  /// Whether a finger rests on the glass while a transform handle is
  /// dragged or a shape is drawn ([_dragTakesAModifierTouch]) — the
  /// modifier's TOUCH entrance. Counted where every modifier finger is
  /// ([CanvasTouchContacts.aFingerDownBesides]): one laid down before the
  /// press as one laid down during the drag, and let go of lifted or
  /// cancelled alike (a-cancelled-modifier-finger-stays-held, 10-21). Its
  /// leaving is not the drag ending: it changes what the next move solves.
  ///
  /// 🗣️유저 2026-09-22: 「수정자는 항상 그렇지만 **터치 입구도 존재하게**
  /// 하고싶으니 **터치발생하면 수정자 발생**하도록. **최대한 입구 단순하게
  /// 네이티브하게**해서」.
  ///
  /// ↩️**THIS REVERSES A 2026-08-13 DECISION, and that one's reasoning is
  /// kept because it is still true**: an extra finger during a transform
  /// drag was deliberately given NO meaning — 「변형 도중 터치 들어오면
  /// 변형 멈춰버리는데」 asked for it to stop cancelling the drag, and
  /// giving it a meaning was refused on the grounds that a PALM would then
  /// change the result, which is invisible, instead of the drag, which is
  /// not. 유저 asked for the meaning anyway on 09-22, with the tablet's
  /// missing Alt as the reason. ⛔So the risk is theirs and it is named,
  /// not forgotten.
  bool get _aModifierFinger => _aModifierFingerBeside(
    _drag?.pointer,
    taken: _dragTakesAModifierTouch,
  );

  /// [_aModifierFinger] for a drag of [pointer]'s that [taken] says reads a
  /// finger as the modifier.
  bool _aModifierFingerBeside(int? pointer, {required bool taken}) =>
      taken && CanvasTouchContacts.aFingerDownBesides(pointer);

  /// Whether the scale modifier is held — by its key
  /// ([ToolModifier.farCorner], F-714-Q4 a) or by finger.
  ///
  /// ⚠️Read at EVERY solve, which is the whole of 유저's 「입구 하나로 하되
  /// 두개의 동작을 지원」: held before the press and pressed during the drag
  /// are the same question asked at the same place. 🗣️F-714-Q1 (유저
  /// 2026-12-16): a key held BEFORE the press is the hold it is bound to
  /// where one is — Alt is the eyedropper's, or TVPaint's pan — so there
  /// it is the key pressed during the drag that reaches this.
  bool get _scaleModifierHeld =>
      ToolModifier.farCorner.isHeld || _aModifierFinger;

  /// Whether the drag in hand reads a finger laid down beside it as the
  /// MODIFIER, rather than as the navigate signal that cancels it: a
  /// transform handle's, a move's, and a marquee's — a shape drawn, and a
  /// box or a lasso traced by any tool.
  ///
  /// 🗣️유저 답 I-69-Q5 메모 (2026-10-08): 「태블릿은 지금 다른거 하던거처럼
  /// 수정자. 즉 터치. 기본적으로 데스크톱의 쉬프트나 컨트롤등 수정자키는
  /// 태블릿에선 터치임. 다만 태블릿 이런거 구분두지않고 그냥 터치면
  /// 수정자란뜻」.
  ///
  /// ↩️A marquee took one under the shape tool alone until 2026-11-30 —
  /// that answer's scope, not a rule: 유저 (H120, iPad) 「손가락 모디파이어
  /// 되는데 올가미툴만 안되. 터치하면 사라져」 — a selection's, a cut's or
  /// a fill's lasso was cancelled by the finger its Shift reads.
  ///
  /// ⚠️A marquee dragged BY a finger takes one only once it is a gesture of
  /// its own ([MarqueeDrag.byTouch]): until it has gone the touch commit
  /// slop the second finger is what it always was, the pair becoming a
  /// screen gesture — or every two-finger zoom begun on the canvas with
  /// this tool in hand would trace a marquee instead.
  bool get _dragTakesAModifierTouch {
    final drag = _drag;
    return drag is TransformDrag ||
        // A move's Shift keeps it to one way (I-136) — and a finger beside
        // a pen's or a mouse's move holds it, as beside any move.
        (drag is MoveDrag &&
            CanvasTouchContacts.aMoveTakesAModifierFinger(
              byTouch: drag.byTouch,
            )) ||
        (drag is MarqueeDrag &&
            _aMarqueeTakesAModifierTouch(
              byTouch: drag.byTouch,
              travel: drag.screenTravel,
            ));
  }

  /// [_dragTakesAModifierTouch] for a marquee — traced [byTouch] or not,
  /// [travel] along on screen: asked of the drag in hand, and at a press,
  /// of the drag it starts.
  bool _aMarqueeTakesAModifierTouch({
    required bool byTouch,
    required double travel,
  }) =>
      !byTouch ||
      travel >= InteractiveBrushEditCanvasView.kTouchStrokeCommitSlop;

  /// How the shape being drawn goes NOW ([ShapeDrawnAs]) — the shape tool's
  /// alone; every other verb's drag is as dragged, but for the corners of
  /// its regular polygon, which are every verb's ([polygonCorners]). Its
  /// ratio is kept by the
  /// tool's switch turned the other way round while the modifier is held —
  /// the constraint's key, or the finger ([_aModifierFinger]). It is drawn
  /// from the centre by the switch turned the other way round while
  /// [ToolModifier.fromCentre]'s key is held (🗣️I-190-Q2: 「설정 스위치 +
  /// Alt(누르는 동안 반대로)」 — the ratio lock's law); by the key alone: a
  /// finger beside the drag is the ratio lock's modifier
  /// ([_constrainHeld]), and the switch is the tablet's way in.
  ///
  /// ⚠️Read at every move, like [_scaleModifierHeld]. 🗣️F-714-Q1 (유저
  /// 2026-12-16): an Alt held BEFORE the press is the hold it is bound
  /// to — the eyedropper, or TVPaint's pan — so it is Alt pressed during
  /// the drag that reaches this. ↩️I-190-Q2's cost 「도형 도구 위에서는
  /// Alt 가 스포이트가 아니게 됩니다」 was paid till then.
  ShapeDrawnAs get _shapeDrawnAsNow {
    final corners = widget.polygonCorners();
    if (widget.tool != CanvasSelectionTool.drawShape) {
      return ShapeDrawnAs(corners: corners);
    }
    final options = widget.shapeOptions();
    return ShapeDrawnAs(
      keepsRatio: options.ratioLock != _constrainHeld,
      lineStep: options.snapAngle,
      fromCenter: options.fromCenter != ToolModifier.fromCentre.isHeld,
      roundness: options.roundness,
      corners: corners,
    );
  }

  /// Whether the drag's constraint is held now — its key
  /// ([ToolModifier.constrain], F-714-Q4 a), or the finger the drag reads
  /// as one ([_dragTakesAModifierTouch]).
  bool get _constrainHeld => ToolModifier.constrain.isHeld || _aModifierFinger;

  /// A selection the USER made.
  ///
  /// 🚨★★★**THE IMPLICIT WHOLE-PICTURE SHAPE IS NOT ONE** (R26 #13), and
  /// this field is where that stopped being true inside the layer.
  /// `d0d6089f` split the CHANNEL — `region` is what the user chose,
  /// `liveShape` is geometry — but `_region` here went on answering both,
  /// so the ants animated and drew around a box opened with no selection
  /// at all.
  ///
  /// 🗣️유저 2026-09-12 (F-108): 「선택툴 안하고 그냥 변형사용시 … 선택툴의
  /// 개미행렬이 남아있음 … 그러지않도록」, and again from a hands-on run on
  /// 2026-09-22: 「아직도 선택없이 변형시작하면 사각형에 뒤에 잘보면
  /// 개미행렬 있는데 … **구조적으로 생길수밖에 없는게 문제라면 구조를
  /// 바꾸라고**」.
  ///
  /// ⛔Not a second name beside the old one: the doc on the channel's
  /// `hasSelection` already said 「whether a live selection exists」, so
  /// this is the meaning it always claimed. A caller that wants 「is there
  /// a region at all」 asks `_region` and says so.
  bool get _hasSelection => _region != null && !_shapeIsImplicitWholePicture;

  /// Where the pointer is, in this layer's own coordinates — the far end of
  /// the polygon's rubber band (TS6).
  ///
  /// A notifier rather than state: the ants painter listens to it directly,
  /// so the band follows the pointer without rebuilding this layer. ⚠️Touch
  /// has no hover, so on a finger the band follows only while the contact is
  /// down (which is the whole aiming window there — a vertex is aimed on
  /// press and placed on release). A pen with hover follows continuously.
  final ValueNotifier<Offset?> _cursor = ValueNotifier<Offset?>(null);

  /// The clock of what is drawn over the canvas, and the line in the hand
  /// its picture has in it where that is seen beneath the window
  /// ([PictureUpView.line]) — null where this layer stands over none.
  PictureUpView? _clock;

  /// Whether the canvas's picture draws the line in the hand, and this layer
  /// does not.
  bool get _lineIsInThePicture => _clock?.holdsTheLine ?? false;

  /// The outline let go of last, and the selection it made: it stands till
  /// that one's ants are up ([AntsOnceTold]), whose runs the GPU has still
  /// to tell.
  ///
  /// ↩️It went with the hand, and a frame or more showed neither.
  ({List<OutlineInHand> outlines, CanvasSelectionRegion made})? _letGoOf;

  /// Mirrors the channel's open-trace length so a vertex added or taken
  /// back repaints this layer. The trace itself is never copied down here
  /// — the channel stays its only owner.
  int _polygonTracePoints = 0;

  /// The channel's shape waiting for its angle (I-190-Q5), mirrored so a
  /// turn, a landing or a drop made from the app repaints this layer — the
  /// channel stays its only owner.
  TurningShape? _turningSeen;

  @override
  void initState() {
    super.initState();
    // R28-S: adopt whatever the app already has selected — the region
    // outlives this layer (tool switches unmount it), so mounting must
    // pick it back up instead of starting empty.
    _shape = _channelShape;
    _bindCommands();
    widget.selectionCommands?.addListener(_adoptChannelRegion);
    widget.antsTold.addListener(_antsAreUp);
    _ants.addListener(_theAntsMarch);
    _cursor.addListener(_theBandFollows);
    // 🗣️F-671 (유저 2026-12-09, through 관제): 「선택 → 다른 브러시 → 선택
    // 도구로 돌아오면 개미행렬이 멈춘다」 — the region came back with the
    // layer and the ants stood still: nothing started them until the next
    // write reached [_syncAnts]. Adopting the region is that write.
    _syncAnts();
  }

  /// The channel is the region's OWNER (R28-S), so a write that did not
  /// come from this layer — a host installing a region, a history command
  /// executing while another tool was armed — must land here too. Writes
  /// that DID come from this layer echo back equal and stop at the guard.
  void _adoptChannelRegion() {
    if (!mounted) {
      return;
    }
    // An open polygon trace lives on the channel too, and undo/redo drive
    // it from the app rather than from here — so a vertex coming or going
    // has to repaint this layer even when the region did not move.
    final tracePoints = widget.selectionCommands?.polygonPoints.length ?? 0;
    if (tracePoints != _polygonTracePoints) {
      setState(() => _polygonTracePoints = tracePoints);
      _syncAnts();
    }
    final turning = widget.selectionCommands?.turningShape;
    if (!identical(turning, _turningSeen)) {
      setState(() => _turningSeen = turning);
      _syncAnts();
    }
    final channelShape = _channelShape;
    if (channelShape == _shape) {
      return;
    }
    setState(() {
      _shape = channelShape;
      // 🚨★★★THIS DROPS A PENDING MOVE WITHOUT LANDING IT, and what makes
      // that safe is not visible from here. [_letGoOfSession] lets the
      // float go, so a pending session reaching this line loses the user's
      // unconfirmed edit. ↩️It lost their PIXELS while the lift's erase was
      // committed up front; a session writes nothing until it lands now
      // (`314aa6e8`), and the helpers this named are gone.
      //
      // What keeps it unreachable — each line one edit away from stopping
      // being true (re-checked 2026-10-01 for I-23: the 09-08 count of
      // 「exactly TWO callers」 no longer held):
      //  - `CanvasSelectionCommands.setRegion` has four callers. This
      //    layer's `_setRegion` echoes back equal and stops at the guard
      //    above. The channel's `applyRegion` hands the region on to
      //    [applyCommittedRegion], which confirms first — the path the
      //    selection history and the inverse take. The channel's
      //    `deselect` writes only while no layer is bound.
      //  - The one writer from outside is the lift command's
      //    `restoreRegion` (`canvas_panel_lift.dart`), and every undo/redo
      //    confirms first — `home_page.dart` wires
      //    `historyManager.onBeforeUndoRedo` to `confirmPendingMove`.
      //
      // ⛔So a NEW caller of `setRegion` opens this hole. If you are that
      // caller, go through `applyRegion`, or confirm the session first
      // (`_confirmMoveSession()`, the way the committed-region path below
      // does), rather than widening this comment.
      _letGoOfSession();
      if (channelShape == null) {
        _clearTransform();
      }
    });
    _syncAnts();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final before = _clock;
    _clock = PictureUpViewScope.maybeOf(context);
    if (!identical(before, _clock)) {
      before?.line.isNow(const []);
    }
  }

  @override
  void deactivate() {
    _marchBeneath?.cancel();
    _marchBeneath = null;
    _clock?.line.isNow(const []);
    super.deactivate();
  }

  @override
  void didUpdateWidget(covariant CanvasSelectionLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    rebindListener(oldWidget.antsTold, widget.antsTold, _antsAreUp);
    if (!identical(oldWidget.selectionCommands, widget.selectionCommands)) {
      oldWidget.selectionCommands?.unbind(this);
      oldWidget.selectionCommands?.removeListener(_adoptChannelRegion);
      _shape = _channelShape;
      _bindCommands();
      widget.selectionCommands?.addListener(_adoptChannelRegion);
    }
    // 🚨F-615: 「the box as it stands when 확정 is pressed is what the range
    // lands with」 — a walk while its press is under way carries nothing.
    // ↩️It carried the box onto the cel walked to, and the step landed
    // that one alone: the range's other cels, worked out ahead, were
    // dropped (보드/인프라 2026-12-12, a press on the ruler 1.7 s into a
    // confirm — card a-four-row-transform-takes-four-undos ②).
    if (oldWidget.frameToken != widget.frameToken &&
        !(_pressedLanding != null && identical(_pressedLanding, _session))) {
      // Build-phase safety (R15-⑤): this runs inside didUpdateWidget —
      // the drag-end notify reaches ancestor setState and must defer.
      //
      // 🚨F-86 (유저 2026-09-12: 「선택툴 선택한채로 프레임이나 인덱스
      // 이동하면 사라지는데 뭘 하든 안사라지도록. 다른 컷 가도」): another
      // frame, row or cut KEEPS the region, and the next move lifts it
      // afresh from the cel it then stands on.
      //
      // 🚨★★★**AND IT DOES NOT LAND** (2026-09-17). 유저 asked for exactly
      // this split: 「프레임이동이나 레이어이동등은 **착지시킬 이유가
      // 없는것들은 착지안하고 편집중 그대로 유지**. 근데 여기서 **다른 도구
      // 선택하는 등만 착지**시키는거고」. Walking the sheet is not leaving
      // the session — the box stays open, the numbers it holds stay set,
      // and the next drag lifts them out of whatever cel is under it.
      //
      // ↩️This called the reset of the day, which LANDED a pending float.
      // ⚠️The paragraph that stood here said the landing was unreachable
      // 「because R15-⑤ refuses the seek while a selection interaction is
      // held」 — measured 2026-09-17, with a box open next-frame left the
      // playhead at 0 of 24. That refusal is gone now (a pending session
      // leaves nothing behind to protect, `314aa6e8`), so this path DOES
      // arrive holding a float, and landing it would write the user's edit
      // into the frame they were walking away from.
      //
      // ⛔Dropping the float costs nothing to undo, and that is the whole
      // reason this is allowed to be a drop: the session never wrote to
      // the cel. Before `314aa6e8` the erase was already committed and
      // letting go here would have left a hole with the pixels gone.
      _interrupted(SessionInterruption.carry);
    }
    // Picking another mode (or another grid size) over an OPEN box widens
    // or narrows it in place — the whole point of holding the warp as
    // offsets is that this costs no resample and loses no pixel.
    if (_transform != null &&
        (oldWidget.transformOptions.mode != widget.transformOptions.mode ||
            oldWidget.transformOptions.meshColumns !=
                widget.transformOptions.meshColumns ||
            oldWidget.transformOptions.meshRows !=
                widget.transformOptions.meshRows)) {
      setState(_syncOffsetsToMode);
      _scheduleResamples();
      _syncAnts();
    }
    // 🧪The MODE picks which transform 적용 would replay, so it is news to
    // everything that shows whether 적용 can act. They hear the mode
    // themselves — and may ask before this layer has it, which is the
    // frame a button answered from the old mode and was never asked again
    // (confirm-button's ↵, measured).
    if (oldWidget.transformOptions.mode != widget.transformOptions.mode) {
      widget.selectionCommands?.notifySessionChanged();
    }
    // The preview is clipped to what is on screen, so MOVING the screen
    // changes what it has to compute. Nothing else would notice: the
    // resample is scheduled by pointer moves and mode switches, and a pan
    // is neither — the box would keep painting the window it was given
    // and the picture would simply be absent outside it.
    if (_transform != null && oldWidget.viewport != widget.viewport) {
      _scheduleResamples();
    }
    if (oldWidget._resampleMode != widget._resampleMode) {
      // P3a: flipping the switch with a box already open re-resamples on
      // the spot. Waiting for the next drag would show the old kernel's
      // picture and land the new one's.
      _scheduleResamples();
    }
    // A stage may have come up, or gone, that the selection stands on.
    if (widget.stage != null && _box == null && _drag == null) {
      _shape = _channelShape;
    }
    // Note what is NOT here: cancelling an open polygon trace on a tool
    // change. This layer does not mount for the painting tools, so on the
    // switch that matters most it is being DISPOSED rather than updated
    // and would never see it. The panel above watches the tool instead.
    // A TOOL CHANGE CANNOT CARRY THE EDIT, so it lands it — the second of
    // the two answers, through the one door. A tool only HELD changes none
    // here: the panel builds this layer for the tool put down
    // (`_BrushCanvasPanelState._putDown`).
    //
    // ⚠️Deferred post-frame because history commands must never run inside
    // the build phase, not because anything here is optional.
    //
    // ↩️R17-① asked instead (a 확정/되돌리기 dialog), and R27 #18 committed
    // an open BOX beside it — so one switch had two answers depending on
    // whether a box was open, and the very same switch to a painting tool
    // reached [dispose] and silently landed both. 유저 struck the dialog
    // down on 09-22: 「두개로 딱 나누라고」.
    if (oldWidget.tool != widget.tool) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        _interrupted(SessionInterruption.land);
      });
    }
    // A shape drag the tool switched away from draws nothing any more.
    if (oldWidget.tool == CanvasSelectionTool.drawShape &&
        widget.tool != CanvasSelectionTool.drawShape) {
      _takeBackTheDraggedShape();
    }
  }

  @override
  void dispose() {
    widget.antsTold.removeListener(_antsAreUp);
    widget.selectionCommands?.removeListener(_adoptChannelRegion);
    widget.selectionCommands?.unbind(this);
    _hearLandings(const {});
    if (_drag != null) {
      _notifyDragActive(false);
    }
    if (widget.tool == CanvasSelectionTool.drawShape) {
      _takeBackTheDraggedShape();
    }
    // 🚨★★★**UNMOUNTING IS AN INTERRUPTION THAT CANNOT CARRY**, so it
    // takes the same door as every other one. A switch to a painting tool
    // arrives here rather than at [didUpdateWidget] — this layer does not
    // mount for those tools — and the two used to answer it differently.
    //
    // ⚠️`_disposing` is what makes the landing wait: dispose can run inside
    // a build, and the history execute must not. The interaction hold
    // still releases NOW, above, so a leak can never lock seeks.
    //
    // ↩️This spelled its own fold — `_preview.warped() ?? <the stamp>`,
    // with no identity guard and no region move — beside a function whose
    // doc already said 「every path that ends a session while a box is open
    // needs this」. Two implementations of one algorithm is a copy however
    // differently it reads, and these two had already drifted apart.
    _disposing = true;
    // ⚠️The landing above ends the session, and a session's resamples end
    // with it ([_endSession]) — their pictures and an ask still waiting on
    // the frame alike.
    _interrupted(SessionInterruption.land);
    // No box rests over a layer that is gone.
    _tellTheBoxAtRest(null);
    _cursor.dispose();
    _ants.dispose();
    super.dispose();
  }

  void _bindCommands() {
    widget.selectionCommands?.bind(
      this,
      hasSelection: () => _hasSelection,
      deselect: _deselect,
      closePolygon: _closeOpenPolygon,
      drawTurned: (copies) => widget.onDrawShape?.call(copies),
      dropTurned: _takeBackTheTurnedShape,
      transformActive: () => _transform != null,
      beginTransform: _beginTransform,
      cancelTransform: _cancelTransform,
      applyRegion: applyCommittedRegion,
      movePending: () => _movePending,
      floatsCaughtUp: () => _floats.every(
        (float) =>
            float.preview.caughtUp && (float.landsOn?.landingCaughtUp ?? true),
      ),
      // The THIRD caller with the button's old wiring, and the worst of
      // them: `home_page.dart` binds this to `HistoryManager
      // .onBeforeUndoRedo`, which every undo and redo runs
      // unconditionally. Bare, it landed the unwarped lift as a fresh
      // entry that the same Ctrl+Z then popped — so one keypress consumed
      // itself, the warped landing was never written, and the box was left
      // OPEN with no float and `_transform` still set, which wedges the
      // next Ctrl+T against its own guard. Measured: transformActive true,
      // movePending false, a ghost float painter still mounted, and Escape
      // the only way out.
      confirmPendingMove: _confirmSession,
      landPendingMoveThen: (then) => _landBehindTheWaitWindow(then: then),
      transformValues: _transformValuesNow,
      editTransformValues: _editTransformValues,
      editWarpPoint: _editWarpPoint,
      undoTransformStep: _undoTransformStep,
      canUndoTransformStep: () => _box?.steps.isNotEmpty ?? false,
      beginTransformStep: _pushTransformStep,
      canEditTransform: _canEditTransform,
      flipTransform: _flipTransform,
      resetTransform: _resetTransform,
      canResetTransform: () => _box?.resetChanges ?? false,
      applyTransform: _applyTransform,
      canApplyTransform: () => _applyAction() != null,
    );
  }

  /// 좌우반전 / 상하반전: a sign flip on one scale axis.
  ///
  /// It is a scale and not a separate verb, which is why it needs no
  /// special case in any mode: the offsets ride the same affine, so a
  /// mirrored perspective box mirrors its warp with the picture.
  /// Opens a transform box when there is not one, applies [edit] to it,
  /// and leaves the way every box edit leaves.
  ///
  /// ⛔THE ENTRY AND THE EXIT ARE THE LAW. Refuse when the row cannot be
  /// transformed; open a box when none is up; and on the way out resample
  /// the float AND re-run the ants. An edit that skipped the resample
  /// would leave the ants drawn around the OLD shape while the picture
  /// shows the new one.
  void _editBox(void Function(TransformBox box) edit) {
    if (!_canEditTransform()) {
      return;
    }
    if (_box == null) {
      _beginTransform();
    }
    final box = _box;
    if (box == null) {
      return;
    }
    setState(() => edit(box));
    _scheduleResamples();
    _syncAnts();
  }

  /// [_editBox] for the box's affine — the numbers every mode has.
  void _editTransform(SelectionAffine Function(SelectionAffine affine) edit) =>
      _editBox((box) => box.affine = edit(box.affine));

  /// One of the warp's points put where the tool settings say
  /// ([CanvasSelectionCommands.editWarpPoint]) — a box edit like a typed X,
  /// through the same door, and the point is in hand after it
  /// ([BoxWarp.moveRead]).
  void _editWarpPoint(
    int index,
    CanvasPoint Function(CanvasPoint now) change,
  ) => _editBox((box) => box.warp.moveRead(index, change));

  void _flipTransform({required bool horizontal}) => _editTransform(
    (affine) => horizontal
        ? affine.copyWith(sx: -affine.sx)
        : affine.copyWith(sy: -affine.sy),
  );

  /// 리셋 ([TransformBox.reset]).
  void _resetTransform() {
    final box = _box;
    if (box == null) {
      return;
    }
    setState(box.reset);
    _scheduleResamples();
    _syncAnts();
  }

  /// 적용 — the transform tool's half of 확정, and every door to it: the
  /// tool settings button, the box's ✓ and Enter (`ConfirmVerb`).
  ///
  /// 🗣️유저 2026-09-24 (confirm-button-Q2): 「변형도구=변형중이지 않으면
  /// 마지막 변형 재실행, 변형중이면 확정」. 변형 중 is [_sessionHasChanges]
  /// — the user's own word for it (08-27: 「변형중일땐. 그니까 변경사항이
  /// 있으면」). ↩️It asked [_boxIsTransformed] alone, so a session that held
  /// its change outside an open box replayed a transform over it.
  ///
  /// Otherwise it REPLAYS the last committed transform's values into the
  /// box and stops there, so the recalled values can be seen and adjusted;
  /// a second press is what applies them (유저 확정 08-13: "재현만.
  /// 두번째눌러야 적용").
  void _applyTransform() => _applyAction()?.call();

  /// What 적용 would do now, or null when it has nothing to do — the ONE
  /// answer both the press and the buttons' enablement read.
  VoidCallback? _applyAction() => _applyActionWhere(_canEditTransform());

  /// [_applyAction] where [canEdit] is what [_canEditTransform] answered —
  /// asked once by a build that reads it more than once ([_confirmPill]).
  VoidCallback? _applyActionWhere(bool canEdit) {
    if (!canEdit) {
      return null;
    }
    if (_sessionHasChanges) {
      return _landBehindTheWaitWindow;
    }
    // 🚨THE ARMED MODE'S OWN MEMORY (유저 2026-08-29: 「툴마다 기억하는게
    // 다름」). One shared slot could only answer for whichever mode
    // committed last, so arming 일반 and pressing Enter replayed a 퍼스
    // warp — or did nothing at all, when that warp's affine was identity.
    final recall = widget.selectionCommands?.recallFor(_mode);
    if (recall == null || recall.isIdentity) {
      return null;
    }
    return () => _replayTransform(recall);
  }

  /// 확정 pressed — Enter, the rail's ↵, the tool settings' 적용, the box's ✓
  /// — lands the session behind the app's wait window, under 확정's name:
  /// every cel of a range or a folder is drawn again (🗣️F-551, 유저
  /// 2026-11-04). A cel's own lands at once (🗣️F-566: 「변형도 셀 하나만
  /// 할때는 진행창안띄움」).
  ///
  /// 🗣️F-615: what the confirm works out cel by cel goes ahead of it,
  /// behind the window, told as a share of the range
  /// ([CanvasSelectionLayer.confirmAhead]) — the box as it stands when 확정
  /// is pressed is what the range lands with.
  ///
  /// 🚨★★★**EVERY OTHER PATH THAT LANDS THE SESSION TAKES THIS SAME DOOR**
  /// (F-615, 관제 2026-11-19: 「같은 착지를 문 하나가 창으로 받고 다른 넷은
  /// 안 받으면 같은 일에 두 길이다」) — a deselect, an inverse, an undo or a
  /// redo, a switch between selecting tools — and does what it was for
  /// ([then]) once the window is down.
  ///
  /// ⛔[then] runs AFTER the window, never inside it: an entry it writes
  /// there is stamped with 확정's window (`StepWindows`), and its undo would
  /// stand behind one over a single cel (F-566).
  ///
  /// A session that holds no change lands on nothing ([_sessionHasChanges],
  /// the question 확정 itself asks), so it works nothing out ahead and the
  /// door takes it at once.
  void _landBehindTheWaitWindow({VoidCallback? then}) {
    final landing = switch (_session) {
      final session? when _sessionHasChanges => session,
      _ => null,
    };
    _pressedLanding = landing;
    unawaited(
      takeBehindTheWaitWindow(
        context,
        (
          ahead: switch (landing) {
            final session? => widget.confirmAhead?.call(
              session.token,
              floatWarp.carry,
              _landingStamps(session),
            ),
            null => null,
          },
          step: _confirmSession,
        ),
        window: AppWaitWindow.working(
          editorActionLabel(EditorActionIds.confirm),
        ),
        blocks: landing == null
            ? const []
            : widget.confirmLandsOn?.call() ?? const [],
      ).whenComplete(() {
        if (identical(_pressedLanding, landing)) {
          _pressedLanding = null;
        }
      }).then((_) => then?.call()),
    );
  }

  /// Lands the session: the open box folded into the move it rides, the
  /// move landed, and the box closed.
  ///
  /// ⛔**BOTH HALVES.** A box that changed nothing folds nothing and stays
  /// open, so the landing alone made one confirm into two (↩️Enter's single
  /// branch did exactly that). With both, a warped box lands warped and an
  /// untouched box closes with its session in the one press.
  ///
  /// ↩️The box's ✓, wired straight to `_confirmMoveSession`, landed the
  /// UNWARPED lift: the artwork committed at its pre-transform position and
  /// size, the warped preview kept painting on top until something closed
  /// the box, and the wrong landing went into history.
  void _confirmSession() {
    if (!mounted) {
      return;
    }
    // In the same step as the landing, whichever door it came through
    // ([_landOpenSession] says why).
    _takeBackFloats();
    _confirmMoveSession();
    if (_transform != null) {
      // Untouched, a degenerate quad, or a box a walk carried onto a cel
      // with nothing under it: nothing to fold, and it closes all the same.
      setState(_clearTransform);
    }
    _syncAnts();
  }

  void _replayTransform(TransformRecall recall) {
    // The replay is an EDIT of the box like any other, so it enters and
    // leaves through _editTransform (open a box when none is up; resample
    // and re-run the ants on the way out). The closure runs inside its
    // setState, so the offsets land in the same frame as the affine.
    _editTransform((affine) {
      // Only the part the armed mode can hold. A recall carrying a mesh
      // recorded on another grid has nowhere to put its interior points,
      // so it lands as the affine alone rather than as a guess.
      final warp = _box!.warp;
      if (warp.corners != null && recall.hasPerspective) {
        warp.corners = List.of(recall.cornerOffsets);
      }
      if (warp.mesh != null &&
          recall.hasMeshFor(columns: warp.meshColumns, rows: warp.meshRows)) {
        warp.mesh = List.of(recall.meshOffsets);
      }
      return affine.withValues(recall.values);
    });
  }

  /// Whether the open box would change any pixel.
  bool get _boxIsTransformed => _box?.isTransformed ?? false;

  /// Whether the session is holding changes that have not landed — the ONE
  /// question the ants, the transform box and the confirm button all draw
  /// (see `AppColors.selectionSession`) — read off the box, which is where
  /// every change a session holds lives, and which the box's own steps put
  /// back.
  ///
  /// ↩️A second term stood beside it: a session's `moved`, set by a drag
  /// that carried the box and by nothing else. Once the move became the
  /// affine's tx/ty it said nothing the box did not — until the box's steps
  /// took the drag back, when it went on saying 「moved」: the ants stayed
  /// red, and 확정 or a deselect stood a landing of nothing behind the wait
  /// window over a range (undoing-every-box-step-leaves-the-session-moved,
  /// measured 2026-11-19). ↩️Before that it was also set where a box was
  /// closed onto the session, and the session ends before any box closes
  /// now ([_endLanded]). While a box is OPEN the flag was false however far
  /// the user had dragged a handle — 유저 2026-08-27: 「**변형중일땐**.
  /// 그니까 변경사항이 있으면 … 빨간색」 — and [_boxIsTransformed] answered
  /// for exactly that window. ⛔A dirty flag held beside the box is a second
  /// place to forget to clear, and this one was forgotten.
  bool get _sessionHasChanges => _boxIsTransformed;

  /// Records what a commit just applied, for the next 재현.
  void _recordTransformRecall(TransformBox box) {
    final channel = widget.selectionCommands;
    if (channel == null) {
      return;
    }
    final affine = box.affine;
    final warp = box.warp;
    // ⛔Filed under the mode that MADE it, not into one shared slot. A 퍼스
    // commit must not become what 일반 replays: the two modes hold different
    // things (a quad versus an affine), and 유저 asked for them separately.
    channel.transformRecalls[_mode] = TransformRecall(
      // The values, not a result: a recall is replayed onto ANOTHER piece
      // of artwork, and 유저 확정 08-13 is "어떤 크기의 소재든 같은 값을
      // 변형주도록" — the same 120%, not the same number of pixels. ⛔Whole
      // ([TransformValues]): the box's own, with no pivot in it.
      values: affine.values,
      cornerOffsets: warp.corners == null ? const [] : List.of(warp.corners!),
      meshOffsets: warp.mesh == null ? const [] : List.of(warp.mesh!),
      meshColumns: warp.meshColumns,
      meshRows: warp.meshRows,
    );
  }

  /// Whether an edit would land on anything.
  ///
  /// 유저 확정 08-13 (피드백 ⑦): choosing the transform tool is always
  /// allowed — the refusal moved off the tool switch and onto the edit, so
  /// this is asked at the moment of the press, the numeric write or the
  /// apply, and it is asked of the cel that is active RIGHT NOW rather
  /// than the one that was active when the tool was picked (피드백 ⑥).
  ///
  /// It reads the INK bounds, not "does a cel exist". The existing
  /// tool-switch gate asked `celHasRenderableContent`, which is three map
  /// lookups and answers a different question: a cel that exists but is
  /// blank passed it, and the lift then came back empty and rolled the
  /// session back with nothing on screen to explain why.
  ///
  /// It is asked every build, which is what "갱신되도록. 렉없이" requires:
  /// the provider memoizes each cel's ink on its surface instance, and the
  /// cels it reads them from — every row a range names, since F-329 — are
  /// walked a row at a time (`PixelVerbs.transformCelsUnderfoot`).
  /// ↩️「costs a comparison」 was true of the one cel you stood on.
  ///
  /// [ink] as at [_wholeCanvasShape].
  bool _canEditTransform({_InkOf? ink}) {
    if (!_mayLift) {
      return false;
    }
    // A box already open is its own answer: the pixels are in hand, or the
    // box carries the edit to wherever they are ([_OpenBox] — no session
    // stands without one).
    if (_transform != null) {
      return true;
    }
    final content = (ink ?? widget.contentBoundsProvider)?.call();
    return content != null &&
        content.rightExclusive > content.left &&
        content.bottomExclusive > content.top;
  }

  /// Numeric transform input (R17-U tool settings): opens the session if
  /// none is up (Ctrl+T semantics — lift + box), then hands [change] the
  /// box's values and keeps what it answers. Enter/Escape keep their
  /// commit/revert meanings.
  void _editTransformValues(
    TransformValues Function(TransformValues now) change,
  ) => _editTransform((affine) => affine.withValues(change(affine.values)));

  /// 🚨★★★**THE ONE DOOR AN INTERRUPTION GOES THROUGH.**
  ///
  /// Every site that learns the world changed under an open edit calls
  /// this and names its bucket; the branch is here and nowhere else. See
  /// [SessionInterruption] for the two and why there are only two.
  ///
  /// ⛔It is safe to call with nothing open — both answers are no-ops on an
  /// empty session — so a caller never has to ask first, and a caller that
  /// forgot to ask can never be the bug.
  void _interrupted(SessionInterruption by) {
    switch (by) {
      case SessionInterruption.carry:
        _carrySessionToAnotherCel();
      case SessionInterruption.land:
        _landOpenSession();
    }
  }

  /// [SessionInterruption.land]: whatever the box shows becomes the cel.
  ///
  /// ⛔**THE FLOAT THIS LAYER PUBLISHED IS TAKEN BACK WITH THE LANDING**,
  /// for every landing and not just the dispose one. [_publishFloats] runs
  /// from BUILD, so an ending that does not rebuild — a dispose, or a land
  /// that closes the session in the same frame — leaves the composite
  /// holding a picture nobody owns, drawn over the one that just landed
  /// (유저 2026-09-22: 「캔버스 사라지고 이상해지는데」).
  ///
  /// 🗣️F-615: a landing that stands behind the wait window keeps its float
  /// up while the range is worked out — it is the picture the range is
  /// about to become — and takes it back in the step ([_confirmSession]).
  void _landOpenSession() {
    // R27 #18: the box is folded in FIRST, so whatever it showed is what
    // lands rather than the stamp's pre-transform place — through the fold
    // 확정 itself takes ([_endLanded]).
    //
    // ↩️It folded the AFFINE alone and then went on to commit. A quad or a
    // mesh with every number at rest was not folded, so a switch to a
    // painting tool landed it unwarped (유저 2026-10-04, F-280: 「자유변형은
    // 취소되고 바뀜」); and under a switch that keeps this layer the commit
    // found the box still open over the folded stamp and ran the picture
    // through its transform a second time (measured 2026-10-06).
    // ↩️It folded here itself, ahead of the landing, while the fold closed
    // the box; the fold is the landing's own first step now.
    if (_disposing) {
      _takeBackFloats();
      // ⚠️SAME LANDING, NO UI TO UPDATE. The widget is going, so the part
      // of a commit that paints — re-running the ants — has nothing to
      // paint on, and `setState` on a defunct element is an assertion, not
      // a no-op. The fold makes the session hold what the box showed,
      // which is the whole of the landing.
      //
      // 🚨**AND THE BOX CLOSES ALL THE SAME** (F-401): the channel outlives
      // this layer, and a whole-picture shape the box framed must not be
      // left on it for the next mount to take as a selection.
      _endLanded();
      _clearTransform();
      // The numbers the box held go with it: the channel outlives this
      // layer too, and the next mount's settings would read a box that is
      // not there — its move, and every point its warp had pulled.
      _publishTransformValues();
      return;
    }
    _landBehindTheWaitWindow();
  }

  /// Remembers where the box stands, just before an operation moves it
  /// ([TransformBox.pushStep]). With no box open there is nothing to step
  /// back to and nothing is pushed.
  void _pushTransformStep() => _box?.pushStep();

  /// Takes one operation back. False when there is nothing left to take —
  /// and then undo means what it always means, exactly as it does once a
  /// polygon trace runs out ([CanvasSelectionCommands.undoPolygonPoint]).
  bool _undoTransformStep() {
    final box = _box;
    if (box == null || box.steps.isEmpty) {
      return false;
    }
    setState(box.popStep);
    _publishTransformValues();
    _scheduleResamples();
    _syncAnts();
    return true;
  }

  /// Walking to another cel with a session open: the box, the region and
  /// the numbers it holds all stay; only the FLOAT is let go, because its
  /// pixels belong to the cel being left behind.
  ///
  /// 🚨★★★유저 2026-09-17, splitting the verbs by hand: 「프레임이동이나
  /// 레이어이동등은 **착지시킬 이유가 없는것들은 착지안하고 편집중 그대로
  /// 유지**. 근데 여기서 **다른 도구 선택하는 등만 착지**시키는거고」. So a
  /// seek is not an ending — [_landOpenSession] is what endings go
  /// through, and this is deliberately not it.
  ///
  /// ⛔**THE TRANSFORM IS KEPT ON PURPOSE.** It is the 「편집값」 the user
  /// asked to survive the walk: scale the box on frame 1, step to frame 5,
  /// and the same scale is waiting there — applied to frame 5's own pixels,
  /// which letting the float go is what arranges: a shape no session floats
  /// is lifted afresh ([_ensureLifted]; F-86: 「the next move lifts it
  /// afresh from the cel it then stands on」).
  ///
  /// ⛔**AND LETTING THE FLOAT GO IS FREE, which is why this is allowed to
  /// be a drop at all.** A session writes nothing to the cel until it
  /// lands (`314aa6e8`), so there is no erase to take back. Before that,
  /// releasing here would have left the origin erased and the floating
  /// pixels gone — which is exactly why the seek was refused instead.
  void _carrySessionToAnotherCel() {
    // 🚨A SHAPE BEING TRACED BELONGS TO NO CEL UNTIL IT IS DRAWN (I-69), so
    // the walk does not take it out of the hand. And the cel it asked for
    // at its press ([CanvasSelectionLayer.onPressNeedsCel]) arrives as
    // exactly this — another frame under the layer. 🔬The Windows app,
    // 2026-10-08, 「프레임 자동 생성」 on: the block was made, the drag ended
    // with its arrival, and no shape was drawn.
    final tracesAShape =
        widget.tool == CanvasSelectionTool.drawShape && _drag is MarqueeDrag;
    final wasDragging = _drag != null && !tracesAShape;
    setState(() {
      if (!tracesAShape) {
        _endDrag(cancelled: true, notify: false);
      }
      _letGoOfSession();
    });
    // The resample on screen was computed from the cel we just left, and
    // an open box starts again HERE.
    if (_transform != null) {
      _startCarriedTransformHere();
    }
    if (wasDragging) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _notifyDragActive(false);
        }
      });
    }
    _syncAnts();
  }

  /// 🚨★★★**THE NUMBERS ARRIVE AND THE PICTURE COMES WITH THEM** (F-164
  /// ③). 유저 2026-09-18: 「프레임2의 변형이 **시작되야하는데 시작되지도
  /// 않는** 문제」 · 「변형이 제대로 **프레임바뀌면 다음 프레임에 적용시작**
  /// 한다던가」.
  ///
  /// ↩️The box used to arrive open and EMPTY: the shape was marked liftable
  /// and the pixels waited for a drag to notice them. 🧪Measured 2026-09-18 —
  /// Enter on the cel walked to moved nothing at all, which is exactly
  /// 유저's own next step (「그 상태에서 **엔터버튼으로 확정**시키고」). An
  /// open box was being reported as a started transform, and those are not
  /// the same thing.
  ///
  /// ⛔**THE SAME LIFT EVERY OTHER ENTRANCE TAKES**, not a second one:
  /// [_ensureLifted] is the one door, and its false IS 「불가능하면 그냥
  /// 무시」 — a cel with nothing under the outline does not start, and the
  /// walk is still allowed.
  ///
  /// ⚠️Through [_tellHost]: this runs inside `didUpdateWidget` and a lift
  /// rebuilds the host, which is the 「called during build」 error that
  /// door exists for.
  void _startCarriedTransformHere() {
    if (!_mayLift) {
      return;
    }
    _tellHost(() {
      final box = _box;
      if (!mounted || box == null) {
        return;
      }
      // ⛔THE SAME DOOR THE Ctrl+T ENTRANCE USES — 유저 2026-09-19: 「선택을
      // 하던 안하던 동작이 바뀌는게 없으니까 그점 유념해서 법 통일해줘」. A
      // drawn outline comes back unchanged; no selection comes back as
      // THIS cel's picture. There is no branch here to say which.
      CanvasSelectionRegion? here;
      setState(() => here = _regionToTransformHere());
      final region = here;
      if (region == null || !_ensureLifted(region, into: box)) {
        // 「불가능하면 그냥 무시」 — this cel has nothing under the outline.
        //
        // ⛔**AND NOTHING IS CLEARED.** [_clearFailedImplicitShape] is what
        // the ENTRANCES do, where a lift that finds nothing means the user
        // pressed on an empty canvas and no box should appear. Here a box
        // is already open and its numbers are an edit in progress: 🧪doing
        // that here turned 유저's ②「확정버튼도 사라지는문제」 red on the
        // very next run, because the button asks for a shape to draw.
        //
        // ⚠️Nothing to put back either: a lift that finds nothing leaves no
        // session, and a shape no session floats is liftable — so the same
        // outline over this cel lifts if ink arrives under it.
        setState(() {});
        _syncAnts();
        return;
      }
      setState(() {
        // The numbers travel; the box is re-read from the region HERE.
        _aimTransformAt(box, region, keeping: box.affine);
        _buildFloatSurfaces();
      });
      _scheduleResamples();
      _syncAnts();
    });
  }

  // --- Freedom above the affine: perspective and mesh ------------------
  //
  // The box's warp and its law live on [BoxWarp], and where that warp puts
  // the float on the canvas is [FloatWarp]; what stays here is where the
  // points sit on screen.

  TransformMode get _mode => widget.transformOptions.mode;
  int get _meshColumns => widget.transformOptions.meshColumns;
  int get _meshRows => widget.transformOptions.meshRows;

  /// The open box laid over what floats, as the layer holds it right now:
  /// the box, the rect it stands on and the tool's knobs, read at the call.
  FloatWarp get floatWarp => _warpOf(_box);

  /// [floatWarp] over one [float] — what its preview resamples, up to where
  /// its ink lands ([_Float.ink]).
  FloatWarp _floatWarpOf(_Float float) =>
      _warpOf(_box, float: float.stamp, ink: float.ink);

  FloatWarp _warpOf(TransformBox? box, {BrushDab? float, StampRect? ink}) =>
      FloatWarp(
        box: box,
        float: float,
        ink: ink,
        options: widget.transformOptions,
        pasteboard: _wall.region,
      );

  /// [box] as the screen shows it now — its handles, what a press lands
  /// on and the chrome over it, read at the call. See [BoxOnScreen].
  BoxOnScreen _onScreen(TransformBox? box) => BoxOnScreen(
    viewport: _viewport,
    pasteboard: _wall,
    mode: _mode,
    warp: _warpOf(box),
  );

  /// Asks every float's preview to catch up with the box
  /// ([FloatResamplePreview.schedule]).
  void _scheduleResamples() {
    for (final float in _floats) {
      float.preview.schedule();
    }
  }

  /// Brings the open box's warp in line with [_mode] and the armed grid
  /// ([BoxWarp.syncToMode]). Callers wrap in setState.
  void _syncOffsetsToMode() => _box?.warp.syncToMode(
    _mode,
    columns: _meshColumns,
    rows: _meshRows,
  );

  /// The canvas rectangle the user can actually SEE, or null when it
  /// cannot be worked out (no layout yet) — in which case the preview
  /// falls back to computing everything, which is what it always did.
  ///
  /// Padded, because the window is recomputed only when the resample key
  /// changes: a hair of slack means a small viewport nudge does not
  /// immediately expose an uncomputed edge.
  ///
  /// All four corners are mapped, not two: the canvas rotates and flips
  /// (P8), so the visible region's axis-aligned bounds are the bounds of
  /// the mapped corners rather than of two opposite ones.
  static const double _previewClipPadding = 96;

  SelectionVisibleRect? _visibleCanvasRect() {
    // The render object rather than `context.size`: this is reached from
    // `didUpdateWidget` (a mode switch re-resamples the open box), and
    // `BuildContext.size` throws while the owner is building. Asking the
    // box directly, and only when it `hasSize`, has no such rule — and
    // "no size yet" answers null, which means "do not clip", which is
    // what the tool did before any of this.
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return null;
    }
    final size = box.size;
    if (size.isEmpty) {
      return null;
    }
    return canvasShownPadded(
      size,
      _viewport.viewportToCanvas,
      _previewClipPadding,
    );
  }

  /// The visible rect the PREVIEW clips to — or null, which means "do not
  /// clip", and which is the answer everywhere except mid-drag.
  ///
  /// Clipping is only safe while a handle is actually being dragged, and
  /// that is also the only time it is worth anything.
  ///
  /// Safe, because the viewport CANNOT move then: the panel holds mapped
  /// pans and wheel zooms behind `strokeActive` for the length of a
  /// selection drag, and touch behind `touchLocked`. Outside a drag the
  /// viewport moves freely — Fit, the zoom pill, the pan bars — and a
  /// window computed for where the user WAS is a window with a hole in
  /// it. Rescheduling on a viewport change does not close that hole
  /// either: the resample runs once the frame has ended (↩️ its decode
  /// arrived later still), so the frame between a pan and the new
  /// resample would paint the old window and nothing else. A drag cannot pan, so the question never arises.
  ///
  /// Worth anything, because a drag is the only thing that resamples
  /// dozens of times a second. At rest there is one resample, it computes
  /// the whole rect, and the commit reuses that very buffer — so the
  /// byte-identity path the tool has always had survives untouched.
  @override
  SelectionVisibleRect? previewVisibleRect() {
    if (_drag is! TransformDrag) {
      return null;
    }
    final rect = _visibleCanvasRect();
    if (rect == null) {
      return null;
    }
    final rounded = (
      left: rect.left.floorToDouble(),
      top: rect.top.floorToDouble(),
      right: rect.right.ceilToDouble(),
      bottom: rect.bottom.ceilToDouble(),
    );
    final out = floatWarp.outputRect();
    if (out == null) {
      return null;
    }
    // Everything already on screen: ask for no window at all, so the
    // buffer this produces is the one Enter can land.
    return selectionPreviewWindow(out: out, visible: rounded) == null
        ? null
        : rounded;
  }

  @override
  void previewChanged() {
    setState(() {});
  }

  @override
  Future<BitmapSurface> laidOnceTold(
    BrushDab resampled, {
    required void Function() unput,
  }) => floatSurfaceOnceTold(resampled, _wall, unput: unput);

  /// The selection as the box shows it now ([_displayShape]) — the one
  /// region the ants are handed for the box as it stands — its runs asked
  /// as the ants ask them ([AntsOnceTold.askedAhead]).
  @override
  SelectionAskedAhead? selectionAskedAhead() {
    final region = _region;
    final shown = _hasSelection
        ? _displayShape(_transform, region, floatWarp.warpCorners)
        : null;
    return shown == null
        ? null
        : (region: shown, told: widget.antsTold.askedAhead(shown));
  }

  /// Closes the transform box.
  ///
  /// ⛔**ONLY ONCE NOTHING RIDES IT** ([_OpenBox]). A session under the box
  /// ends first, through the door that tells the host, and how it ends is
  /// the caller's to say — a confirm lands it, 취소 reverts it, a walk lets
  /// it go. Closing the box is none of those, so it may not be one by
  /// accident.
  ///
  /// ↩️A `confirming` flag stood here for the three confirm paths, which
  /// closed the box a line before their session ended: it spared the float
  /// the rebuild a session going on without its box needed (a rebuild
  /// re-materializes the whole stamp — 651 ms of a 2,060 ms confirm frame
  /// on a 2340×1654 cel scaled to the pasteboard). With the session ended
  /// first there is no float left to rebuild or to spare.
  ///
  /// 🪦Until 2026-09-17 a confirm also KEPT the decoded resample when it
  /// was what lands, so the base could compose the landing's tiles from
  /// it before their decodes arrived (a window of it counted too — 유저 법:
  /// 한 프레임 보이는 건 무조건 걸린다). A committed tile pictures itself
  /// inside the paint now, so the landing's first frame is whole with
  /// nothing handed over, and the resample goes with the box.
  void _clearTransform() {
    assert(
      _session == null,
      'a session rides its box — end it before the box closes',
    );
    // A drag still down when the box closes under it is NOT dropped here:
    // its release still has to lower the drag-active flags. What stops it
    // moving anything is that the box is gone, which
    // [_updateTransformDragGeometry] asks for itself — this used to say the
    // same thing by nulling five per-drag fields at a distance.
    //
    // ⛔The steps die with the box. A confirmed transform is ONE document
    // entry (유저: 「확정하면 변형 하나로서의 언두만 작동」) and a cancelled
    // one never happened, so there is nothing left for them to describe.
    // ↩️So does everything else the box held: they were thirteen fields
    // cleared here by name, and are one object dropped ([TransformBox]).
    _box = null;
    // 🚨★★★**THE SHAPE THE MOVE TOOL MADE UP GOES WITH THE BOX IT FRAMED**
    // (R26 #13 · F-401). Nothing was selected, so once the box is gone
    // there is nothing — whatever closed it.
    // ↩️The confirm and the revert each did this for themselves, and only
    // when a session was riding: the landing of a painting tool's switch
    // (this layer going away) and a box a frame walk had carried both
    // skipped it, and the next mount took the made-up shape for a
    // selection (유저 2026-10-19: 「다시 한번 더 변형도구로 움직이면 빨간
    // 변형도구 라인 뒤에 개미행렬이 보임」).
    if (_shapeIsImplicitWholePicture) {
      _setRegion(null);
    }
  }

  /// Ctrl+T: opens the free-transform box on the live selection (R19
  /// pixel model: the session lifts the shape's raster and the box
  /// manipulates the FLOAT; Enter resamples the stamp and confirms).
  /// 🚨★★★**WHAT A TRANSFORM OPENS ON, ASKED ON THE CEL IT IS OPENING
  /// ON** — and there is ONE answer, for Ctrl+T and for walking onto
  /// another cel alike.
  ///
  /// 🗣️유저 2026-09-19: 「**선택을 하던 안하던 동작이 바뀌는게 없으니까**
  /// 그점 유념해서 법 통일해줘」. So this is not 「the implicit case gets
  /// re-derived and the drawn one does not」 — that would be two laws
  /// wearing one name. It is one question, and the two kinds of region
  /// answer it differently because they ARE different things:
  ///
  /// · A region the user DREW is a place on the canvas. It says the same
  ///   thing on every cel, so asking again returns it unchanged.
  /// · No selection means 「the picture」 (R26 #13), and which picture that
  ///   is depends on the cel you are standing on. Asking again returns
  ///   THIS cel's.
  ///
  /// ⇒ the caller never branches, and the drawn case is the one where the
  /// answer happens not to move.
  CanvasSelectionRegion? _regionToTransformHere() {
    if (widget.tool != CanvasSelectionTool.move ||
        !_mayLift) {
      return _region;
    }
    final region = _region;
    if (region != null && !_shapeIsImplicitWholePicture) {
      return region;
    }
    return _adoptImplicitWholePictureShape(_wholeCanvasShape());
  }

  /// Points the box at [region] as it stands HERE — and keeps the numbers.
  ///
  /// 🗣️유저 2026-09-19: 「상자의 크기가 달라지는게 중요한게아니야. **중요한건
  /// 배율 회전 이동의 편집값이 그대로 전달되는거야**」. So the base box and
  /// the pivot are re-read from the region on this cel, and [keeping]'s
  /// scale, rotation and translation are carried over untouched.
  ///
  /// ⛔**THE PIVOT TRAVELS WITH THE BOX, NOT WITH THE NUMBERS.** Holding
  /// the cel-you-left's pivot would make the same 「×2」 land this cel's
  /// drawing somewhere off to one side — the numbers would read the same
  /// and not have been transferred, which is the very thing 유저 named.
  ///
  /// ⚠️A warp's per-point offsets are left alone: they are edit values too
  /// and they live in the box's own frame, so they travel with it. Only
  /// the mode decides how many there are, and a walk does not change it.
  /// ↩️With no box open the aim also opened one; a box is made before the
  /// lift now, so the session has it to ride ([_boxOver]).
  void _aimTransformAt(
    _OpenBox box,
    CanvasSelectionRegion region, {
    SelectionAffine? keeping,
  }) {
    final bounds = _regionBounds(region);
    // ⛔WHOLE. It named the scales, the rotation and the move one by one,
    // and the cross — an edit value like the rest (유저 09-20: 「편집값은
    // 절대값이야」) — went back to the middle on every walk.
    box
      ..affine = SelectionAffine.of(
        bounds.center,
        keeping?.values ?? TransformValues.identity,
      )
      ..baseWidth = bounds.width
      ..baseHeight = bounds.height;
  }

  /// A box framing [region] as it stands here: untransformed, its warp the
  /// armed mode's ([BoxWarp.syncToMode]) and with nothing riding it — open
  /// once it is the layer's [_box].
  ///
  /// ↩️It was made with no warp, and each door that opened one brought the
  /// warp in line a line later — so a box not open yet had no quad and no
  /// grid to show (F-586).
  _OpenBox _boxOver(CanvasSelectionRegion region) {
    final bounds = _regionBounds(region);
    return _OpenBox(
      affine: SelectionAffine(pivot: bounds.center),
      baseWidth: bounds.width,
      baseHeight: bounds.height,
    )..warp.syncToMode(_mode, columns: _meshColumns, rows: _meshRows);
  }

  /// The box the Move tool stands at rest, and what it frames: the
  /// selection, or the whole picture with none (R26 #13) — there before any
  /// session opens (R17-U 핸들 상시), as a press on it would open it. Null
  /// while a box is open or another tool is in hand.
  ///
  /// 🗣️F-586 (유저 2026-11-12): 「매쉬변형, 변형시작해야 내부 사각형들
  /// 뜨는데, 그냥 매쉬변형인 상태면 뜨도록. 변형안한상태로 그것들 잡아끌어서
  /// 변형한다는게 안되는게 이유」 — it is a box whole, its warp included, so
  /// what is drawn of it and what a press takes of it are the open box's.
  /// ↩️The chrome drew a rect of its own for it and the press made a box of
  /// its own, neither with a warp.
  ///
  /// ↩️The Move tool was asked for twice — here, and by a flag the host set
  /// to that very answer (`alwaysShowTransformBox: tool == move`, since
  /// R17-U) — so either could be dropped and nothing told.
  ///
  /// [ink] as at [_wholeCanvasShape].
  ({CanvasSelectionRegion region, _OpenBox box})? _restingBox({_InkOf? ink}) {
    if (_box != null || widget.tool != CanvasSelectionTool.move) {
      return null;
    }
    final region =
        _region ?? CanvasSelectionRegion.shape(_wholeCanvasShape(ink: ink));
    return (region: region, box: _boxOver(region));
  }

  void _beginTransform() {
    // The quiet refusal (피드백 ⑦): with nothing to transform this simply
    // does not happen. No snackbar — one per tap on an empty layer is a
    // nag, and the flat controls already say it.
    if (!_canEditTransform()) {
      return;
    }
    // R26 #13: the MOVE tool with no selection opens the box on the WHOLE
    // picture (the Ctrl+T-family entrances included) — asked through the
    // one door, so this entrance and the walk cannot drift apart.
    CanvasSelectionRegion? region;
    setState(() => region = _regionToTransformHere());
    final targetRegion = region;
    if (targetRegion == null || _transform != null) {
      return;
    }
    if (!_mayLift) {
      return;
    }
    final box = _boxOver(targetRegion);
    if (!_ensureLifted(targetRegion, into: box)) {
      setState(_clearFailedImplicitShape);
      _syncAnts();
      return;
    }
    setState(() {
      _box = box;
      _buildFloatSurfaces();
    });
    _syncAnts();
  }

  /// 🚨★★★**THE ONE FOLD — WHATEVER THE BOX SHOWS BECOMES THE SESSION.**
  ///
  /// The float is resampled through the open box (a pure translation stays
  /// byte-exact), the outline goes where the box put it, and the transform
  /// is remembered for 재현. The session is still PENDING afterwards and
  /// holds what the screen was showing, under a box that still shows it
  /// too — which is why only the landing calls this, and ends the session
  /// on its next line ([_endLanded]). False when there is no box over a
  /// session, or the box changes no pixel: nothing was folded and the box
  /// is as it was.
  ///
  /// 🗣️유저 2026-10-04 (F-280): 「일반변형은 도중에 도구 바꾼다거나 하는
  /// 동작하면 확정되고 바뀌는데, 자유변형은 취소되고 바뀜. 동작이 서로 다르니
  /// 변형도구는 기본적으로 확정되고 바뀌도록. 기록도 남기는거 등 법 통일도」.
  ///
  /// 🗣️And of the first exit that forgot to fold at all (R28 #10): 「룰러로
  /// 다른데 갔다오면 변형된그림은 사라져있음」 — the transform was never
  /// wrong, it was discarded on the way out. Whatever the box showed is what
  /// lands, on every exit.
  ///
  /// ↩️There were three of these. Enter's commit knew all three shapes — a
  /// mesh, a quad, the affine — and was the only one that remembered the
  /// transform for 재현 or said what the confirm landed with. Every other
  /// ending (a tool change, an unmount, Ctrl+D) took a fold that knew the
  /// AFFINE alone, so a quad or a mesh with every number at rest landed
  /// unwarped, nothing was remembered, and a frame range's other cels were
  /// told nothing. Two implementations of one landing is a copy however
  /// differently it reads, and these had drifted as copies do.
  ///
  /// ⚠️No `setState`: the unmount lands through here, and a defunct element
  /// has nothing to rebuild. Every mounted caller ends or rebuilds on its
  /// next line.
  bool _foldOpenBox() {
    final box = _box;
    final session = _session;
    if (box == null || session == null) {
      return false;
    }
    final floats = session.floats;
    final warped = _landingStamps(session);
    var changes = false;
    for (var i = 0; i < floats.length; i += 1) {
      changes = changes || !identical(warped[i], floats[i].stamp);
    }
    if (!changes) {
      return false;
    }
    final region = _region;
    final landedRegion = region == null ? null : _regionThroughOpenBox(region);
    final carry = floatWarp.carry;
    _recordTransformRecall(box);
    for (var i = 0; i < floats.length; i += 1) {
      floats[i].stamp = warped[i];
    }
    session.landed = carry;
    if (landedRegion != null) {
      _moveRegion(landedRegion);
    }
    return true;
  }

  /// What each float of [session] lands as with the open box folded in:
  /// what [_foldOpenBox] folds, and what a confirm works out ahead of its
  /// step ([CanvasSelectionLayer.confirmAhead]) — the one answer, so the
  /// step lands what was worked out.
  ///
  /// A float's `preview.warped()` returns the buffer its PREVIEW is
  /// already showing when nothing has changed since — and the one it last
  /// made for a landing — so the landing is the same bytes the screen held
  /// rather than a second computation that ought to match. Null is a box
  /// that changes no pixel; the stamp itself is a quad too degenerate to
  /// warp through.
  List<BrushDab> _landingStamps(_MoveSession session) => [
    for (final float in session.floats) float.preview.warped() ?? float.stamp,
  ];

  /// Where [region] stands once the open box has had its way with it: where
  /// its pixels go, by the same carry ([StampCarry.regionThrough]).
  ///
  /// ↩️Each warp was asked here, and again for the ants (`_shownBy`): the
  /// mesh made the selection its grid's outer ring (R20-D3, 07-14 — 「the
  /// mesh maps the LIFTED pixels, so what is selected afterwards is the
  /// warped outline」, nobody's order), and a quad too degenerate to warp
  /// through made it the quad, where neither moved a pixel so.
  ///
  /// 🚨A box that only MOVES lands its pixels at their centre rounded to a
  /// whole top-left ([BrushStampImage.landingRect]), so the selection goes
  /// by that same whole offset ([_theFloatsLandBy]). ↩️It went by the
  /// box's numbers: a typed X of 3.4 landed the pixels 3 over and the
  /// selection, its pixels taken by their centres, 4 — one pixel off what
  /// it held, its ants stepping off the pixels as the landing's runs were
  /// told (W3 move lane, 2026-11-26).
  CanvasSelectionRegion _regionThroughOpenBox(CanvasSelectionRegion region) {
    if (_theFloatsLandBy() case final by?) {
      return region.translated(dx: by.x, dy: by.y);
    }
    return floatWarp.carry?.regionThrough(region) ??
        // Nothing to resample: at most a move, which the pixels make whole —
        // the box's anchor, which no carry holds (TransformValues.isIdentity).
        switch (_box) {
          null => region,
          final box => region.mapped(box.affine.apply),
        };
  }

  /// Whether the open box only MOVES what it holds: no carry to resample
  /// through, or an affine one that is a translation alone.
  bool get _boxOnlyMoves => switch (floatWarp.carry) {
    null => true,
    AffineCarry(:final affine) => affine.isPureTranslation,
    _ => false,
  };

  /// Where the open box takes [stamp]'s centre when it only MOVES it — by
  /// the decision its landing goes by ([StampCarry.movedWholesale]: an
  /// affine's translation, or every point of a quad or a grid moved by one
  /// delta), or the box's own move where nothing resamples — or null where
  /// it does more. Where the float's own pixels are drawn and where the
  /// selection lands both read it.
  ///
  /// ↩️Till 2026-11-26 the landing read the affine's move alone: a quad or a
  /// grid moved whole by a fraction drew and landed its pixels at the
  /// rounded offset and its selection by the fraction, one pixel off them
  /// (measured on the -Q5 follow-up: X 3.4 → pixels 3, selection 4).
  CanvasPoint? _whereTheBoxMoves(BrushDab stamp) {
    final carry = floatWarp.carry;
    if (carry != null) {
      return carry.movedWholesale(stamp)?.center;
    }
    final affine = _transform;
    return affine == null
        ? null
        : CanvasPoint(
            x: stamp.center.x + affine.appliedTx,
            y: stamp.center.y + affine.appliedTy,
          );
  }

  /// The whole canvas pixels a box that only MOVES lands every float by,
  /// from where its stamp stands ([_landingMove]) — null where the box
  /// does more, there is no float, or two land by different ones.
  CanvasPoint? _theFloatsLandBy() {
    final floats = _session?.floats;
    if (floats == null) {
      return null;
    }
    CanvasPoint? by;
    for (final float in floats) {
      final picture = float.stamp.stamp;
      final to = _whereTheBoxMoves(float.stamp);
      if (picture == null || to == null) {
        return null;
      }
      final at = _landingMove(picture, from: float.stamp.center, to: to);
      if (by != null && at != by) {
        return null;
      }
      by = at;
    }
    return by;
  }

  /// How far [picture] lands at [to] from where it lands at [from]: the
  /// blend's own rounding of each centre to a whole top-left
  /// ([BrushStampImage.landingRect]).
  static CanvasPoint _landingMove(
    BrushStampImage picture, {
    required CanvasPoint from,
    required CanvasPoint to,
  }) {
    final lands = picture.landingRect(to);
    final stood = picture.landingRect(from);
    return CanvasPoint(
      x: (lands.left - stood.left).toDouble(),
      y: (lands.top - stood.top).toDouble(),
    );
  }

  /// Escape: discards the open transform. A session under it reverts
  /// whole — the picture returns byte-exactly.
  void _cancelTransform() {
    if (_transform == null) {
      return;
    }
    // ↩️`!_moveSessionDirty` stood here too, so a box that had been MOVED
    // only closed and left its float pending while a box that had been
    // scaled reverted whole — two answers to 「취소」 depending on which
    // handle you had used. That distinction was real only while the move
    // lived outside the affine: clearing the box now undoes the move with
    // everything else, so there is nothing left for the extra term to
    // protect.
    // ↩️And a session this box did NOT open only lost the box
    // (`TransformBox.openedLift`). There has been no such session since a
    // move became the box's tx/ty (`18d9424ec`, 09-22): every lift opens
    // its box or rides the one a walk carried, so a session is never
    // pending under a box that came after it — the flag read true for
    // every box (a-lift-is-a-shape-with-no-session, 2026-10-18).
    //
    // The session reverts first, and the box closes once nothing rides it
    // ([_clearTransform]); without a session the revert is a no-op.
    _revertMoveSession();
    setState(_clearTransform);
    _syncAnts();
  }

  /// The one door the drag-active signals leave by.
  ///
  /// The touch-lock half is DERIVED from [_drag] rather than raised by
  /// hand at each site, so a future drag kind cannot forget to lower it —
  /// and a stuck touch lock is the kind of bug that only shows up as "the
  /// canvas stopped panning" an hour later.
  void _notifyDragActive(bool active) {
    widget.onDragActiveChanged?.call(active);
    // A key held down in it is its own (F-714-Q3 a), and every canvas's
    // mapped buttons wait it out.
    CanvasDragInFlight.report(this, active: active);
    // ⚠️Said at the press and not again. A finger's shape drag takes no
    // modifier touch yet at its press ([_dragTakesAModifierTouch]) and is
    // not reported when it starts to: a finger landing late beside a
    // finger's gesture is the touch engine's own modifier (PEN-7b) and
    // moves no view — pinned on the panel, 「once it has gone its own way」.
    final takesTouch = active && _dragTakesAModifierTouch;
    if (takesTouch != _reportedModifierTouchDrag) {
      _reportedModifierTouchDrag = takesTouch;
      widget.onModifierTouchDragActiveChanged?.call(takesTouch);
    }
  }

  bool _reportedModifierTouchDrag = false;

  /// What the open box reads as, or null when no box is up (the settings
  /// fields then show the identity).
  ///
  /// The channels read the AFFINE, which every mode has — a quad or a mesh
  /// is displacements ON one, not a replacement for it. They used to blank
  /// out here, back when the warp WAS the whole state and there was no
  /// affine left to report.
  ///
  /// ⛔ONE computation, two readers: the pull ([CanvasSelectionCommands.
  /// transformValues]) and the live push ([_publishTransformValues]). A
  /// second spelling is how the panel and the box would come to disagree
  /// about the number they are both showing.
  TransformValues? _transformValuesNow() => _transform?.values;

  void _syncAnts() {
    _keepTheMarch(_outlinesBeingDrawn());
    _publishTransformValues();
    // Every mutation path funnels through here — the settings panel's
    // numeric fields track the session via this (deferred) ping.
    widget.selectionCommands?.notifySessionChanged();
  }

  /// Keeps the ants on the screen marching, [outlines] those of the hand:
  /// what this layer draws by [_ants], and a line the canvas's picture draws
  /// by [_marchBeneath].
  void _keepTheMarch(List<OutlineInHand> outlines) {
    final drawing = _drag is MarqueeDrag;
    final here = _hasSelection || (drawing && !_isInThePicture(outlines));
    if (here && !_ants.isAnimating) {
      unawaited(_ants.repeat());
    } else if (!here && _ants.isAnimating) {
      _ants.stop();
    }
    if (drawing && !here) {
      _marchBeneath ??= Timer.periodic(_aStepBeneath, (_) {
        final line = _clock?.line;
        line?.marchesTo((line.phase + _onAStep) % antsDashes.period);
      });
    } else {
      _marchBeneath?.cancel();
      _marchBeneath = null;
    }
  }

  /// 🗣️유저 2026-09-18 (F-164): 「변형중에 툴도구의 X,Y값같은거 **실시간으로
  /// 바뀌게**」 — and 「**패널리빌드하지말고 글자만 바꾸게**」, which is why
  /// this is a notifier the digits read rather than a ping the panel
  /// rebuilds on.
  ///
  /// ⚠️Called from the drag as well as from [_syncAnts]: a transform drag
  /// deliberately does NOT funnel through the ants (a rebuild per pointer
  /// move on this layer is the R4 #3 hazard), so the numbers would
  /// otherwise sit still until the drag ended — which is the symptom.
  ///
  /// The warp's points go with them (F-586): a box's numbers are its
  /// affine's and its points', and a reader of either hears at the same
  /// moments.
  ///
  /// ⚠️Through the door every word to the host leaves by ([_tellHost]): the
  /// readers are another subtree, and a mode or a grid this layer is handed
  /// changes the points from inside a build — as its going away closes the
  /// box from inside one ([_landOpenSession]).
  void _publishTransformValues() {
    final channel = widget.selectionCommands;
    final values = _transformValuesNow();
    final points = _warpPointsNow();
    _tellHost(() {
      channel?.publishTransformValues(values);
      channel?.publishWarpPoints(points);
    });
  }

  /// The open box's warp points as the tool settings list them, or null
  /// with no box up or one whose mode holds none — each point then reads
  /// at rest, as the box the tool stands at rest draws them.
  WarpPointsShown? _warpPointsNow() {
    final warp = _box?.warp;
    final offsets = warp?.asRead;
    return warp == null || offsets == null
        ? null
        : WarpPointsShown(offsets: offsets, inHand: warp.inHandAsRead);
  }

  void _deselect() {
    // ⚠️「Is there anything to clear」, not 「did the user select」: Ctrl+D
    // over an implicit box still has to take the box away, and that shape
    // is deliberately not a selection.
    if (_region == null && _drag == null) {
      return;
    }
    // 🚨★★★**AN OPEN SESSION LANDS FIRST, AS 확정 LANDS IT** (F-280: 「변형
    // 도구는 기본적으로 확정되고 바뀌도록. 기록도 남기는거 등 법 통일도」) —
    // one undo entry of its own, then the deselect is another.
    //
    // ↩️It landed the float RAW here — 「no history」, the abandon fallback
    // a cel change used to need — so a Ctrl+D over a transform left a
    // picture no undo could bring back: one step back restored the outline
    // and the pixels stayed where they had landed (measured 2026-10-06). A
    // quad or a mesh with every number at rest landed unwarped besides.
    //
    // ↩️That was `_resetAll`, which also took a `keepRegion` for F-86's
    // frame, row and cut moves and a `deferDragNotify` for a reset run from
    // a build. Those moves CARRY the session (2026-09-17) and never came
    // here any more; what is left of the reset is the lines below.
    //
    // 🗣️F-615: through 확정's own door, and the deselect once it is down.
    _landBehindTheWaitWindow(then: _deselectLanded);
  }

  /// [_deselect], once the session it found has landed.
  void _deselectLanded() {
    if (!mounted) {
      return;
    }
    // The outline as the landing left it — what the deselect's own entry
    // has to put back.
    final before = _region;
    // R26 #13: the implicit whole-picture shape was never a user
    // selection — dropping it records no history.
    final wasImplicit = _shapeIsImplicitWholePicture;
    final wasDragging = _drag != null;
    setState(() {
      _endDrag(cancelled: true, notify: wasDragging);
      // ⚠️Clearing it through [_setRegion] is what also tells the CHANNEL
      // it is gone; the line that used to sit under this one only told the
      // layer.
      _setRegion(null);
    });
    _syncAnts();
    // Deselecting a real region is undoable, symmetric with selecting.
    if (before != null && !wasImplicit) {
      final commit = widget.onShapeCommitted;
      if (commit != null) {
        commit(before, null);
      }
    }
  }

  /// R14-④/R15-④: lifts the shape's pixels once per selection-or-confirm
  /// — the host commits the ERASE (origin vanishes) and hands back the
  /// stamp, which floats until the session confirms. False = nothing
  /// under the shape to move.
  ///
  /// 🗣️유저 2026-11-26 (a-box-drag-on-an-empty-selection-does-nothing-Q1:
  /// 「지금대로 — 안 움직인다」): a selection with no ink under it does not
  /// move — its box does not drag, its outline stays, its ✓ stays dim —
  /// through every entrance this door serves (a drag inside the box,
  /// Ctrl+T, a handle, the tool settings' numbers, the walk to the next
  /// cel). ⛔Not a convenience rule: the source search (11-25, `git log
  /// -S`) found nobody had ordered it, so it was asked, and this is the
  /// answer.
  ///
  /// A shape is lifted whenever no session floats it: from a USER selection
  /// (marquee commit, shape channel apply) until a Move interaction lifts
  /// it, and again after every confirm (R19 pixel model — the next move
  /// re-lifts the landed raster, byte-identical).
  ///
  /// ↩️That was a flag of its own, `_shapeNeedsLift`, written beside every
  /// change of the shape or the session — sixteen writes of what those two
  /// already say (a-lift-is-a-shape-with-no-session, 2026-10-18). One of
  /// them set it while a session floated the shape (Ctrl+T over an open
  /// implicit box), and only the box being open kept the next press from
  /// lifting a second session over the first.
  ///
  /// The session rides [into] ([_OpenBox]) — the open box, or the one the
  /// entrance is about to open, which then opens with the pixels in hand
  /// and does not open at all when there are none.
  bool _ensureLifted(
    CanvasSelectionRegion region, {
    required _OpenBox into,
  }) {
    assert(
      _box == null || identical(into, _box),
      'a lift rides the open box, never a second one beside it',
    );
    if (into.session != null) {
      // The pixels are in hand already.
      return true;
    }
    final lift = widget.onLiftRequested!(region);
    if (lift == null) {
      // ⛔**A FAILED LIFT LEAVES THE SHAPE LIFTABLE.** The pixels under it
      // have not been lifted, and after a lift that found nothing they
      // still have not been. ↩️A flag cleared here made one flag answer two
      // questions — 「already lifted」 and 「we tried」 — and the entrances
      // hid that by dropping the shape on the same breath. The walk to
      // another cel (F-164 ③) keeps its shape, so it is the caller that
      // shows the difference: the same outline over a cel that later gains
      // ink has to be liftable.
      return false;
    }
    // ⛔THE ONLY PLACE ONE BEGINS, as [_endSession] is the only place one
    // ends. A session is made whole or not at all.
    final resamples = BoxResamples(this);
    into.session = _MoveSession(
      token: lift.liftToken,
      floats: [
        for (final lifted in lift.floats) _floatOf(lifted, resamples),
      ],
    );
    return true;
  }

  /// [lifted] as this layer floats it, with a resample of its own through
  /// the one box ([_floatWarpOf]) — laid in [resamples]' rounds with every
  /// other float under it.
  _Float _floatOf(LiftedFloat lifted, BoxResamples resamples) {
    late final _Float float;
    float = _Float(
      stamp: lifted.stampDab,
      showsOn: lifted.showsOn,
      landsOn: lifted.landsOn,
      preview: FloatResamplePreview(resamples, () => _floatWarpOf(float)),
    );
    // Laid ahead: kept as [_buildFloatSurface] keeps one it laid itself.
    if (lifted.surface case final surface?) {
      float
        ..surface = surface
        ..surfaceCentre = lifted.stampDab.center
        ..surfaceStamp = lifted.stampDab.stamp;
    }
    return float;
  }

  /// What [float] shows right now, in canvas space — see
  /// [SelectionFloatPaint].
  ///
  /// The two reasons to draw a float are unchanged; only where the drawing
  /// happens moved. A warp open ⇒ the resampled preview IS the result. A pure
  /// move ⇒ the untouched lift at an offset is byte-exact by short circuit.
  SelectionFloatPaint _floatPaint(_Float float) {
    final pasteboard = _wall.rect;
    // The tiles and the dab they were made of travel together, so the
    // rect the preview lays them on always belongs to the pixels in them.
    if (float.preview.shown case final shown?) {
      return SelectionFloatPaint(
        // At the landing rect, the stamp blend's own: the dab centre rounded
        // to an integer top-left. Previewing at the unrounded position would
        // put a sub-pixel Ctrl+T on screen half a pixel from where it lands.
        resampled: shown,
        // The pasteboard wall, because the landing clips there too
        // (`bitmap_surface_brush_commit`): a selection dragged past the stage
        // edge loses those pixels on Enter, and a preview that kept showing
        // them would be promising something the commit will not deliver.
        clip: pasteboard,
        lands: _landsAs(float, shown.dab),
        landingUp: float.landsOn?.landingUp,
      );
    }
    // ↩️`_drag is MoveDrag` stood here too, from when a move was its own
    // mechanism, and then 「a box is open or a session pending」 — which a
    // float is asked only inside, so neither term could ever be false.
    final floatSurface = float.surface;
    if (floatSurface != null) {
      final offset = _floatDrawCanvasOffset(float);
      final centre = float.surfaceCentre ?? float.stamp.center;
      return SelectionFloatPaint(
        // Its own pixels, through no keys: the row it floats in shows it
        // through that row's own ([SelectionFloatPaint.shownOn]), and its
        // own clear pixels are what a landing leaves alone.
        surface: floatPainter(floatSurface),
        surfaceOffset: offset,
        // The surface's own picture where it is drawn: materialized from
        // that stamp at that centre, and carried by the offset.
        lands: _landsAs(
          float,
          float.stamp.copyWith(
            stamp: float.surfaceStamp,
            center: CanvasPoint(x: centre.x + offset.x, y: centre.y + offset.y),
          ),
        ),
        landingUp: float.landsOn?.landingUp,
      );
    }
    return SelectionFloatPaint();
  }

  /// What [float] lands as while it shows [stamp] — null where nothing
  /// lands it in a row ([LiftedFloat.landsOn]).
  FloatLanding? _landsAs(_Float float, BrushDab stamp) {
    final on = float.landsOn;
    return on == null ? null : (stamp: stamp, on: on);
  }

  /// The composite slots this layer has handed a float to
  /// ([LiftedFloat.showsOn]) — what it takes back once nothing floats there.
  Set<SelectionFloatOverlay> _shownOn = {};

  /// Hands each float's paint to the composite slot it shows in, and takes
  /// back every slot it handed one to before and no float shows in now.
  ///
  /// Called from build: the underlay is built BEFORE this layer in the panel's
  /// stack, so the notification reaches a mounted painter and lands in the
  /// same frame. A repaint is all it triggers — no listener here calls
  /// setState — which is what makes a write during build safe.
  void _publishFloats(List<(_Float, SelectionFloatPaint)> paints) {
    final shownOn = <SelectionFloatOverlay>{};
    for (final (float, paint) in paints) {
      final overlay = float.showsOn;
      if (overlay != null) {
        overlay.value = paint.isEmpty ? null : paint;
        shownOn.add(overlay);
      }
    }
    for (final overlay in _shownOn.difference(shownOn)) {
      overlay.value = null;
    }
    _shownOn = shownOn;
    _hearLandings({
      for (final (_, paint) in paints)
        if (paint.lands?.on case final on?) on.landingCameUp,
    });
  }

  /// Takes back every float this layer handed out ([_landOpenSession]).
  void _takeBackFloats() {
    for (final overlay in _shownOn) {
      overlay.value = null;
    }
    _shownOn = {};
    _hearLandings(const {});
  }

  /// What tells of a landing coming up on the cels the floats shown land
  /// on ([FloatLandsOn.landingCameUp]), each heard.
  Set<Listenable> _heard = {};

  /// Hears [tellings] and no other: a landing laid with no wait for the GPU
  /// (H108) comes up after the paint that asked for it was handed out, and
  /// its row shows it once a paint carrying it is ([SelectionFloatPaint.
  /// landingUp]). Told after a laying is whole — never inside a build.
  void _hearLandings(Set<Listenable> tellings) {
    for (final telling in _heard.difference(tellings)) {
      telling.removeListener(_aLandingCameUp);
    }
    for (final telling in tellings.difference(_heard)) {
      telling.addListener(_aLandingCameUp);
    }
    _heard = tellings;
  }

  void _aLandingCameUp() {
    if (mounted) {
      setState(() {});
    }
  }

  CanvasPoint _toCanvas(Offset local) =>
      _viewport.viewportOffsetToCanvas(local);

  void _handlePointerDown(PointerDownEvent event) {
    // 🚨★★★**A PRESS THAT LANDED ON A CONTROL IS THAT CONTROL'S.**
    //
    // 🗣️유저 2026-09-22, saying it for the fifth time and calling it the
    // last: 「왜 **확정/취소버튼을 클릭하면서 드래그하면 회전이 작동**하지?
    // 버튼에 오는 동작은 **버튼이 무조건 가져가야하는거아냐**? … **마지막
    // 경고니까 다신 이딴식으로 하지마. 버튼에 오는 동작은 무조건 버튼꺼야**」.
    //
    // ⛔THE LAW AND ITS KEEPER BOTH ALREADY EXISTED — `control_press_claim`
    // and CLAUDE.md — and the confirm/cancel buttons wore the claim. What
    // was missing is this line: every OTHER surface that starts a drag from
    // the raw stream asks (`canvas_viewport_gesture_layer`,
    // `eager_pan_gesture_recognizer`, `rail_column_swipe`,
    // `instant_tap_region`) and this one did not. Its `Listener` is an
    // ANCESTOR of the buttons floating in it, so the press arrived here
    // after the button had taken it — and a press outside the box is the
    // rotation.
    //
    // ⚠️Ordering is what makes it work and it is not luck: pointer-down is
    // dispatched deepest-first, so the button's claim is already recorded
    // by the time this ancestor hears the same event.
    if (controlOwnsTap(event.pointer)) {
      return;
    }
    if (_drag != null) {
      // A second TOUCH is the navigate signal (same rule as strokes):
      // cancel the selection drag and let the gesture layer take over.
      //
      // EXCEPT while a transform handle is being dragged, where it is the
      // MODIFIER — neither cancel nor navigate. 유저 08-13 asked only that
      // it stop cancelling; 09-22 gave it the meaning. ⚠️The reasoning of
      // both decisions lives on [_aModifierFinger] — read it before moving
      // this. A move and a marquee take it the same way (I-136, I-69-Q5,
      // H120 — [_dragTakesAModifierTouch]).
      if (event.kind == PointerDeviceKind.touch && !_dragTakesAModifierTouch) {
        setState(() => _endDrag(cancelled: true, notify: true));
        _syncAnts();
      }
      return;
    }
    // TS9 (유저: 1핑거가 플립모드인데도 선택툴고르고 터치하면 선택이 작동함.
    // 드로잉모드가 아닌이상은 툴이 작동하면 안되지): a finger drives a tool
    // only while the one-finger slot says draw. Declining QUIETLY is the
    // point — the panel's gesture layer is an ancestor and owns that touch,
    // and it can only take it if the event still reaches it.
    //
    // Below the second-touch branch above deliberately: that one is about a
    // drag already in progress, which a rejected pointer can never have
    // started.
    if (!AppInput.toolAcceptsPointer(
      event.kind,
      oneFinger: widget.oneFingerAction,
    )) {
      return;
    }
    // No tool this layer mounts for is one a pen's tail holds.
    if (!canvasPressIsTheTools(event, tailsToolInHand: (_) => false)) {
      return;
    }
    if (_laysTheTurningShape(event)) {
      return;
    }
    _takeTheStage(event.localPosition);
    final canvasPoint = _toCanvas(event.localPosition);
    final pressed = _pressOnImplicitBox(event);
    if (pressed == null) {
      return;
    }
    final box = pressed.box;
    final insideImplicitBox = pressed.insideImplicitBox;
    if (box != null) {
      // The open box is modal: only the box's handles/inside react;
      // clicks elsewhere are inert until Enter/Escape closes the session.
      _beginTransformDrag(box, event, canvasPoint);
      return;
    }
    if (widget.tool == CanvasSelectionTool.move) {
      if (!_beginMovePress(
        event,
        canvasPoint,
        insideImplicitBox: insideImplicitBox,
      )) {
        return;
      }
    } else if (_tapsVertices) {
      // The polygon places points; it has no drag verb at all, so the
      // press only records where the tap aimed and the release decides
      // what it meant.
      setState(() {
        _drag = VertexTapDrag(
          pointer: event.pointer,
          tapStart: event.localPosition,
        );
      });
    } else {
      // The marquee tools ALWAYS draw a NEW polygon — even starting
      // inside the current region (moving lives on the Move tool). The
      // region already selected STAYS on screen through the drag (R26
      // #16: with add/subtract/intersect the user must see what the new
      // polygon is about to fold into — the PS/CSP read), and the RELEASE
      // records the combination as one undoable step.
      //
      // The shape tool on a frame with no cel asks for one first
      // ([CanvasSelectionLayer.onPressNeedsCel]). A press refused traces
      // nothing: the host has said why, and there is nowhere to draw.
      if (widget.tool == CanvasSelectionTool.drawShape &&
          !(widget.onPressNeedsCel?.call(canvasPoint) ?? true)) {
        return;
      }
      // 🔬A shape dragged is counted by the span from its press, as a hand's
      // stroke is (`StrokeSteps.pressed`): F-642 (검증/서피스 2026-12-04,
      // a Surface Pro 11) saw the shape held still go from the screen
      // 21–145 ms after it came up, the debug window open — the overlay
      // never let go of it (a widget test held it 300 frames) — and the
      // spans say whether a screen's frame went up as it went.
      if (widget.tool == CanvasSelectionTool.drawShape) {
        StrokeByTheSpan.pressed();
      }
      _noSessionUnderANewOutline();
      final folds = _toolFolds;
      final byTouch = event.kind == PointerDeviceKind.touch;
      // [_constrainHeld], of the drag this press starts — there is none yet.
      widget.shiftLine?.heldNow(
        ToolModifier.constrain.isHeld ||
            _aModifierFingerBeside(
              event.pointer,
              taken: _aMarqueeTakesAModifierTouch(byTouch: byTouch, travel: 0),
            ),
      );
      setState(() {
        _drag = MarqueeDrag(
          pointer: event.pointer,
          shapeKind: widget.shapeKind,
          // Nothing to stash for the verbs that never touch the region: the
          // drag leaves it alone, so a cancel has nothing to put back.
          before: folds ? _regionStanding : null,
          at: canvasPoint,
          guides: widget.guides ?? CutGuides(),
          zoom: _viewport.zoom,
          combine: folds ? _foldModeNow() : null,
          addAtThePress: ToolModifier.addToSelection.isHeld,
          byTouch: byTouch,
          line: widget.shiftLine,
        );
      });
    }
    _notifyDragActive(true);
    _syncAnts();
  }

  /// R17-U 핸들 상시: with the always-on box (Move tool), grabbing a
  /// HANDLE — a grip, the cross, a point of its quad or its grid — or the
  /// stage outside it promotes the implicit box into a real session on the
  /// spot — the lift happens here, at the first interaction.
  ///
  /// Null when the press was refused (the lift failed); otherwise the
  /// session now open (the one already open, or the one this press opened)
  /// and — TP4 — whether the press landed inside the box the Move tool is
  /// DRAWING even though no session is open yet, which is a grab, whatever
  /// the selection's own outline says (유저: "변형툴 내부 사각형 안이라면
  /// 언제든 작동하도록").
  ({TransformBox? box, bool insideImplicitBox})? _pressOnImplicitBox(
    PointerDownEvent event,
  ) {
    // R26 #13: with NO selection the always-on box frames the WHOLE
    // picture — grabbing one of its handles opens the session on the
    // implicit whole-canvas shape.
    final resting = _mayLift ? _restingBox() : null;
    if (resting == null) {
      return (box: _box, insideImplicitBox: false);
    }
    final (region: implicitRegion, box: candidate) = resting;
    // The box already on screen, asked before it is open: a press on a
    // handle — a grip, the cross, a point of its quad or its grid — or
    // outside it makes it the open one, anything else leaves it unopened.
    //
    // ↩️「A box that is not open has no warp, so nothing but its handles」:
    // a grid point was not there to press until something else had opened
    // the box (F-586).
    final grab = _onScreen(candidate).grabAt(event.localPosition);
    final inside =
        grab is HandleGrab && grab.handle == TransformHandle.inside;
    if (grab == null || inside) {
      // Inside/miss: fall through to the ordinary move-drag flow — but
      // remember WHICH (TP4). "Inside" is the box the user can see, and
      // the box is the promise: 유저 확정 (변형툴 라운드 ④) already said
      // 사각형(박스)을 잡아야 해당 기능, while the flow below asked the
      // REGION instead. A lasso's box has corners the outline does not
      // fill, and pressing there did nothing at all.
      return (box: null, insideImplicitBox: inside);
    }
    if (_region == null) {
      setState(
        // The implicit region IS the whole-canvas shape on this branch
        // (`_region` is null), so it is one polygon.
        () => _adoptImplicitWholePictureShape(implicitRegion.singleShape!),
      );
    }
    if (!_ensureLifted(implicitRegion, into: candidate)) {
      setState(_clearFailedImplicitShape);
      _syncAnts();
      return null;
    }
    setState(() {
      _box = candidate;
      _buildFloatSurfaces();
    });
    return (box: candidate, insideImplicitBox: false);
  }

  /// The MOVE tool drags the selected content; outside a REAL region it
  /// does nothing (R11-⑧). R26 #13 revises the no-selection half: with no
  /// region at all, a press inside the canvas targets the WHOLE picture
  /// through the implicit whole-canvas shape. False when the press was
  /// refused; true once the move drag is open.
  bool _beginMovePress(
    PointerDownEvent event,
    CanvasPoint canvasPoint, {
    required bool insideImplicitBox,
  }) {
    var targetShape = _region;
    if (targetShape == null) {
      // A press anywhere on the PASTEBOARD grabs the whole picture (PS
      // move grammar) — the implicit shape itself may be the tighter
      // ink bounds, which would make small drawings fiddly to grab.
      //
      // The pasteboard, not the canvas rect: the box this press opens
      // frames pasteboard ink now, and its HANDLES were already
      // grabbable out there (BoxOnScreen.grabAt has no such
      // gate), so a canvas-only gate meant the drawing you could see
      // framed was one you could not grab by pressing on it.
      final onStage = _wall.containsPoint(
        x: canvasPoint.x,
        y: canvasPoint.y,
      );
      if (!_mayLift || !onStage) {
        return false;
      }
      setState(() {
        targetShape = _adoptImplicitWholePictureShape(_wholeCanvasShape());
      });
    } else if (!targetShape.containsPoint(canvasPoint) &&
        !insideImplicitBox) {
      // TP4: inside the drawn box counts as a grab. What MOVES is still
      // the region's own pixels — the box widened the door, not the
      // thing being carried through it.
      return false;
    }
    final liftShape = targetShape;
    // The box the lift rides. An open box takes every press
    // ([_pressOnImplicitBox]), so none is open here: the press opens one
    // framing the shape.
    final box = liftShape == null ? null : _boxOver(liftShape);
    // R14-④/R19 pixel model: the shape's PIXELS are the content — the
    // first gesture on a selection (or on a confirmed landing) lifts
    // them fresh from the current raster.
    if (liftShape == null ||
        box == null ||
        !_mayLift ||
        !_ensureLifted(liftShape, into: box)) {
      setState(_clearFailedImplicitShape);
      _syncAnts();
      return false;
    }
    setState(() {
      // 🚨★★★**AN INSIDE GRAB IS A TRANSFORM WHOSE ONLY VALUE IS tx/ty.**
      // ↩️It used to be a second mechanism — the drag moved the lifted
      // stamp and the region while the affine sat at zero — so the panel's
      // X/Y never budged (유저 2026-09-22) and a confirm over a frame range
      // had only a displacement to hand the other cels. One box, one set of
      // numbers, and 「선택을 하던 안하던 … 다른 법 안두는게 절대규칙」.
      //
      // ⚠️Opening it here rather than refusing: with the Move tool the box
      // is already on screen (R17-U), so this is the moment the numbers
      // behind it start existing, not a new thing appearing.
      _box = box;
      final affine = box.affine;
      // ⚠️AFTER the box exists: an inside grab that opened it steps back
      // to the box as it opened, which is what the user sees.
      _pushTransformStep();
      _drag = MoveDrag(
        pointer: event.pointer,
        txAtStart: affine.tx,
        tyAtStart: affine.ty,
        byTouch: event.kind == PointerDeviceKind.touch,
      );
      _buildFloatSurfaces();
    });
    return true;
  }

  void _beginTransformDrag(
    TransformBox box,
    PointerDownEvent event,
    CanvasPoint canvasPoint,
  ) {
    final openTransform = box.affine;
    // ONE press order for every mode ([BoxOnScreen.grabAt]): the warp's own
    // points are handles like the rest, the inside is the outline drawn,
    // and outside it is the turn.
    //
    // ↩️퍼스 and 메쉬 asked their points here first, each with a press law
    // of its own: 메쉬 ended a press off every point (no move, no turn), and
    // 퍼스 called the gap between a pulled quad and the affine box a miss —
    // while inside the quad grown past that box was the turn (F-412).
    final grab = _onScreen(box).grabAt(event.localPosition);
    if (grab is WarpPointGrab) {
      // 퍼스: the four corners move freely — no modifier, because the MODE
      // is the door now (the Ctrl+corner gesture this replaces could not
      // be reached at all on a tablet). 메쉬: the control points ARE the
      // handles.
      final offsets = _mode == TransformMode.mesh
          ? box.warp.mesh
          : box.warp.corners;
      _startTransformDrag(
        WarpPointDrag(
          pointer: event.pointer,
          startPointer: canvasPoint,
          points: [grab.index],
          startOffsets: List.of(offsets ?? const []),
        ),
      );
      return;
    }
    if (grab is! HandleGrab) {
      return;
    }
    final handle = grab.handle;
    // 🚨F-42 (유저 2026-08-29): 「오른쪽 중앙 조절시 **상하가 안바뀌게
    // 스냅되있는데 스냅해제. 자유롭게 바뀌게**」.
    //
    // ⛔IT WAS NEVER A SNAP — it was geometry. The edge handle drove an
    // affine one-axis SCALE, and a scale cannot move a point along the
    // axis it does not scale, so dragging the right handle up did
    // nothing however far the hand went. 유저 chose (F-42-Q1) to make the
    // handle carry the edge's two QUAD corners instead: in 퍼스 the box
    // is a quad and its edge is a pair of points, so this is the handle
    // finally meaning what the mode does.
    //
    // ⚠️The accepted cost: 「stretch one axis」 is no longer this handle's
    // job in 퍼스. It is two corners dragged together, which is the same
    // move with the same result and one more gesture.
    final edgePair = _mode == TransformMode.perspective
        ? BoxOnScreen.edgeCornerPair(handle)
        : null;
    if (edgePair != null && floatWarp.placedCorners != null) {
      _startTransformDrag(
        WarpPointDrag(
          pointer: event.pointer,
          startPointer: canvasPoint,
          points: edgePair,
          startOffsets: List.of(box.warp.corners ?? const []),
        ),
      );
      return;
    }
    _startTransformDrag(
      BoxHandleDrag(
        pointer: event.pointer,
        startPointer: canvasPoint,
        handle: handle,
        start: openTransform,
        // Only a rotation reads it, and it needs the angle the press
        // was at so the first move is a delta rather than a jump.
        modifierHeld: _scaleModifierHeld,
        lastAngle: handle == TransformHandle.rotate
            ? TransformBoxLaw.angleAbout(
                _turnCentreOf(openTransform),
                canvasPoint,
              )
            : 0,
      ),
    );
    return;
  }

  /// Begins a drag on the open box: the STEP first, then the drag.
  ///
  /// ⛔One place, because all four branches above already said the same
  /// three lines and the step has to be taken before the drag can move
  /// anything. A branch that forgot it would be a gesture the user could
  /// not take back, and nothing else would notice.
  ///
  /// A drag of the warp's own points takes them in hand at the press, and
  /// says so at once: the tool settings' list goes to the point pressed
  /// before it has moved ([BoxWarp.inHand]).
  void _startTransformDrag(TransformDrag drag) {
    _pushTransformStep();
    setState(() {
      _drag = drag;
      if (drag is WarpPointDrag) {
        _box?.warp.inHand = drag.points;
      }
    });
    _notifyDragActive(true);
    _publishTransformValues();
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final drag = _drag;
    if (drag == null || event.pointer != drag.pointer) {
      return;
    }
    switch (drag) {
      case VertexTapDrag():
        // Nothing follows the pointer: the vertex was aimed on the way
        // down and only the release decides whether it lands.
        return;
      case MarqueeDrag():
        _traceMarquee(drag, event);
      case MoveDrag():
        setState(() {
          drag.screenDelta += event.delta;
          // ⚠️The rounding is [_moveCanvasDelta]'s and it is the whole of
          // 유저's 「캔버스쪽 직접 손으로 끌어서 이동하는거는 소수점은
          // 이동안되게. 즉 스냅. 15다음이 15.2 이런식말고 16되도록」 — the
          // TOTAL is rounded, not each step, so a slow drag cannot drift.
          // ⛔Typed values are not rounded: 「확대축소는 소수점 이동해도
          // 되는데」 splits by ENTRANCE, not by a mode.
          final moved = _moveCanvasDelta;
          final box = _box;
          if (box != null) {
            box.affine = box.affine.copyWith(
              tx: drag.txAtStart + moved.x,
              ty: drag.tyAtStart + moved.y,
            );
          }
        });
        _publishTransformValues();
        // ↩️「⛔A PURE TRANSLATION DOES NOT RESAMPLE. `transformStampDab`
        // carries it by moving the stamp's centre, so scheduling here
        // would decode the same megabyte image once per pointer move for
        // a picture that has not changed a pixel」 — said HERE alone, so a
        // drag inside a box already open, and a typed X/Y, uploaded it
        // anyway. The preview says it for every road a move takes now
        // (`FloatResamplePreview`, a-drag-in-an-open-box-resamples-a-move).
        _scheduleResamples();
      case TransformDrag():
        _updateTransformDrag(drag, [
          for (final point in PenPath.eventsOf(event))
            _toCanvas(point.localPosition),
        ]);
    }
  }

  /// A lasso traces every point the OS saw ([PenPath]), each its own step;
  /// a box and a line end where the newest is.
  void _traceMarquee(MarqueeDrag drag, PointerMoveEvent event) {
    PenPath.eventsOf(event).forEach(_marqueeStep(drag));
    _tellTheLine();
    // In the picture, it is drawn in no frame of the app's.
    if (!_isInThePicture(_outlinesBeingDrawn())) {
      setState(() {});
    }
    if (widget.tool == CanvasSelectionTool.drawShape) {
      widget.onDrawShapeDragged?.call(
        drawnCopiesOf(drag.path(), _guideCarries),
      );
    }
  }

  /// Whether the canvas's picture draws what the hand does, [outlines] its
  /// own: all but the one outline a guide's copies make between them
  /// ([linesInHand]).
  bool _isInThePicture(List<OutlineInHand> outlines) =>
      _lineIsInThePicture && outlines.length < 2;

  /// Tells the canvas's picture the line in the hand as it is now
  /// ([PictureUpView.line]).
  void _tellTheLine() {
    final outlines = _outlinesBeingDrawn();
    _clock?.line.isNow(
      linesInHand(
        outlines: outlines,
        openTrails: _openTrails(outlines),
        trailCarries: _guideCarries,
        cursor: switch (_tapsVertices ? _cursor.value : null) {
          null => null,
          final at => _toCanvas(at),
        },
      ),
    );
  }

  /// The rubber band goes to the cursor ([_cursor]).
  void _theBandFollows() {
    if (_tapsVertices && (widget.selectionCommands?.hasOpenPolygon ?? false)) {
      _tellTheLine();
    }
  }

  void _theAntsMarch() =>
      _clock?.line.marchesTo(_ants.value * antsDashes.period);

  /// The ants of the selection the outline let go of made are up: it goes —
  /// with them, in the app's frame; from the canvas's picture once they are
  /// seen, which is shown ahead of that frame.
  void _antsAreUp() {
    final made = _letGoOf?.made;
    if (made == null || !widget.antsTold.isUp(made)) {
      return;
    }
    bool still() => mounted && identical(_letGoOf?.made, made);
    void goes() {
      setState(() => _letGoOf = null);
      _tellTheLine();
    }

    if (_lineIsInThePicture) {
      BeneathTheWindow.onceShown(still, goes);
    } else {
      goes();
    }
  }

  /// One point the OS saw, one step of [drag] — a move's and the lift's
  /// alike.
  void Function(PointerEvent point) _marqueeStep(MarqueeDrag drag) =>
      (point) => drag
        ..screenTravel += point.delta.distance
        ..update(
          _toCanvas(point.localPosition),
          drawnAs: _shapeDrawnAsNow,
          shift: _constrainHeld,
        );

  /// Every branch below mutates the open warp, and every one of them must
  /// then ask the preview to catch up. Wrapping rather than sprinkling the
  /// call through five early returns is the difference between "the mesh
  /// preview stopped updating" being impossible and being a future bug.
  ///
  /// [pointers] are every point the OS saw of the move ([PenPath]), one
  /// step each: a turn counts its windings ([TransformBoxLaw.turn]), and a
  /// stall that merged three quarters round into one move read a quarter
  /// back (card every-path-takes-every-point-the-os-saw ⓐ⑥).
  void _updateTransformDrag(
    TransformDrag drag,
    Iterable<CanvasPoint> pointers,
  ) {
    for (final pointer in pointers) {
      _updateTransformDragGeometry(drag, pointer);
    }
    _scheduleResamples();
  }

  void _updateTransformDragGeometry(TransformDrag drag, CanvasPoint pointer) {
    final box = _box;
    if (box == null) {
      // The box closed under the drag (Escape mid-gesture). The contact is
      // still down and its release still lowers the drag flags, but there
      // is nothing left to move — see [_clearTransform], which used to say
      // this by nulling this drag's fields from outside it.
      return;
    }
    switch (drag) {
      case WarpPointDrag():
        _dragWarpPoints(drag, box, pointer);
      case BoxHandleDrag():
        _dragBoxHandle(drag, box, pointer);
    }
    // ⚠️AFTER the branch: the re-base inside it reads the previous value.
    drag.lastPointer = pointer;
  }

  /// A control point drag — one corner in 퍼스, one grid point in 메쉬.
  ///
  /// The pointer is pulled back through the affine before it becomes a
  /// displacement, so a point dragged on a rotated box moves the way the
  /// hand did rather than along the box's own axes.
  void _dragWarpPoints(
    WarpPointDrag drag,
    TransformBox box,
    CanvasPoint pointer,
  ) {
    final dragPoints = drag.points;
    final startOffsets = drag.startOffsets;
    final affine = box.affine;
    final from = affine.applyInverse(drag.startPointer);
    final to = affine.applyInverse(_movedPointer(drag, pointer));
    final dx = to.x - from.x;
    final dy = to.y - from.y;
    // ONE displacement, applied to every point the drag carries: an edge
    // handle moves its two corners by the same vector, so the edge stays
    // straight and its length is preserved unless a corner is dragged
    // afterwards.
    final moved = [
      for (var i = 0; i < startOffsets.length; i += 1)
        if (dragPoints.contains(i))
          CanvasPoint(
            x: startOffsets[i].x + dx,
            y: startOffsets[i].y + dy,
          )
        else
          startOffsets[i],
    ];
    setState(() {
      if (_mode == TransformMode.mesh) {
        box.warp.mesh = moved;
      } else {
        box.warp.corners = moved;
      }
    });
    // ↩️It left through [_syncAnts], whose ping rebuilds the whole settings
    // panel — once a pointer move, while the box's own grips said their
    // numbers alone ([_dragBoxHandle]). The points have numbers of their
    // own to say now (F-586), and say them as the grips do (F-164: 「패널
    // 리빌드하지말고 글자만 바꾸게」); the release is what pings.
    _publishTransformValues();
  }

  /// [pointer] for a drag of [drag]'s that MOVES something — the inside, the
  /// anchor, a warp point: kept to one way from where it went down while
  /// Shift is held (I-136, [TransformBoxLaw.oneWayFrom]).
  CanvasPoint _movedPointer(TransformDrag drag, CanvasPoint pointer) =>
      _constrainHeld
      ? TransformBoxLaw.oneWayFrom(drag.startPointer, pointer)
      : pointer;

  void _dragBoxHandle(
    BoxHandleDrag drag,
    TransformBox box,
    CanvasPoint pointer,
  ) {
    final start = drag.start;
    switch (drag.handle) {
      case TransformHandle.inside:
        // A hand on the canvas moves in whole pixels, as the drag that
        // opened this box did ([TransformBoxLaw.wholePixels]) — kept to
        // one way while Shift is held, as it is (I-136).
        final to = _movedPointer(drag, pointer);
        final moved = TransformBoxLaw.wholePixels(
          CanvasPoint(
            x: to.x - drag.startPointer.x,
            y: to.y - drag.startPointer.y,
          ),
        );
        setState(() {
          box.affine = start.copyWith(
            tx: start.tx + moved.x,
            ty: start.ty + moved.y,
          );
        });
      case TransformHandle.anchor:
        // 🚨★★★**THE ANCHOR MOVES BY THE SAME DELTA LAW AS EVERY OTHER
        // HANDLE** (F-127): it travels exactly as far as the hand has
        // since the press, so a press that lands 15px off centre does not
        // snap the cross under the pen.
        //
        // ⛔NOTHING CLAMPS IT. 유저 2026-09-20 on the edit values as a
        // whole: 「그 과정에서 **그림이 바깥으로 나가던 뭐던 쓸데없어**.
        // 그건 유저가 그렇게 하고싶지않으면 **생각해서 할일**이야」 — and
        // the anchor is an edit value like any other.
        final to = _movedPointer(drag, pointer);
        setState(() {
          box.affine = start.copyWith(
            anchorX: start.anchorX + to.x - drag.startPointer.x,
            anchorY: start.anchorY + to.y - drag.startPointer.y,
          );
        });
      case TransformHandle.rotate:
        // Every box turns by the one turn law ([TransformBoxLaw.turn]):
        // wrapped deltas, canvas-space angles.
        final current = box.affine;
        final step = TransformBoxLaw.turn(
          centre: _turnCentreOf(current),
          pointer: pointer,
          lastAngle: drag.lastAngle,
        );
        drag.lastAngle = step.angle;
        setState(() {
          box.affine = current.copyWith(
            rotationDegrees: current.rotationDegrees + step.turned,
          );
        });
      case TransformHandle.topLeft:
      case TransformHandle.topRight:
      case TransformHandle.bottomRight:
      case TransformHandle.bottomLeft:
      case TransformHandle.topEdge:
      case TransformHandle.rightEdge:
      case TransformHandle.bottomEdge:
      case TransformHandle.leftEdge:
        // 🚨F-127 (유저 2026-09-13): 「펜만 … 꼭짓점 클릭시작하면 그 순간
        // 변형이 커진다거나? … 마우스는 그냥 클릭해도 클릭한다고 변형이
        // 바뀌지 않는데」. The handle used to be put UNDER the pointer, so a
        // press anywhere in the 16px grab radius jumped it there on the first
        // move — and a pen always moves. The inside drag and the rotation
        // were already deltas; the scale handles are too now.
        //
        // 🚨★★★**A MODIFIER THAT ARRIVES MID-DRAG RE-BASES, IT DOES NOT
        // RESET.** 유저 2026-09-22: 「확대/축소 중 수정자 들어오면 **위치값
        // 이나 확대축소 이런거 초기화같은거 하지말고** 해당 상황에서 수정자
        // 적용해서 **다음부터 적용**되도록」. The solve runs from the press
        // every move, so a changed anchor would re-solve the whole drag and
        // jump the picture. Moving the press to HERE keeps every number and
        // changes only what the next movement does.
        final held = _scaleModifierHeld;
        if (held != drag.modifierHeld) {
          drag
            ..modifierHeld = held
            ..start = box.affine
            ..startPointer = drag.lastPointer;
        }
        final from = drag.start;
        final grabbed = handleLocal(
          drag.handle,
          box.baseWidth,
          box.baseHeight,
        )!;
        // Which point stays put comes from [_scaleModifierHeld] and nothing
        // else: the box's centre by default, the opposite handle while the
        // modifier is held ([TransformBoxLaw.scaled]). The tablet is why the
        // modifier has two entrances — the pen is already on the handle, so
        // "hold Alt" there means a second hand on the glass, and that hand
        // IS the entrance.
        setState(
          () => box.affine = TransformBoxLaw.scaled(
            from,
            grabbed,
            TransformBoxLaw.pressDisplaced(
              from,
              grabbed,
              drag.startPointer,
              pointer,
            ),
            aboutCentre: !held,
            uniform: widget.transformOptions.isUniform,
          ),
        );
    }
    _publishTransformValues();
  }

  /// The TURN's fixed point: the anchor ([SelectionAffine.anchorCanvas]),
  /// which a turn leaves where it is.
  ///
  /// 🚨It was the BOX CENTRE (`apply(pivot)`) until 2026-09-25: right while
  /// the box turned about its centre, wrong from the day it turned about the
  /// anchor (09-20). The centre orbits the anchor, so each move read the
  /// hand against a centre the last move had carried off — the box lagged
  /// the hand, and a hand held still kept turning it (유저: 「십자 앵커 위치
  /// 바꾸고 사각형 바깥 조작해서 회전시킬때 아직도 전위치랑 현위치랑
  /// 순간이동」). Measured: a still pen turned it 2.3°.
  CanvasPoint _turnCentreOf(SelectionAffine affine) => affine.anchorCanvas;

  void _handlePointerUp(PointerUpEvent event) {
    final drag = _drag;
    if (drag == null || event.pointer != drag.pointer) {
      return;
    }
    // A release is the COMMIT half of [SelectionDrag]'s lifecycle, so the
    // end below is not a cancel — a finished marquee keeps what it folded
    // in rather than having its BEFORE region put back.
    switch (drag) {
      case MarqueeDrag():
        // The points the OS merged into the lift are the trace's last
        // stretch; the lift's own point is where the hand left, as it was
        // — a stroke's lift reads them the same (`BrushEditPress`).
        final lift = PenPath.eventsOf(event);
        lift.take(lift.length - 1).forEach(_marqueeStep(drag));
        _finishMarquee(drag, liftedAt: _toCanvas(event.localPosition));
      case MoveDrag():
      case TransformDrag():
        // The session stays open across drags; Enter/Escape close it.
        //
        // ↩️A move used to LAND here — it walked the stamp and the region
        // over by the drag's delta on every release. The affine holds the
        // move now, so a release has nothing of its own to do and the two
        // drags end the same way, which is the point.
        break;
      case VertexTapDrag():
        _placeVertex(drag);
    }
    setState(() => _endDrag(cancelled: false, notify: true));
    _syncAnts();
  }

  /// A polygon tap has come off: close the trace if it aimed at the first
  /// vertex, otherwise extend it.
  void _placeVertex(VertexTapDrag drag) {
    final commands = widget.selectionCommands;
    final down = drag.tapStart;
    if (commands == null) {
      return;
    }
    final tapped = _toCanvas(down);
    final points = commands.polygonPoints;
    if (points.isNotEmpty && _aimsAtCloseTarget(down, points.first)) {
      // TS6: the ring is on offer from the FIRST vertex, so a tap on it
      // always ends the trace — closing it when three points enclose
      // something, and otherwise just abandoning it (유저: "1점상태나
      // 2점상태든 불가능할땐 그냥 취소시켜버리면 되잖아. 클튜도 그렇게해").
      //
      // That is what lets the ring appear immediately without promising a
      // tap that would do nothing: the promise is "this ends here", and it
      // is kept at every count.
      if (commands.canClosePolygon) {
        _closeOpenPolygon();
      } else {
        commands.abandonPolygon();
        _syncAnts();
      }
      return;
    }
    if (points.isEmpty) {
      // Starting a fresh outline, like the first press of a marquee drag.
      _noSessionUnderANewOutline();
    }
    // The first vertex is where the outline begins, so the chord is read
    // at it (I-110-Q1) — a tap's press and its lift are one moment.
    commands.addPolygonPoint(
      tapped,
      combine: _toolFolds ? _foldModeNow() : null,
      foldsWithAdd: _toolFolds && ToolModifier.addToSelection.isHeld,
    );
  }

  /// Closes an open polygon trace: the outline goes wherever this verb
  /// puts outlines, and the trace is over either way. False when there was
  /// nothing open — the confirm that asked then means what it usually
  /// means.
  ///
  /// Fewer than three vertices encloses nothing, so a confirm there ends
  /// the trace without committing anything rather than leaving it up.
  bool _closeOpenPolygon() {
    final commands = widget.selectionCommands;
    if (commands == null || !commands.hasOpenPolygon) {
      return false;
    }
    final combine = _foldedAtTheLift(
      commands.polygonCombine,
      withAdd: commands.polygonFoldsWithAdd,
    );
    final drawn = commands.takePolygonShape();
    if (drawn != null) {
      _commitDrawnOutline(
        drawn,
        from: (at: drawn.points.first, box: null),
        before: _regionStanding,
        combine: combine,
      );
    }
    _syncAnts();
    return true;
  }

  /// Whether a tap at [local] (screen space) lands on the close ring drawn
  /// over [first].
  ///
  /// Screen space, matching the ring: the target must be the same size to
  /// the hand at every zoom, and it is drawn at a fixed screen radius.
  bool _aimsAtCloseTarget(Offset local, CanvasPoint first) {
    final mapped = _viewport.canvasToViewport(first);
    final dx = local.dx - mapped.x;
    final dy = local.dy - mapped.y;
    return dx * dx + dy * dy <=
        SelectionAntsPainter.closeTargetRadius *
            SelectionAntsPainter.closeTargetRadius;
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _drag?.pointer) {
      return;
    }
    setState(() => _endDrag(cancelled: true, notify: true));
    _syncAnts();
  }

  /// [handle], for as long as this layer is in the tree.
  ///
  /// 🚨A POINTER GOES ON REPORTING TO THE LAYER ITS DOWN WAS HIT-TESTED ON,
  /// MOUNTED OR NOT. A change of tool takes this layer away, and one can
  /// come while a button is still down on it: a mapped button held for the
  /// eyedropper (F-299 — the press itself is what changes the tool), or a
  /// tool key pressed in the middle of a drag. The rest of that pointer's
  /// moves and its lift still arrive here, at a layer that has landed what
  /// it held and let go of everything ([dispose]); it reads nothing of
  /// them. ↩️It wrote the cursor's notifier after it was disposed, and
  /// would have rebuilt a defunct element for a drag still in hand.
  ///
  /// ⚠️Moves, lifts and cancels only: a DOWN and a hover are hit-tested
  /// afresh, so neither can reach a layer that is gone.
  void Function(E event) _whileMounted<E extends PointerEvent>(
    void Function(E event) handle,
  ) => (event) {
    if (mounted) {
      handle(event);
    }
  };

  /// Ends the live drag — dropping the object IS the end ([SelectionDrag]),
  /// so nothing here clears per-mode fields.
  ///
  /// NOT the committed selection, and NOT an open Ctrl+T session: its float
  /// persists between handle drags, and R16-①'s move SESSION survives the
  /// gesture (the float keeps rendering at its pending position until the
  /// user confirms).
  ///
  /// ⛔[cancelled] is the OTHER half of the lifecycle, and exactly one of
  /// the two closes a drag. A CANCELLED marquee leaves the region exactly
  /// as the drag found it; a finished one keeps what the release folded in.
  /// This used to be one path that read a stash [_finishMarquee] had
  /// emptied on its way past — the same fact in two places, and only the
  /// order of two calls kept them agreeing.
  void _endDrag({required bool cancelled, required bool notify}) {
    final drag = _drag;
    // Leaving a handle drag widens the preview back to the whole rect:
    // the clip is a drag-time measure, and at rest the box has to be
    // correct wherever the user looks next. It is also what lets the
    // commit reuse this buffer instead of computing a second one.
    final wasTransformDrag = drag is TransformDrag;
    if (cancelled && drag is MarqueeDrag) {
      final before = drag.before;
      if (before != null && _isOnTheStage(before)) {
        _setRegion(before);
      }
    }
    if (cancelled &&
        drag is MarqueeDrag &&
        widget.tool == CanvasSelectionTool.drawShape) {
      widget.onDrawShapeDragged?.call(null);
    }
    _drag = null;
    if (wasTransformDrag && _transform != null) {
      _scheduleResamples();
    }
    if (notify && drag != null) {
      _notifyDragActive(false);
    }
    // The stage a press took is let go of with its drag.
    if (widget.stage != null && _box == null) {
      _shape = _channelShape;
    }
  }

  /// Whether the tool in hand folds what it traces into the region — the
  /// select tool alone; the others hand their outline on and leave the
  /// region as they found it.
  bool get _toolFolds => widget.tool == CanvasSelectionTool.select;

  /// The mode an outline begun now folds under (R26 #16): the tool
  /// setting, unless the PS/CSP modifier chord overrides it for this one
  /// outline — [ToolModifier.addToSelection]'s key adds (Shift),
  /// [ToolModifier.subtractFromSelection]'s subtracts (Alt), both
  /// intersect (F-714-Q4 a: their rows' keys).
  ///
  /// 🗣️READ WHERE THE OUTLINE BEGINS — a drag's press, a polygon's first
  /// vertex (I-110-Q1, 유저 2026-10-20: 「누른 시점으로 가른다」): a Shift
  /// pressed while a lasso runs is its 45° lock ([MarqueeDrag.update]), as
  /// a stroke's is. ↩️It was read at the RELEASE, for changing one's mind
  /// mid-drag, until the lasso's Shift came to lock the trace. The subtract
  /// is read again as the hand comes up ([_foldedAtTheLift], F-714-Q2 a).
  SelectionCombineMode _foldModeNow() {
    final add = ToolModifier.addToSelection.isHeld;
    final subtract = ToolModifier.subtractFromSelection.isHeld;
    if (add && subtract) {
      return SelectionCombineMode.intersect;
    }
    if (add) {
      return SelectionCombineMode.add;
    }
    if (subtract) {
      return SelectionCombineMode.subtract;
    }
    return _toolsFoldMode;
  }

  /// The mode an outline folds under as the hand comes up: [begun], read
  /// where it began ([_foldModeNow]) — but with the subtract held now, a
  /// subtract, or an intersect where [begun] took the add ([withAdd]).
  /// Null stays null: the verbs that fold nothing.
  ///
  /// 🗣️F-714-Q2 a (유저 2026-12-16, 「손을 뗄 때 Alt 가 눌려 있으면
  /// 빼기」): an Alt held before the press is the hold's — the eyedropper,
  /// or TVPaint's pan (-Q1 b) — so the subtract is reached by an Alt
  /// pressed after the outline began, read as the hand comes up, as the
  /// transform's far corner and the shape's centre read theirs while they
  /// are held. ↩️Alt was read where the outline began alone (I-110-Q1).
  SelectionCombineMode? _foldedAtTheLift(
    SelectionCombineMode? begun, {
    required bool withAdd,
  }) {
    if (begun == null || !ToolModifier.subtractFromSelection.isHeld) {
      return begun;
    }
    return withAdd
        ? SelectionCombineMode.intersect
        : SelectionCombineMode.subtract;
  }

  /// The tool setting's mode, which no chord has overridden.
  SelectionCombineMode get _toolsFoldMode =>
      widget.combineMode?.call() ?? SelectionCombineMode.defaultMode;

  void _finishMarquee(MarqueeDrag drag, {required CanvasPoint liftedAt}) {
    drag.lift();
    if (widget.tool == CanvasSelectionTool.drawShape) {
      StrokeByTheSpan.lifted();
      // The one verb that takes the PATH: a line has no outline to commit,
      // and what the drag traced is drawn rather than folded into anything.
      final path = drag.path();
      final commands = widget.selectionCommands;
      if (path != null && commands != null && _turnsAfter(drag)) {
        // 🗣️I-190-Q5: it waits for its angle, shown as the drag left it.
        commands.holdTurningShape(
          TurningShape(path, hand: liftedAt, carries: _guideCarries),
        );
        return;
      }
      final copies = drawnCopiesOf(path, _guideCarries);
      if (copies != null) {
        widget.onDrawShape?.call(copies);
      } else {
        widget.onDrawShapeDragged?.call(null);
      }
      return;
    }
    _commitDrawnOutline(
      drag.shape(),
      from: (at: drag.start, box: drag.box),
      before: drag.before,
      combine: _foldedAtTheLift(
        drag.combine,
        withAdd: drag.foldsWithAdd,
      ),
    );
  }

  /// Whether [drag]'s shape waits for its angle once let go: 「확정 후 각도
  /// 조정」 on (I-190-Q5), and a shape dragged out as a box — a line has an
  /// angle already, and the hand's own paths are drawn where they went.
  bool _turnsAfter(MarqueeDrag drag) =>
      canvasShapeSpansABox(drag.shapeKind) && widget.shapeOptions().turnsAfter;

  /// The shape waiting for its angle turns to stand where the hand at
  /// [local] is on its middle — its outline here, its picture in the host
  /// ([CanvasSelectionLayer.onDrawShapeDragged]).
  void _turnTheShape(Offset local) {
    final commands = _whereAShapeWaits;
    if (commands == null) {
      return;
    }
    commands.turnTheShapeTo(_toCanvas(local));
    widget.onDrawShapeDragged?.call(commands.turningShape!.copies());
  }

  /// A press while a shape waits for its angle lays it, turned to where
  /// the press is — and is spent on that (「다음 누름에 확정」).
  bool _laysTheTurningShape(PointerDownEvent press) {
    final commands = _whereAShapeWaits;
    if (commands == null) {
      return false;
    }
    commands
      ..turnTheShapeTo(_toCanvas(press.localPosition))
      ..landTurningShape();
    return true;
  }

  /// The selection's commands, where a shape this tool drew waits for its
  /// angle (I-190-Q5) — null in another tool, or with none waiting.
  CanvasSelectionCommands? get _whereAShapeWaits {
    final commands = widget.selectionCommands;
    return widget.tool == CanvasSelectionTool.drawShape &&
            commands?.turningShape != null
        ? commands
        : null;
  }

  /// The host takes back the picture of a shape that waited and was let go
  /// of ([CanvasSelectionCommands.dropTurningShape]). After the frame, as
  /// [_takeBackTheDraggedShape]: a drop can come inside a build.
  void _takeBackTheTurnedShape() {
    final dragged = widget.onDrawShapeDragged;
    if (dragged == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => dragged(null));
  }

  /// A shape drag still running ends without a shape — its tool switched
  /// away, or this layer is going: the host takes back what it showed
  /// ([CanvasSelectionLayer.onDrawShapeDragged]). After the frame, for both
  /// come inside a build.
  void _takeBackTheDraggedShape() {
    if (_drag is! MarqueeDrag) {
      return;
    }
    final dragged = widget.onDrawShapeDragged;
    if (dragged == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => dragged(null));
  }

  /// Where every finished outline lands, whoever traced it — a marquee
  /// drag, a lasso, or a closed polygon. The tracing is the only part that
  /// differs between shapes; what a finished outline MEANS is the verb's.
  ///
  /// [combine] is the mode read where the outline began ([_foldModeNow]);
  /// a trace that began with none folds under the tool's own. [from] is where
  /// it was begun, and the box it was dragged out in, where it was
  /// ([MarqueeDrag.box]).
  void _commitDrawnOutline(
    CanvasSelectionShape? drawn, {
    required ({CanvasPoint at, Rect? box}) from,
    required CanvasSelectionRegion? before,
    required SelectionCombineMode? combine,
  }) {
    if (_takenByItsTool(drawn, from: from)) {
      return;
    }
    // R26 #16: the drawn polygon FOLDS into the region under the active
    // mode. A click (degenerate polygon) still deselects in 갱신 mode —
    // Photoshop's click-away — and is inert in the other three.
    //
    // One left on another stage is replaced by what is drawn, whatever the
    // mode: the two are in no one space to be folded in.
    final copies = _symmetryCopies(drawn);
    final beginsAnew =
        copies.isNotEmpty && before != null && !_isOnTheStage(before);
    final folded = CanvasSelectionRegion.combineCopies(
      beginsAnew ? null : before,
      copies,
      beginsAnew
          ? SelectionCombineMode.replace
          : combine ?? _toolsFoldMode,
    );
    if (identical(folded, before)) {
      // Nothing folded (a click in add/subtract/intersect, or with nothing
      // selected): no history — and no door either, so a selection kept
      // from a larger cut's wall is not cut by a click.
      return;
    }
    // 🚨THE STAGE DOOR (I-23): what lands is cut at the pasteboard wall —
    // marquee, ellipse and lasso on release, the polygon on its close.
    final after = folded?.clippedTo(_wall.rect);
    if (before == after) {
      // The wall left nothing to change (an 추가 wholly past it).
      return;
    }
    final outlines = _outlinesLetGoOf(drawn);
    // The change routes through ONE undoable step (R11-⑧: selecting is
    // an undoable action); without a history host it applies directly.
    final commit = widget.onShapeCommitted;
    if (commit != null) {
      commit(before, after);
    } else {
      applyCommittedRegion(after);
    }
    _letGoOf = switch (_region) {
      final made? when made != before => (outlines: outlines, made: made),
      _ => null,
    };
  }

  /// Hands [drawn] to a tool that takes an outline and selects nothing —
  /// answering whether the tool in hand is one.
  ///
  /// CUT and SHAPE FILL: the outline goes to the slot or to the paint, and
  /// the selection is left alone. 유저 확정: "잘라내기는 잘라내기만이야.
  /// 그러니 선택으로 남지 않아" — the same law reads for the shape fill, which
  /// fills what you drew rather than choosing it. So there is no combine
  /// mode to apply, no history entry to record for the region, and no
  /// stashed shape to consume.
  bool _takenByItsTool(
    CanvasSelectionShape? drawn, {
    required ({CanvasPoint at, Rect? box}) from,
  }) {
    void hand(OutlineDrawn? takes) {
      if (_outlineWithCopies(drawn) case final outline?) {
        takes?.call(outline, from.at);
      }
    }

    switch (widget.tool) {
      case CanvasSelectionTool.cut:
        hand(widget.onCutOutline);
      case CanvasSelectionTool.fillShape:
        hand(widget.onFillOutline);
      case CanvasSelectionTool.drawMask:
        if (drawn != null) {
          widget.onDrawMask?.call(drawn, from.box ?? _boundsOf(drawn));
        }
      case CanvasSelectionTool.select ||
          CanvasSelectionTool.move ||
          CanvasSelectionTool.drawShape:
        return false;
    }
    return true;
  }

  /// The outlines a hand let go of [drawn] with: the drag's, or a polygon's
  /// as its close makes it, with every copy the guide makes of it.
  List<OutlineInHand> _outlinesLetGoOf(CanvasSelectionShape? drawn) {
    if (_marqueeDrag != null) {
      return _outlinesBeingDrawn();
    }
    final wall = _wall.rect;
    return [
      for (final copy in _symmetryCopies(drawn)) ?OutlineInHand.of(copy, wall),
    ];
  }

  /// The outlines on screen not yet landed: the drag's, with every copy the
  /// guide makes of it — or the shape waiting for its angle (I-190-Q5),
  /// with the copies it was let go with. What the release will land: each
  /// cut at the wall by the law [_commitDrawnOutline]'s door cuts by (I-23).
  /// Or the one that landed last, till its ants are up ([_letGoOf]).
  List<OutlineInHand> _outlinesBeingDrawn() {
    final wall = _wall.rect;
    final drag = _marqueeDrag;
    if (drag != null) {
      return drag.outlines(wall: wall, carries: _guideCarries);
    }
    if (widget.selectionCommands?.turningShape case final turning?) {
      return [
        for (final copy in turning.copies())
          ?OutlineInHand.of(CanvasSelectionShape(copy.points), wall),
      ];
    }
    return switch (_letGoOf) {
      (:final outlines, :final made)
          when identical(made, _region) && _box == null =>
        outlines,
      _ => const [],
    };
  }

  /// What is drawn and closes no outline yet, [outlines] being those that
  /// do — the lasso's first points, the line's two ends, the polygon's
  /// vertices — with every copy the guide makes of it, the promise
  /// [_outlinesBeingDrawn] keep for an outline; the polygon's band rides
  /// each copy's carry to the cursor (a-polygon-being-tapped-shows-no-copies).
  List<List<CanvasPoint>> _openTrails(List<OutlineInHand> outlines) =>
      outlines.isNotEmpty
      ? const []
      : guideCopiesOf(
          _tapsVertices
              ? widget.selectionCommands?.polygonPoints ?? const []
              : _marqueeDrag?.openTrail ?? const [],
          _guideCarries,
        );

  /// Every copy a symmetry guide makes of a drawn outline, the original
  /// first — the SAME list the brush replicates a stroke over, from the
  /// same [symmetryTransforms]. Empty for a degenerate drag, which is what
  /// [CanvasSelectionRegion.combineCopies] reads as a click.
  ///
  /// A copy that lands entirely off the canvas is kept, not dropped: a
  /// selection may extend past the edge (the pasteboard is a real place),
  /// and dropping it would make the mirror silently asymmetric.
  ///
  /// ⚠️Past the pasteboard WALL is another matter (I-23): the stage door in
  /// [_commitDrawnOutline] cuts every copy there alike, and drops one with
  /// nothing inside — the wall is the edge of the world for a mirror's
  /// copy as much as for the drag that made it.
  List<CanvasSelectionShape> _symmetryCopies(CanvasSelectionShape? drawn) {
    if (drawn == null) {
      return const [];
    }
    return [
      for (final points in guideCopiesOf(drawn.points, _guideCarries))
        if (identical(points, drawn.points))
          drawn
        else
          CanvasSelectionShape(points),
    ];
  }

  /// [drawn] and every copy the symmetry guide makes of it as ONE region —
  /// what the area verbs act on, the cut lifting it and the shape fill
  /// painting it: where two copies overlap they are one place. Null for a
  /// degenerate drag.
  CanvasSelectionRegion? _outlineWithCopies(CanvasSelectionShape? drawn) =>
      CanvasSelectionRegion.unionOf([
        for (final copy in _symmetryCopies(drawn))
          CanvasSelectionRegion.shape(copy),
      ]);

  /// The carries this layer's guide makes its copies by
  /// ([guideCopiesOf], [drawnCopiesOf]) — the first the identity; none
  /// without a guide.
  /// None for a mask's: it is one outline ([CanvasSelectionLayer.onDrawMask]).
  List<GuideTransform> get _guideCarries => guideCarriesOf(
    widget.tool == CanvasSelectionTool.drawMask ? null : widget.guides,
  );

  static Rect _boundsOf(CanvasSelectionShape drawn) {
    final bounds = CanvasSelectionRegion.shape(drawn).selectedBounds;
    return Rect.fromLTRB(bounds.left, bounds.top, bounds.right, bounds.bottom);
  }

  /// Adopts a committed region — called by the selection history command
  /// on execute/undo/redo (and directly without a history host).
  void applyCommittedRegion(CanvasSelectionRegion? region) {
    if (!mounted) {
      return;
    }
    // A committed region change over a pending move confirms it first
    // (deselect, Ctrl+D, a new region from undo/redo — R16-①).
    _confirmMoveSession();
    setState(() {
      _setRegion(region);
      _letGoOfSession();
      if (region == null) {
        _clearTransform();
      }
    });
    _syncAnts();
  }

  /// Whether the active shape is TAPPED out vertex by vertex rather than
  /// dragged. The polygon is the only shape with no drag verb at all: a
  /// press places a point and the outline stays open until it is closed,
  /// which is why its trace has to outlive this widget (see
  /// [CanvasSelectionCommands.polygonPoints]).
  bool get _tapsVertices => switch (widget.shapeKind) {
    CanvasShapeKind.rect => false,
    CanvasShapeKind.ellipse => false,
    CanvasShapeKind.regularPolygon => false,
    CanvasShapeKind.lasso => false,
    CanvasShapeKind.polygon => true,
    CanvasShapeKind.line => false,
  };

  /// The region's axis-aligned bounds (box geometry for the transform
  /// chrome — R17-U always-on handles use it without opening a session).
  ///
  /// [CanvasSelectionRegion.selectedBounds], never the coverage superset:
  /// the box has to frame what the ants trace, so a 삭제 that cuts an edge
  /// band off the selection pulls the box in with it (유저 실기 ㉝).
  ({double width, double height, CanvasPoint center}) _regionBounds(
    CanvasSelectionRegion region,
  ) {
    final bounds = region.selectedBounds;
    return (
      width: math.max(bounds.right - bounds.left, 1),
      height: math.max(bounds.bottom - bounds.top, 1),
      center: CanvasPoint(
        x: (bounds.left + bounds.right) / 2,
        y: (bounds.top + bounds.bottom) / 2,
      ),
    );
  }

  /// The float's surface: the pending stamp's IMAGE materialized once, at
  /// the centre the stamp had then.
  ///
  /// Asked again for the same image, it answers with the same surface. A
  /// move changes the stamp's centre and not its pixels, and
  /// [_floatDrawCanvasOffset] carries the difference — so the float's
  /// tiles are made once per lift and pictured once. Every site that used
  /// to rebuild here (a second drag, Ctrl+T over a pending move, Escape
  /// out of it) was making new tile objects for the same pixels — the
  /// F-68 family's raw material, plus 651 ms to re-materialize a
  /// 2340×1654 cel scaled to the pasteboard. Only a different image
  /// builds: a fresh lift, or a warp folded into the stamp.
  BitmapSurface _buildFloatSurface(_Float float) {
    final pending = float.stamp;
    final existing = float.surface;
    if (existing != null && identical(pending.stamp, float.surfaceStamp)) {
      return existing;
    }
    // Recorded HERE so every build zeroes the drift by construction —
    // [_floatDrawCanvasOffset] measures from the place the surface was
    // actually materialized at, not from the lift, so a build mid-session
    // cannot leave an offset applied twice.
    float
      ..surfaceCentre = pending.center
      ..surfaceStamp = pending.stamp;
    return floatSurfaceOf(pending, _wall);
  }

  /// Every float's surface, built or kept ([_buildFloatSurface]).
  void _buildFloatSurfaces() {
    for (final float in _floats) {
      float.surface = _buildFloatSurface(float);
    }
  }

  /// Where the float is drawn relative to its own surface: the live drag
  /// offset, plus the drift its stamp has accumulated since the surface was
  /// built — in CANVAS space (TS1).
  ///
  /// A move used to rebuild the surface at the new centre, which is what
  /// made the confirm frame blank: the rebuilt tiles were new objects with
  /// no decoded images, so the held float could paint only the painter's
  /// four-tile budget of the day and 44% of a wide landing was simply
  /// absent. The surface's tiles are pictured ONCE now and a translation
  /// is a translation — which still saves the rebuild and its pictures,
  /// though no paint can come out blank any more (2026-09-17).
  ///
  /// The drag delta is measured on SCREEN and the drift on the canvas, so the
  /// two have to meet somewhere; they used to meet in screen space because
  /// the float wrapped widgets. It draws inside a viewport-transformed canvas
  /// now, so they meet here instead — and the drag delta comes back through
  /// the same mapping that carried it out, rotation and flip included.
  CanvasPoint _floatDrawCanvasOffset(_Float float) {
    // ⚠️Read off the AFFINE, not off the drag: the move lives there now,
    // so this is also what carries it between drags — the stamp no longer
    // moves and the drift below is zero until a warp folds into it.
    //
    // 🚨A box that only moves the float — 퍼스 or 메쉬 points moved by one
    // delta as much as a translation — moves it where its landing does
    // ([StampCarry.movedWholesale], the decision `through` lands it by).
    // ↩️Till 2026-11-26 only the affine's move was read here: a quad or a
    // grid moved whole drew the float where it stood and landed it moved
    // (공통's -Q5 lane, item 4).
    final affine = _transform;
    final at = float.stamp.center;
    final moved = _whereTheBoxMoves(float.stamp);
    final dragged = switch ((moved, affine)) {
      (final moved?, _) => CanvasPoint(x: moved.x - at.x, y: moved.y - at.y),
      (null, final affine?) => CanvasPoint(
        x: affine.appliedTx,
        y: affine.appliedTy,
      ),
      (null, null) => CanvasPoint(x: 0, y: 0),
    };
    final from = float.surfaceCentre;
    final picture = float.surfaceStamp;
    if (from == null || picture == null) {
      return dragged;
    }
    final to = moved ?? CanvasPoint(x: at.x + dragged.x, y: at.y + dragged.y);
    // 🚨WHERE IT LANDS, NOT WHERE THE NUMBERS SAY (a-drag-in-an-open-box-
    // resamples-a-move, 2026-10-16). A stamp lands at its centre rounded to
    // a whole top-left — the blend's own rounding ([BrushStampImage
    // .landingRect]) — and a typed X/Y may be a fraction. The surface was
    // built at that rounding of [from]; it is drawn at that rounding of
    // where the move takes the stamp, which is where the confirm lands it.
    return _landingMove(picture, from: from, to: to);
  }

  @override
  Widget build(BuildContext context) {
    final transform = _transform;
    final region = _region;
    final warpCorners = floatWarp.warpCorners;
    // With an open Ctrl+T session the ants show the TRANSFORMED region
    // and the box chrome renders around the transformed base box. An
    // open QUAD (R20-D2) maps the region through the homography instead.
    final displayShape = _displayShape(transform, region, warpCorners);
    // R17-U 핸들 상시: with the Move tool a selection shows its box
    // chrome even before any session opens (the box at rest —
    // [_restingBox]; grabbing a handle opens the session at that moment).
    // R26 #13: no selection = the box frames the WHOLE picture.
    //
    // 🗣️관제 2026-11-20 (card opening-a-transform-box-holds-the-ui-over-
    // half-a-second, ⓑ): the host's ink bounds asked ONCE a build, the box
    // at rest and the pill handed what it answered — each walks every cel
    // the box frames. ↩️Each asked its own.
    late final ink = widget.contentBoundsProvider?.call();
    final atRest = _restingBox(ink: () => ink);
    _tellTheBoxAtRest(atRest?.region);
    final chrome = _onScreen(
      _box ?? (_drag == null ? atRest?.box : null),
    ).transformChrome();
    // While a hold is up, whichever float is drawn is drawn ONLY over the
    // tiles the base cannot paint yet — screen space, because it wraps
    // the painters rather than living inside one of them, and both
    // painters apply the viewport themselves.
    // TS1: one description of what is floating, published for the composite
    // and used by the fallback painter below. Built here because this is
    // where every piece of it is already in scope.
    final floatPaints = [
      for (final float in _floats) (float, _floatPaint(float)),
    ];
    _publishFloats(floatPaints);
    // What no composite stands behind, this layer draws itself.
    final drawnHere = [
      for (final (float, paint) in floatPaints)
        if (float.showsOn == null && !paint.isEmpty) paint,
    ];
    return Listener(
      key: const ValueKey<String>('canvas-selection-layer'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _cursor.value = event.localPosition;
        _handlePointerDown(event);
      },
      // TS6: hover feeds the rubber band. It is the ONLY thing hover does
      // here, and it writes a notifier rather than state — see [_cursor].
      onPointerHover: (event) {
        _cursor.value = event.localPosition;
        _turnTheShape(event.localPosition);
      },
      onPointerMove: _whileMounted((event) {
        _cursor.value = event.localPosition;
        _handlePointerMove(event);
      }),
      onPointerUp: _whileMounted(_handlePointerUp),
      onPointerCancel: _whileMounted(_handlePointerCancel),
      child: Stack(
        children: [
          // 🚨TS1: the float's PIXELS are not in this Stack any more. They
          // are published to [SelectionFloatOverlay] and drawn by whoever
          // draws the active layer, at that layer's depth — so the layers
          // above it occlude the preview exactly as they occlude the
          // committed result, which is what a live stroke has always got.
          // Everything below here is CHROME and stays on top.
          //
          // The fallback for hosts with no composite (the conte, the
          // timesheet, the cut envelope, and the tests that mount this
          // layer alone) is the same description drawn here instead —
          // one painting code path, two mount points.
          if (drawnHere.isNotEmpty) _floatPreview(drawnHere, context),
          _antsLayer(
            _antsShape(displayShape, region, [
              for (final (_, paint) in floatPaints) paint,
            ]),
            chrome,
          ),
          // R16-①: the CONFIRM button — in the pill under the box
          // (↩️「while there is something to confirm」: F-585, below).
          //
          // ↩️**IT ASKED `_movePending` ALONE**, and that was the same
          // stale premise the ants carried: when it was written a box could
          // not outlive its float, so 「a float is pending」 and 「there is
          // an edit to land」 were one fact. 유저 확정 2026-09-17 split them
          // — a frame walk lets the float go and KEEPS the box — and from
          // then on the button vanished on a box that was still open.
          //
          // 🗣️유저 2026-09-18 (F-164): 「그리고 **확정버튼도 사라지는**
          // 문제」.
          //
          // ↩️Then it asked both, while a session could stand a line without
          // its box. It rides the box now ([_OpenBox]), so the box is the
          // whole answer.
          //
          // 🗣️F-585 (유저 2026-11-12): 「변형도구 아래 알약, 변형의 값이
          // 바껴야(변형시작해야) 뜨는데, 그냥 변형도구상태면 뜨도록. 대신 값이
          // 안바뀐상태면 확정/취소버튼 존재는 하되 비활성화」 — the pill
          // stands under the box the screen DRAWS, the Move tool's at rest
          // as much as an open one.
          // ↩️`_transform != null && displayShape != null`: it waited for
          // the box to open, under a box that was already drawn.
          if (chrome != null)
            // 🚨★★★**THE WAY OUT CANNOT LEAVE THE SCREEN.** The bar sat
            // 34px ABOVE the box's top-right, which was safe only while a
            // scale grew the box down and right — it anchors on the corner
            // that never moved. ①센터 기준 makes every scale grow the box
            // UPWARD, so the bar climbs off the top on the first drag and
            // 유저's 「확정/취소만 버튼」 becomes unreachable on a tablet,
            // which has no Enter key to fall back on.
            //
            // ⚠️Its own [Positioned.fill]: the pill is laid out against
            // the layer's SIZE, and this is the only child that needs it.
            Positioned.fill(child: _confirmPill(chrome, ink: () => ink)),
          if (_selectionPillUp(boxed: chrome != null) case final pill?)
            Positioned.fill(child: pill),
        ],
      ),
    );
  }

  /// The pill under the selection ([CanvasSelectionLayer.selectionPill])
  /// where it stands — under every tool, but where a box is drawn over the
  /// selection ([boxed]: the Move tool's at rest, or one open under any):
  /// that wears its own ([_confirmPill]).
  ///
  /// 🗣️the-selections-pill-stays-with-any-tool (유저 2026-12-25): 「그대로
  /// 반영. 변형도구등에서만 필요한 상황에서 알약 바뀌는식으로」. ↩️The Select
  /// tool's alone (I-165).
  ///
  /// A selection being made is not finished (I-165: 「선택이 완료된 상태에서」):
  /// the Select tool's outline under way has none till it is let go. An
  /// outline another tool draws changes no selection.
  Widget? _selectionPillUp({required bool boxed}) {
    final region = _region;
    final selecting =
        widget.tool == CanvasSelectionTool.select &&
        (_drag != null ||
            (widget.selectionCommands?.polygonPoints.isNotEmpty ?? false));
    return region == null || !_hasSelection || boxed || selecting
        ? null
        : widget.selectionPill?.call(region);
  }

  /// 좌우반전 / 상하반전 on the box's pill — the transform settings' two
  /// (F-527), pressed the same: [_flipTransform], under their keys; lit
  /// where [canEdit] — [_canEditTransform], asked once for the pill.
  Widget _flipButton({required bool horizontal, required bool canEdit}) =>
      AppIconButton(
        keyValue: horizontal
            ? 'selection-move-flip-horizontal'
            : 'selection-move-flip-vertical',
        shortcuts: [
          if (horizontal)
            EditorActionIds.transformFlipHorizontal
          else
            EditorActionIds.transformFlipVertical,
        ],
        tooltip: horizontal
            ? AppText.strings.trFlipHorizontal
            : AppText.strings.trFlipVertical,
        icon: flipGlyph(horizontal: horizontal),
        onPressed: canEdit
            ? () => _flipTransform(horizontal: horizontal)
            : null,
      );

  /// 확정 and 취소, side by side in the pill under the box.
  ///
  /// 🗣️유저 2026-09-22: 「상자밖은 기본은 회전에 **확정/취소만 버튼** 만들면
  /// 쉽겟고」 — a press outside the box turns it now, so the way out cannot
  /// be a press outside the box any more. The pair is 클튜's 確定/
  /// キャンセル, which 유저 handed over as the reference.
  ///
  /// ⛔Cancel is wired to [_cancelTransform], which is Escape's own verb —
  /// one law, two entrances. It is not a second way of ending a session.
  ///
  /// The box's ✓ is 적용 — [_applyTransform], the verb Enter and the tool
  /// settings button reach too (confirm-button: 「입구 하나」). ↩️It carried
  /// a branch of its own, and that is how Enter and this button came to
  /// answer the same box two ways.
  ///
  /// ⚠️Its ON state (`changed`) is 「this session has changes」 — the same
  /// fact the ants and the box already show in the session's red. The
  /// BUTTON says it the app's own way instead of wearing a colour of its
  /// own.
  ///
  /// 🗣️F-585 (유저 2026-11-12): 「값이 안바뀐상태면 확정/취소버튼 존재는
  /// 하되 비활성화」 — over a box nothing has changed ([_sessionHasChanges]:
  /// the Move tool's at rest, or one opened and left as it opened) 취소 is
  /// grey, and ✓ is whatever 적용 answers there ([_applyAction]).
  ///
  /// It stands under [chrome] — the box's outline as the screen draws it.
  /// ⚠️The OUTLINE's bounds, not the shape's: a turned box reaches past the
  /// shape it carries, so a pill placed under the shape would sit on the
  /// box's lower corner. The handles stand on the outline and need no
  /// asking of their own.
  Widget _confirmPill(SelectionTransformChrome chrome, {_InkOf? ink}) {
    final turn = widget.onTransformOptionsChanged;
    final options = widget.transformOptions;
    // Asked once for the pill's three — a box at rest answers it by
    // walking every cel it frames (🔬0.8 ms a walk, three a build: S5_BA
    // cut 352, 62 rows, 공통 2026-11-20) — so a build hands its own [ink].
    final canEdit = _canEditTransform(ink: ink);
    return CanvasTargetPill(
      keyValue: 'selection-confirm-pill',
      target: pointsBounds(chrome.box),
      children: [
        // 🗣️I-165 (유저 2026-11-05): 「그리고 변형도구도 이제부터 알약에
        // 추가로 안티앨리어스,좌우반전,상하반전 버튼 배치.」
        pillAntiAliasButton(
          'selection-move-anti-alias',
          on: options.antiAlias,
          onChanged: turn == null
              ? null
              : (on) => turn(options.withAntiAlias(on)),
        ),
        _flipButton(horizontal: true, canEdit: canEdit),
        _flipButton(horizontal: false, canEdit: canEdit),
        ...targetPillVerbs(
          'selection-move',
          onConfirm: _applyActionWhere(canEdit) == null
              ? null
              : _applyTransform,
          onCancel: _sessionHasChanges ? _cancelTransform : null,
          changed: _sessionHasChanges,
        ),
      ],
    );
  }

  Positioned _antsLayer(AntsShape? shape, SelectionTransformChrome? chrome) {
    // H79: the handle the hand is on is drawn as big as it is taken — told
    // past the ants, which take no press, by a listener that takes none
    // either.
    return Positioned.fill(
      child: MarkUnderHand<int>(
        takes: (local) => chrome == null ? null : boxHandleAt(chrome, local),
        builder: (context, underHand) =>
            _antsPainted(shape, chrome, underHand),
      ),
    );
  }

  /// The selection as the ants show it: [region] standing, or as the open
  /// box shows it — [displayShape], a region anew ([_displayShape]) — and,
  /// while the box only moves what it holds, [region] moved as the floats'
  /// pixels are ([_theFloatsMoveBy]); while it does more, or nothing
  /// floats, by the pixels on the screen ([AntsWithThePixels]).
  ///
  /// 🚨★★★**THE ANTS ARE THE SELECTION'S.** The box draws itself (the
  /// chrome), so a shape that is not a selection gets no ants — which is
  /// F-108, said in the one place that draws them rather than as a guard
  /// bolted onto each.
  ///
  /// 🗣️유저 2026-11-26 (card the-ui-isolate-still-waits-for-the-gpu-in-
  /// places-Q5 = 「픽셀을 따른다(같이 세움)」): a box that does more than
  /// move — or a float still drawn resampled as it stops doing more — puts
  /// the ants up with the pixels; and, 공통's reading of it (see
  /// [AntsOnceTold]), a box with nothing floating asks its shape ahead.
  AntsShape? _antsShape(
    CanvasSelectionRegion? displayShape,
    CanvasSelectionRegion? region,
    List<SelectionFloatPaint> floats,
  ) {
    if (!_hasSelection || displayShape == null || region == null) {
      return null;
    }
    if (identical(displayShape, region)) {
      return AntsStanding(region);
    }
    final by = _theFloatsMoveBy(floats);
    if (floats.isEmpty ||
        !_boxOnlyMoves ||
        floats.any((float) => float.resampled != null)) {
      return AntsWithThePixels(
        region: displayShape,
        shown: [for (final float in floats) float.resampled?.selection],
        standing: region,
        by: by,
      );
    }
    return by == null
        ? AntsThroughTheBox(displayShape)
        : AntsMovedByTheBox(standing: region, by: by, region: displayShape);
  }

  /// Where every float is drawn as its own pixels
  /// ([SelectionFloatPaint.surface]) at one offset of whole canvas pixels,
  /// the rounded landing's ([_floatDrawCanvasOffset]) — the open box only
  /// moving what it holds, or showing no resample of it yet — that offset;
  /// null where nothing is drawn so.
  CanvasPoint? _theFloatsMoveBy(List<SelectionFloatPaint> floats) {
    CanvasPoint? by;
    for (final float in floats) {
      final at = float.surfaceOffset;
      if (float.surface == null ||
          at.x != at.x.roundToDouble() ||
          at.y != at.y.roundToDouble() ||
          (by != null && at != by)) {
        return null;
      }
      by = at;
    }
    return by;
  }

  Widget _antsPainted(
    AntsShape? shape,
    SelectionTransformChrome? chrome,
    ValueListenable<int?> underHand,
  ) {
    final outlines = _outlinesBeingDrawn();
    _tellTheLine();
    // The picture may be another since: seen beneath the window, or not.
    _keepTheMarch(outlines);
    return IgnorePointer(
        child: CustomPaint(
          painter: SelectionAntsPainter(
            repaint: _ants,
            viewport: _viewport,
            committed: (shape: shape, told: widget.antsTold),
            // I-38 (유저 2026-09-16): 「변형도구 사용시 기존의 실루엣을
            // 초록색 선으로 보여줌. **확정시 사라짐.** 즉 변형중에는
            // 보이도록」.
            //
            // ⛔The condition is the BOX, not the float: 「변형중」 is what
            // the user said, and a confirm closes the box, which is what
            // makes it go.
            // ⚠️Since 확정 became one verb (confirm-button) no door leaves a
            // session without its box — Enter on an untouched box used to —
            // so this states the law rather than guarding a case a user can
            // reach. Since 2026-10-18 no door can: the session rides its
            // box ([_OpenBox]).
            //
            // 🗣️F-231 ① (유저 2026-09-29): 「기존 초록 프리뷰는 항상 사각형
            // 변형도구 실루엣만으로 작동됨. 이상한 쓸데없는 규칙 넣지말고
            // 기존거에 맞춰서 법 통일하고 잔재 삭제」 — the line is the
            // TRANSFORM TOOL's silhouette, the box it began from, whatever
            // shape the selection has.
            startShape: switch (_box) {
              null => null,
              final box => CanvasSelectionRegion.shape(
                _onScreen(box).startSilhouette(box),
              ),
            },
            // TP5: the ants step with the PIXELS, not with the
            // pointer — the outline has to be around the thing that
            // will land, or the confirm looks like it moved.
            //
            // ↩️A MoveDrag used to need an offset of its own here,
            // because the region stood still until the release landed
            // it. The move is the affine's now, so `displayShape` above
            // already carries it — and adding the drag on top would
            // step the ants twice.
            screenOffset: Offset.zero,
            outlines: outlines,
            openTrails: _openTrails(outlines),
            trailCarries: _guideCarries,
            // TS6: from the FIRST vertex, not from the third. It used
            // to wait for `canClosePolygon` so the ring never offered
            // a tap that would do nothing — and the answer to that was
            // not to hide it but to make the tap always mean
            // something (see [_placeVertex]): close if it can, drop
            // the trace if it cannot. Until this, the first point drew
            // nothing at all and there was no way to tell whether it
            // had landed.
            closeTarget:
                _tapsVertices &&
                    (widget.selectionCommands?.hasOpenPolygon ?? false)
                ? widget.selectionCommands!.polygonPoints.first
                : null,
            closeTargetArmed:
                widget.selectionCommands?.canClosePolygon ?? false,
            // The rubber band: the segment the next tap would lay.
            // Fed by a notifier the painter reads, NOT by setState —
            // a rebuild per pointer move on this layer is the R4 #3
            // hazard (it re-records the whole canvas picture), and the
            // ants painter is already repainting for its dashes.
            cursor: _tapsVertices ? _cursor : null,
            transformChrome: chrome,
            // The warp points in hand, lit (F-586): the chrome lists the
            // warp's own points first among its handles, each at its place
            // in the warp's offsets ([BoxOnScreen.transformChrome]).
            handlesInHand: _box?.warp.inHand ?? const [],
            handleUnderHand: underHand,
            // 🚨★★★**THE SAME VALUE THE CONFIRM BUTTON WEARS**, which is
            // the whole of H28 (「the box says the same thing the ants
            // say」). ↩️It read `_movePending && _sessionHasChanges` until
            // F-164, and that extra term was a PREMISE that stopped being
            // true: when H28 was written a box could not outlive its
            // float, so 「there is a float」 and 「this is a live session」
            // were one fact. 유저 확정 2026-09-17 split them — a frame walk
            // lets the float go and KEEPS the box and its numbers — and
            // from then on the term quietly turned a box that would still
            // change pixels green.
            //
            // 🗣️유저 2026-09-18 (F-164): 「변형중에 다른프레임가면 변형
            // 실루엣 초록색되고 … **변형중이면 빨간색 유지**여야하고」.
            sessionHasChanges: _sessionHasChanges,
            lineIsInThePicture: _lineIsInThePicture,
          ),
          child: const SizedBox.expand(),
        ),
    );
  }

  Positioned _floatPreview(
    List<SelectionFloatPaint> floats,
    BuildContext context,
  ) {
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          key: const ValueKey<String>('transform-resample-preview'),
          painter: SelectionFloatPainter(
            floats: floats,
            viewport: _viewport,
            // The pan-phase snap's device grid — same source the
            // ink view behind this fallback reads.
            devicePixelRatio: EffectiveDevicePixelRatio.of(context),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  /// The selection as a session shows it, by the selection and what moves
  /// it — the SAME region for the same of them (F-591). The ants walk its
  /// pixels, once a region ([CanvasSelectionRegion.pixelContours]), and a
  /// build that moves nothing — a pan, a hover — would walk them again for
  /// a region made anew.
  final _shown = IdentityMemo<CanvasSelectionRegion?>();

  /// The selection the ants go round as the box stands: where the confirm
  /// will put it ([_regionThroughOpenBox]). ↩️The ants asked each warp
  /// themselves, and a mesh drew its grid's outer ring — with no selection
  /// at all as well, where the affine and the quad drew none.
  CanvasSelectionRegion? _displayShape(SelectionAffine? transform, CanvasSelectionRegion? region, List<CanvasPoint>? warpCorners) {
    if (region == null) {
      return null;
    }
    const none = <CanvasPoint>[];
    return _shown.resolve(
      identity: region,
      key: (
        transform?.pivot,
        transform?.values,
        ByList(warpCorners ?? none),
        ByList(floatWarp.baseCorners() ?? none),
        ByList(floatWarp.meshPoints ?? none),
      ),
      build: () => _regionThroughOpenBox(region),
    );
  }
}

// (The fallback float painter moved to selection_float_overlay.dart, beside
// the description it draws — one file owns "what is floating and how it is
// drawn", and the pixel tests can name it.)

// (The hold's clip used to be a `ClipPath` around the float's widget, in
// screen space. TS1 turned the float into a canvas-space description, so the
// clip travels inside it and the clipper class is gone.)

/// The canvas a view [size] big shows through [toCanvas], [padding] wider
/// every way.
///
/// All four corners are mapped, not two: the canvas turns and flips, and
/// the bounds of a turned view are the bounds of its mapped corners.
/// ↩️It asked whether a corner mapped to a finite point, and answered null
/// if not — a check nothing could reach: a [CanvasPoint] refuses any other
/// (since 06-21, before the check came in on 08-13).
@visibleForTesting
SelectionVisibleRect canvasShownPadded(
  Size size,
  CanvasPoint Function(ViewportPoint corner) toCanvas,
  double padding,
) {
  final corners = [
    for (final corner in <ViewportPoint>[
      ViewportPoint(x: 0, y: 0),
      ViewportPoint(x: size.width, y: 0),
      ViewportPoint(x: size.width, y: size.height),
      ViewportPoint(x: 0, y: size.height),
    ])
      toCanvas(corner),
  ];
  final bounds = pointsBounds([
    for (final point in corners) Offset(point.x, point.y),
  ]);
  return (
    left: bounds.left - padding,
    top: bounds.top - padding,
    right: bounds.right + padding,
    bottom: bounds.bottom + padding,
  );
}
