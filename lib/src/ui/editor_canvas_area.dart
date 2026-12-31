import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/app_camera_look_settings.dart';
import '../models/app_frame_grid_settings.dart';
import '../models/app_language.dart' show AppLanguageSettings;
import '../models/attached_layer_resolve.dart'
    show attachRowWearsBaseComposite;
import '../models/brush_frame_key.dart';
import '../models/cel_number_letters.dart' show celNumberWriting;
import '../models/layer_effect.dart';
import '../services/cel_numbered_row.dart' show celNumberLettersOf;
import 'text/cel_number_paint.dart' show celNumberBox;
import 'timeline/effect_lane_editing.dart'
    show effectColouredAt, effectKeyedAt, maskKeyedAt, meshKeyedAt;
import 'timeline/effect_lane_policy.dart'
    show asEffectLanesWrite, effectBoxedOn, effectLaneId, parseEffectLaneId;
import '../models/camera_path_settings.dart';
import '../models/camera_pose.dart';
import '../models/canvas_size.dart';
import '../models/composite_tree.dart';
import '../models/rows_as_printed.dart'
    show EyeOnThePage, trackAsPrinted;
import '../models/pasteboard_bounds.dart';
import '../models/canvas_viewport.dart';
import '../models/effect_handles.dart' show handlesOfEffect;
import '../models/layer_id.dart';
import '../models/key_path_walk.dart' show KeyPathKnob, keyPathKnobs;
import '../models/mask_outline.dart' show MaskPath;
import '../models/mesh_shape.dart';
import '../models/mesh_surface.dart';
import '../models/project_background.dart';
import '../models/property_track.dart' show PropertyTrack;
import '../services/canvas_color_sampler.dart';
import '../services/canvas_read_source.dart';
import '../services/canvas_flood_fill.dart';
import '../services/canvas_selection.dart' show SelectionMaskOptions;
import '../services/camera_path.dart' show CameraPath;
import '../services/canvas_selection_shape.dart' show CanvasSelectionShape;
import '../services/cut_piece_slot.dart';
import '../services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts, nameTagsPictureOf, standingPicturesOf;
import '../services/playback/playback_frame_mapping.dart'
    show TrackStackContribution;
import '../services/last_stroke_slot.dart';
import '../services/mask_cut.dart' show masksOf;
import '../services/mask_drawing.dart'
    show MaskOnCanvas, maskDrawnOnCanvas, maskOnCanvas;
import '../services/se_name_tag_plan.dart';
import 'brush/brush_editor_selection.dart';
import 'brush/brush_tool_state.dart';
import 'brush/brush_value_group.dart' show BrushValueBars;
import 'brush/paint_tool_state_notifier.dart';
import 'brush/temporary_tool.dart';
import '../core/collection_equality.dart' show listsMatch;
import '../core/dev_profile.dart';
import '../core/display_filter.dart' show PictureLanding;
import '../core/telling.dart';
import '../core/tree_nodes.dart' show preorderNodes;
import '../models/app_input_settings.dart' show AppInput;
import 'brush/canvas_selection_commands.dart';
import 'brush/cel_text_commands.dart';
import 'brush/text_tool_options.dart';
import 'brush/transform_tool_options.dart';
import 'canvas/presses_wait_for_the_frame.dart';
import 'canvas/stage_planes_painter.dart'
    show
        backdropOnScreen,
        stackPaintOfPlane,
        stageColorOnScreen,
        stageGround;
import '../native/composite_tree_plan.dart' show strengthOf;
import 'brush/main_canvas_brush_host.dart';
import 'brush/brush_canvas_panel.dart'
    show BrushCanvasPanel, CanvasFloats;
import 'sliced_value_listenable_builder.dart';
import '../models/canvas_shape_kind.dart';
import 'camera/camera_frame_overlay.dart';
import 'camera/camera_path_overlay.dart';
import 'camera/under_the_cameras_dim.dart';
import 'canvas/active_stroke_overlay.dart';
import 'canvas/camera_adjust_layer.dart';
import 'canvas/canvas_adjust_layer.dart';
import 'canvas/never_saved_pill.dart';
import 'canvas/refused_frame_pill.dart';
import 'canvas/unread_cels_pill.dart';
import 'cut_command_group.dart' show landCanvasAdjust;
import 'selection_nudge_press.dart';
import 'dialogs/app_progress_dialog.dart' show AppWaitWindow;
import 'dialogs/behind_the_wait_window.dart'
    show resizeBehindTheWaitWindow, workAheadBehindTheWaitWindow;
import 'shortcuts/editor_action_registry.dart' show EditorActionIds;
import 'shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import 'session/canvas_adjust.dart' show CameraSizeDraft;
import 'canvas/bitmap_surface_painter.dart';
import 'canvas/effect_marks_box.dart';
import 'canvas/effect_marks_shown.dart';
import 'canvas/flip_hud_controller.dart';
import '../models/drawing_guide.dart';
import 'canvas/guide_overlay.dart';
import 'canvas/canvas_layer_stack_view.dart';
import 'canvas/canvas_look.dart';
import 'canvas/canvas_selection_layer.dart' show CanvasShapeAsked;
import 'canvas/lent_eyedropper.dart';
import 'canvas/row_transform_box.dart';
import 'canvas/shown_with_the_picture.dart';
import 'editor_session_manager.dart';
import 'playback/camera_shot.dart';
import 'playback/canvas_track_stack_view.dart';
import 'playback/fill_picture_over.dart';
import 'playback/frame_picture_view.dart';
import 'playback/frame_wait_mark.dart';
import 'playback/playback_run_layer.dart';
import 'playback/recording_streamer_overlay.dart';
import 'playback/stage_plane_parts.dart'
    show StagePlanesUnder, StageSeen, laidOnItsStage;
import 'playback/transition_veil_paint.dart';
import 'debug/device_grid_probe.dart';
import 'debug/input_inspector.dart';
import 'text/app_face.dart';
import 'dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import 'text/app_strings.dart';
import 'dialogs/app_confirm_dialog.dart'
    show ConfirmChoice, ConfirmQuestion, askConfirm;
import 'text/se_name_tag_paint.dart';
import 'timeline/colour_edit_rows.dart';
import 'timeline/layer_label_controls.dart';
import 'timeline/rasterize_reference_rows.dart' show rasterizeReferenceRows;
import 'timeline/memo_token.dart'
    show AsPrinted, ByIdentity, ByList, Kept, keptWhileSame;
import 'timeline/timeline_drag_preview.dart'
    show
        BlockMoveDragPreview,
        StagePlanesPreview,
        TimelineDragPreview,
        cutShowingDragPreview,
        timelineDragPreviewGlobalLayerFor,
        timelineDragPreviewLayerFor,
        timelineDragPreviewTrackRowFor;
import '../models/layer.dart' show Layer;
import '../models/layer_kind.dart';
import '../models/reference_swap.dart' show referenceRedrawFor;
import '../services/layer_pose_matrix.dart'
    show
        LayerPlacement,
        canvasToArtwork,
        picturePlacement,
        placedCorners,
        placementOf,
        viewportOfTheShot;
import '../models/canvas_point.dart';
import '../models/track_transform_lane_carrier.dart'
    show trackIdOfTransformLaneCarrier;
import '../models/transform_track.dart'
    show
        TransformPose,
        TransformPropertyId,
        TransformTrack,
        transformPathLaneOf,
        transformPropertyOfLaneId,
        uniformScale;
import '../models/transition_geometry.dart' show TransitionVeil;
import '../models/timeline_row_address.dart'
    show LaneRowAddress, TimelineRowAddress;
import '../models/working_panel.dart';
import 'widgets/cursor_notice.dart';
import 'widgets/handle_mark.dart';
import 'widgets/tick_layer.dart';
import 'timeline/transform_lane_editing.dart';
import 'effective_device_pixel_ratio.dart';
import 'timeline/transform_lane_policy.dart'
    show CanvasManipulator, canvasManipulatorsForLane;
import 'timeline/canvas_path_lanes.dart'
    show canvasPathLanesOn, canvasPathLookOf, transformKeysOfLane;
import 'timeline/reference_lane_policy.dart' show laneIsReference;
import 'session/editing_canvas.dart' show StrokeRefusal;
import 'shiage/shiage_cels.dart';
import 'shiage/shiage_gap_marks.dart';
import 'shiage/shiage_view.dart';

part 'canvas_area/interactive_canvas_build.dart';

/// What one mount of the track stack says of itself: the frame it follows,
/// whose contributions it draws there, whether it crops to the camera, who
/// makes the pictures it shows (a run's warmer — or its own cuts, when
/// null) and the key it is found by.
typedef _TrackStackMount = ({
  ValueListenable<int?> globalFrame,
  List<TrackStackContribution> Function(int globalFrame) positionsOf,
  bool cameraView,
  TrackStackRun? run,
  TrackStackStands? stands,
  Key key,
});

/// Where a row's value shows on the canvas, and back — through [placement],
/// or straight through where that is null.
typedef _ShownSpace = ({
  LayerPlacement? placement,
  CanvasPoint Function(CanvasPoint point) toCanvas,
  CanvasPoint Function(CanvasPoint point) fromCanvas,
});

/// What a row's transform fx box frames, in the row's own space before its
/// pose: what it [drawn] at the playhead — null when it shows nothing — and
/// the whole [space] it is posed in, which stands in for a picture with
/// nothing in it (F-387 ③).
typedef _RowPicture = ({Rect? drawn, Rect space});

/// Where the canvas shows an effect's box, whichever that is: the frame it
/// stands over, the space its row's places are told in, and what an undo of
/// it calls it.
typedef _EffectView = ({
  _HostFrame frame,
  CanvasViewport viewport,
  CanvasSize canvasSize,
  _ShownSpace space,
  String name,
});

/// One edit of a transform track at a frame — what a canvas handle's drag
/// makes of the track it drives ([_EditorCanvasAreaState._handleLandings]).
typedef _TrackEdit =
    TransformTrack Function(TransformTrack track, int frameIndex);

/// How what a handle's drag makes of a lane's keys is handed to the lane
/// ([_EditorCanvasAreaState._landingsOn]) — one for every handle that drives
/// it, of a box or of a path.
typedef _LaneLanding =
    RowBoxLanding<T> Function<T>(
      _TrackEdit Function(T value) editOf, {
      required String description,
    });

/// How a mask's box and an effect's marks hand what a drag makes of the
/// effect to its lanes ([_EditorCanvasAreaState._maskBox],
/// [_EditorCanvasAreaState._effectMarksBox]) — [_LaneLanding]'s of a whole
/// effect.
typedef _WholeEffectLanding =
    RowBoxLanding<T> Function<T>(
      LayerEffect Function(LayerEffect effect, int frame, T value) editOf, {
      required String description,
    });

/// A row's [lane] — [property] of the transform's keys it is kept in —
/// whose keys walk a path, as the canvas shows it: its frames [axisOffset]
/// ahead of the cut's, its points shown through [space], and its handles'
/// drags landing by [landing].
typedef _PathShown = ({
  TransformPropertyId property,
  PropertyTrack<CanvasPoint> lane,
  int axisOffset,
  _ShownSpace space,
  _LaneLanding landing,
});

/// A path of the active row, and what it is drawn and bent from.
typedef _RowPath = ({String laneId, CameraPath path, _PathShown shown});

/// The backdrop's share of the editing canvas over the live cut once the
/// O.L's other cuts are laid above it: the live cut keeps [cutFadeOpacity],
/// each partner its own share ([partnerShares] — its ramp, the unit alpha
/// the track stack weighs it by), the backdrop the rest. `1 − fade` with no
/// partner (the wash as it always was), nothing when an O.L's two halves
/// are the whole frame.
///
/// ↩️Two statics of the canvas area's state spelled this, and each partner's
/// share was its ramp times its track's own opacity until the V row lost it
/// (I-73, 2026-10-08). One function, outside the state, so the sum can be
/// pinned where it is cheapest.
double backdropShareUnder(
  double cutFadeOpacity,
  Iterable<double> partnerShares,
) {
  var claimed = 0.0;
  for (final share in partnerShares) {
    claimed += share;
  }
  return claimed >= 1
      ? 0
      : (1 - cutFadeOpacity / (1 - claimed)).clamp(0.0, 1.0);
}

/// The central drawing area: the interactive brush canvas with its layer
/// composites, camera overlay and playback swap.
///
/// Owns the [CanvasViewport] (pan/zoom) — the hottest piece of view state —
/// so panning rebuilds only this subtree. The brush tool and camera-view
/// state are owned by the workspace (they are shared with dockable panels)
/// and consumed here through listenables, again keeping their rebuilds
/// scoped to this subtree.
class EditorCanvasArea extends StatefulWidget {
  const EditorCanvasArea({
    super.key,
    required this.session,
    required this.brushToolState,
    required this.cameraViewEnabled,
    required this.cameraDimOpacity,
    this.onBrushToolStateChanged,
    this.tools,
    this.navigationRegionKey,
    this.canvasSelectionCommands,
    this.canvasTextCommands,
    this.textToolOptions,
    this.cutPieceSlot,
    this.lastStroke,
    this.toolHold,
    this.expandedLaneLayerIds,
    this.colorBackground,
    this.onSelectionMaskOptionsChanged,
    this.transformOptions,
    this.eyedropperSource,
    this.onInvokeAction,
    this.flipHud,
  });

  final EditorSessionManager session;

  /// PEN-7b: the shell's action funnel — the flip touch slot fires the
  /// same registry ids as the arrow keys.
  final void Function(String actionId)? onInvokeAction;

  /// The flip HUD's state (shell-owned), forwarded to the panel that
  /// mounts the window.
  final FlipHudController? flipHud;

  /// The active brush tool + settings (workspace-owned; the tools and
  /// brush-settings panels write it).
  final ValueListenable<BrushToolState> brushToolState;

  /// Write-back to the workspace-owned tool state: eyedropper picks land
  /// the sampled color (and return to the painting tool) through here.
  final ValueChanged<BrushToolState>? onBrushToolStateChanged;

  /// The app's tool in hand, whose tool a held button and the pen's tail
  /// switch (`TemporaryTool.over`); null where there is none, and neither
  /// holds one.
  final PaintToolStateNotifier? tools;

  /// D13: attached to the canvas panel's container so the playback
  /// actuation gate can measure the navigation region (pan/zoom keep
  /// working during playback inside this rect).
  final GlobalKey? navigationRegionKey;

  /// The app-level selection shortcut channel (P9: Ctrl+D, nudges),
  /// forwarded the same way.
  final CanvasSelectionCommands? canvasSelectionCommands;

  /// The app-level text channel and the next text's values (R9-rest),
  /// forwarded to the canvas that holds texts.
  final CelTextCommands? canvasTextCommands;
  final ValueNotifier<TextToolOptions>? textToolOptions;

  /// Where a finished cut lands — owned by the workspace so the piece
  /// outlives every project the canvas shows.
  final CutPieceSlot? cutPieceSlot;

  /// The last drawing action, which this canvas records and 확정 lays down
  /// again — shell-owned for the same reason as [cutPieceSlot].
  final LastStrokeSlot? lastStroke;

  /// The tool a hold sprang from — shell-owned for the same reason as
  /// [cutPieceSlot]: the tool is the app's, and a tab switch remounts this
  /// canvas mid-hold. Null keeps one of this canvas's own.
  final ToolHoldMemory? toolHold;

  /// Camera view mode: overlay shown with the outside dimmed.
  final ValueListenable<bool> cameraViewEnabled;
  final ValueListenable<double> cameraDimOpacity;

  /// The timeline's lane twirl-down state (workspace-owned): the Position
  /// drag gizmo shows only while the active layer's Transform lanes are
  /// open, so the handle never blocks ordinary drawing.
  final ValueListenable<Set<LayerId>>? expandedLaneLayerIds;

  /// The sub colour — the rail swatch's back slot — a fill's gradient may
  /// run to (I-160-Q3). Null holds no gradient.
  final ValueListenable<int>? colorBackground;

  /// R28 #6: the eyedropper's reference source (Tool Settings knob); null
  /// keeps "pick what you see".
  final ValueListenable<CanvasReadSource>? eyedropperSource;

  /// Where the pill under a finished selection turns the select tile's
  /// mask knobs (R26 · I-165 · I-190-Q8); null refuses it.
  final ValueChanged<SelectionMaskOptions>? onSelectionMaskOptionsChanged;

  /// The transform tool's settings (mode, scale anchor, resampler, mesh
  /// grid); null keeps the defaults.
  final ValueNotifier<TransformToolOptions>? transformOptions;

  /// What the canvas shows of the session: the area hears the session only
  /// when this changes ([SlicedListenableBuilder]).
  ///
  /// 🔬Every session notify built the area again — 77 elements, and the
  /// panel laid out under them — for a guide picked with another tool in
  /// hand or a sheet's title typed (session-news-rebuilds-unsliced,
  /// measured 2026-10-22 in the app at 1600x1000).
  ///
  /// The session announces from 165 places (counted 2026-10-22). The 137
  /// that change the project reach the canvas through the project's fields
  /// it draws from — every field but the work's name, id and date, the
  /// sheet's, the sound's rate, the export's and the viewer's, which
  /// `the_canvas_hears_what_it_shows_test` names. The other 28 change what
  /// is kept beside the project. Where the user stands — a gap is no cut
  /// stood on — and the cels' pictures (an open or an import lays them
  /// without a project change) are drawn and heard here; the frame and a
  /// run come by channels of their own (`_FrameRetargetScope`, the playback
  /// flag). The clipboards, the solo switches, the timeline's master
  /// opacity, the media's existence and movies' lengths, the file the work
  /// is bound to, the playback mode and the sound's conforms are drawn
  /// nowhere on the canvas; the guide picked and a recording's streamer
  /// are, by the guides and the streamer, which hear them themselves.
  ///
  /// 🔬An eye toggled made its track anew, and the area — the panel, its
  /// viewport and their layers, some 80 widgets — was built again for it
  /// (card an-eye-toggle-holds-the-ui-thread, 11-18, step 3b). The eyes
  /// are the picture's to print: the parts that draw the rows hear the
  /// tracks themselves ([tracksDrawnBy]), and the area hears them with
  /// every eye open ([EyeOnThePage.notPrinted]) — but for the two eyes it
  /// prints itself: the stood row's, which refuses the pen
  /// (`EditingCanvas.activeRowStrokeRefusal`, its folders' eyes with it),
  /// and the row the camera layer is framed over
  /// (`Camera.cameraBackdropSelection`). Neither hears the rail's folds and
  /// twirls, which no page prints ([trackAsPrinted]).
  static Object shownBy(EditorSessionManager session) {
    final project = session.repository.requireProject();
    final cels = session.renderCaches.brushFrameStore;
    final camera = session.camera;
    // ⚠️A project's lists are made anew by every write (`Project` holds them
    // unmodifiable), so they compare by what they hold: the tracks each by
    // identity — a write keeps the ones it did not touch — and the media's
    // and the fonts' entries, small values, by `==`.
    return (
      tracks: ByList([
        for (final track in project.tracks)
          AsPrinted(
            track,
            (track) => trackAsPrinted(track, EyeOnThePage.notPrinted),
          ),
      ]),
      refusal: session.editingCanvas.activeRowStrokeRefusal,
      framedOver: camera.isCameraLayerActive
          ? camera.cameraBackdropSelection?.layerId
          : null,
      frameRate: project.frameRate,
      cameraSize: project.cameraSize,
      trailingFrames: project.trailingFrames,
      background: project.background,
      backdrop: (project.backdropArgb, project.backdropNone),
      pasteboard: (
        project.pasteboardArgb,
        project.pasteboardNone,
        project.pasteboardSize,
        project.pasteboardInUse,
      ),
      cameraInstructions: ByIdentity(project.cameraInstructions),
      mediaAssets: ByList(project.mediaAssets),
      fonts: ByList(project.fonts),
      linkRegistry: ByIdentity(project.linkRegistry),
      // A movie's frames are timed by the sound's pull (`MovieClock`).
      audioSpeed: (project.audioSpeedNumerator, project.audioSpeedDenominator),
      cut: session.activeCutId,
      layer: session.activeLayerId,
      // The answer and not its turns: a cel of one layer has the one, and
      // the first come to of all is no news.
      celLayer: switch (session.selectedFrame) {
        final cel? => session.standingCelLayers.numberIn(cel),
        null => null,
      },
      celContent: cels.celContentRevision.value,
      celPixels: cels.celPixelRevision.value,
    );
  }

  /// The tracks as the parts that draw their rows hear them — each as they
  /// print it ([EyeOnThePage.printed]), an eye toggled among them included,
  /// which the area does not hear ([shownBy]).
  static Object tracksDrawnBy(EditorSessionManager session) => ByList([
    for (final track in session.repository.requireProject().tracks)
      AsPrinted(track, (track) => trackAsPrinted(track, EyeOnThePage.printed)),
  ]);

  @override
  State<EditorCanvasArea> createState() => _EditorCanvasAreaState();
}

class _EditorCanvasAreaState extends State<EditorCanvasArea> {
  /// The last T12 probe line, so the inspector shows a line per CHANGE
  /// rather than one per build. See the probe in [build].
  String? _lastCanvasProbe;

  /// See [EditorCanvasArea.toolHold].
  late final ToolHoldMemory _toolHold = widget.toolHold ?? ToolHoldMemory();

  /// This canvas's eyedropper, for a colour window to take up
  /// ([LentEyedropper]).
  late final EyedropperLender? _lender = switch (widget.tools) {
    null => null,
    final tools => EyedropperLender(
      tools: tools,
      memory: _toolHold,
      context: context,
    ),
  };

  /// Told as the canvas is turned to another frame ([_FrameRetargetScope]):
  /// what shows the frame hears it
  /// ([_InteractiveCanvasBuild._followingDragAndRun]) where a step hands the
  /// host back as it was.
  ///
  /// ⛔Not the frame as a value: a build handed down from above stands the
  /// canvas on a frame no turn told of (a run's first), and a turn back to
  /// the one told last was no news to anyone — the canvas kept the picture
  /// of the frame the run ended on (2026-12-22). Which frame it stands on is
  /// the session's to say, and whether it turned the scope's.
  final Telling _frameTurned = Telling();

  /// The canvas as last built and what it was built on
  /// ([_InteractiveCanvasBuild.buildInteractiveCanvas]).
  final Map<Symbol, Kept<Object>> _canvasKept = {};

  /// The brush size at the start of a 3-finger size drag (PEN-7b); the
  /// drag maps EXPONENTIALLY from here (120px per doubling) so the feel
  /// is uniform at every size.
  double? _brushSizeDragStartSize;

  /// The project's framing ([EditorSessionManager.canvasViewport]) — null
  /// until something frames the canvas: a hand on the view, or the first
  /// press on the canvas ([BrushCanvasPanel.opensOn]).
  ///
  /// 🚨It used to be a bare `CanvasViewport()`: a render zoom of 1.0, which
  /// under R11's convention is `ratio × 100%`. The canvas opened at 150% on
  /// a 1.5 display and 200% on the iPad, and because the UI scale persists
  /// while this does not, reopening a project after raising the chrome to
  /// 150% brought the artwork back half again as large.
  ///
  /// Resolved at the READ site instead, so an untouched view re-derives what
  /// it opens on whenever the ratio moves — no hold and no notify.
  ValueNotifier<CanvasViewport?> get _canvasViewport =>
      widget.session.canvasViewport;

  /// The live-stroke overlay, owned HERE so the layer stack can paint the
  /// active layer inside the composite tree — that is what lets a folder's
  /// group buffer enclose the layer being drawn on. The interactive view
  /// writes into it (input) and the merged stack painter reads it (paint).
  final ActiveStrokeOverlayModel _activeStrokeOverlay =
      ActiveStrokeOverlayModel();

  /// What the canvas's picture is laid with on its screen, and from what
  /// ([_laidWith]).
  ({
    Object facts,
    List<ScreenStackPart> Function(StackedScreen picture) laid,
  })?
  _laidOnItsStage;

  /// What the canvas's picture is laid with on its screen
  /// ([laidOnItsStage]) — the one kept while what it is laid from stays:
  /// the screen tells one from another by identity
  /// ([FramePictureView.around]), and one made anew at each build would
  /// ask it for its frame again at each, though nothing it lays moved.
  List<ScreenStackPart> Function(StackedScreen picture) _laidWith(
    StagePlanesUnder planes,
    StageSeen seen,
  ) {
    final facts = (planes, seen);
    final kept = _laidOnItsStage;
    if (kept != null && kept.facts == facts) {
      return kept.laid;
    }
    List<ScreenStackPart> laid(StackedScreen picture) =>
        laidOnItsStage(picture, planes, seen);
    _laidOnItsStage = (facts: facts, laid: laid);
    return laid;
  }

  /// The framing playback stands in front of the user's with, or null when
  /// it is not standing there at all.
  ///
  /// 🚨It survives a playlist GAP on purpose. The gap has no cut and so no
  /// fit to re-take, but snapping back to the user's framing for the length
  /// of a hole and then away again is the flicker the fit exists to avoid —
  /// so this asks whether playback is RUNNING, not whether it is inside a
  /// cut. The camera frame is the project's, so every cut fits the same
  /// rect anyway.
  ///
  /// 유저 확정 08-18 (R6q2): camera view OFF never fits — the user's framing
  /// is the framing.
  Rect? _playbackFramingRect() {
    if (!widget.cameraViewEnabled.value ||
        !widget.session.playbackRig.playback.isActive) {
      return null;
    }
    final frame = widget.session.camera.cameraFrameSize;
    return Offset.zero & Size(frame.width.toDouble(), frame.height.toDouble());
  }

  /// Whether the run that plays is drawn ON THIS CANVAS — a cut played
  /// alone, through the camera or not: the clock moves the playhead
  /// ([_followTheRun]) and the canvas draws the frame it stands on, from the
  /// images it draws standing still (playback-plays-the-screen-material).
  /// The whole film plays on the track stack, from the same images.
  ///
  /// The rig's answer, not a copy of it ([PlaybackRig.playsOnTheCanvas]).
  bool get _playsOnTheCanvas {
    final rig = widget.session.playbackRig;
    return rig.playback.isActive && rig.playsOnTheCanvas;
  }

  /// A run this canvas plays moves the playhead, as a scrub does
  /// ([FrameScrub.followTheRun]), to the frame of the cut's own it shows.
  void _followTheRun() {
    if (!_playsOnTheCanvas) {
      return;
    }
    final session = widget.session;
    final position = session.playbackRig.playback.position;
    if (position == null) {
      return;
    }
    session.frameScrub.followTheRun(
      session.playheadCursors.ownFrameOf(position),
    );
  }

  @override
  void initState() {
    super.initState();
    final playback = widget.session.playbackRig.playback;
    playback.globalFrameIndexListenable.addListener(_followTheRun);
    if (_lender case final lender?) {
      LentEyedropper.lendFrom(lender);
    }
  }

  @override
  void dispose() {
    final playback = widget.session.playbackRig.playback;
    playback.globalFrameIndexListenable.removeListener(_followTheRun);
    if (_lender case final lender?) {
      LentEyedropper.stopLendingFrom(lender);
    }
    _activeStrokeOverlay.dispose();
    _frameTurned.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    // A drag in flight moves what the canvas shows (F-195;
    // canvas-follows-block-moves, 유저 2026-09-28 「따라가게」). The picture
    // and the chrome over it hear it for themselves, each in its own
    // TickLayer (`_InteractiveCanvasBuild._followingDragAndRun`); the AREA is
    // rebuilt only for what it hands the panel ([_panelShows]).
    return SlicedValueListenableBuilder<TimelineDragPreview?, Object?>(
      valueListenable: session.dragPreview,
      slice: (preview) => _panelShows(session, preview),
      builder: (context, _) => _buildFollowingSession(session),
    );
  }

  /// The rows [_panelShows] last answered for, and its answer — a drag step
  /// that moves none of them cannot change it (the lookup is cheap, the
  /// answer walks the composite).
  _DragAsShown? _panelRows;
  Object? _panelShown;

  /// What the canvas AREA takes from a drag: the row being drawn on as the
  /// panel is handed it — its display opacity, its colour keys and the pose
  /// the pen draws in ([_InteractiveCanvasBuild.standingOf]) —, in camera
  /// mode the camera's pose the Fit button frames, and the stage planes a
  /// colour window shows (F-620-Q1), which the panel and its swatches wear.
  ///
  /// 🚨canvas-wakes-for-what-it-shows: a block carried under the playhead
  /// changes the PICTURE, which the underlay follows by itself — not these.
  /// Rebuilding the area for it relaid out the whole panel content a step.
  Object? _panelShows(
    EditorSessionManager session,
    TimelineDragPreview? preview,
  ) {
    final rows = _rowsShownBy(session, preview);
    if (rows == _panelRows) {
      return _panelShown;
    }
    _panelRows = rows;
    final isCameraLayerActive = session.camera.isCameraLayerActive;
    final inGap = _InteractiveCanvasBuild.standsInAGap(session);
    final stack = inGap ? null : session.editingCanvas.stack;
    return _panelShown = (
      stack?.activeLayerOpacity,
      stack == null ? null : ByList(stack.activeSourceEffects),
      _InteractiveCanvasBuild.standingOf(
        session,
        inGap: inGap,
        isCameraLayerActive: isCameraLayerActive,
      ).pose,
      isCameraLayerActive ? session.camera.cameraPoseAtCurrentFrame : null,
      session.projectSettings.shownPlanes,
    );
  }

  /// Every row of the open cut and of its track as a drag shows it, in both
  /// forms, the pictures it moves among cels with no row changing (F-330,
  /// [celPixelsOf]), the V row over them — its chain and its burn-in — the
  /// camera the canvas draws and where the open cut stands as the drag lays
  /// it — the fade reads the spans against that
  /// ([Transitions.activeCutPlaceShown]) — equal while the drag changes none
  /// of them (a movie's end, a sound's silhouette on an SE cell, another
  /// track's V row, another cut's rows).
  ///
  /// ⚠️A new reader of the channel on the canvas reads rows by the same two
  /// functions ([timelineDragPreviewLayerFor], [timelineDragPreviewGlobalLayerFor])
  /// or the camera's one answer; one that read something else would need it
  /// here too, or it would go stale between steps.
  static _DragAsShown _rowsShownBy(
    EditorSessionManager session,
    TimelineDragPreview? preview,
  ) {
    final track = session.activeTrack;
    return _DragAsShown([
      for (final row in [
        ...?session.activeCutOrNull?.layers,
        ...track.seLayers,
        track.transitionLayer,
      ]) ...[
        timelineDragPreviewLayerFor(preview, row.id),
        timelineDragPreviewGlobalLayerFor(preview, row.id),
      ],
      timelineDragPreviewTrackRowFor(preview, track.id),
      if (preview case BlockMoveDragPreview(:final picturesMoved))
        picturesMoved,
      // The stage planes a colour window shows (F-620-Q1).
      if (preview case StagePlanesPreview(:final planes)) planes,
      session.camera.activeCutCameraTrack,
      if (session.transitions.activeCutPlaceShown case final place?) ...[
        place.start,
        place.end,
        place.mediaStart,
      ],
    ]);
  }

  Widget _buildFollowingSession(EditorSessionManager session) {
    // The session subscription lives HERE now (HomePage no longer setStates
    // the world), for what the canvas shows of it
    // ([EditorCanvasArea.shownBy]). Committed seeks retarget the editing
    // stack through the _FrameRetargetScope below — deliberately NOT the
    // frame cursor, whose per-move scrub firehose must never rebuild the
    // brush host — and only when the playhead actually changed frames
    // (R13-3).
    return SlicedListenableBuilder<Object>(
      listenable: session,
      slice: () => EditorCanvasArea.shownBy(session),
      builder: (context, _) => _buildFollowingItsChannels(session),
    );
  }

  Widget _buildFollowingItsChannels(EditorSessionManager session) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        // Onion-skin pegs + the per-layer set re-plan the underlay
        // ghosts (P2 → UI-R17 #5).
        session.onionSkin.settings,
        session.onionSkin.layerIds,
        // Opacity drags preview through the editing stack per move (R4 #4)
        // — the canvas is the ONLY session-notify consumer that follows
        // live; everything else waits for the release commit.
        session.opacityVerbs.dragPreview,
        // brushToolState is deliberately NOT here (R18 UI-2): nothing in
        // the area's derivations reads it — only the brush host consumes
        // it, through its own boundary builder below. Merging it here
        // made EVERY tool switch, color notch and slider tick re-derive
        // and re-diff the whole canvas area (the lab's one-jank-per-
        // tool-switch term).
        widget.cameraViewEnabled,
        widget.cameraDimOpacity,
        ?widget.expandedLaneLayerIds,
        // The mark an unnamed drawing's cel number writes (F-489), and the
        // notation its hold word is in (F-735): the letters ride the
        // editing stack, which a pick does not notify.
        AppFrameGridSettings.settings,
        AppLanguageSettings.settings,
        // How a run seen through the camera view lands (F-652-Q2): the
        // camera shot reads it as the canvas builds.
        AppCameraLookSettings.settings,
        // The pasteboard is PROJECT data now (R3b, R28 #9 reversed): its
        // changes arrive through the session subscription above.
      ]),
      builder: (context, _) {
        // Playback swaps only the viewport CONTENT (via the panel's
        // contentOverride), so the panel shell — zoom buttons, panbars —
        // keeps working while playing. Listen to enter/leave ONLY:
        // subscribing this subtree to every playback tick rebuilt the whole
        // panel at fps and caused real frame drops.
        return ValueListenableBuilder<bool>(
          valueListenable: session.playbackRig.playback.isActiveListenable,
          builder: (context, _, _) {
            // #26: a scrub no longer swaps the content. The gap answer is
            // read off the parking when the canvas builds; what builds it
            // mid-gesture is these two flags — the gesture starting and
            // ending, and D6's GAP edge: a drag that started on a cut walks
            // into a gap, and the parking alone is per-move quiet, so the
            // gap↔cut flips arrive through `session.frameScrub.inGap`. A
            // tap's pointer-down park flips neither (the no-flash rule).
            // Two rebuilds per gesture, at most two more per gap; the
            // crossed frames come through the retarget scope, and a
            // crossing into another cut through the session (I-57 ②).
            return ListenableBuilder(
              listenable: Listenable.merge([
                session.frameScrub.active,
                session.frameScrub.inGap,
              ]),
              builder: (context, _) {
                return _FrameRetargetScope(
                  session: session,
                  runPlaysHere: () => _playsOnTheCanvas,
                  turned: _frameTurned,
                  builder: (context, handedDown) {
                    // Derived HERE (not captured above) so a seek-driven
                    // rebuild re-reads them at the new playhead.
                    final isCameraLayerActive = session.camera.isCameraLayerActive;
                    final showCameraOverlay =
                        widget.cameraViewEnabled.value || isCameraLayerActive;
                    return labProbe(
                      'canvasAreaBuild',
                      () =>
                          _InteractiveCanvasBuild(this).buildInteractiveCanvas(
                            session,
                            isCameraLayerActive: isCameraLayerActive,
                            showCameraOverlay: showCameraOverlay,
                            handedDown: handedDown,
                          ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  /// The track stack (multitrack display path): one camera-frame
  /// projection per covered track, following [globalFrame] per move — the
  /// parked contentOverride, the scrub's gap branch (both on the gap
  /// parking) and ALL-CUTS playback (on the clock's global frame, R3a).
  ///
  /// 🚨The camera view is the CROP, and it belongs to PLAYBACK alone (user
  /// 2026-08-11). The parked canvas has always shown the whole canvas with the
  /// camera frame drawn OVER it, and a ruler drag parks per move in a gap
  /// (`scrubGlobalFrame`) — so cropping here made the drag look nothing like
  /// the state it started from. The parked mounts never crop, and the answer
  /// is the same one the eye already had: preview = canvas + overlay,
  /// playback = crop.
  ///
  /// [ofTheRun] is the mount ALL-CUTS playback shows: it follows the run's
  /// clock, answers the camera toggle, and leaves its pictures to the
  /// warmer, repainting as they land. The parked mounts follow the gap
  /// parking and make their own.
  Widget _buildTrackStackView(
    EditorSessionManager session,
    CanvasViewport viewport, {
    bool ofTheRun = false,
  }) => _trackStack(session, viewport, (
    globalFrame: ofTheRun
        ? session.playbackRig.playback.globalFrameIndexListenable
        : session.editingSession.gapParkingListenable,
    positionsOf: session.rowSpans.trackStackContributionsAt,
    cameraView: ofTheRun && widget.cameraViewEnabled.value,
    run: ofTheRun ? (frameIsThere: session.playbackRig.frameIsThere) : null,
    stands: (
      canvas: session.playheadCursors.canvas,
      stand: () => session.playheadCursors.stand,
      carried: () => session.playheadIsCarried,
    ),
    key: const ValueKey<String>('canvas-track-stack-view'),
  ));

  /// The editing canvas's O.L partner: [partners] held at [standing], laid
  /// OVER the live cut on its screen ([CanvasTrackStackView.shownOver]) and
  /// seen through the camera when the live cut is.
  static _TrackStackMount _olPartnerMount(
    int standing,
    List<TrackStackContribution> partners, {
    required bool throughCamera,
  }) => (
    globalFrame: AlwaysStoppedAnimation<int?>(standing),
    positionsOf: (_) => partners,
    cameraView: throughCamera,
    run: null,
    stands: null,
    key: const ValueKey<String>('canvas-ol-partner'),
  );

  /// The track stack a mount shows, under its own tick.
  ///
  /// 🚨canvas-stack-relays-the-panel-per-scrub-crossing (I-22 계측, 09-28):
  /// the view rebuilds itself as the frame it follows crosses into another
  /// cut (a run's clock; a scrub's parking did too until I-57 ②), and bare
  /// under the panel content's LayoutBuilder every such rebuild relaid out
  /// and repainted the whole panel content. Its own TickLayer takes that
  /// scope — every mount hands it the panel's size (a Positioned.fill, a
  /// StackFit.expand).
  Widget _trackStack(
    EditorSessionManager session,
    CanvasViewport viewport,
    _TrackStackMount mount,
  ) => TickLayer(child: _trackStackOf(session, viewport, mount));

  /// The one construction every mount of the track stack shares — and the
  /// O.L partner laid on the live cut's screen ([_cutFadeOver]).
  CanvasTrackStackView _trackStackOf(
    EditorSessionManager session,
    CanvasViewport viewport,
    _TrackStackMount mount,
  ) {
    final project = session.repository.requireProject();
    final planes = session.projectSettings.shownPlanes;
    return CanvasTrackStackView(
      key: mount.key,
      globalFrame: mount.globalFrame,
      positionsOf: mount.positionsOf,
      stackOf: session.editingCanvas.playedStackAt,
      pictures: (
        landings: session.playbackRig.prerenderScheduler.landings,
        pictures: session.playbackRig.framePictures,
      ),
      cameraFrameSize: session.camera.cameraFrameSize,
      cameraViewEnabled: mount.cameraView,
      cameraPoseOf: session.camera.cameraPoseForCut,
      cameraLanding: session.camera.shotLanding,
      run: mount.run,
      stands: mount.stands,
      viewport: viewport,
      background: session.playbackRig.paperShown,
      backdropArgb: planes.backdrop.argb,
      backdropNone: planes.backdrop.none,
      pasteboardArgb: planes.pasteboard.argb,
      pasteboardNone: planes.pasteboard.none,
      pasteboardReach: project.pasteboardReach,
    );
  }

  // `_wrapInCutPose` went with the V row's transform: nothing poses a whole cut
  // on the editing canvas any more, so its content, gizmos and overlays all
  // draw straight in the layer's own canvas space.

  /// R26 #35: WHY the paint press did nothing — a drawing row simply has
  /// no cel at this frame; a hidden one has it out of sight; every other
  /// section cannot hold artwork at all. One shared message table, so the
  /// wording stays consistent wherever this refusal is reused.
  String _drawRefusalFor(EditorSessionManager session) {
    final strings = AppStrings.of(
      session.languageSettings.value.programLanguage,
    );
    // Standing on a PROPERTY LANE (user, 2026-08-08): the row you are on
    // is not a drawing surface, whatever the layer under it could take.
    // The layer-not-drawable wording is reused deliberately — the user
    // asked for that notice, and it is the true one: this row does not
    // accept strokes.
    if (!_rowAcceptsStrokes(session.standing.currentRowListenable.value)) {
      return strings.noticeLayerNotDrawable;
    }
    // R27 #16: the question is whether THIS LAYER takes strokes, not
    // which section it sits in — the CAM section is no longer uniformly
    // undrawable in the user's model, so the refusal names the layer.
    // F-242: and the answer is the stroke target's own, reason and all.
    // A media-REFERENCE layer's stroke rasterizes it ([_strokeNeedsCel]);
    // what else its pixels refuse says so as before.
    return switch (session.editingCanvas.activeRowStrokeRefusal) {
      StrokeRefusal.notDrawable ||
      StrokeRefusal.rasterizesFirst => strings.noticeLayerNotDrawable,
      StrokeRefusal.hidden => strings.noticeLayerHidden,
      null => strings.noticeNoFrameHere,
    };
  }

  /// Whether the row the frame-axis verbs are on can take a stroke.
  ///
  /// A LANE cannot. Standing on a property used to keep drawing available
  /// on the layer beneath, which is the fudge the user retired: you stand
  /// in exactly one place, and if that place is `Blur ▸ Radius` then the
  /// brush has nothing to write on.
  static bool _rowAcceptsStrokes(TimelineRowAddress? row) =>
      row is! LaneRowAddress;

  /// Whether the row you stand on takes a stroke — H19's ROW question, the
  /// one a press and every pixel verb ask: not a property lane
  /// ([_rowAcceptsStrokes]), and a layer the stroke target's own gates let
  /// draw (`EditingCanvas.activeRowStrokeRefusal`).
  ///
  /// 🗣️F-223 (유저 2026-09-28): 「카메라 레이어에 서있을때 변형툴쓰면
  /// 콘티그림?이 옮겨짐. 그림이 없으면 아무것도 안하는 로직인건데.」 The
  /// camera row shows the first drawn row's cel so there is artwork to frame
  /// (`Camera.cameraBackdropSelection`) — a cel it SHOWS, not one it stands
  /// on — and this used to ask only 「is it a lane」, so the pixel verbs
  /// took the borrowed cel for the row's own.
  static bool _standingRowTakesStrokes(EditorSessionManager session) =>
      _rowAcceptsStrokes(session.standing.currentRowListenable.value) &&
      session.editingCanvas.activeRowStrokeRefusal == null;

  /// Whether the row you stand on is a DRAWING SURFACE at all: not a
  /// property lane, and a layer whose kind takes strokes — the rows
  /// [_drawRefusalFor] does not call undrawable. A HIDDEN row is one: it
  /// takes no stroke while its eye is off, and is still the tool's.
  ///
  /// 🗣️F-285 (유저 2026-10-17): 「카메라 레이어에선 그냥 기본커서로. 이런식으로
  /// 도구가 연관이 없는 곳에선 기본커서. 트랜스폼fx든 뭐 그런거 전부」 — on any
  /// other row a marking tool wears no cursor of its own.
  static bool _standingRowIsDrawn(EditorSessionManager session) =>
      _rowAcceptsStrokes(session.standing.currentRowListenable.value) &&
      session.editingCanvas.activeRowStrokeRefusal !=
          StrokeRefusal.notDrawable;

  void _noteCanvasProbe(
    EditorSessionManager session,
    bool inGap,
    ({
      double activeLayerOpacity,
      List<ResolvedLayerEffect> activeSourceEffects,
      List<CompositeNode<CanvasStackRow>> nodes,
    })
    layerStack,
  ) {
    if (InputInspector.visible.value) {
      // The FRAME leads, and it is not decoration: without it "no new line"
      // reads two ways — the four answers were the same, or this build never
      // ran at all — and those point at opposite halves of the app. With the
      // playhead in the string every move prints exactly once, so silence
      // means the build did not happen and nothing else.
      final probe =
          'canvas f=${session.editingGlobalFrame}'
          ' gap=$inGap'
          ' cut=${session.activeCutOrNull?.id.value ?? '-'}'
          ' nodes=${layerStack.nodes.length}'
          ' paper=${!inGap}';
      if (probe != _lastCanvasProbe) {
        _lastCanvasProbe = probe;
        InputInspector.note(probe);
      }
    }
  }

  void _dragBrushSize(double upwardDelta, {required bool snap}) {
    final start = _brushSizeDragStartSize;
    if (start == null) {
      return;
    }
    var next = start * math.pow(2, upwardDelta / 120).toDouble();
    if (snap) {
      // 🗣️F-391 (유저 2026-10-17): 「브러시 크기 스냅은 … 툴 사이즈 패널을
      // 바탕으로」 — the rack the size bar's ± step through (F-325).
      next = AppInput.snapToList(next, AppInput.settings.value.toolSizes);
    }
    widget.onBrushToolStateChanged?.call(
      widget.brushToolState.value.withActiveSize(
        // On the numbers the size bar writes, as the bar holds them (F-488).
        BrushValueBars.heldSize(next),
      ),
    );
  }

  /// What a run puts over whatever draws it ([PlaybackRunLayer]): the press
  /// that stops it, the bar — and the streamer the ADR scribe rides on the
  /// picture (REC1-E). The clock's ticker is the workspace's
  /// (`PlaybackClockMount`), whatever lies on the floor.
  ///
  /// 🚨ONE OF IT, IN ONE PLACE, for every run — the canvas, the composite
  /// view and the track stack alike. A run can change what draws it under
  /// itself (the camera view turned on or off), and a layer for each would
  /// mount the next before the last was let go.
  Widget _runLayer(EditorSessionManager session) => PlaybackRunLayer(
    controller: session.playbackRig.playback,
    prerenderProgress: session.playbackRig.prerenderScheduler.progress,
    child: RecordingStreamerOverlay(session: session),
  );

  bool _pressNeedsCel(CanvasTool tool, EditorSessionManager session) {
    if (!canvasToolMarksCel(tool)) {
      return false;
    }
    return _strokeNeedsCel(session);
  }

  /// A STROKE with no cel under it: make the block if the toggle and the row
  /// allow it, otherwise say why at the cursor.
  ///
  /// The press asks this once its tool turned out to mark. 확정's 재입력
  /// asks it directly — it IS a stroke, whichever tool is up, so the door
  /// it takes on an empty cell is the stroke's (confirm-button).
  bool _strokeNeedsCel(EditorSessionManager session) {
    // 🚨F-196: the ROW first. `beginAutoFrameForStroke` asks the toggle and
    // the LAYER, never the row you stand on, so a press on a lane's empty
    // frame made a block on the layer beneath it and then drew into it —
    // the stroke the lane refuses. F-242: nor does it ask the eye, so a
    // hidden row's empty frame got a block no stroke could draw into.
    if (_standingRowTakesStrokes(session) &&
        session.autoFrame.beginAutoFrameForStroke()) {
      return true;
    }
    if (_standingRowRasterizesFirst(session) case final reference?) {
      unawaited(_askThenRasterize(session, reference));
      return false;
    }
    cursorNotices.show(_drawRefusalFor(session));
    return false;
  }

  /// The REFERENCE row you stand on when a stroke rasterizes it first
  /// ([StrokeRefusal.rasterizesFirst]) — asked first ([_askThenRasterize]),
  /// then its press the reference header's own (`rasterizeReferenceRows`),
  /// behind the wait window, one undo step, and the stroke drawn by the next
  /// press. Null on any other row, and on a property lane of it.
  ///
  /// 🗣️I-205 ④ (유저 2026-12-09 「참조레이어도 브러시같은거 사용시 자동
  /// 래스터라이즈? 클튜처럼」) and its Q2 (「애초에 펜 댈때 바로
  /// 안그려져도됨」): the press ends at the rasterize, as a press on an
  /// empty cell ends at its block where nothing makes one.
  /// ↩️🗣️F-699 (유저 2026-12-12): 「바로 래스터라이즈하는데 참조된
  /// 상태입니다. 래스터라이즈하겠습니까? 라고 띄우고」 — the press rasterized
  /// at once (853eb094c); it asks now, and only a yes rasterizes.
  static Layer? _standingRowRasterizesFirst(EditorSessionManager session) =>
      _rowAcceptsStrokes(session.standing.currentRowListenable.value) &&
          session.editingCanvas.activeRowStrokeRefusal ==
              StrokeRefusal.rasterizesFirst
      ? session.activeLayer
      : null;

  /// Asks whether [reference] — the row a stroke was pressed on — is to be
  /// rasterized, and rasterizes it on a yes alone (🗣️F-699). Any other
  /// answer leaves the row a reference and the press ends where it is.
  Future<void> _askThenRasterize(
    EditorSessionManager session,
    Layer reference,
  ) async {
    final strings = AppText.strings;
    final yes = await askConfirm(
      context,
      ConfirmQuestion(
        keys: (
          window: const ValueKey<String>('reference-stroke-rasterize-ask'),
          decline: const ValueKey<String>('reference-stroke-rasterize-no'),
          accept: const ValueKey<String>('reference-stroke-rasterize-yes'),
        ),
        title: reference.name,
        message: strings.referenceStrokeRasterizeAsk,
      ),
      accept: ConfirmChoice(strings.guideRasterize),
    );
    if (yes != true || !mounted) {
      return;
    }
    await rasterizeReferenceRows(context, session, [reference]);
  }

  /// Where a value of [layer]'s OWN pose shows on the canvas, and back —
  /// through the placement of the folders above it
  /// ([FrameVerbs.layerParentPlacement]); an unfoldered row's parent is the
  /// canvas itself, and its values pass straight through.
  ///
  /// 🚨The layer's box below edits that own pose, so each of its grabs
  /// stands where the parent shows its value and each drag comes back
  /// through the parent: a row in a folder moved right by 200 had its
  /// crosshair 200 to the left of its picture, and under a 2× folder a drag
  /// moved the picture twice as far as the pointer (measured 2026-09-25).
  _ShownSpace _parentSpaceOf(EditorSessionManager session, Layer layer) =>
      _shownThrough(session.frameVerbs.layerParentPlacement(layer.id));

  static _ShownSpace _shownThrough(LayerPlacement? placement) {
    if (placement == null) {
      return (placement: null, toCanvas: (p) => p, fromCanvas: (p) => p);
    }
    final back = canvasToArtwork(placement);
    return (
      placement: placement,
      toCanvas: placement.apply,
      fromCanvas: (p) => back?.apply(p) ?? p,
    );
  }

  /// Where a value of [layer]'s POSITION shows on the canvas, and back: an
  /// SE row's through the shot it lies in (I-67-Q1), any other row's
  /// through the folders above it ([_parentSpaceOf]) — its box's grabs and
  /// its path's points alike.
  _ShownSpace _positionSpaceOf(EditorSessionManager session, Layer layer) =>
      layer.kind == LayerKind.se
      ? _shownThrough(_shotAtThePlayhead(session))
      : _parentSpaceOf(session, layer);

  /// Where the active cut's SHOT lies on the canvas at the playhead — the
  /// space an SE row's position is in (I-67-Q1).
  static LayerPlacement _shotAtThePlayhead(EditorSessionManager session) =>
      session.seEntries.shotForCutFrame(
        session.requireActiveCut,
        session.currentFrameIndex,
      );

  /// Where a point of [layer]'s own picture shows on the canvas: its own
  /// placement at the playhead — its pose about its anchor
  /// ([placementOf]) — under where its position shows ([_positionSpaceOf]).
  LayerPlacement _picturePlacementOf(
    EditorSessionManager session,
    Layer layer,
    CanvasSize canvasSize,
  ) {
    final at = session.laneVerbs.laneValueSourceAt(
      _shownRow(session, layer),
      session.currentFrameIndex,
    );
    final own = placementOf((
      pose: session.layerPoseAtFrame(at.layer, at.frame),
      anchorPoint: session.layerAnchorPointAtFrame(at.layer, at.frame),
    ), canvasSize);
    return _positionSpaceOf(session, layer).placement?.compose(own) ?? own;
  }

  /// Where a value of [layer]'s lane [laneId] — one whose keys walk a
  /// path — shows on the canvas, and back: a position where the row's
  /// position shows ([_positionSpaceOf]); an anchor point on the row's
  /// picture as it stands now ([_picturePlacementOf]), where After Effects
  /// draws an anchor's path in the layer panel — on the layer's own
  /// picture (anchor-walks-a-path-Q1 A, 유저 2026-10-13 「A로 가자」: 「그
  /// 행의 그림 위에 — 그림과 같이 움직인다」). The anchor where it stands now
  /// lands on the position, so the cross is always on its path. A reference
  /// fx's and an effect's, where their box shows them ([_referenceSpaceOf],
  /// [_effectSpaceOf]).
  _ShownSpace _pathSpaceOf(
    EditorSessionManager session,
    Layer layer,
    String laneId,
    CanvasSize canvasSize,
  ) => parseEffectLaneId(laneId) != null
      ? _effectSpaceOf(session, layer.id)
      : laneIsReference(laneId)
      ? _referenceSpaceOf(session, layer.id)
      : transformPropertyOfLaneId(laneId) == TransformPropertyId.anchorPoint
      ? _shownThrough(_picturePlacementOf(session, layer, canvasSize))
      : _positionSpaceOf(session, layer);

  /// Where the file reference row [rowId] shows stands its picture.
  static _ShownSpace _referenceSpaceOf(
    EditorSessionManager session,
    LayerId rowId,
  ) => _shownThrough(session.frameVerbs.layerReferenceSpace(rowId));

  /// Where the paper of row [rowId] is laid — what an effect of it stands
  /// its picture, its shape and its points on.
  static _ShownSpace _effectSpaceOf(
    EditorSessionManager session,
    LayerId rowId,
  ) => _shownThrough(session.frameVerbs.layerCanvasPoseSample(rowId));

  /// [layer] as the canvas shows it — the drag in flight on it, if one is
  /// (F-195, canvas-follows-block-moves), so a handle stands where the
  /// picture is, not where the release will have put it.
  static Layer _shownRow(EditorSessionManager session, Layer layer) =>
      timelineDragPreviewLayerFor(session.dragPreview.value, layer.id) ??
      layer;

  /// The paths of the active row the canvas shows — of every lane the one
  /// stood on says ([_HostFrame.pathLanes]) — as [_rowPathOf] finds each.
  List<_RowPath> _rowPaths(_HostFrame frame, CanvasSize canvasSize) {
    final lanes = frame.pathLanes;
    _pathsKept.removeWhere((laneId, _) => !lanes.contains(laneId));
    return [
      for (final laneId in lanes)
        ?_rowPathOf(frame.session, frame.activeLayer!, laneId, canvasSize),
    ];
  }

  /// The path [layer]'s lane [laneId] walks ([CameraPath.ofLane]) — of the
  /// row as the canvas shows it and where its values come from
  /// ([LaneVerbs.laneValueSourceAt]: a track-SE row's is the track's), that
  /// lane's frames running ahead of the cut's by as much as the row's do
  /// ([EditorSessionManager.rowAxisOffset]), and called as the ruler over
  /// the row stood on counts them: the film's on the storyboard, the cut's
  /// on the timeline ([WorkingPanel]). Null for a lane that walks none.
  _RowPath? _rowPathOf(
    EditorSessionManager session,
    Layer layer,
    String laneId,
    CanvasSize canvasSize,
  ) {
    final source = session.laneVerbs.laneValueSourceAt(
      _shownRow(session, layer),
      session.currentFrameIndex,
    );
    final kept = transformKeysOfLane(source.layer, laneId);
    final property = kept == null ? null : transformPropertyOfLaneId(kept.lane);
    final lane = property == null
        ? null
        : transformPathLaneOf(kept!.keys, property);
    if (lane == null) {
      return null;
    }
    final axisOffset = session.rowAxisOffset(layer.id);
    final counted = switch (session.workingPanel) {
      WorkingPanel.timeline => 0,
      WorkingPanel.storyboard => axisOffset,
    };
    final halves = property == TransformPropertyId.position
        ? kept!.keys.halves
        : null;
    final path = halves == null
        ? _pathKept(
            laneId,
            (lane, null),
            (axisOffset, counted),
            () => CameraPath.ofLane(
              lane,
              axisOffset: axisOffset,
              counted: counted,
            ),
          )
        : _pathKept(
            laneId,
            (halves.x, halves.y),
            (axisOffset, counted),
            () => CameraPath.ofHalves(
              halves,
              rest: session.positionAtRest(layer),
              axisOffset: axisOffset,
              counted: counted,
            ),
          );
    return path == null
        ? null
        : (
            laneId: laneId,
            path: path,
            shown: (
              property: property!,
              lane: lane,
              axisOffset: axisOffset,
              space: _pathSpaceOf(session, layer, laneId, canvasSize),
              landing: _landingsOn(session, layer.id, laneId),
            ),
          );
  }

  /// The path shown as [laneId], walked by the keys of [lanes] — a lane, or
  /// the two halves of a position told apart — as [built] builds it: again
  /// only for other keys, or other [frames] of theirs. Its points between
  /// keys are read as the canvas asks for them, and kept while it asks again
  /// at every step of a scrub.
  CameraPath? _pathKept(
    String laneId,
    (PropertyTrack<Object?>, PropertyTrack<Object?>?) lanes,
    (int axisOffset, int counted) frames,
    CameraPath? Function() built,
  ) {
    if (_pathsKept[laneId] case (
      lanes: final kept,
      frames: final keptFrames,
      :final path,
    ) when identical(kept.$1, lanes.$1) &&
        identical(kept.$2, lanes.$2) &&
        keptFrames == frames) {
      return path;
    }
    final path = built();
    _pathsKept[laneId] = (lanes: lanes, frames: frames, path: path);
    return path;
  }

  /// [_pathKept]'s, by lane — of the lanes shown now alone ([_rowPaths]).
  final Map<
    String,
    ({
      (PropertyTrack<Object?>, PropertyTrack<Object?>?) lanes,
      (int axisOffset, int counted) frames,
      CameraPath? path,
    })
  >
  _pathsKept = {};

  /// How a handle's drag lands on lane [laneId] of row [rowId]: on an
  /// effect's own keys, or on a transform's — the row's or its reference
  /// fx's ([_handleLandings]).
  _LaneLanding _landingsOn(
    EditorSessionManager session,
    LayerId rowId,
    String laneId,
  ) => parseEffectLaneId(laneId) != null
      ? _effectLandings(session, rowId, laneId)
      : <T>(editOf, {required description}) => _handleLandings<T>(
          session,
          rowId,
          editOf,
          description: description,
          reference: laneIsReference(laneId),
        );

  /// A canvas handle's ONE edit, landed two ways (F-195): shown while the
  /// handle moves, written when it lets go — and dropped when it is
  /// cancelled, through the box's [RowTransformBox.onCancelled]
  /// (`endLaneEditPreview`).
  ///
  /// ⛔[editOf] is the SAME edit for both landings — the release keeps what
  /// the drag showed because it is the drag's own computation, not a second
  /// one that happens to agree.
  ///
  /// [reference]: the edit is of the row's REFERENCE FX (F-374) — the
  /// transform's lanes in their other home, keyed the same way.
  RowBoxLanding<T> _handleLandings<T>(
    EditorSessionManager session,
    LayerId layerId,
    _TrackEdit Function(T value) editOf, {
    required String description,
    bool reference = false,
  }) {
    final verbs = session.laneVerbs;
    return reference
        ? _landedThrough(
            editOf,
            preview: (edit) =>
                verbs.previewReferenceFxAtPlayhead(layerId, edit),
            write: (edit) => verbs.editReferenceFxAtPlayhead(
              layerId,
              edit,
              description: description,
            ),
          )
        : _landedThrough(
            editOf,
            preview: (edit) =>
                verbs.previewLayerTransformAtPlayhead(layerId, edit),
            write: (edit) => verbs.editLayerTransformAtPlayhead(
              layerId,
              edit,
              description: description,
            ),
          );
  }

  /// [editOf]'s ONE edit of a value a handle drags ([_handleLandings]):
  /// [preview]ed while the handle moves, [write]n when it lets go.
  static RowBoxLanding<T> _landedThrough<T>(
    _TrackEdit Function(T value) editOf, {
    required void Function(_TrackEdit edit) preview,
    required void Function(_TrackEdit edit) write,
  }) => (
    changed: (value) => preview(editOf(value)),
    committed: (value) => write(editOf(value)),
  );

  /// The edits a box's grabs make of the track they drive — ONE key at the
  /// playhead on the one lane the grab is about (R5 #10) — for every box
  /// alike: a row's, a reference's, an effect's and the camera's.
  static _TrackEdit _movedTo(CanvasPoint position) =>
      (track, frameIndex) => transformTrackWithPositionDragged(
        track,
        frameIndex: frameIndex,
        position: position,
      );

  static _TrackEdit _scaledTo(CanvasPoint scale) =>
      (track, frameIndex) => transformTrackWithScaleDragged(
        track,
        frameIndex: frameIndex,
        scale: scale,
      );

  static _TrackEdit _turnedTo(double degrees) =>
      (track, frameIndex) => transformTrackWithRotationDragged(
        track,
        frameIndex: frameIndex,
        rotationDegrees: degrees,
      );

  static _TrackEdit _anchoredAt(CanvasPoint anchorPoint) =>
      (track, frameIndex) => transformTrackWithAnchorDragged(
        track,
        frameIndex: frameIndex,
        anchorPoint: anchorPoint,
      );

  /// The active row's transform fx box (F-222 ②): the inside moves its
  /// position, a corner scales it, outside on stage turns it, and the cross
  /// places its anchor point — as much of that as the standing lane
  /// declares (R5 #10: the box for position, scale and rotation, the cross
  /// for the anchor).
  ///
  /// ONE box for every row a transform fx poses — a layer's picture and an
  /// SE row's name tag alike; [picture] is all that differs
  /// ([_layerPicture], [_sePicture]).
  ///
  /// 🗣️F-387 (유저 2026-10-19): 「일반 그림 레이어에서는 트랜스폼fx의 헤더에
  /// 서면 변형도구 ui 그대로써서 회전같은거 가능한데 se의 트랜스폼fx는
  /// 그런게안됨. 그런 관련 로직 사본만든거같은데 법 통일. 같은 fx인데
  /// 다른건 말이안됨」. ↩️An SE row's box was a second one that only moved.
  ///
  /// ONE key at the playhead per drag (AE rule, one undo) — on the row the
  /// project holds, at the playhead on its own axis. ⚠️Not on the active
  /// layer as found: a track-SE row's is its cut-local clone, and writing
  /// that back erased the keys of earlier cuts (F-102).
  Widget _layerBox(
    _HostFrame frame,
    CanvasViewport viewport,
    CanvasSize canvasSize, {
    required _RowPicture picture,
  }) {
    final session = frame.session;
    final activeLayer = frame.activeLayer!;
    // The handles stand where the row's value IS: for a track-SE row that is
    // the track's row at the global frame, not the cut's clone (F-102).
    final at = session.laneVerbs.laneValueSourceAt(
      _shownRow(session, activeLayer),
      session.currentFrameIndex,
    );
    final own = session.layerPoseAtFrame(at.layer, at.frame);
    final anchorPoint = session.layerAnchorPointAtFrame(at.layer, at.frame);
    final parent = _positionSpaceOf(session, activeLayer);
    // The box draws the row as the canvas SHOWS it — its own pose where
    // its position shows ([_positionSpaceOf]: under the folders', or an SE
    // row's shot) — and turns and scales about the row's anchor where that
    // shows. The scale and the turn it stands on are the ROW'S OWN: a
    // handle scales by a ratio and outside turns by an angle, and what
    // comes back is the value the lane keys.
    //
    // ↩️It stood on the parent's zoom times the row's and the parent's turn
    // plus the row's, and each landing took the parent's back off — a
    // second fold of the folders beside the plan's, which only a parent
    // that is a similarity has a zoom and a turn to give.
    //
    // The TURN is measured in the parent's space
    // ([RowTransformBox.turnSpace]): the row's rotation lives there, and a
    // folder may stretch or flip now.
    final pose = own.copyWith(center: parent.toCanvas(own.center));
    final name = activeLayer.name;
    final box = frame.boxGrabbable;
    final shown = _picturePlacementOf(session, activeLayer, canvasSize);
    // 🗣️F-387 (유저 2026-10-17): 「그림이나 소재 … 가 없을때 변형에 서면
    // 움직여지는데 기준점은 움직이는게 안보인다던가 하는 문제 해결. 위치
    // 변형하듯 무언가 변형되는 박스를 임시로 만들어서 조작중임을 표시하도록」
    // — a row that shows nothing has its box drawn under the cross alone
    // too: the anchor's drag moves it as it moves a picture.
    final drawn = picture.drawn;
    return RowTransformBox(
      // The box frames the row's PICTURE (the user chose that on the
      // mockup: 「레이어 그림의 바운드에 걸리는게 알기쉬울거같기도하고?
      // 그렇게하자」) — and a row with nothing to show frames the whole of
      // the space it is posed in, the transform tool's own rule for a
      // picture with nothing in it.
      corners: box || drawn == null
          ? placedCorners(shown, drawn ?? picture.space)
          : const [],
      pose: pose,
      pasteboard: session.pasteboardOf(canvasSize),
      viewport: viewport,
      onCancelled: session.laneVerbs.endLaneEditPreview,
      move: box
          ? _handleLandings<CanvasPoint>(
              session,
              activeLayer.id,
              (dropped) => _movedTo(parent.fromCanvas(dropped)),
              description: 'Move $name',
            )
          : null,
      scale: box
          ? RowBoxTwoScales(
              _handleLandings<CanvasPoint>(
                session,
                activeLayer.id,
                _scaledTo,
                description: 'Scale $name',
              ),
            )
          : null,
      turnSpace: parent.fromCanvas,
      turn: box
          ? _handleLandings<double>(
              session,
              activeLayer.id,
              _turnedTo,
              description: 'Rotate $name',
            )
          : null,
      // 🗣️F-222-box-Q3 (유저 2026-10-01, chat — replacing the board's 「그림은
      // 가만히」): 「레이어 상자 십자가는 앵커포인트로서 작동하게, 즉 각자
      // 대응하는 ui로직이됨. 그래서 그림은 가만히라기보다 지금 로직
      // 그대로이고 앵커포인트위치를 십자가로 조정하도록」 — a drag keys the
      // anchor point alone, and the picture moves as scrubbing its value does.
      // 🗣️And it is After Effects' (same day): 「ae랑 똑같으면 문제없어.
      // 애초에 트랜스폼 fx는 똑같도록하는게 목표」. AE draws the anchor where
      // it LANDS — the position, the centre the layer turns and scales about
      // — so the cross stands there, never apart from the box's pivot, and
      // stays with the position while the drag moves the picture under it.
      crosses: [
        if (frame.crossGrabbable)
          (
            at: pose.center,
            value: parent.toCanvas(anchorPoint),
            landing: _handleLandings<CanvasPoint>(
              session,
              activeLayer.id,
              (dropped) => _anchoredAt(parent.fromCanvas(dropped)),
              description: 'Anchor $name',
            ),
          ),
      ],
      tangents: _rowPathTangents(frame, canvasSize),
    );
  }

  /// A REFERENCE row's box (I-68): where the file it shows stands. The
  /// inside moves it, a corner or an edge's middle scales it, outside on
  /// stage turns it — the layer's box's grabs — and what each writes is the
  /// row's reference fx (유저 2026-10-10 「참조 행에서 이동(변형) 도구로 끌면
  /// 참조 fx 의 값이 바뀐다」): ONE key at the playhead, as the layer's box
  /// writes its transform's (F-374 — 「지금 움직여도 키 안생긴다거나 … 싹
  /// 통일」). It frames the PICTURE — its own corners where the fx stands
  /// them at the playhead, under the row's transform and its folders, where
  /// the canvas shows it.
  Widget _referenceBox(
    _HostFrame frame,
    CanvasViewport viewport,
    CanvasSize canvasSize,
  ) {
    final session = frame.session;
    final row = _shownRow(session, frame.activeLayer!);
    final reference = row.mediaReference!;
    final pose = reference.poseAt(session.currentFrameIndex);
    final space = _referenceSpaceOf(session, row.id);
    final name = row.name;
    return RowTransformBox(
      corners: _referenceBoxCorners(
        pose,
        reference.pictureSize,
        space.toCanvas,
      ),
      pose: pose.copyWith(center: space.toCanvas(pose.center)),
      pasteboard: session.pasteboardOf(canvasSize),
      viewport: viewport,
      onCancelled: session.laneVerbs.endLaneEditPreview,
      move: _handleLandings<CanvasPoint>(
        session,
        row.id,
        (dropped) => _movedTo(space.fromCanvas(dropped)),
        description: 'Move $name reference',
        reference: true,
      ),
      scale: RowBoxTwoScales(
        _handleLandings<CanvasPoint>(
          session,
          row.id,
          _scaledTo,
          description: 'Scale $name reference',
          reference: true,
        ),
      ),
      turnSpace: space.fromCanvas,
      turn: _handleLandings<double>(
        session,
        row.id,
        _turnedTo,
        description: 'Rotate $name reference',
        reference: true,
      ),
      tangents: _rowPathTangents(frame, canvasSize),
    );
  }

  /// The box an effect declares while the lane [_HostFrame.effectBoxLane]
  /// names is stood on ([effectBoxedOn]) — over the picture it draws
  /// ([_effectPictureBox]), a mask's shape ([_maskBox]), a mesh's handles
  /// ([_meshBox]) or the marks its values are touched by ([_effectMarksBox])
  /// — on the row whose value the lanes show: a track-SE row's at the global
  /// frame
  /// (F-102). Each grab writes ONE key at the playhead, one undo, through
  /// the lane's own keys ([LaneVerbs.editEffectKeysAtPlayhead]), as the
  /// row's box writes its transform's.
  Widget _effectBox(
    _HostFrame frame,
    CanvasViewport viewport,
    CanvasSize canvasSize,
  ) {
    final session = frame.session;
    final at = session.laneVerbs.laneValueSourceAt(
      _shownRow(session, frame.activeLayer!),
      session.currentFrameIndex,
    );
    final row = at.layer;
    final boxed = effectBoxedOn(row.effects, frame.effectBoxLane);
    if (boxed == null) {
      return const SizedBox.shrink();
    }
    final view = (
      frame: frame,
      viewport: viewport,
      canvasSize: canvasSize,
      space: _effectSpaceOf(session, row.id),
      name: '${row.name} ${boxed.effect.label}',
    );
    final whole = _wholeEffectLandings(session, row.id, boxed.effect.id);
    final resolved = sampleLayerEffectAt(
      boxed.effect,
      frameIndex: at.frame,
      blocks: row.fxBlocks,
      worn: (owner: row.id, wearer: row.id),
    );
    if (resolved.drawn != null) {
      return _maskBox(view, landing: whole, mask: resolved);
    }
    if (resolved.kind == EffectKind.meshWarp) {
      return _meshBox(view, landing: whole, mesh: resolved);
    }
    return boxed.effect.kind.drawsItsOwnPicture
        ? _effectPictureBox(
            view,
            row: row,
            number: resolved,
            landing: _effectLandings(
              session,
              row.id,
              effectLaneId(
                boxed.effect.id,
                boxed.lane ?? effectStandLanes.first,
              ),
            ),
          )
        : _effectMarksBox(
            view,
            whole: whole,
            row: row.id,
            boxed: boxed,
            resolved: resolved,
          );
  }

  /// What a handle's drag makes of the keys of effect lane [laneId] of row
  /// [layerId]: shown while it moves, written once it lets go
  /// ([_landedThrough]).
  _LaneLanding _effectLandings(
    EditorSessionManager session,
    LayerId layerId,
    String laneId,
  ) {
    final verbs = session.laneVerbs;
    return <T>(editOf, {required description}) => _landedThrough<T>(
      editOf,
      preview: (edit) =>
          verbs.previewEffectKeysAtPlayhead(layerId, laneId, edit),
      write: (edit) => verbs.editEffectKeysAtPlayhead(
        layerId,
        laneId,
        edit,
        description: description,
      ),
    );
  }

  /// The box of an effect that draws its own picture — a cel number's
  /// letters (F-477) — while its header or where it stands is stood on
  /// ([effectBoxedOn]): the inside moves the letters, a corner or an edge's
  /// middle scales them, as a row's box moves and scales its picture; no
  /// turn, the effect keys none (I-65-Q2 「위치/비율 두개 키」). What each
  /// writes is where the effect stands. It frames the letters where the
  /// canvas shows them: on the row's paper, laid where the row is — and
  /// nothing over a drawing the number writes nothing on ([celNumberWriting]).
  Widget _effectPictureBox(
    _EffectView view, {
    required Layer row,
    required ResolvedLayerEffect number,
    required _LaneLanding landing,
  }) {
    final (:frame, :viewport, :canvasSize, :space, :name) = view;
    final session = frame.session;
    final writing = celNumberWriting(row: row, drawing: session.selectedFrame);
    if (writing == null) {
      return const SizedBox.shrink();
    }
    final letters = celNumberLettersOf(
      number,
      writing: writing,
      paper: canvasSize,
    );
    final stand = effectStandPose(number.stand!, canvasSize);
    final box = celNumberBox(letters);
    return RowTransformBox(
      corners: [
        for (final corner in [
          box.topLeft,
          box.topRight,
          box.bottomRight,
          box.bottomLeft,
        ])
          space.toCanvas(CanvasPoint(x: corner.dx, y: corner.dy)),
      ],
      pose: stand.copyWith(center: space.toCanvas(stand.center)),
      pasteboard: session.pasteboardOf(canvasSize),
      viewport: viewport,
      onCancelled: session.laneVerbs.endLaneEditPreview,
      move: landing<CanvasPoint>(
        (dropped) => _movedTo(space.fromCanvas(dropped)),
        description: 'Move $name',
      ),
      scale: RowBoxTwoScales(
        landing<CanvasPoint>(_scaledTo, description: 'Scale $name'),
      ),
      tangents: _rowPathTangents(frame, canvasSize),
    );
  }

  /// The box of a MASK (fx-masks-and-mattes), about its shape where the
  /// canvas shows it, on the row laid where it is: the inside and the cross
  /// move it, a corner or an edge's middle sizes it, outside on stage turns
  /// it — the transform tool's grabs (🗣️유저 2026-12-17: 「사각형 꼭짓점
  /// 이동이나 바깥은 회전이나 그런 변형도구 규칙 그대로?」) — and a corner of
  /// a shape of corners is carried alone. Each keys the lanes it says at the
  /// playhead, one undo.
  Widget _maskBox(
    _EffectView view, {
    required _WholeEffectLanding landing,
    required ResolvedLayerEffect mask,
  }) {
    final (:frame, :viewport, :canvasSize, :space, :name) = view;
    final session = frame.session;
    final outline = masksOf(
      [mask],
      paper:
          Offset.zero &
          Size(canvasSize.width.toDouble(), canvasSize.height.toDouble()),
    ).single.outline;
    final shown = maskOnCanvas(outline, shownBy: space.placement);
    final move = landing<CanvasPoint>(
      (mask, frame, dropped) =>
          maskKeyedAt(mask, frame, center: space.fromCanvas(dropped)),
      description: 'Move $name',
    );
    final center = space.toCanvas(outline.center);
    return RowTransformBox(
      corners: shown.box,
      outline: shown.outline,
      points: _maskCorners(
        shown,
        path: outline.drawn.path,
        landing: landing,
        name: name,
      ),
      // What its handles scale is its size: a ratio of it is the size.
      pose: TransformPose(
        center: center,
        scaleX: outline.width,
        scaleY: outline.height,
        rotationDegrees: outline.rotation,
      ),
      pasteboard: session.pasteboardOf(canvasSize),
      viewport: viewport,
      onCancelled: session.laneVerbs.endLaneEditPreview,
      move: move,
      scale: RowBoxTwoScales(
        landing<CanvasPoint>((mask, frame, size) {
          // An edge sizes its one way, and keys that lane alone.
          final held = maskSizeAt(mask, frame.toDouble());
          return maskKeyedAt(
            mask,
            frame,
            width: size.x == held.width ? null : size.x.abs(),
            height: size.y == held.height ? null : size.y.abs(),
          );
        }, description: 'Size $name'),
      ),
      turnSpace: space.fromCanvas,
      turn: landing<double>(
        (mask, frame, degrees) => maskKeyedAt(mask, frame, rotation: degrees),
        description: 'Rotate $name',
      ),
      crosses: [(at: center, value: center, landing: move)],
      tangents: _rowPathTangents(frame, canvasSize),
    );
  }

  /// The corners of a mask [shown] on the canvas, each carried alone
  /// ([_maskBox]) — none of a shape that has none of its own ([MaskOnCanvas
  /// .pathPointAt]).
  static List<RowBoxKnob> _maskCorners(
    MaskOnCanvas shown, {
    required MaskPath path,
    required _WholeEffectLanding landing,
    required String name,
  }) {
    final pathPointAt = shown.pathPointAt;
    return [
      if (pathPointAt != null)
        for (final (index, at) in shown.corners.indexed)
          (
            at: at,
            landing: landing<CanvasPoint>(
              (mask, frame, dropped) => maskKeyedAt(
                mask,
                frame,
                path: path.withPoint(index, pathPointAt(dropped)),
              ),
              description: 'Move $name Corner',
            ),
          ),
    ];
  }

  /// The handles of a MESH (fx Mesh Warp) where the canvas shows them, on the
  /// row laid where it is, and the lines through them as it carries the
  /// picture: each handle a square carried alone, as a mask's corners are.
  Widget _meshBox(
    _EffectView view, {
    required _WholeEffectLanding landing,
    required ResolvedLayerEffect mesh,
  }) {
    final (:frame, :viewport, :canvasSize, :space, :name) = view;
    final session = frame.session;
    final surface = MeshSurface(mesh.mesh(meshId));
    final (columns, rows) = (
      mesh.parameter(meshColumnsId).round(),
      mesh.parameter(meshRowsId).round(),
    );
    final (width, height) = (canvasSize.width, canvasSize.height);
    CanvasPoint shown(CanvasPoint share) =>
        space.toCanvas(CanvasPoint(x: share.x * width, y: share.y * height));
    RowBoxKnob knobOf(int index) => (
      at: shown(
        surface.goes(MeshShape.restOf(index, columns: columns, rows: rows)),
      ),
      landing: landing<CanvasPoint>((mesh, frame, dropped) {
        final on = space.fromCanvas(dropped);
        return meshKeyedAt(
          mesh,
          frame,
          index: index,
          to: CanvasPoint(x: on.x / width, y: on.y / height),
        );
      }, description: 'Move $name Handle'),
    );
    List<RowBoxGuide> lines({required bool level}) => [
      for (var at = 0; at <= (level ? rows : columns); at += 1)
        (
          line: [
            for (final share in surface.line(
              at / (level ? rows : columns),
              level: level,
              steps: _meshLineSteps,
            ))
              shown(share),
          ],
          closed: false,
          ink: RowBoxGuideInk.whole,
        ),
    ];
    return RowTransformBox(
      // It frames nothing: its handles stand alone, as an effect's marks do.
      corners: const [],
      pose: TransformPose(center: shown(CanvasPoint(x: 0.5, y: 0.5))),
      points: [
        for (var at = 0; at < (columns + 1) * (rows + 1); at += 1) knobOf(at),
      ],
      guides: [...lines(level: true), ...lines(level: false)],
      pasteboard: session.pasteboardOf(canvasSize),
      viewport: viewport,
      onCancelled: session.laneVerbs.endLaneEditPreview,
      tangents: _rowPathTangents(frame, canvasSize),
    );
  }

  /// How many straight parts a line of a mesh is drawn by.
  static const int _meshLineSteps = 96;

  /// What a handle's drag makes of effect [id] of row [layerId] — several of
  /// its lanes at once — shown while it moves, written once it lets go.
  _WholeEffectLanding _wholeEffectLandings(
    EditorSessionManager session,
    LayerId layerId,
    EffectId id,
  ) {
    final verbs = session.laneVerbs;
    return <T>(editOf, {required description}) => (
      changed: (value) => verbs.previewEffectAtPlayhead(
        layerId,
        id,
        (effect, frame) => editOf(effect, frame, value),
      ),
      committed: (value) => verbs.editEffectAtPlayhead(
        layerId,
        id,
        (effect, frame) => editOf(effect, frame, value),
        description: description,
      ),
    );
  }

  /// The shape the canvas is asked for while a mask's 「作成」 waits
  /// ([MaskDrawing]) — drawn on the canvas, kept in the space of the row it
  /// cuts.
  static CanvasShapeAsked _maskAsked(EditorSessionManager session) {
    final drawing = session.maskDrawing;
    return (
      changes: drawing,
      shape: () => drawing.shape?.drawnBy,
      drawn: (outline, box) {
        final (waits, shape) = (drawing.now, drawing.shape);
        if (waits == null || shape == null) {
          return;
        }
        drawing.drawn(
          maskDrawnOnCanvas(
            shape: shape,
            outline: outline.points,
            box: box,
            shownBy: session.frameVerbs.layerCanvasPoseSample(waits.row),
          ),
          description: 'Draw Mask',
        );
      },
      letGo: drawing.letGo,
    );
  }

  /// The marks an effect's values are touched by ([EffectMarksBox]), while
  /// its header or a value's lane is stood on ([effectBoxedOn]), where the
  /// canvas shows each — on the row's paper, laid where the row is. A drag
  /// keys what it carries where it lets go — a point as Position's key is
  /// laid ([_movedTo]).
  Widget _effectMarksBox(
    _EffectView view, {
    required _WholeEffectLanding whole,
    required LayerId row,
    required ({LayerEffect effect, String? lane}) boxed,
    required ResolvedLayerEffect resolved,
  }) {
    final (:frame, :viewport, :canvasSize, :space, :name) = view;
    final session = frame.session;
    final effect = boxed.effect.id;
    return EffectMarksBox(
      marks: EffectMarksShown(
        resolved,
        handlesOfEffect(boxed.effect),
        paper: canvasSize,
        lane: boxed.lane,
        toCanvas: space.toCanvas,
        fromCanvas: space.fromCanvas,
      ),
      viewport: viewport,
      pasteboard: session.pasteboardOf(canvasSize),
      openSampler: () => _openColourSampler(session),
      onCancelled: session.laneVerbs.endLaneEditPreview,
      tangents: _rowPathTangents(frame, canvasSize),
      landings: (
        point: (id) => _effectLandings(
          session,
          row,
          effectLaneId(effect, id),
        )<CanvasPoint>(
          (dropped) => _movedTo(space.fromCanvas(dropped)),
          description: 'Move $name',
        ),
        values: (valuesAt) => whole<CanvasPoint>(
          (effect, frame, dropped) => effectKeyedAt(
            effect,
            frame,
            asEffectLanesWrite(effect.specs, valuesAt(dropped)),
          ),
          description: 'Edit $name',
        ),
        colour: (id) => whole<int>(
          (effect, frame, argb) => effectColouredAt(effect, frame, id, argb),
          description: 'Edit $name',
        ),
      ),
    );
  }

  /// The colours of the canvas as it shows them now, for the app's one
  /// eyedropper and for a mark that takes a colour ([CanvasColourSampler]).
  ///
  /// The cut as the canvas shows it, the edit in flight with it
  /// ([cutShowingDragPreview]) and the V row's fx over it — as they are
  /// when the reading is opened ([CanvasColourSamplerOpener]). ↩️It read
  /// the cut as written: with a colour window open, a colour turned in it
  /// was on the screen and a pick there gave the one before it
  /// (검증/서피스 2026-12-22) — and never the V row's fx.
  CanvasColourSampler _openColourSampler(EditorSessionManager session) {
    final frameIndex = session.currentFrameIndex;
    final overTheCut = session.editingCanvas.cutEffectsAtThePlayhead;
    final paper = session.projectSettings.shownPlanes.paper.paintedArgb;
    final source = widget.eyedropperSource?.value ?? CanvasReadSource.display;
    final activeLayerId = session.activeLayer?.id;
    final cut = session.standingCelLayers.readBy(
      source,
      cutShowingDragPreview(
        session.requireActiveCut,
        session.dragPreview.value,
      ),
      row: activeLayerId,
      frameIndex: frameIndex,
    );
    return (point, held) => sampleCompositeColor(
      cut: cut,
      frameIndex: frameIndex,
      overTheCut: overTheCut,
      surfaceResolver: session.renderCaches.brushSurfaceOf,
      held: held,
      point: point,
      paperColor: paper,
      source: source,
      activeLayerId: activeLayerId,
    );
  }

  /// [picture]'s own corners where [pose] lays it, on the canvas through
  /// [toCanvas] — the reference box's frame, as [_seTagBoxOf] is the SE
  /// box's.
  static List<CanvasPoint> _referenceBoxCorners(
    TransformPose pose,
    CanvasSize picture,
    CanvasPoint Function(CanvasPoint point) toCanvas,
  ) => [
    for (final corner in placedCorners(
      picturePlacement(pose, picture),
      Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
    ))
      toCanvas(corner),
  ];

  /// A layer's picture at the playhead (F-222 ②): its ink, and the canvas
  /// it is posed in ([CanvasSelectionShape.wholePicture] — the transform
  /// tool's rule for the whole picture).
  static _RowPicture _layerPicture(
    _HostFrame frame,
    PasteboardWall pasteboard,
  ) {
    final ink = frame.inkBounds;
    Rect rectOf(CanvasSelectionShape shape) => Rect.fromPoints(
      Offset(shape.points[0].x, shape.points[0].y),
      Offset(shape.points[2].x, shape.points[2].y),
    );
    return (
      drawn: ink == null
          ? null
          : rectOf(CanvasSelectionShape.wholePicture(pasteboard, ink)),
      space: rectOf(CanvasSelectionShape.wholePicture(pasteboard, null)),
    );
  }

  /// An SE row's picture at the playhead: its name tag among [tags]
  /// ([_seTagBoxOf]), and the SHOT it is posed in (I-67-Q1).
  ///
  /// 🗣️F-387 (유저 2026-10-17): 「특히 지금 se행 네임태그 se블록없는곳에서
  /// 변형 조작되는데 화면엔 안보임」. ↩️The stand-in was the canvas, laid as
  /// it stood: a drag keyed the row's position and nothing on screen
  /// moved. A layer's blank cel stands in the same way ([_layerPicture]) —
  /// the whole of the space the row is posed in, placed as its picture is.
  static _RowPicture _sePicture(
    EditorSessionManager session,
    Layer row,
    List<ResolvedSeNameTag> tags,
    CanvasSize canvasSize,
  ) {
    final shot = session.camera.cameraFrameSize;
    return (
      drawn: _seTagBoxOf(row, tags, canvasSize),
      space: Offset.zero &
          Size(shot.width.toDouble(), shot.height.toDouble()),
    );
  }

  /// [row]'s name tag box among [tags], in the tag's own space
  /// ([ResolvedSeNameTag.placement] lays it) — null with no tag of the row
  /// under the playhead.
  static Rect? _seTagBoxOf(
    Layer row,
    List<ResolvedSeNameTag> tags,
    CanvasSize canvasSize,
  ) {
    Rect? box;
    for (final tag in tags) {
      final tagBox = tag.layerId == row.id.value
          ? seNameTagBoxBounds(tag, canvasSize: canvasSize)
          : Rect.zero;
      if (!tagBox.isEmpty) {
        box = tagBox;
      }
    }
    return box;
  }

  /// The camera row's box ([CameraFrameBox], F-222 ③).
  ///
  /// It drives the CAMERA ROW's transform — the cut's camera track —
  /// through the one handle path the layer handles take (「트랜스폼이나
  /// 카메라나 법 하나」): one key at the playhead, shown while it moves, on
  /// the ONE member the grab drives — as the user chose
  /// (camera-frame-keys-what-you-grab-Q1 「잡은 것만」). A curved key's
  /// tangent bends its path ([_cameraPathTangents]) on the box, so only
  /// where the box is: the path's handles are worked where the frame is
  /// (유저 2026-10-12: 「카메라 사각형 조작 가능한것처럼 거기 서야만 핸들이나
  /// 이런거 조작하도록」).
  Widget _cameraBox(
    _HostFrame frame,
    CanvasViewport viewport,
    CanvasSize canvasSize,
  ) {
    final session = frame.session;
    final cameraRow = session.activeLayer!;
    final at = 'at frame ${session.currentFrameIndex + 1}';
    final move = _handleLandings<CanvasPoint>(
      session,
      cameraRow.id,
      _movedTo,
      description: 'Move camera $at',
    );
    final scale = _handleLandings<double>(
      session,
      cameraRow.id,
      (scale) => _scaledTo(uniformScale(scale)),
      description: 'Scale camera $at',
    );
    final turn = _handleLandings<double>(
      session,
      cameraRow.id,
      _turnedTo,
      description: 'Rotate camera $at',
    );
    // The box follows the frame along its animated pose, as the frame does.
    return _atTheCameraPose(
      session,
      (pose) => CameraFrameBox(
        pose: pose,
        cameraFrameSize: session.camera.cameraFrameSize,
        pasteboard: session.pasteboardOf(canvasSize),
        viewport: viewport,
        onCancelled: session.laneVerbs.endLaneEditPreview,
        move: move,
        scale: scale,
        turn: turn,
        tangents: _cameraPathTangents(session, cameraRow.id),
      ),
    );
  }

  /// The handles of the camera's curved position keys on its path
  /// ([_pathTangents]), where the camera moves at all.
  List<RowBoxTangent> _cameraPathTangents(
    EditorSessionManager session,
    LayerId cameraRowId,
  ) {
    final track = session.camera.activeCutCameraTrack;
    if (track == null ||
        session.camera.activeCutCameraPath(_cameraFrameSizeShown(session)) ==
            null) {
      return const [];
    }
    return _pathTangents(
      session,
      (
        property: TransformPropertyId.position,
        lane: track.position,
        axisOffset: 0,
        space: _shownThrough(null),
        landing: _landingsOn(session, cameraRowId, 'position'),
      ),
      settings: CameraPathSettings.settings.value,
      description: 'Bend camera path',
    );
  }

  /// The handles of the active row's curved keys on every path of it the
  /// canvas shows ([_rowPaths]), in the order the paths are drawn — where
  /// each lane's values show ([_pathSpaceOf]), over the frames the fx's
  /// path settings say ([CameraPathSettings.ofFx]).
  List<RowBoxTangent> _rowPathTangents(
    _HostFrame frame,
    CanvasSize canvasSize,
  ) => [
    for (final (laneId: _, path: _, :shown) in _rowPaths(frame, canvasSize))
      ..._pathTangents(
        frame.session,
        shown,
        settings: CameraPathSettings.ofFx.value,
        description: 'Bend ${frame.activeLayer!.name} path',
      ),
  ];

  /// The handles of a row's curved keys on the path its [path]'s lane
  /// walks (I-89 ④): drawn wherever it is, in space and in space and time
  /// alike (🗣️F-368, 유저 2026-10-16: 「공간이든 공간+시간이든 공간이라는
  /// 정보로서」 · F-368-Q1 A 「중앙 궤적 선 + 핸들(두 모드 공통, 서 있을
  /// 때)」 — ↩️in time alone, 2026-10-10, where the mock's 5판 drew them),
  /// over the frames it is drawn for, each tangent carried bending its key
  /// — one undo where it is let go — where the canvas shows the lane's
  /// values (a camera's position is on it already).
  ///
  /// [settings]: the camera's, or the fx's.
  List<RowBoxTangent> _pathTangents(
    EditorSessionManager session,
    _PathShown path, {
    required CameraPathSettings settings,
    required String description,
  }) {
    if (settings.show == CameraPathShow.off) {
      return const [];
    }
    final (:property, :lane, :axisOffset, space: shown, :landing) = path;
    final (:from, :to) = settings.framesShownAt(session.currentFrameIndex);
    RowBoxKnob? knobOf(KeyPathKnob knob, {required bool ahead}) {
      final end = ahead ? knob.ahead : knob.behind;
      if (end == null) {
        return null;
      }
      return (
        at: shown.toCanvas(end),
        landing: landing<CanvasPoint>(
          (carried) => (track, _) {
            final reached = shown.fromCanvas(carried);
            return transformTrackWithPathHandle(
              track,
              property: property,
              frameIndex: knob.frame,
              handle: (
                ahead: ahead,
                reach: CanvasPoint(
                  x: reached.x - knob.at.x,
                  y: reached.y - knob.at.y,
                ),
              ),
            );
          },
          description: '$description at frame '
              '${knob.frame - axisOffset + 1}',
        ),
      );
    }

    return [
      for (final knob in keyPathKnobs(
        lane.keys,
        from: from == null ? null : from + axisOffset,
        to: to == null ? null : to + axisOffset,
      ))
        (
          at: shown.toCanvas(knob.at),
          ahead: knobOf(knob, ahead: true),
          behind: knobOf(knob, ahead: false),
        ),
    ];
  }

  /// The camera frame's size as the canvas shows it: the size being dragged
  /// while it is adjusted on the canvas (I-80), else the project camera's.
  static CanvasSize _cameraFrameSizeShown(EditorSessionManager session) =>
      session.canvasAdjust.cameraSizeShown ?? session.camera.cameraFrameSize;

  /// The camera's path (I-89 ④) under its frame, as the canvas's camera path
  /// settings say, whether or not the frame is drawn (유저 2026-10-13: 「카메라
  /// on하든 off하든 상관없어보이니까 on하든 off하든 설정한대로 보이도록」 —
  /// ↩️ it was drawn wherever the frame was, 10-12 「비지블버튼처럼 어느
  /// 상태에 있던 카메라 사각형을 보여주는 규칙 그대로 경로도」, and before
  /// that standing on the camera row or its position lane alone) — at the
  /// size the frame is shown at, around the playhead the cursor moves, and
  /// nowhere in a gap. Standing on the camera's row, where its box is
  /// ([_cameraBox]), it is drawn with the line its middle walks, and in
  /// time where the settings say; elsewhere as the export writes it
  /// ([CameraPathOverlay.standing]). What the export writes lies on the
  /// picture as large as it prints at the playhead's camera
  /// ([CameraPathOverlay.printedAt]).
  Positioned _cameraPath(
    _HostFrame frame,
    CanvasViewport viewport,
  ) => Positioned.fill(
    child: ValueListenableBuilder<CameraPathSettings>(
      valueListenable: CameraPathSettings.settings,
      builder: (context, settings, _) => settings.show == CameraPathShow.off
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: frame.session.canvasAdjust,
              builder: (context, _) => _atTheCameraPose(frame.session, (pose) {
                final path = frame.session.camera.activeCutCameraPath(
                  _cameraFrameSizeShown(frame.session),
                );
                final cut = frame.session.activeCutOrNull;
                return path == null || cut == null
                    ? const SizedBox.shrink()
                    : CameraPathOverlay(
                        path: path,
                        playhead: frame.session.currentFrameIndex,
                        settings: settings,
                        viewport: viewport,
                        standing: frame.isCameraLayerActive,
                        glossary: frame.session.camera.cameraInstructionSet,
                        printedAt: pose,
                        worn: frame.session.seEntries.burnInOnTheShotOf(cut),
                      );
              }),
            ),
    ),
  );

  /// The paths of the active row ([_rowPaths]) — a position's (I-89-Q9,
  /// 유저 2026-10-12 「같은 코드로 레이어 위치 레인에도」), an anchor point's
  /// (anchor-walks-a-path-Q1 A), an effect's point's — by the camera's
  /// path's code, a point where the camera has its frame, drawn standing on
  /// the lane or its header, where the box that moves its keys is: in time
  /// as well, and laid where the lane's values show ([_pathSpaceOf]).
  ///
  /// 🗣️every-path-is-bent-where-its-key-stands (유저 2026-12-20): as the
  /// FX's path settings say ([CameraPathSettings.ofFx]), and no longer the
  /// camera's — 「그건 카메라행이니까 카메라 행 전용버튼이야. 그거랑
  /// 연관지으려는 이유가 뭐야?」.
  Positioned _rowPathsOver(
    _HostFrame frame,
    CanvasViewport viewport,
    CanvasSize canvasSize,
  ) => Positioned.fill(
    // The panel too: a track's row shows on both under one address, and
    // walking to the other's moves the ruler alone.
    child: ListenableBuilder(
      listenable: Listenable.merge([
        CameraPathSettings.ofFx,
        frame.session.workingPanelListenable,
      ]),
      builder: (context, _) {
        final settings = CameraPathSettings.ofFx.value;
        return Stack(
          fit: StackFit.expand,
          children: settings.show == CameraPathShow.off
              ? const []
              : _rowPathOverlays(frame, settings, viewport, canvasSize),
        );
      },
    ),
  );

  /// The active row's paths as drawn, each told from the one before it
  /// ([canvasPathLookOf]) and its words clear of that one's.
  List<CameraPathOverlay> _rowPathOverlays(
    _HostFrame frame,
    CameraPathSettings settings,
    CanvasViewport viewport,
    CanvasSize canvasSize,
  ) {
    final drawn = <CameraPathOverlay>[];
    for (final (:laneId, :path, :shown) in _rowPaths(frame, canvasSize)) {
      drawn.add(
        CameraPathOverlay(
          key: ValueKey<String>(laneId),
          path: path,
          playhead: frame.session.currentFrameIndex,
          settings: settings,
          viewport: viewport,
          standing: true,
          glossary: frame.session.camera.cameraInstructionSet,
          toCanvas: shown.space.toCanvas,
          look: canvasPathLookOf(laneId, frame.activeLayer!.effects),
          writtenFirst: drawn.lastOrNull,
        ),
      );
    }
    return drawn;
  }

  /// The dim outside the camera's frame, laid last over the canvas's picture
  /// on its screen ([cameraDim]) — none where the camera view is off: it
  /// belongs to that, and plain manipulation keeps the artwork undimmed. At
  /// the pose and the size [_cameraOverlay] draws the frame at.
  ///
  /// The one kept while what it is laid from stays, as [_laidWith]'s is.
  ShownParts? _dimPastTheCamera(
    EditorSessionManager session,
    CanvasViewport viewport,
  ) {
    final opacity = _dimOpacity;
    final pose = session.camera.displayedCameraPose;
    if (opacity <= 0 || pose == null) {
      return null;
    }
    final size = _cameraFrameSizeShown(session);
    final facts = (pose, size, viewport, opacity);
    if (_dimLaid case final kept? when kept.facts == facts) {
      return kept.laid;
    }
    final laid = ShownParts(
      cameraDim(
        pose: pose,
        cameraFrameSize: size,
        viewport: viewport,
        opacity: opacity,
      ),
    );
    _dimLaid = (facts: facts, laid: laid);
    return laid;
  }

  ({Object facts, ShownParts laid})? _dimLaid;

  /// How dark the camera view's dim is now: 0 where the view is off.
  double get _dimOpacity =>
      widget.cameraViewEnabled.value ? widget.cameraDimOpacity.value : 0;

  /// [over], what is drawn over the picture under the camera's frame, as the
  /// dim past the frame leaves it ([UnderTheCamerasDim]) — as it is where the
  /// frame is not [shown], or there is no pose.
  Positioned _underTheDim(
    EditorSessionManager session,
    CanvasViewport viewport, {
    required bool shown,
    required List<Widget> over,
  }) => Positioned.fill(
    child: ListenableBuilder(
      listenable: Listenable.merge([
        session.canvasAdjust,
        session.editingFrameCursor,
      ]),
      builder: (context, over) {
        final pose = shown ? session.camera.displayedCameraPose : null;
        return UnderTheCamerasDim(
          frame: pose == null
              ? const []
              : cameraFrameCornersInViewport(
                  pose: pose,
                  cameraFrameSize: _cameraFrameSizeShown(session),
                  viewport: viewport,
                ),
          opacity: pose == null ? 0 : _dimOpacity,
          child: over!,
        );
      },
      child: Stack(children: over),
    ),
  );

  /// The camera's frame — its hairline — drawn for every row. It takes no
  /// press: on the camera row the frame's box does ([_cameraBox]), over the
  /// tools. While its size is adjusted on the canvas (I-80) it is the size
  /// being dragged, so the dim ([_dimPastTheCamera]) and the box stand on one
  /// frame.
  Positioned _cameraOverlay(
    EditorSessionManager session,
    CanvasViewport viewport,
  ) {
    return Positioned.fill(
      child: ListenableBuilder(
        listenable: session.canvasAdjust,
        builder: (context, _) => _atTheCameraPose(
          session,
          (pose) => CameraFrameOverlay(
            pose: pose,
            cameraFrameSize: _cameraFrameSizeShown(session),
            viewport: viewport,
          ),
        ),
      ),
    );
  }

  /// [build] at the camera's pose as the canvas shows it, again whenever the
  /// pose moves — and nothing where there is no pose: under the cursor is a
  /// gap. The camera's frame, its box and its path (I-89 ④) all stand on it.
  ///
  /// The cursor subscription keeps the frame gliding along its animated
  /// pose during scrubs (and after committed seeks) without any wider
  /// rebuild. A crossing into another cut and a scrub's step into a gap
  /// rebuild the area around it — the session's notify, the scrub's gap
  /// edge.
  ///
  /// ↩️㊲ watched the gap's PARKING too: a scrub that crossed a cut boundary
  /// moved only that, the cursor staying put, so a pose read on the cursor
  /// alone stayed frozen on the cut being left. The scrub crosses into the
  /// cut now (I-57 ②), and the parking moves per step only inside a gap,
  /// where there is no pose to move.
  Widget _atTheCameraPose(
    EditorSessionManager session,
    Widget Function(CameraPose pose) build,
  ) => ListenableBuilder(
    listenable: session.editingFrameCursor,
    builder: (context, _) {
      final pose = session.camera.displayedCameraPose;
      return pose == null ? const SizedBox.shrink() : build(pose);
    },
  );

  /// What the cut fade lays over the live cut on the editing canvas's one
  /// screen ([FramePictureView.over]): the backdrop over the cut's unit at
  /// its share of the frame, and an O.L's partner over the live cut — what
  /// playback's thinning of the unit shows, so an fx-on faded frame reads
  /// identically while editing, held and moved as one frame with it.
  ///
  /// The cut fade on the EDITING canvas (R9-C → R3b): the fade is
  /// transparency, and here the whole viewport IS the cut's unit
  /// (pasteboard, paper, pictures) over the backdrop — so a backdrop-colored
  /// wash at (1 − fade) is pixel-equal to thinning the unit, without
  /// re-compositing the editing stack.
  ///
  /// The backdrop AS THE SCREEN SHOWS IT ([backdropOnScreen]): over the
  /// panel's ground, opaque — what the film's floor is under the thinned
  /// unit. ↩️The wash took the backdrop's own colour at the fade's share,
  /// its alpha dropped: a translucent backdrop thinned the cut to a colour
  /// the film never showed (a-translucent-backdrop-lies-twice-on-the-film,
  /// measured 10-23).
  ///
  /// 🚨An ABSENT backdrop washes the CHECKERBOARD (F-114,
  /// fade-wash-ignores-an-absent-backdrop, 2026-10-23): what the thinned
  /// unit reveals on the film is its floor, and an absent backdrop's floor
  /// is the checkerboard — in the screen's cells, so the wash's lie exactly
  /// on the floor's own ([stackPaintOfPlane]). ↩️It washed the backdrop's
  /// kept colour, so standing on a fade showed a colour the film never did.
  ///
  /// A run seen through the camera has the camera's frame for its unit
  /// ([PlaybackFramePainter.veils]), and its O.L partner the camera too.
  /// Seen through none the unit reaches as far as the pasteboard: its plane
  /// and what is drawn on it thin with the paper, as the film thins them
  /// (conte-playback-hides-the-pasteboard). ↩️The wash covered the canvas
  /// alone — what only a film cut at the canvas's edge agreed with.
  ///
  /// F-192: a one-sided transition's own screen is part of the unit, so it
  /// goes down FIRST and the wash thins it with the rest.
  ///
  /// 🗣️F-227 (유저 2026-09-29): 「컷ol은 두 컷이 동시에 존재하는 상태면서
  /// 오버랩하는건데 … 컷1이 fo하다가 갑자기 컷2가 fi하는 상태」. Inside an O.L
  /// the share the fade takes is not backdrop: it is the OTHER cut, and the
  /// canvas used to dip the cut to the backdrop there — half an O.L on each
  /// side of the boundary. The partner is laid over the live cut at its own
  /// share, the backdrop keeping whatever is left (none, when the two halves
  /// are the whole frame): the mix playback paints.
  ///
  /// 🗣️a-cut-change-remounts-every-timeline-row-Q2 (유저 「한 화면에 섞어
  /// 그린다(근본)」): the wash and the partner lie on the live cut's own
  /// screen, one target for the frame. ↩️Each was a layer of Flutter's over
  /// the live cut, the partner a track stack of its own with a texture to
  /// each of its cuts.
  List<ShownOver> _cutFadeOver(
    CanvasViewport viewport,
    CanvasSize canvasSize,
    EditorSessionManager session,
    double cutFadeOpacity,
    List<TransitionVeil> veils,
    double devicePixelRatio, {
    required bool throughCamera,
  }) {
    final standing = session.editingGlobalFrame;
    final partners = _olPartnersAt(session, standing);
    final unit = stackCornersOf(
      throughCamera
          ? session.camera.cameraFrameSize.canvasRect
          : session.pasteboardOf(canvasSize).rect,
    );
    final backdrop = session.projectSettings.shownPlanes.backdrop;
    final floor = stackPaintOfPlane(
      backdropOnScreen((
        color: stageColorOnScreen(backdrop.argb),
        none: backdrop.none,
      ), stageGround),
    );
    final share = backdropShareUnder(cutFadeOpacity, [
      for (final partner in partners) partner.opacity,
    ]);
    // Laid through the panel's view, fitted as it is: the camera's frame
    // stands still on the panel, and the pasteboard is the canvas's.
    return [
      ShownParts([
        for (final veil in veils)
          StackedQuad(
            unit,
            StackColour(transitionVeilColour(veil).toARGB32()),
            viewport: viewport,
            landing: PictureLanding.fitted,
          ),
        if (floor != null && share > 0)
          StackedGroup([
            StackedQuad(
              unit,
              floor,
              viewport: viewport,
              landing: PictureLanding.fitted,
            ),
          ], opacity: strengthOf(share)),
      ]),
      ..._trackStackOf(
        session,
        viewport,
        _olPartnerMount(standing, partners, throughCamera: throughCamera),
      ).shownOver(partners, devicePixelRatio: devicePixelRatio),
    ];
  }

  /// The other cuts an O.L composites at [globalFrame] on the ACTIVE
  /// track — the partner the editing canvas lays over the live cut. Other
  /// tracks stay off the editing canvas, as they always have.
  List<TrackStackContribution> _olPartnersAt(
    EditorSessionManager session,
    int globalFrame,
  ) {
    final activeCutId = session.activeCutId;
    final trackId = session.activeTrack.id;
    return [
      for (final contribution in session.rowSpans.trackStackContributionsAt(
        globalFrame,
      ))
        if (contribution.cutId != activeCutId &&
            session.trackOwningCut(contribution.cutId)?.id == trackId)
          contribution,
    ];
  }

  Positioned _guideEditLayer(
    EditorSessionManager session,
    CanvasViewport viewport,
  ) {
    final verbs = session.cutVerbs;
    return Positioned.fill(
      child: GuideEditLayer(
        guides: verbs.activeCutGuidesForDisplay,
        viewport: viewport,
        onGuideSelected: (id) => session.cutVerbs.selectedGuideId = id,
        // A drag PREVIEWS and the release COMMITS, so it is one undo entry.
        // ⛔Through the cut verbs' one preview, not a copy kept here: the
        // settings panel edits the same guides from another subtree
        // (guide-slider-one-undo).
        onGuidesChanged: verbs.previewActiveCutGuides,
        onGuidesCommitted: verbs.setActiveCutGuides,
      ),
    );
  }

  Positioned _guideOverlay(
    EditorSessionManager session,
    CanvasViewport viewport,
    CanvasSize canvasSize,
    CanvasTool tool,
    BuildContext context,
    ValueListenable<Object?> handleUnderHand,
  ) {
    final verbs = session.cutVerbs;
    return Positioned.fill(
      child: IgnorePointer(
        // The drag in flight repaints the guides and nothing else: the
        // preview is a channel of its own, where a `setState` here used to
        // rebuild the whole canvas area per pointer sample. So does the
        // guide picked, which the area does not hear
        // ([EditorCanvasArea.shownBy]).
        child: SlicedListenableBuilder<({CutGuides guides, GuideId? picked})>(
          listenable: Listenable.merge([session, verbs.guidesDragPreview]),
          slice: () => (
            guides: verbs.activeCutGuidesForDisplay,
            picked: verbs.selectedGuideId,
          ),
          builder: (context, shown) => SeenThroughTheDim(
            child: CustomPaint(
              painter: GuideOverlayPainter(
                guides: shown.guides,
                viewport: viewport,
                canvasSize: canvasSize,
                emphasized: tool == CanvasTool.guide,
                vanishingPointLabel: AppText.strings.guideVanishingPoint,
                color: guideColorOf(context),
                face: appFaceOf(DefaultTextStyle.of(context).style),
                selectedGuideId: shown.picked,
                handleUnderHand: handleUnderHand,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// R13-3: committed seeks retarget the editing stack ONLY when the
/// playhead actually landed on a different frame. The seek signal alone
/// (same-frame commits, scrub releases in place) measured 30–45ms of pure
/// widget churn across the panel subtree — swallowed here. Frame content
/// edits never ride the seek signal (they notify the session/stores), so
/// an equal frame index proves the canvas inputs did not change.
///
/// R13-4 stroke pinning: while the pen is DOWN, seek retargets are
/// DEFERRED — the in-progress stroke keeps drawing on (and commits to)
/// its original cel, and the canvas swaps to the new frame the moment the
/// stroke ends. Retargeting mid-stroke used to tear the stroke down inside
/// the build phase (red-screen) and could land the commit on the wrong cel.
///
/// 🚨★★★ #26: A RULER SCRUB RETARGETS HERE TOO, and that is what lets a scrub
/// show the editing canvas instead of a stand-in. A scrub deliberately does
/// NOT notify the session — that law is what keeps a ruler drag from
/// rebuilding every panel per crossed frame — so the canvas used to sit on
/// the frame the gesture STARTED on, and the picture only arrived on release.
/// That law is about the PANELS; this scope is the canvas's own subscription,
/// so following the cursor here obeys it.
///
/// ⛔The cursor is not a second mechanism: `scrubFrameIndex` moves the
/// timeline controller, so [_retargetIfFrameChanged]'s existing question —
/// did `currentFrameIndex` actually change — is already the right one, and
/// the stroke deferral above covers a scrub exactly like a seek.
///
/// 🚨A RUN THE CANVAS PLAYS IS NOT RETARGETED HERE. It steps the cursor
/// every frame, and following it here built the whole canvas again for
/// each — the host configured anew, the panel under it laid out — to change
/// a picture (measured 10-09 on cut 301: the frame's build p50 22.1ms,
/// against 5.8 for the same run on the composite view). The host takes no
/// press while a run plays, so what shows the frame follows the run alone
/// ([_InteractiveCanvasBuild._followingDragAndRun]). A committed seek still
/// retargets, and the run's end builds the canvas again through the
/// playback flag above, at the frame it stopped on.
///
/// 🔬A STEP IS NOT A PASS (card a-scrub-step-builds-the-whole-canvas, the
/// law F-657 set for the frame panels): a step moves the frame and nothing
/// else — it notifies no session — so the host is handed back as it was
/// wherever what it stands on at the new frame is what it stood on
/// ([_InteractiveCanvasBuild.buildInteractiveCanvas]), and what shows the
/// frame hears [turned] for itself. A build handed down from above may
/// have changed anything the host reads, so it counts ([builder]'s second
/// argument) and builds the host anew. ↩️Every step built the host and the
/// panel under it again (81 widgets a step inside a cut, 12-12).
class _FrameRetargetScope extends StatefulWidget {
  const _FrameRetargetScope({
    required this.session,
    required this.runPlaysHere,
    required this.turned,
    required this.builder,
  });

  final EditorSessionManager session;

  /// Whether a run plays on this canvas
  /// ([_EditorCanvasAreaState._playsOnTheCanvas]) — then a step of the
  /// cursor is not this scope's to follow.
  final bool Function() runPlaysHere;

  /// Told each time the canvas turns to another frame.
  final Telling turned;

  /// The canvas, with how many builds have been handed down to this scope
  /// from above — the same count across its own steps.
  final Widget Function(BuildContext context, int handedDown) builder;

  @override
  State<_FrameRetargetScope> createState() => _FrameRetargetScopeState();
}

class _FrameRetargetScopeState extends State<_FrameRetargetScope> {
  int _builtFrameIndex = -1;
  bool _seekDeferredByStroke = false;

  /// How many builds have been handed down from above
  /// ([_FrameRetargetScope.builder]).
  int _handedDown = 0;

  @override
  void initState() {
    super.initState();
    widget.session.frameSeekCommitted.addListener(_onSeekCommitted);
    widget.session.editingFrameCursor.addListener(_onCursorStepped);
    widget.session.brushInputActive.addListener(_onBrushInputChanged);
  }

  @override
  void didUpdateWidget(covariant _FrameRetargetScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _handedDown += 1;
    if (!identical(oldWidget.session, widget.session)) {
      oldWidget.session.frameSeekCommitted.removeListener(_onSeekCommitted);
      oldWidget.session.editingFrameCursor.removeListener(_onCursorStepped);
      oldWidget.session.brushInputActive.removeListener(_onBrushInputChanged);
      widget.session.frameSeekCommitted.addListener(_onSeekCommitted);
      widget.session.editingFrameCursor.addListener(_onCursorStepped);
      widget.session.brushInputActive.addListener(_onBrushInputChanged);
    }
  }

  @override
  void dispose() {
    widget.session.frameSeekCommitted.removeListener(_onSeekCommitted);
    widget.session.editingFrameCursor.removeListener(_onCursorStepped);
    widget.session.brushInputActive.removeListener(_onBrushInputChanged);
    super.dispose();
  }

  void _onCursorStepped() {
    if (widget.runPlaysHere()) {
      return;
    }
    _onSeekCommitted();
  }

  void _onSeekCommitted() {
    if (widget.session.brushInputActive.value) {
      _seekDeferredByStroke = true;
      return;
    }
    _retargetIfFrameChanged();
  }

  void _onBrushInputChanged() {
    if (widget.session.brushInputActive.value || !_seekDeferredByStroke) {
      return;
    }
    _seekDeferredByStroke = false;
    // Post-frame: the stroke-end signal can arrive from the view's
    // deferred teardown callback — never retarget from inside a frame's
    // build/callback phases.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _retargetIfFrameChanged();
      }
    });
  }

  void _retargetIfFrameChanged() {
    final frame = widget.session.currentFrameIndex;
    if (frame == _builtFrameIndex) {
      return;
    }
    widget.turned.tell();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _builtFrameIndex = widget.session.currentFrameIndex;
    return widget.builder(context, _handedDown);
  }
}

/// A drag as the canvas shows it ([_EditorCanvasAreaState._rowsShownBy]):
/// equal while every part is the SAME object — the rule a timeline row's
/// gate keeps for its one row, over every row the canvas draws.
final class _DragAsShown {
  const _DragAsShown(this.parts);

  final List<Object?> parts;

  @override
  bool operator ==(Object other) =>
      other is _DragAsShown && listsMatch(parts, other.parts, identical);

  @override
  int get hashCode => Object.hashAll(parts.map(identityHashCode));
}
