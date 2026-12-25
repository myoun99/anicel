import 'dart:math' show min;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show laneGroupKey;
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show LaneEditPreview;
import 'package:anicel/src/ui/timeline/timeline_lane_graph.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../../helpers/a_lane_key_picked.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// **The camera's scale, its ease pulled under zero by the hand** (card
/// a-camera-ease-pulled-under-zero-breaks-the-cut, 2026-12-20).
///
/// A handle may bend its segment past both its keys, and a layer's scale
/// past zero is its flip. A camera has no such one: it stands at the least
/// ([CameraPose.leastScale]), and the ease keeps the shape it was pulled
/// to. ↩️The frames between threw instead, and the cut was not drawn.
void main() {
  tearDown(debugClearValueControlPointers);

  testWidgets('🚨the scale\'s handle pulled far under its key leaves the cut a '
      'camera at every frame, under the hand and let go of; an undo brings '
      'the ease back', (tester) async {
    final s = await pumpTimelineHost(
      tester,
      _project(),
      surface: const Size(870, 546),
    );
    for (final name in ['lane-toggle', 'layer-graph']) {
      await tester.tap(find.named('timeline-$name-${_camera.value}'));
      await tester.pumpAndSettle();
    }
    s.standOnRow(const LaneRowAddress(_camera, 'scale'));
    s.laneRangeSelection.value = laneKeyPicked(_camera, 'scale', 0);
    await tester.pumpAndSettle();

    final paint = find.descendant(
      of: find.descendant(
        of: find.byKey(
          ValueKey<String>(
            'timeline-lane-graph-'
            '${laneGroupKey(_camera, transformGroupHeaderLane.laneId)}',
          ),
        ),
        matching: find.byType(LaneGraphPicture),
      ),
      matching: find.byType(CustomPaint),
    );
    final box = tester.renderObject<RenderBox>(paint);
    final handle =
        (tester.widget<CustomPaint>(paint).painter! as TimelineLaneGraphPainter)
            .handlesIn(box.size)
            .single;
    final (:from, :to) = handle.across;

    KeyExit leaving() =>
        s.requireActiveCut.camera.track.scale.keyAt(0)!.outgoing;
    List<double> scales() => [
      for (var frame = 0; frame <= 8; frame += 1)
        s.camera.cameraPoseAtFrame(frame).scale,
    ];
    final eased = scales();
    expect(eased.reduce(min), 0.1, reason: '⛔premise: no swing yet');

    final gesture = await tester.startGesture(
      box.localToGlobal(handle.at),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < 3; step += 1) {
      await gesture.moveBy(Offset(8, from - to));
      await tester.pump();
    }
    final pulled = s.dragPreview.value;
    expect(pulled, isA<LaneEditPreview>(), reason: '⛔premise: in the hand');

    await gesture.up();
    await tester.pumpAndSettle();
    expect((leaving() as EaseSide).speed, lessThan(-1));
    expect(scales().reduce(min), CameraPose.leastScale);
    expect([scales().first, scales().last], [0.1, 1]);

    s.undo();
    await tester.pumpAndSettle();
    expect(leaving(), const EaseSide());
    expect(scales(), eased);
  });
}

const _camera = LayerId('camera');

Project _project() {
  final camera = CutCamera(
    keyframes: {
      for (final (frame, scale) in const [(0, 0.1), (8, 1.0)])
        frame: CameraPose(center: CanvasPoint(x: 320, y: 180), scale: scale),
    },
  );
  final scale = camera.track.scale;
  return Project(
    id: const ProjectId('camera-ease'),
    name: 'Camera Ease',
    createdAt: DateTime.utc(2026, 12, 20),
    tracks: [
      Track(
        id: const TrackId('t'),
        name: 'V',
        cuts: [
          Cut(
            id: const CutId('c'),
            name: 'C',
            duration: 24,
            canvasSize: const CanvasSize(width: 640, height: 360),
            camera: CutCamera.fromTrack(
              camera.track.copyWith(
                scale: scale.withKey(
                  0,
                  scale.keyAt(0)!.value,
                  outgoing: const EaseSide(),
                ),
              ),
            ),
            layers: [
              Layer(
                id: _camera,
                name: 'Camera',
                kind: LayerKind.camera,
                frames: const [],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
