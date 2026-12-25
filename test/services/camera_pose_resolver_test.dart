import 'dart:math' show max, min;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/services/camera_pose_resolver.dart';

void main() {
  const canvasSize = CanvasSize(width: 2000, height: 1000);

  CameraPose resolve(CutCamera camera, int frameIndex) => resolveCameraPoseAt(
    camera: camera,
    canvasSize: canvasSize,
    frameIndex: frameIndex,
  );

  test('empty camera resolves to the default pose', () {
    final pose = resolve(CutCamera.empty(), 10);

    expect(pose, defaultCameraPoseFor(canvasSize));
    expect(pose.center, CanvasPoint(x: 1000, y: 500));
    expect(pose.scale, 1);
    expect(pose.rotationDegrees, 0);
  });

  test('an exact keyframe wins over interpolation', () {
    final keyframe = CameraPose(center: CanvasPoint(x: 10, y: 20), scale: 3);
    final camera = CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 0, y: 0)),
        5: keyframe,
        10: CameraPose(center: CanvasPoint(x: 100, y: 100)),
      },
    );

    expect(resolve(camera, 5), keyframe);
  });

  test('frames before the first keyframe hold the first pose', () {
    final first = CameraPose(center: CanvasPoint(x: 50, y: 50), scale: 2);
    final camera = CutCamera(
      keyframes: {
        8: first,
        16: CameraPose(center: CanvasPoint(x: 100, y: 100)),
      },
    );

    expect(resolve(camera, 0), first);
    expect(resolve(camera, 7), first);
  });

  test('frames after the last keyframe hold the last pose', () {
    final last = CameraPose(center: CanvasPoint(x: 100, y: 100), scale: 0.5);
    final camera = CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 0, y: 0)),
        8: last,
      },
    );

    expect(resolve(camera, 9), last);
    expect(resolve(camera, 100), last);
  });

  test('frames between keyframes interpolate linearly', () {
    final camera = CutCamera(
      keyframes: {
        10: CameraPose(
          center: CanvasPoint(x: 100, y: 200),
          scale: 1,
          rotationDegrees: 0,
        ),
        20: CameraPose(
          center: CanvasPoint(x: 300, y: 600),
          scale: 3,
          rotationDegrees: 90,
        ),
      },
    );

    final quarter = resolve(camera, 12);
    expect(quarter.center.x, closeTo(140, 1e-9));
    expect(quarter.center.y, closeTo(280, 1e-9));
    expect(quarter.scale, closeTo(1.4, 1e-9));
    expect(quarter.rotationDegrees, closeTo(18, 1e-9));

    final half = resolve(camera, 15);
    expect(half.center.x, closeTo(200, 1e-9));
    expect(half.center.y, closeTo(400, 1e-9));
    expect(half.scale, closeTo(2, 1e-9));
    expect(half.rotationDegrees, closeTo(45, 1e-9));
  });

  test('rotation interpolates without wrap-around so full turns work', () {
    final camera = CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 0, y: 0), rotationDegrees: 0),
        10: CameraPose(center: CanvasPoint(x: 0, y: 0), rotationDegrees: 360),
      },
    );

    expect(resolve(camera, 5).rotationDegrees, closeTo(180, 1e-9));
  });

  // a-camera-ease-pulled-under-zero-breaks-the-cut (2026-12-20): a handle
  // of the scale's value graph pulled under its key asks for an overshoot,
  // and the scale between the two keys went under zero — which no camera
  // can have, and the cut was not drawn.
  test('🚨an ease that swings the scale under zero stands at the least a '
      'camera has, and swings back as it did', () {
    final even = CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 0, y: 0), scale: 1),
        24: CameraPose(center: CanvasPoint(x: 0, y: 0), scale: 2),
      },
    );
    final scale = even.track.scale;
    final camera = CutCamera.fromTrack(
      even.track.copyWith(
        scale: PropertyTrack(
          keys: {
            0: PropertyKey(
              scale.keys[0]!.value,
              outgoing: const EaseSide(influence: 1, speed: -6),
            ),
            24: scale.keys[24]!,
          },
        ),
      ),
    );
    final swung = [
      for (var frame = 0; frame <= 24; frame += 1)
        camera.track.resolveAt(
          frameIndex: frame,
          orElse: () => throw StateError('keyed'),
        ).scaleX,
    ];
    expect(swung.reduce(min), lessThan(0), reason: '⛔premise: under zero');

    final scales = [
      for (var frame = 0; frame <= 24; frame += 1) resolve(camera, frame).scale,
    ];
    expect(scales, [
      for (final scale in swung) max(scale, CameraPose.leastScale),
    ]);
  });

  test('a single keyframe applies everywhere', () {
    final only = CameraPose(center: CanvasPoint(x: 42, y: 24), scale: 1.25);
    final camera = CutCamera(keyframes: {6: only});

    expect(resolve(camera, 0), only);
    expect(resolve(camera, 6), only);
    expect(resolve(camera, 60), only);
  });
}
