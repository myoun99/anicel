import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/display_filter.dart' show PictureLanding;
import '../../models/camera_pose.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/composite_tree.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/project.dart'
    show defaultProjectBackdropArgb, defaultProjectPasteboardArgb;
import '../../models/pasteboard_bounds.dart'
    show PasteboardBounds, PasteboardReach;
import '../../models/project_background.dart';
import '../../native/composite_tree_plan.dart' show strengthOf;
import '../../services/camera_projection_matrix.dart';
import '../../services/layer_pose_matrix.dart' show viewportOfTheShot;
import '../../services/playback/frame_demand.dart'
    show FrameGhosts, nameTagsPictureOf;
import '../../services/playback/playback_frame_mapping.dart';
import '../canvas/canvas_layer_stack_view.dart'
    show
        CanvasStackRow,
        ScreenStackPart,
        StackColour,
        StackedGroup,
        StackedQuad,
        StackedScreen,
        stackCornersOf;
import '../canvas/frame_on_canvas.dart';
import '../canvas/stage_planes_painter.dart';
import 'camera_shot.dart';
import 'frame_picture_view.dart';
import 'stage_plane_parts.dart';
import 'transition_veil_paint.dart' show transitionVeilColour;
import '../effective_device_pixel_ratio.dart';
import '../canvas/viewport_canvas_transform.dart';

/// What the track stack takes from a RUN it shows: whether the run's frame
/// goes up when asked for — the question the run's clock counts the frames
/// it leaves by (`PlaybackRig.frameIsThere`).
typedef TrackStackRun = ({bool Function(int frame) frameIsThere});

/// The canvas a track stack shows its frame on as the canvas's own, and
/// where the playhead stands as it is asked ([CanvasStand]).
typedef TrackStackStands = ({
  FrameOnCanvas canvas,
  Object Function() stand,
  bool Function() carried,
});

/// What the first unit of a frame, whose screen the others are laid on,
/// brings its picture's view: what its unit lays around the picture, what
/// is over it, and where the playhead stood for the frame
/// ([FramePictureView.stood]).
typedef _ScreenOfTheStack = ({
  List<ScreenStackPart> Function(StackedScreen picture) around,
  List<ShownOver> over,
  CanvasStand? stood,
});

/// The parked-state canvas content — the multitrack display path.
///
/// With NO active cut (a gap parking, UI-R9 #3) the canvas used to show a
/// paperless void even when the parked frame sits ON a cut (an SE-row
/// press parks in place, feedback #7). Now every track answers "which of
/// my cuts covers this global frame?" and the covered cuts stack in
/// CAMERA-FRAME space, each projected through its own cut's camera pose —
/// playback's camera view, one layer per track. Editing stays
/// single-active-cut; this path only displays ("draw on the canvas, watch
/// through the camera" — with nothing active, everything here is watched).
///
/// 🚨★★★A CUT'S FRAME IS ITS ONE PICTURE, THE ONE THE CANVAS SHOWS OF IT
/// (one-picture-per-frame ②-2 · ②-3, D7-2-Q3=a; 유저 F-296-Q6 「중복소재
/// 안만들고 싶은것」, 10-10 「전체컷재생도 동일하게 합성본 안만들고
/// 통일하고싶고」): each covered cut is its composite tree ([stackOf] — the V
/// row's fx a group over it), signed, and the picture [pictures] keep of
/// it ([FramePictureView]), seen through the view the canvas would see it
/// through — parked or under a run. ↩️Each covered cut was one composite
/// per frame, made and held here beside the very images the canvas holds —
/// a second picture of everything the film showed; then, parked, its rows'
/// images stacked again (`CanvasLayerStackView`, 2026-10-10 → ②-3).
///
/// The bottom covered track is the STAGE: its paper and apron lie under its
/// picture, and its fade thins the whole unit, revealing the floor; the
/// tracks above composite transparently, their fades applied to their own
/// picture only — a full-frame wash there would blank the stage below
/// instead of revealing it.
///
/// No covered track at all keeps the void (the panel background shows
/// through) — the same gap semantics playback and the scrub preview
/// already have.
class CanvasTrackStackView extends StatelessWidget {
  const CanvasTrackStackView({
    super.key = const ValueKey<String>('canvas-track-stack-view'),
    required this.globalFrame,
    required this.positionsOf,
    required this.stackOf,
    required this.pictures,
    required this.cameraFrameSize,
    required this.cameraPoseOf,
    required this.cameraLanding,
    this.cameraViewEnabled = true,
    this.run,
    this.stands,
    this.viewport,
    this.background = ProjectBackground.defaultBackground,
    this.backdropArgb = defaultProjectBackdropArgb,
    this.backdropNone = false,

    this.pasteboardArgb = defaultProjectPasteboardArgb,
    this.pasteboardNone = false,
    this.pasteboardReach = PasteboardReach.whole,
  });

  /// The parked global frame (the session's gap parking): moves per
  /// gesture move, null = no parking (the degenerate no-cut state) —
  /// nothing shows.
  final ValueListenable<int?> globalFrame;

  /// Live per-track resolution (resolveTrackStackContributions over the
  /// CURRENT project layout — never playlist snapshots, so edits made
  /// while parked show up on the next build). An O.L answers with BOTH
  /// cuts, the leaving one first.
  final List<TrackStackContribution> Function(int globalFrame) positionsOf;

  /// A covered cut's frame as a run shows it — its composite tree under the
  /// V row's fx ([EditingCanvas.playedStackAt]).
  final List<CompositeNode<CanvasStackRow>> Function(Cut cut, int frameIndex)
  stackOf;

  /// The frames' pictures — the canvas's own, every cut here shows — and
  /// the signal that one landed.
  final StackRun pictures;

  /// Whether the CAMERA VIEW is on — the same view-mode flag the canvas
  /// takes, and the reason this stack no longer crops unconditionally.
  ///
  /// ★A ruler scrub parks per move in a gap (UI-R7 #9), so the parked stack
  /// is what the canvas shows while you drag through one (until I-57 ② it
  /// showed another cut's frames this way too). It used to be the one
  /// display path that ignored the toggle, which meant dragging the ruler
  /// reframed the canvas into the camera crop even with camera view off.
  /// The law is one line now: camera view decides the framing, wherever the
  /// picture comes from.
  final bool cameraViewEnabled;

  final CanvasSize cameraFrameSize;
  final CameraPose Function(Cut cut, int frameIndex) cameraPoseOf;

  /// How a cut's picture seen through the camera lands on the screen
  /// (`Camera.shotLanding`, F-652-Q1) — its picture and its cut alike
  /// ([CameraShotAt.landing]).
  final PictureLanding cameraLanding;

  /// Null where this view's cuts make what they lack themselves
  /// ([FramePictureView.laysWhatItMisses]): a parked frame, an O.L partner
  /// — 「스크럽하던 뭐던 존재하는게 보여야함」 (F-206).
  ///
  /// Set where a run PLAYS through it: the warmer follows the run and is the
  /// one maker of its pictures, in the order the run wants them, so each cut
  /// here shows what has landed ([FramePictureView]) and the film
  /// changes frames whole, across its cuts as within one
  /// ([_WholeFilmFrames]). ↩️It composed the frame under the playhead
  /// itself, beside a warmer that was baking the playlist from wherever
  /// play had been pressed — two makers, one picture between them at the
  /// worst moment.
  final TrackStackRun? run;

  /// Where what this view shows is the canvas's frame: the playhead is
  /// drawn as it goes up ([FrameOnCanvas]). Null where it is laid over
  /// another's — an O.L partner.
  final TrackStackStands? stands;

  /// The panel's live pan/zoom; identity when null.
  final CanvasViewport? viewport;

  /// The project background: the paper of the bottom covered track.
  final ProjectBackground background;

  /// The BACKDROP (R3b): the panel-wide floor this stack sits on — what
  /// an uncovered frame shows (the old void) and what a translucent cut
  /// reveals. A fade lays its own screen instead (F-192). The project's,
  /// alpha and all: the floor lays it over the panel's ground
  /// ([backdropOnScreen]).
  final int backdropArgb;

  /// The bottom covered track's stage apron (R3b): fills its camera frame
  /// under the paper, and fades with the cut unit.
  final int pasteboardArgb;

  /// Whether the backdrop and the pasteboard are ABSENT (F-114): on screen
  /// each is the checkerboard where it would be.
  final bool backdropNone;
  final bool pasteboardNone;

  /// How far the pasteboard reaches past each cut's paper (I-109) — the
  /// wall its pictures stand behind and its plane is laid to.
  final PasteboardReach pasteboardReach;

  @override
  Widget build(BuildContext context) => _WholeFilmFrames(
    globalFrame: globalFrame,
    landings: pictures.landings,
    run: run,
    stands: stands,
    builder: _frame,
  );

  Widget _frame(BuildContext context, int? frame, CanvasStand? stood) {
    final positions = frame == null
        ? const <TrackStackContribution>[]
        : positionsOf(frame);
    final ratio = EffectiveDevicePixelRatio.of(context);
    final view = viewport ?? CanvasViewport();
    // The BACKDROP floor (R3b): the void is retired — an uncovered frame
    // shows the stage's floor, exactly what an opaque export bakes there.
    // An ABSENT backdrop (F-114) is the checkerboard, as on the editing
    // canvas. Seen through the camera, the floor past its frame is the
    // letterbox ([StageFloorPainter]).
    //
    // As the SCREEN shows the backdrop ([backdropOnScreen]): the film lies
    // over the editing canvas's own planes, so its floor is the backdrop
    // over the panel's ground, once — opaque, where the editing canvas's
    // planes would show through it twice.
    final floor = CustomPaint(
      key: const ValueKey<String>('canvas-track-stack-floor'),
      painter: StageFloorPainter(
        backdrop: _floorOnScreen,
        camera: cameraViewEnabled
            ? (frameSize: cameraFrameSize, viewport: viewport)
            : null,
        devicePixelRatio: ratio,
      ),
      child: const SizedBox.expand(),
    );
    if (positions.isEmpty) {
      return SizedBox.expand(
        key: const ValueKey<String>('canvas-track-stack-void'),
        child: floor,
      );
    }
    // The unit alpha of each contribution: its transition share. The
    // weights that follow turn those into source-over alphas — see
    // [sourceOverWeights] for why they are not the same number.
    final weights = trackGroupSourceOverWeights(positions, [
      for (final position in positions) position.opacity,
    ]);
    final [first, ...rest] = [
      for (final (i, position) in positions.indexed)
        _unitOf(position, weights[i], view),
    ];
    // 🗣️a-cut-change-remounts-every-timeline-row-Q2 (유저 「한 화면에 섞어
    // 그린다(근본)」) ④: the film's cuts on ONE screen, as the editing
    // canvas lays an O.L on its own — the first cut's picture the screen's,
    // laid with its planes under it ([_laidFirst]), and every other cut a
    // guest of that screen, what its unit lays around its picture parts of
    // the same stack ([_shownOn]) — its planes laid alike ([_planes]).
    // Each cut's view is kept by its own key wherever it is laid
    // ([TrackStackPictureKey]) — first or a guest — so the cut an O.L
    // leaves alone takes the screen with its own pictures: an O.L holds one
    // screen, not two. A cut standing alone is laid as the canvas lays it
    // standing still, so pressing Play changes no pixel.
    // ↩️Each cut was a view of its own with a texture of its own, a panel's
    // size, under Flutter's layers — its fade an Opacity, its shot a clip —
    // and an O.L opened the second as it came. Laid that way the planes of
    // a unit thinned as one were handed to its picture's texture
    // (`planesUnder`, 유저 2026-12-01: 「이 ol부분 자주 무겁거나 튕기는거
    // 같은데」 — 🔬the raster thread's p95 21.5–23.9 ms a frame inside an
    // O.L, 4.0 outside), so the fade thinned a texture; on one screen the
    // engine thins the cut an O.L brings in as a group, and Flutter lays no
    // layer at all.
    return Stack(
      key: const ValueKey<String>('canvas-track-stack-frames'),
      fit: StackFit.expand,
      children: [
        floor,
        _pictureOf(
          first,
          view,
          screen: (
            around: (picture) => _laidFirst(first, view, ratio, picture),
            over: [
              if (_nameTagsOf(first, view) case final tags?)
                ShownGuest(tags, around: (tags, _) => [?tags]),
              ShownParts(_overFirst(first, view)),
              for (final unit in rest) _shownOn(unit, view, ratio),
            ],
            stood: stood,
          ),
        ),
      ],
    );
  }

  /// What the first cut of a frame lays on its screen with its [picture]:
  /// the picture as the editing canvas lays its own ([laidOnItsStage]) —
  /// the stage's planes under it where it is the stage's, cut where the
  /// camera's shot cuts it. What lies over it — its shot's name tags
  /// ([_nameTagsOf]), then [_overFirst] — goes on the same screen over it.
  List<ScreenStackPart> _laidFirst(
    _Unit unit,
    CanvasViewport view,
    double ratio,
    StackedScreen picture,
  ) => laidOnItsStage(picture, unit.isStage ? _planes : null, (
    canvasSize: unit.position.cut.canvasSize,
    shot: unit.shot,
    view: view,
    devicePixelRatio: ratio,
  ));

  /// What lies over the first cut's picture and its shot's name tags
  /// ([_laidFirst]): its veils, and where the cut is thinned — an O.L
  /// dissolving it into nothing — the floor over all of it at the share it
  /// gives up, as the editing canvas washes its own (`backdropShareUnder`):
  /// its planes lie on the screen under it, and a picture thinned over them
  /// would show them through it.
  List<ScreenStackPart> _overFirst(_Unit unit, CanvasViewport view) {
    final weight = unit.isStage ? unit.unitOpacity : unit.pictureOpacity;
    final floor = stackPaintOfPlane(_floorOnScreen);
    return [
      ..._veilsOf(unit, view, thinnedBy: 1),
      if (floor != null && weight < 1)
        StackedGroup([
          StackedQuad(
            stackCornersOf(_reachOf(unit)),
            floor,
            viewport: view,
            landing: PictureLanding.fitted,
          ),
        ], opacity: strengthOf(1 - weight)),
    ];
  }

  /// The backdrop as the screen shows it ([backdropOnScreen]): the film's
  /// floor.
  StagePlane get _floorOnScreen => backdropOnScreen((
    color: stageColorOnScreen(backdropArgb),
    none: backdropNone,
  ), stageGround);

  /// [positions] — the cuts of an O.L but the one a view shows — laid OVER
  /// that view's picture, on its one screen ([FramePictureView.over]): each
  /// cut's picture a guest of that screen, and what its unit lays around
  /// the picture parts of the same stack ([_shownOn]), at the shares
  /// [_frame] lays them at — one frame, held and moved as one.
  List<ShownOver> shownOver(
    List<TrackStackContribution> positions, {
    required double devicePixelRatio,
  }) {
    final view = viewport ?? CanvasViewport();
    final weights = trackGroupSourceOverWeights(positions, [
      for (final position in positions) position.opacity,
    ]);
    return [
      for (final (i, position) in positions.indexed)
        _shownOn(_unitOf(position, weights[i], view), view, devicePixelRatio),
    ];
  }

  /// [position] at [weight], seen through [view]: through the camera when
  /// the camera view is on, the stage's when it is the bottom track's, and
  /// thinned as its fade thins it.
  _Unit _unitOf(
    TrackStackContribution position,
    double weight,
    CanvasViewport view,
  ) {
    final cut = position.cut;
    final pose = cameraViewEnabled
        ? cameraPoseOf(cut, position.localFrameIndex)
        : null;
    // The stage — paper, apron — belongs to the bottom covered TRACK, and
    // to EVERY contribution of it: a 場面転換 cross-fades the whole screen,
    // so the arriving cut brings its own paper and the weights mix the two.
    // Tracks above composite transparently over it.
    final isStage = position.isBottomTrack;
    return (
      position: position,
      shot: pose == null
          ? null
          : (
              pose: pose,
              frameSize: cameraFrameSize,
              frameView: viewportAfter(
                view,
                cameraProjectionMatrix(pose, cameraFrameSize),
              ),
              landing: cameraLanding,
            ),
      isStage: isStage,
      unitOpacity: isStage ? weight : 1,
      pictureOpacity: isStage ? 1 : weight,
    );
  }

  /// [unit]'s picture, followed by its own view — kept by its cut's key in
  /// this stack ([TrackStackPictureKey]) — on the [screen] the others are
  /// laid on, or null for a guest of it.
  FramePictureView _pictureOf(
    _Unit unit,
    CanvasViewport view, {
    _ScreenOfTheStack? screen,
  }) {
    final cut = unit.position.cut;
    final frame = unit.position.localFrameIndex;
    return FramePictureView(
      key: TrackStackPictureKey(
        key ?? const ValueKey<String>('canvas-track-stack-view'),
        cut.id,
      ),
      run: pictures,
      picture: (
        cut: cut,
        frameIndex: frame,
        paintPaper: unit.isStage,
        ghosts: FrameGhosts.none,
      ),
      nodes: stackOf(cut, frame),
      viewport: unit.shot?.frameView ?? view,
      panelsView: unit.shot == null ? null : view,
      landing: unit.shot?.landing ?? PictureLanding.fitted,
      // A run's frames are made ahead of it by its warmer; parked, a cut
      // makes what it lacks — and a drag parks one frame after another, so
      // a cut shows its last whole frame until the next one is
      // ([FramePictureView.wholeFrames]).
      laysWhatItMisses: run == null,
      around: screen?.around,
      over: screen?.over ?? const [],
      stood: screen?.stood,
    );
  }

  /// [unit] on the screen of the view it is laid over: its picture's view a
  /// guest there, laid with what its unit lays around it ([_partsOf]).
  ShownGuest _shownOn(_Unit unit, CanvasViewport view, double ratio) =>
      ShownGuest(
        _pictureOf(unit, view),
        riders: [?_nameTagsOf(unit, view)],
        around: (picture, riders) =>
            _partsOf(unit, view, ratio, picture, tags: riders.firstOrNull),
      );

  /// [unit]'s shot's name tags — its shot's own picture of them
  /// (`FrameGhosts.nameTags`, stacked as the warmer stacks it) — laid
  /// where the camera's frame stands: seen through the camera, the frame
  /// [view] lays, still while the camera moves; through none, where the
  /// camera stands on the cut's canvas. Fitted, as the frame is laid
  /// ([cameraFrameOutline]) — kept by its cut's key in this stack, as its
  /// picture is ([TrackStackPictureKey]). None where the shot names no one:
  /// a picture of nothing is a pass of the screen for nothing.
  ///
  /// 🗣️F-651 (유저 2026-12-12: 「완성된 카메라 위에 올리는식으로 구조
  /// 바꿔서 안흔들리게」). ↩️Rows of the cut's picture, laid back through
  /// the camera onto the canvas's grid at every frame.
  FramePictureView? _nameTagsOf(_Unit unit, CanvasViewport view) {
    final cut = unit.position.cut;
    final frame = unit.position.localFrameIndex;
    final tags = nameTagsPictureOf(cut, frame);
    final nodes = pictures.pictures.stackOf(tags);
    if (nodes.isEmpty) {
      return null;
    }
    return FramePictureView(
      key: TrackStackPictureKey(
        key ?? const ValueKey<String>('canvas-track-stack-view'),
        cut.id,
        FrameGhosts.nameTags,
      ),
      run: pictures,
      picture: tags,
      nodes: nodes,
      viewport: unit.shot == null
          ? viewportOfTheShot(
              view,
              shotPlacement(cameraPoseOf(cut, frame), cameraFrameSize),
            )
          : view,
      landing: PictureLanding.fitted,
      laysWhatItMisses: run == null,
    );
  }

  /// What [unit] lays on a screen with its [picture] — none yet where null:
  /// the stage's planes under it, its veils over it, the picture cut where
  /// the camera's shot cuts it ([shotOutlines]) — the unit thinned as one
  /// where it is the stage, a track's above it its picture and veils.
  List<ScreenStackPart> _partsOf(
    _Unit unit,
    CanvasViewport view,
    double ratio,
    StackedScreen? picture, {
    required StackedScreen? tags,
  }) {
    final cut = unit.position.cut;
    final shot = unit.shot;
    return [
      StackedGroup([
        if (unit.isStage)
          ...stagePlaneParts(_planes, (
            canvasSize: cut.canvasSize,
            shot: shot,
            view: view,
            devicePixelRatio: ratio,
          )),
        if (picture != null)
          StackedGroup(
            [picture],
            opacity: strengthOf(unit.pictureOpacity),
            within: shotOutlines(view, shot, cut.canvasSize),
          ),
        // Its shot's name tags, thinned with its picture — what stands in
        // the shot ends where the shot does: its picture is the frame's.
        if (tags != null)
          StackedGroup([tags], opacity: strengthOf(unit.pictureOpacity)),
        ..._veilsOf(unit, view, thinnedBy: unit.pictureOpacity),
      ], opacity: strengthOf(unit.unitOpacity)),
    ];
  }

  /// Where [unit] lays what lies across it: seen through the camera its
  /// frame, through none its pasteboard as far as it reaches.
  Rect _reachOf(_Unit unit) => unit.shot == null
      ? unit.position.cut.canvasSize.pasteboardAt(pasteboardReach).rect
      : cameraFrameSize.canvasRect;

  /// [unit]'s veils across its reach ([_reachOf]), [thinnedBy] what thins
  /// its picture where nothing thins them as one with it — fitted, as the
  /// painter lays them where a unit stands apart (`PlaybackFramePainter`).
  List<ScreenStackPart> _veilsOf(
    _Unit unit,
    CanvasViewport view, {
    required double thinnedBy,
  }) => [
    for (final veil in unit.position.veils)
      StackedQuad(
        stackCornersOf(_reachOf(unit)),
        StackColour(
          transitionVeilColour(veil, thinnedBy: thinnedBy).toARGB32(),
        ),
        viewport: view,
        landing: PictureLanding.fitted,
      ),
  ];

  /// The stage's planes a stage's cut lies on, the screen's own or a
  /// guest of it alike ([stagePlaneParts]).
  StagePlanesUnder get _planes => (
    pasteboard: (
      color: stageColorOnScreen(pasteboardArgb),
      none: pasteboardNone,
    ),
    reach: pasteboardReach,
    paperNone: background.none,
  );
}

/// What a track stack's picture of a cut is kept by — the film's, an O.L's
/// other cut on a canvas's screen ([CanvasTrackStackView.shownOver]): the
/// cut's own in the stack ([scope], the stack's key), so a cut coming or
/// going leaves another's picture where it is, and a cut moved from a
/// guest of the screen to the screen's own — the one an O.L leaves alone —
/// keeps the pictures it holds.
///
/// ⚖️(12-08) The cut that takes the screen's seat opens its box there: one
/// texture where an O.L ends, as one opened where it began while each cut
/// had a texture of its own. Kept by one key for the screen whichever cut
/// it shows, it opened none — but the cut left alone showed the leaving
/// cut's last whole frame until its own was made (🚨「each cut keeps its
/// own stack」, `canvas_track_stack_view_test.dart`). Global, so no two
/// stacks mounted at once share a [scope]: each mount keys its own
/// (`EditorCanvasArea`).
final class TrackStackPictureKey extends GlobalKey<State<StatefulWidget>> {
  const TrackStackPictureKey(
    this.scope,
    this.cut, [
    this.picture = FrameGhosts.none,
  ]) : super.constructor();

  final Key scope;
  final CutId cut;

  /// Which of the cut's pictures: its frame's, or its shot's name tags'
  /// (`FrameGhosts.nameTags`).
  final FrameGhosts picture;

  @override
  bool operator ==(Object other) =>
      other is TrackStackPictureKey &&
      other.scope == scope &&
      other.cut == cut &&
      other.picture == picture;

  @override
  int get hashCode => Object.hash(scope, cut, picture);
}

/// A covered cut's share of a frame ([CanvasTrackStackView._unitOf]): seen
/// through the camera's [shot] or none, the stage's or a track's above it,
/// and what thins it — the stage's fade the whole unit ([unitOpacity]), a
/// track's above it its picture and veils ([pictureOpacity]).
typedef _Unit = ({
  TrackStackContribution position,
  CameraShotAt? shot,
  bool isStage,
  double unitOpacity,
  double pictureOpacity,
});

/// 🚨A FILM CHANGES FRAMES WHOLE, ACROSS ITS CUTS AS WITHIN ONE (유저
/// 2026-10-15, F-365-Q2: 「컷을 넘을 때도 직전 그림을 남기고, 건너뛴 프레임
/// 수를 재생 버튼 왼쪽에 빨갛게」). Under a run, the frame shown is the
/// run's — or, while its picture is not all there, the last one that was.
/// Each cut's view changes its own frames whole ([FramePictureView]),
/// but a cut coming in is a view of its own, with no frame of its own to
/// leave standing: it showed its paper until its rows landed.
///
/// ⚠️Past the frame a run is put on, only a clock that goes on without a
/// picture asks for a frame that is not whole — skipping frames — and every
/// frame it leaves so is counted dropped by the same question
/// (`CanvasPlaybackController.frameIsThere`), so what stands in for it is
/// never shown silently. A clock that waits
/// stands on the last whole frame itself (F-365-Q1, `playheadWay`):
/// ⛔holding the picture here while ITS playhead went on was turned down —
/// the playhead on one frame and the screen on another.
///
/// The first frame a clock asks for is shown whatever it holds — there is
/// no other to show — and parked, every frame is shown as it is asked for:
/// the cuts make what they lack themselves, and leave their own last whole
/// frame standing.
class _WholeFilmFrames extends StatefulWidget {
  const _WholeFilmFrames({
    required this.globalFrame,
    required this.landings,
    required this.run,
    required this.stands,
    required this.builder,
  });

  final ValueListenable<int?> globalFrame;

  /// That a frame's picture landed ([StackRun.landings]).
  final Listenable landings;
  final TrackStackRun? run;

  /// [CanvasTrackStackView.stands].
  final TrackStackStands? stands;

  /// The film at [frame], and where the playhead stood for it.
  final Widget Function(BuildContext context, int? frame, CanvasStand? stood)
  builder;

  @override
  State<_WholeFilmFrames> createState() => _WholeFilmFramesState();
}

class _WholeFilmFramesState extends State<_WholeFilmFrames> {
  /// The frame on screen: the one asked for, or the last whole one.
  late int? _shown = widget.globalFrame.value;

  /// Where the playhead stood for [_shown].
  CanvasStand? _stood;

  @override
  void initState() {
    super.initState();
    widget.globalFrame.addListener(_look);
    widget.landings.addListener(_look);
  }

  @override
  void didUpdateWidget(_WholeFilmFrames oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.globalFrame, widget.globalFrame)) {
      oldWidget.globalFrame.removeListener(_look);
      widget.globalFrame.addListener(_look);
    }
    if (!identical(oldWidget.landings, widget.landings)) {
      oldWidget.landings.removeListener(_look);
      widget.landings.addListener(_look);
    }
    // Another clock, another run: what stands, stands until what is asked
    // for now is whole.
    final asked = widget.globalFrame.value;
    if (_isWhole(asked)) {
      _shown = asked;
    }
  }

  @override
  void dispose() {
    widget.globalFrame.removeListener(_look);
    widget.landings.removeListener(_look);
    widget.stands?.canvas.awaitsTheFilm = false;
    super.dispose();
  }

  bool _isWhole(int? frame) =>
      frame == null || (widget.run?.frameIsThere(frame) ?? true);

  /// The frame asked for, or a picture landed: the frame asked for goes up
  /// once it is whole.
  void _look() {
    final asked = widget.globalFrame.value;
    final whole = asked == _shown || _isWhole(asked);
    widget.stands?.canvas.awaitsTheFilm = !whole;
    if (whole && asked != _shown) {
      setState(() => _shown = asked);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_shown == widget.globalFrame.value) {
      _stood = switch (widget.stands) {
        (:final canvas, :final stand, :final carried) => (
          canvas: canvas,
          stand: stand(),
          carried: carried(),
        ),
        null => null,
      };
    }
    return widget.builder(context, _shown, _stood);
  }
}
