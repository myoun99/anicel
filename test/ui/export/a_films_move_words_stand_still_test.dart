import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/services/camera_path.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;

/// 🔬검증/서피스 (2026-12-26, card each-path-of-the-camera-says-its-own-word):
/// a zoom into the top left corner with the burn-in on, exported as the
/// screen shows it through the camera — 「둘째 T.U 의 자리가 프레임마다
/// 바뀐다. … 영상이나 연번으로 내보내면 글자가 훌쩍 옮겨 가는 셈」, while on
/// the canvas it stood still.
void main() {
  void reset() =>
      CameraPathSettings.settings.value = const CameraPathSettings();
  setUp(reset);
  tearDown(reset);

  const last = 10;

  EditorSessionManager zoom() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final camera = s.camera;
    s.selectFrameIndex(0);
    final start = camera.cameraPoseAtCurrentFrame;
    camera.setCameraKeyframeAtCurrentFrame(start);
    s.selectFrameIndex(last);
    final CanvasPoint(:x, :y) = start.center;
    final CanvasSize(:width, :height) = camera.cameraFrameSize;
    camera.setCameraKeyframeAtCurrentFrame(
      start.copyWith(
        center: CanvasPoint(x: x - width / 4, y: y - height / 4),
        scale: 0.5,
      ),
    );
    s.laneVerbs.toggleLaneGroupEnabled(
      trackTransformLaneCarrierId(s.activeTrack.id),
      seNameTagGroupLaneId,
      description: 'Toggle effect',
    );
    return s;
  }

  ExportFrameRenderer rendererOf(EditorSessionManager s) {
    final renderer = ExportFrameRenderer(
      session: s,
      ground: const ui.Color(0xFFFFFFFF),
    );
    addTearDown(renderer.dispose);
    return renderer;
  }

  /// The picture the camera takes of frame [frame] as the screen shows it.
  Future<({ByteData bytes, int width})> pictureOf(
    ExportFrameRenderer renderer,
    EditorSessionManager s,
    int frame,
  ) async {
    final image = await renderer.renderAsShown(
      ExportFrameTask(cut: s.requireActiveCut, frameIndex: frame),
      ExportSizeMode.camera,
      guideInk: const ui.Color(0xFF1E5AC8),
    );
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    final width = image.width;
    image.dispose();
    return (bytes: bytes!, width: width);
  }

  testWidgets('🎯a move\'s words stand at one point of the canvas in every '
      'picture the camera takes of them', (tester) async {
    await tester.runAsync(() async {
      final s = zoom();
      final path = CameraPath.of(
        s.requireActiveCut,
        s.camera.cameraFrameSize,
      )!;
      final renderer = rendererOf(s);

      /// Where the words are on the canvas in the picture of [frame], from
      /// their first ink to their last; null where the picture has them not
      /// or in part. They stand right under the top of the frame, the
      /// burn-in lower.
      Future<(double, double)?> wordsAt(int frame) async {
        final (:bytes, :width) = await pictureOf(renderer, s, frame);
        bool isInk(int x, int y) {
          final at = (y * width + x) * 4;
          return [
            for (var channel = 0; channel < 3; channel += 1)
              bytes.getUint8(at + channel),
          ].every((shade) => shade < 0x50);
        }

        final inked = [
          for (var x = 100; x < width; x += 1)
            if ([for (var y = 8; y < 26; y += 1) y].any((y) => isInk(x, y))) x,
        ];
        if (inked.isEmpty || inked.last > width - 4) {
          return null;
        }
        final [topLeft, topRight, ...] = path.frameAt(frame);
        final by = (topRight - topLeft).distance / width;
        return (
          topLeft.dx + inked.first * by,
          topLeft.dx + (inked.last + 1) * by,
        );
      }

      final found = [
        for (var frame = 0; frame <= last; frame += 1)
          if (await wordsAt(frame) case (final left, final right))
            (left + right) / 2,
      ];
      expect(found, hasLength(greaterThanOrEqualTo(4)), reason: '⛔premise');
      for (final middle in found) {
        expect(middle, closeTo(found.first, 2));
      }
    });
    await tester.pumpAndSettle();
  });

  testWidgets('one renderer writes the path of the camera it is asked of: '
      'another key\'s, and another size\'s', (tester) async {
    await tester.runAsync(() async {
      final s = zoom();
      final renderer = rendererOf(s);

      Future<Uint8List> by(ExportFrameRenderer renderer) async =>
          (await pictureOf(renderer, s, 0)).bytes.buffer.asUint8List();
      final first = await by(renderer);

      s.selectFrameIndex(last ~/ 2);
      s.camera.setCameraKeyframeAtCurrentFrame(
        s.camera.cameraPoseAtCurrentFrame.copyWith(scale: 0.9),
      );
      final keyed = await by(renderer);
      expect(keyed, isNot(first), reason: '⛔premise');
      expect(keyed, await by(rendererOf(s)));

      s.camera.setProjectCameraSize(const CanvasSize(width: 1280, height: 960));
      expect(await by(renderer), await by(rendererOf(s)));
    });
    await tester.pumpAndSettle();
  });
}
