import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/camera_path.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/effective_device_pixel_ratio.dart';

/// 🔬F-657 (12-11, the main PC's hand): the canvas builds the camera's path
/// again at every step of the playhead, and each build made every mark of
/// it again — where a path drawn through no window and from no row stands
/// still. What a step does not move is drawn no more; what reads the
/// playhead follows it.
void main() {
  /// A camera that goes from the top left to ([x], [y]) by frame 24.
  CameraPath pathTo(double x, double y) => CameraPath.of(
    Cut(
      id: const CutId('c'),
      name: '1',
      layers: const [],
      duration: 48,
      canvasSize: const CanvasSize(width: 640, height: 360),
      camera: CutCamera(
        keyframes: {
          0: CameraPose(center: CanvasPoint(x: 80, y: 45)),
          24: CameraPose(center: CanvasPoint(x: x, y: y)),
        },
      ),
    ),
    const CanvasSize(width: 160, height: 90),
  )!;
  final path = pathTo(320, 180);
  final viewport = CanvasViewport();

  Future<CustomPainter?> drawnAt(
    WidgetTester tester,
    int playhead, {
    CameraPath? through,
    bool standing = false,
    CameraPathSettings settings = const CameraPathSettings(),
    CameraPose? printedAt,
    CanvasPoint Function(CanvasPoint point)? toCanvas,
    double ratio = 1,
    CameraInstructionSet? glossary,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: EffectiveDevicePixelRatio(
          ratio: ratio,
          child: SizedBox(
            width: 640,
            height: 360,
            child: CameraPathOverlay(
              path: through ?? path,
              playhead: playhead,
              settings: settings,
              viewport: viewport,
              standing: standing,
              glossary: glossary ?? CameraInstructionSet.standard,
              printedAt: printedAt,
              toCanvas: toCanvas,
            ),
          ),
        ),
      ),
    );
    return tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey<String>('camera-path-overlay')),
        )
        .painter;
  }

  testWidgets('a step the path does not read hands back the path as drawn', (
    tester,
  ) async {
    final before = await drawnAt(tester, 3);

    expect(await drawnAt(tester, 4), same(before));
  });

  testWidgets('a step draws again the ticks inked either side of it, where '
      'one stands on the camera', (tester) async {
    final before = await drawnAt(tester, 3, standing: true);

    expect(await drawnAt(tester, 4, standing: true), isNot(same(before)));
  });

  testWidgets('and the frames shown around it, where the path keeps to it', (
    tester,
  ) async {
    const around = CameraPathSettings(
      range: CameraPathRange.aroundPlayhead,
      around: 2,
    );
    final before = await drawnAt(tester, 3, settings: around);

    expect(await drawnAt(tester, 4, settings: around), isNot(same(before)));
  });

  testWidgets('a camera that pans where it is printed hands back the path as '
      'drawn: of its pose the marks read its scale alone — and one that '
      'scales draws it again', (tester) async {
    final before = await drawnAt(
      tester,
      3,
      printedAt: CameraPose(center: CanvasPoint(x: 100, y: 60)),
    );

    final panned = await drawnAt(
      tester,
      4,
      printedAt: CameraPose(center: CanvasPoint(x: 140, y: 80)),
    );
    expect(panned, same(before));

    expect(
      await drawnAt(
        tester,
        5,
        printedAt: CameraPose(center: CanvasPoint(x: 140, y: 80), scale: 0.5),
      ),
      isNot(same(panned)),
    );
  });

  testWidgets('what it is drawn through draws it again: another path, '
      'another space its points stand in, another screen\'s pixels', (
    tester,
  ) async {
    final before = await drawnAt(tester, 3);
    expect(
      await drawnAt(tester, 4, through: pathTo(320, 300)),
      isNot(same(before)),
      reason: 'a key moved',
    );

    CanvasPoint asItIs(CanvasPoint point) => point;
    final inTheRow = await drawnAt(tester, 3, toCanvas: asItIs);
    expect(
      await drawnAt(
        tester,
        4,
        toCanvas: (point) => CanvasPoint(x: point.x + 10, y: point.y),
      ),
      isNot(same(inTheRow)),
      reason: 'the folder over the row moved',
    );

    final onOne = await drawnAt(tester, 3);
    expect(
      await drawnAt(tester, 4, ratio: 2),
      isNot(same(onOne)),
      reason: 'the window went to another screen',
    );

    expect(
      await drawnAt(
        tester,
        4,
        glossary: CameraInstructionSet(defs: const []),
      ),
      isNot(same(onOne)),
      reason: 'the project calls a camera\'s moves by other words (I-232)',
    );
  });
}
