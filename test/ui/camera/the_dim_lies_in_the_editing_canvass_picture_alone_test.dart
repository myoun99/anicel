import 'dart:io';
import 'dart:math' show max;
import 'dart:typed_data' show Uint8List;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_frame_overlay.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/camera/under_the_cameras_dim.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show StackedAllBut;
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/session/canvas_adjust.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE CAMERA VIEW'S DIM IS THE EDITING CANVAS'S, AND IN NO OTHER PICTURE
/// (card the-tablets-have-a-screen-beneath-too, 관제 2026-12-30:
/// 「내보내기 · 재생 · 썸네일 · 콘티의 그림에는 이 막이 절대 들어가지 않는 것을
/// 시험으로 못 박기」), past the camera's frame as it is shown: in the picture
/// where that is seen beneath the window, and else the app's to lay over it.
void main() {
  List<StackedAllBut> dims(WidgetTester tester) => [
    for (final view in tester.widgetList<FramePictureView>(
      find.byType(FramePictureView, skipOffstage: false),
    ))
      ...?view.overBeneath?.parts.whereType<StackedAllBut>(),
  ];

  /// How dark the app itself lays it.
  double laidOver(WidgetTester tester) => tester
      .widget<CameraFrameOverlay>(find.byType(CameraFrameOverlay))
      .dimOpacity;

  /// What the camera's path is drawn under: the frame by its corners, and
  /// how dark past it.
  ({List<Offset> frame, double opacity}) onThePath(WidgetTester tester) {
    final under = tester.widget<UnderTheCamerasDim>(
      find.ancestor(
        of: find.byType(CameraPathOverlay),
        matching: find.byType(UnderTheCamerasDim),
      ),
    );
    return (frame: under.frame, opacity: under.opacity);
  }

  List<Offset> frameDrawn(WidgetTester tester) {
    final drawn = tester.widget<CameraFrameOverlay>(
      find.byType(CameraFrameOverlay),
    );
    return cameraFrameCornersInViewport(
      pose: drawn.pose,
      cameraFrameSize: drawn.cameraFrameSize,
      viewport: drawn.viewport,
    );
  }

  testWidgets('it lies past the camera\'s frame while the camera view is on, '
      'and in none of a run\'s pictures', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    session.camera.setCameraKeyframeAtCurrentFrame(
      session.camera.cameraPoseAtCurrentFrame,
    );
    final stood = session.camera.cameraPoseAtCurrentFrame;
    session.selectFrameIndex(3);
    session.camera.setCameraKeyframeAtCurrentFrame(
      stood.copyWith(
        center: CanvasPoint(x: stood.center.x + 200, y: stood.center.y),
      ),
    );
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(true);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: session,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Size framed() {
      final (topLeft, _, bottomRight, _) = dims(tester).single.corners;
      return Rect.fromPoints(topLeft, bottomRight).size;
    }

    final project = session.camera.cameraFrameSize;
    expect(dims(tester).single.argb, 0x80000000);
    expect(framed(), Size(project.width.toDouble(), project.height.toDouble()));

    // The app's to lay, over the picture and the paths alike.
    expect(laidOver(tester), 0.5);
    expect(onThePath(tester).opacity, 0);

    // A picture up that holds it.
    final up = PictureUpViewScope.maybeOf(
      tester.element(find.byType(CameraFrameOverlay)),
    )!;
    var held = _HoldsIt((
      pose: session.camera.displayedCameraPose!,
      size: project,
      opacity: 0.5,
    ));
    up.carriedBy(held);
    await tester.pump();
    expect(laidOver(tester), 0);
    expect(onThePath(tester).opacity, 0.5);
    expect(onThePath(tester).frame, frameDrawn(tester));
    up.letGoOf(held);

    cameraDim.value = 0.2;
    await tester.pump();
    expect(dims(tester).single.argb, 0x33000000);
    expect(laidOver(tester), 0.2);
    cameraDim.value = 0;
    await tester.pump();
    expect(dims(tester), isEmpty);
    expect(laidOver(tester), 0);
    cameraDim.value = 0.5;
    cameraView.value = false;
    await tester.pump();
    expect(dims(tester), isEmpty);
    expect(find.byType(CameraFrameOverlay), findsNothing);
    cameraView.value = true;
    await tester.pump();

    // The camera's frame dragged larger on the canvas (I-80).
    const grabbed = CameraSizeDraft(size: CanvasSize(width: 640, height: 360));
    session.canvasAdjust
      ..begin(grabbed)
      ..show(grabbed.scaled(2, 2));
    await tester.pump();
    expect(framed(), const Size(1280, 720));
    Size drawnAt() {
      final CanvasSize(:width, :height) = tester
          .widget<CameraFrameOverlay>(find.byType(CameraFrameOverlay))
          .cameraFrameSize;
      return Size(width.toDouble(), height.toDouble());
    }

    expect(drawnAt(), const Size(1280, 720));
    // One up that holds it round another frame yet: the outline is at that
    // one, with it.
    held = _HoldsIt((
      pose: session.camera.displayedCameraPose!,
      size: grabbed.size,
      opacity: 0.3,
    ));
    up.carriedBy(held);
    await tester.pump();
    expect(drawnAt(), const Size(640, 360));
    expect(laidOver(tester), 0);
    expect(onThePath(tester).opacity, 0.3);
    expect(onThePath(tester).frame, frameDrawn(tester));
    // There with it where the camera view was turned off since.
    cameraView.value = false;
    await tester.pump();
    expect(drawnAt(), const Size(640, 360));
    cameraView.value = true;
    up.letGoOf(held);
    await tester.pump();
    expect(drawnAt(), const Size(1280, 720));
    expect(laidOver(tester), 0.5);
    session.canvasAdjust.end();
    await tester.pump();

    for (final scope in PlaybackScope.values) {
      expect(dims(tester), hasLength(1), reason: '⛔premise');
      session.playbackRig.playback.play(scope: scope);
      await tester.pump();
      expect(session.playbackRig.playback.isActive, isTrue);
      expect(find.byType(FramePictureView), findsWidgets);
      expect(dims(tester), isEmpty, reason: '$scope');
      session.playbackRig.playback.stop();
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  testWidgets('what is drawn over the picture is as dark past the frame as '
      'the dim over it left it', (tester) async {
    const size = Size(120, 80);
    const frame = [
      Offset(30, 10),
      Offset(100, 22),
      Offset(90, 70),
      Offset(20, 58),
    ];
    const ground = ColoredBox(
      color: Color(0xFFB0A890),
      child: SizedBox.expand(),
    );
    Widget dim() => const CustomPaint(
      painter: _Dim(frame, 0.5),
      child: SizedBox.expand(),
    );
    // One in a picture of its own, as what is drawn there may be.
    const drawn = Stack(
      textDirection: TextDirection.ltr,
      children: [
        SeenThroughTheDim(
          child: CustomPaint(painter: _Marks(), child: SizedBox.expand()),
        ),
        RepaintBoundary(
          child: SeenThroughTheDim(
            child: CustomPaint(painter: _Corner(), child: SizedBox.expand()),
          ),
        ),
      ],
    );
    // The canvas stands beside other panels: not at its picture's corner.
    const beside = Offset(7, 5);
    final across = (size.width + beside.dx).toInt();
    Future<Uint8List> pixelsOf(List<Widget> stacked) async {
      await tester.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: const ValueKey('page'),
            child: Padding(
              padding: EdgeInsets.only(left: beside.dx, top: beside.dy),
              child: SizedBox.fromSize(
                size: size,
                child: Stack(
                  textDirection: TextDirection.ltr,
                  children: stacked,
                ),
              ),
            ),
          ),
        ),
      );
      final page = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('page')),
      );
      return (await tester.runAsync(() async {
        final image = await page.toImage();
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    final over = await pixelsOf([ground, drawn, dim()]);
    // The camera's frame somewhere else first: it is seen where it went.
    await pixelsOf([
      ground,
      dim(),
      UnderTheCamerasDim(
        frame: [for (final corner in frame) corner + const Offset(-18, 9)],
        opacity: 0.5,
        child: drawn,
      ),
    ]);
    final under = await pixelsOf([
      ground,
      dim(),
      const UnderTheCamerasDim(frame: frame, opacity: 0.5, child: drawn),
    ]);
    final undimmed = await pixelsOf([
      ground,
      dim(),
      const UnderTheCamerasDim(frame: frame, opacity: 0, child: drawn),
    ]);
    // The frame's edge cuts what is drawn there to the pixel, where the dim's
    // own is softened: a pixel it crosses is told by neither picture.
    bool onTheEdge(int pixel) {
      final centre =
          Offset(pixel % across + 0.5, (pixel ~/ across) + 0.5) - beside;
      for (var i = 0; i < frame.length; i += 1) {
        final from = frame[i];
        final way = frame[(i + 1) % frame.length] - from;
        final off = centre - from;
        if ((way.dx * off.dy - way.dy * off.dx).abs() / way.distance < 1.5) {
          return true;
        }
      }
      return false;
    }

    int furthest(Uint8List a, Uint8List b) {
      var far = 0;
      for (var at = 0; at < a.length; at += 1) {
        if (!onTheEdge(at ~/ 4)) {
          far = max(far, (a[at] - b[at]).abs());
        }
      }
      return far;
    }

    // A slanted line's own soft edge comes out a few levels apart under a clip
    // that is no box (11 at the most, 2026-12-31): the lines are the same.
    expect(furthest(over, under), lessThan(16));
    expect(furthest(over, undimmed), greaterThan(60), reason: '⛔premise');
  });

  test('every painter under the camera\'s frame is seen through it', () {
    expect(
      naming('SeenThroughTheDim('),
      unorderedEquals([
        'lib/src/ui/camera/under_the_cameras_dim.dart',
        'lib/src/ui/camera/camera_path_overlay.dart',
        'lib/src/ui/editor_canvas_area.dart',
        'lib/src/ui/shiage/shiage_gap_marks.dart',
      ]),
    );
  });

  test('and is laid nowhere else: only the editing canvas asks for it', () {
    expect(
      naming('cameraDim('),
      unorderedEquals([
        'lib/src/ui/camera/camera_frame_overlay.dart',
        'lib/src/ui/editor_canvas_area.dart',
      ]),
    );
    expect(
      naming('StackedAllBut('),
      unorderedEquals([
        'lib/src/ui/camera/camera_frame_overlay.dart',
        'lib/src/ui/canvas/layer_stack/layer_stack_engine_screen.dart',
      ]),
    );
  });
}

/// A picture that holds the dim round a frame, beneath the window.
final class _HoldsIt implements StandingPicture {
  const _HoldsIt(this.heldBeneath);

  @override
  final CameraDimAt heldBeneath;

  @override
  CanvasViewport standingFor(CanvasViewport now) => now;
}

/// The dim past [frame] over what is under it: what the canvas's looked like
/// from Flutter's hands.
class _Dim extends CustomPainter {
  const _Dim(this.frame, this.opacity);

  final List<Offset> frame;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) => paintCameraDim(
    canvas,
    size,
    Path()..addPolygon(frame, true),
    opacity,
  );

  @override
  bool shouldRepaint(_Dim oldDelegate) => false;
}

/// A sheer box in the corner, part of it in the frame.
class _Corner extends CustomPainter {
  const _Corner();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(size.width - 30, 0, 30, 40),
    Paint()..color = const Color(0x80F02010),
  );

  @override
  bool shouldRepaint(_Corner oldDelegate) => false;
}

/// Lines across the frame and out of it, whole and sheer.
class _Marks extends CustomPainter {
  const _Marks();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..drawLine(
        const Offset(4, 6),
        const Offset(116, 74),
        Paint()
          ..color = const Color(0xFF3A78C8)
          ..strokeWidth = 5,
      )
      ..drawLine(
        const Offset(4, 74),
        const Offset(116, 6),
        Paint()
          ..color = const Color(0x90FFFFFF)
          ..strokeWidth = 7,
      );
  }

  @override
  bool shouldRepaint(_Marks oldDelegate) => false;
}

/// The files of lib that write [word].
List<String> naming(String word) => [
  for (final file in Directory('lib').listSync(recursive: true))
    if (file is File &&
        file.path.endsWith('.dart') &&
        file.readAsStringSync().contains(word))
      file.path.replaceAll(r'\', '/'),
];
