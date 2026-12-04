import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/convex_clip.dart' show convexIntersection, convexOutset;
import '../../core/display_filter.dart' show PictureLanding;
import '../../models/camera_pose.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart'
    show PasteboardBounds, PasteboardReach;
import '../../models/project_background.dart';
import '../canvas/display_resample.dart'
    show displayEdgeAntiAliased, rectOutwardOnGrid;
import '../canvas/outline_clipper.dart';
import '../canvas/viewport_canvas_transform.dart';
import '../effective_device_pixel_ratio.dart';
import 'playback_frame_painter.dart';

/// The camera a run is seen through on the canvas, at the frame it shows:
/// its pose, the frame it projects into, the view the canvas is seen
/// through — the panel's with that projection under it
/// ([CanvasLook.frameViewThrough]) — and how the picture it shoots lands
/// on the screen (`Camera.shotLanding`, F-652-Q1): the picture and every
/// cut at its edge alike ([pictureOutlineOnScreen]).
typedef CameraShotAt = ({
  CameraPose pose,
  CanvasSize frameSize,
  CanvasViewport frameView,
  PictureLanding landing,
});

/// A run seen through the camera on the canvas
/// (playback-plays-the-screen-material): [child] — the canvas drawn through
/// the camera — in the camera's frame where the panel's [view] shows it, on
/// the stage's apron, with everything past the frame letterboxed and
/// nothing of the canvas past its own edge (the film shows no pasteboard:
/// 「페이스트보드는 포함 안 시킴」).
///
/// The frame, the letterbox and the apron are the composite view's, painted
/// by its own painter ([PlaybackFramePainter], no paper and no picture of
/// its own); the picture in them is the canvas's rows, not a composite.
/// ↩️A run seen through the camera played on that view, from a composite
/// made for every frame — a second picture of what the canvas holds.
///
/// ⛔THERE WHETHER OR NOT THERE IS A [shot]: without one it paints nothing
/// and cuts nothing. A wrapper that came and went with the camera would
/// mount [child] again — the canvas's stack and every image it holds —
/// whenever the camera view is turned on or off under a run, and at every
/// run's start and end.
class CameraShot extends StatelessWidget {
  const CameraShot({
    super.key,
    required this.view,
    required this.shot,
    required this.canvasSize,
    required this.background,
    required this.pasteboardColor,
    required this.pasteboardNone,
    required this.pasteboardReach,
    required this.child,
  });

  /// The panel's view — the camera's frame is laid in it.
  final CanvasViewport view;

  /// The camera [child] is seen through — null for a canvas seen through
  /// none.
  final CameraShotAt? shot;

  final CanvasSize canvasSize;

  /// The project's paper: [child]'s own, drawn with its rows — laid here
  /// only where it is ABSENT (F-114), as the checkerboard in its place.
  final ProjectBackground background;

  /// The stage's apron: what the camera sees past the paper. An ABSENT
  /// pasteboard (F-114) is the checkerboard here, as on the editing canvas.
  final Color pasteboardColor;
  final bool pasteboardNone;

  /// How far the pasteboard reaches past the paper (I-109) — where the
  /// camera sees the apron.
  final PasteboardReach pasteboardReach;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final shot = this.shot;
    final ratio = EffectiveDevicePixelRatio.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(
          painter: shot == null
              ? null
              : PlaybackFramePainter(
                  canvasSize: canvasSize,
                  viewport: view,
                  devicePixelRatio: ratio,
                  cameraPose: shot.pose,
                  cameraFrameSize: shot.frameSize,
                  // The paper is the canvas's own, drawn with its rows;
                  // here is only its plane where it is ABSENT — the
                  // checkerboard, as the film lays it through the camera.
                  // ↩️Nothing was laid, so the apron showed in the paper's
                  // place on a cut's run and the checkerboard on the film.
                  paperBackground: background,
                  paintPaper: background.none,
                  pasteboardColor: pasteboardColor,
                  pasteboardNone: pasteboardNone,
                  pasteboardReach: pasteboardReach,
                  checkersAbsentPlanes: true,
                ),
        ),
        ShotClip(
          outline: pictureOutlineOnScreen(view, shot, canvasSize, ratio),
          child: child,
        ),
      ],
    );
  }
}

/// [child] cut to [outline] as a run is cut ([shotClipOnScreen]) — and cut
/// nowhere without one: a cut seen through no camera shows what its canvas
/// shows, past its edge too.
///
/// ⛔THERE EITHER WAY, for [CameraShot]'s reason: a clip that came and went
/// with the camera would mount [child] again.
class ShotClip extends StatelessWidget {
  const ShotClip({super.key, required this.outline, required this.child});

  /// Where on the screen [child] is cut — null where nothing is.
  final List<Offset>? outline;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final outline = this.outline;
    final cut = outline == null
        ? null
        : shotClipOnScreen(outline, EffectiveDevicePixelRatio.of(context));
    return ClipPath(
      clipBehavior: cut?.behavior ?? Clip.none,
      clipper: cut == null ? null : OutlineClipper(cut.corners),
      child: child,
    );
  }
}

/// How a run on a screen of [devicePixelRatio] is cut to [outline]
/// ([pictureOutlineOnScreen], [cameraFrameOnScreen]): out to the whole
/// device pixels around it, so the cut falls on no pixel the picture
/// covers in part — that pixel is the picture's, drawn by the law the
/// canvas draws its own edge by ([displayEdgeAntiAliased]).
///
/// 🚨playback-picture-is-not-the-canvas-picture (유저 10-13: 「재생하면
/// 미묘하게 화면 움직이는데 … 배율따라서 끝에 흰 선」): cut ON the outline
/// and anti-aliased, a pixel the canvas covers in part was thinned a second
/// time over what lies past it — along every edge not on a whole pixel,
/// the right and the bottom at most zooms, all four once the pan's phase
/// is in. What the cut lets through instead is less than a pixel past the
/// outline, which the canvas standing still shows whole.
///
/// A turned outline has no whole pixels to grow to: each of its edges goes
/// out a pixel's diagonal, past every pixel the edge crossed, and stays
/// anti-aliased.
///
/// 🚨An edge ON a whole pixel stays there, however it was reached
/// (conte-picture-print-and-live-part-at-edges): 🔬a conte picture's live
/// one, through its box's logical pixels at a ratio of 1.25, put the
/// canvas's foot at 313.00000000000006 where its print, in the raster's
/// own pixels, put it at 313 — out to whole pixels, a row of what lies
/// past the canvas more.
({List<Offset> corners, Clip behavior}) shotClipOnScreen(
  List<Offset> outline,
  double devicePixelRatio,
) {
  final square = _squareBounds(outline);
  if (square != null) {
    final whole = rectOutwardOnGrid(
      square,
      devicePixelRatio,
      noise: _onAPixelWithin,
    );
    return (
      corners: [
        whole.topLeft,
        whole.topRight,
        whole.bottomRight,
        whole.bottomLeft,
      ],
      behavior: Clip.hardEdge,
    );
  }
  return (
    corners: convexOutset(outline, math.sqrt2 / devicePixelRatio),
    behavior: Clip.antiAlias,
  );
}

/// Where [size]'s canvas is cut where [view] lays it on a screen of
/// [devicePixelRatio], its picture landed as [landing] says: its outline
/// where the view's painters draw it ([outlineOnScreen]), out to the whole
/// device pixels around it ([shotClipOnScreen]).
///
/// 🚨★★★ONE CUT FOR A CONTE PICTURE'S PRINT AND ITS LIVE ONE
/// (conte-picture-print-and-live-part-at-edges, 유저 11-07 「0 으로
/// 맞춘다」 — F-215 「on하든off하든 바뀌는게 없어야」). ↩️The print cut on
/// the camera's own outline out to whole pixels, the live one on its box's
/// outline anti-aliased, and neither on the snapped outline its picture
/// was drawn on: where the camera saw past the canvas, the edge's pixel
/// came out apart.
({List<Offset> corners, Clip behavior}) canvasCutOnScreen(
  CanvasSize size,
  CanvasViewport view,
  double devicePixelRatio,
  PictureLanding landing,
) => shotClipOnScreen(
  outlineOnScreen(size, view, devicePixelRatio, landing),
  devicePixelRatio,
);

/// [canvas] cut where [cut] says ([shotClipOnScreen]).
void clipToTheCut(
  Canvas canvas,
  ({List<Offset> corners, Clip behavior}) cut,
) {
  canvas.clipPath(
    Path()..addPolygon(cut.corners, true),
    doAntiAlias: cut.behavior == Clip.antiAlias,
  );
}

/// How near a whole device pixel an edge of a shot lies on it
/// ([shotClipOnScreen]) — far past the rounding two ways of reaching it
/// carry, and nothing an eye or a sample could tell from it.
const _onAPixelWithin = 1e-6;

/// [outline]'s bounds when every edge of it runs level or plumb — a rect,
/// for a convex outline — or null.
Rect? _squareBounds(List<Offset> outline) {
  if (outline.length < 3) {
    return null;
  }
  const flat = 1e-6;
  for (var index = 0; index < outline.length; index += 1) {
    final along = outline[(index + 1) % outline.length] - outline[index];
    if (along.dx.abs() > flat && along.dy.abs() > flat) {
      return null;
    }
  }
  var bounds = Rect.fromPoints(outline.first, outline.first);
  for (final corner in outline.skip(1)) {
    bounds = bounds.expandToInclude(Rect.fromPoints(corner, corner));
  }
  return bounds;
}

/// Where a cut's picture is cut on a screen of [devicePixelRatio] — seen
/// through a camera ([shot]), at its canvas's edge where the camera puts it
/// inside the camera's frame: the film shows no pasteboard
/// (「페이스트보드는 포함 안 시킴」). Seen through none, nowhere (null): a cut
/// played whole shows what the canvas shows standing still, past its edge
/// too (conte-playback-hides-the-pasteboard, 유저 10-13 「둘 다 보인다(편집
/// 캔버스처럼)」). ↩️The film cut there at the canvas's edge while a cut's run
/// on the canvas did not — the same question, two answers.
List<Offset>? pictureOutlineOnScreen(
  CanvasViewport view,
  CameraShotAt? shot,
  CanvasSize canvasSize,
  double devicePixelRatio,
) => shot == null
    ? null
    : convexIntersection(
        cameraFrameOnScreen(view, shot.frameSize, devicePixelRatio),
        outlineOnScreen(
          canvasSize,
          shot.frameView,
          devicePixelRatio,
          shot.landing,
        ),
      );

/// The camera's frame where the panel's [view] lays it on a screen of
/// [devicePixelRatio] — what a run seen through the camera shows, its
/// picture and everything over the picture alike. Fitted, as the panel's
/// view is: the frame stands still on the panel while the camera moves.
List<Offset> cameraFrameOnScreen(
  CanvasViewport view,
  CanvasSize frameSize,
  double devicePixelRatio,
) => outlineOnScreen(frameSize, view, devicePixelRatio, PictureLanding.fitted);

/// [size]'s canvas where [view] paints it ([outlineThrough]) — through the
/// view a picture landed as [landing] is drawn through ([landedViewport]),
/// so an outline cut by these lands on the edge the painter drew.
List<Offset> outlineOnScreen(
  CanvasSize size,
  CanvasViewport view,
  double devicePixelRatio,
  PictureLanding landing,
) => outlineThrough(
  size,
  viewportTransformMatrix(landedViewport(view, devicePixelRatio, landing)),
);

/// The corners of [size]'s canvas through [toScreen] — on whole canvas
/// pixels, where a picture of it ends. ⛔ONE spelling of them: a conte
/// picture's canvas on its paper and in its box are the same corners
/// through its own map.
///
/// ↩️A rect, out to the grid of the level the display drew at first
/// (`wholeLevelPixelsOutward`), where a picture reduced to that level
/// ended — a run cut on the rect itself thinned what the canvas standing
/// still showed of it (playback-picture-is-not-the-canvas-picture), and so
/// did a film — until every picture was drawn at canvas resolution
/// (one-picture-per-frame ②-5b-3). At canvas resolution that grid is the
/// canvas's own, and what is cut here is a canvas or a camera's frame.
List<Offset> outlineThrough(CanvasSize size, Matrix4 toScreen) =>
    _cornersThrough(size.canvasRect, toScreen);

/// [region] of the canvas where [view] paints it — a place on the canvas
/// that is not the canvas's own rect: the pasteboard's — as
/// [outlineOnScreen] is the canvas's, through the view a picture landed as
/// [landing] is drawn through.
List<Offset> regionOnScreen(
  Rect region,
  CanvasViewport view,
  double devicePixelRatio,
  PictureLanding landing,
) => _cornersThrough(
  region,
  viewportTransformMatrix(landedViewport(view, devicePixelRatio, landing)),
);

List<Offset> _cornersThrough(Rect rect, Matrix4 toScreen) => [
  for (final corner in [
    rect.topLeft,
    rect.topRight,
    rect.bottomRight,
    rect.bottomLeft,
  ])
    MatrixUtils.transformPoint(toScreen, corner),
];
