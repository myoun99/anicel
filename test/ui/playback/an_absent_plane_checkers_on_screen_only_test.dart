import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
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
    show ScreenStackPart, StackPaint, StackedGroup, StackedQuad;
import 'package:anicel/src/ui/canvas/stage_planes_painter.dart'
    show absentPlaneChecker;
import 'package:anicel/src/ui/playback/playback_frame_painter.dart';
import 'package:anicel/src/ui/playback/stage_plane_parts.dart';

/// 🚨F-114: an ABSENT plane is the checkerboard ON SCREEN — the screen lays
/// it with the picture the way the editing canvas does, the film and a
/// cut's run alike (`stagePlaneParts`; 유저 2026-09-15: 「없음버튼 누르면
/// 없는상태. 즉 해당 용지부분이 체크무늬되도록」) — and nothing at all in an
/// export, which paints its apron and paper through its own painter.
void main() {
  const canvasSize = CanvasSize(width: 32, height: 32);
  const absent = ProjectBackground.color(0xFF3366CC, none: true);

  Future<Uint8List> paint(
    WidgetTester tester,
    PlaybackFramePainter painter, {
    int side = 32,
  }) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), Size.square(side.toDouble()));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(side, side);
      picture.dispose();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    });
    return bytes!;
  }

  List<int> rgbaAt(Uint8List bytes, int x, int y, {int side = 32}) {
    final i = (y * side + x) * 4;
    return bytes.sublist(i, i + 4);
  }

  /// What the screen lays a picture of [canvasSize] on, its pasteboard
  /// [none] or there and its paper absent — through a camera framing it in
  /// 64 pixels where [throughTheCamera]: each plane's paint, bottom first.
  List<StackPaint> laidOnScreen({
    required bool none,
    required bool throughTheCamera,
  }) {
    final pose = CameraPose(center: CanvasPoint(x: 16, y: 16));
    const frameSize = CanvasSize(width: 64, height: 64);
    final view = CanvasViewport();
    List<StackPaint> paints(List<ScreenStackPart> parts) => [
      for (final part in parts)
        ...switch (part) {
          StackedQuad(:final paint) => [paint],
          StackedGroup(:final parts) => paints(parts),
          _ => const <StackPaint>[],
        },
    ];
    return paints(
      stagePlaneParts(
        (
          pasteboard: (color: const Color(0xFF123456), none: none),
          reach: PasteboardReach.whole,
          paperNone: true,
        ),
        (
          canvasSize: canvasSize,
          shot: throughTheCamera
              ? (
                  pose: pose,
                  frameSize: frameSize,
                  frameView: viewportAfter(
                    view,
                    cameraProjectionMatrix(pose, frameSize),
                  ),
                  landing: PictureLanding.fitted,
                )
              : null,
          view: view,
          devicePixelRatio: 1,
        ),
      ),
    );
  }

  for (final throughTheCamera in [false, true]) {
    final seen = throughTheCamera ? 'through the camera' : 'through none';
    test('on screen, $seen, an absent page and an absent apron are the '
        'checkerboard, not their kept colours', () {
      expect(
        laidOnScreen(none: true, throughTheCamera: throughTheCamera),
        [absentPlaneChecker, absentPlaneChecker],
        reason: 'the apron, then the page',
      );
      expect(
        laidOnScreen(none: false, throughTheCamera: throughTheCamera).first,
        isNot(absentPlaneChecker),
        reason: 'control: an apron that is there is its colour',
      );
    });
  }

  testWidgets('in an export the absent page paints nothing', (tester) async {
    final bytes = await paint(
      tester,
      const PlaybackFramePainter(
        canvasSize: canvasSize,
        paperBackground: absent,
      ),
    );
    expect(rgbaAt(bytes, 4, 4)[3], 0);
    expect(rgbaAt(bytes, 12, 4)[3], 0);
  });

  testWidgets('in an export a present apron paints its colour — an absent '
      'one is handed none', (tester) async {
    // A 32px page centred in a 64px camera frame: the corner is apron.
    final bytes = await paint(
      tester,
      PlaybackFramePainter(
        canvasSize: canvasSize,
        cameraPose: CameraPose(center: CanvasPoint(x: 16, y: 16)),
        cameraFrameSize: const CanvasSize(width: 64, height: 64),
        pasteboardColor: const Color(0xFF123456),
      ),
      side: 64,
    );
    expect(rgbaAt(bytes, 2, 2, side: 64), [0x12, 0x34, 0x56, 255]);
  });

  testWidgets('control: the same page present paints its colour', (
    tester,
  ) async {
    final bytes = await paint(
      tester,
      const PlaybackFramePainter(
        canvasSize: canvasSize,
        paperBackground: ProjectBackground.color(0xFF3366CC),
      ),
    );
    expect(rgbaAt(bytes, 4, 4), [0x33, 0x66, 0xCC, 255]);
  });
}
