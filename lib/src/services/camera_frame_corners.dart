import 'dart:ui' show Offset, Rect;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../core/display_filter.dart' show PictureLanding;
import '../core/point_bounds.dart';
import '../models/camera_pose.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/cut.dart';
import '../models/transform_track.dart' show pathKeySpace;
import 'camera_pose_resolver.dart';
import 'camera_projection_matrix.dart';

/// The camera frame's corners in canvas coordinates:
/// top-left, top-right, bottom-right, bottom-left.
///
/// The output frame's four corners pulled BACK through the one camera
/// projection ([cameraProjectionMatrix] inverted — the way a point comes
/// back through a row's placement, `canvasToArtwork`), so the overlay's
/// frame is exactly the region the export renderer and the playback
/// painter show.
List<Offset> cameraFrameCornersInCanvas({
  required CameraPose pose,
  required CanvasSize cameraFrameSize,
}) {
  final inverse = cameraProjectionMatrix(pose, cameraFrameSize)..invert();
  final width = cameraFrameSize.width.toDouble();
  final height = cameraFrameSize.height.toDouble();
  Offset corner(double x, double y) {
    final mapped = inverse.transform3(Vector3(x, y, 0));
    return Offset(mapped.x, mapped.y);
  }

  return [
    corner(0, 0),
    corner(width, 0),
    corner(width, height),
    corner(0, height),
  ];
}

/// [cut]'s camera frame at [frameIndex] as playback shows it
/// ([resolveCameraPoseAt]) — its four corners on the canvas.
List<Offset> cameraFrameShownAt(
  Cut cut,
  CanvasSize cameraFrameSize,
  int frameIndex,
) => cameraFrameShownAtTime(cut, cameraFrameSize, frameIndex.toDouble());

/// [cameraFrameShownAt] at a [time] between frames as well — where the
/// camera's path is drawn between them (I-89 ④).
List<Offset> cameraFrameShownAtTime(
  Cut cut,
  CanvasSize cameraFrameSize,
  double time,
) => cameraFrameCornersInCanvas(
  pose: resolveCameraPoseAtTime(
    camera: cut.camera,
    canvasSize: cut.canvasSize,
    time: time,
  ),
  cameraFrameSize: cameraFrameSize,
);

/// [cut]'s camera frame from frame [first] to frame [last] as playback
/// shows it ([cameraFrameShownAt]): at [first], at each key after it, and
/// at [last] — in frame order. What a stretch of the camera's path is drawn
/// from (유저 2026-10-01, H54: 「카메라 움직임을 키 기준으로 생각하는게
/// 아니라, 제대로 보여지는 카메라대로 … 그 블록 안에서 일어나는 카메라를
/// 기록」). ↩️It was the keys inside the stretch alone, so a stretch a move
/// ran through with no key in it showed no move at all.
///
/// An end the camera stands at a key for — a key on it, or the pose a key
/// left the camera in, held — IS that key's frame, never a second frame
/// over it (유저 확인 10-01).
///
/// The keys are read as playback shows them too. ↩️Their frames came off
/// the track's pose FACADE ([CutCamera.keyframes]), which fills whatever a
/// key does not say with a placeholder of its own — a centre at the canvas
/// ORIGIN — where the camera's default is the canvas's centre. A camera
/// keyed on its opacity alone, which moves nothing, was drawn travelling to
/// the corner of the canvas and back (F-310, 유저 2026-10-06: 「카메라가
/// 움직이지 않는데 콘티용지에 IN OUT이 찍혀있고, 사각실루엣이 카메라밖만큼
/// 커져있음」).
///
/// A key whose time roves (I-89 ④) is framed where the camera passes it —
/// its value, on the path — not on the frame it stands on, which only
/// says the cell nearest that time: the frame it stands on would put its
/// cross off the knobs drawn at its value.
List<({int frameIndex, List<Offset> corners})> cameraFramesShown(
  Cut cut,
  CanvasSize cameraFrameSize, {
  required int first,
  required int last,
}) {
  final passed = cut.camera.track.position.rovingTimes(pathKeySpace);
  ({int frameIndex, List<Offset> corners}) shownAt(int frameIndex) => (
    frameIndex: frameIndex,
    corners: cameraFrameShownAtTime(
      cut,
      cameraFrameSize,
      passed[frameIndex] ?? frameIndex.toDouble(),
    ),
  );
  final keys = [
    for (final frame in cut.camera.track.keyedFrames)
      if (frame >= first && frame <= last) shownAt(frame),
  ];
  final opening = shownAt(first);
  final closing = shownAt(last);
  return [
    if (keys.isEmpty || !listEquals(keys.first.corners, opening.corners))
      opening,
    ...keys,
    if (keys.isEmpty || !listEquals(keys.last.corners, closing.corners))
      closing,
  ];
}

/// The canvas region [frames] cover together — the bounds of every corner
/// of every one ([pointsBounds]).
Rect cameraFramesBounds(Iterable<List<Offset>> frames) =>
    pointsBounds([for (final frame in frames) ...frame]);

/// What a render looks through: a camera [pose] over a frame of
/// [frameSize] canvas pixels at scale 1 — the camera's own, or one standing
/// over a region of the canvas ([cameraViewOver]) — and how what it shoots
/// lands on the pixels it is shot onto ([PictureLanding]): the camera's
/// look where it is the camera's own (`Camera.shotLanding`, F-652-Q1).
typedef CameraView = ({
  CameraPose pose,
  CanvasSize frameSize,
  PictureLanding landing,
});

/// A camera that shows exactly [region] of the canvas: square to it over
/// its centre, its frame the region's size. [region] is in whole canvas
/// pixels — a render has no half pixels to give.
///
/// Landed [PictureLanding.fitted]: it is no camera of the film's but the
/// canvas itself, and lands as the canvas does (F-652-Q1 — 「카메라를 탄
/// 그림만」).
CameraView cameraViewOver(Rect region) => (
  pose: CameraPose(
    center: CanvasPoint(x: region.center.dx, y: region.center.dy),
  ),
  frameSize: CanvasSize(
    width: region.width.round(),
    height: region.height.round(),
  ),
  landing: PictureLanding.fitted,
);

/// What a panel's picture shows: the canvas [region] its cell's moving
/// camera sweeps, square to it ([cameraViewOver]) — else [camera], the
/// camera at the picture's frame. The picture is rendered through it and
/// the pen draws through it, so the two cannot see different canvases.
CameraView pictureView(CameraView camera, Rect? region) =>
    region == null ? camera : cameraViewOver(region);
