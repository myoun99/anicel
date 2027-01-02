import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart'
    show GestureBinding, PointerDeviceKind, PointerHoverEvent;
import 'package:flutter/material.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../canvas/canvas_drag_in_flight.dart';
import '../canvas/canvas_under_the_hand.dart';
import '../canvas/draw_through_transform.dart';
import '../canvas/shown_cels.dart';
import '../canvas/frame_on_canvas.dart' show StandShown;
import '../canvas/shown_with_the_picture.dart';
import '../canvas/stroke_in_flight.dart';
import '../canvas/view_hand.dart';
import '../timeline/memo_token.dart'
    show ByIdentity, ByList, Kept, keptWhileSame;
import '../timeline/axis_turn.dart' show sizedAlong;
import '../debug/repaint_cause.dart';
import '../../services/command.dart';
import '../../services/input/pen_path.dart';
import '../../services/input/pen_pose.dart';
import '../../services/input/pen_sidecars.dart';
import '../../services/cel_source_effect_pass.dart';
import '../../services/cel_surface_as_shown.dart';
import '../../services/cel_text_laying.dart' show celSurfaceWithTextsLaid;
import '../../services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds, celTextPlateSurface, rememberInkOf;
import '../../services/bitmap_surface_brush_commit.dart'
    show materializeBrushDabSequenceOnBitmapSurface, materializeStampOnceTold;
import '../../native/engine_stamp_pictures.dart' show EngineStampPictures;
import '../../services/brush_stroke_blend.dart'
    show bitmapSurfaceRegionPixels;
import '../../services/brush_stroke_commit_data.dart';
import '../../services/brush_stroke_dabs.dart' show strokeReachOf;
import '../../services/undo_surface_snapshot.dart';
import '../../services/wait_window.dart' show StepUnderWay;
import '../../models/brush_blend_mode.dart';
import '../../models/layer_effect.dart';
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart';
import '../../models/cel_text.dart';
import '../../models/tiles_covering.dart';
import '../../models/tile_coord.dart';
import '../../models/cut_piece.dart' show CutPiece;
import '../../models/brush_dab.dart';
import '../../models/brush_dab_sequence.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../models/brush_frame_key.dart';
import '../../models/dirty_region.dart';
import '../../services/canvas_color_sampler.dart'
    show CanvasColourSamplerOpener, HeldCels;
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_paint_clip.dart';
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/selection_clip.dart';
import '../../services/selection_lift.dart';
import '../../services/cel_pixel_region.dart'
    show regionInArtworkSpace, wholePictureOf;
import '../../services/selection_placement.dart';
import '../../services/stamp_carry.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_shape_kind.dart';
import '../../models/shape_tool_options.dart';
import '../../models/line_arrowheads.dart';
import '../../services/canvas_flood_fill.dart'
    show FillRange, FillRangeAt, regionFillPieces, regionFillRange;
import '../../services/plain_line_region.dart';
import '../../services/arrow_line_path.dart';
import '../../services/mark_under_a_pixel.dart';
import '../../models/canvas_size.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/drawing_guide.dart';
import '../../models/guide_transform.dart';
import '../../services/guide_stroke_input.dart' show ShiftLine, StrokeLock;
import '../../models/canvas_viewport.dart';
import '../../models/viewport_point.dart';
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/brush_frame_store.dart'
    show BrushFrameStore, CelUnreadableNow;
import '../../services/commands/brush_lift_move_history_command.dart';
import '../../services/commands/cel_text_edit_command.dart';
import '../../services/commands/brush_stroke_history_command.dart';
import '../../services/piece_landing.dart';
import '../../services/cache_invalidation_executor.dart';
import '../../services/history_manager.dart';
import '../../services/history_run.dart';
import '../canvas/bitmap_surface_painter.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/a_row_as_it_is_held.dart';
import '../canvas/ants.dart';
import '../canvas/ants_march.dart';
import '../canvas/canvas_selection_layer.dart';
import '../canvas/canvas_selection_pill.dart';
import '../canvas/canvas_touch_contacts.dart' show CanvasTouchContacts;
import '../widgets/ellipsis_text.dart';
import 'promoted_touch_aim_policy.dart' show aimIsPromotedTouch;
import '../canvas/canvas_zoom_scale.dart';
import '../canvas/line_in_hand.dart' show linesInHand;
import '../canvas/selection_ants_painter.dart';
import '../canvas/landing_preview.dart';
import '../canvas/lent_eyedropper.dart' show LentEyedropper;
import '../canvas/selection_float_overlay.dart';
import '../canvas/selection_stage.dart';
import '../session/pixel_verb_preview.dart';
import '../canvas/canvas_line_hold.dart';
import '../canvas/canvas_view_hold.dart';
import '../canvas/canvas_press.dart';
import '../canvas/canvas_tool_holds.dart';
import '../canvas/canvas_viewport_gesture_layer.dart';
import '../canvas/picture_up_view.dart';
import '../canvas/presses_wait_for_the_frame.dart';
import '../canvas/flip_hud_controller.dart';
import '../canvas/flip_hud_overlay.dart';
import 'canvas_floor_insets.dart';
import 'canvas_stage.dart';
import 'pasteboard_reach_row.dart';
import '../../models/app_input_settings.dart';
import '../debug/input_inspector.dart' show InputInspector;
import '../../services/cut_piece_lift.dart';
import '../../services/cut_piece_slot.dart';
import '../../services/last_stroke_slot.dart';
import '../../services/cut_piece_stamp.dart';
import 'cut_into_the_hand.dart';
import 'cut_piece_preview.dart';
import '../../models/project.dart'
    show defaultProjectBackdropArgb, defaultProjectPasteboardArgb;
import '../../models/project_background.dart';
import '../canvas/stage_planes_painter.dart';
import '../playback/frame_wait_mark.dart';
import '../sliced_value_listenable_builder.dart';
import '../theme/app_theme.dart';
import '../../models/app_workspace_colors.dart';
import '../widgets/color_swatch_button.dart';
import '../../services/brush_poised_tip.dart';
import 'brush_cursor_geometry.dart' show BrushCursorShape, brushCursorShape;
import 'brush_cursor_painter.dart' show brushCursorLook, crosshairCursorLook;
import 'drawing_cursor.dart';
import 'eyedropper_swatch_painter.dart' show eyedropperSwatchLook;
import 'tool_cursor_look.dart';
import 'tool_cursor_sprite.dart';
import '../canvas/content_gradient_scope.dart';
import '../canvas/content_marks.dart';
import '../canvas/interactive_brush_edit_canvas_view.dart';
import '../canvas/landed_now.dart';
import '../canvas/shape_show.dart';
import '../canvas/selection_drag.dart'
    show
        DrawnShapePath,
        MarqueeDrag,
        ShapeDrawnAs,
        drawnCopiesOf,
        guideCarriesOf;
import '../../services/layer_pose_paint.dart';
import '../../services/pen_tips_made_ahead.dart';
import '../../services/layer_pose_matrix.dart'
    show placedRectBounds, placementUndone;
import 'brush_canvas_defaults.dart';
import 'brush_tool_state.dart';
import 'temporary_tool.dart' show ToolHoldMemory;
import '../../core/dev_profile.dart';
import '../../core/laid_whole.dart';
import '../../core/progress_share.dart';
import '../../core/screens_turn.dart';
import '../../core/telling.dart';
import 'canvas_selection_commands.dart';
import 'cel_text_commands.dart';
import 'text_tool_options.dart';
import 'transform_tool_options.dart';
import '../canvas/text/cel_text_stage.dart';
import '../canvas/text/cel_text_press.dart' show celTextAt;
import '../canvas/text/cel_text_tool.dart';
import '../canvas/text/cel_text_float.dart';
import '../canvas/text/cel_text_tool_layer.dart';
import 'selection_shape_history_command.dart';
import '../timeline/timeline_edge_auto_pan.dart' show pageScrollOffset;
import 'canvas_book.dart';
import 'canvas_view_commands.dart';
import 'canvas_view_limit.dart';
import 'canvas_viewport_pan_metrics.dart';
import 'canvas_visible_rect.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_scrollbar.dart';
import '../canvas/canvas_capsule.dart';
import '../widgets/drag_value_label.dart';
import '../widgets/flip_glyph.dart';
import '../widgets/followed.dart';
import '../widgets/live_sheet.dart';
import '../widgets/page_turn_bar.dart';
import '../widgets/tick_layer.dart';
import '../text/readout_text.dart' show columnValueOf, readoutText;
import '../panels/panel_sill.dart' show panelSettingsGlyph;
import '../widgets/panel_flyout.dart';
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/behind_the_wait_window.dart';
import '../engine_screen_texture.dart' show PicturesLeftUp;
import '../shortcuts/editor_action_icons.dart'
    show editorActionGlyph, editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../shortcuts/tool_modifier.dart';
import '../shortcuts/tool_modifier_held.dart';
import '../text/app_strings.dart';
import '../text/text_measure.dart';
import '../listenable_rebind.dart';
import '../told_outside_the_build.dart';
import '../input/hit_gate.dart';
import '../input/value_control_pointers.dart';
import '../canvas/canvas_viewport_offset.dart';

part 'canvas_panel/canvas_panel_shell_bars.dart';
part 'canvas_panel/canvas_panel_selection.dart';
part 'canvas_panel/canvas_panel_tool_cursor.dart';
part 'canvas_panel/canvas_panel_tap.dart';
part 'canvas_panel/canvas_panel_landings.dart';
part 'canvas_panel/canvas_panel_lift.dart';
part 'canvas_panel/canvas_panel_mapped_buttons.dart';
part 'canvas_panel/canvas_panel_text.dart';
part 'canvas_panel/canvas_panel_stage.dart';
part 'canvas_panel/canvas_panel_line.dart';
part 'canvas_panel/canvas_panel_book.dart';
part 'canvas_panel/canvas_panel_viewport.dart';
part 'canvas_panel/canvas_panel_view_verbs.dart';
part 'canvas_panel/viewport_bottom_bar_build.dart';
part 'canvas_panel/canvas_panel_build.dart';
part 'canvas_panel/canvas_panel_control_holds.dart';

/// What the row being drawn on shows its cel through, as a painter made
/// for the cel holds it: its leading colour keys' values — whether a text
/// in hand floats as itself or as its landing turns on them. ↩️And the
/// plugin at its chain's head, while that ran on the cel here
/// (float-warp-resamples-in-the-c-engine (2), 2026-11-11).
typedef _ShownThrough = String;

/// What a painter of the row being drawn on was made for: the surface
/// it reads, the cel it is scoped to, and what that is shown through.
typedef _PainterToken = ({
  BitmapSurface surface,
  BrushFrameKey key,
  _ShownThrough fx,
});

/// Whether [now] is what a painter made for [was] draws: the very
/// surface — the object —, its cel and what it is shown through.
///
/// 🚨THE SURFACE BY IDENTITY, NEVER BY ITS PIXELS. ↩️Till 2026-11-20 the
/// two were compared as records, and a record asks each field `==`: a
/// surface answers that with its tiles' pixels, so the build after
/// every stroke read the tile the engine had just landed back from it
/// — on this thread, a wait for the GPU, and the tile's bytes here
/// ahead of the rest that copies them — to learn that a commit had
/// swapped the surface. 🔬Main PC, S5 cut 352, a hand's round with
/// every read of a tile here counted by its asker (브러시/렌더링,
/// card cel-originals-are-held-twice-in-ram-and-on-the-gpu ②): one or
/// two tiles read back at every stroke after the first, and no other
/// asker in the round read one back. Whoever hands a surface here
/// hands the same object till what it shows changes — the cel's
/// session, the lift's hole, the text's, the preview's.
bool _drawsTheSame(_PainterToken now, _PainterToken? was) =>
    was != null &&
    identical(now.surface, was.surface) &&
    now.key == was.key &&
    now.fx == was.fx;

/// A reframe request for [BrushCanvasPanel.autoFrame]: whenever [token]
/// changes between widget updates the panel fits the viewport around
/// [rect] (canvas space) — the media viewer's framing of a document it
/// opens — or, given a [view], stands there instead.
class CanvasAutoFrameRequest {
  const CanvasAutoFrameRequest({
    required this.token,
    required this.rect,
    this.view,
  });

  final Object token;
  final Rect rect;

  /// The view the owner kept for this document, in DEVICE pixels as the
  /// owner's notifier holds it (F-382: the view a viewer left a file at).
  /// In a book it stands at the page the reader is on: a page turned since
  /// the view was kept is a turn, at the zoom the view was kept at.
  final CanvasViewport? view;
}

/// What stands under a canvas panel whose document you move through — the
/// transport's rows under one that runs in time, the page turner under a
/// book ([BrushCanvasPanel.transport]).
///
/// The [height] travels with the widget because the panel has to know it
/// without laying anything out: its lanes stand on the band, and nothing it
/// frames may lie under it.
class CanvasTransportBand {
  const CanvasTransportBand({required this.height, required this.child});

  /// The band under a BOOK, [page] the page it stands on: its page turner
  /// ([PageTurnBar], F-383) — a book of one page keeps its place, empty.
  ///
  /// 🗣️a-still-picture-preview-shows-no-playbar-Q2 (유저 2026-12-15):
  /// 「빈 자리로 남긴다」 — the transport's law for a still (H92-Q1 「자리는
  /// 남기고 비운다」), the turner's too. ↩️None below two pages (유저 확정 ⑥
  /// 2026-08-13: 「a still image gets no strip rather than a permanently
  /// disabled one」): a book turned from one page to three grew the band.
  static CanvasTransportBand ofPages(
    BuildContext context, {
    required String keyPrefix,
    required TurnedPage page,
    required ValueChanged<int>? onTurnTo,
  }) => CanvasTransportBand(
    height: PageTurnBar.heightIn(context),
    child: PageTurnBar(keyPrefix: keyPrefix, page: page, onTurnTo: onTurnTo),
  );

  final double height;
  final Widget child;
}

/// Reusable Brush canvas panel for the production main-canvas brush route.
///
/// This widget is route-agnostic and behaves as an embedded canvas panel for
/// the main editor canvas area. Temporary debug controls are intentionally not
/// part of this panel.
/// Builds the layer content painted under (and, in merged mode, around)
/// the interactive canvas. [activeSurfacePainter] is non-null only in
/// merged mode: draw it where the ACTIVE layer belongs in the composite
/// tree, so a folder's group buffer can enclose it.
/// TS1: the FLOAT rides along beside the active layer's painter, because it
/// belongs in the same slot of the same picture — the composite is the only
/// thing that can draw it with the layers above it on top.
typedef CanvasUnderlayBuilder =
    Widget Function(
      BuildContext context,
      CanvasViewport viewport,
      BitmapSurfacePainter? activeSurfacePainter,
      CanvasFloats floats,
    );

/// What floats on the canvas while a box is open, for the composite to draw
/// where each belongs: the float of the row this canvas edits, in that
/// row's slot (`LiveRows.floatOverlay`) — and the cels a lift holds beside
/// it, a folder's rows or a range's, each in its own row
/// (`LiveRows.liftedRows`, I-37 · F-329).
typedef CanvasFloats = ({
  SelectionFloatOverlay liveRow,
  Map<BrushFrameKey, LiftedCel> liftedRows,
});

/// Which panbars a view wears ([BrushCanvasPanel.panbars]).
enum CanvasPanbars {
  /// Both: on the floor a capsule along each edge, a share of it
  /// ([_CanvasEditorPanelShell._capsuleTrack]); docked a lane down the
  /// right and one across the bottom, meeting at a corner of neither's
  /// (F-209). The drawing canvas's.
  both,

  /// The vertical bar alone, as long as its edge allows: on the floor its
  /// capsule runs the height the artwork is framed in, under the pill's
  /// band; docked its lane runs the panel's right edge, and no lane
  /// crosses the bottom.
  ///
  /// 🗣️I-218 (유저 2026-12-12): 「콘티용지 패널이나 관련 뷰어패널은 세로
  /// 스크롤바만 최대길이로. 상단띠 도킹인 바닥이면 알약 최대로 길이 늘리고,
  /// 그 외 일반도킹은 세로 스크롤바 알약말고 자리 잡는 세로스크롤바」 —
  /// I-218-Q1 3: every panel on the canvas's ground but the drawing canvas
  /// (the sheets, the sub viewer, the document preview).
  tall,

  /// None, and no lane: what is shown pans with nothing — a sound's face,
  /// whose lower row follows the playhead (🗣️F-71-Q7, 유저 2026-11-05:
  /// 「아래 줄 배율은 알약으로, 스크롤바 없음」) — and the drawing canvas
  /// while the user has its bars off (`MainCanvasBrushHost`).
  none,
}

class BrushCanvasPanel extends StatefulWidget {
  const BrushCanvasPanel({
    super.key,
    required this.coordinator,
    this.celEditable = true,
    this.rowAcceptsStrokes = true,
    this.transformTargetKeys,
    this.cellPlacementOf,
    this.transformCelsUnderfoot,
    this.transformCelsUnderfootChanges,
    this.pieceGround,
    required this.availableFrameKeys,
    required this.cacheInvalidationSink,
    this.canvasSize = BrushCanvasDefaults.canvasSize,
    this.guides,
    this.brushToolState,
    this.historyManager,
    this.takeStrokePrefixCommand,
    this.onPressNeedsCel,
    this.anEditMayBegin,
    this.markMakesItsOwnCel,
    this.onStrokeNeedsCel,
    this.onAutoFrameSettled,
    this.viewport,
    this.viewportController,
    this.onViewportChanged,
    this.standShown,
    this.standing,
    this.viewportOverlayBuilder,
    this.viewportControlsBuilder,
    this.viewportUnderlayBuilder,
    this.activeStrokeOverlayModel,
    this.interactiveContentOpacity = 1.0,
    this.interactiveContentPose,
    this.activeSourceEffects = const <ResolvedLayerEffect>[],
    this.contentOverride,
    this.contentMarks,
    this.contentIs,
    this.contentTakesPressAt,
    this.fitFocusRect,
    this.autoFrame,
    this.unframedFit,
    this.opensOn,
    this.viewLimit,
    this.book,
    this.contentStrokeActive,
    this.openColourSampler,
    this.coloursComing,
    this.paperColor = ProjectBackground.defaultPaperArgb,
    this.paperNone = false,
    this.onPaperColorChanged,
    this.onPaperNone,
    this.pasteboardColor,
    this.pasteboardNone,
    this.onPasteboardColorChanged,
    this.onPasteboardNone,
    this.onPasteboardSizeChanged,
    this.onPasteboardInUseChanged,
    this.canvasBase = false,
    this.backdropArgb,
    this.backdropNone,
    this.onBackdropColorChanged,
    this.onBackdropNone,
    this.onStagePlanesSettled,
    this.onTemporaryToolHold,
    this.onTemporaryToolRelease,
    this.toolHold,
    this.onInvokeAction,
    this.onBrushSizeDragStart,
    this.onBrushSizeDragUpdate,
    this.onBrushSizeDragEnd,
    this.flipHud,
    this.drawsFlipHud = true,
    this.onEyedropperPick,
    this.fillRangeAt,
    this.fillsContinuously,
    this.colorBackground,
    this.shapeFillDabsFor,
    this.shapeFillRangeFor,
    this.runsAskedAhead,
    this.onSelectionMaskOptionsChanged,
    this.shapeAsked,
    this.selectionPillRows,
    this.selectionNudge,
    this.transformOptions,
    this.selectionCommands,
    this.textCommands,
    this.textToolOptions,
    this.cutPieceSlot,
    this.pixelVerbPreview,
    this.lastStroke,
    this.onCutContent,
    this.onCutShown,
    this.pastAnUnreadPicture,
    this.oneFingerAction,
    this.runsTheSelectedTool = true,
    this.onStrokeInputActiveChanged,
    this.strokeLander,
    this.onSelectionInteractionChanged,
    this.allowViewRotation = true,
    this.toolCursorsEnabled = true,
    this.toolInputEnabled = true,
    this.hasContentToView = true,
    this.panbars = CanvasPanbars.both,
    this.pill = true,
    this.oneToOneOnPill = false,
    this.bottomBarLeading = const <Widget>[],
    this.bottomBarSettings = const <PanelFlyoutEntry>[],
    this.transport,
    this.documentName,
    this.documentAbsent = false,
    this.warning,
    this.bottomBarHostToken,
  }) : assert(
         coordinator != null || contentOverride != null,
         'Without a coordinator the panel needs a content override.',
       );

  /// Null only when [contentOverride] supplies the viewport content — the
  /// project has no editing coordinator AT ALL yet (nothing has ever been
  /// drawn). Standing on an empty FRAME is a different fact: see
  /// [celEditable].
  final BrushFrameEditingCoordinator? coordinator;

  /// Whether there IS a cel under the playhead — the frame this panel would
  /// paint and could be drawn on.
  ///
  /// Split from [coordinator] deliberately. The two used to be one — the
  /// host handed over a null coordinator on an empty frame — which meant
  /// the interactive canvas was BUILT AND DESTROYED every time a flip
  /// crossed "no cel ↔ cel". Every pixel verb still refuses on an empty
  /// frame; it asks [_editableCoordinator] instead of this field, so the
  /// guards read exactly as they did.
  ///
  /// ⛔This one, and ONLY this one, stands the interactive view down — a
  /// blank canvas is the honest answer to "there is nothing here", and a
  /// wrong answer to anything else. See [rowAcceptsStrokes].
  final bool celEditable;

  /// Whether the ROW the frame-axis verbs stand on takes strokes at all;
  /// false on a property lane (`MainCanvasBrushHost.rowAcceptsStrokes`).
  ///
  /// 🚨H19 (유저 2026-08-23): 「**서있는 곳이 fx행이면 현재 있는 레이어의
  /// 그림이 사라짐.** 대체 이딴규칙 누가만드는거지?」 — this used to arrive
  /// folded into [celEditable], which is the flag that blanks the view, so
  /// standing on an fx row painted an empty canvas over a cel that exists.
  ///
  /// ★"Is there a cel" decides what is PAINTED. "Does this row take strokes"
  /// decides what a press may DO. Only the second belongs on the verbs.
  final bool rowAcceptsStrokes;

  /// The coordinator for the verbs that EDIT PIXELS — null whenever this
  /// frame cannot be drawn on, which is the condition every one of those
  /// verbs was already written against.
  ///
  /// ⛔THE VERBS, AND NOTHING THAT PAINTS. Everything that DRAWS reads
  /// [celEditable] and [coordinator] directly — the interactive view, which
  /// stays mounted either way, and the surface painter that fills it. This
  /// getter folds in the ROW question, and painting is not a verb.
  /// 🗣️유저 2026-09-12: 「레이어에 서있을땐 그림 제대로 보이는데 트랜스폼에
  /// 서면 그림이 사라져」 — the painter read this, so standing on a property
  /// lane left the live row in the composite tree with nobody to paint it.
  /// H19 split the two questions; this keeps them split one layer down.
  BrushFrameEditingCoordinator? get _editableCoordinator =>
      celEditable && rowAcceptsStrokes ? coordinator : null;

  /// 🚨★★★**WHICH CELS A CONFIRM LANDS ON** — the frame range's whole
  /// block, or just the cel you stand on.
  ///
  /// 🗣️유저 2026-09-17: 「몇 행에 걸쳐서 적용하던 **동시적용은 가능하게**.
  /// **적용시만 각 행에 따라 불가능하면 그냥 무시**하는방식」 · 2026-09-18:
  /// 「**여러프레임 확정가능**하게한다던가」. Rows and frames are ONE law and
  /// the session already writes it — `PixelVerbs.pixelVerbCellKeys`, which
  /// skips a hidden row, an empty cel or a row that takes no brush.
  ///
  /// ⛔A FUNCTION, not a list: the range changes under this panel, and a
  /// list would be the state as it stood when the panel was built.
  ///
  /// ⚠️Null = the cel you stand on, which is also what the ladder answers
  /// with no range live. That is why there is no 「여러 개일 때만」 branch
  /// anywhere below: the many-cel path IS the one-cel path. Hosts with no
  /// cel ladder at all (the viewer, the sheet) simply pass nothing.
  final List<BrushFrameKey> Function()? transformTargetKeys;

  /// Where each cel of [transformTargetKeys] stands on the canvas — its
  /// row's placement, the one the pixel verbs restate an outline through
  /// (`PixelVerbs.placementOf`). A range over several rows lands each cel
  /// through its OWN row's placement (a-marquee-on-a-posed-row ④).
  ///
  /// ⚠️Null (a host with no rows behind it — the focused tests) crosses
  /// every cel through the standing row's, the one the lift crossed.
  final LayerPlacement? Function(BrushFrameKey key)? cellPlacementOf;

  /// What a transform takes up where you stand: every cel its confirm lands
  /// on that shows at the playhead — a FOLDER's rows, a frame RANGE's rows —
  /// each marked `live` when it is the cel this canvas edits
  /// (`PixelVerbs.transformCelsUnderfoot`). Null when that cel is all there
  /// is, and a lift takes up the cel this canvas edits.
  ///
  /// 🗣️유저 2026-10-02 (I-37): 「폴더 전체를 하나로 들도록」 · F-329 (10-10):
  /// 「변형중에도 라이브로 선택된 다른행의 프레임도 변형중인거 보이도록」.
  /// ⛔A FUNCTION, not a list, for [transformTargetKeys]'s reason: the
  /// playhead and the rows change under this panel.
  final List<({BrushFrameKey key, bool live})>? Function()?
  transformCelsUnderfoot;

  /// Says [transformCelsUnderfoot]'s answer may have changed with no build
  /// of this panel — a frame range taken on the timeline, or a step of the
  /// playhead that moves nothing the host stands on (the host is handed
  /// back as it was, `_FrameRetargetScope`). The row stood on builds the
  /// panel again; the range did not, so an open box never heard it.
  ///
  /// 🗣️F-564 (유저 2026-11-04): 「변형중 다른행 블록 선택하면 바로 그게
  /// 라이브로 반영되게. 지금은 변형중 다른행블록 선택하면 확정해야 바뀜」. Only
  /// the selection layer hears it, and it walks the box on it as on the
  /// playhead ([CanvasSelectionLayer.frameToken]): the float let go, the
  /// cels lifted afresh with the numbers the box holds.
  final Listenable? transformCelsUnderfootChanges;

  /// 🚨★★★**WHERE THE CUT TOOL'S STAMP LANDS** — the ground 픽셀 붙여넣기
  /// lands on, read by the session that reads it for the paste
  /// (`PixelVerbs.pieceGround`): the cels the ladder names, each row's
  /// placement, the selection and its softness.
  ///
  /// 🗣️F-293 (유저 2026-10-05): 「잘라내기도구의 스탬프, 여러 프레임 선택해서
  /// 여러프레임 붙여넣을수있도록. **색편집의 픽셀붙여넣기랑 법 통일**」.
  ///
  /// ⛔The WHOLE ground, not its cels alone ([transformTargetKeys] hands the
  /// transform a list and the panel reads the rest itself): the stamp and
  /// the paste are one verb held by two buttons, and four facts assembled in
  /// two places is how one range comes to mean two sets of cels.
  ///
  /// ⚠️Null (a host with no session behind it — the focused tests) lands on
  /// the cel you stand on, through what this panel holds
  /// ([_BrushCanvasPanelState._pieceGround]).
  final PieceGround Function()? pieceGround;
  final List<BrushFrameKey> availableFrameKeys;
  final CacheInvalidationSink cacheInvalidationSink;
  final CanvasSize canvasSize;

  /// The active cut's drawing guides, in CANVAS space. Null (the default)
  /// draws with none — the hosts that embed this panel without a cut behind
  /// it pass nothing.
  final CutGuides? guides;

  /// The brush in hand as the workspace holds it — HEARD, not handed over
  /// (H40 ②, 2026-09-24).
  ///
  /// A value here rebuilt this panel on every brush change — each preset
  /// pick, each frame of a settings slider drag, each colour notch — and a
  /// rebuild relays out the shell's `LayoutBuilder`s, so the pill, both
  /// panbars and the edges repainted for numbers they do not show. The
  /// panel now rebuilds for what changes its own tree (the tool and its
  /// shape), the brush cursor listens for its own footprint, and every verb
  /// reads the brush at the moment it acts.
  ///
  /// Null holds no tool of the workspace's: the panel runs
  /// [BrushToolState.defaults].
  final ValueListenable<BrushToolState>? brushToolState;

  /// What of the brush a canvas builds its TREE from: the tool (which
  /// cursors are mounted, which verb a press runs, whether the guide handles
  /// are up) and the selection tools' shape. The ONE answer — this panel
  /// and the host above it rebuild on it and on nothing else of the brush.
  static (CanvasTool, CanvasShapeKind?) structureOf(BrushToolState brush) =>
      (brush.tool, brush.activeShapeKind);
  final HistoryManager? historyManager;

  /// A command this stroke must be UNDONE WITH — the block an I-10
  /// pen-down made on an empty cell.
  ///
  /// 유저 2026-08-30 chose **merged**: one stroke on an empty cell is
  /// ONE undo, block and ink together. The two halves are made at
  /// different moments (the block at pen-down, so the ink has
  /// somewhere to go; the stroke at pen-up), so they are composed
  /// here rather than grouped — `runAsOneStep` only spans one
  /// synchronous body.
  ///
  /// ⚠️TAKE, not read: it must be consumed exactly once. Null
  /// everywhere but the main canvas; the timesheet and conte hosts
  /// have no empty-cell press to make a block for.
  final Command? Function()? takeStrokePrefixCommand;

  /// I-10: what a press does when there is no cel under it — see
  /// [InteractiveBrushEditCanvasView.onPressNeedsCel], which is where it
  /// goes. The shell answers 「make one, or say why not」.
  final bool Function()? onPressNeedsCel;

  /// Whether an edit of [cels] may begin — false where a picture of one
  /// would not read, the shell's window up over them
  /// (`MainCanvasBrushHost._anEditMayBegin`). 🚨Asked by EVERY edit as it
  /// begins, of every cel it reaches ([_BrushCanvasPanelState.
  /// _anEditMayBegin]) — a press of a tool that marks or moves pixels, and
  /// every pixel verb — and by nothing that only reads or shows them. Null
  /// where nothing refuses.
  final bool Function(Iterable<BrushFrameKey> cels)? anEditMayBegin;

  /// I-113: whether a mark pressed now makes a cel of its own although one
  /// stands under the playhead — see
  /// [InteractiveBrushEditCanvasView.markMakesItsOwnCel], which is where it
  /// goes; the layers over the view ask it in the view's stead
  /// ([_BrushCanvasPanelState._markDoorOverTheView]).
  final bool Function()? markMakesItsOwnCel;

  /// The same answer for a stroke whatever tool is up — the door 확정's
  /// 재입력 takes on an empty cell (`MainCanvasBrushHost.onStrokeNeedsCel`).
  final bool Function()? onStrokeNeedsCel;

  /// Settles a block [onStrokeNeedsCel] made that no stroke claimed —
  /// the tool's entrance does it at a press's end (I-10,
  /// `_PanelBuild._toolEntrance`).
  final VoidCallback? onAutoFrameSettled;

  /// The view PUSHED by a caller that keeps it in its own `setState` — an
  /// input, re-applied whenever the caller changes it.
  ///
  /// ⚠️"Whenever the CALLER changed it", not "whenever it differs": the
  /// panel tracks the last value it was HANDED, so its own panning never
  /// compares as a caller edit and never gets reverted. Passing this a
  /// constant is therefore harmless — see the marker in [build].
  ///
  /// ⛔Prefer [viewportController] for new callers: this channel costs the
  /// caller a rebuild per pan frame.
  final CanvasViewport? viewport;

  /// The view, OWNED by the caller — the single copy, not a value to echo.
  ///
  /// ⛔A caller that passes this must not also pass [viewport]; the seed
  /// would be ignored, which is worse than an error.
  final ValueNotifier<CanvasViewport?>? viewportController;

  /// The view as the CALLER holds it, in DEVICE pixels.
  ///
  /// 🎯**Everything outside this panel speaks device units** — both
  /// channels above, this getter, and [onViewportChanged]. The panel
  /// projects into logical units for its painters and nowhere else, which
  /// is what lets a view sit in a closed tab, or a notifier nobody is
  /// listening to, and stay correct across a UI-scale change.
  ///
  /// ⚠️Non-null by construction: `null` means "nobody has framed this yet",
  /// answered `CanvasViewport()` — one artwork pixel per device pixel.
  /// Callers get an answer instead of a null to resolve with a ratio they
  /// would have to go find. ⛔It is not what the screen shows of such a
  /// view where the panel fits it to something till then ([unframedFit],
  /// [opensOn]): that is the window's to say.
  ///
  /// 🚨One place resolves the two channels, so nothing outside has to know
  /// which one a given host wired. It used to be open-coded as
  /// `panel.viewport!` in pins, and every one of them read a null the day
  /// its host moved to a controller — a stale oracle asserts about a
  /// default and passes while the real view sits somewhere else.
  CanvasViewport get publishedViewport =>
      (viewportController != null ? viewportController!.value : viewport) ??
      CanvasViewport();

  /// Fired when the panel moves the view, in DEVICE pixels — a side channel for owners that
  /// react (persisting elsewhere, re-framing a sibling), never the storage.
  final ValueChanged<CanvasViewport>? onViewportChanged;

  /// The host's OWN controls, at the head of the pill: the timesheet's
  /// sheet-mode toggles, the conte's, the envelope's.
  ///
  /// They used to be split between two places — a status strip across the
  /// top for the toggles and the bottom bar for the page cluster. Both
  /// places are gone (R2 #13); a panel has one pill and everything it
  /// offers is in it.
  final List<Widget> bottomBarLeading;

  /// What this host adds to the pill's SETTINGS list — the verbs it owns
  /// that a hand does not reach for constantly (유저 확정 2026-08-13: the
  /// viewer's "register in the media pool" and "swap the two viewers").
  ///
  /// ★It is the same list the pill fills with 1:1, rotate/flip and the
  /// surface colours, and deliberately so: a panel that grew a settings
  /// surface of its own would undo the round that pulled every popup into
  /// one shell ([[ui-round-r6]]). The host's entries come FIRST — they are
  /// about the document, and the pill's are about looking at it.
  ///
  /// ⚠️A list is built once when it OPENS. An entry whose appearance can
  /// change while it is open has to be a [PanelFlyoutRow] carrying its own
  /// listenable; a plain [PanelFlyoutItem] is a snapshot, which is right
  /// for a command and wrong for a knob.
  final List<PanelFlyoutEntry> bottomBarSettings;

  /// What moves you through the document, under the horizontal panbar — a
  /// docked panel's band below its lanes, the floor's capsule below its
  /// bar: the transport of one that RUNS IN TIME, the page turner of a book
  /// ([CanvasTransportBand.ofPages]).
  ///
  /// 🗣️F-289 (유저 2026-10-06): 「왼쪽알약말고 제대로 뷰어패널의 가로스크롤바
  /// 아래에 재생버튼같은거 일반적인 미디어플레이어같은거 만들고싶어」, and
  /// then how a panel knows which it wears: 「이 캔버스 베이스패널은 형식에
  /// 따라 나누기로하자. 뷰어패널이라도 pdf면 타임시트나 콘티용지패널이랑 같은
  /// 알약쓰고, 한장짜리면 그 알약조차 없애고, 동영상같은거면 아래에 재생ui
  /// 넣고」. So a panel wears what its DOCUMENT is, and the host says which
  /// by what it hands over: the transport for one that runs, the turner for
  /// one that turns pages. ↩️Nothing stood under a single picture till
  /// H92-Q1 (유저 2026-11-26: 「자리는 남기고 비운다」): a still keeps the
  /// transport's place, empty ([TransportBar], one frame).
  ///
  /// 🗣️F-383 (유저 2026-10-17): the turner stands here too — 「밑에
  /// 알약말고 비디오파일일때 처럼 공간만들고 거기다 기존 버튼 배치」. ↩️It
  /// stood in a capsule of its own on the LEFT edge (유저 확정 2026-08-13 ⑥:
  /// 페이지 넘기기는 왼쪽 세로, 그리고 필요한 파일에서만), out of the pill whose
  /// largest tenant it had been.
  ///
  /// It hides the artwork as a lane does, so framing keeps out from under
  /// it (`_framingInsets`).
  final CanvasTransportBand? transport;

  /// The name of the FILE shown, written at the artwork's lower left over
  /// the horizontal panbar. Null writes nothing.
  ///
  /// 🗣️F-289 (유저 2026-10-06), choosing the place: 「그냥 제안한대로
  /// 동영상뷰어던 뭐던 해당 위치 고정으로 두자」 — one place whatever the
  /// document is — and which panels have one: 「타임시트패널/콘티패널에는
  /// 파일이름 의미없으니까 없도록. 컷봉투패널도 똑같음」. A paper panel shows
  /// no file, so it hands none.
  final String? documentName;

  /// Whether [documentName] names something that is NOT a file — the export
  /// window's picture of a drawing its run does not write (drawn so in the
  /// F-289 mock: the name stays in its place, in the ink of what is off).
  final bool documentAbsent;

  /// What the canvas warns of — nothing of it while there is nothing
  /// ([UnreadCelsPill]) — in the middle of what is seen of the canvas's
  /// width, over the bars across its bottom, whatever the view does.
  ///
  /// ↩️It stood under the paper, where the pills of the canvas's verbs do
  /// (`CanvasTargetPill`), and so past the view's edge or under a panel with
  /// them: fitted, the paper ends at the bar, and the warning lay behind it
  /// (검증/메인PC 2026-12-22, 1.0.1's app). F-332 lets a verb's pill go where
  /// it cannot be seen because the verb has other doors (Enter, Escape); a
  /// warning not seen is none.
  ///
  /// The furniture is built again for another instance of it, so a host
  /// hands the same one back while it says the same ([keptWhileSame]).
  final Widget? warning;

  /// Equality token for [bottomBarLeading] AND [bottomBarSettings] — the
  /// bottom bar is memoized by its inputs (R13-3) and widget instances are
  /// rebuilt per host build, so the host names what its own controls
  /// actually DEPEND on. Null with a non-empty contribution means "rebuild
  /// the bar every time".
  ///
  /// ⚠️This covers the settings entries too, and it has to: those entries
  /// are CAPTURED in the trigger's closure, so a bar the memo served stale
  /// opens a list showing stale state (a register command still enabled
  /// for a file that has since joined the pool).
  final Object? bottomBarHostToken;

  /// Where the playhead stands, and for which of its stands the canvas's
  /// picture is up: what the tools lay over the canvas by the cel stood on
  /// — the box at rest on its ink, its texts' boxes — is shown as it was
  /// laid for that one ([ShownWithThePicture]). Null where no playhead moves
  /// what the panel shows.
  ///
  /// ⛔Not asked for [viewportOverlayBuilder]'s and
  /// [viewportControlsBuilder]'s: whoever builds those lays them so itself,
  /// and a run's layer is shown as it is.
  final ValueListenable<StandShown>? standShown;

  /// Where the canvas stands, for the presses on it
  /// ([PressesWaitForTheFrame]) — null for one no playhead moves.
  final CanvasStanding? standing;

  /// Optional layer stacked over the canvas inside the editor viewport,
  /// receiving the live viewport so it can transform canvas coordinates
  /// (e.g. the camera frame overlay, layers above the active one).
  final Widget Function(BuildContext context, CanvasViewport viewport)?
  viewportOverlayBuilder;

  /// Optional CONTROLS stacked over every tool layer — the standing row's
  /// transform box (F-222). On top, so a press that lands on one of them is
  /// its own whatever tool is armed (「컨트롤 위에서 시작한 제스처는 그
  /// 컨트롤의 것이다」), and it says which presses those are: a press it does
  /// not claim falls to the tool beneath.
  final Widget Function(BuildContext context, CanvasViewport viewport)?
  viewportControlsBuilder;

  /// Optional layer painted UNDER the interactive canvas (layers below the
  /// active one + the paper). When present, the interactive view skips its
  /// own opaque background so the underlay shows through.
  ///
  /// In MERGED mode ([activeStrokeOverlayModel] non-null) this paints the
  /// WHOLE stack, active layer included: the builder receives the active
  /// layer's [BitmapSurfacePainter] so it can draw the live surface at the
  /// right place in its composite tree.
  final CanvasUnderlayBuilder? viewportUnderlayBuilder;

  /// MERGED canvas mode: the host owns the live-stroke overlay and paints
  /// the active layer itself, inside its composite tree, so a folder's
  /// group buffer can enclose the layer being drawn on. The interactive
  /// view then runs input-only. Null keeps the classic split (the view
  /// owns its overlay and paints itself between the two stacks).
  final ActiveStrokeOverlayModel? activeStrokeOverlayModel;

  /// The active layer's painter for [viewportUnderlayBuilder] in merged
  /// mode — built here because the surface lives on the coordinator.
  /// What the MERGED-mode stack painter draws the active layer with.
  ///
  /// ⛔Built by the STATE, not here, and memoized — see
  /// `_BrushCanvasPanelState._activeSurfacePainter`. This used to mint a
  /// fresh instance per call and the stack's `shouldRepaint` compared the
  /// field with `!identical(...)` (↩️as `FramePictureView`'s live rows are
  /// compared now, `_sameLive`), so the comparison could never answer false
  /// and every rebuild of this panel re-composited the whole stack.
  ({BitmapSurface surface, BrushFrameKey key, _ShownThrough fx})?
  _activeSurfaceIdentityFor(BrushFrameEditingCoordinator coordinator) {
    if (activeStrokeOverlayModel == null) {
      return null;
    }
    return (
      surface: coordinator.activeSessionState.canvasState.currentSurface,
      key: coordinator.activeFrameKey,
      // The leading keys join the token: a text in hand floats as its
      // landing on a keyed row (`_CanvasPanelText._floatsTheLanding`).
      fx: celSourceEffectSignature(activeSourceEffects).join(','),
    );
  }

  /// Display opacity of the interactive layer itself (the active layer's
  /// visibility/opacity preview); strokes still commit at full strength.
  final double interactiveContentOpacity;

  /// The active layer's geometric transform at the playhead (null =
  /// identity). The interactive view wraps in the pose's screen matrix so
  /// the layer shows POSED exactly like every composite route, while hit
  /// testing inverse-maps pointers — strokes record in original artwork
  /// coordinates (draw-through). Brush sizes are artwork-space: the live
  /// stroke and the committed composite stay pixel-identical.
  final LayerPlacement? interactiveContentPose;

  /// The CPU half of the ACTIVE row's effect chain — the colour keys the
  /// live surface has to be drawn THROUGH.
  ///
  /// 🚨The row you are drawing on is the one place the keys cannot arrive
  /// on their own: it is painted tile by tile from the coordinator's live
  /// surface, so it sees neither the composite plan nor the layer-frame
  /// image cache, which are the two places the pass runs. Handed down
  /// rather than re-resolved here, so the panel and the stack cannot come
  /// to different answers about the same row.
  final List<ResolvedLayerEffect> activeSourceEffects;

  /// Replaces the interactive canvas INSIDE the panel shell (title, zoom
  /// toolbar and panbars keep working) — playback and the blank-canvas
  /// placeholder render through this. Receives the live viewport.
  final Widget Function(BuildContext context, CanvasViewport viewport)?
  contentOverride;

  /// Where this panel's own tools mark [contentOverride] where that is not
  /// one cel — a sheet's windows (F-420): a shape, a filled outline, is the
  /// same drag and the same landing as on the canvas, on the cel that
  /// content draws there. A press where nothing takes it traces nothing.
  final ContentMarks? contentMarks;

  /// Whose content [contentMarks] marks now — another cut's sheet is
  /// another: a box open over one walks to the next as over the canvas's
  /// cuts ([CanvasSelectionLayer.frameToken]), told by
  /// [transformCelsUnderfootChanges]. Null for one that is always the same.
  final Object? Function()? contentIs;

  /// Whether a press at [global] is [contentOverride]'s own before any
  /// tool's — a sheet's photo (I-97-Q3: 「브러시 허용이면 어느 도구든 사진을
  /// 누르면 집는다」). The tool's layer over the content is not hit there.
  final bool Function(Offset global)? contentTakesPressAt;

  /// Canvas-space rectangle the Fit button frames instead of the whole
  /// canvas (e.g. the camera frame's bounds while the camera layer is
  /// active). Null keeps Fit on the canvas itself.
  final Rect? fitFocusRect;

  /// Host-driven reframing: when the request's token changes between
  /// updates the panel reframes onto its rect (see
  /// [CanvasAutoFrameRequest]). Null never reframes — the user owns the
  /// viewport.
  final CanvasAutoFrameRequest? autoFrame;

  /// The framing to resolve an UNFRAMED view to (canvas space), instead of
  /// the 1:1 identity — playback's camera fit is the one that uses it.
  ///
  /// 🎯**A standing-in-front-of, not a reframe.** [autoFrame] is an EVENT:
  /// it fires, the panel writes the viewport, and an owner that wants the
  /// user's framing back afterwards has to have saved a copy and write it
  /// back. This is a STATE — while it is non-null the panel simply resolves
  /// `null` (see the `_viewport` getter) to a fit of this rect. The stored
  /// framing is never touched, so:
  ///
  ///  * the first frame that sees it is already fitted — there is no
  ///    post-frame write and so no frame of lag, and 유저 asked for exactly
  ///    that (「한프레임 늦추면 뭔가 시간적인 느낌이 이상해지지않을까」);
  ///  * ending it is dropping it, with no restore to run and no condition
  ///    that can make the restore not run;
  ///  * a save taken mid-playback persists the USER's framing, because the
  ///    fit was never in the object that gets saved.
  ///
  /// ⚠️It pairs with an owner handing over a DIFFERENT [viewportController]
  /// for the duration — the fit resolves only while the notifier in force
  /// reads null, so a pan during playback (D13 keeps pan/zoom live) writes
  /// that notifier and takes over from the fit exactly as it would from the
  /// identity. Re-arming the fit is `notifier.value = null`.
  final Rect? unframedFit;

  /// What a canvas nobody has framed OPENS on (canvas space): fitted as Fit
  /// would, and kept from the first press on the canvas on, as though Fit
  /// had been pressed. Null opens at the 1:1 identity.
  ///
  /// 🗣️the-canvas-opens-its-page-in-the-corner-under-the-pills-Q1 (유저
  /// 2026-12-29, 「종이 전체가 보이게 맞춘다」 — 「맞추기」 버튼을 누른 것과
  /// 같은 모습으로).
  ///
  /// ⛔Not [unframedFit]: that one stands for as long as nobody frames the
  /// view — the conte's next page is fitted as the one before —, and on the
  /// canvas one draws on the picture would jump at the first panel opened
  /// after a stroke. Where both are handed, [unframedFit] is what is shown
  /// (a run through the camera), and nothing is kept.
  final Rect? opensOn;

  /// THE VIEW'S LIMIT (canvas space) — the paper the view stops at; null
  /// for a canvas that pans freely, which is the drawing canvas.
  ///
  /// 🗣️F-201 (유저 2026-09-27): 「스크롤 최대치가 너무 커서? 그림이 밖으로
  /// 빠져나가는데 좀 줄여서 … 다른 미디어 뷰어 프로그램이 그러니까」,
  /// answered `edge` (F-201-pan-limit-Q1: 「끝이 화면 가장자리에 딱
  /// 닿는다」) — see [viewHeldTo] for the law.
  ///
  /// 🎯**Held in the one store, not at each road.** A drag, a pinch, the
  /// wheel, a pan bar, a pill press, a fit, an owner's write — every road
  /// that moves the view ends in `_CanvasPanelViewport`, so it is held
  /// there: the read shows the view held in the window you look through,
  /// the write stores it held, and a write that came from outside (the
  /// owner's) or a window or a limit that changed under a stored view is
  /// put back the same way. The pan bars span the limit and nothing past
  /// it.
  final Rect? viewLimit;

  /// THE BOOK — this canvas's pages laid one under another, and the page
  /// its reader is on (F-201); null for a canvas without pages. Writing
  /// the reader's page turns to it, the view moving there; the panel
  /// writes it back as the view leaves it (`_CanvasPanelBook`), and Fit
  /// frames it when no [fitFocusRect] is given.
  final CanvasBook? book;

  /// Raised by contentOverride content that hosts its OWN brush input (the
  /// timesheet ink layer): while true, the panel's gesture layer holds
  /// navigation exactly as it does for the panel's own strokes.
  final ValueListenable<bool>? contentStrokeActive;

  /// Samples the VISIBLE composite color at a canvas point (P5), a press
  /// through one reading ([CanvasColourSamplerOpener]); null disables the
  /// eyedropper tool and Alt-picks.
  final CanvasColourSamplerOpener? openColourSampler;

  /// The colours a pick found none of on their way, where [contentOverride]
  /// draws what it is read from as the eyedropper comes over it — a sheet.
  /// The pick is made again once they are here.
  final Future<void>? Function()? coloursComing;

  /// R28 #9: the surface colors and their commit handlers. The paper is
  /// the PROJECT's (it goes out in exports); the pasteboard is the working
  /// environment around the stage. Null handlers hide the respective
  /// swatch.
  ///
  /// The paper stays a parameter because it belongs to the CUT on screen —
  /// a sheet panel and the drawing floor may legitimately differ. The two
  /// below describe the ROOM instead, and there is only one room.
  final int paperColor;
  final ValueChanged<int>? onPaperColorChanged;

  /// Whether the paper is ABSENT (F-114) — [paperColor] stays the kept
  /// colour for the next pick — and what 「없음」 does in its window. A null
  /// handler leaves the window's none button dead for the paper.
  final bool paperNone;
  final VoidCallback? onPaperNone;

  /// null = take it from [CanvasStageColors], which is what every panel
  /// inside the workspace does (유저, R4 #2). Pass a value only to mount
  /// this panel outside the shell — the dev fixtures and most tests.
  ///
  /// ⚠️It used to be a non-null parameter with a constant default, and the
  /// default is exactly what four of the five hosts silently got.
  final int? pasteboardColor;
  final ValueChanged<int>? onPasteboardColorChanged;

  /// The pasteboard's absence (F-114) and its 「없음」. null = from the
  /// scope, like [pasteboardColor].
  final bool? pasteboardNone;
  final VoidCallback? onPasteboardNone;

  /// Sets the pasteboard's size and whether it is there (I-109) — the two
  /// the pasteboard's colour window carries. Their values come from the
  /// scope ([CanvasStageColors]).
  final ValueChanged<PasteboardSize>? onPasteboardSizeChanged;
  final ValueChanged<bool>? onPasteboardInUseChanged;

  /// Whether this is a CANVAS-BASE panel — a sheet, the viewer, the cut
  /// envelope, the export preview: a page shown on the canvas panel, not
  /// the drawing floor. Its stage is not the drawing's room:
  ///
  /// - it has NO PASTEBOARD plane (유저 2026-09-25, F-179: 「타임시트패널등
  ///   캔버스 베이스 패널엔 페이스트보드가 없다는 뜻임」) — its paper is a
  ///   printed page, not a canvas with a drawing bound around it;
  /// - its backdrop is BLACK, whatever the project's is (유저 2026-10-03,
  ///   F-272: 「캔버스 베이스 패널들은 배경색 캔버스의 배경색 따라가는데, 그냥
  ///   검정색 고정/통일」). ↩️It reverses F-179's other half, 「배경색은 캔버스
  ///   패널의 배경색 따라가도록」, and R4 #2 before it.
  ///
  /// ONE flag for the two: both are said of the same panels, and a panel
  /// with its pasteboard off that still followed the project's backdrop is
  /// the very state F-272 was about.
  ///
  /// ⛔Not [pasteboardNone]: that one is the plane being ABSENT, which shows
  /// the checkerboard where it would be. A sheet has no such plane to be
  /// absent.
  final bool canvasBase;

  /// The BACKDROP behind the pasteboard (R3b): the stage's floor — thinnable
  /// since F-114 — or the alpha checkerboard while the preview toggle is on.
  /// It is what lies BEYOND the pasteboard now, not merely under it. null =
  /// from the scope.
  final int? backdropArgb;

  /// 캔버스 색 바꾸는곳 제일오른쪽에 배경색 바꾸는 버튼도 (유저, R3 #4). The
  /// pill carried the paper and the pasteboard and stopped there, which
  /// left the third plane of the same stage reachable only from a dialog.
  /// Null hides the swatch, like the other two.
  final ValueChanged<int>? onBackdropColorChanged;

  /// The backdrop's absence (F-114) and its 「없음」. null = from the scope.
  final bool? backdropNone;
  final VoidCallback? onBackdropNone;

  /// A colour window of the three planes closed: the colours its wheel
  /// passed came through the changed callbacks, shown, and the one it
  /// rests on is written now, once (F-620-Q1).
  final VoidCallback? onStagePlanesSettled;

  /// An eyedropper pick — the tool's tap and drag, and a held mapped
  /// button's live pick alike. ONE pick (I-15): the Alt-only pick that stood
  /// beside it is gone, because Alt switches to the eyedropper tool now.
  final ValueChanged<int>? onEyedropperPick;

  /// PEN-7a: the mapped-hold tool switch (canvas right/wheel-click
  /// mappings) — threaded through to the workspace's tool notifier.
  final void Function(CanvasTool tool)? onTemporaryToolHold;
  final void Function({required bool keep})? onTemporaryToolRelease;

  /// The app's one memory of a tool held — by a key, a mapped button, the
  /// pen's tail — and of what it sprang from ([ToolHoldMemory]): a tool in
  /// hand only while it is held is not a tool put down, so what the one put
  /// down holds open stays through it ([_BrushCanvasPanelState._putDown]).
  /// Null = no hold reaches this host, and every tool that comes is put
  /// down.
  final ToolHoldMemory? toolHold;

  /// PEN-7b: control-mode touch slots — the flip action funnel and the
  /// brush-size drag protocol.
  final void Function(String actionId)? onInvokeAction;
  final VoidCallback? onBrushSizeDragStart;
  final void Function(double upwardDelta, {required bool snap})?
  onBrushSizeDragUpdate;
  final VoidCallback? onBrushSizeDragEnd;

  /// The flip HUD's state, when the host shows one. The panel mounts the
  /// overlay above the gesture layer so the window lands in the same
  /// coordinates the gesture reports its anchor in.
  final FlipHudController? flipHud;

  /// Whether the panel mounts [flipHud]'s window. A host whose own list
  /// shows the rows and blocks steps and ticks through the controller and
  /// draws none — the export window's Cels list (I-153-Q2: 「보드가 이미 행과
  /// 블록을 보여 주므로 HUD는 띄우지 않고」).
  final bool drawsFlipHud;

  /// Floods the fill's range for a press (P6 · I-160); the panel commits
  /// what it lays through the exact stroke funnel. Null disables the fill
  /// tool.
  final FillRangeAt? fillRangeAt;

  /// 「연속 채우기」 (I-160): whether a held fill takes in every region its
  /// press passes over — asked as the press moves.
  final ValueGetter<bool>? fillsContinuously;
  /// The colour behind — the rail swatch's back slot: what the fill's
  /// gradient may run to (I-160-Q3) and what the shape tool fills the
  /// inside of its line with (I-190-Q4). Null where no hand draws.
  final ValueListenable<int>? colorBackground;

  /// Builds the stamp pieces of a finished SHAPE FILL — the AREA it fills,
  /// its outline and every copy a guide made of it together. Supplied by
  /// the host for the same reason [fillRangeAt] is — the fill's knobs live
  /// up there, and the panel commits whatever comes back. Null disables
  /// the shape fill.
  final List<BrushDab> Function(CanvasSelectionRegion area, int color)?
  shapeFillDabsFor;

  /// The RANGE a finished shape fill's area covers, held for its gradient
  /// when the fill's gradient is on (I-160: 「올가미로 범위고르고 그 다음
  /// 드래그」) — supplied by the host as [shapeFillDabsFor] is. Null lands
  /// the shape fill at once, gradient or not.
  final FillRange? Function(CanvasSelectionRegion area)? shapeFillRangeFor;

  /// What a region this panel shows asks ahead of a frame reading it — done
  /// once its runs are told, with no wait for the GPU here
  /// (`CanvasSelectionRegion.askRunsAhead`, which it is where null): the
  /// shape tool's area while it is dragged, the selection's ants
  /// ([AntsOnceTold]). A test that holds time still hands its own, as it
  /// does [fillRangeAt].
  final Future<void> Function(CanvasSelectionRegion region)? runsAskedAhead;

  /// Where the pill under a finished selection turns the select tile's
  /// mask knobs (I-165) — the knobs themselves are [brushToolState]'s,
  /// each select tile its own (I-190-Q8), read at lift. Null: that button
  /// is refused.
  final ValueChanged<SelectionMaskOptions>? onSelectionMaskOptionsChanged;

  /// A shape the canvas is asked for, whatever tool is in hand — a mask's
  /// (fx-masks-and-mattes).
  final CanvasShapeAsked? shapeAsked;

  /// The rows the pill under a finished selection lays out right of its own
  /// four ([CanvasSelectionPill.rows]) — the 색 편집 list's on the
  /// main canvas (I-191). Null: the pill wears its four alone.
  final SelectionPillRows? selectionPillRows;

  /// What the pill's ▲▼◀▶ press ([CanvasSelectionPill.nudge], I-200).
  /// Null: refused.
  final SelectionNudge? selectionNudge;

  /// The transform tool's settings — mode, scale anchor, resampler, mesh
  /// grid — turned by the box's pill too (I-165). Null keeps the defaults,
  /// which is what focused tests want.
  final ValueNotifier<TransformToolOptions>? transformOptions;

  /// The app-level selection channel (P9: Ctrl+D, arrow nudges), bound by
  /// the selection layer while a selection tool is active.
  final CanvasSelectionCommands? selectionCommands;

  /// The app-level text channel (R9-rest): the panel binds the hand it
  /// holds texts with, so the tool settings and the keys reach the text on
  /// the canvas. Null in a host that is not the app's canvas.
  final CelTextCommands? textCommands;

  /// What the next text set with the text tool starts as — and what setting
  /// a text leaves it as ([CelTextToolHost.options]). Null keeps the
  /// defaults.
  final ValueNotifier<TextToolOptions>? textToolOptions;

  /// Where a finished cut lands. Null in hosts that do not offer the tool
  /// (the cut variants are then inert rather than crashing).
  final CutPieceSlot? cutPieceSlot;

  /// The colour edit list's preview (I-164): the cels it holds are drawn as
  /// the row would leave them — this row's by its painter, the others in
  /// their own slots as a lift's are ([LiftedCel]). Null in hosts with no
  /// list.
  final PixelVerbPreview? pixelVerbPreview;

  /// The last drawing action: every stroke this canvas lands is held here,
  /// and 확정 lays it down again through the same funnel. Null in hosts
  /// that are not the cut's canvas — 재입력 lays on 「지금 레이어·지금
  /// 프레임」, which only that canvas has.
  final LastStrokeSlot? lastStroke;

  /// A finished cut outline — with every copy a symmetry guide made of it,
  /// as one region ([CanvasSelectionLayer.onCutOutline]) — for a host whose
  /// content is not a cel ([contentOverride]): the host lifts the piece from
  /// what it SHOWS. Null = the cut reads the active cel into [cutPieceSlot].
  ///
  /// 🗣️I-14 (유저 2026-09-11): 「뷰어패널의 잘라내기툴 사용 가능하도록」 —
  /// the media viewer answers it, at the page's own size.
  final OutlineDrawn? onCutContent;

  /// A finished cut outline while the cut tool reads what is SHOWN
  /// ([BrushToolState.cutSource]) — the host cuts it out of the one picture
  /// 「다른 이름으로 저장」 takes (I-163-Q1), and takes it off every visible
  /// layer when [takeWhatItCuts]. Null = a host that cannot draw that
  /// picture, and the cut says it found nothing.
  final void Function(
    CanvasSelectionRegion outline, {
    required bool takeWhatItCuts,
  })?
  onCutShown;

  /// The door a cut of the cel it stands on is taken through: past a
  /// picture that would not read this moment, asked of and taken anew once
  /// it reads (`takePastAnUnreadPicture` — card an-edit-can-start-from-an-
  /// empty-cel-when-its-room-file-misses-a-read-Q3 a). Null = a host with
  /// no such window: the cut is taken as it stands, and such a miss is an
  /// error told.
  final void Function(void Function() take)? pastAnUnreadPicture;

  /// What one finger does in THIS panel when the host answers the slot
  /// itself ([CanvasViewportGestureLayer.oneFingerAction]) — and the
  /// selection layer asks the tool door with the same answer
  /// ([AppInput.toolAcceptsPointer]), so a finger that pans here cannot also
  /// drag a cut. Null = the user's slot.
  ///
  /// ⚠️Those two read it and nothing else: the selection layer is the one
  /// tool layer a content host runs (the viewer lets the CUT through and no
  /// other tool). A host that lets another tool through asks that tool's
  /// layer the same way.
  final CanvasTouchDragAction? oneFingerAction;

  /// Whether this surface can run the SELECTED tool right now.
  ///
  /// 🗣️유저 2026-09-16 (F-80): 「작동 가능한 거면 해당 도구 작동시키고,
  /// 불가능하면 팬」 · 「법 통일할수있을거같은데」. It is ONE question, asked
  /// here, and every host answers it from what it already knows: the main
  /// canvas always runs the tool, a sheet runs it while its drawing is ON,
  /// and the viewer runs the CUT and nothing else (I-14 — it has nothing to
  /// draw on). False makes a plain primary press pan
  /// ([CanvasViewportGestureLayer.primaryPressPans]): a press no tool here
  /// can act on is a press asking to move the page.
  ///
  /// ⛔NOT [celEditable], NOT [rowAcceptsStrokes], and NOT 「there is no cel
  /// under the playhead」. Those say what is PAINTED and what a press may do
  /// to a ROW (H19 split them), and a press with no cel under it MAKES one
  /// ([onPressNeedsCel], I-10) — folding any of them in here would turn
  /// drawing on an empty frame into panning.
  ///
  /// ⚠️It does not decide what a FINGER does. That is [oneFingerAction],
  /// which the tool door reads as well, and the viewer pans on one finger
  /// even while the cut IS armed (I-14) — two questions, two answers.
  final bool runsTheSelectedTool;

  /// Stroke lifecycle for the host (R13-3): the stroke at pen-down,
  /// [StrokeInFlight.none] at stroke end/cancel — the session holds
  /// prerender warming while a stroke is live, and counts the cel a
  /// painting stroke draws as drawn (F-482).
  final ValueChanged<StrokeInFlight>? onStrokeInputActiveChanged;

  /// Where this panel holds up what a save lands first while it is
  /// mounted — the stroke its view's pen is in and the text in hand
  /// ([_landWorkInFlight]); see
  /// [InteractiveBrushEditCanvasView.strokeLander].
  final ViewHand<StrokeLander>? strokeLander;

  /// Selection-drag lifecycle for the host: the session holds prerender
  /// warming while it is live, as it does for a stroke. ↩️F-196: it also
  /// blocked frame seeks and cut switches (R15-⑤) — only a stroke does now.
  final ValueChanged<bool>? onSelectionInteractionChanged;

  /// False hides the rotate/flip toolbar controls and disables the
  /// rotation gestures — for hosts whose content layers speak zoom/pan
  /// only (the timesheet's ink and header-edit overlays).
  final bool allowViewRotation;

  /// False suppresses the marking tools' cursors (the drawing cursor, the
  /// fill's bucket, the text tool's caret) where the content under them
  /// cannot be drawn on — a
  /// paint cursor there is a false affordance: a strictly read-only host
  /// (the media viewer), and on the drawing canvas a row that is no drawing
  /// surface (the camera, a property lane, a data or reference row).
  ///
  /// 🗣️F-285 (유저 2026-10-17): 「카메라 레이어에선 그냥 기본커서로. 이런식으로
  /// 도구가 연관이 없는 곳에선 기본커서」 — the system's default stands there.
  final bool toolCursorsEnabled;

  /// False stands down the layers a tool takes the pointer through — the tap
  /// layer (the eyedropper's pick, the stamp) and the selection layer
  /// (select, move, cut, shape fill) — so a press reaches the content. For
  /// content a press only STOPS: playback.
  ///
  /// 🚨T28-c (유저): 「뭘 누르든 입력이 존재하면 정지 … 입력 일 안함」. Playback
  /// swapped the content and left these layers to the tool alone, so over
  /// the playing picture the eyedropper picked a colour and the selection
  /// tools took the press, and nothing stopped (board
  /// `playback-tap-taken-by-tool-layer`).
  ///
  /// ⛔Not the media viewer's way of running no tool, handing the panel an
  /// inert [brushToolState]: to the panel that is a tool SWITCH (it abandons
  /// a polygon being traced) and the shell bars read the brush colour off
  /// it, while playing and stopping change no tool. Nor [toolCursorsEnabled]:
  /// the viewer shows no cursor and still runs the cut, and a cursor takes
  /// no press.
  final bool toolInputEnabled;

  /// False when the host has nothing on its stage yet — the media viewer
  /// with no file open (유저 F-77: 「뷰어패널 열린거 없으면 확대나 스크롤바같은
  /// 조작 버튼 비활성화」). Every view control keeps its place and goes
  /// disabled: fit, 1:1, the zoom steps, the zoom readout and both panbars.
  ///
  /// ⚠️Its own question. [allowViewRotation] answers "does this host have
  /// the control at all" (false HIDES it); this answers "is there a view to
  /// operate right now" (false DISABLES it in place).
  final bool hasContentToView;

  /// Which panbars the view wears. With none its lanes go with them, and
  /// so does what they hid of the window ([CanvasStage]).
  final CanvasPanbars panbars;

  /// Whether the view wears its pill. Without it the band it floats in goes
  /// too, and the artwork has the whole window ([_framingInsets]).
  ///
  /// The one canvas with none is the first launch's, to try the pen on:
  /// drawn for the user as white paper and nothing on it, and settled so
  /// (🗣️유저 2026-12-20, the-first-run-window-tries-the-pen: 「좋아
  /// 그렇게하자」).
  final bool pill;

  /// Whether the pill keeps its 1:1 out where it is seen, as the floor's
  /// does — folded only for room — instead of behind the gear.
  ///
  /// 🗣️F-315 (유저 2026-10-08): 「뷰어패널에 1:1 보기버튼 넣고, 그거 동일하게
  /// 다른 임포트/익스포트창에서도 뷰어패널 기반으로 쓰고있으니 법 통일해서
  /// 적용되도록」 — the panels that show a FILE, where a pixel of it is what
  /// is looked at: the viewer and the export window's preview.
  final bool oneToOneOnPill;

  @override
  State<BrushCanvasPanel> createState() => _BrushCanvasPanelState();
}

/// The stand-in when no host owns the transform settings (focused tests).
/// Const in spirit — nothing ever writes it, so one instance for the
/// process is correct and it is never disposed.
final ValueNotifier<TransformToolOptions> _defaultTransformOptions =
    ValueNotifier(TransformToolOptions.defaults);

class _BrushCanvasPanelState extends State<BrushCanvasPanel>
    with SingleTickerProviderStateMixin {
  // The viewport (Round 6): own, owner's, published, and the editor size.
  late final _CanvasPanelViewport _viewportState = _CanvasPanelViewport(this);

  // What a hand presses on that view.
  late final _CanvasPanelViewVerbs _viewVerbs = _CanvasPanelViewVerbs(this);

  /// The view the canvas's picture stands at — what is drawn over it is
  /// drawn through it ([PictureUpView]).
  final PictureUpView _pictureUp = PictureUpView();

  /// What the canvas's pictures go up together by ([PicturesUpTogether]).
  final PicturesUpTogether _picturesUp = PicturesUpTogether();

  /// Where the canvas's picture is left up for the screen that takes its
  /// place — at a cut a run crosses, at Play and at Stop ([PicturesLeftUp]).
  final PicturesLeftUp _picturesLeftUp = PicturesLeftUp();

  /// The view what stands on the canvas's coordinates is drawn through:
  /// the view its picture stands at, the view being as it is
  /// ([PictureUpView.standing]).
  CanvasViewport get _viewShown =>
      _pictureUp.standing(_viewportState._viewport);

  /// What [_viewShown] moves by: the picture standing at another view, and
  /// the view itself ([_CanvasPanelViewport.moved]).
  late final Listenable _viewShownMoves = Listenable.merge([
    _pictureUp,
    _viewportState.moved,
  ]);

  /// What [build] gives for [_viewShown], built again as it moves
  /// ([_viewShownMoves]) — the panbars, and the controls and the overlay a
  /// host lays on the canvas.
  Widget _onThePicture(
    Widget Function(BuildContext context, CanvasViewport viewport) build,
  ) => ListenableBuilder(
    listenable: _viewShownMoves,
    builder: (context, _) => build(context, _viewShown),
  );


  // The book (F-201): the page its reader is on, kept true to the view.
  late final _CanvasPanelBook _bookState = _CanvasPanelBook(this);

  /// The brush stroke in progress, if any; while one is, the viewport
  /// gesture layer ignores wheel zooms and new pans so they cannot disturb
  /// the stroke.
  StrokeInFlight _stroke = StrokeInFlight.none;

  bool get _strokeActive => _stroke != StrokeInFlight.none;

  /// True while a selection marquee/move drag is in progress (P9) — holds
  /// viewport gestures exactly like a stroke.
  bool _selectionDragActive = false;

  /// True while a drag that takes a finger as its MODIFIER is in progress
  /// — a transform handle's, a move's, a marquee's. Narrower than
  /// [_selectionDragActive] on purpose: it is the only state in which
  /// touch is locked out of the viewport as well.
  bool _modifierTouchDragActive = false;

  /// True while the text tool follows a press — a text moved, sized or
  /// turned, letters selected, a box traced: the viewport's gestures hold
  /// as they do for a stroke.
  bool _textDragActive = false;

  CanvasAutoFrameRequest? _pendingAutoFrame;


  /// The AIM: the pointer's panel-local position, for every tool cursor —
  /// the brush ring, the bucket, the dropper and its swatch, the stamp's
  /// ghost. One writer (the census), every cursor a reader.
  ///
  /// The eyedropper used to have a second notifier beside this one, holding
  /// the position AND the colour sampled under it on every pointer event.
  /// F-130 retired it: the swatch reads this aim and samples in its own
  /// `paint`, once per frame (`eyedropper_swatch_painter.dart`).
  final ValueNotifier<_Aim?> _toolCursorHover = ValueNotifier<_Aim?>(null);

  /// How the pen at the aim is held — its lean and its twist — for the brush
  /// outline, which shows the tip that pose lays down (F-176-Q7, 유저
  /// 2026-10-21 「펜을 따라 바뀐다」). Written beside the aim by the same
  /// census, from the same event; a mouse writes no pose.
  final ValueNotifier<PenPose> _penPose = ValueNotifier<PenPose>((
    lean: null,
    twist: null,
  ));

  /// 🚨★★★F-33: the stamp's AIM — what a click there would press — which
  /// the ghost is laid from ([_showStampGhost]). A notifier, so a hover
  /// re-lays the ghost without rebuilding the panel.
  ///
  /// ↩️It was what the surface painter drew as the ghost — a listenable so a
  /// hover repainted the painter instead of making a new one per position
  /// ([_activeSurfacePainter]'s token) — holding an image borrowed from the
  /// piece, until brush-fidelity-Q9 (유저 2026-10-18 「통일하면 좋음」) moved
  /// the stamp ghost to the overlay's pre-blended tiles.
  final ValueNotifier<CutStampPreview?> _stampPreview =
      ValueNotifier<CutStampPreview?>(null);

  /// TS1: the channel the selection layer publishes its FLOAT on, and the
  /// composite underlay reads. Owned here because it outlives both — the
  /// selection layer is mounted and unmounted by tool changes, and the
  /// underlay is rebuilt by the host.
  final SelectionFloatOverlay _selectionFloat = SelectionFloatOverlay(null);

  /// Where a float lifted off the active row shows ([LiftedFloat.showsOn]):
  /// with a composite behind this canvas it goes into it, at that row's
  /// depth; without one the selection layer draws it itself.
  SelectionFloatOverlay? get _activeRowFloatSlot =>
      widget.viewportUnderlayBuilder == null ? null : _selectionFloat;

  /// The march of every ant on this canvas: the selection layer's, and those
  /// this panel paints when NO such layer is mounted (R28-S) — the region
  /// belongs to the document, so it keeps showing while the brush/eraser/fill
  /// is armed (R26 #18).
  late final AntsMarch _march = AntsMarch(this, _pictureUp);

  /// Whose ants are up — the selection's, drawn by the idle ants or by the
  /// selection layer, whichever is mounted: one at a time, so a tool that
  /// swaps them shows the one up without asking again.
  late final _antsTold = AntsOnceTold(_runsAskedAhead);

  /// The stage's outer surfaces, RESOLVED: this panel's own parameters when
  /// it was given them, otherwise the shell's [CanvasStageColors] — and
  /// black on a [BrushCanvasPanel.canvasBase] panel, whatever either says.
  ///
  /// Resolved into fields rather than read at each use, because the reads
  /// happen inside memo builders called from `build` and one of them
  /// (`didUpdateWidget`) runs outside it — a scope lookup wants a lifecycle
  /// hook, not an arbitrary call site.
  late int _stageBackdropArgb;
  late int _stagePasteboardArgb;
  late bool _stageBackdropNone;
  late bool _stagePasteboardNone;
  late PasteboardSize _stagePasteboardSize;
  late bool _stagePasteboardInUse;

  /// How far the pasteboard reaches past the paper (I-109).
  PasteboardReach get _stagePasteboardReach => PasteboardReach.of(
    size: _stagePasteboardSize,
    inUse: _stagePasteboardInUse,
  );

  /// The wall of the canvas this panel edits — what its tools keep to.
  PasteboardWall get _stagePasteboard =>
      widget.canvasSize.pasteboardAt(_stagePasteboardReach);

  /// What lies on this panel, where it lies on the floor — null anywhere
  /// else, and nothing lies on it there.
  ///
  /// Read from the tree rather than taken as a parameter, for the reason
  /// [CanvasFloorInsets] was built on: five hosts mount this panel and the
  /// question is about WHERE, not about who mounted it.
  ///
  /// 🗣️F-515 (유저 2026-10-31): 「다른 캔버스나 메인뷰어랑 법 통일해서 배경이면
  /// 바닥이나 상단에 도킹된 패널이나 좌우에 생길수있는 알약이나 패널등 그걸
  /// 기준으로 영역 정하도록」. ↩️Each host read it and handed it on, and a
  /// host that did not was a panel lain on without knowing: the floor's
  /// viewer stood its bars under them, and a timesheet or a conte laid on
  /// the floor stopped with its foot under the timeline.
  ///
  /// ↩️Whether it was the floor at all was read apart, depending on nothing,
  /// so that learning one bool would not rebuild the panel through a rail's
  /// drag. The floor's panels rebuilt through it all the same, by their
  /// hosts; a panel on the floor frames by these numbers.
  CanvasFloorInsets? _floor;

  /// Whether this panel is the one LYING ON THE FLOOR — which decides
  /// whether its pill lays its whole vocabulary out or keeps it folded
  /// behind the gear (유저 확정 2026-08-13: 「바닥 둘만」).
  bool get _onFloor => _floor != null;

  /// What the view keys drive, as the floor hands it ([CanvasFloorInsets
  /// .viewCommands]) — this panel's presses bound while it lies there
  /// (F-623), none anywhere else.
  CanvasViewCommands? _viewCommands;

  /// The edges of this panel's box that other panels are lying on — of the
  /// split [canvasVisibleRect] describes, what is not part of the window the
  /// artist looks through.
  ///
  /// In the box the window's strips leave of it ([_floorStrips]).
  EdgeInsets get _floorCover => _floor?.insets ?? EdgeInsets.zero;

  /// See [CanvasFloorInsets.strips].
  EdgeInsets get _floorStrips => _floor?.strips ?? EdgeInsets.zero;

  /// How thick this panel's bars are — the panbars and any bar inside it,
  /// which the panel tells through [AppScrollbarLaneScope].
  ///
  /// 🗣️F-440 (유저 2026-10-23): 「뒷 배경에 깔리는 패널만 두꺼운 스크롤바
  /// 사용. 나중에 콘티용지패널을 뒤에 깔수있게 할거기 때문에 입구를
  /// 그런식으로 설계」 — so the answer is the FLOOR's ([_onFloor]): whatever
  /// panel lies there takes the thick bar, and the same panel docked takes
  /// the lane its seat gives (the thin one, outside any scope). ⛔Not a
  /// second scope at the workspace's floor: the floor would then be said
  /// twice, and a floor stood up without one would draw the thin bar.
  late double _lane;

  /// How thick the panbars' own lanes stand: [_lane], or none where the
  /// view wears no panbars ([BrushCanvasPanel.panbars]).
  double get _panbarLane =>
      widget.panbars == CanvasPanbars.none ? 0 : _lane;

  /// The MERGED-mode surface painter, kept ALIVE across rebuilds.
  ///
  /// 🐛It was rebuilt on every call, and the stack gated its entire
  /// composite on `!identical(oldDelegate.activeSurfacePainter,
  /// activeSurfacePainter)` — as `FramePictureView` now stands its live rows
  /// again on the same test (`_sameLive`). A fresh instance every build makes
  /// that test unconditionally true, so ANY rebuild of this panel — a pan
  /// frame, a
  /// tool switch, an unrelated notify — redrew the paper, every layer, the
  /// onion ghosts and a `saveLayer` per group buffer. Measured: ten
  /// rebuilds, ten distinct painters.
  ///
  /// ⚠️Reuse is not merely cheaper, it is more correct: the painter passes
  /// `repaint: Listenable.merge([...])` to `CustomPainter`, so a new one per
  /// frame also churned a subscription per frame.
  ///
  /// The token is what the painter DRAWS — the surface it reads and the cel
  /// it is scoped to. A commit swaps the surface and the memo falls.
  BitmapSurfacePainter? _memoActiveSurfacePainter;
  _PainterToken? _activeSurfacePainterToken;

  // ── the tool cursor: its own object, in its own file ────────────────
  //
  // A collaborator (brush/canvas_panel/canvas_panel_tool_cursor.dart, a part of this library).
  // The State keeps the entry points its build tree calls.
  late final _CanvasPanelToolCursor _toolCursor = _CanvasPanelToolCursor(this);

  /// The rows the composite draws from a surface held beside the one this
  /// canvas draws ([CanvasFloats.liftedRows]): a lift's (I-37 · F-329), and
  /// the colour edit list's preview's, with nothing floating (I-164). The
  /// row this canvas draws takes its own through [_activeSurfacePainter].
  Map<BrushFrameKey, LiftedCel> _rowsHeldBeside() {
    final previewed = widget.pixelVerbPreview?.cels() ?? const {};
    if (previewed.isEmpty) {
      return _lift.liftedRows;
    }
    final own = widget.coordinator?.activeFrameKey;
    return {
      for (final MapEntry(:key, :value) in previewed.entries)
        if (key != own) key: (surface: value, float: null),
      ..._lift.liftedRows,
    };
  }

  BitmapSurfacePainter? _activeSurfacePainter() {
    // ★THE CEL QUESTION, NOT THE ROW'S (H19): a lane refuses the STROKE,
    // it does not empty the canvas.
    final coordinator = widget.celEditable ? widget.coordinator : null;
    final overlay = widget.activeStrokeOverlayModel;
    if (coordinator == null || overlay == null) {
      _memoActiveSurfacePainter = null;
      _activeSurfacePainterToken = null;
      _text.floatOver(null);
      ShownCels.instance.hide(this);
      return null;
    }
    final identity = widget._activeSurfaceIdentityFor(coordinator);
    // 🚨★★★**AN OPEN MOVE SESSION IS PART OF WHAT THIS PAINTER DRAWS**, so
    // it is part of the token: the hole is a derived surface the session
    // holds, and opening or closing one has to drop the memo exactly as a
    // commit does. ⛔Substituting it AFTER the comparison would serve the
    // cel's own pixels for one more frame — the flash 유저 named as the
    // absolute condition of this round: 「조작 전/중/후가 빈 프레임
    // 존재안하고 눈에 보이는 결과가 달라지지 않는건 절대조건」.
    //
    // ⛔And only the interactive painter reads it. The cel itself is
    // untouched, so every other surface that shows this drawing — the
    // timeline's thumbnail, the storyboard, playback, a neighbour's onion
    // skin — keeps showing the picture as it stands, which is what an
    // uncommitted edit should look like from outside the tool.
    //
    // 🚨AND SO IS A TEXT THE TEXT TOOL HOLDS (R9-rest): the cel with that
    // text laid in as it is shown — typed, dragged or set differently, and
    // not on its cel until it lands (`CelTextSession`). The two never meet:
    // each is its own tool's, and another tool in hand lands either.
    //
    // And the colour edit list's preview (I-164), which the list holds
    // while it is open — over the canvas, so no tool runs under it.
    final held = identity == null
        ? null
        : _lift.holedSurfaceFor(identity.key) ??
              _text.shownSurfaceFor(identity.key, identity.surface) ??
              widget.pixelVerbPreview?.cels()[identity.key];
    // F-344: what floats over the text tool's hole, made for the cel this
    // painter draws.
    _text.floatOver(identity);
    final token = identity == null || held == null
        ? identity
        : (surface: held, key: identity.key, fx: identity.fx);
    if (token == null) {
      _memoActiveSurfacePainter = null;
      _activeSurfacePainterToken = null;
      ShownCels.instance.hide(this);
      return null;
    }
    if (_memoActiveSurfacePainter != null &&
        _drawsTheSame(token, _activeSurfacePainterToken)) {
      return _memoActiveSurfacePainter;
    }
    _activeSurfacePainterToken = token;
    // The canvas says which cel it shows — the one the steps of an undo
    // are read ahead for — and that it draws no picture of a tile: the
    // engine lays the row from its tiles, so none is made ahead. ↩️It said
    // through what it painted them, its texts laid, while its stack drew
    // pictures (till 2026-11-12).
    ShownCels.instance.show(this, token.key.cel, pictured: null);
    return _memoActiveSurfacePainter = BitmapSurfacePainter(
      // ★DRAWN WITH ITS TEXTS LAID. They are laid per TILE, so a dab
      // re-lays the one tile it changed and the rest of the cel answers
      // from memory.
      surface: token.surface,
      overlayModel: overlay,
      // The stack painter applies the viewport itself, so the surface
      // painter draws in canvas space.
      showTransparentBackground: false,
      lineage: token.key.cel,
      landingPreview: _text.float,
    );
  }

  // ── the shell bars: their own object, in their own file ─────────────
  //
  // A collaborator (brush/canvas_panel/canvas_panel_shell_bars.dart, a part of this library).
  // The State keeps the entry points its build tree calls.
  late final _CanvasPanelShellBars _shellBars = _CanvasPanelShellBars(this);

  /// What the deck over the canvas keeps as built, and from what
  /// ([keptWhileSame]) — what lies on the view and shows no frame
  /// (`_PanelBuild._gestureLayer`).
  final Map<Symbol, Kept<Object?>> _deckKept = {};

  /// The door a collaborator rebuilds through - setState is protected,
  /// and a collaborator is not a subclass.
  void _rebuild(VoidCallback fn) => setState(fn);

  /// The brush in hand NOW — see [BrushCanvasPanel.brushToolState].
  BrushToolState get _inHand =>
      widget.brushToolState?.value ?? BrushToolState.defaults;

  /// The brush the canvas WORKS WITH: the one in hand — or, while a shape is
  /// asked of it ([BrushCanvasPanel.shapeAsked]), that shape's tile of the
  /// select tool, whatever is in hand. So the shape is traced as a selection
  /// is, under its cursor and over its content, with every tool's own layer
  /// out of its way; only what a finished outline is for is the asker's
  /// ([_selectionLayer]).
  BrushToolState get _brush => switch (_shapeAsked) {
    null => _inHand,
    final shape => _inHand.copyWith(
      tool: CanvasTool.select,
      selectShape: shape,
    ),
  };

  CanvasShapeKind? get _shapeAsked => widget.shapeAsked?.shape();

  /// The gradient knobs of the fill in hand and the colour behind they may
  /// run to (I-160) — the fill tool's, or the shape tool's own (I-190-Q6,
  /// [BrushToolState.activeFillGradient]) — asked as a held fill lifts and
  /// as its gradient is dragged; none where no colour is behind
  /// ([BrushCanvasPanel.colorBackground]).
  ValueGetter<FillGradientInHand>? get _fillGradient =>
      switch (widget.colorBackground) {
        final behind? => () => (
          options: _brush.activeFillGradient,
          sub: behind.value,
        ),
        null => null,
      };

  /// Whether the fill in hand lays a gradient: its knobs say so and a
  /// colour is behind for it to run to ([_fillGradient]).
  bool get _aGradientIsInHand =>
      _fillGradient?.call().options.enabled ?? false;

  /// The brush as a stroke, a fill or a pressure curve reads it when it
  /// runs — the view's getter, a tear-off of this State.
  BrushEditCanvasInputSettings _inputSettingsNow() => _brush.toInputSettings();

  /// The door a layer over the drawing view asks in the view's stead — the
  /// shape tool's and the text tool's — answering 「go on」: on a frame with
  /// no cel by making one, on a held cel that gives way by making its own
  /// (I-113), and at once on a cel that stays.
  ///
  /// 🚨WHOEVER HEARS THE PRESS ASKS FOR THE CEL, AND ONLY ONE DOES (I-10).
  /// The drawing view stands down in place, or would draw, under a layer
  /// that takes the press. Where a cel IS there and its row takes no marks,
  /// or nothing stands here at all, the tool's entrance speaks
  /// ([_CanvasPanelTap.pressNoLayerHears]) and this is null — a second
  /// question would say it twice.
  bool Function()? get _markDoorOverTheView {
    final door = widget.onPressNeedsCel;
    if (widget.coordinator == null || door == null) {
      return null;
    }
    if (!widget.celEditable) {
      return door;
    }
    final ownCel = widget.markMakesItsOwnCel;
    if (!widget.rowAcceptsStrokes || ownCel == null) {
      return null;
    }
    // A cel that stays is drawn on as it stands — where its picture reads.
    return () => ownCel() ? door() : _anEditMayBegin();
  }

  /// Whether an edit of [cels] — the cel this panel stands on where none
  /// are named — may begin ([BrushCanvasPanel.anEditMayBegin]): false where
  /// a picture of one would not read, the shell's window up over it.
  bool _anEditMayBegin([Iterable<BrushFrameKey>? cels]) {
    final ask = widget.anEditMayBegin;
    final coordinator = widget.coordinator;
    if (ask == null || coordinator == null) {
      return true;
    }
    return ask(cels ?? [coordinator.activeFrameKey]);
  }

  /// The structure the last build was made for — see
  /// [BrushCanvasPanel.structureOf].
  ///
  /// ⚠️Taken in [initState], not by a lazy initializer: the first read is
  /// the first CHANGE, and a lazy one would take the new brush as the old.
  late (CanvasTool, CanvasShapeKind?) _builtFor;

  /// The structure of the build on screen: [_builtFor] is another between a
  /// tool's change and the build it asks for, and a press then is that
  /// build's ([PressesWaitForTheFrame.isLaidOut]).
  (CanvasTool, CanvasShapeKind?)? _laidOutFor;

  /// The tool and shape last PUT DOWN in hand — what the open trace, a
  /// range held for a gradient, the transform box and the text in hand
  /// belong to, and so whose layer the deck mounts
  /// ([_CanvasPanelSelection.selectionLayerMounted],
  /// [_CanvasPanelText.layerMounted]). A tool in hand only while it is
  /// held ([BrushCanvasPanel.toolHold]) puts nothing down: under a live
  /// hold this stays as it was ([_followStructure]) — ⛔not read off the
  /// brush then, which a sheet hands as none under a tool it does not run —
  /// and a panel that mounts under one takes the tool the hold sprang from.
  /// ⚠️Taken in [initState], as [_builtFor] is.
  ///
  /// 🗣️a-lone-alt-tap-leaves-the-held-range-deaf-Q1 (유저 2026-12-11):
  /// 「누르는 동안만 바뀌는 도구는 내려놓기가 아니다 — 범위 · 다각형이 남는다」.
  /// Alt tapped alone over a held range brought the eyedropper and took it
  /// back, and the range went with that switch: the next drag picked a new
  /// range instead of laying the gradient. ↩️The layers were mounted by the
  /// tool in hand, so that same tap took an open box's layer away and
  /// landed the box — and a text being typed with it (card
  /// an-alt-tap-lands-an-open-transform-box).
  late (CanvasTool, CanvasShapeKind?) _putDown;

  /// The tool and shape whose layer the deck mounts: the one put down
  /// ([_putDown]) — or, while a shape is asked of the canvas, the one that
  /// traces it ([_brush]), whatever is in hand or held.
  (CanvasTool, CanvasShapeKind?) get _standing => _shapeAsked == null
      ? _putDown
      : BrushCanvasPanel.structureOf(_brush);

  /// [layer], that of the tool that stands ([_standing]), hearing the
  /// pointer while that tool is the one in hand: under a hold it stands,
  /// drawn, and every press is the held tool's.
  ///
  /// ⚠️Read at the build, not at the hit test: the held tool's own layer
  /// comes with the same build, so there is no moment a press falls through
  /// both to the drawing view.
  Widget _heardInHand(Widget layer) =>
      IgnorePointer(ignoring: _brush.tool != _standing.$1, child: layer);

  /// Whether a mark may begin on the cel this panel stands on
  /// ([_anEditMayBegin]). What is open over the cel lands first — the
  /// transform box, the text in hand — and the mark goes on the cel as that
  /// leaves it: a tool PICKED landed it as it came (F-615-Q2), so only one
  /// that is held, the eraser of the pen's tail or of a button, finds
  /// anything open here (「누르는 동안 쥔 도구로 캔버스를 눌렀을 때는 그
  /// 도구의 일이 먼저다」, the cost 유저 took with
  /// a-lone-alt-tap-leaves-the-held-range-deaf-Q1).
  ///
  /// 🗣️F-615-Q1 (유저 2026-11-19, 「누름은 착지만」): a box over a range
  /// lands behind the wait window, which takes the pointer — that press has
  /// landed it, and marks nothing.
  bool _aMarkMayBegin() {
    if (widget.selectionCommands case final selection? when selection.isOpen) {
      selection.landPendingMoveThen(() {});
      StepUnderWay.instance.settle();
      if (selection.isOpen) {
        return false;
      }
    }
    _text.tool.confirm();
    return _anEditMayBegin();
  }

  /// [BrushCanvasPanel.openColourSampler] with the cels as this panel shows
  /// them ([_celsAsShown]) — null where nothing samples. The reading of the
  /// press under way where one picks ([_holdReadingFor]), for the pick and
  /// for the swatch beside it alike, and one opened on what is shown now
  /// everywhere else.
  int? Function(CanvasPoint point)? get _colourAt =>
      switch (widget.openColourSampler) {
        null => null,
        final open => (point) =>
            (_pressReading?.colourAt ?? _readingOf(open))(point),
      };

  /// The picture this canvas shows now, for as long as the answer is held:
  /// the cut's as [open] has it, and the cels this panel draws itself.
  int? Function(CanvasPoint point) _readingOf(CanvasColourSamplerOpener open) {
    final sample = open();
    final cels = _celsAsShown();
    return (point) => sample(point, cels);
  }

  /// What the press that is picking reads, from its first pick to its lift
  /// — null while none picks.
  ///
  /// 관제 2026-12-22 「가 안으로 짓는다」 — After Effects 27 looked at: every
  /// eyedropper there reads the colour on the screen, and a drag of one
  /// changes nothing till it lifts. Ours follows the drag, so the picture is
  /// held for it: read anew at each move, a colour the picks turn the
  /// picture by would be handed back what it had just made.
  ({int pointer, int? Function(CanvasPoint point) colourAt})? _pressReading;

  /// Holds the picture as it is shown now for [pointer]'s press to pick
  /// from till it lifts, where it holds none yet.
  void _holdReadingFor(int pointer) {
    if (_pressReading?.pointer != pointer) {
      _pressReading = switch (widget.openColourSampler) {
        null => null,
        final open => (pointer: pointer, colourAt: _readingOf(open)),
      };
    }
  }

  /// [pointer] lifted: the next press, and the swatch, read what is shown
  /// then.
  void _letGoOfReading(int pointer) {
    if (_pressReading?.pointer == pointer) {
      _pressReading = null;
    }
  }

  /// The cels this panel draws itself, as it draws them — read off what it
  /// hands the composite: the row in hand's painter with what floats over
  /// it (a lift's float, the text in hand), and the rows held beside it
  /// ([_rowsHeldBeside]).
  ///
  /// The row's colour keys are none here: its chain runs over the pixel a
  /// pick reads, as over a stored cel's.
  ///
  /// ↩️The colour edit list's preview was read as the cels under it (공통
  /// 2026-12-22, I-235): 대상 색 변환's window picks the target while that
  /// row's preview is up, and each move of a drag took what the one before
  /// had turned the colour into. A press holds what it was made on now
  /// ([_pressReading]), and a pick is of what is shown there as everywhere.
  ///
  /// ⚠️What floats is asked of a row as the pick comes to it, not of every
  /// row held: a row that shows its landing makes the first one waited
  /// ([_LandingsShown.shownOn], H108), and one whose eye is off
  /// has made none.
  HeldCels _celsAsShown() {
    RowFloat? floating(BrushFrameKey key, SelectionFloatPaint? float) =>
        float?.shownOn(const [], canvasToRow: _lift.canvasToRowOf(key));
    final own = widget.coordinator?.activeFrameKey;
    final painter = _memoActiveSurfacePainter;
    final beside = {
      for (final MapEntry(:key, :value) in _rowsHeldBeside().entries)
        key.cel: (key: key, held: value),
    };
    return (row, picture) {
      if (own != null && painter != null && own.cel == (row, picture)) {
        return shownWith(
          painter.surface,
          painter.floatsOver(floating(own, _selectionFloat.value)),
        );
      }
      return switch (beside[(row, picture)]) {
        null => null,
        (:final key, :final held) => shownWith(held.surface, [
          ?floating(key, held.float?.value),
        ]),
      };
    };
  }

  /// A brush change reaches the tree only when the tool or its shape moved.
  void _handleBrushChanged() {
    // The line from the last stroke is the painting tools' (I-119): it goes
    // with them, and comes back with them while its key is held.
    _line.refresh();
    penTipsMadeAhead(_brush.shape);
    if (_followStructure() && mounted) {
      setState(() {});
    }
  }

  /// Whether the tool or its shape moved since the last build. And where
  /// the tool or shape PUT DOWN moved ([_putDown]) — a hold moves the hand
  /// only — cancels the open trace (the polygon being traced, the shape
  /// waiting for its angle — I-190-Q5), and lets go of an outline held for
  /// its gradient (I-160) by the same law.
  ///
  /// 유저 확정: an open polygon trace survives a frame change and a CUT
  /// change, but putting the TOOL or the SHAPE down cancels it.
  ///
  /// Watched here rather than in the selection layer, which is where the
  /// trace is drawn: that layer does not mount for the painting tools, so
  /// on "polygon half-drawn, user picks the brush" it is being disposed
  /// rather than updated and a check inside it never runs.
  ///
  /// And so is a shape asked of the canvas let go of
  /// ([BrushCanvasPanel.shapeAsked]): it is waited for as the open trace is.
  bool _followStructure() {
    final inHand = BrushCanvasPanel.structureOf(_inHand);
    if (widget.toolHold?.sprangFrom == null && inHand != _putDown) {
      _putDown = inHand;
      widget.selectionCommands?.abandonTrace();
      _holdNow?.letGo();
      widget.shapeAsked?.letGo();
    }
    final structure = BrushCanvasPanel.structureOf(_brush);
    if (structure == _builtFor) {
      return false;
    }
    _builtFor = structure;
    return true;
  }

  /// A shape was asked of the canvas, or is waited for no more: what was
  /// being traced is neither the tool's nor the asker's now.
  void _onShapeAsked() {
    widget.selectionCommands?.abandonTrace();
    _holdNow?.letGo();
    if (_followStructure() && mounted) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _saveKeeper?.up(_landWorkInFlight);
    _hearTheHand();
    _stampPreview.addListener(_showStampGhost);
    // The softness is read where it is used, so nothing rebuilds this panel
    // when it moves — the one thing the ghost is made of that it has to
    // hear for itself ([_askTheGhostAgain]).
    _hearTheMask();
    widget.contentMarks?.changes
      ?..addListener(_askTheGhostAgain)
      ..addListener(_text.contentMoved);
    CanvasViewHold.held.addListener(_onViewHoldChanged);
    _line.bind();
    _viewportState._listenedViewport = _viewportState.viewportNotifier
      ..addListener(_viewportState.handleViewportMovedByOwner);
    _bookState.bind();
    widget.selectionCommands?.addListener(_selectionSeat.handleSelectionChannelChanged);
    _text.bind();
    _onStage.bind();
    _builtFor = BrushCanvasPanel.structureOf(_brush);
    final sprangFrom = widget.toolHold?.sprangFrom;
    _putDown = sprangFrom == null
        ? BrushCanvasPanel.structureOf(_inHand)
        : BrushCanvasPanel.structureOf(_inHand.copyWith(tool: sprangFrom));
    widget.brushToolState?.addListener(_handleBrushChanged);
    widget.shapeAsked?.changes.addListener(_onShapeAsked);
    // Its small circles' tables, made ahead of its first stroke: the brush
    // in hand changing makes them for the next ([_handleBrushChanged]).
    penTipsMadeAhead(_brush.shape);
    _selectionSeat.bindSelectionHistoryRecorder();
    _bindCutPasteHandler();
    _installedReinputHandler = _reinputLastStroke;
    widget.lastStroke?.reinputHandler = _installedReinputHandler;
    _bindCelPixelRevision();
    _pictureUp.addListener(_tellTheAnts);
    _antsTold.addListener(_tellTheAnts);
    _syncIdleAnts();
  }

  /// The cel-edit signal this panel listens on, remembered so it can be
  /// released from the object it was taken on.
  ValueListenable<int>? _listenedCelPixels;

  /// What says a cel came to hold a picture, or holds none now, remembered
  /// the same way ([_listenedCelPixels]).
  ValueListenable<int>? _listenedCelContent;

  /// What says a cel would not read, or reads again, remembered the same way
  /// ([_listenedCelPixels]).
  ValueListenable<int>? _listenedCelReads;

  /// The colour edit list's preview this panel listens on, remembered the
  /// same way ([_listenedCelPixels]).
  PixelVerbPreview? _listenedPreview;

  /// 🚨★★★A CEL EDIT HAS TO REACH THE CANVAS THE SAME WAY WHOEVER MADE IT.
  ///
  /// A stroke commit worked because THIS panel makes it: `_commitSourceStroke`
  /// ends in `setState`, the build re-evaluates
  /// [_activeSurfacePainter], its token no longer matches the surface the
  /// store now holds, and the memo falls. Nothing about that is the stroke's
  /// — it is just that the initiator happened to be the widget that draws.
  ///
  /// 색 변환 and 픽셀 비우기 are pressed on the TIMELINE. They write the same
  /// surfaces through the same coordinator and fire the same invalidation,
  /// and every cache downstream honoured it — but no rebuild ever reached
  /// here, so the memo kept a painter bound to the PRE-EDIT surface and the
  /// canvas went on drawing pixels the store had already replaced.
  ///
  /// 유저 2026-08-27: 「여전히 해당 프레임에서 픽셀삭제누르면 반영안됨. 캔버스
  /// 여전히 그림 남아있음. **다만 타임라인 재 굽기 들어가는거보면 역시
  /// 데이터적으로는 삭제 잘 한거 맞음**」 — the data was right and only this
  /// widget had not been told. And 「인덱스 이동하거나 액티브레이어 바꾸거나
  /// 툴 바꾸거나」 cleared it because all three rebuild this panel, which is
  /// the same repair by accident.
  ///
  /// [BrushFrameStore.celPixelRevision] is the ONE thing every surface write
  /// bumps, `markCelEdited` being the only mutation signal there is. So the
  /// panel follows the fact rather than the caller.
  ///
  /// 🚨AND A PICTURE MOVED FROM CEL TO CEL, or a kept one copied, is no
  /// pixel written ([BrushFrameStore.celContentRevision]). ↩️A step that
  /// does that alone leaves the document as it was, and nobody had told this
  /// panel: a picture given back to a row and the giving undone, the canvas
  /// showed it still, till the playhead left the frame (검증/메인PC
  /// 2027-01-02).
  ///
  /// And what the colour edit list's preview shows is cels too — drawn
  /// again as it turns (I-164).
  ///
  /// 🚨AND A CEL THAT READS AGAIN IS ANOTHER PICTURE THAN THE NOTHING IT WAS
  /// SHOWN AS, with no write made of it
  /// ([BrushFrameStore.refusedThisMomentMoved]). ↩️Untold, the row the
  /// canvas stands on stayed drawn as nothing till something else built
  /// this panel (🔬2026-12-23).
  void _bindCelPixelRevision() {
    final store = widget.coordinator?.frameStore;
    final next = store?.celPixelRevision;
    rebindListener(_listenedCelPixels, next, _handleCelPixelsChanged);
    _listenedCelPixels = next;
    final content = store?.celContentRevision;
    rebindListener(_listenedCelContent, content, _handleCelsMoved);
    _listenedCelContent = content;
    final reads = store?.refusedThisMomentMoved;
    rebindListener(_listenedCelReads, reads, _handleCelsMoved);
    _listenedCelReads = reads;
    final preview = widget.pixelVerbPreview;
    rebindListener(_listenedPreview, preview, _handleCelPixelsChanged);
    _listenedPreview = preview;
  }

  void _handleCelPixelsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  /// A read can come mid-build, and say what the cel holds.
  void _handleCelsMoved() => tellOutsideTheBuild(_handleCelPixelsChanged);

  /// The tool settings panel lives in another subtree, so the slot carries
  /// the verb and this panel — the only thing here that can reach a cel —
  /// fills it in while it is mounted.
  ///
  /// ⛔Not on content that is not one cel: 「원래 위치」 is a place on the
  /// cut's own cel, and the canvas beside it keeps the verb.
  void _bindCutPasteHandler() {
    if (widget.contentMarks != null) {
      return;
    }
    // Held in a field rather than compared as a tear-off: two tear-offs of
    // the same method are not reliably identical, and getting that wrong
    // silently leaves a verb pointing at a disposed State.
    _installedCutPasteHandler = pasteCutPieceAtOrigin;
    widget.cutPieceSlot?.pasteAtOriginHandler = _installedCutPasteHandler;
  }

  void Function()? _installedCutPasteHandler;

  /// Held in a field for [_installedCutPasteHandler]'s reason.
  void Function()? _installedReinputHandler;

  CanvasZoomScale get _zoomScale => CanvasZoomScale.of(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shellBars.readStageColors();
    _floor = CanvasFloorInsets.maybeOf(context);
    _viewCommands = followed(
      _viewCommands,
      _floor?.viewCommands,
      leaves: (commands) => commands.unbind(this),
      joins: (commands) => commands.bind(this, _viewVerbs.viewPresses),
    );
    _lane = _onFloor
        ? AppScrollbarLane.thick
        : AppScrollbarLaneScope.of(context);
    _pillBand = widget.pill ? _CanvasEditorPanelShell.pillBandIn(context) : 0;
    // ⛔Nothing here answers a RATIO change any more, deliberately. Holding
    // the percentage across one used to take a remembered scale, a re-zoom
    // around a chosen anchor, a value held through the build that noticed
    // it, and a post-frame commit to get the write out of that build — and
    // it still only worked while a panel was MOUNTED to run it. Storing the
    // view in device units makes the whole sequence a no-op: see
    // [_viewport].
    //
    // 🆕A lock on zooming in that was set, moved or lifted holds a stored
    // view elsewhere (I-27) — stored after the frame, for the reason a new
    // limit is (`didUpdateWidget`): the owner hears the write, and this is
    // its build.
    final ceiling = CanvasZoomCeiling.of(context);
    if (ceiling != _ceilingHeldTo) {
      _ceilingHeldTo = ceiling;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _viewportState._holdTheStoredView();
        }
      });
    }
  }

  /// The lock the stored view was last held to ([CanvasZoomCeiling]).
  double? _ceilingHeldTo;

  // ── the selection seat: its own object, in its own file ─────────────
  //
  // A collaborator (brush/canvas_panel/canvas_panel_selection.dart, a part of this library).
  // The State keeps the entry points its build tree calls.
  late final _CanvasPanelSelection _selectionSeat = _CanvasPanelSelection(this);

  /// The region this panel last painted ants for — the rebuild guard.
  CanvasSelectionRegion? _paintedIdleRegion;

  void _syncIdleAnts() {
    _paintedIdleRegion = _selectionSeat.idleSelectionRegion;
    _tellTheAnts();
  }

  /// Tells the march what ants this panel has — the idle selection's, whose
  /// are up while no selection layer has them, and the line's from another
  /// start (I-119 · F-641) — and which of them the canvas's picture has in it.
  void _tellTheAnts() {
    if (!mounted) {
      return;
    }
    final byTheApp = !_pictureUp.holdsTheAnts;
    final ants = [
      if (_paintedIdleRegion case final idle?)
        ?_antsTold.upOf(AntsStanding(idle))?.ants,
      ..._line.told(byTheApp: byTheApp),
    ];
    _march.areNow(
      this,
      inThePicture: ants,
      byTheApp: byTheApp && ants.isNotEmpty,
    );
  }

  @override
  void dispose() {
    _saveKeeper?.down(_landWorkInFlight);
    ShownCels.instance.hide(this);
    // From the REMEMBERED object, for the reason spelled out below about
    // the viewport: the widget's may already point somewhere else.
    _listenedCelPixels?.removeListener(_handleCelPixelsChanged);
    _listenedCelPixels = null;
    _listenedCelContent?.removeListener(_handleCelsMoved);
    _listenedCelContent = null;
    _listenedCelReads?.removeListener(_handleCelsMoved);
    _listenedCelReads = null;
    _listenedPreview?.removeListener(_handleCelPixelsChanged);
    _listenedPreview = null;
    _stopHearingTheHand();
    // ⛔ONLY the panel's own. `_viewportNotifier` may BE the owner's — the
    // whole point of the controller — and disposing that would kill the
    // view the moment a panel unmounts, taking every other reader of it
    // with it. Measured: "A ValueNotifier was used after being disposed"
    // on the first rail-group fold.
    //
    // ⚠️Unsubscribe FIRST, and from the REMEMBERED object: the owner's
    // notifier outlives this panel, so a listener left behind holds a dead
    // `State` and calls `setState` on it at the owner's next write.
    _viewportState._listenedViewport?.removeListener(_viewportState.handleViewportMovedByOwner);
    _viewportState._listenedViewport = null;
    _viewportState._ownViewport.dispose();
    _ownViewPillBelow.dispose();
    // The reader's page is the owner's too, for the same reason.
    _bookState.unbind();
    // A mid-stroke teardown must release the session's warm hold — a
    // leaked hold would gate prerendering forever (and a stroke's would
    // hold the playhead). Same for a mid-drag selection interaction.
    if (_strokeActive) {
      widget.onStrokeInputActiveChanged?.call(StrokeInFlight.none);
    }
    if (_selectionDragActive) {
      widget.onSelectionInteractionChanged?.call(false);
    }
    // A stamp's drag in flight as the canvas goes lands what it laid, and
    // ends with it: nothing waits for it any more ([_StampTrail]).
    _tap._trail.leave();
    CanvasViewHold.held.removeListener(_onViewHoldChanged);
    widget.selectionCommands?.removeListener(_selectionSeat.handleSelectionChannelChanged);
    _stopAskingTheGhost();
    // What the text tool held lands on the way out, and its channel goes
    // quiet.
    _text.dispose();
    _onStage.dispose();
    widget.brushToolState?.removeListener(_handleBrushChanged);
    widget.shapeAsked?.changes.removeListener(_onShapeAsked);
    _selectionSeat.unbindSelectionHistoryRecorder();
    // Leave no verb pointing at a dead State: the buttons must go dead
    // with the canvas rather than throw when pressed after it is gone.
    if (identical(
      widget.cutPieceSlot?.pasteAtOriginHandler,
      _installedCutPasteHandler,
    )) {
      widget.cutPieceSlot?.pasteAtOriginHandler = null;
    }
    if (identical(
      widget.lastStroke?.reinputHandler,
      _installedReinputHandler,
    )) {
      widget.lastStroke?.reinputHandler = null;
    }
    _march.dispose();
    _antsTold.dispose();
    _line.unbind();
    _pictureUp.dispose();
    _viewportState.dispose();
    _selectionFloat.dispose();
    _toolCursorHover.dispose();
    _penPose.dispose();
    _stampPreview.dispose();
    _controlHolds.dispose();
    _viewCommands?.unbind(this);
    super.dispose();
  }

  /// I-15 · I-88: a view hold took the pointer — the tool's aim is nobody's until
  /// it lets go (a pointer that may not drive a tool may not aim it).
  void _onViewHoldChanged() {
    if (CanvasViewHold.held.value != null) {
      _forgetCanvasPointer();
    }
  }

  /// [sample] false on pointer DOWN: the tap layer's pick samples that
  /// same press, and sampling here too would double the composite read.
  /// Forgets where the pointer was, because it is no longer on the canvas.
  ///
  /// Without this the seeding below would draw a tool cursor at the last
  /// place the pointer WAS, after it had left.
  void _forgetCanvasPointer() {
    // The census's up/cancel arrive along the hit-test path cached at
    // DOWN, and Flutter keeps delivering them after this subtree
    // detaches — so an unmount mid-press lands here with the notifier
    // already disposed. Guarded at the WRITER rather than per caller:
    // every route in writes the same one, including any added later.
    if (!mounted) {
      return;
    }
    _toolCursor.setToolCursorHover(null, 'forget');
  }

  /// 🚨★★★D34 최종 (유저 2026-08-23, 실기): 「**커서는 일단 커서ui랑 같은곳에
  /// 있는게 최우선**이고, **터치는 커서 없애고 펜은 커서 보이는채로 유지**」
  ///
  /// A finger landed somewhere in the app. Windows has already dragged the
  /// real cursor to it (D34), so the ring standing at the old position is
  /// now a lie about where the pointer is — 「실제 커서는 물론 터치의 중앙에
  /// 있고」. The app cannot make the ring true, so it stops claiming.
  ///
  /// ⛔A DRAWING finger is exempt: there the finger IS the tool, the aim it
  /// writes is its own, and 「1핑거 드로잉일때 커서생기는건 ok」.
  ///
  /// ⚠️This supersedes the older 「a finger never displaces the cursor the
  /// pen put down」 — that rule was about not MOVING the ring to the
  /// finger, which still holds. Hiding it is the opposite: it refuses to
  /// point anywhere rather than pointing somewhere wrong. A hovering pen
  /// writes it back on its very next sample.
  void _handleAppWideTouch() {
    if (!mounted || AppInput.touchDraws) {
      return;
    }
    if (_toolCursorHover.value == null) {
      return;
    }
    // 🚨THE POSITION GOES TOO, and forgetting that is how the first attempt
    // failed. 유저 캡처 (2026-08-23):
    //
    //   aim touch-landed -> null       touch=1/0   ← cleared
    //   aim seed         -> (1769,464) touch=2/0   ← put straight back
    //
    // ⛔`_seedToolCursorIfNeeded` republishes `_lastCanvasPointer` on the
    // next build whenever the ring is null, so clearing the NOTIFIER alone
    // buys exactly one frame — 「터치 다운했을때 1프레임정도 사라지는거같은데
    // 그 뒤 다시 … 과거 자리에서 다시 생겨」.
    //
    // ⚠️And `_aimIsHeld` does not save it: Flutter still counts the mouse
    // as inside (`held=true` in the capture) because no `onExit` ever comes
    // — the OS cursor moved, the framework's idea of it did not.
    //
    // 🚨★This is the SAME asymmetry #1184 fixed on the MouseRegion exits,
    // reintroduced by me in the fix for it. A field with two writers has to
    // be cleared by both, every time.
    _toolCursor.setToolCursorHover(null, 'touch-landed');
  }

  // The tap (Round 6): press, slop, stamp drag, and the pointers holding aim.
  late final _CanvasPanelTap _tap = _CanvasPanelTap(this);

  // What a mapped button does that is not drawing (F-299): the history
  // verbs and the pick it holds the eyedropper for, under every tool.
  late final _CanvasPanelMappedButtons _mappedButtons =
      _CanvasPanelMappedButtons(this);

  /// Who holds the tool besides the hand on the keys: the pen's tail, which
  /// the drawing view reads, and a button held for a pick, which
  /// [_mappedButtons] reads — each sees the other here.
  final CanvasToolHolds _toolHolds = CanvasToolHolds();

  /// Self-reporting devices (mouse, stylus) currently ON THE GLASS.
  ///
  /// The other kind of holder. A hovering pen writes the aim without ever
  /// pressing, so it is no member of [_pointersHoldingAim] — and a
  /// finger's lift was clearing the ring THAT pen owned, which Flutter
  /// had not asked anyone to clear because the pen has not exited.
  ///
  /// ⚠️A SET, not a flag. Flutter delivers enter/exit PER DEVICE, so a
  /// bool cannot say "someone is inside" when two are: a 2-in-1 with a
  /// pen and a mouse both hovering had the pen's exit turn the flag off
  /// while the mouse was still there, and every finger lift after that
  /// deleted the mouse's ring. Keyed by `event.device`, which is what
  /// Flutter's own bookkeeping uses — a hover has no stable pointer id.
  final Set<int> _hoverDevicesInside = <int>{};

  /// The pointers a control over the tools holds — while one does, the
  /// tool's entrance takes none ([_ControlHolds]).
  final _ControlHolds _controlHolds = _ControlHolds();

  /// Whether [event]'s pointer is the hand on this canvas — one that could
  /// drive a tool: what the census writes the aim for
  /// ([_noteCanvasPointer]), and what a press must be to take the held
  /// eyedropper that waits for the hand ([_CanvasPanelMappedButtons.down]).
  bool _isTheHand(PointerEvent event) {
    final kind = event.kind;
    // I-15 · I-88: nor while a view hold has the pointer — it drives no tool.
    if (!AppInput.toolAcceptsPointer(kind) ||
        CanvasViewHold.held.value != null) {
      return false;
    }
    // 🚨D34: and a MOUSE that a finger produced does not aim either — a
    // pen the OS calls a mouse is the pen while its driver says it is
    // down ([PenSidecars.kindOf]), and writes under a resting palm.
    return !aimIsPromotedTouch(
      kind: PenSidecars.kindOf(kind),
      touchContacts: CanvasTouchContacts.appWideCount,
      touchDraws: AppInput.touchDraws,
    );
  }

  /// The census records a pointer only if that pointer could DRIVE a tool
  /// ([_isTheHand]).
  ///
  /// 🚨★★유저 (2026-08-15 #2): 「브러시툴인채로 터치하면 브러시의 커서가
  /// 움직이는데 … 1핑거 터치 none으로해도 커서가 움직임. 커서 안움직이도록.
  /// **제대로 로직적으로**」.
  ///
  /// The finger was never taken for a brush — the stroke path refuses it
  /// (`interactive_brush_edit_canvas_view`), which is why nothing was drawn.
  /// This census simply asked nothing about the device and wrote the tool
  /// cursor's position for whatever moved, so the outline chased a finger
  /// that was flipping pages.
  ///
  /// ⛔So the fix is not a touch special case here: it is
  /// [AppInput.toolAcceptsPointer], the ONE door 유저 법 「드로잉모드가
  /// 아닌이상은 툴이 작동하면 안되지」 already lives behind. A cursor is where
  /// the tool is AIMED, so a pointer that may not drive the tool may not aim
  /// it either — and because every tool cursor reads this one writer, the
  /// brush outline, the bucket, the dropper and the stamp preview all inherit
  /// the answer rather than each having to remember the question.
  ///
  /// ⚠️Consequence, and it is the right one: on a pen-less tablet with the
  /// slot on flip/none, no brush outline ever appears. There is nothing being
  /// aimed. Lift a pen and it follows the pen.
  void _noteCanvasPointer(PointerEvent event) {
    if (!_isTheHand(event)) {
      return;
    }
    final kind = event.kind;
    // The brush outline rides the same census — including the moves of a
    // stroke already in flight, which is most of what it has to follow.
    //
    // The FILL bucket rides it too. It had a tracker of its own writing the
    // same notifier from a layer mounted at arming time; the two never
    // disagreed, so this is hygiene rather than a fix — but it leaves ONE
    // sentence as the contract: the always-mounted census WRITES, everything
    // else READS.
    //
    // 🚨★★★THE AIM IS ONE VALUE NOW, and it is written unconditionally.
    // There used to be a second field, `_lastCanvasPointer`, holding the
    // same position for the moments no cursor was armed — and a cursor
    // ARMING later read it back through a build-time seed. Two fields that
    // had to move together, which is how D34 kept coming back: #1184 fixed
    // two clear sites that dropped only one of them, and #1189 fixed a
    // THIRD that I introduced in the fix for the first. See
    // [[make-the-invariant-unrepresentable]] — the cure for 「these two must
    // always be cleared together」 is not another clear site, it is one
    // field. A fourth site cannot get this wrong because there is nothing
    // left to get wrong.
    //
    // The cursors were always mounted behind their own `_brushCursorActive`
    // gates, so the value simply being there is what arms them — the seed
    // was doing by hand what the mount already does.
    _toolCursor.setToolCursorHover(
      (at: event.localPosition, kind: kind),
      'census:${kind.name}',
    );
    // How the pen at the aim is held, off the same event — what the brush
    // outline turns and stretches by (F-176-Q7).
    _penPose.value = penPoseOf(event);
    if (_toolCursor.drawsAtTheAim(kind) ||
        // The stamp's piece preview reads the same census — one writer,
        // every cursor a reader.
        canvasToolStamps(_brush.tool)) {
      // The frame this schedules is the one the whole raster program is
      // about: the pen moves over the canvas and, before the bakes, every
      // open panel was re-rastered for it. Naming it here is what lets
      // the Frame Stats readout say "this panel re-baked on `pointer`",
      // which is otherwise invisible — see [RepaintCause].
      RepaintCause.note('pointer');
    }
    // R28 #8: the ALWAYS-MOUNTED census drives the eyedropper cursor too.
    //
    // The cursor's own tracker mounts at the moment the tool arms, and
    // Flutter routes an in-flight pointer to the handlers captured at
    // pointer DOWN — so under a mapped HOLD (the pen barrel / right-click
    // switching to the eyedropper mid-press) that tracker never receives a
    // single move. R27 #17 seeded a starting position, which is why the
    // icon then sat wherever the seed put it and refused to follow: "커서가
    // 이상한데로 이동하고 안움직임". This layer was mounted before the press,
    // so it is in the route and keeps reporting.
    //
    // ⛔It used to SAMPLE the composite here as well, per event, and skip
    // the sample on pointer DOWN so the tap layer's own pick would not read
    // the composite twice. F-130 moved the sample into the swatch's `paint`
    // — once per frame, whatever the event rate — so there is nothing left
    // here to skip: the aim above is the whole of what an event writes.
  }

  @override
  void didUpdateWidget(covariant BrushCanvasPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The coordinator can be swapped under us; the signal travels with it.
    _bindCelPixelRevision();
    // A host that passes its own colours can change them without the scope
    // moving; `didChangeDependencies` alone would never hear that.
    if (oldWidget.canvasBase != widget.canvasBase ||
        oldWidget.backdropArgb != widget.backdropArgb ||
        oldWidget.pasteboardColor != widget.pasteboardColor ||
        oldWidget.backdropNone != widget.backdropNone ||
        oldWidget.pasteboardNone != widget.pasteboardNone) {
      _shellBars.readStageColors();
    }
    // A host can hand over a DIFFERENT view to own — a document tab
    // swapping slots. Follow the new object, and stop hearing the old one.
    final notifier = _viewportState.viewportNotifier;
    if (!identical(_viewportState._listenedViewport, notifier)) {
      _viewportState._listenedViewport?.removeListener(_viewportState.handleViewportMovedByOwner);
      _viewportState._listenedViewport = notifier..addListener(_viewportState.handleViewportMovedByOwner);
    }
    // A host can hand over another reader (F-201).
    _bookState.bind();
    // A new limit holds a stored view elsewhere (F-201) — stored after the
    // frame, because the owner hears the write and this is its build.
    if (widget.viewLimit != oldWidget.viewLimit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _viewportState._holdTheStoredView();
        }
      });
    }
    rebindListener(
      oldWidget.selectionCommands,
      widget.selectionCommands,
      _selectionSeat.handleSelectionChannelChanged,
    );
    if (!identical(oldWidget.brushToolState, widget.brushToolState)) {
      _mask?.dispose();
      _hearTheMask();
    }
    _text.bind();
    _onStage.bind();
    // A host can hand over another brush to hear (the viewer's cut tool per
    // shape); the build this update leads to is the rebuild.
    rebindListener(
      oldWidget.brushToolState,
      widget.brushToolState,
      _handleBrushChanged,
    );
    rebindListener(
      oldWidget.shapeAsked?.changes,
      widget.shapeAsked?.changes,
      _onShapeAsked,
    );
    _followStructure();
    _selectionSeat.bindSelectionHistoryRecorder();
    _syncIdleAnts();
    _followAutoFrame(oldWidget.autoFrame);
  }

  /// Carries out the host's auto-frame request when it is a NEW one —
  /// [previous] is the request the last build carried.
  void _followAutoFrame(CanvasAutoFrameRequest? previous) {
    final request = widget.autoFrame;
    if (request == null || request.token == previous?.token) {
      return;
    }
    // didUpdateWidget runs during the build phase — reframing notifies the
    // viewport's parent owner, so it must wait for the frame to end.
    final alreadyScheduled = _pendingAutoFrame != null;
    _pendingAutoFrame = request;
    if (alreadyScheduled) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = _pendingAutoFrame;
      _pendingAutoFrame = null;
      if (mounted && pending != null) {
        _viewportState._autoFrame(pending);
      }
    });
  }

  /// Fits [canvasRect] into [visible], which is expressed in LAYOUT
  /// coordinates: the fit is computed in the window's own frame and then slid
  /// back, because pan is measured from the layout box's top-left. Fitting
  /// against the box instead would centre the artwork on the box and drop its
  /// lower edge under whatever floats there.
  ///
  /// 🚨EVERY framing this panel makes comes through here — the Fit button,
  /// an owner's auto-frame and the unframed first read — so this is where a
  /// fitted zoom lands on the grid the pill writes
  /// ([CanvasZoomScale.landedToFit], F-122).
  CanvasViewport _fittedInto(Rect visible, {required Rect canvasRect}) {
    final fitted = CanvasViewport.fitToCanvasRect(
      left: canvasRect.left,
      top: canvasRect.top,
      width: canvasRect.width,
      height: canvasRect.height,
      viewportWidth: visible.width,
      viewportHeight: visible.height,
      zoomLanding: _zoomScale.landedToFit,
    );
    return fitted.copyWith(
      panX: fitted.panX + visible.left,
      panY: fitted.panY + visible.top,
    );
  }

  // Named handlers (not closures) so the memoized bars capture stable
  // callbacks — a fresh closure per build would defeat nothing here, but
  // stale-capture bugs are impossible with tear-offs.
  @override
  // One build of the panel, as its own object (Round 6) — constructed PER
  // BUILD: its fields hold one build's state.
  Widget build(BuildContext context) {
    // What rebuilds this panel is what moves the ghost's makings: a cel
    // written (the pixel signal's rebuild), the marquee (the ants'), the
    // cel stood on and the rows' placements (the host's).
    _askTheGhostAgain();
    _laidOutFor = _builtFor;
    return PressesWaitForTheFrame(
      standing: widget.standing,
      isLaidOut: _isLaidOutForTheTool,
      child: _PanelBuild(this).build(context),
    );
  }

  bool _isLaidOutForTheTool() =>
      BrushCanvasPanel.structureOf(_brush) == _laidOutFor;

  /// Whether a press over before its cel was up has yet to be drawn
  /// ([_drawOnceItsCelIsUp]).
  bool _aLineAwaitsItsCel = false;

  /// [InteractiveBrushEditCanvasView.drawOnceItsCelIsUp]: in line as a press
  /// held is ([MovesWaitForTheirPictures.aPressIsHeld]) — a step asked right
  /// behind it goes after it, on from the cel it is drawn on — and the block
  /// made for it is settled behind it, one step with it.
  void _drawOnceItsCelIsUp(CanvasStanding standing, VoidCallback draw) {
    _aLineAwaitsItsCel = true;
    final settle = widget.onAutoFrameSettled;
    standing.moves.aPressIsHeld(
      () {
        _aLineAwaitsItsCel = false;
        draw();
        settle?.call();
      },
      screenIsLaidOut: () =>
          mounted &&
          _isLaidOutForTheTool() &&
          (widget.standing?.isLaidOut() ?? true),
      onThePlace: true,
    );
  }

  /// [InteractiveBrushEditCanvasView.beginRun], called what a stroke and the
  /// cel its press made are ([_commitSourceStroke]).
  HistoryRun? _beginRun() => switch (widget.historyManager) {
    final history? =>
      HistoryRun(history.gestures, _drawnOnANewFrame)..begin(),
    null => null,
  };

  static const _drawnOnANewFrame = 'Draw on a new frame';

  /// [over], shown with the picture of the frame it is laid for, where a
  /// playhead moves the picture ([BrushCanvasPanel.standShown]).
  Widget _withThePicture(Widget over) => switch (widget.standShown) {
    final shown? => ShownWithThePicture(shown: shown, child: over),
    null => over,
  };

  Positioned _idleSelectionAnts(CanvasSelectionRegion? idleSelection) {
    return Positioned.fill(
      key: const ValueKey<String>('canvas-idle-selection-ants'),
      child: IgnorePointer(
        // ★ITS OWN LAYER. The march goes by the display's frames where the
        // app draws the ants ([AntsMarch.inTheApp]), so this painter is
        // asked to repaint at DISPLAY RATE for as long as a selection exists
        // — with no pointer input at all. Without a boundary each tick
        // escalates out of the canvas and re-records the whole panel, which
        // is a 60Hz tax on anyone who has selected something and walked
        // away. One a still region draws live, as the line's ants are
        // ([TickLayer.alwaysLive]).
        child: TickLayer.heard(
          alwaysLive: true,
          child: ListenableBuilder(
            listenable: _viewShownMoves,
            builder: (context, _) => CustomPaint(
              painter: SelectionAntsPainter(
                repaint: _march.inTheApp,
                antsAreInThePicture: _pictureUp.holdsTheAnts,
                viewport: _selectionStage?.through(_viewShown) ?? _viewShown,
                // No box is open over an idle selection.
                committed: (
                  shape: idleSelection == null
                      ? null
                      : AntsStanding(idleSelection),
                  told: _antsTold,
                ),
                screenOffset: Offset.zero,
                // The IDLE ants: no tool is drawing, so there is no outline
                // in progress.
                openTrails: const [],
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  /// The pill under [selection] — made here for every tool: the selection
  /// layer lays it among its own while it is mounted, and the deck lays it
  /// over the tool where it is not ([_PanelBuild._toolDeck]).
  Widget _selectionPill(
    CanvasSelectionRegion selection,
    CanvasViewport viewport,
  ) => CanvasSelectionPill(
    selection: selection,
    viewport: _selectionStage?.through(viewport) ?? viewport,
    pasteboard: _selectionStage?.wallOr(_stagePasteboard) ?? _stagePasteboard,
    commands: widget.selectionCommands,
    maskOptions: _mask,
    onMaskOptionsChanged: widget.onSelectionMaskOptionsChanged,
    rows: widget.selectionPillRows,
    nudge: widget.selectionNudge,
  );

  Positioned _selectionLayer() {
    return Positioned.fill(
      // Keyed: a tool held lays its own layer under this one, and a box
      // open here must not lose its State as that comes and goes.
      key: const ValueKey<String>('the-selection-layers-place'),
      // A range held for its gradient takes the next press, whatever this
      // layer would trace with it (I-160-Q5 「그냥 클릭시작하면 조작임」): the
      // drawing view under it drags the gradient. ⚠️Asked AT THE HIT TEST,
      // as the control holds' gate is: the press right after the outline's
      // lift must find it shut, and a rebuild comes a frame later.
      child: HitGate(
        admits: (_) => !_aRangeIsHeld,
        // What a lift takes up is heard here as well as at the panel's
        // build ([BrushCanvasPanel.transformCelsUnderfootChanges], F-564).
        child: _heardInHand(
          _asideForTheContent(_withThePicture(ListenableBuilder(
        listenable: Listenable.merge([
          widget.transformCelsUnderfootChanges,
          _viewShownMoves,
        ]),
        builder: (context, _) => ValueListenableBuilder<TransformToolOptions>(
        valueListenable:
            widget
                .transformOptions ??
            _defaultTransformOptions,
        builder:
            (
              context,
              transformOptions,
              _,
            ) => CanvasSelectionLayer(
              tool: _shapeAsked != null
                  ? CanvasSelectionTool.drawMask
                  : switch (_standing.$1) {
                CanvasTool.move =>
                  CanvasSelectionTool
                      .move,
                CanvasTool.cut =>
                  CanvasSelectionTool
                      .cut,
                CanvasTool
                    .fillShape =>
                  CanvasSelectionTool
                      .fillShape,
                CanvasTool.shape =>
                  CanvasSelectionTool
                      .drawShape,
                _ =>
                  CanvasSelectionTool
                      .select,
              },
              // The verb picks
              // the branch above;
              // the SHAPE rides
              // beside it, so
              // neither axis has
              // to enumerate the
              // other.
              shapeKind:
                  _standing.$2 ??
                  CanvasShapeKind
                      .rect,
              onShapeCommitted:
                  _selectionSeat.recordSelectionChange,
              // I-14: a host whose content is not a cel cuts from what it
              // shows.
              onCutOutline: switch (widget.onCutContent) {
                final cut? => (outline, begunAt) => cut(
                  _onStage.onThePanel(outline),
                  _onStage.pointOnThePanel(begunAt),
                ),
                null => (outline, _) => _cutPieceFrom(outline),
              },
              oneFingerAction:
                  widget.oneFingerAction,
              onFillOutline: widget.contentMarks == null
                  ? (outline, _) => _fillDrawnOutline(outline)
                  : _fillOutlineOnTheContent,
              onDrawMask: widget.shapeAsked?.drawn,
              onDrawShape:
                  _drawTracedShape,
              onDrawShapeDragged:
                  _showTracedShape,
              // Asked as the shape is drawn: this panel does not rebuild for
              // the switch (H117).
              shapeOptions: () => _brush.shapeOptions,
              polygonCorners: () => _brush.polygonCorners,
              // 🚨WHOEVER HEARS THE PRESS ASKS FOR THE CEL, AND ONLY ONE
              // DOES (I-10) — the text layer's door too. Content that is not
              // one cel answers with the cel under the press (F-420).
              onPressNeedsCel: _shapePressNeedsCel,
              // CANVAS space,
              // unmapped: this
              // layer never
              // leaves it,
              // unlike the
              // drawing view
              // below whose
              // guides ride
              // into artwork
              // coordinates.
              guides: widget.guides,
              shiftLine: _shiftLine,
              viewport: _viewShown,
              pasteboard: _stagePasteboard,
              stage: _selectionStage,
              frameToken: _whatALiftTakesUp,
              selectionCommands:
                  widget
                      .selectionCommands,
              // No setState for either: the gesture layer asks both
              // when an event arrives (see its `strokeActive`).
              onModifierTouchDragActiveChanged:
                  (active) => _modifierTouchDragActive = active,
              onDragActiveChanged: (active) {
                if (_selectionDragActive !=
                    active) {
                  widget
                      .onSelectionInteractionChanged
                      ?.call(
                        active,
                      );
                  _selectionDragActive = active;
                  if (active) {
                    widget.selectionCommands?.whenPressed?.call();
                  }
                  _onStage.heard();
                }
              },
              // R14-④: the Move tool lifts the
              // selection's PIXELS (never whole
              // strokes) — 유저 direction ⑧b.
              onLiftRequested:
                  _selectionSeat.handleSelectionLift,
              // Cut ahead of the press on one cel alone: a sheet's box frames
              // what the press itself found.
              onBoxAtRest: widget.contentMarks == null
                  ? _selectionSeat.boxAtRest
                  : null,
              onLiftConfirmed:
                  _lift.handleLiftConfirmed,
              onLiftReverted:
                  _lift.handleLiftReverted,
              confirmLandsOn: () => _lift.confirmLandsOn,
              confirmAhead: _lift.confirmAhead,
              // R26 #13 follow-up: the implicit
              // whole-picture box frames the
              // cel's tight ink bounds.
              contentBoundsProvider:
                  _inkBoundsUnderfoot,
              // ⛔A PENDING MOVE NO LONGER HOLDS THE EDIT LOCK, and the
              // callback that said so went with it (2026-09-17). R15-⑤ is
              // about a gesture IN FLIGHT — 「the playhead moves when the
              // pen lifts, never under it」 — and a pending session is a
              // state: the hand is already off it. What kept it locked was
              // that the lift committed its erase, so leaving the frame
              // left a HOLE behind; `314aa6e8` stopped writing anything
              // until the landing, and with nothing left behind there is
              // nothing to refuse a seek for. 유저 2026-09-12: 「타임라인쪽
              // 조작이 안먹힘. 룰러쪽 선택해도 드래그안되고 화살표이동도
              // 안먹고」 (F-116, and the same complaint on F-86).
              // The transform tool's whole knob
              // set. Read through the
              // listenable above, so changing
              // one mid session re-resamples
              // the open preview instead of
              // waiting for the next gesture.
              transformOptions:
                  transformOptions,
              onTransformOptionsChanged:
                  switch (widget.transformOptions) {
                    null => null,
                    final owner =>
                      (options) => owner.value = options,
                  },
              combineMode: () => _brush.selectionCombineMode,
              selectionPill: (selection) =>
                  _selectionPill(selection, _viewShown),
              antsTold: _antsTold,
              march: _march,
            ),
        ),
      ))))),
    );
  }

  /// [layer], a tool's over the content, not hit where the content takes
  /// the press itself ([BrushCanvasPanel.contentTakesPressAt]) — so the
  /// press falls through to it.
  Widget _asideForTheContent(Widget layer) => Builder(
    builder: (gate) => HitGate(
      admits: (position) {
        final takes = widget.contentTakesPressAt;
        final box = gate.findRenderObject();
        return takes == null ||
            box is! RenderBox ||
            !takes(box.localToGlobal(position));
      },
      child: layer,
    ),
  );

  /// The box the content laid over the canvas is laid in
  /// ([BrushCanvasPanel.contentOverride]) — the view's own.
  final GlobalKey _contentBox = GlobalKey();

  RenderBox get _box =>
      _contentBox.currentContext!.findRenderObject()! as RenderBox;

  Widget _buildViewportContent(BuildContext context) {
    final override = widget.contentOverride;
    if (override != null) {
      return CanvasStage(
        rect: _stage(context),
        child: ContentGradientScope(
          key: _contentBox,
          inHand: _fillGradient,
          line: _line,
          canvasAt: (global) => _viewportState._viewport
              .viewportOffsetToCanvas(_box.globalToLocal(global)),
          globalAt: _onTheScreen,
          child: override(context, _viewportState._viewport),
        ),
      );
    }

    final coordinator = widget.coordinator!;
    final activeKey = coordinator.activeFrameKey;
    final interactiveView = InteractiveBrushEditCanvasView(
      // STABLE key (R13-2): keying by frameId remounted the whole
      // interactive subtree on every frame flip — the constant flip
      // hitch. Cel changes reset in place via didUpdateWidget.
      key: const ValueKey<String>('brush-canvas-view'),
      // As the screen shows it: nothing meanwhile where its picture would
      // not read — a press there is refused before it reads this
      // ([BrushCanvasPanel.anEditMayBegin]).
      celNow: () => coordinator.shownSurfaceOf(activeKey),
      layerId: activeKey.layerId,
      pictureId: activeKey.pictureId,
      inputSettings: _inputSettingsNow,
      viewport: _viewportState._viewport,
      onPressNeedsCel: widget.onPressNeedsCel,
      drawOnceItsCelIsUp: switch (widget.standing) {
        final standing? => (draw) => _drawOnceItsCelIsUp(standing, draw),
        null => null,
      },
      beginRun: _beginRun,
      anEditMayBegin: _aMarkMayBegin,
      markMakesItsOwnCel: widget.markMakesItsOwnCel,
      // The pen's tail and a button mapped to the eraser — the holds that
      // DRAW. A held pick and the history verbs are [_mappedButtons]'.
      onTemporaryToolHold: widget.onTemporaryToolHold,
      onTemporaryToolRelease: widget.onTemporaryToolRelease,
      toolHolds: _toolHolds,
      onSourceStrokeCommitted: _handleSourceStrokeCommitted,
      // R22-A: the FILL tool runs through the view's stroke pipeline
      // (the result tiles on the tap frame, landed like a pen-up) instead
      // of the panel tap layer.
      fillRangeAt: _brush.tool == CanvasTool.fill
          ? widget.fillRangeAt
          : null,
      fillsContinuously: widget.fillsContinuously,
      fillGradient: _fillGradient,
      // R26 #18: the live stroke shows clipped to the selection, exactly
      // as the commit will clip it — in the row's own artwork, where this
      // view draws (a-marquee-on-a-posed-row).
      selectionNow: _selectionSeat.clipNow,
      strokeLander: _viewLander,
      // I-69: the shape tool has the view draw what its drag traced.
      shapeShow: _shapeShow,
      // I-160: and the shape fill has it hold what its outline closed.
      gradientRangeHold: _rangeHold,
      // F-641: a held range's gradient is dragged along the shape tool's
      // line from the press — this panel's line from another start.
      gradientLine: _line,
      onActiveStrokeChanged: (stroke) {
        if (_stroke != stroke) {
          if (_stroke == StrokeInFlight.none) {
            widget.coordinator?.aStrokeGoesUp();
          }
          widget.onStrokeInputActiveChanged?.call(stroke);
          // ⛔NOT a setState (2026-09-26): nothing the panel draws reads
          // this — the gesture layer asks for it when an event arrives —
          // and the rebuild it forced rebuilt the whole canvas panel on
          // every pen-down and pen-up.
          _stroke = stroke;
        }
      },
      // The underlay paints the paper (and the layers below); an opaque
      // background here would hide them.
      showTransparentBackground: widget.viewportUnderlayBuilder == null,
      // MERGED mode: the host owns the overlay model and paints this
      // surface itself, in composite-tree order, so a group buffer can
      // wrap the layer being drawn on. The view keeps the input.
      overlayModel: widget.activeStrokeOverlayModel,
      paintsContent: widget.activeStrokeOverlayModel == null,
      // An empty frame stands the view DOWN rather than unmounting it —
      // the mount was the expensive half of a flip that crosses a block.
      editable: widget.celEditable,
      // H19's other question, carried down (F-196): the row decides what a
      // press may DO, so a lane over a cel draws no line at all.
      rowAcceptsStrokes: widget.rowAcceptsStrokes,
      // Guides stand on the canvas, and this view's strokes record in
      // artwork coordinates (the draw-through wrap below): what a guide
      // measures makes the same trip the pointers do, or the axis sits
      // where the pen is not.
      guides: widget.guides ?? CutGuides.empty,
      guideSpace: guideSpaceOf(widget.interactiveContentPose),
      shiftLine: _shiftLine,
    );
    // The draw-through wrap: display AND hit testing share one screen
    // matrix, so the active layer draws posed and pointers inverse-map to
    // artwork coordinates in lockstep (R3 ⑩ — always-applied transforms).
    //
    // ⛔ALWAYS wrapped — by the identity while the row stands unposed. The
    // wrap used to come and go with the pose, and a view that changes parent
    // is a view mounted again: the expensive half of a flip. Since F-195 the
    // canvas follows a handle drag as it goes, so an unposed row paid that
    // mount on the first step of every drag and again when a drag went away.
    // An identity transform paints its child in place (a translation by
    // zero: no layer), so standing still costs nothing.
    final placement = widget.interactiveContentPose;
    final posedView = DrawThroughTransform(
      transform: placement == null
          ? Matrix4.identity()
          : placementViewportWrapMatrix(placement, _viewportState._viewport),
      child: interactiveView,
    );
    // ⛔WRAPPED AT 1 TOO (F-419): a wrap that came and went as the active
    // row's opacity crossed 1 changed the view's parent, so Flutter built
    // the view anew each time — its stroke in flight dropped, and its hands
    // handed over again (the old view's goodbye came last and took the
    // shape tool away for the session). At 1 an Opacity paints its child
    // straight, with no layer of its own.
    return Opacity(
      opacity: widget.interactiveContentOpacity.clamp(0.0, 1.0).toDouble(),
      child: posedView,
    );
  }

  /// What is hidden from the artwork: the panels lying on the floor, a
  /// docked panel's own lanes — its panbars stand on the artwork's right and
  /// bottom edges (F-209) — the pill's band across the top edge
  /// ([_CanvasEditorPanelShell.pillBandIn]), and the transport under a
  /// document you move through ([_CanvasEditorPanelShell.transportCover]) —
  /// a book's page turner as a movie's player (F-383) — and the brush's bar
  /// on whichever edge it stands ([CanvasFloorInsets.edgePills]): its band,
  /// and the pill or the transport where it stands past the bar. Framing
  /// keeps out from under all of it as it keeps out from under a panel.
  ///
  /// 🗣️F-346 (유저 2026-10-12): 「왼쪽알약도 동일하게 하나의 기준? 아무튼
  /// 그쪽도 이동가능해야하는 부분으로서 판정하도록」 — zoomed in, the view goes
  /// on until the paper's edge stands beside the bar.
  EdgeInsets get _framingInsets {
    final floor = _floor;
    final cover = _floorCover;
    final overlay = floor?.overlay ?? EdgeInsets.zero;
    final pills = floor?.edgePills ?? CanvasEdgePills.none;
    final bar = pills.band;
    final lanes = _onFloor
        ? EdgeInsets.zero
        : _CanvasEditorPanelShell.dockedLanesOf(_panbarLane, widget.panbars);
    final transport = _CanvasEditorPanelShell.transportCover(
      widget.transport,
      onFloor: _onFloor,
      underIt: pills.underTransport(
        cover: cover,
        overlay: overlay,
      ),
    );
    return _floorStrips +
        EdgeInsets.fromLTRB(
          math.max(cover.left, bar.left),
          math.max(
            bar.top,
            pills.overViewPill(
                  cover: cover,
                  overlay: overlay,
                  below: _viewPillBelow.value,
                ) +
                _pillBand,
          ),
          math.max(cover.right + lanes.right, bar.right),
          math.max(cover.bottom + lanes.bottom + transport, bar.bottom),
        );
  }

  /// The window the content is seen through, less the band its document's
  /// name stands in — what the content may stand on ([CanvasStage]).
  Rect _stage(BuildContext context) {
    final window = _viewportState._resolvedVisibleRect();
    final name = widget.documentName == null
        ? 0.0
        : _CanvasEditorPanelShell.documentNameBandIn(context);
    return Rect.fromLTRB(
      window.left,
      window.top,
      window.right,
      math.max(window.top, window.bottom - name),
    );
  }

  /// [_CanvasEditorPanelShell.pillBandIn], measured where the words it is
  /// sized by are known — and again whenever they change. Nothing where the
  /// view wears no pill ([BrushCanvasPanel.pill]).
  late double _pillBand;

  /// Whether the view pill stood below the brush's bar when it was last laid
  /// out — what its seat decided ([_ViewPillSeat.seated]). The canvas is laid
  /// out after it ([_PanelBoxLayout]) and frames with it at once; the rest of
  /// what framing is read by is built before.
  ///
  /// 🚨THE FLOOR'S TO KEEP ([CanvasFloorInsets.viewPillBelow], F-607 ②): a
  /// panel laid on the floor frames its first frame with what the panel
  /// before it learned there. A floor built with none: this panel's own, as
  /// `viewportNotifier` is an owner's or the panel's.
  ValueNotifier<bool> get _viewPillBelow =>
      _floor?.viewPillBelow ?? _ownViewPillBelow;

  final ValueNotifier<bool> _ownViewPillBelow = ValueNotifier<bool>(false);

  void _rememberViewPillBelow(bool below) {
    if (below == _viewPillBelow.value) {
      return;
    }
    _viewPillBelow.value = below;
    // Learned in a layout: what was built before it — the pill's own number,
    // the panbars — read the view framed with the answer before it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _rebuild(() {});
      }
    });
  }

  void _handleSourceStrokeCommitted(BrushStrokeCommitData strokeData) {
    labProbe('penUpCommitHandler', () => _commitSourceStroke(strokeData));
    _line.heard(strokeData);
  }

  // The lift (Round 6): anchors, the pre-landing surface, and how a lift ends.
  late final _CanvasPanelLift _lift = _CanvasPanelLift(this);

  // Where a selection stands on content that is not one cel, and what is
  // lifted off it.
  late final _CanvasPanelStage _onStage = _CanvasPanelStage(this);
  late final _LiftOnTheContent _lifted = _LiftOnTheContent(_lift);

  /// The selection layer's stage ([CanvasSelectionLayer.stage]).
  SelectionStage? get _selectionStage =>
      widget.contentMarks == null ? null : _onStage;

  /// Has the content show what a tool holds off its cels
  /// ([ContentMarks.shows]): what is lifted, else the text in hand.
  void _showWhatIsHeld() =>
      widget.contentMarks?.shows(_lifted.held ?? _text.held);

  // The text tool (R9-rest): the hand it holds a text with, and its layer.
  late final _CanvasPanelText _text = _CanvasPanelText(this);

  // The line from the last stroke (I-119): its start, its press, its ants.
  late final _CanvasPanelLine _line = _CanvasPanelLine(this);

  /// What a session of the selection layer belongs to
  /// ([CanvasSelectionLayer.frameToken]) — the cels a lift takes up here
  /// ([BrushCanvasPanel.transformCelsUnderfoot]), or the cel this canvas
  /// edits. When it changes, an open box walks.
  ///
  /// 🚨THE CELS UNDERFOOT, not the edited one (I-37): stood on a folder, the
  /// playhead moves the cels underfoot while the cel this canvas edits stays
  /// put, and a box keyed on that one did not walk — it went on showing the
  /// frame it was opened on, lifted, over the frame it stood on.
  ///
  /// No frame = a stable sentinel: the selection survives until a real
  /// frame context arrives.
  Object get _whatALiftTakesUp => widget.contentMarks != null
      // No playhead walks a sheet's cels: a box open there stands while the
      // sheet is the same one's.
      ? widget.contentIs?.call() ?? 'the-content'
      : switch (widget.transformCelsUnderfoot?.call()) {
        final cels? => ByList(cels),
        null => widget.coordinator?.activeFrameKey ?? 'selection-no-frame',
      };

  /// The cels a lift takes up where you stand, each with the placement its
  /// row shows it at, and whether it is the cel this canvas edits — the live
  /// row. Past that one, every cel the transform lands on that shows at the
  /// playhead ([BrushCanvasPanel.transformCelsUnderfoot]): stood on a
  /// FOLDER, the cel of each drawing row inside it, none of them live
  /// (I-37); with a frame RANGE across rows, each row's cel there (F-329).
  /// Empty where nothing can be lifted.
  ///
  /// ⚠️The rows not live only into a COMPOSITE: a cel the canvas does not
  /// edit is drawn by the composite, and with none behind this canvas the
  /// lift would have nowhere to show the rows it took up.
  List<_Underfoot> _celsUnderfoot() {
    if (widget.contentMarks != null) {
      return _onStage.cels;
    }
    final coordinator = widget.coordinator;
    if (coordinator == null) {
      return const [];
    }
    final underfoot = widget.transformCelsUnderfoot?.call();
    final placementOf = widget.cellPlacementOf;
    CelTextCel celOf(BrushFrameKey key) => (
      key: key,
      coordinator: coordinator,
      cacheInvalidationSink: widget.cacheInvalidationSink,
    );
    return [
      if (widget._editableCoordinator != null)
        _Underfoot(
          celOf(coordinator.activeFrameKey),
          placement: widget.interactiveContentPose,
          live: true,
        ),
      if (underfoot != null && widget.viewportUnderlayBuilder != null)
        for (final cel in underfoot)
          if (!cel.live)
            _Underfoot(
              celOf(cel.key),
              placement: placementOf?.call(cel.key),
              live: false,
            ),
    ];
  }

  /// R26 #13 follow-up: the tight ink bounds of what a lift takes up where
  /// you stand ([_celsUnderfoot]) — the implicit whole-picture transform box
  /// frames exactly the picture, PS-style, and on a FOLDER all of its rows'
  /// together (I-37: 「변형도구 실루엣은 전체를 기준으로」). Null (no
  /// coordinator, or blank cels) falls back to the canvas rect inside the
  /// selection layer.
  ///
  /// 🚨ON THE CANVAS, where each row shows its ink (a-marquee-on-a-posed-
  /// row): the box is drawn around what the user SEES, and a posed row's ink
  /// sits somewhere else in its own artwork.
  ({int left, int top, int rightExclusive, int bottomExclusive})?
  _inkBoundsUnderfoot() {
    final rows = [
      for (final under in _celsUnderfoot())
        // A cel whose picture would not read shows none of its ink.
        if (under.coordinator.whyAnEditOfItIsRefused(under.key) == null)
          (
            surface: under.coordinator.currentSurfaceOf(under.key),
            under: under,
          ),
    ];
    // 🗣️브러시/렌더링 2026-11-20: the ink of every row not known yet is
    // found in one scan — the scan waits for the GPU once a call.
    rememberInkOf([
      for (final row in rows)
        if (!_inkMemo.containsKey(row.surface)) row.surface,
    ]);
    ({int left, int top, int rightExclusive, int bottomExclusive})? held;
    final asked = Set<BitmapSurface>.identity();
    for (final (:surface, :under) in rows) {
      asked.add(surface);
      final shown = _whereTheRowShows(_inkOf(surface), under.placement);
      if (shown == null) {
        continue;
      }
      held = held == null
          ? shown
          : (
              left: math.min(held.left, shown.left),
              top: math.min(held.top, shown.top),
              rightExclusive: math.max(
                held.rightExclusive,
                shown.rightExclusive,
              ),
              bottomExclusive: math.max(
                held.bottomExclusive,
                shown.bottomExclusive,
              ),
            );
    }
    _inkMemo.removeWhere((surface, _) => !asked.contains(surface));
    return held;
  }

  /// [surface]'s ink bounds in its own artwork.
  ///
  /// Memoized on the surface INSTANCE. `bitmapSurfaceContentBounds`
  /// documents itself as "never a per-frame path", and that was false: the
  /// selection layer calls this provider from `build` to frame the always-on
  /// move box, so it ran once per rebuild — a full alpha scan of every tile,
  /// preceded by `surface.tiles`, which is `Map.unmodifiable(_tiles)` and
  /// copies the whole tile map on each read. BitmapSurface is immutable with
  /// structural tile sharing (the painter's shouldRepaint already relies on
  /// that), so identity is an exact key: a changed cel is always a new
  /// instance.
  ({int left, int top, int rightExclusive, int bottomExclusive})? _inkOf(
    BitmapSurface surface,
  ) => _inkMemo.putIfAbsent(surface, () => bitmapSurfaceContentBounds(surface));

  /// [_inkOf]'s answers, for the surfaces asked about last.
  final Map<
    BitmapSurface,
    ({int left, int top, int rightExclusive, int bottomExclusive})?
  >
  _inkMemo = Map.identity();

  /// [bounds] — a row's ink in its own artwork — as the canvas shows it at
  /// [placement]: the box around the four corners the placement carries
  /// them to. An unplaced row's come back as they are.
  ({int left, int top, int rightExclusive, int bottomExclusive})?
  _whereTheRowShows(
    ({int left, int top, int rightExclusive, int bottomExclusive})? bounds,
    LayerPlacement? placement,
  ) {
    if (bounds == null || placement == null) {
      return bounds;
    }
    final shown = placedRectBounds(
      placement,
      Rect.fromLTRB(
        bounds.left.toDouble(),
        bounds.top.toDouble(),
        bounds.rightExclusive.toDouble(),
        bounds.bottomExclusive.toDouble(),
      ),
    );
    return (
      left: shown.left.floor(),
      top: shown.top.floor(),
      rightExclusive: shown.right.ceil(),
      bottomExclusive: shown.bottom.ceil(),
    );
  }

  /// A finished cut outline — with every copy a symmetry guide made of it,
  /// as one region — lifted into the slot as ONE piece, every side in it
  /// (유저 답 the-cut-preview-shows-copies-it-does-not-cut-Q1).
  ///
  /// Reads the ACTIVE LAYER's committed surface and nothing else — no
  /// composite, no layer transform, no effects (유저 확정: "트랜스폼이나 이런
  /// 거 반영 안 한 진짜 순수 픽셀"). That is also why the piece can carry
  /// plain cel coordinates: the read and the eventual write are in the same
  /// space, so a posed layer cannot make them disagree.
  ///
  /// The surface is never written by the read. Cutting copies — and then,
  /// with the tool's 「원본 삭제」 on, takes what it copied ([_takeOffTheCel]).
  void _cutPieceFrom(CanvasSelectionRegion outline) {
    final slot = widget.cutPieceSlot;
    // 🗣️I-163 (유저 2026-11-05): 「대상 표시/레이어. 표시는 다른 레이어
    // 포함해서 진짜 보이는」 — the pure pixels below are 「레이어」's.
    if (_brush.cutSource == CanvasReadSource.display) {
      final shown = widget.onCutShown;
      if (shown == null) {
        if (slot != null) {
          cutIntoTheHand(null, slot.hold);
        }
        return;
      }
      shown(outline, takeWhatItCuts: _brush.cutDeletesSource);
      return;
    }
    // ★THE CEL QUESTION, NOT THE ROW'S (H19): a cut COPIES — it reads the
    // cel and writes nothing — so a lane, which refuses the STROKE, does
    // not refuse it. A lane that stands no box on the canvas leaves the cut
    // its presses (F-736); through the verbs' guard it drew its outline
    // there and silently cut nothing.
    final coordinator = widget.celEditable ? widget.coordinator : null;
    // The outline is drawn on the canvas; the pixels are the row's own
    // (a-marquee-on-a-posed-row) — and the PIECE stays those pure pixels in
    // the row's own coordinates, as confirmed above.
    final onTheRow = _selectionSeat.regionOnTheRow(outline);
    if (slot == null) {
      return;
    }
    void cut() {
      if (!mounted) {
        return;
      }
      // 🚨A cel whose picture would not read this moment throws its
      // `CelUnreadableNow` here (a strict read) — nothing in the hand,
      // nothing off the cel — and the door asks of it
      // (`pastAnUnreadPicture`). ↩️It was cut of nothing till -Q3 was
      // answered (55836ba7d).
      final read = coordinator == null || onTheRow == null
          ? null
          : readCutPiece(
              region: onTheRow,
              surface: coordinator.currentSurfaceOf(
                coordinator.activeFrameKey,
              ),
            );
      // Null = no cel under the outline, or no paint inside it: the slot is
      // left alone and the cut says it found nothing, as every cut does
      // (F-254: 「잘라내기도구로 빈 곳에 그렸을때도 동일하게」).
      cutIntoTheHand(read?.piece, slot.hold);
      if (read != null && _brush.cutDeletesSource) {
        _takeOffTheCel(read);
      }
    }

    switch (widget.pastAnUnreadPicture) {
      case final door?:
        door(cut);
      case null:
        cut();
    }
  }

  /// The cut tool's 「원본 삭제」 (I-90): what [read] cut leaves the cel you
  /// stand on, as one undo ([cutPixelsTaken]).
  ///
  /// ★THE ROW'S QUESTION this time ([_editableCoordinator], H19): taking
  /// pixels off is a write, and a row that refuses the stroke refuses it —
  /// the copy above still lands in the hand.
  void _takeOffTheCel(CutRead read) {
    final coordinator = widget._editableCoordinator;
    final historyManager = widget.historyManager;
    if (coordinator == null || historyManager == null) {
      return;
    }
    historyManager.execute(
      cutPixelsTaken(
        coordinator: coordinator,
        key: coordinator.activeFrameKey,
        read: read,
        cacheInvalidationSink: widget.cacheInvalidationSink,
      ),
    );
  }

  /// TS7: the tap layer's press verb, continued while the pointer is held.
  ///
  /// One rule for both of its tools rather than a per-tool `if` at the call
  /// site: the stamp continues by SPACING (a stamp lands only when the
  /// pointer has travelled a whole piece), the eyedropper by sampling again.
  /// A tool whose press means something that must not repeat simply keeps no
  /// continue verb — which is why the fill is not in this list even though
  /// it is the other tap-shaped tool.
  void _continuePressVerb(PointerEvent event) {
    if (!AppInput.toolAcceptsPointer(event.kind)) {
      return;
    }
    // 🗣️F-612 (유저 2026-11-18 「다른 도구같은곳에서도 검사후 통일적용」):
    // the stamp's trail goes along every point the OS saw ([PenPath]), as
    // a stroke's line does — it went from the newest point of each move
    // to the next, straight across what the hand did while the UI was
    // busy. The dropper reads where the press is now.
    if (canvasToolStamps(_brush.tool)) {
      for (final point in PenPath.eventsOf(event)) {
        _tap.dragStampTo(_viewportState.canvasPointOf(point));
      }
      return;
    }
    if (_brush.tool == CanvasTool.eyedropper) {
      _tap.toolTapHandler()?.call(_viewportState.canvasPointOf(event));
    }
  }

  /// The drawing view's [ShapeShow] while it is mounted — how a shape being
  /// dragged shows its actual result, and lands as shown
  /// ([_showTracedShape], [_drawTracedShape]). ⛔Kept by [ViewHand]'s count,
  /// not the last word: the view is built anew whenever the active row's
  /// opacity crosses 1 (the wrap in [_buildViewportContent]), and the old
  /// view's goodbye comes after the new one's hello (F-419).
  final ViewHand<ShapeShow> _shapeShow = ViewHand();

  /// The drawing view's [StrokeLander] while it is mounted, counted as
  /// [_shapeShow] is.
  final ViewHand<StrokeLander> _viewLander = ViewHand();

  /// The drawing view's [GradientRangeHold] while it is mounted, counted
  /// as [_shapeShow] is — where a shape fill's outline is held for its
  /// gradient ([_fillDrawnOutline]).
  final ViewHand<GradientRangeHold> _rangeHold = ViewHand();

  /// Whether a range is held for its gradient — the next press is its
  /// gradient's, so the selection layer lets it through to the drawing
  /// view ([_selectionLayer]).
  bool get _aRangeIsHeld => _holdNow?.holdsARange ?? false;

  /// The hold of the view a range is held on — on content that is not one
  /// cel, the one of its views that holds it.
  GradientRangeHold? get _holdNow => switch (widget.contentMarks) {
    final marks? => marks.heldRange,
    null => _rangeHold.now,
  };

  /// The line Shift holds on this canvas (I-121) — ONE for every path the
  /// hand draws here, the stroke's, the lasso's and the stamp's, so a line
  /// a hold kept goes on whichever of them draws next. It asks whether
  /// Shift is still held, by the key or by a finger resting on the glass
  /// ([CanvasTouchContacts.constrainIsHeld]), for as long as it keeps one
  /// (F-592), and goes with the panel ([_stopHearingTheHand]).
  final ShiftLine _shiftLine = ShiftLine(
    held: CanvasTouchContacts.constrainIsHeld,
  );

  /// The hand as the app hears it beyond this canvas, for the panel's life:
  /// a finger landing anywhere — and this canvas's aim, told the app
  /// ([CanvasUnderTheHand]): where the held eyedropper takes the tool.
  void _hearTheHand() {
    // 🚨D34 최종: a finger ANYWHERE drops the tool aim — see
    // [CanvasTouchContacts.addAppWideTouchListener] and [_handleAppWideTouch].
    CanvasTouchContacts.addAppWideTouchListener(_handleAppWideTouch);
    _toolCursorHover.addListener(_tellTheHand);
  }

  void _stopHearingTheHand() {
    CanvasTouchContacts.removeAppWideTouchListener(_handleAppWideTouch);
    _toolCursorHover.removeListener(_tellTheHand);
    CanvasUnderTheHand.report(this, aimed: false);
    _shiftLine.letGo();
  }

  /// Whether this canvas has an aim, told the app ([CanvasUnderTheHand]).
  void _tellTheHand() =>
      CanvasUnderTheHand.report(this, aimed: _toolCursorHover.value != null);

  /// What a save lands first (R9-rest): the stroke the view's pen is in
  /// AND the text in hand — nothing while no view is up. Held up for the
  /// panel's life ([BrushCanvasPanel.strokeLander]); it asks the view's
  /// hand when the save does.
  LandedNow _landWorkInFlight() => _text.landBeside(_viewLander.now);

  /// The keeper [_landWorkInFlight] is held up to — taken as the panel
  /// comes up, so it is put down there as the panel goes.
  late final ViewHand<StrokeLander>? _saveKeeper = widget.strokeLander;

  /// Where the shape being dragged is laid on content that is not one cel
  /// ([ContentMarks.shapeTargetsAt]) — taken at the press, gone with the
  /// drag: the view under the press first, then every other it may go on
  /// into.
  List<_ShapeSeat>? _contentSeats;

  /// Where what the shape tool traces is laid: the drawing view, on the row
  /// as the canvas shows it — or, on content that is not one cel, the seats
  /// the press took.
  List<_ShapeSeat> get _shapeSeats => widget.contentMarks == null
      ? [
          if (_shapeShow.now case final show?)
            (
              show: show,
              hold: () => _rangeHold.now,
              onTheCel: _selectionSeat.pointOnTheRow,
              clip: _selectionSeat.clipNow,
              takes: (_) => true,
              cel: null,
            ),
        ]
      : _contentSeats ?? const [];

  /// The seats [ContentMarks.targetsAt] answers for a hand at [at] on this
  /// panel's canvas.
  ///
  /// [onTheScreen] is the way there from the canvas the hand's points are on
  /// — the stage's, for what the selection layer traces.
  List<_ShapeSeat> _seatsAt(
    CanvasPoint at, {
    required bool pressed,
    required Offset Function(CanvasPoint point) onTheScreen,
  }) => [
    for (final target
        in widget.contentMarks?.targetsAt(
              onTheScreen(at),
              pressed: pressed,
            ) ??
            const <ContentShapeTarget>[])
      (
        show: target.show,
        hold: target.hold,
        onTheCel: (point) => target.onTheCel(onTheScreen(point)),
        clip: target.clip,
        takes: target.takes,
        cel: target.cel,
      ),
  ];

  /// What the content a mark goes over and may not mark says
  /// ([ContentMarks.refusals]), of paths on this panel's canvas — null on
  /// one cel.
  _Refusals? _refusalsUnder(Offset Function(CanvasPoint point) onTheScreen) {
    final said = widget.contentMarks?.refusals();
    return said == null
        ? null
        : (path, {required inside}) =>
              said([...path.map(onTheScreen)], inside: inside);
  }

  /// The shape tool's question at its press
  /// ([CanvasSelectionLayer.onPressNeedsCel]). On one cel it is the door
  /// over the view ([_markDoorOverTheView]); on content that is not one
  /// cel, the view under the press (F-420), and every other the drag may
  /// come to.
  bool Function(CanvasPoint at)? get _shapePressNeedsCel {
    if (widget.contentMarks == null) {
      final door = _markDoorOverTheView;
      return door == null ? null : (_) => door();
    }
    return (at) {
      final seats = _contentSeats = _seatsAt(
        at,
        pressed: true,
        onTheScreen: _onStage.onTheScreen,
      );
      _refuseUnder = _refusalsUnder(_onStage.onTheScreen);
      return seats.isNotEmpty;
    };
  }

  /// Has what the shape being dragged goes over and may not mark say why
  /// ([_refusalsUnder]) — asked as it lands.
  _Refusals? _refuseUnder;

  /// [point] of this panel's canvas on the screen, under content laid over
  /// it.
  Offset _onTheScreen(CanvasPoint point) {
    final local = _viewportState._viewport.canvasToViewport(point);
    return _box.localToGlobal(Offset(local.x, local.y));
  }

  /// A finished shape-fill outline on content that is not one cel: the
  /// range it covers of the cel it was drawn over ([ContentMarks
  /// .outlineTarget]), landed or held for its gradient as the canvas's is
  /// ([_fillDrawnOutline]).
  void _fillOutlineOnTheContent(
    CanvasSelectionRegion outline,
    CanvasPoint begunAt,
  ) {
    final corners = [_onStage.onTheScreen(begunAt)];
    outline.mapped((point) {
      corners.add(_onStage.onTheScreen(point));
      return point;
    });
    final target = widget.contentMarks?.outlineTarget(corners);
    final hold = target?.hold();
    if (target == null || hold == null) {
      return;
    }
    // A sheet's window is laid straight, so none of its points is lost on
    // the way: where one is, there is no outline.
    var whole = true;
    final area = outline.mapped((point) {
      final there = target.onTheCel(_onStage.onTheScreen(point));
      whole = whole && there != null;
      return there ?? point;
    });
    final range = whole
        ? regionFillRange(
            region: area,
            opacity: _brush.activeOpacity,
            antiAlias: _brush.fillOptions.antiAlias,
          )
        : null;
    if (range == null) {
      return;
    }
    if (_aGradientIsInHand) {
      hold.hold(range);
    } else {
      hold.land(range);
    }
  }

  /// Whether the stamp's ghost is what [_shapeShow] shows — so a ghost
  /// going away takes back only itself, never a shape being dragged.
  bool _ghostShown = false;

  /// Whether the ghost is to be asked again at the end of this frame
  /// ([_askTheGhostAgain]) — once however many things ask.
  bool _ghostAskWaiting = false;

  /// 🚨THE STAMP'S GHOST IS WHAT A CLICK THERE LANDS — on the cel on screen,
  /// the door's own answer for it ([pieceDabs]), laid by the view as a
  /// dragged shape is: the last whole ghost stays up until the next is
  /// whole, while the cursor keeps its own pace.
  /// 🗣️brush-fidelity-Q9 (유저 2026-10-18): 「통일하면 좋음」 — every mode,
  /// normal too, pre-blended (on the CPU then, by the engine now); Q10: the
  /// shape tool's law.
  ///
  /// ↩️It was drawn on the GPU, `preBlended: false` on purpose: a hover
  /// ghost has no committed tiles to stand for, so pre-blending (what buys
  /// a stroke its byte-exact preview, R27 #4) was judged not worth it. That
  /// drew a mode the GPU has no blend for as normal (brush-fidelity-Q7), and
  /// a selection not at all.
  void _showStampGhost() {
    if (widget.contentMarks != null) {
      _showGhostOnTheContent();
      return;
    }
    final show = _shapeShow.now;
    final preview = _stampPreview.value;
    final coordinator = widget.coordinator;
    if (show == null) {
      return;
    }
    if (preview == null ||
        coordinator == null ||
        // A press there lays nothing: the cel's picture would not read.
        coordinator.whyAnEditOfItIsRefused(coordinator.activeFrameKey) !=
            null) {
      if (_ghostShown) {
        _ghostShown = false;
        show.drop();
      }
      return;
    }
    _ghostShown = true;
    show.show(_stampGhostArea(preview, coordinator));
  }

  /// The views of content that is not one cel the ghost is up in.
  List<ShapeShow> _ghostUpIn = const [];

  /// [_showStampGhost] on content that is not one cel: what a click there
  /// lands in every view the piece comes to, each its own part.
  void _showGhostOnTheContent() {
    final preview = _stampPreview.value;
    final before = _ghostUpIn;
    final now = _ghostUpIn = <ShapeShow>[];
    if (preview != null) {
      final aim = preview.canvasRect.center;
      final centre = CanvasPoint(x: aim.dx, y: aim.dy);
      for (final seat in _seatsAt(
        centre,
        pressed: false,
        onTheScreen: _onTheScreen,
      )) {
        final area = _stampsIn(seat, [centre], (
          piece: preview.piece,
          opacity: preview.opacity,
          blend: preview.blendMode,
        ));
        if (area != null) {
          seat.show.show(area);
          now.add(seat.show);
        }
      }
    }
    for (final show in before) {
      if (!now.contains(show)) {
        show.drop();
      }
    }
    _ghostShown = now.isNotEmpty;
  }

  /// A piece laid at each of [centres], of this panel's canvas, on the cel
  /// [seat] draws — null where it comes nowhere near what the seat keeps.
  ShapeArea? _stampsIn(
    _ShapeSeat seat,
    List<CanvasPoint> centres,
    _StampLaying laying,
  ) {
    final (:piece, :opacity, :blend) = laying;
    final onTheCel = [for (final centre in centres) ?seat.onTheCel(centre)];
    Rect? bounds;
    for (final centre in onTheCel) {
      final under = Rect.fromCenter(
        center: Offset(centre.x, centre.y),
        width: piece.stampWidth + 2,
        height: piece.stampHeight + 2,
      );
      bounds = bounds?.expandToInclude(under) ?? under;
    }
    if (bounds == null || !seat.takes(bounds)) {
      return null;
    }
    late final dabs = [
      for (final centre in onTheCel)
        buildCutStampDab(piece: piece, center: centre, opacity: opacity),
    ];
    return (
      // All its bytes are made of, the cel as it stands with them
      // ([_askTheGhostAgain]).
      shape: (
        piece,
        ByList(onTheCel),
        opacity,
        blend,
        ByIdentity(seat.cel?.call()),
      ),
      pieces: () => dabs,
      blend: blend,
      selection: seat.clip,
      ready: () => true,
    );
  }

  /// The ghost of [preview] as the area the view lays ([ShapeArea]): the
  /// door's own answer for the cel on screen ([pieceDabs]), read
  /// when the view lays it — inside a frame's share, never in the build or
  /// the hover that asked.
  ShapeArea _stampGhostArea(
    CutStampPreview preview,
    BrushFrameEditingCoordinator coordinator,
  ) {
    final store = coordinator.frameStore;
    final ground = _pieceGround(coordinator);
    final rect = preview.canvasRect;
    final onCanvas = CanvasPoint(x: rect.center.dx, y: rect.center.dy);
    // The aim's own blend: its change is what re-lays the ghost
    // ([CutStampPreview.blendMode]).
    final blend = preview.blendMode;
    final stamp = PieceStamp(
      // The click's own piece ([_CanvasPanelTap.pieceCentredOn]).
      onTheRow: _tap.pieceCentredOn(
        preview.piece,
        onCanvas,
        opacity: preview.opacity,
      ),
      blend: blend,
      description: 'Stamp',
    );
    final standing = store.canonicalKeyOf(coordinator.activeFrameKey);
    final answer = _ghostAnsweredOnce(coordinator, ground, stamp, standing);
    return (
      // 🚨EVERYTHING THE GHOST'S BYTES ARE MADE OF — the aim, the cel as it
      // is now, and every fact of the ground the door reads — so whatever
      // moves under a resting hand lays it again ([_askTheGhostAgain]),
      // and nothing else does.
      shape: (
        piece: preview.piece,
        at: onCanvas,
        opacity: preview.opacity,
        blend: blend,
        standing: standing,
        cel: ByIdentity(coordinator.currentSurfaceOf(standing)),
        selection: ground.selection,
        softness: ground.options,
        ladder: ByList([
          for (final key in ground.cels)
            (key, store.canonicalKeyOf(key), ground.placementOf(key)),
        ]),
      ),
      pieces: () sync* {
        if (answer() case final answer?) {
          yield* answer.dabs;
        }
      },
      blend: blend,
      selection: () => answer()?.within,
      ready: () => true,
    );
  }

  /// The door's answer for [stamp] on [standing] ([pieceDabs]) — asked
  /// once, when the view lays the ghost: its piece and the selection the
  /// door lands it through on the cel on screen.
  PieceDab? Function() _ghostAnsweredOnce(
    BrushFrameEditingCoordinator coordinator,
    PieceGround ground,
    PieceStamp stamp,
    BrushFrameKey standing,
  ) {
    PieceDab? answered;
    var asked = false;
    return () {
      if (!asked) {
        asked = true;
        answered = pieceDabs(
          coordinator: coordinator,
          ground: ground.on(standing, coordinator.frameStore.canonicalKeyOf),
          stamp: stamp,
        )[standing];
      }
      return answered;
    };
  }

  /// The select tile's mask knobs as [BrushCanvasPanel.brushToolState]
  /// holds them (I-190-Q8) — what the ghost hears for itself
  /// ([_askTheGhostAgain]) and the pill under a finished selection shows.
  SliceOfValueListenable<BrushToolState, SelectionMaskOptions>? _mask;

  void _hearTheMask() {
    _mask = switch (widget.brushToolState) {
      final tools? => SliceOfValueListenable(
        tools,
        (BrushToolState state) => state.selectionMaskOptions,
      )..addListener(_askTheGhostAgain),
      null => null,
    };
  }

  /// What the stamp's ghost listens to, let go: the aim and the softness
  /// it is cut at ([_showStampGhost], [_askTheGhostAgain]).
  void _stopAskingTheGhost() {
    widget.contentMarks?.changes
      ?..removeListener(_askTheGhostAgain)
      ..removeListener(_text.contentMoved);
    _mask?.dispose();
    _mask = null;
    _stampPreview.removeListener(_showStampGhost);
  }

  /// 🚨THE GHOST FOLLOWS WHAT IT IS MADE OF, NOT ONLY THE HAND: asks
  /// [_showStampGhost] again at the end of the frame while a ghost is up —
  /// the cel under it written (a landing, an undo, a verb pressed on the
  /// timeline), the marquee or its softness changed, the panel stood on
  /// another cel. Its shape holds all of that, so a ghost nothing moved
  /// under asks for nothing.
  ///
  /// At the end of the frame, because the drawing view hears a build after
  /// this panel does: a cel changed under it drops the ghost of the cel
  /// that went, and one asked for before would be laid on that cel.
  void _askTheGhostAgain() {
    if (!_ghostShown || _ghostAskWaiting) {
      return;
    }
    _ghostAskWaiting = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _ghostAskWaiting = false;
        if (mounted) {
          _showStampGhost();
        }
      })
      ..ensureVisualUpdate();
  }

  /// Draw a finished shape-tool drag (I-69) — [copies], the traced path
  /// and every copy the symmetry guide made of it, the original first — as
  /// the tool is set to lay it, and as the drag showed it (Q4ⓒ):
  ///
  /// - a line of the BRUSH type as ONE STROKE of the brush in hand, laid by
  ///   the drawing view through the stroke's own code — so the selection
  ///   clips it, symmetry copies it, undo covers it and it is saved as the
  ///   stroke it is ([ShapeShow.landStroke]). ⚠️So the stroke is handed the
  ///   ORIGINAL alone ([_tracedStroke]): it makes its own copies, and
  ///   handed theirs it would copy every copy;
  /// - everything else — 「채움」, and a line of the 「일반」 type with its
  ///   inside under it or not — as ONE AREA, every copy's together
  ///   ([_tracedArea]), landed by the road a fill lands by
  ///   ([ShapeShow.land]). Where two copies overlap the area is covered
  ///   once (유저 답 I-69-Q6: 「따른다 — 도형 채우기도 같이 맞춘다」).
  ///
  /// A line carries the heads its tile is set to (I-190-Q7), drawn on each
  /// copy as part of its path ([arrowLinePath]). A stroke laid over the
  /// shape's inside (「선과 채움」, 🗣️I-190-Q4) lands over it as ONE STEP
  /// ([ShapeShow.landStroke]).
  ///
  /// An inside that waits for its gradient is held for it instead
  /// ([_holdTracedInside]).
  void _drawTracedShape(List<DrawnShapePath> copies) {
    if (_insideWaitsForItsGradient) {
      _holdTracedInside(copies);
      return;
    }
    _landTraced(
      copies,
      _shapeLaying,
    );
  }

  /// Whether the inside the shape tool traces waits for its gradient
  /// (🗣️I-190-Q6): held as a range for the next drag, where a view here
  /// holds ranges — as the fill tool's shape fill's inside is
  /// ([_fillDrawnOutline]). Where none does — content laid over the
  /// canvas that marks no cel — it lands at once.
  bool get _insideWaitsForItsGradient =>
      _brush.shapePart.laysFill &&
      _aGradientIsInHand &&
      _holdOfTheShape != null;

  /// The hold of the view the shape being dragged is drawn in.
  GradientRangeHold? get _holdOfTheShape => _shapeSeats.firstOrNull?.hold();

  /// Holds the inside [copies] traced — the traced path and every copy the
  /// guide made of it — as ONE range for its gradient (🗣️I-190-Q6: 「그리고
  /// → 다음 끌기가 그라데이션」), at the tool's own opacity and edge
  /// (I-69-Q9), with the line the tool lays over it to land with the
  /// gradient as one step (🗣️I-190-Q4 「선 + 채움」).
  void _holdTracedInside(List<DrawnShapePath> copies) {
    final seats = _shapeSeats;
    final pressed = seats.firstOrNull;
    final hold = pressed?.hold();
    final onTheCel = pressed == null ? null : _onTheCel(pressed, copies);
    _refuseTraced(copies);
    _contentSeats = null;
    if (hold == null) {
      return;
    }
    final inside = onTheCel == null
        ? null
        : CanvasSelectionRegion.unionOf(_insidesOf(onTheCel));
    final range = inside == null
        ? null
        : regionFillRange(
            region: inside,
            opacity: _brush.shapeOptions.opacity,
            antiAlias: _brush.shapeOptions.antiAlias,
          );
    if (range == null) {
      for (final seat in seats) {
        seat.show.drop();
      }
      return;
    }
    hold.hold(
      range,
      over: _overTheGradient(onTheCel!, clip: pressed!.clip),
    );
  }

  /// What the shape tool lays over the inside [onTheCel] traces — its
  /// line, where it lays one — landing with the gradient as the line lands
  /// over the inside without one ([_landTraced]), on the cel it was traced
  /// on, cut by its [clip], and on every other the inside comes out on.
  OverTheGradient? _overTheGradient(
    List<DrawnShapePath> onTheCel, {
    required SelectionClip? Function() clip,
  }) {
    if (!_brush.shapePart.laysLine) {
      return null;
    }
    final withTheBrush = _brush.shapeDrawsWithTheBrush;
    // Each cel's plain line, made once: the drag asks at every move.
    final lines = <(CanvasPoint, CanvasPoint), ShapeArea>{};
    return (
      laid: (gradient, at) {
        final there = [
          for (final path in onTheCel)
            (points: [...path.points.map(at)], closed: path.closed),
        ];
        final bounds = _boundsOf(there);
        if (withTheBrush) {
          final stroke = (path: _tracedStroke(there), pressure: 1.0);
          return (area: gradient, stroke: stroke, bounds: bounds);
        }
        final ends = (there.first.points.first, there.first.points.last);
        final line = lines[ends] ??= _tracedLine(there, clip: clip);
        return (
          area: gradient == null ? line : _laidOver(gradient, line),
          stroke: null,
          bounds: bounds,
        );
      },
      asOneStep: _asOneStep,
    );
  }

  /// [over] laid on [under], as one area — the plain line over the
  /// gradient across the inside under it.
  static ShapeArea _laidOver(ShapeArea under, ShapeArea over) => (
    shape: (under.shape, over.shape),
    pieces: () => under.pieces().followedBy(over.pieces()),
    blend: over.blend,
    selection: over.selection,
    // Both asked, whether or not the first is ready ([_tracedArea]).
    ready: () => under.ready() & over.ready(),
  );

  /// The shape a shape-tool drag has traced SO FAR — [copies], as
  /// [_drawTracedShape] takes them — shown under its outline as it will
  /// land, or taken back when there is none (유저 답 I-69-Q4ⓒ: 「윤곽선은 손을
  /// 따라오고, 실제 결과는 따라 그린다」).
  void _showTracedShape(List<DrawnShapePath>? copies) =>
      _showTraced(copies, _shapeLaying);

  /// How the shape tool lays what it traced, as it is set now
  /// ([_drawTracedShape]) — an inside waiting for its gradient laid by the
  /// gradient's drag, not here ([_insideWaitsForItsGradient]).
  _TraceLaying get _shapeLaying => (
    as: switch ((
      _brush.shapeDrawsWithTheBrush,
      _brush.shapePart.laysFill && !_insideWaitsForItsGradient,
    )) {
      (false, _) => _TracedAs.area,
      (true, false) => _TracedAs.stroke,
      (true, true) => _TracedAs.strokeOverInside,
    },
    pressure: 1,
    heads: _brush.shapeOptions.arrowheads,
  );

  /// Lands [copies] — a traced path and every copy the guide made of it,
  /// the original first — as [laying] says ([_drawTracedShape]). The shape
  /// tool's line and the line from the last stroke (I-119) both land here:
  /// 「도형도구의 직선이랑 최대한 동일하게 로직 재사용. 법 통일」.
  void _landTraced(List<DrawnShapePath> copies, _TraceLaying laying) {
    final seats = _shapeSeats;
    _refuseTraced(copies);
    _asOneStep(() {
      for (final seat in seats) {
        seat.show.landLaid(_tracedOn(seat, copies, laying));
      }
    });
    _contentSeats = null;
  }

  /// Has what [copies] go over and may not mark say why.
  void _refuseTraced(List<DrawnShapePath> copies) {
    final refuseUnder = _refuseUnder;
    _refuseUnder = null;
    if (refuseUnder == null) {
      return;
    }
    for (final path in copies) {
      refuseUnder(
        [...path.points, if (path.closed) path.points.first],
        inside: path.closed && _brush.shapePart.laysFill,
      );
    }
  }

  /// [land] as one step: the inside and the stroke over it land as two
  /// commits, and so does what goes on into another cel.
  void _asOneStep(VoidCallback land) => switch (widget.historyManager) {
    final history? => history.runAsOneStep(
      BrushStrokeHistoryCommand.label,
      land,
    ),
    null => land(),
  };

  /// [_landTraced]'s show: [copies] traced so far, shown as they will land
  /// — or, null, taken back ([_showTracedShape]).
  void _showTraced(List<DrawnShapePath>? copies, _TraceLaying laying) {
    for (final seat in _shapeSeats) {
      seat.show.showLaid(
        copies == null ? null : _tracedOn(seat, copies, laying),
      );
    }
    if (copies == null) {
      // The drag is over without a shape: what its press took goes too.
      _contentSeats = null;
      _refuseUnder = null;
    }
  }

  /// [copies] as [seat] lays them ([_landTraced]) — null where they come
  /// nowhere near what it keeps, or there is nothing to draw on.
  ShapeLaid? _tracedOn(
    _ShapeSeat seat,
    List<DrawnShapePath> copies,
    _TraceLaying laying,
  ) {
    final onTheCel = _withHeads(_onTheCel(seat, copies), laying.heads);
    if (onTheCel == null) {
      return null;
    }
    final bounds = _boundsOf(onTheCel);
    if (!seat.takes(bounds)) {
      return null;
    }
    return (
      area: laying.as == _TracedAs.stroke
          ? null
          : _tracedArea(onTheCel, clip: seat.clip),
      stroke: laying.as == _TracedAs.area
          ? null
          : (path: _tracedStroke(onTheCel), pressure: laying.pressure),
      bounds: bounds,
    );
  }

  /// As far as the shape tool can lay anything along [onTheCel]: past its
  /// path by what the brush throws from it ([strokeReachOf]) or the plain
  /// line's width.
  Rect _boundsOf(List<DrawnShapePath> onTheCel) {
    final first = onTheCel.first.points.first;
    var bounds = Offset(first.x, first.y) & Size.zero;
    for (final path in onTheCel) {
      for (final point in path.points) {
        bounds = bounds.expandToInclude(
          Offset(point.x, point.y) & Size.zero,
        );
      }
    }
    return bounds.inflate(
      math.max(
        strokeReachOf(_brush.toInputSettings()),
        _brush.shapeOptions.size,
      ),
    );
  }

  /// [onTheRow] with [heads] drawn on every open path, in the row's own
  /// artwork as the line's width is ([arrowLinePath]) — the line's two
  /// ends. An outline that closes has no end to carry one.
  static List<DrawnShapePath>? _withHeads(
    List<DrawnShapePath>? onTheRow,
    LineArrowheads heads,
  ) => onTheRow == null
      ? null
      : [
          for (final path in onTheRow)
            if (path.closed)
              path
            else
              (points: arrowLinePath(path.points, heads), closed: false),
        ];

  /// The STROKE the shape tool lays for [onTheRow] where it draws with the
  /// brush: along the original alone — the stroke makes the guide's copies
  /// itself — and round to its start again where it is closed.
  List<CanvasPoint> _tracedStroke(List<DrawnShapePath> onTheRow) {
    final path = onTheRow.first;
    return [...path.points, if (path.closed) path.points.first];
  }

  /// [copies] on the cel [seat] draws: traced on the canvas, drawn in the
  /// row's own artwork (a-marquee-on-a-posed-row). Null when there is
  /// nothing to draw on — no copy, or a placement that collapsed the row.
  static List<DrawnShapePath>? _onTheCel(
    _ShapeSeat seat,
    List<DrawnShapePath> copies,
  ) {
    final onTheRow = <DrawnShapePath>[];
    for (final path in copies) {
      final points = <CanvasPoint>[];
      for (final point in path.points) {
        final there = seat.onTheCel(point);
        if (there == null) {
          return null;
        }
        points.add(there);
      }
      onTheRow.add((points: points, closed: path.closed));
    }
    return onTheRow.isEmpty ? null : onTheRow;
  }

  /// The AREA the shape tool lays for [onTheRow] where it does not draw
  /// with the brush — the inside, then the plain line over it
  /// ([_shapeToolCoats]; 🗣️I-190-Q4 「채움 먼저, 선을 그 위에」), every
  /// copy's together, under the tool's blend: one area, one landing.
  /// Exactly the area — it grows by nothing — at the tool's OWN opacity
  /// and with the tool's own edge: no brush is read (유저 답 I-69-Q8:
  /// 「일반은 브러시랑 전혀 관계없는 독립적인것임」 · Q9: 「채움은 타입과
  /// 무관하다」).
  ShapeArea _tracedArea(
    List<DrawnShapePath> onTheRow, {
    required SelectionClip? Function() clip,
  }) {
    final antiAlias = _brush.shapeOptions.antiAlias;
    final (:inside, :line) = _shapeToolCoats(onTheRow, antiAlias: antiAlias);
    return _coatsLaid([?inside, ?line], antiAlias: antiAlias, clip: clip);
  }

  /// The plain line alone along [onTheCel] — what goes over a gradient
  /// ([_overTheGradient]).
  ShapeArea _tracedLine(
    List<DrawnShapePath> onTheCel, {
    required SelectionClip? Function() clip,
  }) {
    final antiAlias = _brush.shapeOptions.antiAlias;
    return _coatsLaid(
      [?_lineCoat(onTheCel, antiAlias: antiAlias)],
      antiAlias: antiAlias,
      clip: clip,
    );
  }

  /// [coats] as one area, each over the one before.
  ShapeArea _coatsLaid(
    List<_Coat> coats, {
    required bool antiAlias,
    required SelectionClip? Function() clip,
  }) {
    final blend = _brush.activeBlendMode;
    final told = [for (final coat in coats) _toldOnceAsked(coat.region)];
    return (
      shape: (coats.firstOrNull, coats.elementAtOrNull(1), antiAlias, blend),
      pieces: () => coats.expand(
        (coat) => regionFillPieces(
          region: coat.region,
          color: coat.color,
          opacity: coat.opacity,
          antiAlias: antiAlias,
        ),
      ),
      blend: blend,
      selection: clip,
      // Each asked, the first time, whether or not the one before is told.
      ready: () => told.fold(true, (all, ready) => ready() && all),
    );
  }

  /// Whether [area]'s runs are told — asked ahead the first time it is
  /// asked ([BrushCanvasPanel.runsAskedAhead]), so a shape the hand only
  /// passed over asks nothing.
  bool Function() _toldOnceAsked(CanvasSelectionRegion area) {
    var told = false;
    var asked = false;
    return () {
      if (!asked) {
        asked = true;
        unawaited(
          _runsAskedAhead(area).then(
            (_) => told = true,
            onError: (Object _) => told = true,
          ),
        );
      }
      return told;
    };
  }

  Future<void> _runsAskedAhead(CanvasSelectionRegion region) =>
      widget.runsAskedAhead?.call(region) ?? region.askRunsAhead();

  /// What the shape tool lays as AREAS — [onTheRow] being the traced path
  /// and its copies in the row's own artwork, each coat every copy's:
  ///
  /// - [inside] where it lays one (「채움」 · 「선과 채움」, 유저 답 I-69-Q7
  ///   메모): the shape's inside. Only a shape that HAS one gets here
  ///   ([BrushToolState.shapePart]), and its path is its outline. In the
  ///   colour in hand, and in the colour behind under a line (🗣️I-190-Q4
  ///   「선은 주색, 채움은 보조색」); at the tool's OWN opacity whatever
  ///   lays the line (유저 답 I-69-Q9: 「채움은 타입과 무관하다」), whole —
  ///   an outline's inside has no width for a pixel to hold;
  /// - [line], a line of the 「일반」 type: the line's own area, the tool's
  ///   size across and turning as the tool says ([plainLineRegion]), in the
  ///   colour in hand. A line of the brush type is no area: it is the
  ///   stroke laid over the inside ([_drawTracedShape]).
  ///
  /// ⚠️No inside under a line where the host hands no colour behind
  /// ([BrushCanvasPanel.colorBackground]) — and every host a hand draws in
  /// hands one. Nor an inside waiting for its gradient: the gradient's drag
  /// lays it ([_holdTracedInside]).
  ({_Coat? inside, _Coat? line}) _shapeToolCoats(
    List<DrawnShapePath> onTheRow, {
    required bool antiAlias,
  }) {
    final part = _brush.shapePart;
    final insideIn = part == ShapePart.lineAndFill
        ? widget.colorBackground?.value
        : _brush.color;
    return (
      inside: !part.laysFill || insideIn == null || _insideWaitsForItsGradient
          ? null
          : _coatOf(
              _insidesOf(onTheRow),
              color: insideIn,
              opacity: _brush.shapeOptions.opacity,
            ),
      line: !part.laysLine || _brush.shapeDrawsWithTheBrush
          ? null
          : _lineCoat(onTheRow, antiAlias: antiAlias),
    );
  }

  _Coat? _lineCoat(List<DrawnShapePath> onTheRow, {required bool antiAlias}) {
    final mark = markUnderAPixel(
      _brush.shapeOptions.size,
      antiAliased: antiAlias,
    );
    return _coatOf(
      [
        for (final path in onTheRow)
          ?plainLineRegion(
            points: path.points,
            closed: path.closed,
            width: mark.width,
            corners: _brush.shapeOptions.corners,
          ),
      ],
      color: _brush.color,
      opacity: _brush.activeOpacity * mark.opacity,
    );
  }

  static _Coat? _coatOf(
    List<CanvasSelectionRegion> regions, {
    required int color,
    required double opacity,
  }) => switch (CanvasSelectionRegion.unionOf(regions)) {
    final region? => (region: region, color: color, opacity: opacity),
    null => null,
  };

  /// The insides of [onTheRow]'s outlines — a shape's path is its outline
  /// — laid at once ([_shapeToolCoats]) or held for a gradient
  /// ([_holdTracedInside]).
  static List<CanvasSelectionRegion> _insidesOf(
    List<DrawnShapePath> onTheRow,
  ) => [
    for (final path in onTheRow)
      CanvasSelectionRegion.shape(CanvasSelectionShape(path.points)),
  ];

  /// Paint a finished shape-fill outline — with every copy the symmetry
  /// guide made of it, as one region — filled as ONE area, as a selection
  /// takes them (유저 답 I-69-Q6).
  ///
  /// Straight through the stroke funnel like the bucket's own pieces, so
  /// the live selection clips it, undo covers it and serialization is free
  /// — the fill has landed this way since P6 and the shape fill is the same
  /// stamp from a different source.
  ///
  /// 🚨With the fill's gradient on it lays nothing yet (I-160: 「올가미같은것도
  /// 올가미로 범위고르고 그 다음 드래그 같은느낌」): the area is held, marked,
  /// in the drawing view as the bucket's lift holds its flood, and the next
  /// press drags its gradient through the bucket's own press
  /// ([GradientRangeHold]).
  void _fillDrawnOutline(CanvasSelectionRegion outline) {
    final build = widget.shapeFillDabsFor;
    // Drawn on the canvas, painted into the row's own artwork where the row
    // shows it (a-marquee-on-a-posed-row).
    final area = _selectionSeat.regionOnTheRow(outline);
    if (build == null || area == null) {
      return;
    }
    final hold = _rangeHold.now;
    final rangeFor = widget.shapeFillRangeFor;
    if (hold != null && rangeFor != null && _aGradientIsInHand) {
      // Nothing to hold it on where [_layArea] has nothing to lay it on.
      final range = widget._editableCoordinator == null
          ? null
          : rangeFor(area);
      if (range != null) {
        hold.hold(range);
      }
      return;
    }
    _layArea((color) => build(area, color));
  }

  /// Lays an AREA as one stroke, whichever tool drew it — the fill tool's
  /// shape fill, the shape tool's fill, its plain line: the stamp pieces
  /// are [build]'s, and everything after them is one road.
  void _layArea(List<BrushDab> Function(int color) build) {
    // Laid on the cel as it stands — where its picture reads: an area
    // traced with no press of its own (the shape fill's) is asked here.
    if (widget._editableCoordinator == null || !_anEditMayBegin()) {
      return;
    }
    final dabs = build(_brush.color);
    if (dabs.isEmpty) {
      return;
    }
    final blend = _brush.activeBlendMode;
    _commitSourceStroke(
      BrushStrokeCommitData(
        sourceDabs: [for (final dab in dabs) dab.underBlend(blend)],
        blendMode: blend,
      ),
    );
  }

  /// Drop the held piece back where it was cut from.
  ///
  /// TS8: whether it lands over what is there or under it is the STAMP's
  /// BLEND, not a second button. 위/아래 was always COMPOSITE ORDER rather
  /// than a layer row (유저 확정), which is precisely what `color`/`behind`
  /// are — so the pair collapsed into the list every other tool already
  /// has, and every other mode came along with them.
  ///
  /// It presses at the STAMP's opacity like every other stamp route (유저
  /// 2026-08-15). Read from the stamp's own field rather than from
  /// [BrushToolState.activeOpacity]: today the button only exists inside the
  /// stamp tile so the two are the same number, but a shortcut added later
  /// would reach this from the brush — and then "active" would mean the 40%
  /// left over from shading, which is exactly the leak TP1's per-tool fields
  /// were built to make impossible.
  ///
  /// 🗣️I-28-paste-in-place-Q1 (유저 2026-10-01): 「같은 문으로 — 범위 전부 ·
  /// 페더 따름」 — on every cel 픽셀 붙여넣기 would land on, through the
  /// selection's softness ([_landStamp]). ↩️It asked for a cel under the
  /// playhead first; the ground answers that now, as it does for the paste.
  ///
  /// 🗣️F-551 (유저 2026-11-04): behind the app's wait window, under the
  /// button's name — where it lands on more than one cel (F-566).
  void pasteCutPieceAtOrigin() {
    final piece = widget.cutPieceSlot?.piece;
    if (piece == null) {
      return;
    }
    // ONE dab for every row: the piece goes back where it was cut from,
    // whichever row takes it.
    final dab = buildCutPasteDab(piece, opacity: _brush.cutStampOpacity);
    final coordinator = widget.coordinator;
    unawaited(
      takeBehindTheWaitWindow(
        context,
        _landStamp(_stampLaying([(_, _) => dab])),
        window: AppWaitWindow.working(
          editorActionLabel(EditorActionIds.cutStampPasteAtOrigin),
        ),
        blocks: coordinator == null
            ? const []
            : _pieceGround(coordinator).cels,
      ),
    );
  }

  /// The held piece laid as [laid] lays it ([PieceStamp.laid]), in the
  /// stamp's own blend — as its opacity is ([pasteCutPieceAtOrigin]) and as
  /// its ghost shows it. ↩️It read the tool in hand — the same number only
  /// while the stamp's own tile was the one pressing.
  PieceStamp _stampLaying(List<PieceOnTheRow> laid) => PieceStamp.along(
    laid: laid,
    blend: _brush.cutStampBlendMode,
    description: 'Stamp',
  );

  /// Lands [stamp] on [ground] — the ground a press reads now, unless the
  /// press that began a drag read it already ([_StampTrail]).
  ///
  /// 🚨★★★**ALL THREE STAMP ROADS, THROUGH THE PIECE DOOR** ([pieceLandings])
  /// — a press on the canvas, a drag's trail and 원래 위치에 붙여넣기 land
  /// where 픽셀 붙여넣기 lands: every cel the ladder names, each through the
  /// selection as its own row shows it, one undo.
  ///
  /// 🗣️F-293 (유저 2026-10-05): 「잘라내기도구의 스탬프, 여러 프레임 선택해서
  /// 여러프레임 붙여넣을수있도록. **색편집의 픽셀붙여넣기랑 법 통일**」 · 「선택
  /// 범위로 선택한채로 커서로 붙여넣거나, 원래 위치에 붙여넣기나 동일하게」.
  ///
  /// ↩️They went down the stroke funnel ([_commitSourceStroke]), which lands
  /// on the cel you stand on and cuts through a selection's hard outline.
  /// The erase flag a stamp's dab wears rode along here; the door sets it.
  ///
  /// 🗣️F-551-Q2 (유저 2026-11-04): 「캔버스 스탬프는 지금처럼 창 없이」 — the
  /// press and the trail land here at once, with no wait window: the press
  /// is the trail's first stamp, and a window put ahead of it would land the
  /// trail before the press. Only 원래 위치에 붙여넣기 stands behind one
  /// ([pasteCutPieceAtOrigin]).
  ///
  /// The press: its landings named as it is pressed, the step that lands
  /// them, and each cel's landing worked out ahead of it for the door that
  /// stands it behind the window (`BrushLiftMoveHistoryCommand.workAhead`,
  /// 🗣️F-615) — a press on the canvas takes its step at once.
  ///
  /// [shown] names the cel a drag's trail was already written on, and the
  /// picture it was written over: that cel lands as it shows
  /// (`BrushLiftMoveHistoryCommand.shownOver`). [rebuild] false takes the
  /// step without rebuilding the panel: a drag that lands as the canvas
  /// goes away ([_StampTrail.leave]).
  PressedStep _landStamp(
    PieceStamp stamp, {
    PieceGround? ground,
    ({BrushFrameKey cel, BitmapSurface before})? shown,
    bool rebuild = true,
  }) {
    final coordinator = widget.coordinator;
    if (coordinator == null) {
      return (ahead: null, step: () {});
    }
    final landed = pieceLandings(
      coordinator: coordinator,
      ground: ground ?? _pieceGround(coordinator),
      stamp: stamp,
      cacheInvalidationSink: widget.cacheInvalidationSink,
    );
    if (shown != null) {
      landed[shown.cel]?.landing.shownOver(shown.before);
    }
    if (landed.isEmpty) {
      // No cel named, or nothing of the piece inside the selection: nothing
      // lands, nothing undoes.
      return (ahead: null, step: () {});
    }
    // What landed, cut as it landed — the pixels 확정 lays down again
    // ([LastStrokeSlot]): the cel you stand on's share when it took one.
    // ⛔The stamp is the one drawing verb that does not pass
    // [_commitSourceStroke], so it is the one that records itself.
    final standing = coordinator.frameStore.canonicalKeyOf(
      coordinator.activeFrameKey,
    );
    final record = landed[standing] ?? landed.values.first;
    final landings = [for (final cel in landed.values) cel.landing];
    final history = widget.historyManager;
    final step = history == null
        ? null
        : oneStepOf(stamp.description, landings);
    return (
      ahead: switch (step) {
        final WorksAheadCommand works => works.workAhead(undo: false),
        _ => null,
      },
      step: () {
        if (!mounted) {
          return;
        }
        widget.lastStroke?.hold(
          BrushStrokeCommitData(
            sourceDabs: record.dabs,
            blendMode: stamp.blend,
            selection: record.within,
          ),
          step: null,
        );
        _takeTheStamp(step, landings, rebuild: rebuild);
      },
    );
  }

  /// The stamp's [step] taken, as one undo — or, in a headless host with no
  /// history to take it (focused tests), its [landings] landed raw.
  ///
  /// [rebuild] false while the panel is being disposed: a rebuild asked of
  /// a State on its way out throws ([_landStamp]).
  void _takeTheStamp(
    Command? step,
    List<Command> landings, {
    required bool rebuild,
  }) {
    final history = widget.historyManager;
    void take() {
      if (history == null || step == null) {
        for (final landing in landings) {
          landing.execute();
        }
        return;
      }
      history.execute(step);
    }

    if (!rebuild) {
      take();
      return;
    }
    setState(take);
    // ⛔The ghost is not asked again here: the rebuild above asks, as an
    // undo's does ([_askTheGhostAgain]) — one road for every write under
    // it. ↩️It was asked here, a count of stamps landed in its shape: an
    // undo, or a verb pressed on the timeline, left it showing a cel that
    // was gone.
  }

  /// The ground a press reads, and the ghost with it: the host's
  /// ([BrushCanvasPanel.pieceGround]) — or, with no session behind this
  /// panel, the cel you stand on, when it can be drawn on, through what
  /// this panel holds.
  PieceGround _pieceGround(BrushFrameEditingCoordinator coordinator) =>
      widget.pieceGround?.call() ??
      PieceGround(
        cels: [
          if (widget._editableCoordinator != null) coordinator.activeFrameKey,
        ],
        placementOf:
            widget.cellPlacementOf ?? (_) => widget.interactiveContentPose,
        selection: widget.selectionCommands?.region,
        options: _brush.selectionMaskOptions,
      );

  /// 확정's normal-state half: the last drawing action, laid down again at
  /// the same place on the cel you stand on — one step, one undo
  /// (confirm-button, 유저 2026-09-24).
  ///
  /// ⛔What landed, cut by the selection it landed through
  /// ([BrushStrokeCommitData.selection]) — not by the marquee standing now:
  /// the screen showed it so, and what 확정 lays must be what was seen
  /// (관제 2026-11-14 by 유저 09-17 「보이는 중이랑 결과랑 절대로 다르면 안
  /// 되」, then 유저 11-14 Q2 「그릴 때 보이던 모양대로」, board
  /// `a-selection-mask-is-built-on-the-cpu-at-every-move`).
  /// ↩️From 09-24 it went down [_commitSourceStroke] whole, and the live
  /// selection cut it again — the funnel reused, which nobody had asked
  /// for. It lands the way a stroke lands all the same ([_landStroke]).
  void _reinputLastStroke() {
    final landed = widget.lastStroke?.heldOn(null) ?? const [];
    if (landed.isEmpty) {
      return;
    }
    void lay() => _asOneStep(() {
      for (final (box: _, :stroke) in landed) {
        _landStroke(stroke);
      }
    });
    if (widget._editableCoordinator != null) {
      // Laid on the cel as it stands — where its picture reads.
      if (_anEditMayBegin()) {
        lay();
      }
      return;
    }
    // No cel to lay it on: the door a stroke on an empty cell takes — the
    // auto frame makes one, or the shell says why not.
    if (!(widget.onStrokeNeedsCel?.call() ?? false)) {
      return;
    }
    // ⚠️A frame apart, for the reason the press that makes its cel waits
    // (`_BrushEditCelPress`): the block exists now, and the rebuild that
    // stands this canvas on it comes after. The block and the stroke still
    // land as ONE undo — the stroke takes the block as its prefix — and a
    // block no stroke claimed keeps its own (I-10).
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && widget._editableCoordinator != null) {
          lay();
        }
        widget.onAutoFrameSettled?.call();
      })
      ..ensureVisualUpdate();
  }

  void _commitSourceStroke(BrushStrokeCommitData rawStrokeData) {
    // Only reachable from a stroke the interactive canvas began, and it
    // begins one only on a cel whose row takes strokes — the two halves
    // [_editableCoordinator] asks. ↩️F-196: the view used to hear only the
    // cel half, so a lane's stroke reached this and threw.
    final coordinator = widget._editableCoordinator!;
    final strokeData = _selectionSeat.clipStrokeToSelection(
      rawStrokeData,
      surface: coordinator.currentSurfaceOf(coordinator.activeFrameKey),
    );
    if (strokeData == null) {
      // Entirely outside the selection: nothing lands, nothing undoes.
      // The live overlay already showed it clipped, so the pen-up is
      // simply the overlay clearing.
      setState(() {});
      return;
    }
    // What landed, with the selection it landed through — what 확정 lays
    // down again.
    // ⛔Here, for every verb that comes down this funnel: each passes this
    // line, so none can be the one that forgets to record itself. The one
    // drawing verb that lands elsewhere — the cut tool's stamp, through the
    // piece door — records at its own ([_landStamp]).
    widget.lastStroke?.hold(
      strokeData,
      step: widget.historyManager?.gestures.stepUnderWay,
    );
    _landStroke(strokeData);
  }

  /// [strokeData] onto the cel you stand on, as one step of the history —
  /// a stroke past the funnel, or the one 확정 lays down again.
  void _landStroke(BrushStrokeCommitData strokeData) {
    final coordinator = widget._editableCoordinator!;
    setState(() {
      final historyManager = widget.historyManager;
      if (historyManager == null) {
        coordinator.commitSourceStroke(
          sourceDabs: strokeData.sourceDabs,
          cacheInvalidationSink: widget.cacheInvalidationSink,
          prerasterizedStrokePixels: strokeData.strokePixels,
          prerasterizedStrokeBounds: strokeData.strokeBounds,
          blendMode: strokeData.blendMode,
          strokeOpacity: strokeData.strokeOpacity,
          promotedBase: strokeData.promotedBase,
          promotedTiles: strokeData.promotedTiles,
          selection: strokeData.selection,
        );
        return;
      }
      // Null for a stroke that lands nothing — it makes no step (F-666);
      // a frame its pen-down made still does.
      final stroke = BrushStrokeHistoryCommand.of(
        coordinator: coordinator,
        strokeData: strokeData,
        cacheInvalidationSink: widget.cacheInvalidationSink,
      );
      // ⚠️The prefix ALREADY RAN at pen-down and re-running it is a
      // no-op: `UpdateLayerTimelineCommand` holds its before/after from
      // construction, so applying `after` twice writes the same layer. The
      // stroke runs for the first time here, into the block that prefix
      // made.
      historyManager.executeAsOneStep(_drawnOnANewFrame, [
        ?widget.takeStrokePrefixCommand?.call(),
        ?stroke,
      ]);
    });
  }
}

/// EVERY canvas panel wears the same chrome: none.
///
/// The shell used to come in two shapes. The floor got capsules floating on
/// the artwork; every other canvas surface — the timesheet, the conte, the
/// envelope, the media viewer — got a framed panel with a status strip
/// across the top (the project name, the host's own buttons) and a bar
/// across the bottom (the scrollbar and the view controls). Two shapes for
/// the same thing, and the second one spent two rows of every paper panel
/// saying what the tab already said.
///
/// 유저, R2 #12·#13: the strip goes, the bar goes, the frame goes. What a
/// panel actually needs comes back as a pill on the artwork, exactly the way
/// the floor's does — so there is one canvas panel with one vocabulary, and
/// a paper panel differs from the drawing only in which buttons its pill
/// carries.
class _CanvasEditorPanelShell extends StatelessWidget {
  /// 🗣️F-209 (유저 2026-09-28): 「도킹시 스크롤바는 어차피 창 최대크기로
  /// 되어있으니까 그냥 알약이아니라 패널로서 공간 차지해서? 두자. 뒤에 캔버스
  /// 안보이게 되도 되니까」 — and the two capsules that F-201 stretched along
  /// their whole edges (「도킹된 패널은 스크롤바 알약 최대치로 늘리자 길이」)
  /// crossed at the corner (「가로 세로 스크롤바끼리 오른쪽끝에서 서로
  /// 겹치니까 안겹치도록」). A DOCKED panel's panbars are its own lanes now,
  /// flush with its right and bottom edges and meeting at a corner square of
  /// neither's. The artwork runs on behind them, and framing keeps out from
  /// under them as it does from under a panel (`_framingInsets`). A lane in
  /// a column of its own is [lane] wide. A view that wears the vertical
  /// bar alone ([CanvasPanbars.tall], I-218) has the right lane alone.
  static EdgeInsets dockedLanesOf(double lane, CanvasPanbars panbars) =>
      EdgeInsets.only(
        right: lane,
        bottom: panbars == CanvasPanbars.both ? lane : 0,
      );

  /// 🗣️(유저 2026-09-30): 「판정을 알약까지 포함해서 판정. 타임시트 최대
  /// 스크롤기준이나 캔버스 재생시나 그런거」 — the pill is part of what hides
  /// the artwork, on the floor and docked alike: the band it floats in
  /// across the top edge, its margin above it and below, is cover to every
  /// frame the panel makes (Fit, playback's fit, a limit's window, the
  /// middle a zoom holds). ↩️It was a see-through capsule for a day
  /// (F-209); the user took that back for this.
  static double pillBandIn(BuildContext context) =>
      _capsuleBand(_CanvasViewportBottomBar.heightIn(context));

  /// The band a capsule floats in along the edge it rides: its own
  /// [thickness], with [_capsuleMargin] on either side of it.
  static double _capsuleBand(double thickness) =>
      _capsuleMargin + thickness + _capsuleMargin;

  /// The band the document's name stands in along the window's foot: the
  /// name and the margin under it.
  static double documentNameBandIn(BuildContext context) =>
      _CanvasDocumentName.heightIn(context) + _capsuleMargin;

  /// What [transport] hides of the artwork's bottom edge — a docked panel's
  /// band; the floor's capsule, its margin on either side, and whatever lies
  /// on that edge under it ([CanvasEdgePills.underTransport]). Nothing with
  /// no transport.
  ///
  /// 🗣️A book's page turner is cover as a movie's player is — what F-346
  /// asked of it where it stood on the left edge (유저 2026-10-12: 「왼쪽
  /// 알약도 동일하게 하나의 기준? 아무튼 그쪽도 이동가능해야하는 부분으로서
  /// 판정하도록」): zoomed in, the view goes on until the paper's edge stands
  /// above the band.
  ///
  /// ⚠️The floor's overlay — the collapsed row — frames nothing by itself
  /// ([CanvasFloorInsets.overlay]): it is see-through, and
  /// the picture does not move for it. The capsule standing ON it is not
  /// see-through, so with a transport the cover reaches from the edge up —
  /// as it reaches down past the view pill under a row at the top
  /// ([CanvasEdgePills.overViewPill]).
  static double transportCover(
    CanvasTransportBand? transport, {
    required bool onFloor,
    double underIt = 0,
  }) {
    if (transport == null) {
      return 0;
    }
    return onFloor
        ? underIt + _capsuleBand(transport.height)
        : transport.height;
  }

  const _CanvasEditorPanelShell({
    required this.rightStripBar,
    required this.horizontalStripBar,
    required this.cover,
    required this.onFloor,
    required this.lane,
    this.transport,
    required this.edgePills,
    this.viewPillBelow = false,
    this.documentName,
    this.documentAbsent = false,
    this.warning,
    this.overlay = EdgeInsets.zero,
    this.rails = CanvasSideRails.none,
    required this.panbars,
  });

  final Widget rightStripBar;

  /// Whether this panel is the FLOOR under the others — the canvas or the
  /// viewer — rather than a panel docked in a rail ([dockedLanesOf]).
  final bool onFloor;

  /// How thick its panbars are — the floor's capsule across, a docked
  /// panel's lane: the seat's ([AppScrollbarLaneScope], F-440). Zero where
  /// the view wears none ([CanvasPanbars.none]).
  final double lane;

  /// The horizontal panbar: its own capsule on the floor's bottom edge, its
  /// own lane on a docked panel's.
  final Widget horizontalStripBar;

  /// Which panbars stand ([_BrushCanvasPanelState._panbars]) — whether
  /// [horizontalStripBar] does at all, and how long the vertical bar runs
  /// on the floor.
  final CanvasPanbars panbars;

  /// How thick the bar across the bottom stands: [lane], or none where
  /// the view wears the vertical bar alone.
  double get _acrossLane => panbars == CanvasPanbars.both ? lane : 0;

  /// What the floor's bar across the bottom takes above where it is
  /// seated ([_floorBarSeat]): itself and the gap over it — none where
  /// it does not stand.
  double get _acrossBand =>
      _acrossLane == 0 ? 0 : _acrossLane + _capsuleMargin;

  /// What the floor's vertical bar takes of the bottom right corner, where
  /// it runs the whole edge ([CanvasPanbars.tall]): itself and the gap
  /// beside it — none where it is a capsule at the edge's middle.
  double get _tallBand =>
      panbars == CanvasPanbars.tall ? lane + _capsuleMargin : 0;

  /// See [BrushCanvasPanel.transport] — null means nothing under the bars.
  final CanvasTransportBand? transport;

  /// See [CanvasFloorInsets.edgePills].
  final CanvasEdgePills edgePills;

  /// See [CanvasFloorInsets.viewPillBelow].
  final bool viewPillBelow;

  /// See [BrushCanvasPanel.documentName].
  final String? documentName;

  /// See [BrushCanvasPanel.documentAbsent].
  final bool documentAbsent;

  /// See [BrushCanvasPanel.warning].
  final Widget? warning;

  double get _transportCover => transportCover(
    transport,
    onFloor: onFloor,
    underIt: edgePills.underTransport(
      cover: cover,
      overlay: overlay,
    ),
  );

  // ⛔`strokeActive` and `contentStrokeActive` are GONE from this layout
  // (H3, 유저 2026-08-21). They existed for ONE consumer — the floor
  // controls' stroke fade — and carrying a live stroke signal down here
  // for a look that no longer exists is how a dead input survives a
  // deletion. The panel still knows both; nothing else here asked.

  /// What panels floating over this one hide from the artwork.
  ///
  /// The canvas fills the whole box — panels lie ON it, they do not take
  /// space from it — and the chrome floats, pulled in by this much so the
  /// pieces you reach for hug the part you can still see. Zero for a panel
  /// nothing is covering.
  final EdgeInsets cover;

  /// ⑩: what lies ON the artwork at the edge the region is on (the collapsed
  /// row). What stands on that edge steps in by it; framing does not.
  final EdgeInsets overlay;

  /// See [CanvasFloorInsets.rails].
  final CanvasSideRails rails;

  static const double _capsuleMargin = CanvasCapsule.margin;

  /// What a scrollbar capsule spans — only the floor has capsules — as a
  /// share of the edge it rides: clamped, because the point of a capsule is
  /// that it says where you are and lets you drag back, not that it maps
  /// the whole pasteboard. A docked panel's bars are lanes ([dockedLanesOf]).
  static const double _capsuleTrackFraction = 0.34;
  static const double _capsuleTrackMin = 80;

  static const double _capsuleTrackMax = 260;

  static double _capsuleTrack(double edge) {
    // Never wider than the edge it rides, and never so short that the thumb
    // has nowhere to travel — a scrollbar that cannot be dragged is not a
    // scrollbar, and dragging is the ONLY way back from a runaway pan.
    final room = math.max(0.0, edge - 2 * _capsuleMargin);
    final wanted = (edge * _capsuleTrackFraction).clamp(
      _capsuleTrackMin,
      _capsuleTrackMax,
    );
    return math.min(wanted, room);
  }

  /// Canvas everywhere, controls floating on the part of it you can see.
  ///
  /// Nothing here takes a band across the artwork. The chrome used to be
  /// three strips that reserved their own thickness; they are capsules that
  /// lie on the drawing now, pinned to the edges of the part of it you can
  /// still see, and pushed in when a panel opens.
  ///
  /// The furniture alone: the panel lays it over the ground and the canvas,
  /// and the view pill over it (`_PanelBuild._panelBox`), kept while what it
  /// is laid from is the same (`_PanelBuild._shell`).
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Stack(
      key: const ValueKey<String>('canvas-editor-panel-furniture'),
      children: [
        if (!onFloor)
          ..._dockedLanes(colorScheme)
        // No lane, no panbars ([CanvasPanbars.none]).
        else if (lane > 0)
          _floorCapsules(context),
        if (transport case final transport?)
          _transportSeat(transport, colorScheme),
        if (documentName case final name?)
          _seated(
            EdgeInsets.fromLTRB(
              (onFloor ? cover.left : 0) + _capsuleMargin,
              0,
              (onFloor ? cover.right + _tallBand : lane) + _capsuleMargin,
              _overTheBars,
            ),
            height: _CanvasDocumentName.heightIn(context),
            child: _CanvasDocumentName(name, absent: documentAbsent),
          ),
        for (final pill in edgePills.standing)
          if (pill.fitted case final fitted?)
            _EdgePillSeat(
              pill,
              key: ValueKey<String>('edge-${pill.name}'),
              child: fitted,
            ),
        if (warning case final warning?)
          Positioned(
            left: 0,
            top: 0,
            right: onFloor ? 0 : lane,
            bottom: 0,
            child: CustomSingleChildLayout(
              delegate: _BottomEdgeSeat(
                height: CanvasCapsule.barPillHeight,
                stands: edgePills.seat(
                  EdgeInsets.fromLTRB(
                    _capsuleMargin,
                    0,
                    _capsuleMargin,
                    _overTheBars,
                  ),
                  CanvasCapsule.barPillHeight,
                ),
                rails: rails,
              ),
              child: warning,
            ),
          ),
        // 🗣️gpu-canonical-store-Q12 (유저 2026-11-10): 「캔버스 자리에 준비 중
        // 표시를 둔다」 — at the middle of THIS box, what the docks leave of
        // the panel to be seen: at the panel's own middle the mark stood
        // half behind the timeline docked under it (🔬shot, 2026-11-11).
        // Nothing where the panel is no place that marks its frames' waits
        // ([FrameWaitPlace]).
        Positioned(
          left: 0,
          top: cover.top + overlay.top,
          right: onFloor ? 0 : lane,
          bottom:
              cover.bottom + (onFloor ? 0 : _acrossLane + _transportCover),
          child: const FrameWaitMark(),
        ),
      ],
    );
  }

  /// The floor's panbars, in capsules. THE PANBARS ARE FURNITURE — but
  /// furniture in a room, not in the wall.
  ///
  /// 🆕유저, R3 #5·#6, and it is the third pass over this: the bars now
  /// CENTRE ON WHAT YOU CAN SEE. Both are placed inside the visible
  /// rectangle rather than the panel's — the vertical one at the middle
  /// of the visible HEIGHT (so docking the region at the bottom walks
  /// it up, which is what "하단패널이 열린거에 따라 중앙계산" asked back),
  /// the horizontal one at the middle of the visible WIDTH, on the
  /// BOTTOM edge (패널열리면 위치바뀌는거 허용).
  ///
  /// ★And the vertical bar only steps IN from the edge when the rail is
  /// actually beside it. A rail panel is as tall as it was left at, so
  /// a short one covers a band, not an edge: stepping in for the whole
  /// edge left the bar hanging in the middle of nothing.
  ///
  /// 🚨I-57 (10-13): each bar is SEATED where it is laid out
  /// ([_FloorVerticalBarSeat], [_FloorHorizontalBarSeat]). They were
  /// measured in a LayoutBuilder, and a builder runs again whenever the
  /// panel is built: its layout repainted the shell — the pill and
  /// everything on it — on every notify and every cut crossed, for bars
  /// that had not moved.
  ///
  /// 🗣️I-218: a view that wears the vertical bar alone ([CanvasPanbars.tall])
  /// runs it the whole height the artwork is framed in — from under the
  /// pill's band, which framing keeps the artwork out from under
  /// ([pillBandIn]), to over what covers the bottom edge.
  Widget _floorCapsules(BuildContext context) => Positioned.fill(
    child: Stack(
      children: [
        Positioned.fill(
          child: CustomSingleChildLayout(
            delegate: _FloorVerticalBarSeat(
              cover: cover,
              bottomCover: _transportCover,
              rails: rails,
              lane: lane,
              wholeFrom: panbars == CanvasPanbars.tall
                  ? edgePills.overViewPill(
                          cover: cover,
                          overlay: overlay,
                          below: viewPillBelow,
                        ) +
                        pillBandIn(context)
                  : null,
              edgePills: edgePills,
            ),
            child: CanvasCapsule(
              keyValue: 'canvas-panbar-vertical',
              width: lane,
              child: rightStripBar,
            ),
          ),
        ),
        // ⑩: …and above whatever lies ON the artwork at that edge. The
        // collapsed row frames nothing, so it is not in `cover` — but it is
        // exactly where this bar was, which is what the user saw. The
        // transport lies under the bar ([_transportSeat]), so the bar
        // stands on it.
        if (panbars == CanvasPanbars.both)
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _barAcross(_floorBarSeat),
              child: CanvasCapsule(
                keyValue: 'canvas-panbar-horizontal',
                height: lane,
                child: horizontalStripBar,
              ),
            ),
          ),
      ],
    ),
  );

  /// Where the horizontal bar's capsule stands: over what covers the
  /// floor's bottom edge, over the transport when there is one, and clear
  /// of what stands on the edges ([edgePills]).
  EdgeInsets get _floorBarSeat {
    final bottom =
        cover.bottom +
        (transport == null
            ? overlay.bottom + _capsuleMargin
            : _transportCover);
    EdgeInsets past(EdgeInsets clear) => EdgeInsets.fromLTRB(
      clear.left,
      0,
      clear.right,
      math.max(bottom, clear.bottom),
    );
    final floor = edgePills.standing.firstOrNull?.floor;
    return past(
      floor == null || _acrossLane == 0
          ? EdgeInsets.zero
          : edgePills.clearOf((clear) => _barAcross(past(clear)).rectIn(floor)),
    );
  }

  /// The horizontal bar's capsule, standing [stands] in from the floor's
  /// edges.
  _BottomEdgeSeat _barAcross(EdgeInsets stands) => _BottomEdgeSeat(
    height: lane,
    stands: stands,
    rails: rails,
    lengthOn: _capsuleTrack,
  );

  /// [child], [height] tall, up from the floor's bottom edge at [own] — and
  /// clear of what stands on the edges ([edgePills]).
  Positioned _seated(
    EdgeInsets own, {
    required double height,
    required Widget child,
  }) {
    final seat = edgePills.seat(own, height);
    return Positioned(
      left: seat.left,
      right: seat.right,
      bottom: seat.bottom,
      child: child,
    );
  }

  /// How far up the box a thing lying on the canvas stands clear of what
  /// runs across its bottom — the bar, and the transport where there is one:
  /// the document's name, and the warning.
  double get _overTheBars => onFloor
      ? _floorBarSeat.bottom + _acrossBand
      : _transportCover + _acrossLane + _capsuleMargin;

  /// THE TRANSPORT, where it stands — on the floor, in a capsule under the
  /// horizontal bar; docked, a band under the lanes.
  /// Wherever a document runs, panbars or none: the other half of the one
  /// answer [transportCover] gives framing, which keeps the artwork out
  /// from under it on the same two arms.
  ///
  /// ↩️The floor's capsule stood among the panbars' capsules and went with
  /// them where a view wears none (27ef6dcbf, F-71-Q7 「no scrollbars」):
  /// a sound laid on the floor had no transport to press play on, and its
  /// window framed short of the band that was not there
  /// (a-sound-viewer-on-the-floor-has-no-transport, 2026-12-13).
  Positioned _transportSeat(
    CanvasTransportBand transport,
    ColorScheme colorScheme,
  ) => onFloor
      ? _floorTransportCapsule(transport)
      : Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: _transportCover,
          child: _dockedStrip(
            colorScheme,
            'canvas-transport',
            // On a sheet over the strip's ground, as the capsule lays one
            // on the floor. ↩️Its buttons laid their hover on the dock's
            // sheet, under that ground: seen nowhere (2027-01-02).
            LiveSheet(child: transport.child),
          ),
        );

  /// The floor's transport, in a capsule under the horizontal bar — as wide
  /// as what the side panels leave.
  ///
  /// ⚠️It yields ALONG its edge too, where the pill and the bar hold the
  /// window's centre: those are small and stay clear of a rail, and a band
  /// this wide would have its ends — where the playhead reads and the sound
  /// is — under one.
  Positioned _floorTransportCapsule(CanvasTransportBand transport) => _seated(
    EdgeInsets.fromLTRB(
      cover.left + _capsuleMargin,
      0,
      cover.right + _capsuleMargin,
      cover.bottom + overlay.bottom + _capsuleMargin,
    ),
    height: transport.height,
    child: CanvasCapsule(
      keyValue: 'canvas-transport',
      height: transport.height,
      clipped: true,
      child: transport.child,
    ),
  );

  /// A docked panel's strip — a lane, its corner, the transport's band —
  /// holding [bar]: a layer of its own size, for the dock's image to hold
  /// the strip's pixels and no more (`StillRaster`: a picture says of itself
  /// the box of the layer it is painted in, and nothing smaller).
  Widget _dockedStrip(
    ColorScheme colorScheme,
    String keyValue, [
    Widget? bar,
  ]) => RepaintBoundary(
    child: ColoredBox(
      key: ValueKey<String>(keyValue),
      color: colorScheme.surface,
      child: bar,
    ),
  );

  /// A docked panel's panbars ([dockedLanesOf]): each bar in a lane of its
  /// own, flush with its edge, and the corner between them left to neither.
  /// The vertical bar alone ([CanvasPanbars.tall], I-218) runs the right
  /// edge down to the transport ([_transportSeat]), nothing across it.
  List<Widget> _dockedLanes(ColorScheme colorScheme) {
    Widget strip(String keyValue, [Widget? bar]) =>
        _dockedStrip(colorScheme, keyValue, bar);
    return [
      // No lane, no panbars ([CanvasPanbars.none]).
      if (lane > 0) ...[
        Positioned(
          top: 0,
          right: 0,
          bottom: _acrossLane + _transportCover,
          width: lane,
          child: strip('canvas-panbar-vertical', rightStripBar),
        ),
        if (_acrossLane > 0) ...[
          Positioned(
            left: 0,
            right: lane,
            bottom: _transportCover,
            height: lane,
            child: strip('canvas-panbar-horizontal', horizontalStripBar),
          ),
          Positioned(
            right: 0,
            bottom: _transportCover,
            width: lane,
            height: lane,
            child: strip('canvas-panbar-corner'),
          ),
        ],
      ],
    ];
  }

}

/// The file's name on a see-through plate ([BrushCanvasPanel.documentName]),
/// at the lower left of the room it is given and never wider than it.
///
/// A plate, not a control: it takes no press, so a press on it is the
/// canvas's.
class _CanvasDocumentName extends StatelessWidget {
  const _CanvasDocumentName(this.name, {required this.absent});

  final String name;

  /// See [BrushCanvasPanel.documentAbsent].
  final bool absent;

  static const EdgeInsets _padding = EdgeInsets.symmetric(
    horizontal: 7,
    vertical: 2,
  );

  /// How tall the plate stands: its line, set as it is set, and its padding.
  static double heightIn(BuildContext context) =>
      TextMeasure(
        context,
        Theme.of(context).textTheme.labelSmall,
      ).size(TextMeasure.everyScript).height +
      _padding.vertical;

  @override
  Widget build(BuildContext context) => PressesGoThrough(
    child: Align(
      alignment: Alignment.bottomLeft,
      child: DecoratedBox(
        key: const ValueKey<String>('canvas-document-name'),
        decoration: ShapeDecoration(
          color: AppColors.backdrop.withValues(alpha: 0.62),
          shape: AppShapes.container(AppShapes.wellRadius),
        ),
        child: Padding(
          padding: _padding,
          child: EllipsisText(
            name,
            maxLines: 1,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(
              color: absent
                  ? AppColors.text.withValues(alpha: AppColors.offAlpha)
                  : AppColors.text,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A pill on an edge where the floor seated it ([CanvasEdgePill.rect]).
class _EdgePillSeat extends StatelessWidget {
  const _EdgePillSeat(this.pill, {super.key, required this.child});

  final CanvasEdgePill pill;

  /// See [CanvasEdgePill.fitted].
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned.fromRect(
    rect: pill.rect,
    // ★Its own layer: the brush's bars repaint through every frame of a
    // drag, and without a boundary each one re-records the furniture around
    // it — the pill, the panbars — that has not changed (I-57's lesson about
    // this shell).
    child: RepaintBoundary(
      key: ValueKey<String>('canvas-edge-${pill.name}'),
      child: child,
    ),
  );
}

/// Where the view pill stands: at the TOP CENTRE (유저, R3 #6) — the middle
/// of the window across the edge it rides, whatever opens at the sides (유저,
/// R4) — and in past what would bury it: the region docked on top, a side
/// panel that reaches it ([CanvasSideRails]), and what stands on the edges
/// where it would lie on it ([CanvasEdgePills.clearOf]), under a bar on the
/// top edge, aside from one that reaches up beside it. On a docked panel it
/// floats over what the lanes leave.
///
/// Whether it stands under a bar is for framing (`_framingInsets`), and known
/// only by how wide it is: the panel's box asks as it lays the pill out
/// ([_PanelBoxLayout]).
///
/// ⛔It used to take the top corner away from the tool strip (R2 #14), which
/// needed a rule about which hand the strip was under and an InheritedWidget
/// to publish the answer. Centred, there is no side to choose, and the pill
/// is the same distance from either hand.
///
/// It sits ON the top edge now rather than one lane below it: the horizontal
/// panbar used to own that edge and has moved to the bottom, so the row it
/// was making way for is gone. Still NOT the timeline's edge, for the old
/// reason — that edge moves on every resize and every threshold switch, and
/// 좌우반전 gets pressed dozens of times an hour.
@immutable
class _ViewPillSeat {
  const _ViewPillSeat({
    required this.room,
    required this.coverTop,
    required this.height,
    required this.edgePills,
    required this.rails,
  });

  /// What is taken of the panel's box round the window the pill stands in:
  /// the strips' pills ([CanvasFloorInsets.strips]), a docked panel's lane.
  final EdgeInsets room;

  /// How far down that window what covers its top edge reaches.
  final double coverTop;

  /// The pill's height.
  final double height;

  final CanvasEdgePills edgePills;
  final CanvasSideRails rails;

  static const double _margin = _CanvasEditorPanelShell._capsuleMargin;

  /// What stands on the edges and the side columns take of the sides of the
  /// row the pill stands in, and that row's own margins.
  EdgeInsets _sides(double width) => _sidesAt(
    edgePills.clearOf((clear) {
      final sides = _sidesAt(clear);
      return Rect.fromLTRB(
        sides.left,
        _topAt(clear),
        width - sides.right,
        _topAt(clear) + height,
      );
    }),
  );

  EdgeInsets _sidesAt(EdgeInsets clear) => rails.sides(
    top: _topAt(clear),
    bottom: _topAt(clear) + height,
    clear: clear,
  );

  /// How far down the window the pill stands.
  double _topAt(EdgeInsets clear) =>
      math.max(coverTop + _margin, clear.top);

  /// What the pill may take of a panel's box as large as [box].
  ///
  /// BOUNDED on purpose: an unbounded pill would offer itself everything,
  /// keep every control and overflow. The shedding is the whole reason it is
  /// measured. The bound is the two edges it is pinned between — the pill is
  /// handed what they leave, and nothing more.
  ///
  /// 🚨I-57 (10-13): it was a LayoutBuilder measuring the window to bound the
  /// pill a second time with the same number. A builder runs again whenever
  /// the panel is built, and its layout repainted the whole shell — the pill,
  /// its swatches and readouts, the panbars — on every notify and every cut
  /// crossed, for a pill that had not changed. (The bound was the builder's
  /// job when the pill sat in a Row, which hands its children no width.)
  ///
  /// There is no floor under which the pill disappears. There used to be —
  /// below 190px it stood down, on the reading that a capsule around an empty
  /// row says nothing. With the docked bar gone the row is never empty: Fit
  /// is in it at every width, and the panel narrow enough to have lost the
  /// pill is the one that needed it most.
  BoxConstraints boundsIn(Size box) {
    final width = box.width - room.horizontal;
    return BoxConstraints(
      maxWidth: math.max(0, width - _sides(width).horizontal),
    );
  }

  /// Where in that box a pill of [size] stands, and whether that is under
  /// what the top edge holds.
  ({Offset at, bool below}) seated(Size size, {required Size box}) {
    Offset at(EdgeInsets clear) => Offset(
      middleBetween(
        _sidesAt(clear),
        run: box.width - room.horizontal,
        length: size.width,
      ),
      _topAt(clear),
    );

    final clear = edgePills.clearOf((clear) => at(clear) & size);
    return (at: at(clear) + room.topLeft, below: clear.top > 0);
  }

  @override
  bool operator ==(Object other) =>
      other is _ViewPillSeat &&
      other.room == room &&
      other.coverTop == coverTop &&
      other.height == height &&
      other.edgePills == edgePills &&
      other.rails == rails;

  @override
  int get hashCode => Object.hash(room, coverTop, height, edgePills, rails);
}

/// Seats the floor's vertical panbar in the middle of the visible HEIGHT,
/// on the right edge — past the right rail when the rail is beside it, and
/// past what stands on the edges where it would lie on it — as long as that
/// height allows ([_CanvasEditorPanelShell._capsuleTrack]).
///
/// The capsule's corner follows the lane it stands in, its stated axis.
class _FloorVerticalBarSeat extends SingleChildLayoutDelegate {
  const _FloorVerticalBarSeat({
    required this.cover,
    required this.bottomCover,
    required this.rails,
    required this.lane,
    this.wholeFrom,
    required this.edgePills,
  });

  /// Where a bar that runs the whole edge starts down it
  /// ([CanvasPanbars.tall]), running to [_margin] over the edge's visible
  /// bottom — or null for the capsule's share of the edge, at its middle
  /// ([_CanvasEditorPanelShell._capsuleTrack]).
  final double? wholeFrom;

  /// See [_CanvasEditorPanelShell.cover].
  final EdgeInsets cover;

  /// See [_CanvasEditorPanelShell.lane].
  final double lane;

  /// What the transport hides of the bottom edge, past [cover]
  /// ([_CanvasEditorPanelShell.transportCover]).
  final double bottomCover;

  /// See [CanvasFloorInsets.rails].
  final CanvasSideRails rails;

  /// See [_CanvasEditorPanelShell.edgePills].
  final CanvasEdgePills edgePills;

  static const double _margin = _CanvasEditorPanelShell._capsuleMargin;

  /// Where it stands in a window of [size]: its own seat, clear of what
  /// stands on the edges.
  Rect _rectIn(Size size) =>
      _seat(size, edgePills.clearOf((clear) => _seat(size, clear)));

  Rect _seat(Size size, EdgeInsets clear) {
    final visible = math.max(
      cover.top,
      size.height - cover.bottom - bottomCover,
    );
    final foot = math.min(visible - _margin, size.height - clear.bottom);
    final double top;
    final double track;
    if (wholeFrom case final from?) {
      top = math.max(from, clear.top);
      track = math.max(0, foot - top);
    } else {
      track = _CanvasEditorPanelShell._capsuleTrack(visible - cover.top);
      final centred = (cover.top + visible) / 2 - track / 2;
      top = math.max(clear.top, math.min(centred, foot - track));
    }
    final sides = rails.sides(top: top, bottom: top + track, clear: clear);
    return Rect.fromLTWH(size.width - sides.right - lane, top, lane, track);
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(_rectIn(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      _rectIn(size).topLeft;

  @override
  bool shouldRelayout(_FloorVerticalBarSeat oldDelegate) =>
      oldDelegate.cover != cover ||
      oldDelegate.bottomCover != bottomCover ||
      oldDelegate.rails != rails ||
      oldDelegate.lane != lane ||
      oldDelegate.wholeFrom != wholeFrom ||
      oldDelegate.edgePills != edgePills;
}

/// Seats what holds the middle of the bottom edge: the floor's horizontal
/// panbar, as long as the panel's width allows
/// ([_CanvasEditorPanelShell._capsuleTrack]), and the canvas's warning.
///
/// 🆕유저 (R4): 가로스크롤바나 알약은 그냥 양옆에서 펼치든말든 중앙에. The
/// two axes are NOT the same question, and the answer differs by axis
/// rather than by widget:
///
///  * ALONG the edge it rides, the bar holds the window's centre. A side
///    panel opening is not a reason for the thing you read to walk
///    sideways — that is the 「읽는 것은 안 움직인다」 rule, and the
///    earlier pass over-applied "centre on what you can see" to it. Only
///    one that would cover it moves it, as far as that ([CanvasSideRails]).
///  * ACROSS that edge it still yields, because there it is not a matter
///    of taste: a bar on the bottom edge with the region docked below
///    would be UNDER it.
///
/// The capsule's corner follows the lane it stands in, its stated axis.
class _BottomEdgeSeat extends SingleChildLayoutDelegate {
  const _BottomEdgeSeat({
    required this.height,
    required this.stands,
    required this.rails,
    this.lengthOn,
  });

  final double height;

  /// How far in from the edges it stands, for what covers them and what
  /// stands on them.
  final EdgeInsets stands;

  /// See [CanvasFloorInsets.rails].
  final CanvasSideRails rails;

  /// How long it would be on an edge so long — null for as long as what it
  /// holds is.
  final double Function(double edge)? lengthOn;

  EdgeInsets _sidesIn(Size size) {
    final foot = size.height - stands.bottom;
    return rails.sides(top: foot - height, bottom: foot, clear: stands);
  }

  double _between(Size size) =>
      math.max(0, size.width - _sidesIn(size).horizontal);

  /// Where one of its own length stands on a floor of [size].
  Rect rectIn(Size size) {
    final own = Size(math.min(lengthOn!(size.width), _between(size)), height);
    return getPositionForChild(size, own) & own;
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      lengthOn == null
      ? BoxConstraints(maxWidth: _between(constraints.biggest))
      : BoxConstraints.tight(rectIn(constraints.biggest).size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    middleBetween(
      _sidesIn(size),
      run: size.width,
      length: childSize.width,
    ),
    size.height - stands.bottom - childSize.height,
  );

  @override
  bool shouldRelayout(_BottomEdgeSeat oldDelegate) =>
      oldDelegate.height != height ||
      oldDelegate.stands != stands ||
      oldDelegate.rails != rails ||
      oldDelegate.lengthOn != lengthOn;
}


/// The pill: a canvas panel's whole vocabulary of controls, in a capsule
/// on the artwork.
///
/// ⚠️「뷰 컨트롤은 바닥에만」 is PARTLY REPEALED (유저, R2 #13). That law gave
/// the floor every view control and left the paper panels with two
/// scrollbars, on the reading that a timesheet is a page you read beside
/// the drawing rather than the drawing. In the hand it turned out a page
/// you read is a page you zoom, so Fit, 1:1 and the zoom steps come back
/// everywhere. What stays floor-only is ROTATE and FLIP: a sheet with a
/// form printed on it has no reason to be turned over.
///
/// It FOLDS from the outside in as the panel narrows — colours first (a
/// choice you make once a project), then rotate/flip, 1:1, the host's own
/// verbs, and last the zoom steps — and it never stands down entirely,
/// because with the docked bar gone it is the only home Fit has.
///
/// 🚨THE GEAR IS NOT A POLICY, IT IS WHERE THE FOLDED THINGS GO (유저 확정
/// 2026-08-13). Which controls a panel keeps out of its pill was a decision
/// for one day; the rule that replaced it has one axis:
///
///  * ON THE FLOOR ([onFloor]) the pill starts with EVERYTHING laid out
///    flat and folds only what will not fit, so a wide floor shows no gear
///    at all — there is nothing behind it.
///  * ANYWHERE ELSE the same groups start folded and never unfold, which
///    is bit-for-bit the bar a rail panel has today. A sub viewer stretched
///    as wide as the floor still keeps its gear (유저 확정: 「바닥 둘만」).
///
/// Both ends of that meet in the middle: fold a floor pill narrow enough
/// and it becomes the rail's bar, gear and all. Nothing is ever cut off and
/// nothing has to be guessed at — what left the pill is one tap away, in
/// the one place things that left the pill go.
class _CanvasViewportBottomBar extends StatelessWidget {
  static const double height = CanvasCapsule.barPillHeight;

  /// ⛔`_wideLayoutMinWidth` and `_pillColorMinWidth` are GONE. They were
  /// the widths at which the pill let itself show the rotate/flip pair and
  /// the three surface swatches — a threshold per group, each swept by
  /// hand. The fold ladder below asks the same question by ADDING UP what
  /// the pill is being asked to hold, so a group added later gets an
  /// answer instead of a new constant.
  ///
  /// What one of the bar's OWN controls costs. Unlike [_leadingControlBudget]
  /// these are not budgets but measurements: the bar builds these widgets,
  /// so their widths are the widgets' own.
  static const double _ownIconWidth = 26; // AppIconButtonSize.bar.minWidth

  /// The two [DragValueLabel]s' widths — what the WIDEST number each can
  /// write needs, since F-122 has them write every digit the view has.
  ///
  /// 🧪Measured in the app's own face (BIZ UDPGothic, 2026-09-17): `1600.00%`
  /// at 12px is 68.9px and `-179.99°` at 11px is 52.9px, and the theme's
  /// body letter spacing (0.25 a glyph) adds 2px to each. ⚠️The 44 that
  /// stood here was already short of a plain `1600%` (46.9px). The test font
  /// cannot tell — every glyph in it is a square — so the pin loads the real
  /// one: `test/ui/brush/the_pill_readouts_fit_their_boxes_test.dart`.
  static const double _zoomReadoutWidth = 74;
  static const double _rotationReadoutWidth = 58;

  /// The readouts' type — the pill's only words (`1:1` is a glyph in an
  /// icon slot, see [_BottomBarBuild._resetButton]).
  static const double _zoomReadoutFontSize = 12;
  static const double _rotationReadoutFontSize = 11;

  /// 🚨text-scale-fixed-height-bars (유저 2026-09-18, 「막대가 글자 크기를
  /// 따라 자란다」). The widths above are what the widest numbers need at 1×;
  /// where the pill is shown they are what those numbers MEASURE, never
  /// less. 🔬At 1.5× in the app's face `100.00%` wrapped inside its 74.
  static double _widestIn(
    BuildContext context,
    double fontSize,
    String Function(String digit) number,
    double drawnAt,
  ) => math.max(
    drawnAt,
    TextMeasure(
      context,
      DefaultTextStyle.of(context).style.copyWith(fontSize: fontSize),
    ).widest(everyDigitIn(number)).ceilToDouble(),
  );

  static double zoomReadoutWidthIn(BuildContext context) => _widestIn(
    context,
    _zoomReadoutFontSize,
    (d) => '1$d$d$d.$d$d%',
    _zoomReadoutWidth,
  );

  static double rotationReadoutWidthIn(BuildContext context) => _widestIn(
    context,
    _rotationReadoutFontSize,
    (d) => '-1$d$d.$d$d°',
    _rotationReadoutWidth,
  );

  /// The pill where it is shown: [height] plus a readout line's growth.
  static double heightIn(BuildContext context) =>
      height +
      TextMeasure(
        context,
        DefaultTextStyle.of(
          context,
        ).style.copyWith(fontSize: _zoomReadoutFontSize),
      ).lineGrowthOf(TextMeasure.everyScript);
  static const double _swatchWidth = 18; // ColorSwatchButton.diameter
  static const double _swatchGap = 4;
  static const double _dividerWidth = 13; // 1px rule, 6px margin each side
  static const double _gearWidth = 28; // 16px glyph + 6px padding each side
  static const double _pillEnds = 2 * CanvasCapsule.barPillEnd;

  /// Slack on every fold decision, so a control that measures a pixel wider
  /// than its token folds one step early rather than escaping the capsule.
  /// The direction of the error is the whole point — see
  /// [_leadingControlBudget].
  static const double _foldSlack = 8;

  /// What one host control in [leading] adds to that threshold: the widest
  /// control in the shared vocabulary (a [DragValueLabel] readout) plus
  /// breathing room. The bar cannot measure widgets it did not build, so
  /// it budgets generously on purpose — over-budgeting only makes the bar
  /// scroll a little sooner, while under-budgeting OVERFLOWS.
  static const double _leadingControlBudget = 44;

  /// What the pill costs with NOTHING of the host's in it — the floor
  /// under which the host's controls have to go, so the two things that
  /// may never drop always have room. Measured: 26 for Fit, 28 for the
  /// gear and its hit padding, 13 for the divider between them, 8 for the
  /// pill's ends, and slack.
  ///
  /// ⚠️It went from 60 to 88 when the gear arrived. It has to: the gear
  /// never sheds, so anything that does not count it is promising space
  /// the pill has already spent — which is exactly how Fit ended up
  /// outside the capsule's clip in a 206..250px band once before.
  ///
  /// 🚨MEASURED, not reasoned, and the number is deliberately TIGHT. This
  /// constant decides whether the HOST's controls have to go, and that
  /// decision wants the opposite error from [_leadingControlBudget]: every
  /// pixel of slack here is a band of widths where a panel silently loses
  /// its page navigation. A reasoned 95 cost 7px of exactly that.
  ///
  /// The sweep that produced 88 is a test ("nothing the pill shows escapes
  /// the capsule, at any width"), walking 120..620px with 0/3/6 host
  /// controls. At 85 the pill overflows by 2px at 176px wide; at the
  /// pre-gear 60 the GEAR leaves the capsule in a 152..172px band with
  /// three host controls and a 228..248px band with six.
  static const double _essentialBudget = 88;

  /// The LEAST a host control can cost — the shared icon button's own
  /// minimum. [_leadingControlBudget] is its opposite and both are right,
  /// because the two decisions want opposite errors: deciding what the
  /// pill can AFFORD, budget high and shed a little early; deciding
  /// whether the host's own controls have to GO, budget low, because
  /// dropping the page navigation from a rail that could have held it is
  /// the worse mistake. Using the generous number for both took the
  /// timesheet's whole cluster away at its default width.
  static const double _leadingControlFloor = 26;

  /// Below this the pill drops the zoom readout and the two zoom steps,
  /// and below it MINUS the host's own controls it drops those too. It
  /// never drops Fit, and it never stands down: the docked bar that used
  /// to be the alternative is gone.
  static const double pillMinWidth = 190;

  const _CanvasViewportBottomBar({
    this.onFloor = false,
    this.oneToOneOnPill = false,
    this.drivenByViewKeys = false,
    this.leading = const <Widget>[],
    this.hostSettings = const <PanelFlyoutEntry>[],
    required this.canvasSize,
    required this.paperColor,
    required this.paperNone,
    required this.onPaperColorChanged,
    required this.onPaperNone,
    required this.pasteboardColor,
    required this.pasteboardNone,
    required this.onPasteboardColorChanged,
    required this.onPasteboardNone,
    required this.pasteboardSize,
    required this.pasteboardInUse,
    required this.onPasteboardSizeChanged,
    required this.onPasteboardInUseChanged,
    required this.backdropColor,
    required this.backdropNone,
    required this.currentColorOf,
    required this.onBackdropColorChanged,
    required this.onBackdropNone,
    required this.onStagePlanesSettled,
    required this.onViewportChanged,
    required this.onViewportChangeEnd,
    required this.shownViewport,
    required this.live,
    required this.viewEnabled,
    required this.onZoomSet,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFit,
    required this.onReset,
    required this.onRotateCcw,
    required this.onRotateCw,
    required this.onRotateReset,
    required this.onRotateByDrag,
    required this.onFlipHorizontal,
    required this.onFlipVertical,
  });

  /// Whether this pill is the FLOOR's — see the class doc. It is the one
  /// bit that decides whether a group starts on the pill or in the gear.
  final bool onFloor;

  /// [BrushCanvasPanel.oneToOneOnPill]: the 1:1 starts on the pill, as the
  /// floor's does, wherever the panel stands.
  final bool oneToOneOnPill;

  /// Whether the view KEYS drive this canvas — its panel lies on the floor
  /// and holds the [CanvasViewCommands] the key funnel calls (I-40 ·
  /// F-623). Only then do its view buttons name their keys: on any other
  /// canvas the same key moves what lies on the floor, not this one
  /// ([_viewKeys]).
  final bool drivenByViewKeys;

  /// R26 #41: host controls at the head of the pill.
  final List<Widget> leading;

  /// What the host puts in the gear rather than in the pill — see
  /// [BrushCanvasPanel.bottomBarSettings]. These cost the pill NOTHING:
  /// the gear is one button whether the list behind it holds three rows or
  /// ten, which is the whole reason a verb moves here.
  final List<PanelFlyoutEntry> hostSettings;

  // ⛔The pill does NOT take the viewport's SIZE. It never read it, and
  // taking it tied the pill's memo to a number that changes on every frame
  // of a window resize (유저, R3 #14).
  final CanvasSize canvasSize;

  /// R28 #9: the surface colors, right of the horizontal scrollbar where
  /// the user placed them. Null handlers hide the pair (hosts that own
  /// neither, e.g. the timesheet ink layer).
  final int paperColor;
  final ValueChanged<int>? onPaperColorChanged;
  final int pasteboardColor;
  final ValueChanged<int>? onPasteboardColorChanged;

  /// The third plane of the same stage (유저, R3 #4).
  final int backdropColor;
  final ValueChanged<int>? onBackdropColorChanged;

  /// Each plane's absence and its 「없음」 (F-114): the swatch slashes and
  /// the window dims its opacity bar while a plane is none.
  final bool paperNone;
  final VoidCallback? onPaperNone;
  final bool pasteboardNone;
  final VoidCallback? onPasteboardNone;

  /// The pasteboard's size and whether it is there (I-109), set in its
  /// colour window; the setters are null where this bar sets neither.
  final PasteboardSize pasteboardSize;
  final bool pasteboardInUse;
  final ValueChanged<PasteboardSize>? onPasteboardSizeChanged;
  final ValueChanged<bool>? onPasteboardInUseChanged;
  final bool backdropNone;
  final VoidCallback? onBackdropNone;

  /// A colour window of the three planes closed: the colours its wheel
  /// passed came through the changed callbacks, shown, and the one it
  /// rests on is written now, once (F-620-Q1).
  final VoidCallback? onStagePlanesSettled;

  /// The tool's own colour, handed to every picker this bar opens for
  /// its 현재 색 반영 button (see [ColorSwatchButton.currentColorOf]).
  final int Function() currentColorOf;

  /// The view the canvas's picture stands at — every view value the bar
  /// shows is read through it (the zoom readout and 1:1, the turn and the
  /// flips, the settings list), with the canvas.
  ///
  /// 🗣️H108 (유저 2026-11-30: 「캔버스 확대축소해도 캔버스 안바뀌는데 캔버스
  /// 스크롤 알약만 움직엿다 … 통일하는건 기본」). ⛔A SIGNAL, NOT A FIELD: the
  /// pill is memoized on what it captures, and a view captured there throws
  /// it away on every frame of a zoom — or of a picture catching one up.
  /// ↩️The zoom was a field beside it, the one the memo token carried.
  ///
  /// ⚠️Nullable, because the owner may not have framed the view yet — and
  /// "not framed" resolves to the IDENTITY, which depends on the effective
  /// ratio and therefore cannot be stored anywhere.
  final ValueListenable<CanvasViewport?> shownViewport;

  /// The view as it is, asked as the hand moves it — what a drag of a
  /// readout and a typed angle are written on, as every other act on the
  /// view is: [shownViewport] is the view the canvas's picture stands at,
  /// which trails it through a zoom, a turn or a flip
  /// till the GPU has finished the frame drawn for it (H108,
  /// `_CanvasViewportPanbar`).
  final CanvasViewport Function() live;

  final ValueChanged<CanvasViewport> onViewportChanged;
  final VoidCallback onViewportChangeEnd;

  /// Whether there is a view to operate — [BrushCanvasPanel.hasContentToView].
  /// False keeps fit, 1:1, the zoom steps and the readout in place, disabled.
  final bool viewEnabled;

  final ValueChanged<double> onZoomSet;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFit;
  final VoidCallback onReset;

  /// Null hides the rotate/flip controls (rotation-disabled hosts).
  final VoidCallback? onRotateCcw;
  final VoidCallback? onRotateCw;
  final VoidCallback? onRotateReset;
  final ValueChanged<double>? onRotateByDrag;
  final VoidCallback? onFlipHorizontal;
  final VoidCallback? onFlipVertical;

  @override
  // One build of the bar, as its own object (Round 6) — constructed PER
  // BUILD: its fields hold one build's state, and the widget is const.
  Widget build(BuildContext context) => _BottomBarBuild(this).build(context);

  /// R26 #42: this bar's button style is now the app-wide default, so it
  /// lives in [AppIconButton] — this is just the local spelling.
  Widget _barIconButton({
    required String keyValue,
    required String tooltip,
    required Widget icon,
    required VoidCallback? onPressed,
    bool isSelected = false,
    bool resets = false,
    List<String> shortcuts = const [],
  }) {
    return AppIconButton(
      keyValue: keyValue,
      tooltip: tooltip,
      icon: icon,
      onPressed: onPressed,
      isSelected: isSelected,
      resets: resets,
      shortcuts: _viewKeys(shortcuts),
    );
  }

  /// [actions], where this canvas is the one their keys drive
  /// ([drivenByViewKeys]) — nothing anywhere else.
  List<String> _viewKeys(List<String> actions) =>
      drivenByViewKeys ? actions : const [];
}

class CanvasEditorSelectionLabels {
  const CanvasEditorSelectionLabels({
    this.projectLabel = '-',
    this.cutLabel = '-',
    this.layerLabel = '-',
    this.frameLabel = '-',
  });

  final String projectLabel;
  final String cutLabel;
  final String layerLabel;
  final String frameLabel;

  String get title =>
      'Project: $projectLabel · Cut: $cutLabel · Layer: $layerLabel · Frame: $frameLabel';
}

class CanvasViewportHorizontalScrollbar extends StatelessWidget {
  const CanvasViewportHorizontalScrollbar({
    super.key,
    required this.viewport,
    required this.live,
    required this.editorViewportSize,
    required this.canvasSize,
    this.limit,
    required this.onViewportChanged,
    this.onViewportChangeEnd,
    this.enabled = true,
  });

  /// The view the bar shows ([_CanvasViewportPanbar.viewport]).
  final CanvasViewport viewport;

  /// The view a drag of the bar moves ([_CanvasViewportPanbar.live]).
  final CanvasViewport Function() live;
  final Size editorViewportSize;
  final CanvasSize canvasSize;
  final ({Rect rect, Rect window})? limit;
  final ValueChanged<CanvasViewport> onViewportChanged;
  final VoidCallback? onViewportChangeEnd;
  final bool enabled;
  @override
  Widget build(BuildContext context) => _CanvasViewportPanbar(
    axis: Axis.horizontal,
    viewport: viewport,
    live: live,
    editorViewportSize: editorViewportSize,
    canvasSize: canvasSize,
    limit: limit,
    onViewportChanged: onViewportChanged,
    onViewportChangeEnd: onViewportChangeEnd,
    enabled: enabled,
  );
}

class CanvasViewportVerticalScrollbar extends StatelessWidget {
  const CanvasViewportVerticalScrollbar({
    super.key,
    required this.viewport,
    required this.live,
    required this.editorViewportSize,
    required this.canvasSize,
    this.limit,
    required this.onViewportChanged,
    this.onViewportChangeEnd,
    this.enabled = true,
  });

  /// The view the bar shows ([_CanvasViewportPanbar.viewport]).
  final CanvasViewport viewport;

  /// The view a drag of the bar moves ([_CanvasViewportPanbar.live]).
  final CanvasViewport Function() live;
  final Size editorViewportSize;
  final CanvasSize canvasSize;
  final ({Rect rect, Rect window})? limit;
  final ValueChanged<CanvasViewport> onViewportChanged;
  final VoidCallback? onViewportChangeEnd;
  final bool enabled;
  @override
  Widget build(BuildContext context) => _CanvasViewportPanbar(
    axis: Axis.vertical,
    viewport: viewport,
    live: live,
    editorViewportSize: editorViewportSize,
    canvasSize: canvasSize,
    limit: limit,
    onViewportChanged: onViewportChanged,
    onViewportChangeEnd: onViewportChangeEnd,
    enabled: enabled,
  );
}

/// 🚨★★★THE BAR SHOWS THE VIEW THE CANVAS'S PICTURE STANDS AT, AND ITS DRAG
/// MOVES THE VIEW AS IT IS — the one clock of what stands on the canvas
/// (`PictureUpView`), and the hand's acts on the view.
///
/// 🗣️H108 (유저 2026-11-30): 「캔버스 확대축소해도 캔버스 안바뀌는데 캔버스
/// 스크롤 알약만 움직엿다던가 하는 통일안된점 … 일단 굳어도 되는데 통일하는건
/// 기본」. Through a zoom, a turn or a flip the picture stands as it was
/// drawn till the GPU has finished the next (`panSince`), and the bar went
/// with the view — ahead of the picture by as long as the GPU was behind.
///
/// ⛔NOT ONE VIEW FOR BOTH. Every other act on the view — the wheel, a
/// pinch, a pan, the keys, the zoom steps — moves the view as it is, and so
/// does a drag here: by how far the hand moved the thumb since it last
/// asked ([_CanvasViewportPanbarState._asked]). Built from the view
/// shown, a drag through a zoom the picture had not caught up with put
/// that zoom back, and the frame drawn for it went up after all.
class _CanvasViewportPanbar extends StatefulWidget {
  const _CanvasViewportPanbar({
    required this.axis,
    required this.viewport,
    required this.live,
    required this.editorViewportSize,
    required this.canvasSize,
    required this.limit,
    required this.onViewportChanged,
    this.onViewportChangeEnd,
    required this.enabled,
  });
  final Axis axis;

  /// The view the bar shows: the one the canvas's picture stands at.
  final CanvasViewport viewport;

  /// The view a drag of the bar moves: the view as it is, asked as each
  /// step comes — two can come in one frame, before the bar is built again
  /// (`tester.drag` does), and read off a field the second undid the first.
  final CanvasViewport Function() live;
  final Size editorViewportSize;
  final CanvasSize canvasSize;

  /// The view's limit and its window — the span the bar covers (F-201).
  final ({Rect rect, Rect window})? limit;
  final ValueChanged<CanvasViewport> onViewportChanged;
  final VoidCallback? onViewportChangeEnd;

  /// F-77: false keeps the panbar in its place with nothing to pan.
  final bool enabled;

  @override
  State<_CanvasViewportPanbar> createState() => _CanvasViewportPanbarState();
}

class _CanvasViewportPanbarState extends State<_CanvasViewportPanbar> {
  /// The view the drag in hand last asked of the bar shown — null between
  /// drags.
  CanvasViewport? _asked;

  CanvasViewportPanMetrics _metricsOf(CanvasViewport viewport) =>
      CanvasViewportPanMetrics(
        axis: widget.axis,
        viewport: viewport,
        editorViewportSize: widget.editorViewportSize,
        canvasSize: widget.canvasSize,
        limit: widget.limit,
      );

  /// The thumb put at [next] of the bar [shown] draws: the view as it is,
  /// panned as far as the view the bar asks for now is from the one the
  /// drag last asked for — or from the view shown, where that is of another
  /// span (a picture that caught up with a zoom under the hand).
  ///
  /// ⛔VIEWS, NOT OFFSETS. An offset is of the span its bar was drawn for,
  /// and a pan grows and shrinks that span ([CanvasViewportPanMetrics]): two
  /// steps' offsets taken one from the other moved the view by less than
  /// the hand (found by `main_canvas_brush_embedding_test`'s 1:1 pins).
  /// Where the view as it is is the one shown, what the bar asks for is
  /// what it gets, to the bit.
  void _moved(CanvasViewportPanMetrics shown, double next) {
    final asked = shown.viewportForScroll(next);
    final last = _asked;
    final from = last != null && _sameSpan(last, shown.viewport)
        ? last
        : shown.viewport;
    _asked = asked;
    final live = widget.live();
    // Along the bar's own axis alone: across it, what the picture did
    // meanwhile is no move of the hand's.
    widget.onViewportChanged(
      widget.axis == Axis.horizontal
          ? live.copyWith(panX: asked.panX + (live.panX - from.panX))
          : live.copyWith(panY: asked.panY + (live.panY - from.panY)),
    );
  }

  /// Whether two views lay the canvas on a bar's span alike: all but the
  /// pan, which is what the bar moves.
  static bool _sameSpan(CanvasViewport a, CanvasViewport b) =>
      a.copyWith(panX: 0, panY: 0) == b.copyWith(panX: 0, panY: 0);

  void _ended() {
    _asked = null;
    widget.onViewportChangeEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final axis = widget.axis;
    final isHorizontal = axis == Axis.horizontal;
    final metrics = _metricsOf(widget.viewport);
    return sizedAlong(
      axis,
      key: ValueKey<String>(
        isHorizontal
            ? 'canvas-viewport-horizontal-scrollbar'
            : 'canvas-viewport-vertical-scrollbar',
      ),
      along: double.infinity,
      across: AppScrollbarLaneScope.of(context),
      child: AppScrollbar(
        axis: axis,
        offset: metrics.scrollOffset,
        viewportExtent: metrics.visibleExtent,
        contentExtent: metrics.scaledContentExtent,
        // The whole lane pans relatively: the canvas panbar has always
        // been a grab-anywhere 1:1 surface, not a jump-to-tap track.
        lanePress: AppScrollbarLanePress.relativeDrag,
        enabled: widget.enabled,
        onOffsetChanged: (next) => _moved(metrics, next),
        onChangeEnd: _ended,
      ),
    );
  }
}

/// The stage's floor behind the artwork (R3b): the backdrop, RGBA, or the
/// checkerboard where it is ABSENT (F-114) — the floor the film lays under
/// its tracks ([StageFloor]). It goes down as the screen shows it, over the
/// panel's ground ([backdropOnScreen]), as the film's does. The
/// planes over it — the pasteboard where it is, an absent paper's
/// checkerboard — are the picture's screen's to lay, with the picture
/// (`stagePlaneParts`); a canvas-base panel lays the floor alone.
///
/// 🪦It used to subscribe to an ALPHA-PREVIEW toggle in the settings menu,
/// which replaced BOTH planes with the checkerboard. 유저 2026-09-16: 「설정의
/// 알파 미리보기 필요없어졌으니 잔재 싹 삭제」 — an absent plane already says
/// the same thing in the place it means it (F-114).
class _StageFloor extends StatelessWidget {
  const _StageFloor({
    required this.backdropArgb,
    required this.backdropNone,
    required this.child,
  });

  final int backdropArgb;

  /// Whether the backdrop is ABSENT (F-114) — the checkerboard in its
  /// place.
  final bool backdropNone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return StageFloor(
      backdrop: backdropOnScreen((
        color: stageColorOnScreen(backdropArgb),
        none: backdropNone,
      ), stageGround),
      child: child,
    );
  }
}

/// Which of the pill's foldable groups are OUT at a given width — the fold
/// ladder as a value the bar reads, instead of five flags mutated in the
/// middle of its build. (The audit's 2026-09-03 restructure; the ladder
/// and its comments moved verbatim from `_CanvasViewportBottomBar.build`.)
class _PillFold {
  const _PillFold({
    required this.showColors,
    required this.showViewControls,
    required this.showReset,
    required this.showHostVerbs,
    required this.showZoomSteps,
    required this.cramped,
    required this.anythingFolded,
  });

  final bool showColors;
  final bool showViewControls;
  final bool showReset;
  final bool showHostVerbs;
  final bool showZoomSteps;

  /// Below this the readout goes as well, and below THAT the host's
  /// own controls do — the two thresholds that were already here,
  /// and the reason a folded floor pill lands on exactly the bar a
  /// rail panel wears. Everything foldable is forced down with them,
  /// so the two ends of the rule meet instead of overlapping.
  final bool cramped;

  /// Whether the gear has anything to list.
  final bool anythingFolded;

  /// The ladder, run for [room] pixels of width.
  static _PillFold fit({
    required double room,
    required double owed,
    required bool onFloor,
    required bool oneToOneOnPill,
    required bool hasLeading,
    required double colorsWidth,
    required bool hasViewControls,
    required double viewControlsWidth,
    required bool hostVerbsCanUnfold,
    required int hostVerbCount,
    required bool hostSettingsListed,
    required double zoomReadoutWidth,
  }) {
    // WHERE EACH GROUP STARTS. The floor lays them all out; every
    // other panel starts where a floor pill ENDS UP once it has run
    // out of room, and stays there however wide it gets — except a 1:1
    // the panel keeps out ([BrushCanvasPanel.oneToOneOnPill], F-315).
    var showColors = onFloor && colorsWidth > 0;
    var showViewControls = onFloor && hasViewControls;
    var showReset = onFloor || oneToOneOnPill;
    var showHostVerbs = onFloor && hostVerbsCanUnfold;
    var showZoomSteps = onFloor;

    bool anythingFolded() =>
        (colorsWidth > 0 && !showColors) ||
        (hasViewControls && !showViewControls) ||
        !showReset ||
        (hostSettingsListed && !showHostVerbs) ||
        (onFloor && !showZoomSteps);

    double pillWidth() {
      final clusters = <double>[
        if (hasLeading || showHostVerbs)
          owed +
              (showHostVerbs
                  ? hostVerbCount * _CanvasViewportBottomBar._ownIconWidth
                  : 0),
        _CanvasViewportBottomBar._ownIconWidth + // Fit, which never folds
            (showReset ? _CanvasViewportBottomBar._ownIconWidth : 0) +
            (showZoomSteps ? 2 * _CanvasViewportBottomBar._ownIconWidth : 0) +
            zoomReadoutWidth,
        if (showViewControls) viewControlsWidth,
        if (showColors) colorsWidth,
        if (anythingFolded()) _CanvasViewportBottomBar._gearWidth,
      ];
      return _CanvasViewportBottomBar._pillEnds +
          clusters.fold<double>(0, (sum, width) => sum + width) +
          _CanvasViewportBottomBar._dividerWidth * (clusters.length - 1) +
          _CanvasViewportBottomBar._foldSlack;
    }

    // THE FOLD LADDER (유저 확정 2026-08-13), outside in: the colours
    // are a choice you make once a project, and the zoom steps are
    // the last thing to go because they are the last thing that is
    // still about the view you are looking at right now.
    //
    // Re-asked after every fold rather than solved in one pass: the
    // gear appears the moment the first group folds and costs the
    // pill its own width, so the answer for the second group is not
    // the answer the first one was given.
    if (showColors && pillWidth() > room) {
      showColors = false;
    }
    if (showViewControls && pillWidth() > room) {
      showViewControls = false;
    }
    if (showReset && pillWidth() > room) {
      showReset = false;
    }
    if (showHostVerbs && pillWidth() > room) {
      showHostVerbs = false;
    }
    if (showZoomSteps && pillWidth() > room) {
      showZoomSteps = false;
    }

    // The floor holds the readout, so it widens by what the readout does.
    final cramped =
        room <
        _CanvasViewportBottomBar.pillMinWidth +
            (zoomReadoutWidth - _CanvasViewportBottomBar._zoomReadoutWidth) +
            owed;
    if (cramped) {
      showColors = false;
      showViewControls = false;
      showReset = false;
      showHostVerbs = false;
      showZoomSteps = false;
    }
    return _PillFold(
      showColors: showColors,
      showViewControls: showViewControls,
      showReset: showReset,
      showHostVerbs: showHostVerbs,
      showZoomSteps: showZoomSteps,
      cramped: cramped,
      anythingFolded: anythingFolded(),
    );
  }
}

/// A coat of the shape tool's area: where it lies, in what colour, how
/// opaque (`_BrushCanvasPanelState._shapeToolCoats`).
typedef _Coat = ({CanvasSelectionRegion region, int color, double opacity});

/// One view a traced shape is laid in: a [ContentShapeTarget] of points on
/// this panel's canvas.
typedef _ShapeSeat = ({
  ShapeShow show,
  GradientRangeHold? Function() hold,
  CanvasPoint? Function(CanvasPoint point) onTheCel,
  SelectionClip? Function() clip,
  bool Function(Rect? bounds) takes,
  BitmapSurface Function()? cel,
});

typedef _Refusals = void Function(
  List<CanvasPoint> path, {
  required bool inside,
});

/// How a traced shape lands (`_BrushCanvasPanelState._landTraced`): as ONE
/// AREA, as ONE STROKE of the tool in hand, or as one stroke over the
/// shape's inside (「선과 채움」, 🗣️I-190-Q4).
enum _TracedAs { area, stroke, strokeOverInside }

/// All that says how a traced shape lands: [as] what, a stroke at
/// [pressure] the whole way ([ShapeShow.landStroke]), and an open path with
/// [heads] on it (`_BrushCanvasPanelState._withHeads`).
typedef _TraceLaying = ({
  _TracedAs as,
  double pressure,
  LineArrowheads heads,
});

/// A stamp's piece, how strong it is laid and by which blend.
typedef _StampLaying = ({
  CutPiece piece,
  double opacity,
  BrushBlendMode blend,
});
