import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart'
    show GpuExport, GpuLaid, GpuShown, gpuColourOf;

import '../../models/brush_frame_key.dart';
import '../../models/camera_path_settings.dart';
import '../../models/camera_pose.dart';
import '../../models/camera_work_marks.dart'
    show CameraMarksPrinted, cameraMarksAsTheyAre;
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cel_layers.dart';
import '../../models/cel_number_letters.dart' show celNumberWriting;
import '../../models/cut.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/project.dart';
import '../../models/project_background.dart';
import '../../models/cut_id.dart';
import '../../models/drawing_guide.dart' show DrawingGuide;
import '../../models/export_format_selection.dart';
import '../../core/display_filter.dart' show PictureLanding;
import '../../models/export_spec.dart' show ExportLayerFx, cameraLookUnsaid;
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/fx_binding.dart';
import '../../models/import/import_warning.dart'
    show
        ImportWarning,
        layerEffectsNotApplied,
        trackMatteNotApplied,
        unsupportedLayerKind;
import '../../models/layer.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/movie_cel.dart' show movieCelOf;
import '../../models/onion_skin_settings.dart' show OnionSkinPlacement;
import '../../models/transition_geometry.dart'
    show TransitionSpan, TransitionVeil, cutTransitionVeilsAt;
import '../../models/track_id.dart';
import '../../models/track_matte_resolve.dart' show trackMatteOf;
import '../../models/composite_tree.dart';
import '../../services/brush_frame_store.dart' show CelUnreadableNow;
import '../../services/cel_looks.dart';
import '../../services/cel_layers_laid.dart' show CelLaid;
import '../../services/cel_numbered_row.dart';
import '../../services/row_paint.dart';
import '../../services/cut_frame_composite_plan.dart';
import '../../services/layer_as_output.dart';
import '../../services/layer_pose_matrix.dart' show LayerPlacement;
import '../../services/media/still_file_writing.dart' show StillPixels;
import '../../services/playback/playback_frame_mapping.dart'
    show
        TrackStackContribution,
        TransitionContribution,
        resolveTrackStackContributions,
        resolveTransitionContributions,
        sourceOverWeights,
        trackGroupSourceOverWeights;
import '../../services/camera_frame_corners.dart'
    show
        CameraView,
        cameraFrameCornersInCanvas,
        cameraViewOver;
import '../../models/sheet_marks.dart' show SheetMark;
import '../../models/sheet_paint_layer.dart';
import '../../services/camera_path.dart';
import '../../services/camera_projection_matrix.dart' show shotPlacement;
import '../camera/camera_frame_overlay.dart' show paintCameraDim;
import '../camera/camera_path_overlay.dart';
import '../canvas/canvas_layer_stack_view.dart'
    show
        CanvasActiveLayerRow,
        CanvasLayerImageRequest,
        CanvasNameTagRow,
        CanvasStackRow,
        FramePage,
        StackedFrame,
        celAsItself;
import '../canvas/guide_overlay.dart' show paintGuideLines;
import '../conte/conte_fonts.dart' show conteTextStyle;
import '../sheet_painting.dart';
import '../../native/app_gpu_engine.dart'
    show KeptOnTheAppsEngine, appGpuExportKernels;
import '../../native/composite_tree_plan.dart' show strengthOf;
import '../editor_session_manager.dart';
import '../frame_shots.dart';
import '../playback/stacked_frame_picture.dart'
    show stackOfDrawnCels, stackedCelsOf;
import '../../services/playback/frame_demand.dart';
import '../playback/playback_frame_painter.dart';
import '../playback/transition_veil_paint.dart';
import '../track_effect_paint_policy.dart';
import '../../models/storyboard_timeline_layout.dart';
import 'export_cel_group_plan.dart';
import 'export_cel_layer_rows.dart';
import '../timeline/memo_token.dart';
import 'export_plan.dart';
import 'held_pictures.dart';
import 'still_frame_bytes.dart' show straightOf;
import 'still_image_encoders.dart'
    show ExportLayerFolder, ExportLayerNode, ExportLayerRow;
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../session/session_roles.dart' show CelPictureKeys;

/// The ground a frame is rendered on unless a caller names another — what
/// the storyboard's and the conte's pictures stand on, and so what a conte
/// picture drawn live stands on too.
const ui.Color exportFrameGround = ui.Color(0xFFFFFFFF);

/// [nodes] as a file writes them: without the rows of the cels it leaves
/// out ([leaveOut]). Every other cel is read as it is now, noted unreadable
/// by a screen or not, by who looks for the file ([CelLooks.forAFile]): a
/// file does not go without one unasked
/// (an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1).
///
/// ⛔ONE for every writer of a frame: a run's frames
/// ([ExportFrameRenderer]) and a page's panels (`PanelPictures`). ↩️The
/// conte's panels were drawn as a screen draws them till 2026-12-17: a cel
/// a screen had noted went out of the page unasked.
List<CompositeNode<CanvasStackRow>> celsAsWritten(
  List<CompositeNode<CanvasStackRow>> nodes, {
  required Set<BrushFrameKey> leaveOut,
}) => leaveOut.isEmpty
    ? nodes
    : stackOfDrawnCels(nodes, drawn: (cel) => !leaveOut.contains(cel));

/// A frame on the engine, for its taker to free, and the canvas rect it is
/// a picture of, a pixel a pixel ([ExportFrameRenderer.frameOver]).
typedef RegionShot = ({GpuShown frame, ui.Rect over});

/// A row of a label-group cel ([ExportFrameRenderer.renderCelGroup]): the
/// row and the cut it is a row of, its drawing there, the effects it
/// wears, and where its pixels land — the one placement every tab lays a
/// row with ([layerPlacementAt]), of the row as the tab's 레이어 FX keeps it
/// ([layerAsOutput]): 켬 its transform and reference fx, 기본만 켬 the
/// reference fx alone, 끔 neither.
///
/// 🗣️the-cel-tab-export-lays-the-paper-without-the-transform-fx (H87, 유저
/// 2026-11-26): 「셀탭에서 변형fx가 안먹힌채로 용지가 적용되, 레이어 fx켬인데도」
/// — on I-65-Q7 (유저 2026-10-25): 「참조 fx 만 따른다」 · 「트랜스폼은
/// 기본만켬에서 빠진다고 몇번이나 말했잖아」. ↩️Q7 was read as 「the transform
/// never moves a cel」 under all three, a law of the cel tab's own; it is
/// the one law, which drops the transform under 기본만 켬 and 끔. ↩️Before
/// Q7 a cel left the reference fx out under all three too.
typedef _CelRow = ({
  Cut cut,
  Layer layer,
  Frame frame,
  List<ResolvedLayerEffect> effects,
  LayerPlacement? placement,
});

/// The picture [celLayer] of a [row] of a cel ([PictureId.number]) and how
/// the cel lays it — [paint] ([ExportFrameRenderer._laidInTheCel]).
typedef _CelLaid = ({_CelRow row, int celLayer, RowPaint paint});

/// A label-group cel's rows, bottom-up, the view they are seen through,
/// and the guides and the camera's work laid over them — null where the
/// hand laid none.
typedef _CelGroup = ({
  List<_CelRow> rows,
  CameraView view,
  CameraOverlayPass? guides,
  CameraOverlayPass? camera,
});

/// Renders export output on the engine: each cut's picture is the frame's
/// one picture, shot through its view as a panel's is
/// ([frameOnTheEngine]) — so a film, a still and a panel of one frame
/// through one view on one paper are one picture.
///
/// Its cels are read as LOOKS ([CelLooks]) and held for the frame it draws
/// and the one before it ([_startFrame]).
///
/// ↩️It rendered straight from the brush store and composited every row
/// again on Flutter through the camera (`CameraFrameRenderService`), its
/// rows held between the frames of a run (`HeldRows`) — until exports went
/// on the engine (7′).
class ExportFrameRenderer {
  ExportFrameRenderer({
    required this.session,
    this.layerFx,
    this.cameraLook = cameraLookUnsaid,
    this.keepsRowsApart = false,
    this.ground = exportFrameGround,
    this.leaveOut = const {},
    Project Function()? film,
  }) : _film = film ?? (() => session.visibilitySolo.projectAsSaved);

  /// A renderer for a run written in [format], on the ground its files are
  /// made on: none where the file keeps its alpha — a still asked for RGBA,
  /// a video with an alpha channel ([alphaVideo]) — the format's colour
  /// under any other still, and white under a video. A PSD keeps the rows
  /// apart ([keepsRowsApart]).
  ///
  /// ↩️The export window spelled this for itself; it lives here since
  /// 「다른 이름으로 저장」 writes the image tab's picture (backlog-21-Q7).
  ExportFrameRenderer.forFormat({
    required EditorSessionManager session,
    required ExportFormatSelection format,
    required ExportLayerFx layerFx,
    required PictureLanding cameraLook,
    bool alphaVideo = false,
    Set<BrushFrameKey> leaveOut = const {},
    Project Function()? film,
  }) : this(
         session: session,
         layerFx: layerFx,
         cameraLook: cameraLook,
         keepsRowsApart: format.keepsRowsApart,
         ground: groundFor(format, alphaVideo: alphaVideo),
         leaveOut: leaveOut,
         film: film,
       );

  /// The ground [ExportFrameRenderer.forFormat] makes a run written in
  /// [format] on — read by a preview of that run as well, so the two lay
  /// the one ground (export-film-preview-is-not-the-film).
  static ui.Color groundFor(
    ExportFormatSelection format, {
    bool alphaVideo = false,
  }) => (alphaVideo || (format.isStill && format.wantsAlpha))
      ? const ui.Color(0x00000000)
      : format.isStill
      ? ui.Color(format.backgroundArgb)
      : const ui.Color(0xFFFFFFFF);

  final EditorSessionManager session;

  /// The film this renderer's frames are of — what it lays a stack's and a
  /// transition's other cuts off ([_layout]), and its paper and apron: as
  /// the file has it (`VisibilitySolo.projectAsSaved`), unless what the
  /// screen is read for hands it the screen's — the cut tool's 「표시」
  /// (I-163), a merge of rows. The cuts a run's tasks hand it are this
  /// film's.
  ///
  /// 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  /// 「내보내기는 솔로를 안 본다 (전부)」). ↩️It read the project as it
  /// stood, so a film exported during the solo drew the solo's eyes.
  final Project Function() _film;

  /// What a picture of this renderer's fills its whole output with, beyond
  /// the canvas's edges too — and lays its rows on where no paper is laid
  /// with them ([_pageOf]). Opaque or nothing: the export's grounds are
  /// white, black or none.
  final ui.Color ground;

  /// What the export window's 레이어 FX keeps of the rows
  /// ([layerAsOutput]) — or null for a picture of the SCREEN, which no
  /// window asks about (the storyboard's panels, the conte's cells): every
  /// row's own switches read as they stand, the camera row's and the V
  /// row's too (🗣️I-65-Q9, 유저 2026-10-25: 「화면 그대로(지금)」). The
  /// cut's fade is cut-level and stays either way; an output keeps the
  /// camera work and the V row's chain as their switches show them under 켬
  /// and 기본만 켬, and neither under 끔 (I-65-Q11, [layerAsOutput] ·
  /// [_trackFxLaid]).
  final ExportLayerFx? layerFx;

  /// How the camera's picture lands in what this renderer shoots through
  /// it ([_viewFor]) — the 「카메라 품질」 of the export tab that asked
  /// (`SequenceExportSpec.cameraLook` and its kin), not the screen's.
  final PictureLanding cameraLook;

  /// Whether the frames drawn here go into a file that keeps the cut's rows
  /// apart — a PSD ([frameRows]). Its picture is then the one those rows
  /// lay up: what no row of the file can hold is left out of it as well —
  /// a folder's effects and its matte, an adjustment row's filter
  /// ([leftOutOfRows]).
  ///
  /// 🗣️I-117-Q2 (유저 2026-10-22): 「층을 지키고 그 효과는 뺀다」 — and the
  /// cost it was chosen at: the file's picture differs from the app's by
  /// those effects.
  final bool keepsRowsApart;

  /// The cels this run's files go without, each drawn as a cel with
  /// nothing in it is ([stackOfDrawnCels]) — the run's own set, which it
  /// adds to as the person answers; read here, never written. Every other
  /// cel of a frame is read, and one whose bytes would not read this
  /// moment stops the frame with why ([CelUnreadableNow]) — noted
  /// unreadable by a screen or not ([CelLooks.forAFile]).
  ///
  /// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1
  /// (유저 2026-12-16): 「투명하게 공개하고 선택지 주는게 중요… 해당 상황
  /// 메시지로 알리고, 거기에 다시 읽기 시도하는 버튼 두고, 뺀 채로
  /// 내보내는 버튼 둠」 — the window and the list are 공통's
  /// (`UnreadCelsOfARun`). ↩️Till 2026-12-17 a cel a screen had noted
  /// unreadable was drawn by no export after, telling no one.
  final Set<BrushFrameKey> leaveOut;

  /// The pictures the frame a run draws is made of and the ones the
  /// frame before it was made of, each under what it was made of: a cut's
  /// shot, and the finished frame. Held for one more frame ([HeldPictures]),
  /// and GPU pictures, so let go by hand ([dispose]).
  ///
  /// 🚨A CUT'S SHOT IS KEYED BY ITS PICTURE'S KEY
  /// ([FramePictures.keyOfStack]) — the law the engine keeps a frame's
  /// picture by — and by the view and what is drawn over it. A drawing held
  /// across a run of frames is shot once for the run while the camera
  /// stands; the engine composes it once however the camera moves.
  ///
  /// ↩️Every frame composited every row again, and read the result back
  /// (F-289, measured 2026-10-07 on the user's own film: of its 1,857
  /// frames 1,687 show the composite the frame before them showed, and
  /// 1,483 are that frame's picture, camera and all).
  ///
  /// Frames the engine keeps (gpu-export-path ①⑵): a frame's last picture
  /// is made there, a shot laid on its ground and a track's units laid over
  /// one another — held while the engine they were made on is the app's
  /// ([_onTheEngine]).
  final KeptOnTheAppsEngine<HeldPictures<GpuShown>> _pictures =
      KeptOnTheAppsEngine();

  /// What the app draws over the pictures of a frame made on the engine — a
  /// stage's apron, a cut's names, its veils — rastered and on the engine,
  /// each under the props of what draws it ([RepaintOnProps.props]: the law
  /// the screen repaints by), held as [_pictures] are: drawn once while
  /// what it draws stands, the camera with it.
  final KeptOnTheAppsEngine<HeldPictures<GpuShown>> _drawn =
      KeptOnTheAppsEngine();

  /// The frames [held] holds on the engine the app has — none yet on one
  /// it opened after the app let go of the one they were made on, which
  /// are left with it ([KeptOnTheAppsEngine]): a frame asked for again is
  /// made again there.
  ///
  /// 🗣️관제 2026-11-12 08:43: 「네 `GpuExport` · 엔진 프레임 캐시와 lay 패스
  /// 커널도 그 이음매로 들어간다(따로 쥐면 장치를 잃은 뒤 옛 엔진의 것을
  /// 쓴다)」.
  static HeldPictures<GpuShown> _onTheEngine(
    KeptOnTheAppsEngine<HeldPictures<GpuShown>> held,
  ) => held.of(() => HeldPictures((frame) => frame.free()));

  /// The pictures read back of the frames this renderer hands out
  /// ([_handed]), each under the frame it is of: one image for a frame
  /// handed again, so whoever takes it knows it as the one before
  /// (`ui.Image.isCloneOf`).
  final HeldPictures<ui.Image> _handedOut = HeldPictures(
    (picture) => picture.dispose(),
  );

  /// How many pictures this renderer has had to make (test hook) — a frame
  /// that is the picture before it makes none.
  @visibleForTesting
  int get debugPicturesMade => _pictures.orNull?.made ?? 0;

  /// The cels the frame a run draws looked at, and the ones the frame
  /// before it did ([CelLooks]): a cel drawn by frames in a row is read once
  /// for the row, and the store is left as it stood.
  late final CelLooks _looks = CelLooks(
    session.renderCaches.brushFrameStore,
    forAFile: true,
  );

  /// How many cels this renderer has read from the store (test hook) — a
  /// cel the frame before it looked at reads none.
  @visibleForTesting
  int get debugCelReads => _looks.reads;

  /// How many cels this renderer holds right now (test hook).
  @visibleForTesting
  int get debugCelsHeld => _looks.held;

  /// Starts the next frame: what the frame before the last one held is let
  /// go, and what the last one held is kept for one more.
  ///
  /// ⚠️Once per frame a caller asked for — a transition's two cuts are one
  /// frame, and the cut picture inside a video frame starts none
  /// ([_cutPicture]), nor does what goes out in a refused one's place
  /// ([bareFilmFrame]).
  void _startFrame() {
    _pictures.orNull?.nextFrame();
    _drawn.orNull?.nextFrame();
    _handedOut.nextFrame();
    _looks.nextFrame();
  }

  /// Lets go of the pictures and the cels a run held. The run's to call
  /// when its last frame is out.
  void dispose() {
    // Kept, the run over: what is asked for after fails as a holder's does.
    _onTheEngine(_pictures).dispose();
    _onTheEngine(_drawn).dispose();
    _handedOut.dispose();
    _looks.letGo();
    session.movieCels.letGo(this);
  }

  /// [frame] — one this renderer holds — as a picture of the caller's own
  /// to dispose: read back once while the frame is held, and the image of
  /// it handed again with it ([_handedOut]).
  Future<ui.Image> _handed(GpuShown frame) async => (await _handedOut.of(
    ByIdentity(frame),
    () => pictureOfLaid(frame),
  )).clone();

  /// [shot]'s frame held as this renderer holds the frames it makes
  /// ([_pictures]) — this frame and the next, under a key of its own: a
  /// still a writer takes ([stillRun], [asShownFrame], [celGroupFrame],
  /// [cameraPathOf]), read before the frame after it is asked.
  Future<GpuShown> _heldShot(Future<GpuShown> Function() shot) =>
      _onTheEngine(_pictures).of(Object(), shot);

  /// What [cut]'s chains are bound by in this render: the device's builds of
  /// their plugins and the project's clock, as the canvas binds them
  /// (`EditorSessionManager.fxBindingIn`).
  FxBinding _bindingOf(Cut cut) => session.fxBindingIn(cut);

  /// Decodes the movie pictures [cut] shows at [frameIndex] before its
  /// composite is planned: export walks frames nobody is looking at, so
  /// nothing else will have (the playback warmer awaits the same call). The
  /// cut being exported keeps its movies open until the run is over
  /// ([dispose]).
  Future<void> _hydrate(Cut cut, int frameIndex) =>
      session.movieCels.hydrate(cut, frameIndex, keeps: this);

  /// Cuts whose FX-stripped view has already been built (memoized: the
  /// stream renders the same cut for many frames) — keyed by the cut
  /// ITSELF: the film can change under the window a renderer lives in
  /// (I-127 — its undo), and a cut changed is another cut. ↩️Keyed by its
  /// id, a preview drew the cut as it was when first drawn.
  final Expando<Cut> _fxStrippedByCut = Expando<Cut>('fx-stripped cut');

  /// The cut as this RENDER should see it: every row as the window's
  /// 레이어 FX keeps it ([layerAsOutput] — the choice expressed as DATA,
  /// cheaper to reason about than an override threaded through the plan,
  /// and impossible for another route to forget: the plan renders exactly
  /// the cut it is given), or the cut itself for a picture of the screen
  /// ([layerFx] null).
  ///
  /// For a file that keeps the rows apart ([keepsRowsApart]), the effects
  /// of every row that paints nothing of its own — a folder, an adjustment
  /// row — read off as well: the file has no row to hold them.
  Cut _cutForRender(Cut cut) {
    if (layerFx == null && !keepsRowsApart) {
      return cut;
    }
    return _fxStrippedByCut[cut] ??= cut.copyWith(
      layers: [for (final layer in cut.layers) _layerForRender(layer)],
    );
  }

  /// [layer] as [_cutForRender] hands it to the plan.
  Layer _layerForRender(Layer layer) {
    final output = _asOutput(layer);
    return keepsRowsApart && !output.kind.paintsArtwork
        ? output.copyWith(effects: _switchedOff(output.effects), matte: null)
        : output;
  }

  /// [layer] as the window's 레이어 FX keeps it — itself for a picture of
  /// the screen.
  Layer _asOutput(Layer layer) => switch (layerFx) {
    final fx? => layerAsOutput(layer, fx),
    null => layer,
  };

  /// Whether this render lays [cutId]'s V row chain: where the screen shows
  /// it — the row's switch on — and, in an output, where the window's 레이어
  /// FX is not 끔 (I-65-Q11 「켬 · 기본만 켬이면 화면 스위치대로, 끔이면
  /// 빠짐」, as the camera row's work is — [layerAsOutput]). ↩️I-65-Q8 laid
  /// it in every output whatever the switch said; the switch alone gated
  /// the output since R8 before that.
  bool _trackFxLaid(CutId cutId) =>
      layerFx != ExportLayerFx.off &&
      session.effectsAndFx.isCutFxEnabled(cutId);

  /// [cut]'s V row chain at [globalFrame] — the frame's place on the track's
  /// own axis (R4) — laid as [_trackFxLaid] says: what every route that
  /// draws a cut lays under its picture. Its plugins run as the cut's rows'
  /// do (🗣️I-132-Q34 a), reading [cut]'s rows at its own [frameIndex].
  List<ResolvedLayerEffect> _trackChainAt(
    Cut cut,
    int globalFrame, {
    required int frameIndex,
  }) => _bindingOf(cut)(
    trackEffectsAt(
      session.effectsAndFx.trackEffectsForCut(cut.id),
      globalFrame,
      enabled: _trackFxLaid(cut.id),
      track: session.trackOwningCut(cut.id)?.id,
    ),
    cut: cut,
    frameIndex: frameIndex,
  );

  /// [task]'s cut's V row chain at the task's place on the track
  /// ([_trackChainAt]).
  List<ResolvedLayerEffect> _trackChainOf(ExportFrameTask task) =>
      _trackChainAt(
        task.cut,
        session.rowSpans.trackGlobalFrameOf(task.cut.id, task.frameIndex),
        frameIndex: task.frameIndex,
      );

  /// The V row chain under a STILL of [task] — as a video's frame lays it
  /// ([_trackChainOf]; I-65-Q10 a: 「이미지 탭에도 V 행 fx 를 깐다」) — none in
  /// a file that keeps the rows apart, which no row of the file can hold
  /// ([leftOutOfRows] says so). ↩️A still laid none, whatever the switch.
  List<ResolvedLayerEffect> _stillChainOf(ExportFrameTask task) =>
      keepsRowsApart ? const [] : _trackChainOf(task);

  static List<LayerEffect> _switchedOff(List<LayerEffect> effects) => [
    for (final effect in effects) effect.copyWith(enabled: false),
  ];

  /// Each contribution's UNIT ALPHA: its own share of the frame. (↩️Times
  /// its track's static opacity, until the V row lost it — I-73,
  /// 2026-10-08.)
  ///
  /// ⚠️Both bakes below need exactly this before they can weigh anything,
  /// and they weigh it differently afterwards ([sourceOverWeights] within
  /// one canvas, [trackGroupSourceOverWeights] across tracks). The half
  /// they share is here; the half they don't stays at the call site.
  List<double> _unitAlphas(List<({Cut cut, double opacity})> contributions) {
    return [for (final contribution in contributions) contribution.opacity];
  }

  /// The ground of the pictures that stand on nothing: TRANSPARENT. A track
  /// of the stack's, so an upper track's picture never blanks the tracks
  /// below — the paper belongs to the bottom covered track, and its unit
  /// lays it ([_stackUnit]); and a row of a layered file's, which the file
  /// lays over the rows under it ([frameRows], [celGroupRows]).
  static const ui.Color _clear = ui.Color(0x00000000);

  /// The page [cut]'s rows are laid on here: [paper] with them where the
  /// route lays one — a stage's, a canvas-size film's, the picture 「다른
  /// 이름으로 저장」 writes — and else the [ground] the picture is made on,
  /// as the rows' paper; nothing under them on a clear one.
  ///
  /// ⚖️THE GROUND IS THE PAPER OF A PICTURE THAT LAYS NONE — what a blend
  /// over its backdrop and an adjustment read below the rows, as on the
  /// canvas they read its paper (↩️the old composite laid the ground as its
  /// tree's bottom row, `onUnderlay`). So a still and a panel of one frame
  /// through one view on one paper are one picture
  /// (`a_film_frame_is_the_frame_playback_shows_test`). My call, not the
  /// user's.
  ///
  /// A page with no paper reads as the screen's does ([PlaybackRig
  /// .framePictures]): a track over the stage, on the project's paper
  /// unpainted, is the picture playback made of it.
  FramePage _pageOf(Cut cut, ui.Color ground, ProjectBackground? paper) {
    final under =
        paper ??
        (ground.a > 0 ? ProjectBackground.color(ground.toARGB32()) : null);
    return (
      canvasSize: cut.canvasSize,
      pasteboardReach: _film().pasteboardReach,
      paintPaper: under != null,
      paperBackground: under ?? session.projectSettings.projectBackground,
      look: null,
    );
  }

  /// [cut]'s frame [frameIndex] on [page], with the onion's [ghosts] in it
  /// as they lie: what the engine keeps its picture under ([frameOnTheEngine]).
  static DemandedPicture _frameOn(
    Cut cut,
    int frameIndex,
    FramePage page, {
    FrameGhosts ghosts = FrameGhosts.none,
  }) => (
    cut: cut,
    frameIndex: frameIndex,
    paintPaper: page.paintPaper,
    ghosts: ghosts,
  );

  /// [nodes] — a tree of [cut]'s frame [frameIndex] — shot through [view]
  /// ([frameOnTheEngine]) at [outputSize], on [ground] — this renderer's own
  /// unless another is named ([_clear]) — with [paper] laid with the rows
  /// ([_pageOf]), cut at the canvas's edge where [cutsToTheCanvas] says,
  /// the [picturesOver] over it ([ShotOver]), and [over] laid over all of
  /// it: a frame on the engine, for the caller to free — or to read back as
  /// a picture ([pictureOfShot]).
  Future<GpuShown> _shot(
    Cut cut,
    int frameIndex,
    List<CompositeNode<CanvasStackRow>> nodes, {
    required CameraView view,
    CanvasSize? outputSize,
    ui.Color? ground,
    ProjectBackground? paper,
    FrameGhosts ghosts = FrameGhosts.none,
    bool cutsToTheCanvas = true,
    List<ShotOver> picturesOver = const [],
    CameraOverlayPass? over,
  }) {
    final on = ground ?? this.ground;
    final page = _pageOf(cut, on, paper);
    return frameOnTheEngine(
      session,
      pictures: session.playbackRig.framePictures,
      nodes: _asWritten(nodes),
      frame: _frameOn(cut, frameIndex, page, ghosts: ghosts),
      page: page,
      view: view,
      output: outputSize ?? view.frameSize,
      ground: on,
      cutsToTheCanvas: cutsToTheCanvas,
      picturesOver: picturesOver,
      over: over,
      looks: _looks,
    );
  }

  /// [task]'s tree as the canvas stacks it ([EditingCanvas.stackAt]) — of
  /// the cut as this render sees it ([_cutForRender]), no row live — with
  /// each onion row's [ghosts] directly under its drawing where some are
  /// given.
  List<CompositeNode<CanvasStackRow>> _nodesFor(
    ExportFrameTask task, {
    Map<LayerId, List<CutFrameCompositeGhost>>? ghosts,
  }) => session.editingCanvas
      .stackAt(
        cut: task.cut,
        stackCut: _cutForRender(task.cut),
        frameIndex: task.frameIndex,
        drawingLayerId: null,
        ghosts: ghosts,
      )
      .nodes;

  /// [rows] — a tree of the cut [task]'s frame is made of, as this render
  /// sees it ([_cutForRender]) — as the canvas stacks them
  /// ([EditingCanvas.stackOfRows]).
  List<CompositeNode<CanvasStackRow>> _stackOf(
    ExportFrameTask task,
    List<CompositeNode<CutFrameCompositeRow>> rows,
  ) => session.editingCanvas.stackOfRows(
    task.cut,
    task.frameIndex,
    rows,
    stackCut: _cutForRender(task.cut),
  );

  /// Whether [cut]'s cel of [layer] at [frame] shows anything — the
  /// store's own word for it ([BrushFrameStore.celHasRenderableContent]).
  bool _hasArtwork(Cut cut, Layer layer, Frame frame) =>
      session
          .keysOfCel(cut, layer.id, frame.id)
          .any(session.renderCaches.brushFrameStore.celHasRenderableContent);

  /// The cel whose picture [layer]'s [cel] shows at [frameIndex]: a
  /// movie's, the movie cel of that position ([resolveExposedFrameAt]) —
  /// [cel] itself for any other row, or where [frameIndex] shows another.
  ///
  /// 🗣️F-700 (유저 2026-12-12, 「최대한 법/규칙 통일하면서」): a movie's
  /// cel has no pixels of its own, and the list of cels already counts it
  /// drawn (`LayerStack.celHoldsAPicture`). ↩️Laid as the cel itself, a
  /// named movie cel the list counted wrote no file (F-700 검증 ③, 12-12).
  static Frame _shownAt(Layer layer, Frame cel, int frameIndex) {
    final shown = resolveExposedFrameAt(layer, frameIndex);
    return shown != null && movieCelOf(shown.id)?.held == cel.id
        ? shown
        : cel;
  }

  /// The multi-track layout, built once per export run (the project is
  /// frozen while a run streams).
  List<StoryboardTimelineLayoutEntry>? _stackLayout;

  List<StoryboardTimelineLayoutEntry> get _layout =>
      _stackLayout ??= buildStoryboardTimelineLayout(_film());

  /// [trackId]'s transition spans as the composite takes them, its row's
  /// eye as this renderer's [_film] has it
  /// (`Transitions.compositedSpansOfTrack`).
  List<TransitionSpan> _spansOfTrack(TrackId trackId) =>
      session.transitions.compositedSpansOfTrack(
        _film().tracks.where((track) => track.id == trackId).firstOrNull,
      );

  /// [task]'s cut in [_layout] — its place on its own TRACK axis, which a
  /// transition, its screen and the stack are all read against. Null for a
  /// cut the layout does not hold.
  StoryboardTimelineLayoutEntry? _entryOf(ExportFrameTask task) =>
      _layout.where((entry) => entry.cutId == task.cut.id).firstOrNull;

  /// [_layout] as [task] draws it: its cut the one it was handed, where the
  /// layout holds the project's — a stack or a transition lays every cut
  /// it reads off the layout, and a film of the Cels tab is its cut with
  /// the rows it holds shown and the rest hidden (`_filmCutOf`).
  ///
  /// 🗣️F-618 ① (유저 2026-11-19): 「캔버스 보이는대로가아니라」 — the film
  /// is drawn of the rows its label picks. ↩️A camera-size film (its size's
  /// default) and a transition's frame drew the project's cut, the canvas's
  /// eyes and all, and only a canvas-size frame of one cut drew the film's
  /// (F-618 ①, the Surface's release, 2026-11-19).
  List<StoryboardTimelineLayoutEntry> _layoutOf(ExportFrameTask task) {
    final own = _entryOf(task);
    if (own == null || identical(own.cut, task.cut)) {
      return _layout;
    }
    return [
      for (final entry in _layout)
        if (identical(entry, own))
          StoryboardTimelineLayoutEntry(
            trackId: entry.trackId,
            cutId: entry.cutId,
            trackIndex: entry.trackIndex,
            cutIndex: entry.cutIndex,
            startFrame: entry.startFrame,
            endFrame: entry.endFrame,
            duration: entry.duration,
            cut: task.cut,
          )
        else
          entry,
    ];
  }

  /// One composited frame. [ExportSizeMode.canvas] renders the identity
  /// camera over the cut's own canvas size (centered, zoom 1, no rotation),
  /// which is exactly the raw canvas at 1:1 pixels on the white paper.
  /// [outputSize] scales the same view down (storyboard thumbnails); null
  /// exports at full size.
  ///
  /// No SE name tags (R5b): a compositing source stays clean, as a PNG
  /// sequence stays unposed and unfaded, and a thumbnail has no room for
  /// them. A film burns them in ([renderVideoFrame]). ↩️A flag drew them
  /// here for the export window's preview of a film, which draws the film's
  /// own frame now (export-film-preview-is-not-the-film).
  Future<ui.Image> renderComposite(
    ExportFrameTask task,
    ExportSizeMode mode, {
    CanvasSize? outputSize,
  }) async {
    _startFrame();
    final nodes = await _cutNodes(task, _stillChainOf(task));
    return pictureOfShot(
      () => _shot(
        task.cut,
        task.frameIndex,
        nodes,
        view: _viewFor(task.cut, task.frameIndex, mode),
        outputSize: outputSize,
      ),
    );
  }

  /// [task]'s frame as the canvas shows it, in [mode]'s view of it — the
  /// picture a person asks for by hand (「다른 이름으로 저장」, the export
  /// window's image tab), where [renderComposite] is a film's: the rows with
  /// their onion ghosts ([_nodesAsShown]), and over them what the canvas
  /// draws on the picture's own pixels ([_shownOver]). [paper] is laid under
  /// the rows as the canvas lays it, and a guide that names no colour of its
  /// own is drawn in [guideInk].
  ///
  /// 🗣️F-547 (유저 2026-11-03): 「다른이름저장은 진짜 보이는대로 출력이니까
  /// 가이드던 어니언스킨이던 뭐던 화면 보이는 그대로 캔버스사이즈로 크롭해서
  /// 출력하도록 … 심플하게 구현하기만 하면됨」 · 「출력탭 이미지저장도 마찬가지」.
  ///
  /// ⛔Not a capture of the screen, though that reads simpler: the screen is
  /// the view's — cut at the panel's edges and at its zoom. It is what the
  /// canvas draws from, drawn by what draws it, at the file's pixels; what
  /// the canvas has hidden is in no picture of it.
  ///
  /// A picture of the caller's own to dispose, read back once of
  /// [asShownFrame]'s frame: what a panel shows of the file.
  Future<ui.Image> renderAsShown(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required ui.Color guideInk,
    CanvasSize? outputSize,
    ProjectBackground? paper,
  }) async => _handed(
    await asShownFrame(
      task,
      mode,
      guideInk: guideInk,
      outputSize: outputSize,
      paper: paper,
    ),
  );

  /// [renderAsShown]'s frame, on the engine — the one a writer takes —
  /// held till the frame after the next is asked ([_heldShot]).
  Future<GpuShown> asShownFrame(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required ui.Color guideInk,
    CanvasSize? outputSize,
    ProjectBackground? paper,
  }) async {
    _startFrame();
    final cut = task.cut;
    final view = _viewFor(cut, task.frameIndex, mode);
    await _hydrate(cut, task.frameIndex);
    return _heldShot(
      () => _shot(
        cut,
        task.frameIndex,
        _nodesAsShown(task),
        view: view,
        outputSize: outputSize,
        paper: paper,
        ghosts: _ghostsInPlace ? FrameGhosts.inPlace : FrameGhosts.none,
        picturesOver: [
          _shotTagsOf(task),
          if (!_ghostsInPlace) _ghostsOver(task),
        ],
        over: _shownOver(task, view, guideInk),
      ),
    );
  }

  /// Whether the canvas lays the onion's ghosts each directly under its
  /// row's drawing ([OnionSkinPlacement.inPlace]) — else over the frame's
  /// every row and its shot's name tags ([_ghostsOver]).
  bool get _ghostsInPlace =>
      session.onionSkin.settings.value.placement == OnionSkinPlacement.inPlace;

  /// [task]'s tree under the V row's chain, as [renderComposite] lays it,
  /// with each onion ghost directly under its row's drawing where the
  /// canvas lays them there ([_ghostsInPlace]).
  List<CompositeNode<CanvasStackRow>> _nodesAsShown(ExportFrameTask task) =>
      underTheCutsFx(
        _nodesFor(task, ghosts: _ghostsInPlace ? _ghostsOf(task) : null),
        _stillChainOf(task),
      );

  /// The onion ghosts of [task]'s frame, each onion row's under its id — of
  /// the cut as this render sees it, so a chain the render leaves off
  /// ([_cutForRender]) is off them too.
  Map<LayerId, List<CutFrameCompositeGhost>> _ghostsOf(ExportFrameTask task) =>
      session.onionSkin.ghostsAt(
        _cutForRender(task.cut),
        task.frameIndex,
        null,
      );

  /// [task]'s onion ghosts by themselves ([ghostsAlone]), as the canvas
  /// lays them over its frame where they lie on top — as this run's files
  /// write them ([_asWritten]).
  ShotOver _ghostsOver(ExportFrameTask task) => (
    of: FrameGhosts.alone,
    nodes: _asWritten(
      _stackOf(
        task,
        ghostsAlone(
          cut: _cutForRender(task.cut),
          frameIndex: task.frameIndex,
          ghosts: _ghostsOf(task).values.expand((ghosts) => ghosts),
        ),
      ),
    ),
    shot: null,
  );

  /// What the canvas draws over [task]'s picture on the picture's own
  /// pixels, through [view], in the order it stacks them (`_overlayStack`):
  /// the guides, the screens one-sided transitions
  /// lay, the camera's path and the dim of its view. Null where it shows none
  /// of them.
  ///
  /// ⛔Not what it draws at the screen's size whatever the zoom — a guide's
  /// handles and names, a row's path, the crosses in time, a box, the camera
  /// frame's hairline and cross: 🗣️F-547
  /// 「카메라에 서있을때 조작 나오는거라던가도 출력되버리면 상관없고 딱히 결과적으로
  /// 그런 픽셀사이즈가 아닌건 출력안된다해도 상관없음」.
  ///
  /// ⚠️Nor an O.L's other cut, or the thinning that makes room for it (the
  /// canvas's fade wash): a picture of two cuts is the film's, and this is
  /// the one cut as it stands — my call, not the user's, for 「심플하게」.
  CameraOverlayPass? _shownOver(
    ExportFrameTask task,
    CameraView view,
    ui.Color guideInk,
  ) {
    final cut = task.cut;
    final veils = _veilsOf(task);
    return _laidOver([
      _guideLinesOver(
        cut,
        [
          for (final guide in cut.guides.guides)
            if (guide.visible) guide,
        ],
        view,
        guideInk,
      ),
      if (veils.isNotEmpty)
        (canvas, _) => paintTransitionVeils(
          canvas,
          session.pasteboardOf(cut.canvasSize).rect,
          veils,
        ),
      _cameraPathShown(task, view),
      _cameraDimShown(task),
    ]);
  }

  /// [task]'s camera path as the canvas draws it off the camera's row
  /// ([CameraPathOverlay.standing]): as the canvas's camera path settings
  /// say, around [task]'s frame where they keep to it — its lines as large
  /// on the picture as the canvas prints them there
  /// ([CameraPathOverlay.printedAt]), and its labels as large in the file
  /// [view] makes as a camera at 1 writes them. Null where it draws none.
  ///
  /// A file of the canvas writes the labels as the canvas draws them; a
  /// file of the camera's frame writes them one size in every frame, as it
  /// always did, where the canvas keeps them one size on the picture
  /// (camera-key-names-break-at-the-second-key-on-the-canvas-Q1, 유저
  /// 2026-12-13 「출력될 물건이라 이렇게 멋대로 작아지면안됨」).
  CameraOverlayPass? _cameraPathShown(ExportFrameTask task, CameraView view) {
    final settings = CameraPathSettings.settings.value;
    if (settings.show == CameraPathShow.off) {
      return null;
    }
    final (:from, :to) = settings.framesShownAt(task.frameIndex);
    return _cameraPathOver(
      task.cut,
      (lines: _poseAt(task).scale, words: view.pose.scale),
      from: from,
      to: to,
    );
  }

  /// The camera view's dim over [task]'s picture, round the frame the camera
  /// stands in there, where the view is on. The eye is the switch: closed,
  /// the picture has none. Null where there is none.
  CameraOverlayPass? _cameraDimShown(ExportFrameTask task) {
    final view = session.cameraViewMode;
    final dim = view.dim.value;
    if (!view.enabled.value || dim <= 0) {
      return null;
    }
    final frame = ui.Path()
      ..addPolygon(
        cameraFrameCornersInCanvas(
          pose: _poseAt(task),
          cameraFrameSize: session.camera.cameraFrameSize,
        ),
        true,
      );
    final stage = task.cut.canvasSize.canvasRect.size;
    return (canvas, _) => paintCameraDim(canvas, stage, frame, dim);
  }

  /// The camera's pose at [task]'s frame, as this render sees the camera
  /// ([_viewFor]).
  CameraPose _poseAt(ExportFrameTask task) => session.camera.cameraPoseForCut(
    _cutForRender(task.cut),
    task.frameIndex,
  );

  /// What [renderAsShown] lays over [task]'s rows, as a row of its own over
  /// a file that keeps them apart ([frameRows]) — the ghosts with the rest,
  /// wherever they lie in the picture, as no row of the file holds one; so
  /// a person who wants the rows alone hides one row. Null where the canvas
  /// shows nothing over them.
  ExportLayerRow? rowShownOver(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required ui.Color guideInk,
  }) {
    final cut = task.cut;
    final view = _viewFor(cut, task.frameIndex, mode);
    final over = _shownOver(task, view, guideInk);
    // The SE rows' name tags stand in the shot, over every row the file
    // keeps apart, and no row of the file holds one: shown over them and
    // under the ghosts, as the canvas lays them ([_shotTagsOf]).
    final names = _shotTagsOf(task);
    final ghosts = _ghostsOver(task).nodes;
    final store = session.renderCaches.brushFrameStore;
    if (over == null &&
        names.nodes.isEmpty &&
        stackOfDrawnCels(
          ghosts,
          drawn: store.celHasRenderableContent,
        ).isEmpty) {
      return null;
    }
    return ExportLayerRow(
      name: AppText.notation.exOnScreen,
      draw: () async {
        await _hydrate(cut, task.frameIndex);
        return _pixelsOfShot(_shot(
          cut,
          task.frameIndex,
          const [],
          view: view,
          ground: _clear,
          picturesOver: [names, _ghostsOver(task)],
          over: over,
        ));
      },
    );
  }

  /// [task]'s frame as the rows a layered file keeps apart, bottom-up — the
  /// cut's own rows, as its layer list holds them (I-117-Q2, 유저
  /// 2026-10-22: 「층을 지키고 그 효과는 뺀다」): a folder, a folder of the
  /// file with what is in it, 통과 kept 통과; a row that paints, its picture
  /// here — its pose and its effects on it, drawn by itself on nothing
  /// through the view [renderComposite] looks through, whole and in no
  /// blend — laid by its own strength and blend; an adjustment row, a row of
  /// no picture under its name ([leftOutOfRows]). Each keeps its eye: a
  /// hidden row is in the file, hidden. Under them all, the ground
  /// [renderComposite] lays them on and [paper] with it, where there is
  /// either.
  ///
  /// ⚠️It starts no frame: drawn after [renderComposite]'s picture of the
  /// same frame, as [celGroupRows] is after its cel's.
  List<ExportLayerNode> frameRows(
    ExportFrameTask task,
    ExportSizeMode mode, {
    ProjectBackground? paper,
  }) {
    final frameIndex = task.frameIndex;
    final view = _viewFor(task.cut, frameIndex, mode);
    // A picture of the file: what [laid] hands over, by itself on [ground],
    // through the view and cut at the canvas's edge as the frame is
    // ([_shot]).
    Future<StillPixels> drawn(
      ui.Color ground, {
      List<CompositeNode<CanvasStackRow>> Function()? laid,
      ProjectBackground? paper,
    }) async {
      await _hydrate(task.cut, frameIndex);
      return _pixelsOfShot(_shot(
        task.cut,
        frameIndex,
        laid?.call() ?? const [],
        view: view,
        ground: ground,
        paper: paper,
      ));
    }

    final cut = _cutForRender(task.cut);
    final childrenOf = <LayerId?, List<ExportLayerNode>>{};
    for (final layer in cut.layers) {
      final ExportLayerNode? node;
      if (layer.kind.groupsLayers) {
        node = ExportLayerFolder(
          name: layer.name,
          opacity: resolveFolderOpacityAt(
            folder: layer,
            frameIndex: frameIndex,
          ),
          blendMode: layer.blendMode,
          visible: layer.isVisible,
          // Photoshop clips as the row does (I-92).
          clipped: clipsToLayerBelow(layer),
          children: childrenOf.remove(layer.id) ?? const [],
        );
      } else if (layer.kind.filtersBelow) {
        node = ExportLayerRow(
          name: layer.name,
          opacity: resolveLayerEffectiveOpacityAt(
            layer: layer,
            frameIndex: frameIndex,
          ),
          blendMode: layer.blendMode,
          visible: layer.isVisible,
          draw: () => drawn(_clear),
        );
      } else {
        node = switch (layerDrawingAt(
          cut: cut,
          layer: layer,
          frameIndex: frameIndex,
        )) {
          null => null,
          final drawing => ExportLayerRow(
            name: layer.name,
            opacity: drawing.render.opacity,
            blendMode: drawing.render.blendMode,
            visible: layer.isVisible,
            clipped: clipsToLayerBelow(layer),
            draw: () => drawn(
              _clear,
              laid: () => _laidAlone(task, layer, drawing),
            ),
          ),
        };
      }
      if (node != null) {
        (childrenOf[layer.folderId] ??= []).add(node);
      }
    }
    return [
      if (ground.a > 0 || paper != null)
        ExportLayerRow(
          name: AppText.notation.exBackground,
          draw: () => drawn(ground, paper: paper),
        ),
      ...?childrenOf[null],
    ];
  }

  /// [layer]'s [drawing] in [task]'s frame by itself — whole, in no blend,
  /// its pose and its effects on it, reading the rows they name as the
  /// film reads them ([readingTheirRows]), its cel number with them
  /// ([celNumberedRow]), cut by the matte it is shown through
  /// ([cutByItsMatte]): the picture a layered file lays by the row's own
  /// strength and blend ([frameRows]). Nothing where it exposes no cel
  /// here, or one with nothing on it.
  List<CompositeNode<CanvasStackRow>> _laidAlone(
    ExportFrameTask task,
    Layer layer,
    ({Frame? frame, ResolvedRowRender render}) drawing,
  ) {
    final cut = task.cut;
    final frame = drawing.frame;
    if (frame == null || !_hasArtwork(cut, layer, frame)) {
      return const [];
    }
    // Read off the cut as the file lays it ([_cutForRender]): a folder's
    // chain no row of the file holds is out of a map or a matte as it is out
    // of the file — I-117-Q2 「층을 지키고 그 효과는 뺀다」.
    final laidOut = _cutForRender(cut);
    return _stackOf(
      task,
      readingTheirRows(
        [
          for (final node in celNumberedRow(
            paint: paintedThrough(drawing.render.effects),
            rowOf: (paint) => CutFrameCompositeEntry(
              layer: layer,
              frame: frame,
              opacity: paint.opacity,
              blendMode: paint.blendMode,
              placement: drawing.render.placement,
              effects: paint.effects,
            ),
            writingOf: () => celNumberWriting(row: layer, drawing: frame),
            paper: cut.canvasSize,
            // By itself in its picture: the file clips the picture, not a
            // node — but its matte cuts it here, letters and all.
            asOnePicture: trackMatteOf(laidOut.layers, layer) != null,
            cel: celLaid(layer: layer, frame: frame),
            placement: drawing.render.placement,
          ))
            cutByItsMatte(
              laidOut,
              layer,
              node,
              frameIndex: task.frameIndex,
              liveLayerId: null,
            ),
        ],
        cut: laidOut,
        frameIndex: task.frameIndex,
        liveLayerId: null,
      ),
    );
  }

  /// What a file that keeps [task]'s rows apart leaves out of them
  /// ([keepsRowsApart]) — every adjustment row, whose filter no row of the
  /// file holds, every folder whose effects are on here or whose matte
  /// would cut what it holds as one, and the V row
  /// whose chain a picture of the frame would lay ([_trackChainOf]) — each
  /// said as a PSD's reader says what it could not bring in. None where the
  /// file is the picture alone.
  ///
  /// 🗣️I-117-Q2 (유저 2026-10-22): 「내보내기가 끝나면 무엇이 빠졌는지
  /// 알린다(PSD 를 읽을 때 못 담은 것을 알리듯이)」.
  List<ImportWarning> leftOutOfRows(ExportFrameTask task) => [
    if (keepsRowsApart) ...[
      for (final layer in task.cut.layers)
        if (layer.kind.filtersBelow)
          unsupportedLayerKind(layer.name)
        else if (layer.kind.groupsLayers) ...[
          if (resolveFolderEffectsAt(
            folder: _asOutput(layer),
            frameIndex: task.frameIndex,
          ).isNotEmpty)
            layerEffectsNotApplied(layer.name),
          if (trackMatteOf(task.cut.layers, layer) != null)
            trackMatteNotApplied(layer.name),
        ],
      // The V row's chain lies over the whole picture, as a folder's does
      // over what it holds ([_stillChainOf]).
      if (session.trackOwningCut(task.cut.id) case final track?
          when _trackChainOf(task).isNotEmpty)
        layerEffectsNotApplied(track.name),
    ],
  ];

  /// [cut]'s rows at [frameIndex] over the canvas [region], a pixel a
  /// pixel — a camera standing square over it ([cameraViewOver]), and the
  /// pasteboard it takes in kept — as a frame on the engine and the rect it
  /// shows ([RegionShot]), for the caller to free: what a merge lays as the
  /// one cel its rows become (`merge_layer_rows`), read back where its ink
  /// is and nowhere else (`inkOfFrame`).
  ///
  /// ↩️It was a panel's picture too — at a panel's width, through the
  /// camera where no region was given — until a panel was cut from the
  /// frame's one picture (F-533-Q8, `PanelPictures`).
  ///
  /// ↩️`renderOver` read the frame back WHOLE as a picture, which the merge
  /// made a GPU picture again and rastered back a block at a time
  /// (🔬2026-11-14: the default canvas's wall is 7020×4962 — 139 MB a cel,
  /// 41 s for thirteen cels of a 20×20 sheet under load). The cel it lays
  /// now holds the engine's `straight` of the frame where the old road held
  /// Flutter's unpremultiply of it: 🔬over every alpha × every colour byte
  /// its tiles and its alpha are the same, what it SHOWS is the frame to the
  /// byte either way, and the stored colour is one level apart in 1,877 of
  /// 65,280 pixels (alphas 6–252, the even ones) — 🧭관제 2026-11-14 ⏳
  /// 「받는다 — 풀기가 두 벌이던 것이 엔진 한 벌이 된다」, which the user
  /// can turn back.
  ///
  /// Drawn over what of [region] the frame's world reaches ([_shotOver]),
  /// and null where it reaches none of it.
  Future<RegionShot?> frameOver(
    CutApart from,
    int frameIndex,
    ui.Rect region,
  ) async {
    assert(
      layerFx == null && !keepsRowsApart,
      'a picture drawn apart is the film\'s, its rows as they stand',
    );
    _startFrame();
    final drawn = treeDrawnApart(from, frameIndex);
    await session.movieCels.hydrateApart(from.of, drawn, keeps: this);
    return _shotOver(
      from.cut,
      frameIndex,
      session.editingCanvas.stackOfRows(from.cut, frameIndex, drawn),
      region,
    );
  }

  /// [cels] of [cut]'s [row] stacked bottom → top over the canvas [region]
  /// as the canvas stacks rows — each a row of its own, as it is: no look of
  /// the row's, in the normal blend at full strength — through the camera
  /// [frameOver] stands, as a frame on the engine for the caller to free:
  /// what a block merge lays as the one cel the cels become, and a merge of
  /// two layers in a cel as the one they do, the cel holding those two
  /// (`merge_layer_rows`). Drawn over what of [region] their world reaches,
  /// as [frameOver] is.
  Future<RegionShot?> frameOfCels(
    Cut cut,
    LayerId row,
    List<({FrameId cel, CelLayers layers})> cels,
    ui.Rect region,
  ) {
    _startFrame();
    return _shotOver(cut, 0, [
      for (final (:cel, :layers) in cels)
        ...celAsItself(
          session.brushFrameKeyForCut(cut, row, PictureId.first(cel)),
          layers: layers,
        ),
    ], region);
  }

  /// [nodes] — [cut]'s frame [frameIndex] — shot square over what of the
  /// canvas [region] the frame's world reaches ([_worldOf]), a pixel a
  /// pixel, the pasteboard kept: past its world a frame holds nothing. Null
  /// where its world reaches none of [region].
  ///
  /// 🔬Card a-rider-bake-draws-the-whole-wall-a-cel (저장 11-16, Surface):
  /// a bake drew each cel over the whole wall — 7020×4962 on the default
  /// canvas — ≈125 ms to draw and ≈60 ms to read which of its pixels are
  /// clear, for a 28-pixel ink. ⛔Not the ink's own box: what a frame is
  /// drawn over is where it stands, the page and every row's content as far
  /// as its chain reaches — the one law its picture is kept over.
  Future<RegionShot?> _shotOver(
    Cut cut,
    int frameIndex,
    List<CompositeNode<CanvasStackRow>> nodes,
    ui.Rect region,
  ) async {
    final over = (await _worldOf(cut, frameIndex, nodes)).intersect(region);
    if (over.isEmpty) {
      return null;
    }
    final frame = await _shot(
      cut,
      frameIndex,
      nodes,
      view: cameraViewOver(over),
      cutsToTheCanvas: false,
    );
    return (frame: frame, over: over);
  }

  /// The world [nodes] — [cut]'s frame [frameIndex] on this renderer's
  /// ground — stand in ([StackedFrame.extent]): the page and every row's
  /// content as far as its chain reaches, which the engine keeps the
  /// frame's picture over. Its cels are read as the shot reads them — as
  /// written ([_asWritten]), as looks held for the frame ([_looks]) — and
  /// one that would not read stops the frame with why, as the shot's
  /// making stops it (`FramePictures.make`).
  ///
  /// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-
  /// a-read (공통 12-18): a cel that would not read was drawn without, and
  /// a frame of it alone reached no world — the shot never asked, and a
  /// bake laid its cel as an empty one and landed (an fx RASTERIZE of a
  /// row whose one cel's file blinked).
  Future<ui.Rect> _worldOf(
    Cut cut,
    int frameIndex,
    List<CompositeNode<CanvasStackRow>> nodes,
  ) async {
    final written = _asWritten(nodes);
    final pictures = session.playbackRig.framePictures;
    final page = _pageOf(cut, ground, null);
    final frame = _frameOn(cut, frameIndex, page);
    final ahead = await pictures.readInStack(
      written,
      frame,
      page: page,
      looks: _looks,
    );
    final drawn = pictures.drawingNow(
      written,
      frame,
      page: page,
      looks: _looks,
      ahead: ahead,
    );
    if (drawn.missed case (final missed, final stack)) {
      Error.throwWithStackTrace(missed, stack);
    }
    return drawn.frame.extent;
  }

  /// [nodes] as this run's files write them ([celsAsWritten]).
  List<CompositeNode<CanvasStackRow>> _asWritten(
    List<CompositeNode<CanvasStackRow>> nodes,
  ) => celsAsWritten(nodes, leaveOut: leaveOut);

  /// What a render of [cut] at [frameIndex] looks through in [mode]: its
  /// camera there, or the whole canvas — a camera standing square over all
  /// of it, at its own size.
  ///
  /// The camera is the RENDER's ([_cutForRender]): the camera row's switch
  /// as the screen shows it, and off under an output's 끔 ([layerAsOutput],
  /// I-65-Q11).
  CameraView _viewFor(Cut cut, int frameIndex, ExportSizeMode mode) =>
      switch (mode) {
        ExportSizeMode.camera => session.camera.cameraViewForCut(
          _cutForRender(cut),
          frameIndex,
          cameraLook,
        ),
        ExportSizeMode.canvas => cameraViewOver(cut.canvasSize.canvasRect),
      };

  /// [task]'s tree ([_nodesFor]) under the V row's [trackEffects]
  /// ([underTheCutsFx]) — asked once the movie pictures it shows are in
  /// ([_hydrate]): where a movie's picture was laid is where its row lies.
  Future<List<CompositeNode<CanvasStackRow>>> _cutNodes(
    ExportFrameTask task,
    List<ResolvedLayerEffect> trackEffects,
  ) async {
    await _hydrate(task.cut, task.frameIndex);
    return underTheCutsFx(_nodesFor(task), trackEffects);
  }

  /// [task]'s SE rows' name tags as a film burns them in: their shot's
  /// own picture over the frame (`FrameGhosts.nameTags`, as the screens
  /// lay it — 🗣️F-651), outside the V row's chain, where the cut's camera
  /// stands on its canvas at the frame as this render sees the camera.
  ShotOver _shotTagsOf(ExportFrameTask task) {
    final camera = _viewFor(task.cut, task.frameIndex, ExportSizeMode.camera);
    return (
      of: FrameGhosts.nameTags,
      nodes: session.editingCanvas.nameTagsInTheShotAt(
        task.cut,
        task.frameIndex,
      ),
      shot: shotPlacement(camera.pose, camera.frameSize),
    );
  }

  /// The BACKDROP ground (R3b) under a video frame — null when nothing is
  /// laid down at all, which is what [preserveAlpha] asks for.
  ///
  /// ⛔THE GROUND IS THE VIDEO'S FLOOR AND THE GUARD IS THE MASTER'S. An
  /// opaque codec bakes the stage's floor everywhere the picture leaves
  /// uncovered — gap frames, a posed stage sliding off, a fade thinning
  /// the stack away — while an alpha master must stay transparent. Four
  /// renders wrote the pair out, and one that forgot the guard bakes an
  /// opaque floor into a master somebody asked to keep clear.
  ///
  /// A VALUE, read once into what the frame is made of ([_frameOf]).
  ui.Color? _backdropGround({required bool preserveAlpha}) {
    final project = _film();
    // A backdrop that is NONE (F-114) prints nothing, the way an alpha
    // master leaves it out: the plane is not there.
    if (preserveAlpha || project.backdropNone) {
      return null;
    }
    return ui.Color(project.backdropArgb);
  }

  /// A video FRAME that is made of [made] and of nothing else: the one held
  /// under it, made on the engine of what [laid] says lies on it
  /// ([_stacked]) — and the renderer's own.
  ///
  /// 🚨A FRAME MADE OF WHAT THE FRAME BEFORE IT WAS MADE OF IS THAT FRAME'S
  /// PICTURE — not one like it: the same frame, handed again, and the same
  /// image of it ([_handed], `ui.Image.isCloneOf`). So whoever takes the
  /// frames can tell without looking at a pixel that it has these already,
  /// and a hold costs what the encoder charges to see a frame twice.
  ///
  /// ⚠️[laid] is handed [made] AND NO MORE — a function of this library's
  /// top level, with no renderer to read from — so what a frame is keyed by
  /// is all it can be made from. A value that reached the frame and not the
  /// key would be a held frame shown where the picture moved.
  Future<GpuShown> _frameOf<T extends Object>(
    T made, {
    required int width,
    required int height,
    required _LaidInFrame Function(T made) laid,
  }) => _onTheEngine(_pictures).of((T, made), () async {
    final export = await appGpuExportKernels.ready;
    final frame = _stacked(export, width, height, laid(made));
    try {
      await frame.standing();
      return frame;
    } on Object {
      frame.free();
      rethrow;
    }
  });

  /// What [draw] draws on a raster of [width] × [height], on the engine
  /// ([drawnOnTheEngine]) — held under [props], what it is drawn from
  /// ([_drawn]): the renderer's own.
  Future<GpuShown> _drawnOver(
    Object props,
    int width,
    int height,
    void Function(ui.Canvas canvas) draw,
  ) => _onTheEngine(_drawn).of(
    (props, width, height),
    () async => drawnOnTheEngine(
      await appGpuExportKernels.ready,
      width,
      height,
      draw,
    ),
  );

  /// [task]'s cut's picture through [view] at [outputSize] — under the V
  /// row's [trackEffects], its SE rows' name tags over it [withItsNames]
  /// ([_shotTagsOf]), on [ground] with [paper] laid with its rows ([_shot])
  /// — held ([_pictures]) under the keys the engine keeps its pictures by
  /// ([FramePictures.keyOfLooks]) — the tags' with where their shot lies —,
  /// the ground, and [route]: whatever of the shot those keys do not say —
  /// which of the renders it is, the view it is drawn through and its size.
  /// The renderer's own: nobody it is handed to disposes it.
  ///
  /// Cut at its canvas's edge: a film shows no pasteboard, and a picture of
  /// a sequence is one of its frames.
  Future<GpuShown> _cutPicture(
    ExportFrameTask task,
    CameraView view, {
    required Object route,
    CanvasSize? outputSize,
    List<ResolvedLayerEffect> trackEffects = const [],
    bool withItsNames = false,
    ui.Color? ground,
    ProjectBackground? paper,
  }) async {
    final cut = task.cut;
    final nodes = await _cutNodes(task, trackEffects);
    final tags = withItsNames ? _shotTagsOf(task) : null;
    final on = ground ?? this.ground;
    final page = _pageOf(cut, on, paper);
    final pictures = session.playbackRig.framePictures;
    final key = pictures.keyOfLooks(
      nodes,
      _frameOn(cut, task.frameIndex, page),
      _looks,
      page: page,
    );
    final named = switch (tags) {
      null => null,
      (of: _, :final nodes, :final shot) => (
        pictures.keyOfLooks(
          nodes,
          nameTagsPictureOf(cut, task.frameIndex),
          _looks,
        ),
        shot,
      ),
    };
    // The frame shows these cels whether its picture is made or handed
    // again: a held one reads none of them, and the frame after it that
    // changes one row would read every row again.
    _looks.carry(stackedCelsOf(nodes), canvasSize: page.canvasSize);
    return _onTheEngine(_pictures).of(
      (route, key, named, on),
      () => _shot(
        cut,
        task.frameIndex,
        nodes,
        view: view,
        outputSize: outputSize,
        ground: on,
        paper: paper,
        picturesOver: [?tags],
      ),
    );
  }

  /// [cut]'s picture at [frameIndex] over its whole canvas, its paper laid
  /// with its rows on this renderer's ground, under the V row's
  /// [trackEffects] and the SE rows' name tags — a canvas-size video
  /// frame's picture, at [outputSize] where one is asked. The presentation
  /// render: the アフレコ name tags belong in the video (their row's eye is
  /// the switch).
  ///
  /// 🗣️export-film-preview-is-not-the-film-Q1 (유저 2026-11-04: 「깐다 —
  /// 카메라 크기와 같게」): the paper is laid here as the stage's is in a
  /// camera-size frame ([_stackUnit]). ↩️A canvas-size film stood on the
  /// ground alone — white, or nothing in an alpha master — whatever the
  /// paper was.
  Future<GpuShown> _canvasPicture(
    Cut cut,
    int frameIndex,
    List<ResolvedLayerEffect> trackEffects, {
    CanvasSize? outputSize,
  }) {
    final view = _viewFor(cut, frameIndex, ExportSizeMode.canvas);
    return _cutPicture(
      ExportFrameTask(cut: cut, frameIndex: frameIndex),
      view,
      route: ('canvas', view, outputSize),
      outputSize: outputSize,
      trackEffects: trackEffects,
      withItsNames: true,
      paper: session.projectSettings.projectBackground,
    );
  }

  /// A video run of [plan] in [mode] — its frames, drawn in order
  /// ([ExportRun.frame]), each made of the cuts the frame shows
  /// ([filmFrame]), each drawn through its view ([_viewFor]).
  ExportRun videoRun(
    List<ExportFrameTask> plan,
    ExportSizeMode mode, {
    bool preserveAlpha = false,
  }) => ExportRun._(
    plan: plan,
    draw: (task) => filmFrame(task, mode, preserveAlpha: preserveAlpha),
  );

  /// A run of STILLS of [plan] in [mode] — a picture sequence's frames,
  /// each the picture [renderComposite] makes of its task, held as a video
  /// run holds its own: a frame made of what the frame before it was made
  /// of is that frame's picture, handed again ([_stillFrame]).
  ExportRun stillRun(
    List<ExportFrameTask> plan,
    ExportSizeMode mode,
  ) => ExportRun._(plan: plan, draw: (task) => _stillFrame(task, mode));

  /// The picture [renderComposite] makes of [task] in [mode] — at its full
  /// size, without the names — held as a cut's picture is ([_cutPicture]),
  /// under the view it is drawn through: a frame on the engine, the
  /// renderer's own.
  Future<GpuShown> _stillFrame(
    ExportFrameTask task,
    ExportSizeMode mode,
  ) {
    _startFrame();
    final view = _viewFor(task.cut, task.frameIndex, mode);
    return _cutPicture(
      task,
      view,
      route: ('still', view),
      trackEffects: _stillChainOf(task),
    );
  }

  /// What a CANVAS-size video frame is made of: no cut in a gap; the cuts a
  /// transition reaching across this frame's boundary mixes, where they
  /// share its space ([shared]); else its own cut — each at its own frame.
  ///
  /// A transition puts a SECOND cut here, and canvas space is shared
  /// whenever the two agree on their canvas size — which two cuts of one
  /// track normally do. Only differing sizes keep the single-cut bake,
  /// because then there is no shared space to mix in (the camera frame is
  /// that space, and that is the track stack's).
  ({List<(Cut, int)> cuts, _SharedTransitionSpace? shared}) _canvasFrameOf(
    ExportFrameTask task,
  ) {
    if (task.isGap) {
      return (cuts: const [], shared: null);
    }
    final shared = _sharedTransitionSpace(task);
    if (shared != null) {
      return (
        cuts: [
          for (final contribution in shared.contributions)
            (contribution.cut, contribution.localFrameIndex),
        ],
        shared: shared,
      );
    }
    return (cuts: [(task.cut, task.frameIndex)], shared: null);
  }

  /// [renderComposite] with the cut-level pose and fade baked in for VIDEO
  /// frames — MP4 carries no alpha (yuv420p drops the channel without
  /// blending) and no display-time compositor, so both must land in the
  /// RGB values.
  ///
  /// CAMERA-frame video is the TRACK STACK now (R3a): every track covering
  /// the frame's global index composites bottom-up through the very
  /// painter playback and the parked canvas use, so the bake cannot
  /// disagree with the screen — a selected-track gap covered by another
  /// track prints that track's picture instead of the old background-only
  /// frame. The frame PLAN (and the audio pairing built from it) still
  /// walks the selected track's axis; only the pixels widen to the whole
  /// stage.
  ///
  /// CANVAS-size video keeps the single-cut bake: each cut renders in its
  /// OWN canvas space, and there is no shared space to stack differently
  /// sized canvases in (the camera frame is that space). The bake mirrors
  /// playback: the finished frame posed over the output space (V track
  /// Transform, AE precomp semantics), thinned by the fade (R3b:
  /// transparency over the backdrop) and covered by a one-sided
  /// transition's own black or white screen (F-192). PNG sequences
  /// deliberately stay unposed and unfaded (they are compositing
  /// sources).
  ///
  /// [preserveAlpha] (ProRes 4444 α): gap frames and the uncovered ground
  /// stay TRANSPARENT instead of baking an opaque backing — the fade
  /// still paints toward its target color (a fade IS opaque paint).
  ///
  /// A frame that is the picture the frame before it was comes back as
  /// that picture ([_frameOf]).
  ///
  /// [outputSize] draws the same frame at another size — a preview's
  /// (export-film-preview-is-not-the-film). ↩️The window's preview of a film
  /// drew [renderComposite]'s still instead: no stage, no other track, no
  /// pose, no fade, and a checkerboard where the film lays its paper.
  ///
  /// A picture of the caller's own to dispose: the frame [filmFrame] makes,
  /// read back once ([_handed]) — what a preview shows.
  Future<ui.Image> renderVideoFrame(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required bool preserveAlpha,
    CanvasSize? outputSize,
  }) async => _handed(
    await filmFrame(
      task,
      mode,
      preserveAlpha: preserveAlpha,
      outputSize: outputSize,
    ),
  );

  /// [renderVideoFrame]'s frame as the engine holds it — what a film's
  /// writer takes (gpu-export-path ①⑶): this renderer's, held until the
  /// frame after the next is asked ([HeldPictures]), and freed by it.
  Future<GpuShown> filmFrame(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required bool preserveAlpha,
    CanvasSize? outputSize,
  }) {
    _startFrame();
    return switch (mode) {
      ExportSizeMode.camera => _renderTrackStackForVideo(
        task,
        preserveAlpha: preserveAlpha,
        outputSize: outputSize,
      ),
      ExportSizeMode.canvas => _canvasVideoFrame(
        task,
        preserveAlpha: preserveAlpha,
        outputSize: outputSize,
      ),
    };
  }

  /// The frame [filmFrame] makes of [task], with nothing of its cuts on it:
  /// the ground alone, as in a gap — what a film shows in the place of a
  /// frame the graphics device refused (`RefusedFramesOfARun`). ⛔Never one
  /// frame fewer: the film would run short, and its sound ahead of it.
  Future<GpuShown> bareFilmFrame(
    ExportFrameTask task,
    ExportSizeMode mode, {
    required bool preserveAlpha,
  }) => _gapFrame(
    switch (mode) {
      ExportSizeMode.camera => session.camera.cameraFrameSize,
      ExportSizeMode.canvas => task.cut.canvasSize,
    },
    _backdropGround(preserveAlpha: preserveAlpha),
  );

  Future<GpuShown> _gapFrame(CanvasSize size, ui.Color? ground) =>
      _frameOf<_GapFrame>(
        (size: size, ground: ground),
        width: size.width,
        height: size.height,
        laid: _laidInGap,
      );

  /// The CANVAS-size video frame of [task] ([renderVideoFrame]): the
  /// backdrop in a gap, a transition's cuts mixed in their shared space, or
  /// the cut's own picture under its one-sided screens.
  Future<GpuShown> _canvasVideoFrame(
    ExportFrameTask task, {
    required bool preserveAlpha,
    CanvasSize? outputSize,
  }) async {
    final ground = _backdropGround(preserveAlpha: preserveAlpha);
    final (:cuts, :shared) = _canvasFrameOf(task);
    if (cuts.isEmpty) {
      // A leading-gap frame: nothing plays — the BACKDROP (R3b), exactly
      // what playback shows in the gap. Opaque codecs bake the floor; an
      // alpha master keeps the gap transparent.
      return _gapFrame(outputSize ?? task.cut.canvasSize, ground);
    }
    if (shared != null) {
      return _canvasSpaceTransitionFrame(
        shared,
        ground: ground,
        outputSize: outputSize,
      );
    }
    final cut = task.cut;
    // The V effects are TRACK data on the global axis (R4). No track fade:
    // the transition row's ramp lands in [_canvasSpaceTransitionFrame]
    // above, on the frames it actually covers, and the track's static
    // opacity went with the V row's bar (I-73).
    final trackEffects = _trackChainOf(task);
    final image = await _canvasPicture(
      cut,
      task.frameIndex,
      trackEffects,
      outputSize: outputSize,
    );
    // F-192: a lone F.I/F.O/W.I/W.O is ONE contribution, so it never reached
    // the transition mix above — ↩️its fade was simply missing from a
    // canvas-size export. Its screen lands here, on this one frame.
    final veils = _veilsOf(task);
    if (veils.isEmpty) {
      return image;
    }
    return _frameOf<_BakedFrame>(
      (
        ground: ground,
        cut: (
          picture: ByIdentity(image),
          weight: 1,
          veils: await _veilsOver(veils, image.width, image.height),
        ),
      ),
      width: image.width,
      height: image.height,
      laid: _laidInBaked,
    );
  }

  /// The screens one-sided transitions lay over [task]'s cut at its frame
  /// ([cutTransitionVeilsAt]) — the frame's place on the cut's own TRACK
  /// axis ([_entryOf]).
  List<TransitionVeil> _veilsOf(ExportFrameTask task) {
    final own = _entryOf(task);
    if (own == null) {
      return const [];
    }
    return cutTransitionVeilsAt(
      cutStart: own.startFrame,
      cutEnd: own.endFrame,
      spans: _spansOfTrack(own.trackId),
      globalFrame: own.startFrame + task.frameIndex,
    );
  }

  /// [veils] over a frame of [width] × [height] as the screen draws them
  /// ([paintTransitionVeils]), on the engine and held ([_drawnOver]) — none
  /// where there are none: a raster of nothing changes no pixel it is laid
  /// on, and it would be drawn and read back on every frame.
  Future<GpuShown?> _veilsOver(
    List<TransitionVeil> veils,
    int width,
    int height,
  ) async => veils.isEmpty
      ? null
      : _drawnOver(
          ('veils', ByList(veils)),
          width,
          height,
          (canvas) => paintTransitionVeils(
            canvas,
            ui.Offset.zero & ui.Size(width.toDouble(), height.toDouble()),
            veils,
          ),
        );

  /// The cuts this frame is mixed from and the space they share — null when
  /// only one cut contributes (the ordinary bake) or when the contributors
  /// disagree on their canvas size, which leaves no shared space to mix in.
  ///
  /// The weights come out already source-over composed.
  _SharedTransitionSpace? _sharedTransitionSpace(ExportFrameTask task) {
    final own = _entryOf(task);
    if (own == null) {
      return null;
    }
    // This cut's own TRACK axis: a transition is a track's, so the partner can
    // only come from here.
    final entries = layoutOfTrack(_layoutOf(task), own.trackId);
    final globalFrame = own.startFrame + task.frameIndex;
    final contributions = resolveTransitionContributions(
      playlist: entries,
      spans: _spansOfTrack(own.trackId),
      globalFrameIndex: globalFrame,
    );
    if (contributions.length < 2) {
      return null;
    }
    final size = contributions.first.cut.canvasSize;
    for (final contribution in contributions) {
      if (contribution.cut.canvasSize != size) {
        return null;
      }
    }
    final unitAlphas = _unitAlphas([
      for (final contribution in contributions)
        (cut: contribution.cut, opacity: contribution.opacity),
    ]);
    return (
      contributions: contributions,
      size: size,
      weights: sourceOverWeights(unitAlphas),
      globalFrame: globalFrame,
    );
  }

  /// A CANVAS-size video frame that two cuts share, because a transition
  /// reaches across the boundary here ([shared]).
  ///
  /// Each cut is drawn with its own chain and unit weight, in the order the
  /// resolver returns them (leaving cut first) — the camera path's rules,
  /// in canvas space instead of the camera frame.
  Future<GpuShown> _canvasSpaceTransitionFrame(
    _SharedTransitionSpace shared, {
    required ui.Color? ground,
    CanvasSize? outputSize,
  }) async {
    final size = outputSize ?? shared.size;
    return _frameOf<_MixedFrame>(
      (
        size: size,
        ground: ground,
        cuts: ByList([
          for (final (i, contribution) in shared.contributions.indexed)
            (
              picture: ByIdentity(
                await _canvasPicture(
                  contribution.cut,
                  contribution.localFrameIndex,
                  // The V row's chain on this contribution, keys included —
                  // the dissolve weights what the chain made, not what it
                  // started from.
                  _trackChainAt(
                    contribution.cut,
                    shared.globalFrame,
                    frameIndex: contribution.localFrameIndex,
                  ),
                  outputSize: outputSize,
                ),
              ),
              weight: shared.weights[i].clamp(0.0, 1.0),
              // F-192: a one-sided transition's own screen, inside this
              // contribution's weight — the painter's unit, in canvas
              // space.
              veils: await _veilsOver(
                contribution.veils,
                size.width,
                size.height,
              ),
            ),
        ]),
      ),
      width: size.width,
      height: size.height,
      laid: _laidInMixed,
    );
  }

  /// The track stack at [task]'s frame, bottom up — read once for its
  /// render and for the run that counts what it shows ([videoRun]).
  List<TrackStackContribution> _stackPositionsOf(ExportFrameTask task) =>
      resolveTrackStackContributions(
        layout: _layoutOf(task),
        spansOf: _spansOfTrack,
        globalFrameIndex: (_entryOf(task)?.startFrame ?? 0) + task.frameIndex,
      );

  /// The camera-frame video frame as the display's track stack (R3a).
  ///
  /// The task's cut names the frame's GLOBAL index (its layout start plus
  /// the local index — negative for a leading-gap task, which lands inside
  /// the gap exactly); every track covering that index lays its cut's unit
  /// as playback lays it ([_stackUnit]) — the stage on the bottom covered
  /// track only, thinned there as a whole, upper tracks thinning their own
  /// contribution.
  ///
  /// The frame is made of its units, and two stacks of units are one
  /// picture by the painters' own word ([_StackUnits]).
  Future<GpuShown> _renderTrackStackForVideo(
    ExportFrameTask task, {
    required bool preserveAlpha,
    CanvasSize? outputSize,
  }) async {
    final positions = _stackPositionsOf(task);
    // The unit alphas, and then the source-over weights that make the stack
    // read as that mix (see [sourceOverWeights]) — grouped by track here,
    // because an upper track thins only its own contribution.
    final unitAlphas = _unitAlphas([
      for (final position in positions)
        (cut: position.cut, opacity: position.opacity),
    ]);
    final weights = trackGroupSourceOverWeights(positions, unitAlphas);

    final size = outputSize ?? session.camera.cameraFrameSize;
    return _frameOf<_StackFrame>(
      (
        size: size,
        // The BACKDROP (R3b), everywhere the stack leaves uncovered: gap
        // frames, a posed stage sliding off, a fade thinning the stack
        // away.
        ground: _backdropGround(preserveAlpha: preserveAlpha),
        stack: _StackUnits([
          for (final (i, position) in positions.indexed)
            await _stackUnit(
              position,
              weights[i],
              preserveAlpha: preserveAlpha,
              outputSize: outputSize,
            ),
        ]),
      ),
      width: size.width,
      height: size.height,
      laid: _laidInStack,
    );
  }

  /// One position of the track stack as playback lays it
  /// (`CanvasTrackStackView._unit`): the stage's apron under its cut where
  /// it is the stage, the cut's picture through its camera — its paper laid
  /// with its rows there, held ([_cutPicture]), under the V row's chain —
  /// and its names and veils over that, at [weight].
  ///
  /// ↩️The picture was the cut's canvas-space composite at full size, which
  /// the painter projected through the camera in one bilinear draw — where
  /// the canvas reduces by halvings, so that where the user's camera showed
  /// it 0.42–0.52 times as large a line a pixel wide came and went (card
  /// video-export-speed-Q2, 유저 2026-10-13: 「캔버스 규칙으로」).
  Future<_StackUnit> _stackUnit(
    TrackStackContribution position,
    double weight, {
    required bool preserveAlpha,
    CanvasSize? outputSize,
  }) async {
    final cut = position.cut;
    final frameIndex = position.localFrameIndex;
    final view = _viewFor(cut, frameIndex, ExportSizeMode.camera);
    // Track effects at the frame's GLOBAL position (R4) — the stack's
    // own axis.
    final trackEffects = _trackChainAt(
      cut,
      position.globalFrameIndex,
      frameIndex: frameIndex,
    );
    // The stage belongs to the bottom covered TRACK, and to every
    // contribution of it: an O.L is a 場面転換, so the arriving cut brings
    // its own paper and the weights cross-fade the whole screen. Keyed to
    // the bottom CONTRIBUTION this baked a superimpose.
    final isStage = position.isBottomTrack;
    // The stage's paper is laid with its rows, in its picture, as playback
    // lays it (`FramePage.paintPaper`).
    final paper = isStage ? session.projectSettings.projectBackground : null;
    final picture = await _cutPicture(
      ExportFrameTask(cut: cut, frameIndex: frameIndex),
      view,
      route: ('stack', view, outputSize),
      outputSize: outputSize,
      withItsNames: true,
      trackEffects: trackEffects,
      ground: _clear,
      paper: paper,
    );
    final project = _film();
    // A preview's size of the frame is the view playback shows a frame at
    // ([PlaybackFramePainter.viewport]): what the painters raster rasters at
    // the scale it is shown at.
    final shownAt = outputSize == null
        ? null
        : CanvasViewport(zoom: outputSize.width / view.frameSize.width);
    // The alpha matrix (user 2026-07-29): alpha masters exclude the
    // backdrop AND the pasteboard — they are compositing sources, and the
    // paper carries its own alpha. A pasteboard that is NONE (F-114) prints
    // nothing either: the plane is not there.
    final apron = isStage && !preserveAlpha && !project.pasteboardNone
        ? ui.Color(project.pasteboardArgb)
        : null;
    PlaybackFramePainter painter({required bool under}) => PlaybackFramePainter(
      canvasSize: cut.canvasSize,
      pasteboardReach: project.pasteboardReach,
      viewport: shownAt,
      cameraPose: view.pose,
      cameraFrameSize: view.frameSize,
      // The paper is the picture's; an absent one prints nothing.
      paintPaper: false,
      pasteboardColor: under ? apron : null,
      // An upper track thins its veils with its picture, its names in it.
      imageOpacity: isStage ? 1 : weight,
      veils: under ? const [] : position.veils,
    );
    final size = outputSize ?? view.frameSize;
    // Each painter draws what it is handed and no more — the apron under
    // the picture, the veils over it — so one handed none of them draws
    // nothing, and nothing is rastered of it: laid, a raster of nothing
    // changes no pixel, and it would be drawn and read back on every frame
    // (as [_veilsOver]).
    final raster = ui.Size(size.width.toDouble(), size.height.toDouble());
    Future<GpuShown?> drawn(
      PlaybackFramePainter painter, {
      required bool handed,
    }) async => handed
        ? _drawnOver(
            painter.props,
            size.width,
            size.height,
            (canvas) => painter.paint(canvas, raster),
          )
        : null;
    return _StackUnit(
      under: await drawn(painter(under: true), handed: apron != null),
      picture: picture,
      pictureOpacity: isStage ? 1 : weight,
      over: await drawn(
        painter(under: false),
        handed: position.veils.isNotEmpty,
      ),
      fade: isStage ? weight : 1,
    );
  }

  /// One LABEL-GROUP cel (EX5): the gated members' frames composited
  /// bottom-up at their static opacities — a delivery cel is the stack
  /// (기준+어태치), not the pieces. Null when NO member has artwork.
  /// The renderer's background carries the channel choice (transparent
  /// for RGBA, the picked backing for RGB); [ExportSizeMode.camera]
  /// crops through the camera at the base cel's FIRST exposure (a cel
  /// has no time of its own — where it first shows is the honest frame).
  /// The guides laid over it are drawn in [guideColor], the colour the
  /// canvas draws them in (`guideColorOf`).
  ///
  /// A picture of the caller's own to dispose, read back once of
  /// [celGroupFrame]'s frame: what a panel shows of the file.
  Future<ui.Image?> renderCelGroup(
    ExportCelGroupTask task,
    ExportSizeMode mode, {
    CanvasSize? outputSize,
    required ui.Color guideColor,
  }) async {
    final frame = await celGroupFrame(
      task,
      mode,
      outputSize: outputSize,
      guideColor: guideColor,
    );
    return frame == null ? null : _handed(frame);
  }

  /// [renderCelGroup]'s frame, on the engine — the one a writer takes —
  /// held till the frame after the next is asked ([_heldShot]).
  Future<GpuShown?> celGroupFrame(
    ExportCelGroupTask task,
    ExportSizeMode mode, {
    CanvasSize? outputSize,
    required ui.Color guideColor,
  }) async {
    _startFrame();
    // A movie member's picture is decoded where the cel shows it, as a
    // frame's are: the cel export walks cels nobody is looking at.
    await _hydrate(task.cut, celGroupFirstExposure(task));
    final cel = _celGroupOf(task, mode, guideColor);
    if (cel == null) {
      return null;
    }
    // The members clip as their cut clips them (I-92) — to a row of the
    // cel's. One that clips to a row the cel does not hold is laid by
    // itself ([_clipsPastTheCel]): that row is a cel of its own, and what
    // lays the two clips it to it — the AE tab's clipping comp.
    // ↩️It showed nowhere (my call 2026-10-25, 「as over a base with no
    // drawing here」): a clipped key row's cel came out empty, and the AE
    // tab had nothing to clip (card
    // a-clip-goes-to-after-effects-as-preserve-transparency).
    final clips = ClipPlacing<_CelLaid>(
      blendOf: _blendOf,
      asClipBase: _asClipBase,
    );
    final stack = <CompositeNode<_CelLaid>>[];
    for (final row in cel.rows) {
      // R26 #30: the delivery cel is the stack as composited — the
      // members' strengths and blends apply.
      final nodes = _celNumbered(
        row,
        (
          opacity: row.layer.opacity,
          blendMode: row.layer.blendMode,
          effects: row.effects,
          tint: null,
        ),
        asOnePicture: meetsAClip(row.cut, row.layer),
      );
      if (nodes.isEmpty) {
        continue; // A cel whose eye is shut, or its every layer's.
      }
      final [standing, ...over] = nodes;
      if (_clipsPastTheCel(task, row)) {
        stack.add(standing);
      } else {
        clips.place(row.cut, row.layer, standing, into: stack);
      }
      // The letters over a row that neither clips nor is clipped to, or the
      // rest of a cel's layers — so [clips] laid it last in [stack].
      stack.addAll(over);
    }
    final frameIndex = celGroupFirstExposure(task);
    return _heldShot(() => _shot(
      task.cut,
      frameIndex,
      _celStack(
        composeOverTheirBackdrops(
          stack,
          blendOf: _blendOf,
          paintedNormal: (laid) => (
            row: laid.row,
            celLayer: laid.celLayer,
            paint: (
              opacity: laid.paint.opacity,
              blendMode: LayerBlendMode.normal,
              effects: laid.paint.effects,
              tint: laid.paint.tint,
            ),
          ),
        ),
        frameIndex: frameIndex,
      ),
      view: cel.view,
      outputSize: outputSize,
      cutsToTheCanvas: false,
      over: _laidOver([cel.guides, cel.camera]),
    ));
  }

  static LayerBlendMode _blendOf(_CelLaid laid) => laid.paint.blendMode;

  static ({_CelLaid base, double opacity, LayerBlendMode blendMode})
  _asClipBase(_CelLaid laid) => (
    base: (
      row: laid.row,
      celLayer: laid.celLayer,
      paint: paintedThrough(laid.paint.effects),
    ),
    opacity: laid.paint.opacity,
    blendMode: laid.paint.blendMode,
  );

  /// Whether [row] of [task]'s cel clips to a row its cut holds and the
  /// cel does not ([clipTargetOf]).
  static bool _clipsPastTheCel(ExportCelGroupTask task, _CelRow row) =>
      switch (clipTargetOf(row.cut, row.layer)) {
        (placed: ClipPlaced.clipped, :final base?) =>
          row.cut.id != task.cut.id ||
              !task.members.any((member) => member.id == base.id),
        _ => false,
      };

  /// [task]'s cel as the rows a layered file keeps apart, bottom-up — the
  /// ones [renderCelGroup] lays into one picture: the ground it lays them
  /// on, where it has one; each member, then each direction laid over
  /// them; then the guides and the camera's work, where they are laid.
  /// Each is drawn through the view [renderCelGroup] looks through, by
  /// itself on nothing — whole, in no blend — and carries its strength and
  /// blend for the file to lay it by. None where [renderCelGroup] draws
  /// nothing.
  ///
  /// 🗣️I-117 (유저 2026-10-21): 「셀은 출력될 셀 등 소재 하나당 해당
  /// 어태치레이어 구조 그대로 지켜서 출력」.
  ///
  /// ⚠️It starts no frame: drawn after [renderCelGroup]'s picture of the
  /// same cel, its rows read no cel that picture did not.
  List<ExportLayerNode> celGroupRows(
    ExportCelGroupTask task,
    ExportSizeMode mode, {
    required ui.Color guideColor,
  }) {
    final cel = _celGroupOf(task, mode, guideColor);
    if (cel == null) {
      return const [];
    }
    final frameIndex = celGroupFirstExposure(task);
    Future<StillPixels> drawn(
      ui.Color ground, {
      List<CompositeNode<CanvasStackRow>> nodes = const [],
      CameraOverlayPass? over,
    }) => _pixelsOfShot(_shot(
      task.cut,
      frameIndex,
      nodes,
      view: cel.view,
      ground: ground,
      cutsToTheCanvas: false,
      over: over,
    ));
    ExportLayerRow laidOver(String name, CameraOverlayPass pass) =>
        ExportLayerRow(name: name, draw: () => drawn(_clear, over: pass));
    final strings = AppText.notation;
    return [
      if (ground.a > 0)
        ExportLayerRow(name: strings.exBackground, draw: () => drawn(ground)),
      for (final row in cel.rows)
        celRowApart(
          (
            name: row.layer.name,
            opacity: row.layer.opacity,
            blendMode: row.layer.blendMode,
            visible: true,
            // Photoshop clips as the row does (I-92) — the switch as the
            // row holds it, as [frameRows] carries it.
            clipped: clipsToLayerBelow(row.layer),
            throughAChain: row.effects.isNotEmpty,
          ),
          row.frame.layers,
          nameOf: (node) => node.labelIn(strings),
          draw: (held) => drawn(
            _clear,
            nodes: _celStack(
              _celNumbered(
                _holding(row, held),
                paintedThrough(row.effects),
                asOnePicture: false,
              ),
              frameIndex: frameIndex,
            ),
          ),
        ),
      if (cel.guides case final guides?) laidOver(strings.exLayGuides, guides),
      if (cel.camera case final camera?) laidOver(strings.tlKindCamera, camera),
    ];
  }

  /// [row], its cel holding [layers].
  static _CelRow _holding(_CelRow row, CelLayers layers) => (
    cut: row.cut,
    layer: row.layer,
    frame: row.frame.copyWith(layers: layers),
    effects: row.effects,
    placement: row.placement,
  );

  /// What [renderCelGroup] lays and [celGroupRows] keeps apart: [task]'s
  /// rows bottom-up — the members, then the directions laid over them —
  /// the view they are seen through, and what the hand laid over all of
  /// it. Null when no member has artwork: over a cel with none there is
  /// nothing to lay anything on.
  _CelGroup? _celGroupOf(
    ExportCelGroupTask task,
    ExportSizeMode mode,
    ui.Color guideColor,
  ) {
    // A cel has no time of its own, so the group's FX sample at the base
    // cel's FIRST exposure — the same honest frame the camera pose uses,
    // in the cut that shows the cel ([ExportCelGroupTask.cut], F-300).
    final firstExposure = celGroupFirstExposure(task);
    final rows = [
      for (var i = 0; i < task.members.length; i += 1)
        ?_celRowOf(
          task.cut,
          task.members[i],
          task.memberFrames[i],
          firstExposure,
        ),
    ];
    if (rows.isEmpty) {
      return null;
    }
    // What is laid over the cel goes on top of all of it — and over a cel
    // with no artwork there is nothing to lay it on (the null above).
    rows.addAll([
      for (final over in task.overlays)
        ?_celRowOf(over.cut, over.layer, over.frame, firstExposure),
    ]);
    final view = _viewFor(task.cut, firstExposure, mode);
    return (
      rows: rows,
      view: view,
      guides: _guidesOver(task, view, guideColor),
      camera: _cameraWorkOver(task, view),
    );
  }

  /// One picture of a cel's stack ([_celGroupOf]): [layer]'s [cel] as
  /// [cut] holds it, at the cel's first exposure [frameIndex] — none where
  /// it shows nothing there.
  _CelRow? _celRowOf(Cut cut, Layer layer, Frame? cel, int frameIndex) {
    if (cel == null) {
      return null;
    }
    final frame = _shownAt(layer, cel, frameIndex);
    if (!_hasArtwork(cut, layer, frame)) {
      return null;
    }
    return (
      cut: cut,
      layer: layer,
      frame: frame,
      // R6: the members' EFFECTS are the chain each row wears in its cut
      // ([rowEffectsAt] — an attached row its base's, short of the cel
      // number), as the tab's 레이어 FX keeps it ([chainAsOutput]) — the
      // one answer every tab reads — and the colour the row shows in.
      //
      // The cel tab's FX used to be a hardcoded false ("cels stay raw
      // artwork"); 유저 2026-08-27 made it the tab's own choice,
      // defaulting ON — see [CelsExportSpec.layerFx]. Blend, static
      // opacity and the row's colour are display properties and stay
      // whatever it is.
      effects: rowEffectsAt(cut, layer, frameIndex, kept: _outputChainOf),
      placement: layerPlacementAt(
        cut: _cutForRender(cut),
        layer: _layerForRender(layer),
        frameIndex: frameIndex,
      ),
    );
  }

  /// [chain] as the window's 레이어 FX keeps it — itself for a picture of
  /// the screen ([_asOutput]).
  List<LayerEffect> _outputChainOf(List<LayerEffect> chain) =>
      switch (layerFx) {
        final fx? => chainAsOutput(chain, fx),
        null => chain,
      };

  /// [row] — a row of its cel — as the tree of a cel lays it with [paint]:
  /// its leaf, with the letters its cel number writes over it, or the
  /// group the two make ([celNumberedRow], [asOnePicture]).
  List<CompositeNode<_CelLaid>> _celNumbered(
    _CelRow row,
    RowPaint paint, {
    required bool asOnePicture,
  }) => celNumberedRow(
    paint: paint,
    rowOf: (paint) => (row: row, celLayer: 1, paint: paint),
    writingOf: () => celNumberWriting(row: row.layer, drawing: row.frame),
    paper: row.cut.canvasSize,
    asOnePicture: asOnePicture,
    cel: row.frame.layers.isPlain
        ? null
        : CelLaid(
            layers: row.frame.layers,
            layerOf: (number, paint, _) => (
              row: row,
              celLayer: number,
              paint: paint,
            ),
            blendOf: _blendOf,
            asClipBase: _asClipBase,
          ),
    placement: row.placement,
  );

  /// [stack] — a cel's rows, each as the cel lays it by its paint — as the
  /// canvas stacks rows: each row's cel by its key, its chain run as the
  /// device runs it ([_bindingOf]) at the frame the cel is sampled at
  /// ([frameIndex], [celGroupFirstExposure]), and each whose chain reads
  /// rows of its cut reading them ([withTheRowsTheyRead]) as the cel lays
  /// its own: as the tab's 레이어 FX keeps each ([_cutForRender]).
  ///
  /// 🗣️I-132-Q26 a (유저 2026-10-29): 「셀처럼 종이 그대로 읽는다」 — the cel
  /// the map's row exposes there, where it is laid as a cel lays its own
  /// rows, at its own strength (Q24 b); a folder as what it holds (Q25 a).
  /// ↩️「종이 그대로」 was the map's row with no transform under any 레이어
  /// FX, while a cel was laid so (H87, 2026-11-26): 「셀처럼」 follows the
  /// cel.
  List<CompositeNode<CanvasStackRow>> _celStack(
    List<CompositeNode<_CelLaid>> stack, {
    required int frameIndex,
  }) {
    final cutOf = Map<CanvasStackRow, Cut>.identity();
    CanvasStackRow laidInTheCel(_CelLaid laid) {
      final row = laid.row;
      final request = CanvasLayerImageRequest(
        frameKey: session.brushFrameKeyForCut(
          row.cut,
          row.layer.id,
          PictureId.at(row.frame.id, laid.celLayer),
        ),
        opacity: laid.paint.opacity,
        blendMode: laid.paint.blendMode,
        placement: row.placement,
        effects: _bindingOf(
          row.cut,
        )(laid.paint.effects, cut: row.cut, frameIndex: frameIndex),
      );
      cutOf[request] = row.cut;
      return request;
    }

    return withTheRowsTheyRead(
      mapCompositeLeaves<_CelLaid, CanvasStackRow>(stack, laidInTheCel),
      effectsOf: _effectsOf,
      drawnOf: (row, by) => switch (cutOf[by]) {
        final cut? => switch (rowAsRead(
          cut: _cutForRender(cut),
          row: row,
          frameIndex: frameIndex,
        )) {
          final read? => session.editingCanvas.stackOfRows(
            cut,
            frameIndex,
            read,
            stackCut: _cutForRender(cut),
          ),
          null => null,
        },
        null => null,
      },
    );
  }

  /// [row]'s chain, whole.
  static List<ResolvedLayerEffect> _effectsOf(CanvasStackRow row) =>
      switch (row) {
        CanvasLayerImageRequest(:final effects) => effects,
        CanvasActiveLayerRow(:final effects) => effects,
        // Its folder's ([nameTagRows]).
        CanvasNameTagRow() => const [],
      };

  /// What the hand laid over a cel, one pass over another in [passes]'
  /// order — the guides under the camera's work. Null where nothing is.
  ///
  /// ⚠️The order is my call, not the user's (I-105): the camera's marks are
  /// what is said of the drawing, the guides what it was drawn over.
  CameraOverlayPass? _laidOver(
    List<CameraOverlayPass?> passes,
  ) {
    final laid = passes.nonNulls.toList();
    if (laid.isEmpty) {
      return null;
    }
    return (canvas, rasterScale) {
      for (final pass in laid) {
        pass(canvas, rasterScale);
      }
    };
  }

  /// The cut's guides laid over [task]'s cel (I-105) — those of the cut the
  /// hand laid them in ([ExportCelGroupTask.listedCut]) that a cel wears
  /// ([exportLaidGuidesOf]), in [color]: the picture 래스터라이즈 bakes,
  /// the faint line the canvas draws at rest on the paper alone
  /// ([paintGuideLines]), at the camera's work's sizes — a pixel of the
  /// file for each pixel of the screen (I-89-Q20). Null where none is laid.
  ///
  /// 🗣️I-105-Q2 (유저 2026-10-16): 「래스터라이즈와 같은 … 모습」 — and
  /// 「애초에 래스터라이즈도 캔버스에 보이는 옅은선 그대로 래스터라이즈하도록
  /// 법 통일」: one picture, drawn by one function.
  CameraOverlayPass? _guidesOver(
    ExportCelGroupTask task,
    CameraView view,
    ui.Color color,
  ) => _guideLinesOver(
    task.listedCut,
    task.guidesLaid ? exportLaidGuidesOf(task.listedCut) : const [],
    view,
    color,
  );

  /// [guides] of [cut] as the canvas draws them at rest ([paintGuideLines]),
  /// through [view]. Null for none.
  CameraOverlayPass? _guideLinesOver(
    Cut cut,
    List<DrawingGuide> guides,
    CameraView view,
    ui.Color color,
  ) {
    if (guides.isEmpty) {
      return null;
    }
    return (canvas, _) => paintGuideLines(
      canvas,
      guides,
      canvasSize: cut.canvasSize,
      color: color,
      // As for the camera's work: a pixel of the file's is
      // [CameraPose.scale] of the canvas's.
      scale: 1 / view.pose.scale,
    );
  }

  /// The camera's work laid over [task]'s cel (CAM, I-89-Q18) — the camera
  /// of the cut the hand laid it in ([ExportCelGroupTask.listedCut]): its
  /// path as the canvas writes it off the camera's row
  /// ([CameraPathOverlay.standing]), at its sizes ([CameraPathOverlay.sizes])
  /// in the file's pixels — its lines as large on the picture as the canvas
  /// draws them ([CameraPathOverlay.printedAt], F-421) — on the canvas [view]
  /// looks at, over everything laid before it. Null where none is laid, or
  /// the camera moves nothing ([CameraPath.of]).
  ///
  /// 🗣️I-89-Q20 (유저 2026-10-12): 「캔버스와 같은 픽셀 수」 — ⛔not grown with
  /// the camera's frame as the conte sheet's are, though a large frame
  /// prints them small.
  CameraOverlayPass? _cameraWorkOver(
    ExportCelGroupTask task,
    CameraView view,
  ) => task.cameraLaid
      ? _cameraPathOver(
          task.listedCut,
          // The file is the view's frame at full size.
          (lines: view.pose.scale, words: view.pose.scale),
        )
      : null;

  /// [cut]'s camera path alone, on nothing, over its whole canvas — what a
  /// cel of it in the canvas's size lays with the camera's work
  /// ([_cameraWorkOver]); null where the camera moves nothing. The AE
  /// Script tab's guide over the canvas comp (ae-script-export-Q3): a frame
  /// on the engine, a frame of its run, held till the frame after the next
  /// is asked ([_heldShot]).
  Future<GpuShown>? cameraPathOf(Cut cut) {
    final view = cameraViewOver(cut.canvasSize.canvasRect);
    final pass = _cameraPathOver(cut, cameraMarksAsTheyAre);
    if (pass == null) {
      return null;
    }
    _startFrame();
    return _heldShot(
      () => _shot(
        cut,
        0,
        const [],
        view: view,
        ground: _clear,
        cutsToTheCanvas: false,
        over: pass,
      ),
    );
  }

  /// [cut]'s camera path at the canvas's sizes ([CameraPathOverlay.sizes]),
  /// as many times over as they are [printed], in canvas pixels — its frames
  /// [from] to [to] where a surface keeps to some — null where the camera
  /// moves nothing ([CameraPath.of]).
  CameraOverlayPass? _cameraPathOver(
    Cut cut,
    CameraMarksPrinted printed, {
    int? from,
    int? to,
  }) {
    final path = _cameraPathOf(cut);
    if (path == null) {
      return null;
    }
    return _marksOver(
      cut,
      cameraPathMarks(
        path,
        place: (point) => point,
        sizes: CameraPathOverlay.sizes,
        printed: printed,
        layer: SheetPaintLayer.picture,
        defById: session.camera.cameraInstructionSet.defById,
        from: from,
        to: to,
        worn: session.seEntries.burnInOnTheShotOf(cut),
      ).toList(),
    );
  }

  /// [cut]'s camera path — one for all the frames of a run, so that what it
  /// has read of its camera and where it has its words are read once.
  CameraPath? _cameraPathOf(Cut cut) {
    final frameSize = session.camera.cameraFrameSize;
    if (_path case (
      cut: final keptCut,
      frameSize: final keptSize,
      :final path,
    ) when identical(keptCut, cut) && keptSize == frameSize) {
      return path;
    }
    final path = CameraPath.of(cut, frameSize);
    _path = (cut: cut, frameSize: frameSize, path: path);
    return path;
  }

  ({Cut cut, CanvasSize frameSize, CameraPath? path})? _path;

  /// [marks], placed on [cut]'s canvas, as the sheets print theirs.
  CameraOverlayPass _marksOver(Cut cut, List<SheetMark> marks) {
    final paper = cut.canvasSize.canvasRect.size;
    return (canvas, _) => const SheetCanvasPrinter(style: conteTextStyle).paint(
      canvas,
      paper,
      (viewport: null, devicePixelRatio: 1, paper: paper),
      marks,
    );
  }

}

/// The frames of a run — a video's ([ExportFrameRenderer.videoRun]) or a
/// picture sequence's ([ExportFrameRenderer.stillRun]): each a frame on
/// the engine, the renderer's own, that its writer reads and frees not
/// ([ExportFrameRenderer.filmFrame]).
final class ExportRun {
  ExportRun._({
    required List<ExportFrameTask> plan,
    required Future<GpuShown> Function(ExportFrameTask task) draw,
  }) : _plan = plan,
       _draw = draw;

  final List<ExportFrameTask> _plan;
  final Future<GpuShown> Function(ExportFrameTask task) _draw;

  /// Frame [index] of the run.
  ///
  /// ⚠️One at a time, in order: a frame holds what the frame after it may
  /// show again for one more frame ([HeldPictures]), and lets go of what
  /// the frame before it held.
  Future<GpuShown> frame(int index) => _draw(_plan[index]);
}

/// The cuts a canvas-size video frame mixes, when a transition puts two in
/// one space ([ExportFrameRenderer._sharedTransitionSpace]).
typedef _SharedTransitionSpace = ({
  List<TransitionContribution> contributions,
  CanvasSize size,
  List<double> weights,
  int globalFrame,
});

// --- what a video frame is made of ------------------------------------------
//
// Each is a VALUE that says when two frames are one picture, and the one
// thing what lies in it is read from (`ExportFrameRenderer._frameOf`). The
// readings are down here, out of the renderer, so that they have nothing
// else to read. The frame is made on the engine (gpu-export-path ①⑵,
// [_stacked]) of pictures held there, at the strength a plan lays a row at
// ([strengthOf]) — each weight already held to the unit range where it is
// weighed ([sourceOverWeights]).

/// What a frame is made of: its ground, none where it is left clear, and
/// the units over it, bottom up.
typedef _LaidInFrame = ({ui.Color? ground, List<_Unit> units});

/// Pictures laid one over another, bottom up — their whole at [weight]
/// where that thins it: ONE layer thinned, revealing whatever lies behind
/// (R3b: the fade is transparency).
typedef _Unit = ({double weight, List<GpuLaid> laid});

/// A frame nothing plays in: the ground alone.
typedef _GapFrame = ({CanvasSize size, ui.Color? ground});

/// One cut's finished [picture] as a canvas-size frame takes it: thinned to
/// [weight], under its own [veils] — rastered, where there are any
/// (`ExportFrameRenderer._veilsOver`).
///
/// ↩️It carried the V row's chain as well, filtering the finished picture —
/// the names drawn over it included — until the chain went into the cut's
/// tree, as every route lays it ([underTheCutsFx]).
typedef _CutInFrame = ({
  ByIdentity<GpuShown> picture,
  double weight,
  GpuShown? veils,
});

/// A canvas-size frame of one cut, baked over the ground.
typedef _BakedFrame = ({ui.Color? ground, _CutInFrame cut});

/// A canvas-size frame a transition mixes from two cuts, leaving cut first.
typedef _MixedFrame = ({
  CanvasSize size,
  ui.Color? ground,
  ByList<_CutInFrame> cuts,
});

/// The camera frame as its track stack.
typedef _StackFrame = ({CanvasSize size, ui.Color? ground, _StackUnits stack});

/// One covered cut's share of a camera frame, as playback lays it
/// (`CanvasTrackStackView._unit`): the stage [under] its [picture], the
/// picture at [pictureOpacity], its names and veils [over] it — the whole
/// thinned to [fade] as one layer. What is drawn under and over is the
/// painters' raster, none where they are handed nothing
/// (`ExportFrameRenderer._stackUnit`).
final class _StackUnit {
  _StackUnit({
    required this.under,
    required this.picture,
    required this.pictureOpacity,
    required this.over,
    required this.fade,
  });

  final GpuShown? under;
  final GpuShown picture;
  final double pictureOpacity;
  final GpuShown? over;
  final double fade;

  /// Every input its pixels depend on — what is drawn under and over it
  /// held by the painters' own word ([RepaintOnProps.props]: the law the
  /// screen repaints by), so one raster for one word.
  Object get props => (
    ByIdentity(under),
    ByIdentity(picture),
    pictureOpacity,
    ByIdentity(over),
    fade,
  );
}

/// The units of one camera frame's track stack, bottom up.
///
/// Two stacks are ONE picture when each unit lays what its fellow laid
/// ([_StackUnit.props]).
final class _StackUnits {
  _StackUnits(this.all);

  final List<_StackUnit> all;

  late final List<Object> _props = [for (final unit in all) unit.props];

  @override
  bool operator ==(Object other) =>
      other is _StackUnits && listEquals(other._props, _props);

  @override
  int get hashCode => Object.hashAll(_props);
}

/// A frame [width] × [height] of what lies in it, for the caller to free:
/// made at once ([GpuExport.stack]) — a unit thinned as one, of a frame of
/// its own.
///
/// ↩️A frame was made clear, its ground laid over it, and each picture over
/// that, a pass of the engine each: five for a film's (card a-movie-waits-
/// for-each-frames-write-before-it-makes-the-next, 2026-12-30).
GpuShown _stacked(
  GpuExport export,
  int width,
  int height,
  _LaidInFrame made,
) {
  final thinned = <GpuShown>[];
  GpuLaid asOne(_Unit unit) {
    final layer = export.stack(width, height, laid: unit.laid);
    thinned.add(layer);
    return (frame: layer, strength: strengthOf(unit.weight));
  }

  try {
    return export.stack(
      width,
      height,
      ground: switch (made.ground) {
        null => 0,
        final ground => gpuColourOf(ground.toARGB32()),
      },
      laid: [
        for (final unit in made.units)
          if (unit.weight >= 1) ...unit.laid else asOne(unit),
      ],
    );
  } finally {
    for (final layer in thinned) {
      layer.free();
    }
  }
}

_LaidInFrame _laidInGap(_GapFrame made) => (ground: made.ground, units: []);

// The BACKDROP ground (R3b): a fade thins the frame down to it. An alpha
// master leaves it transparent instead.
_LaidInFrame _laidInBaked(_BakedFrame made) =>
    (ground: made.ground, units: [_cutInFrame(made.cut)]);

_LaidInFrame _laidInMixed(_MixedFrame made) => (
  ground: made.ground,
  units: [for (final cut in made.cuts.value) _cutInFrame(cut)],
);

// The FADE is transparency (R3b): the stage's whole contribution — apron,
// paper, picture, names, veils — thins as one layer, revealing whatever
// lies behind (the tracks below, then the backdrop).
_LaidInFrame _laidInStack(_StackFrame made) => (
  ground: made.ground,
  units: [
    for (final unit in made.stack.all)
      (
        weight: unit.fade,
        laid: [
          if (unit.under case final under?) under.whole,
          (frame: unit.picture, strength: strengthOf(unit.pictureOpacity)),
          if (unit.over case final over?) over.whole,
        ],
      ),
  ],
);

/// ONE cut in a canvas-size frame — the baked frame's only cut, and each cut
/// of a mixed one.
///
/// ↩️The two routes each wrote this out, a fade's weight in one and a
/// dissolve's in the other.
_Unit _cutInFrame(_CutInFrame cut) => (
  // The fade is transparency (R3b): the frame thins as one layer over the
  // ground; no target-color wash.
  weight: cut.weight,
  laid: [
    cut.picture.value.whole,
    if (cut.veils case final veils?) veils.whole,
  ],
);

/// The frame [shot] makes on the engine read off it straight, as every
/// still is ([straightOf]) — a row of a layered file ([ExportLayerRow]) —
/// and the frame let go.
Future<StillPixels> _pixelsOfShot(Future<GpuShown> shot) async {
  final laid = await shot;
  try {
    return (
      pixels: await straightOf(laid),
      width: laid.width,
      height: laid.height,
      channels: 4,
    );
  } finally {
    laid.free();
  }
}
