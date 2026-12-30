import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ColorFilterLayer, RenderProxyBox;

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
    show ScreenStackPart, StackedAllBut, StackedFloor;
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

/// The camera's frame drawn over the canvas: its silhouette's outline and the
/// cross in its middle. The dim outside it is the canvas's own picture's
/// ([cameraDim]).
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

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      key: const ValueKey<String>('camera-frame-overlay'),
      painter: CameraFramePainter(
        pose: pose,
        cameraFrameSize: cameraFrameSize,
        viewport: viewport,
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

/// The camera view's dim on the canvas's own screen, the last of what lies
/// over its picture: black at [opacity] over all of it but the camera's frame
/// at [pose].
///
/// 🚨IN THE PICTURE, NOT A PAINTER OVER IT (card
/// the-tablets-have-a-screen-beneath-too, 2026-12-30): where the picture is
/// seen beneath the window so is the app's cursor over it, and what Flutter
/// lays there lies over both — 🔬past the camera's frame the cursor stood at
/// half its light (검증/맥, iPad and Mac). As the floor is
/// ([StackedFloor]), it is laid by one code wherever the picture is shown.
List<ScreenStackPart> cameraDim({
  required CameraPose pose,
  required CanvasSize cameraFrameSize,
  required CanvasViewport viewport,
  required double opacity,
}) {
  final [topLeft, topRight, bottomRight, bottomLeft] =
      cameraFrameCornersInCanvas(pose: pose, cameraFrameSize: cameraFrameSize);
  return [
    StackedAllBut(
      (topLeft, topRight, bottomRight, bottomLeft),
      Colors.black.withValues(alpha: opacity).toARGB32(),
      viewport: viewport,
      landing: PictureLanding.fitted,
    ),
  ];
}

/// [child] — what the app draws over the canvas's picture, under the camera's
/// frame: the guides, the gaps' marks, the paths — as it looks through the
/// camera view's dim, which is laid under it ([cameraDim]): what of it lies
/// past the camera's frame is as dark as the picture there.
///
/// 🗣️관제 2026-12-31 (card the-tablets-have-a-screen-beneath-too): 「지금의
/// 모습을 지켜 주세요」 — with the dim in the picture they lay over it at their
/// whole light, and the frames' numbers were lost in the grey (검증/서피스's
/// photos).
///
/// The dim laid ON WHAT IS DRAWN ALONE: black at [opacity] over a colour and
/// then over the dimmed picture is the dim over the two, to the byte.
class UnderTheCamerasDim extends SingleChildRenderObjectWidget {
  const UnderTheCamerasDim({
    super.key,
    required this.frame,
    required this.opacity,
    required super.child,
  });

  /// The camera's frame by its corners on the screen
  /// ([cameraFrameCornersInViewport]).
  final List<Offset> frame;

  /// 0 = no dim, 1 = black past the camera's frame.
  final double opacity;

  @override
  RenderUnderTheCamerasDim createRenderObject(BuildContext context) =>
      RenderUnderTheCamerasDim(frame, opacity);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderUnderTheCamerasDim renderObject,
  ) => renderObject.dim(frame, opacity);
}

class RenderUnderTheCamerasDim extends RenderProxyBox {
  RenderUnderTheCamerasDim(this._frame, this._opacity);

  List<Offset> _frame;
  double _opacity;

  void dim(List<Offset> frame, double opacity) {
    if (listEquals(frame, _frame) && opacity == _opacity) {
      return;
    }
    if ((opacity > 0) != (_opacity > 0)) {
      markNeedsCompositingBitsUpdate();
    }
    _frame = frame;
    _opacity = opacity;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _opacity > 0;

  /// Every colour as it is: the layer is there to be drawn on alone.
  static const ColorFilter _asItIs = ColorFilter.matrix([
    ...[1, 0, 0, 0, 0],
    ...[0, 1, 0, 0, 0],
    ...[0, 0, 1, 0, 0],
    ...[0, 0, 0, 1, 0],
  ]);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_opacity <= 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    final drawn = (layer as ColorFilterLayer?) ?? ColorFilterLayer();
    drawn.colorFilter = _asItIs;
    layer = drawn;
    context.pushLayer(drawn, (context, offset) {
      super.paint(context, offset);
      context.canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      paintCameraDim(
        context.canvas,
        size,
        Path()..addPolygon(_frame, true),
        _opacity,
        onWhatIsDrawnAlone: true,
      );
      context.canvas.restore();
    }, offset);
  }
}

/// The camera view's dim laid by Flutter — a file's picture's, and what is
/// drawn over the canvas's ([UnderTheCamerasDim]): all of [size] outside
/// [framePath], black at [dimOpacity], and nothing past [size].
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
  double dimOpacity, {
  bool onWhatIsDrawnAlone = false,
}) {
  final dimPath = Path.combine(
    PathOperation.difference,
    Path()..addRect(Offset.zero & size),
    framePath,
  );
  canvas.drawPath(
    dimPath,
    Paint()
      ..color = Colors.black.withValues(alpha: dimOpacity)
      ..blendMode = onWhatIsDrawnAlone ? BlendMode.srcATop : BlendMode.srcOver,
  );
}

class CameraFramePainter extends CustomPainter with RepaintOnProps {
  const CameraFramePainter({
    required this.pose,
    required this.cameraFrameSize,
    required this.viewport,
    required this.outlineColor,
  });

  final CameraPose pose;
  final CanvasSize cameraFrameSize;
  final CanvasViewport viewport;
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
  Object get props => (pose, cameraFrameSize, viewport, outlineColor);
}
