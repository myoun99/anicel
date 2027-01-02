import '../models/camera_pose.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/cut.dart';
import '../models/cut_camera.dart';
import '../models/layer.dart';
import '../models/transform_pose.dart';

/// Resolves the camera pose at [frameIndex].
///
/// Resolution mechanics (exact keyframe, hold before-first/after-last,
/// linear lerp between) live on the shared TransformTrack; this adds only
/// the camera's empty-track default, [defaultCameraPoseFor].
CameraPose resolveCameraPoseAt({
  required CutCamera camera,
  required CanvasSize canvasSize,
  required int frameIndex,
}) => resolveCameraPoseAtTime(
  camera: camera,
  canvasSize: canvasSize,
  time: frameIndex.toDouble(),
);

/// The pose [cut]'s frame [frameIndex] is seen through: its camera's there,
/// or the canvas centred while the camera ROW's fx switch bypasses the work
/// ([cameraWorkBypassed]) — on every render route (playback, export, the
/// storyboard's pictures); the authoring overlays keep reading the real pose.
CameraPose cameraPoseSeenThrough(Cut cut, int frameIndex) =>
    cut.layers.cameraWorkBypassed
    ? CameraPose(
        center: CanvasPoint(
          x: cut.canvasSize.width / 2,
          y: cut.canvasSize.height / 2,
        ),
      )
    : resolveCameraPoseAt(
        camera: cut.camera,
        canvasSize: cut.canvasSize,
        frameIndex: frameIndex,
      );

/// [resolveCameraPoseAt] at a [time] between frames as well — the camera
/// row's header graph (I-89 ③).
CameraPose resolveCameraPoseAtTime({
  required CutCamera camera,
  required CanvasSize canvasSize,
  required double time,
}) {
  return camera.track
      .resolveAtTime(
        time: time,
        orElse: () => TransformPose.ofCamera(defaultCameraPoseFor(canvasSize)),
      )
      .toCameraPose();
}
