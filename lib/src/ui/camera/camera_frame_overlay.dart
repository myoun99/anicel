import 'package:flutter/material.dart';

import '../../core/display_filter.dart' show PictureLanding;
import '../../core/point_bounds.dart';
import '../theme/app_theme.dart' show AppColors;
import '../../models/camera_pose.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/transform_track.dart' show TransformPose;
import '../../services/camera_frame_corners.dart'
    show cameraFrameCornersInCanvas;
import '../repaint_props.dart';
import '../canvas/canvas_viewport_offset.dart';
import '../canvas/canvas_layer_stack_view.dart'
    show ScreenStackPart, StackedAllBut;
import '../canvas/row_transform_box.dart';

/// The camera pose's center in viewport (screen) coordinates.
Offset cameraCenterInViewport({
  required CameraPose pose,
  required CanvasViewport viewport,
}) {
  return viewport.canvasToViewportOffset(pose.center);
}

/// The axis-aligned canvas-space bounds of the (possibly rotated) camera
/// frame — what the Fit button frames while the camera layer is active.
Rect cameraFrameBoundsInCanvas({
  required CameraPose pose,
  required CanvasSize cameraFrameSize,
}) {
  return pointsBounds(
    cameraFrameCornersInCanvas(pose: pose, cameraFrameSize: cameraFrameSize),
  );
}

/// The camera frame's corners in viewport (screen) coordinates:
/// top-left, top-right, bottom-right, bottom-left.
List<Offset> cameraFrameCornersInViewport({
  required CameraPose pose,
  required CanvasSize cameraFrameSize,
  required CanvasViewport viewport,
}) {
  Offset toViewport(Offset corner) => viewport.canvasToViewportOffset(
    CanvasPoint(x: corner.dx, y: corner.dy),
  );

  return [
    for (final corner in cameraFrameCornersInCanvas(
      pose: pose,
      cameraFrameSize: cameraFrameSize,
    ))
      toViewport(corner),
  ];
}

/// The TVPaint-style camera view drawn over the canvas: everything outside
/// the camera frame is dimmed and the frame silhouette gets an outline.
///
/// It only DRAWS. On the camera row the frame is grabbed through the box
/// every row's transform wears (F-222 ③, `RowTransformBox`): the inside
/// moves the camera, a corner scales it and outside on stage turns it, each
/// about its centre. ↩️The frame used to take the hand itself — a corner
/// for the scale, a lever knob above the top edge for the turn, anywhere
/// else for the move — and the lever went with the transform tool's (유저
/// 2026-09-22 「회전 꼭짓점은 잔재 싹 삭제」), when every box became one law.
///
/// 🚨F-195: the frame does NOT draw a drag of its own. The host shows the
/// dragged pose as the camera track the display reads, and hands it back
/// as [pose].
class CameraFrameOverlay extends StatelessWidget {
  const CameraFrameOverlay({
    super.key,
    required this.pose,
    required this.cameraFrameSize,
    required this.viewport,
    required this.dimOpacity,
  });

  /// The app's accent, like every other thing on screen that says "this is
  /// the one you are working on" (user, 2026-08-08). It was a hardcoded
  /// cyan — the one piece of chrome with a colour of its own, and it went
  /// on being cyan when the user changed the accent.
  ///
  /// LIVE, not const: the accent is a setting ([AppColors.accent]).
  static Color get outlineColor => AppColors.accent;

  /// The frame's stroke. A HAIRLINE: this outline sits over artwork all day
  /// and its job is to say where the frame is, not to be seen (user:
  /// '더 얇고 세련되게, 최대한 심플하게').
  static const double outlineWidth = 1;

  /// Half the centre cross's arm. Small enough to read as a pivot mark
  /// rather than as a second piece of geometry.
  static const double centerCrossArm = 4;

  /// The largest a hand's corner makes the frame.
  static const double mostScale = 100;

  final CameraPose pose;

  /// The camera's output picture size; the view rect on canvas is this
  /// times the pose's scale.
  final CanvasSize cameraFrameSize;

  final CanvasViewport viewport;

  /// 0 = no dim, 1 = fully black outside the camera frame.
  final double dimOpacity;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      key: const ValueKey<String>('camera-frame-overlay'),
      painter: CameraFramePainter(
        pose: pose,
        cameraFrameSize: cameraFrameSize,
        viewport: viewport,
        dimOpacity: dimOpacity,
        outlineColor: CameraFrameOverlay.outlineColor,
      ),
      // A bare CustomPaint sizes to zero under loose constraints; the frame
      // must always cover the whole viewport.
      child: const SizedBox.expand(),
    ),
  );
}

/// The camera row's box (F-222 ③): the frame IS the box — the inside moves
/// the camera, a corner scales it, outside on stage turns it, each about its
/// centre ([RowTransformBox]). No cross: the camera turns and scales about
/// its own centre, which nothing places (유저 2026-10-01: 「카메라도 그래서
/// 십자가 못움직이고 중심기준 회전이 맞을거같으니 십자가 필요없으니」).
///
/// [scale] lands the CAMERA's scale, which is the box's own — the corner
/// dragged outward makes it larger. ONE scale ([RowBoxOneScale]): the frame
/// wears its corners alone. Where the camera's path is drawn, a curved
/// position key's tangent bends it ([tangents], I-89 ④).
class CameraFrameBox extends StatelessWidget {
  const CameraFrameBox({
    super.key,
    required this.pose,
    required this.cameraFrameSize,
    required this.pasteboard,
    required this.viewport,
    required this.onCancelled,
    this.presses = RowBoxPresses.viewport,
    this.move,
    this.scale,
    this.turn,
    this.tangents = const [],
  });

  final CameraPose pose;
  final CanvasSize cameraFrameSize;

  /// The wall of the cut's canvas — the stage the turn keeps to.
  final PasteboardWall pasteboard;
  final CanvasViewport viewport;
  final RowBoxPresses presses;
  final VoidCallback onCancelled;
  final RowBoxLanding<CanvasPoint>? move;
  final RowBoxLanding<double>? scale;
  final RowBoxLanding<double>? turn;

  /// The handles of the camera's curved position keys, where its path is
  /// drawn (I-89 ④).
  final List<RowBoxTangent> tangents;

  static double _withinReach(double scale) =>
      scale.clamp(CameraPose.leastScale, CameraFrameOverlay.mostScale);

  @override
  Widget build(BuildContext context) {
    final scale = this.scale;
    return RowTransformBox(
      corners: [
        for (final corner in cameraFrameCornersInCanvas(
          pose: pose,
          cameraFrameSize: cameraFrameSize,
        ))
          CanvasPoint(x: corner.dx, y: corner.dy),
      ],
      pose: TransformPose.uniform(
        center: pose.center,
        zoom: pose.scale,
        rotationDegrees: pose.rotationDegrees,
      ),
      pasteboard: pasteboard,
      viewport: viewport,
      presses: presses,
      // The frame's own hairline is the outline ([CameraFrameOverlay]).
      outlined: false,
      onCancelled: onCancelled,
      move: move,
      scale: scale == null
          ? null
          : RowBoxOneScale((
              changed: (to) => scale.changed(_withinReach(to)),
              committed: (to) => scale.committed(_withinReach(to)),
            )),
      turn: turn,
      tangents: tangents,
    );
  }
}

/// The camera's frame the camera view's dim lies round, and how dark it is.
typedef CameraDimAt = ({CameraPose pose, CanvasSize size, double opacity});

/// The camera view's dim on the canvas's own screen, the last of what lies
/// over its picture: black over all of it but the camera's frame, as [at]
/// says.
///
/// 🚨IN THE PICTURE WHERE THAT IS SEEN BENEATH THE WINDOW, and there alone
/// (card the-tablets-have-a-screen-beneath-too, 2026-12-30): the app's cursor
/// is over that picture and under what Flutter lays there — 🔬past the
/// camera's frame it stood at half its light (검증/맥, iPad and Mac). Over any
/// other picture of the canvas's Flutter lays the dim ([paintCameraDim]) with
/// the frame it lies round (`FramePictureView.overBeneath`).
List<ScreenStackPart> cameraDim(
  CameraDimAt at, {
  required CanvasViewport viewport,
}) {
  final (:pose, :size, :opacity) = at;
  final [topLeft, topRight, bottomRight, bottomLeft] =
      cameraFrameCornersInCanvas(pose: pose, cameraFrameSize: size);
  return [
    StackedAllBut(
      (topLeft, topRight, bottomRight, bottomLeft),
      Colors.black.withValues(alpha: opacity).toARGB32(),
      viewport: viewport,
      landing: PictureLanding.fitted,
    ),
  ];
}

/// The camera view's dim: all of [size] outside [framePath], black at
/// [dimOpacity], and nothing past [size].
///
/// 🚨THE FRAME TAKEN OUT OF [size], not the two laid even-odd: where the
/// camera sees past the canvas, even-odd paints that too. The canvas cuts
/// what it paints at its view, so only a file showed it — black over all a
/// camera wider than the paper saw round it (card
/// a-saved-picture-is-greyed-where-the-camera-sees-past-the-canvas,
/// 검증/서피스 2026-12-26).
void paintCameraDim(
  Canvas canvas,
  Size size,
  Path framePath,
  double dimOpacity,
) {
  final dimPath = Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    framePath,
  );
  canvas.drawPath(
    dimPath,
    Paint()..color = Colors.black.withValues(alpha: dimOpacity),
  );
}

class CameraFramePainter extends CustomPainter with RepaintOnProps {
  const CameraFramePainter({
    required this.pose,
    required this.cameraFrameSize,
    required this.viewport,
    required this.dimOpacity,
    required this.outlineColor,
  });

  final CameraPose pose;
  final CanvasSize cameraFrameSize;
  final CanvasViewport viewport;
  final double dimOpacity;
  final Color outlineColor;

  /// The camera frame's corners in viewport (screen) coordinates:
  /// top-left, top-right, bottom-right, bottom-left.
  List<Offset> frameCornersInViewport() => cameraFrameCornersInViewport(
    pose: pose,
    cameraFrameSize: cameraFrameSize,
    viewport: viewport,
  );

  @override
  void paint(Canvas canvas, Size size) {
    // CustomPaint does not clip: the frame silhouette must never escape the
    // canvas viewport into neighboring panels.
    canvas.clipRect(Offset.zero & size);
    final corners = frameCornersInViewport();
    final framePath = Path()..addPolygon(corners, true);

    if (dimOpacity > 0) {
      paintCameraDim(canvas, size, framePath, dimOpacity);
    }

    // ONE hairline, and that is the whole silhouette (user, 2026-08-08).
    // It used to be a 2px cyan box — heavy over artwork, and the only
    // chrome in the app wearing a colour of its own.
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = CameraFrameOverlay.outlineWidth
      ..color = outlineColor;
    canvas.drawPath(framePath, line);

    // A small cross on the pivot — the second and last mark.
    const arm = CameraFrameOverlay.centerCrossArm;
    final center = cameraCenterInViewport(pose: pose, viewport: viewport);
    canvas.drawLine(
      center - const Offset(arm, 0),
      center + const Offset(arm, 0),
      line,
    );
    canvas.drawLine(
      center - const Offset(0, arm),
      center + const Offset(0, arm),
      line,
    );
  }

  @override
  Object get props =>
      (pose, cameraFrameSize, viewport, dimOpacity, outlineColor);
}
