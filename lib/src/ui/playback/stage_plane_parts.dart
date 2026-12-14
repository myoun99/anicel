import '../../core/display_filter.dart' show PictureLanding;
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart'
    show PasteboardBounds, PasteboardReach;
import '../canvas/canvas_layer_stack_view.dart'
    show
        ScreenStackPart,
        StackedGroup,
        StackedOutline,
        StackedQuad,
        StackedScreen,
        stackCornersOf;
import '../canvas/display_resample.dart' show displayEdgeAntiAliased;
import '../canvas/stage_planes_painter.dart'
    show StagePlane, absentPlaneChecker, stackPaintOfPlane;
import 'camera_shot.dart'
    show CameraShotAt, cameraFrameOutline, laidCutTo, shotOutlines;

/// The planes of the stage a cut's picture lies on, past the floor: its
/// PASTEBOARD, as far as it [reach]es, and whether its paper is ABSENT
/// ([paperNone]) — the paper that is there is the picture's own, drawn with
/// its rows.
typedef StagePlanesUnder = ({
  StagePlane pasteboard,
  PasteboardReach reach,
  bool paperNone,
});

/// Where a cut's stage is seen: its [canvasSize], the camera's [shot] it
/// is seen through (null: none), the panel's [view], and the display's
/// [devicePixelRatio] — what its planes are laid by, besides themselves.
typedef StageSeen = ({
  CanvasSize canvasSize,
  CameraShotAt? shot,
  CanvasViewport view,
  double devicePixelRatio,
});

/// The stage's planes under a cut of `canvasSize` on the screen its
/// picture is shown on — parts of that screen's stack, laid before the
/// picture ([FramePictureView.around], `ShownGuest.around`): seen through
/// no camera, the pasteboard as far as it reaches and an absent paper's
/// checkerboard, through the panel's [view]; through the [shot], what the
/// camera sees — the apron where it sees the pasteboard, and an absent
/// paper's checkerboard, in its frame. Fitted, as the panel's view is.
///
/// 🚨ONE RASTERISER FOR EVERY CUT'S PLANES (card the-stage-planes-on-one-
/// rasteriser): the cut a screen is its own — the editing canvas's, the
/// film's first — lays them here as an O.L's other cut, a guest of that
/// screen, lays its own, so the cut an O.L leaves alone takes the screen
/// with the planes it showed. ↩️The screen's own cut had them painted by
/// Flutter under its texture (`StagePlanesPainter` seen through no
/// camera, `PlaybackFramePainter` through one) and a guest by the engine on
/// the screen: a turned edge — the camera's frame, the wall of the
/// pasteboard it sees, an absent paper's edge — and the corner of a plane
/// anti-aliased up to 26 levels apart (🔬12-09), a jump of those pixels as
/// the O.L ended. Laid by Flutter through the view, a plane's display list
/// was as large as the pasteboard, and a raster cache entry was sized from
/// it: 369 MiB × zoom² × dpr², ~1 GB measured on an empty project, till
/// the painter clipped to its box.
///
/// 🚨ONE LAW FOR EVERY CUT SEEN WITHOUT A CAMERA
/// (conte-playback-hides-the-pasteboard, 유저 10-13 「둘 다 보인다(편집
/// 캔버스처럼)」): a run seen through no camera shows what the canvas shows,
/// past its edge too. ↩️It was the canvas panel's own, and the film, cut at
/// its canvas's edge, laid no pasteboard at all.
///
/// ★THE PASTEBOARD IS A PLACE, NOT A WASH (유저, R2 #3). The backdrop and
/// the pasteboard used to fill the whole panel, one over the other — which
/// is a stack for ALPHA and says nothing about where either one is. An
/// opaque pasteboard therefore covered the backdrop everywhere and forever:
/// the user had three colours in the settings and could only ever see two
/// of them, and changing the pasteboard repainted what they meant by "the
/// background". The pasteboard is drawn only where the pasteboard IS, and
/// the backdrop — the floor (`StageFloorPainter`) — is what lies beyond it.
///
/// 🚨★★★WHERE IT IS = THE DRAWING BOUND, [PasteboardBounds] (F-114, 유저
/// 2026-09-12: 「3x에서만 그려지는데 배경 색 설정하면 페이스트보드가 5x크기로
/// 보이고 … 그려지는건 제대로 3x인데. 법 나뉘어져있는거같으니 통일」). It
/// was a SHOWING number of its own — `Project.pasteboardMargin`, default 2.0
/// canvases per side, set in the project background window — kept apart on
/// the argument that at the drawing bound the backdrop only showed below
/// about 20% zoom. The bound became 3×3 at H2 (2026-08-22) while that number
/// stayed at five, so the plane showed a pasteboard two canvases wider than
/// anything could be drawn on. One wall now: the plane stops exactly where
/// ink stops — at the project's pasteboard size since I-109 ([reach]), the
/// very wall the floor's pictures stand behind. Through the camera too:
/// past its wall the camera sees what lies under the cut, as the canvas
/// shows the backdrop there — and with the pasteboard off, the paper alone.
///
/// 🚨F-114 (유저 2026-09-15: 「없음버튼 누르면 없는상태. 즉 해당 용지부분이
/// 체크무늬되도록. 페이스트보드도 백그라운드도 동일하게」): an ABSENT plane is
/// the checkerboard over exactly the region that plane would fill — one rule
/// for the three ([stackPaintOfPlane]). ON SCREEN ONLY: an export lays its
/// apron by its own painter (`PlaybackFramePainter`), and an absent plane
/// prints nothing. A paper that is there stays the layer stack's to paint,
/// alpha and all; an absent one paints nothing in the stack, so its
/// checkerboard is laid here, under the artwork — through the camera too,
/// where the camera sees the paper. ↩️Nothing was laid on a cut's run seen
/// through the camera, so the apron showed in the paper's place there and
/// the checkerboard on the film.
///
/// 🚨playback-picture-is-not-the-canvas-picture (유저 10-13 「끝에 흰 선」):
/// the paper that is there is not laid here. Painted under the rows, it
/// filled the canvas to its edge — under a level image whose last pixel the
/// edge cuts part-way, which the stack's own paper yields to (#15) — and
/// showed white through it.
///
/// The letterbox past the camera's frame is the FLOOR's, laid once under
/// every cut (`StageFloorPainter`). ↩️Each stage contribution laid its own
/// over the whole screen, opaque, under its fade — so in an O.L the
/// arriving cut covered the leaving one and the dissolve went through the
/// letterbox (measured 10-10: two white papers met at (99,102,104)), and a
/// fade showed it where the backdrop is.
///
/// 🚨They land where the picture over them lands — the panel's view, its
/// pan snapped as every canvas-space part's is (P8) —, and an absent
/// paper's edge is cut where the paper's own is (F-67-paper-edge,
/// `displayEdgeAntiAliased`), so turning the paper off and on moves no
/// edge (stage-planes-are-not-pan-snapped: measured 10-23 at a pan of
/// 10.3, an absent paper's edge was a blended column at 100% and at 150%
/// where the paper's own was crisp).
List<ScreenStackPart> stagePlaneParts(
  StagePlanesUnder planes,
  StageSeen seen,
) {
  final (:canvasSize, :shot, :view, :devicePixelRatio) = seen;
  final board = canvasSize.pasteboardAt(planes.reach).rect;
  final apron = stackPaintOfPlane(planes.pasteboard);
  if (shot == null) {
    return [
      if (apron != null)
        StackedQuad(
          stackCornersOf(board),
          apron,
          viewport: view,
          landing: PictureLanding.fitted,
        ),
      if (planes.paperNone)
        StackedQuad(
          stackCornersOf(canvasSize.canvasRect),
          absentPlaneChecker,
          viewport: view,
          landing: PictureLanding.fitted,
          onTheGrid: !displayEdgeAntiAliased(view, devicePixelRatio),
        ),
    ];
  }
  final frame = shot.frameSize.canvasRect;
  return [
    StackedGroup(
      [
        if (apron != null)
          StackedGroup(
            [
              StackedQuad(
                stackCornersOf(frame),
                apron,
                viewport: view,
                landing: PictureLanding.fitted,
              ),
            ],
            within: [
              StackedOutline(
                stackCornersOf(board),
                viewport: shot.frameView,
                landing: PictureLanding.fitted,
              ),
            ],
          ),
        if (planes.paperNone)
          StackedQuad(
            stackCornersOf(canvasSize.canvasRect),
            absentPlaneChecker,
            viewport: shot.frameView,
            landing: PictureLanding.fitted,
          ),
      ],
      // 🔬Cut where the picture over them is (1110's CI, 관제 12-14):
      // ↩️on the frame's own outline, anti-aliased, the pasteboard came
      // through a fiftieth in the column past a magnified picture's last.
      within: [cameraFrameOutline(view, shot, canvasSize)],
    ),
  ];
}

/// What the cut a screen is its own lays its [picture] with: the stage's
/// [planes] under it ([stagePlaneParts]) — none where null: a track's
/// above the stage — and the picture cut where the camera's shot it is
/// [seen] through cuts it ([shotOutlines], [laidCutTo]). The editing
/// canvas's and the film's first cut's alike, so pressing Play changes no
/// pixel.
List<ScreenStackPart> laidOnItsStage(
  StackedScreen picture,
  StagePlanesUnder? planes,
  StageSeen seen,
) => [
  if (planes != null) ...stagePlaneParts(planes, seen),
  ...(laidCutTo(
            shotOutlines(seen.view, seen.shot, seen.canvasSize),
          )?.call(picture) ??
      [picture]),
];
