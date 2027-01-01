import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/convex_clip.dart' show convexIntersection, convexOutset;
import '../../core/display_filter.dart' show PictureLanding;
import '../../models/camera_pose.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardBounds;
import '../../services/camera_frame_corners.dart'
    show cameraFrameCornersInCanvas;
import '../canvas/canvas_layer_stack_view.dart'
    show
        ScreenStackPart,
        StackedGroup,
        StackedOutline,
        StackedScreen,
        stackCornersOf;
import '../canvas/display_resample.dart'
    show
        displayEdgeAntiAliased,
        rectInwardOnGrid,
        rectOnGridByCentres,
        rectOutwardOnGrid;
import '../canvas/outline_clipper.dart';
import '../canvas/viewport_canvas_transform.dart';
import '../effective_device_pixel_ratio.dart';
import '../canvas/stage_planes_painter.dart'
    show StageFloorPainter, StagePlane;

/// The camera a run is seen through on the canvas, at the frame it shows:
/// its pose, the frame it projects into, the view the canvas is seen
/// through — the panel's with that projection under it
/// ([CanvasLook.frameViewThrough]) — and how the picture it shoots lands
/// on the screen (`Camera.shotLanding`, F-652-Q1): the picture and every
/// cut at its edge alike ([shotOutlines]).
typedef CameraShotAt = ({
  CameraPose pose,
  CanvasSize frameSize,
  CanvasViewport frameView,
  PictureLanding landing,
});

/// A run seen through the camera on the canvas
/// (playback-plays-the-screen-material): what [builder] builds — the canvas
/// drawn through the camera — in the camera's frame where the panel's
/// [view] shows it, on the stage's floor there, with everything past the
/// frame letterboxed. The picture is cut where the camera cuts it
/// ([shotOutlines]), handed to what [builder] builds to cut on its own
/// screen: nothing of the canvas past its own edge (the film shows no
/// pasteboard: 「페이스트보드는 포함 안 시킴」), and nothing laid over the
/// picture on that screen cut with it — an O.L's partner, the fade's wash.
///
/// The floor seen through the camera — the letterbox past its frame, the
/// [backdrop] in it — is the one the film lays under its tracks
/// ([StageFloorPainter]); the apron and an absent paper's checkerboard are
/// laid on the picture's screen with it (`stagePlaneParts`), as the film's
/// are. ↩️A run seen through the camera played on a composite view, from a
/// composite made for every frame — a second picture of what the canvas
/// holds; then the frame, the letterbox and the apron were painted by
/// Flutter here (`PlaybackFramePainter`), the letterbox over the frame
/// too: where the camera saw past the pasteboard's wall, a cut's run on
/// the canvas showed the letterbox and the film the backdrop.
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
    required this.backdrop,
    required this.builder,
  });

  /// The panel's view — the camera's frame is laid in it.
  final CanvasViewport view;

  /// The camera [child] is seen through — null for a canvas seen through
  /// none.
  final CameraShotAt? shot;

  final CanvasSize canvasSize;

  /// The stage's floor as the screen shows it (`backdropOnScreen`): what
  /// the camera sees where no plane of the cut lies.
  final StagePlane backdrop;

  /// The canvas drawn through the camera, its picture cut to the outlines
  /// it is handed — none without a [shot].
  final Widget Function(List<StackedOutline> cutTo) builder;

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
              : StageFloorPainter(
                  backdrop: backdrop,
                  camera: (frameSize: shot.frameSize, viewport: view),
                  devicePixelRatio: ratio,
                ),
        ),
        builder(shotOutlines(view, shot, canvasSize)),
      ],
    );
  }
}

/// Where a cut's picture seen through [shot] in the panel's [view] is cut,
/// as a screen shown as a stack cuts what it lays ([StackedOutline]) and
/// as [ShotClip] cuts it: the camera's frame and the canvas inside it, each
/// out to the whole device pixels around it by its own edges
/// ([shotClipOnScreen]) — an outline of four corners each, where their
/// meeting may have eight. The film shows no pasteboard (「페이스트보드는
/// 포함 안 시킴」). Nowhere without a shot: a cut played whole shows what
/// the canvas shows standing still, past its edge too
/// (conte-playback-hides-the-pasteboard, 유저 10-13 「둘 다 보인다(편집
/// 캔버스처럼)」). ↩️The film cut there at the canvas's edge while a cut's
/// run on the canvas did not — the same question, two answers.
///
/// ↩️The track stack's unit met the frame and the canvas first and cut
/// their meeting (`pictureOutlineOnScreen`, till 2026-12-08): turned, the
/// meeting went out a pixel's diagonal on the frame's edges too, and its
/// picture lay past the camera's frame on the letterbox — 🔬80 pixels of a
/// 12° camera, which the O.L's other cut laid on the live cut's screen
/// does not (an_ols_other_cut_on_the_live_screen_is_the_track_stacks_unit).
///
/// The canvas lands as the shot's picture does ([CameraShotAt.landing]),
/// the frame as the panel's view does ([cameraFrameOutline]).
List<StackedOutline> shotOutlines(
  CanvasViewport view,
  CameraShotAt? shot,
  CanvasSize canvasSize,
) => [
  if (shot != null) ...[
    cameraFrameOutline(view, shot, canvasSize),
    canvasOutline(canvasSize, shot.frameView, shot.landing),
  ],
];

/// Where a screen cuts what it shows of [canvasSize]'s canvas through
/// [view], landed as [landing] says, at that canvas: as its print and its
/// film are cut ([canvasCutOnScreen]).
StackedOutline canvasOutline(
  CanvasSize canvasSize,
  CanvasViewport view,
  PictureLanding landing,
) => StackedOutline(
  stackCornersOf(canvasSize.canvasRect),
  viewport: view,
  landing: landing,
  cut: (outline, devicePixelRatio) => shotClipOnScreen(
    outline,
    devicePixelRatio,
    edgeBlended: displayEdgeAntiAliased(view, devicePixelRatio),
  ).corners,
);

/// A picture laid cut to [cutTo] on its screen (`FramePictureView.around`)
/// — laid alone where it is cut nowhere.
List<ScreenStackPart> Function(StackedScreen picture)? laidCutTo(
  List<StackedOutline> cutTo,
) => cutTo.isEmpty
    ? null
    : (picture) => [StackedGroup([picture], within: cutTo)];

/// The camera's frame of [shot] where the panel's [view] lays it, cut as a
/// shot is — what a run seen through the camera shows, its picture, the
/// stage's planes under it (`stagePlaneParts`) and everything over the
/// picture alike. Fitted, as the panel's view is: the
/// frame stands still on the panel while the camera moves. Cut in to whole
/// device pixels on each side that lies inside [canvasSize]'s canvas
/// ([frameClipOnScreen]).
StackedOutline cameraFrameOutline(
  CanvasViewport view,
  CameraShotAt shot,
  CanvasSize canvasSize,
) => StackedOutline(
  stackCornersOf(shot.frameSize.canvasRect),
  viewport: view,
  landing: PictureLanding.fitted,
  cut: (outline, devicePixelRatio) => frameClipOnScreen(
    outline,
    devicePixelRatio,
    inside: _sidesInside(shot, canvasSize, devicePixelRatio),
    edgeBlended: displayEdgeAntiAliased(shot.frameView, devicePixelRatio),
  ),
);

/// Which sides of [shot]'s frame — from each corner to the next, as
/// [cameraFrameOutline] lays them — have [canvasSize]'s canvas past them
/// by more than a device pixel of a screen of [devicePixelRatio]: a
/// window's sides on the canvas. Nearer, a side shares the canvas's edge
/// pixel, which is the picture's (10-13 「끝에 흰 선」).
/// ↩️A side was inside where both its corners were (12-12, the lane's own
/// pin): a frame inside the canvas across but as tall as it ends its sides
/// on the canvas's top and foot, and its sides across showed the canvas.
List<bool> _sidesInside(
  CameraShotAt shot,
  CanvasSize canvasSize,
  double devicePixelRatio,
) {
  final corners = cameraFrameCornersInCanvas(
    pose: shot.pose,
    cameraFrameSize: shot.frameSize,
  );
  final pixel = 1 / (shot.frameView.zoom.abs() * devicePixelRatio);
  final (a, b, c, d) = stackCornersOf(canvasSize.canvasRect);
  // Whether a corner of the canvas lies more than a pixel past the side
  // from [from] to [to], away from the frame: its corners go clockwise on
  // the canvas, a camera turning but never flipping ([CameraPose]).
  bool past(Offset from, Offset to) {
    final along = to - from;
    final away = Offset(along.dy, -along.dx) / along.distance;
    return [a, b, c, d].any((corner) {
      final off = corner - from;
      return off.dx * away.dx + off.dy * away.dy > pixel;
    });
  }

  return [
    for (var side = 0; side < corners.length; side += 1)
      past(corners[side], corners[(side + 1) % corners.length]),
  ];
}

/// Where a run is cut to the camera's frame at [outline] on a screen of
/// [devicePixelRatio]: out to the whole device pixels around it as a shot
/// is ([shotClipOnScreen]), but IN to those within it on each side
/// [inside] names — one for each side, from a corner to the next.
///
/// 🗣️F-695 (유저 2026-12-12 「앱에서 재생중 프레임 외곽쪽이 흔들리는것임
/// 내보낸 영상은 문제없음」): where it lies inside the canvas the frame is a
/// window, and what lies past it is none of the shot's. Cut out to whole
/// pixels there, the frame's edge column showed the canvas past it — a
/// column that changed at every frame of a pan, where a film's frame,
/// which is the shot, shows nothing past it (🔬stripes just past the frame
/// came through at 97–185/255, at every zoom that puts the edge between
/// device pixels). A side on the canvas's edge, or past it, is the edge
/// the canvas draws its own of, and stays cut out
/// (playback-picture-is-not-the-canvas-picture).
List<Offset> frameClipOnScreen(
  List<Offset> outline,
  double devicePixelRatio, {
  required List<bool> inside,
  required bool edgeBlended,
}) {
  final square = _squareBounds(outline);
  final out = shotClipOnScreen(
    outline,
    devicePixelRatio,
    edgeBlended: edgeBlended,
  ).corners;
  if (square == null || !inside.contains(true)) {
    return out;
  }
  final within = rectInwardOnGrid(
    square,
    devicePixelRatio,
    noise: _onAPixelWithin,
  );
  var (left, top) = (out.first.dx, out.first.dy);
  var (right, bottom) = (out[2].dx, out[2].dy);
  for (var side = 0; side < outline.length; side += 1) {
    if (!inside[side]) {
      continue;
    }
    switch (_sideOf(square, outline[side], outline[(side + 1) % 4])) {
      case _Side.left:
        left = within.left;
      case _Side.top:
        top = within.top;
      case _Side.right:
        right = within.right;
      case _Side.bottom:
        bottom = within.bottom;
      case null:
        break;
    }
  }
  if (left >= right || top >= bottom) {
    return out;
  }
  return [
    Offset(left, top),
    Offset(right, top),
    Offset(right, bottom),
    Offset(left, bottom),
  ];
}

/// A side of a level outline on the screen.
enum _Side { left, top, right, bottom }

/// Which side of [square] the edge from [from] to [to] runs along.
_Side? _sideOf(Rect square, Offset from, Offset to) {
  bool at(double a, double b, double line) =>
      (a - line).abs() <= _flat && (b - line).abs() <= _flat;
  return at(from.dx, to.dx, square.left)
      ? _Side.left
      : at(from.dx, to.dx, square.right)
      ? _Side.right
      : at(from.dy, to.dy, square.top)
      ? _Side.top
      : at(from.dy, to.dy, square.bottom)
      ? _Side.bottom
      : null;
}

/// [child] cut to every outline of [cutTo] as a screen shown as a stack
/// cuts what it lays ([cutToOnScreen]) — and cut nowhere without one: a
/// cut seen through no camera shows what its canvas shows, past its edge
/// too.
///
/// ⛔THERE EITHER WAY, for [CameraShot]'s reason: a clip that came and went
/// with the camera would mount [child] again.
class ShotClip extends StatelessWidget {
  const ShotClip({super.key, required this.cutTo, required this.child});

  /// Where [child] is cut ([shotOutlines]) — nowhere where none.
  final List<StackedOutline> cutTo;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cut = cutToOnScreen(cutTo, EffectiveDevicePixelRatio.of(context));
    return ClipPath(
      clipBehavior: cut?.behavior ?? Clip.none,
      clipper: cut == null ? null : OutlineClipper(cut.corners),
      child: child,
    );
  }
}

/// Where [cutTo] cuts on a screen of [devicePixelRatio] — null where it
/// names no outline: each outline where its view lays it, landed as it
/// says ([landedViewport]), cut as it names ([StackedOutline.cut]), and
/// the outlines met. Hard-edged where their meeting runs level and plumb
/// on whole device pixels, as [shotClipOnScreen] lays a square one;
/// anti-aliased where it does not.
({List<Offset> corners, Clip behavior})? cutToOnScreen(
  List<StackedOutline> cutTo,
  double devicePixelRatio,
) {
  List<Offset>? met;
  for (final outline in cutTo) {
    final (a, b, c, d) = outline.corners;
    final toScreen = viewportTransformMatrix(
      landedViewport(outline.viewport, devicePixelRatio, outline.landing),
    );
    final onScreen = [
      for (final corner in [a, b, c, d])
        MatrixUtils.transformPoint(toScreen, corner),
    ];
    final cut = outline.cut?.call(onScreen, devicePixelRatio) ?? onScreen;
    met = met == null ? cut : convexIntersection(met, cut);
  }
  if (met == null) {
    return null;
  }
  final square = _squareBounds(met);
  final onTheGrid =
      square != null &&
      rectOutwardOnGrid(square, devicePixelRatio, noise: _onAPixelWithin) ==
          square;
  return (
    corners: met,
    behavior: onTheGrid ? Clip.hardEdge : Clip.antiAlias,
  );
}

/// How a run on a screen of [devicePixelRatio] is cut to [outline]
/// ([shotOutlines] — and [cameraFrameOutline] but on the sides that lie
/// inside the canvas, [frameClipOnScreen]): on the pixel the picture's own
/// edge ends on, by the law the canvas draws its edge by
/// ([displayEdgeAntiAliased]) — [edgeBlended], out to the whole device
/// pixels around it, so the cut falls on no pixel the picture covers in
/// part; not blended, where the pixel centres say ([rectOnGridByCentres]),
/// as the picture's last texel does.
///
/// 🔬NOT BLENDED, THE PICTURE COVERS NO PIXEL IN PART (1110's CI, PR 1515's
/// Linux suite, 관제 2026-12-14): magnified, a fitted picture is moved by
/// the snap's phase ([renderSnappedViewport]) — an eighth of a pixel at
/// 125% — and its edge drawn where the centres say. Out to whole pixels,
/// the cut of a camera at rest took a column past the picture's last: the
/// canvas's 300 at 375.125 cut at 376, where the picture ended at 375.
/// Inside the cut and past the picture, the pasteboard laid in the
/// camera's frame came through at a fiftieth over the letterbox (🔬23 over
/// 21 under a pasteboard of 128), a level apart on one runner and not
/// another where the two are one colour; the canvas standing still shows
/// its pasteboard there.
/// ↩️Out on every side, blended or not, till then.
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
  double devicePixelRatio, {
  required bool edgeBlended,
}) {
  final square = _squareBounds(outline);
  if (square != null) {
    final whole = edgeBlended
        ? rectOutwardOnGrid(square, devicePixelRatio, noise: _onAPixelWithin)
        : rectOnGridByCentres(square, devicePixelRatio);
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
/// device pixels around it where its edge is blended, else where the
/// pixel centres say ([shotClipOnScreen]).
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
  edgeBlended: displayEdgeAntiAliased(view, devicePixelRatio),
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

/// How far an edge may lean and still run level or plumb ([_squareBounds],
/// [_sideOf]).
const _flat = 1e-6;

/// [outline]'s bounds when every edge of it runs level or plumb — a rect,
/// for a convex outline — or null.
Rect? _squareBounds(List<Offset> outline) {
  if (outline.length < 3) {
    return null;
  }
  for (var index = 0; index < outline.length; index += 1) {
    final along = outline[(index + 1) % outline.length] - outline[index];
    if (along.dx.abs() > _flat && along.dy.abs() > _flat) {
      return null;
    }
  }
  var bounds = Rect.fromPoints(outline.first, outline.first);
  for (final corner in outline.skip(1)) {
    bounds = bounds.expandToInclude(Rect.fromPoints(corner, corner));
  }
  return bounds;
}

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

List<Offset> _cornersThrough(Rect rect, Matrix4 toScreen) => [
  for (final corner in [
    rect.topLeft,
    rect.topRight,
    rect.bottomRight,
    rect.bottomLeft,
  ])
    MatrixUtils.transformPoint(toScreen, corner),
];
