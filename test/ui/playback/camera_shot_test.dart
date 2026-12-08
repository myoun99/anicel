import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/services/camera_projection_matrix.dart';
import 'package:anicel/src/services/viewport_transform_matrix.dart'
    show viewportAfter;
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show StackCorners, StackedOutline;
import 'package:anicel/src/ui/playback/camera_shot.dart';

/// [CameraShot] (playback-plays-the-screen-material ②): a run seen through
/// the camera on the canvas shows the camera's frame — the canvas's picture
/// in it on the stage's apron, everything past it letterboxed — and hands
/// the picture where the camera cuts it, nothing of the canvas past its own
/// edge (the film shows no pasteboard), to be cut on the picture's own
/// screen ([shotOutlines]). How that cut lands, pixel for pixel, is the
/// run's pin (`a_run_draws_the_picture_the_canvas_draws_test`).
///
/// ↩️It cut whatever it was handed with a clip of Flutter's — what the
/// picture's screen laid over it too (a-cut-change-remounts-every-
/// timeline-row-Q2: an O.L's other cut and the fade's wash on that screen).
void main() {
  const apron = Color(0xFF00FF00);
  const letterbox = 0xFF15191C;
  const picture = 0xFFFF0000;
  const canvasSize = CanvasSize(width: 30, height: 20);
  final screen = GlobalKey();

  // The camera's frame, 40×30, looking at the canvas's own coordinates: its
  // middle at (20, 15), one canvas pixel a frame pixel. The canvas, 30×20,
  // fills the frame's top left; the rest of the frame is the apron.
  final shot = (
    pose: CameraPose(center: CanvasPoint(x: 20, y: 15)),
    frameSize: const CanvasSize(width: 40, height: 30),
    frameView: CanvasViewport(),
    landing: PictureLanding.smooth,
  );

  /// Shows the shot over a picture of [colour] — none where null — and
  /// answers the cut the picture was handed.
  Future<List<StackedOutline>> pumpShot(
    WidgetTester tester, {
    required bool throughIt,
    Color? colour,
  }) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    var handed = const <StackedOutline>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: screen,
            child: SizedBox(
              width: 60,
              height: 40,
              child: CameraShot(
                view: CanvasViewport(),
                shot: throughIt ? shot : null,
                canvasSize: canvasSize,
                background: ProjectBackground.defaultBackground,
                pasteboardColor: apron,
                pasteboardNone: false,
                pasteboardReach: PasteboardReach.whole,
                builder: (cutTo) {
                  handed = cutTo;
                  return colour == null
                      ? const SizedBox.expand()
                      : ColoredBox(color: colour);
                },
              ),
            ),
          ),
        ),
      ),
    );
    return handed;
  }

  Future<int Function(int x, int y)> shown(WidgetTester tester) async {
    final render =
        screen.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final rgba = (await tester.runAsync<Uint8List>(() async {
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
    return (int x, int y) {
      final o = (y * 60 + x) * 4;
      return (rgba[o + 3] << 24) |
          (rgba[o] << 16) |
          (rgba[o + 1] << 8) |
          rgba[o + 2];
    };
  }

  (StackCorners, CanvasViewport, bool) seen(StackedOutline outline) =>
      (outline.corners, outline.viewport, outline.cut != null);

  testWidgets('through the camera: the apron in the frame, the letterbox '
      'past it — and the picture handed the camera\'s cut', (tester) async {
    final handed = await pumpShot(tester, throughIt: true);
    final at = await shown(tester);

    expect(at(10, 10), apron.toARGB32(), reason: 'under the canvas');
    expect(at(35, 10), apron.toARGB32(), reason: 'past the canvas\'s edge');
    expect(at(10, 25), apron.toARGB32(), reason: 'below it');
    expect(at(50, 10), letterbox, reason: 'past the frame');
    expect(at(10, 35), letterbox, reason: 'below the frame');
    expect(
      handed.map(seen),
      [
        (
          (
            Offset.zero,
            const Offset(40, 0),
            const Offset(40, 30),
            const Offset(0, 30),
          ),
          CanvasViewport(),
          true,
        ),
        (
          (
            Offset.zero,
            const Offset(30, 0),
            const Offset(30, 20),
            const Offset(0, 20),
          ),
          shot.frameView,
          true,
        ),
      ],
      reason: 'the camera\'s frame and the canvas in it, each out to the '
          'whole pixels around it',
    );
  });

  /// [ShotClip] round a picture of [picture] everywhere, cut to [cutTo].
  Future<int Function(int x, int y)> clipped(
    WidgetTester tester,
    List<StackedOutline> cutTo,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: screen,
          child: SizedBox(
            width: 60,
            height: 40,
            child: ShotClip(
              cutTo: cutTo,
              child: const ColoredBox(color: Color(picture)),
            ),
          ),
        ),
      ),
    );
    return shown(tester);
  }

  testWidgets('🚨ShotClip cuts by the camera\'s frame AND the canvas in it: '
      'nothing past the canvas\'s edge inside the frame, nothing past the '
      'frame', (tester) async {
    final at = await clipped(
      tester,
      shotOutlines(CanvasViewport(), shot, canvasSize),
    );

    expect(at(10, 10), picture, reason: 'the canvas in the frame');
    expect(at(35, 10) >>> 24, 0, reason: 'past the canvas, in the frame');
    expect(at(10, 25) >>> 24, 0, reason: 'below the canvas, in the frame');
    expect(at(50, 10) >>> 24, 0, reason: 'past the frame');
  });

  testWidgets('🚨ShotClip cuts a turned canvas anti-aliased, out a pixel\'s '
      'diagonal, and the frame on its whole pixels', (tester) async {
    const frameSize = CanvasSize(width: 40, height: 30);
    final pose = CameraPose(
      center: CanvasPoint(x: 15, y: 10),
      zoom: 1.5,
      rotationDegrees: 12,
    );
    final turned = (
      pose: pose,
      frameSize: frameSize,
      frameView: viewportAfter(
        CanvasViewport(),
        cameraProjectionMatrix(pose, frameSize),
      ),
      landing: PictureLanding.fitted,
    );
    final at = await clipped(
      tester,
      shotOutlines(CanvasViewport(), turned, canvasSize),
    );

    final alphas = [
      for (var y = 0; y < 40; y += 1)
        for (var x = 0; x < 60; x += 1) at(x, y) >>> 24,
    ];
    expect(
      alphas.where((alpha) => alpha > 0 && alpha < 255),
      isNotEmpty,
      reason: 'the turned canvas\'s edge, anti-aliased',
    );
    for (var y = 0; y < 40; y += 1) {
      expect(at(40, y) >>> 24, 0, reason: 'past the frame, (40, $y)');
    }
    expect(at(20, 15), picture, reason: 'the frame\'s middle, on the canvas');
  });

  // F-652-Q1: the frame stands still on the panel while the camera moves,
  // as the panel's view lands — and the canvas cuts the shot where its
  // picture goes, landed as the picture is, or the picture slides under
  // its own edge (`a_camera_shot_lands_where_the_camera_puts_it_test`).
  test('the camera\'s frame lands as the panel does, the canvas it cuts as '
      'the shot\'s picture', () {
    for (final landing in PictureLanding.values) {
      final outlines = shotOutlines(CanvasViewport(), (
        pose: shot.pose,
        frameSize: shot.frameSize,
        frameView: shot.frameView,
        landing: landing,
      ), canvasSize);
      expect(
        [for (final outline in outlines) outline.landing],
        [PictureLanding.fitted, landing],
        reason: 'the frame, then the canvas — a shot landed ${landing.name}',
      );
    }
  });

  testWidgets('through no camera it paints nothing and cuts nothing — the '
      'canvas as it stands', (tester) async {
    final handed = await pumpShot(
      tester,
      throughIt: false,
      colour: const Color(picture),
    );
    final at = await shown(tester);

    expect(handed, isEmpty);
    for (final (x, y) in [(10, 10), (35, 10), (10, 25), (50, 10), (10, 35)]) {
      expect(at(x, y), picture, reason: '($x, $y)');
    }
  });
}
