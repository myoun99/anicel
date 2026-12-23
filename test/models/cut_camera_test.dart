import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/transform_pose.dart';

void main() {
  group('CameraPose', () {
    test('rejects non-positive or non-finite scale', () {
      expect(
        () => CameraPose(center: CanvasPoint(x: 0, y: 0), scale: 0),
        throwsArgumentError,
      );
      expect(
        () => CameraPose(center: CanvasPoint(x: 0, y: 0), scale: -1),
        throwsArgumentError,
      );
      expect(
        () =>
            CameraPose(center: CanvasPoint(x: 0, y: 0), scale: double.infinity),
        throwsArgumentError,
      );
    });

    test('rejects non-finite rotation', () {
      expect(
        () => CameraPose(
          center: CanvasPoint(x: 0, y: 0),
          rotationDegrees: double.nan,
        ),
        throwsArgumentError,
      );
    });
  });

  group('CutCamera', () {
    test('keeps keyframes sorted by frame index', () {
      final camera = CutCamera(
        keyframes: {12: _pose(x: 12), 0: _pose(x: 0), 5: _pose(x: 5)},
      );

      expect(camera.keyframes.keys.toList(), [0, 5, 12]);
    });

    test('rejects negative keyframe indexes', () {
      expect(
        () => CutCamera(keyframes: {-1: _pose(x: 0)}),
        throwsArgumentError,
      );
    });

    test('withKeyframe adds or replaces without mutating the original', () {
      final camera = CutCamera(keyframes: {0: _pose(x: 0)});

      final added = camera.withKeyframe(8, _pose(x: 8));
      final replaced = added.withKeyframe(0, _pose(x: 99));

      expect(camera.keyframes.keys.toList(), [0]);
      expect(added.keyframes.keys.toList(), [0, 8]);
      expect(replaced.keyframeAt(0), _pose(x: 99));
    });

    // 🗣️F-256-Q1 (유저 2026-10-06): the track under it keys a scale an axis;
    // the option chosen says of the camera 「카메라는 줌 하나 그대로」.
    test('a pose comes back out the pose that went in — built, written, '
        'and saved — and its one scale is keyed along both axes', () {
      final pose = CameraPose(
        center: CanvasPoint(x: 3, y: 4),
        scale: 2.5,
        rotationDegrees: -15,
      );
      final built = CutCamera(keyframes: {4: pose});
      final written = CutCamera.empty().withKeyframe(4, pose);

      expect(built.keyframeAt(4), pose);
      expect(built.keyframes, {4: pose});
      expect(written.track.scale, built.track.scale);
      expect(written.keyframeAt(4), pose);
      expect(written.track.scale.keyAt(4)!.value, uniformScale(2.5));
      expect(CutCamera.fromJson(built.toJson()).keyframeAt(4), pose);
    });

    test('withoutKeyframe removes and tolerates missing indexes', () {
      final camera = CutCamera(keyframes: {0: _pose(x: 0), 8: _pose(x: 8)});

      expect(camera.withoutKeyframe(8).keyframes.keys.toList(), [0]);
      expect(camera.withoutKeyframe(99), camera);
    });

    test('serializes to and from json', () {
      final camera = CutCamera(
        keyframes: {0: _pose(x: 0), 8: _pose(x: 8, scale: 2)},
      );

      expect(CutCamera.fromJson(camera.toJson()), camera);
    });
  });

  group('Cut camera field', () {
    test('defaults to an empty camera and round-trips through json', () {
      final cut = _cut();
      expect(cut.camera.isEmpty, isTrue);

      final withCamera = cut.copyWith(
        camera: CutCamera(keyframes: {0: _pose(x: 10)}),
      );
      // Loading backfills the SE/instruction fixture rows.
      expect(
        Cut.fromJson(withCamera.toJson()),
        withCamera.copyWith(
          layers: withEnsuredSectionLayers(withCamera.id, withCamera.layers),
        ),
      );
    });

    test('json without a camera field loads as an empty camera', () {
      final json = _cut().toJson()..remove('camera');

      expect(Cut.fromJson(json).camera, CutCamera.empty());
    });
  });
}

CameraPose _pose({required double x, double scale = 1}) => CameraPose(
  center: CanvasPoint(x: x, y: 0),
  scale: scale,
);

Cut _cut() => Cut(
  id: const CutId('cut-1'),
  name: 'Cut',
  layers: const [],
  duration: 24,
  canvasSize: const CanvasSize(width: 1920, height: 1080),
);
