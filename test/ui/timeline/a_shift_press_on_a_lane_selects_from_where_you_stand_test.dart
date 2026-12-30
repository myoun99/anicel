import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_zoom_limits.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상 … 선택하면 현재랑
/// 대상이랑 범위선택하는기능. 이는 범위선택가능한 곳 모두」 — the lanes, as
/// the cells (`a_shift_press_selects_cels_from_where_you_stand_test`).
///
/// A Shift press on a lane selects from where the timeline stands — its
/// row, at the playhead — to the cell pressed, in place of the lane's pick:
/// from a lane of the same group the lanes' own span, from a row of cells
/// the cells' band (one band — 유저 2026-10-25). It stands nowhere.
///
/// ⚠️Every press is a real mouse on a row's cells.
const _a = LayerId('a');
const _cell = TimelineZoomLimits.referencePixelsPerFrame;

Project _project() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 11, 30),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'C',
          duration: 12,
          canvasSize: const CanvasSize(width: 64, height: 64),
          camera: CutCamera.empty(),
          layers: [
            Layer(
              id: _a,
              name: 'a',
              transformTrack: TransformTrack.empty().copyWith(
                position: PropertyTrack<CanvasPoint>()
                    .withKey(0, CanvasPoint(x: 1, y: 1))
                    .withKey(6, CanvasPoint(x: 5, y: 5)),
              ),
              frames: [
                Frame(
                  id: const FrameId('a-f'),
                  duration: 8,
                  name: 'a',
                ),
              ],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('a-f'), length: 8),
              },
            ),
          ],
        ),
      ],
    ),
  ],
);

final _cells = find.named('timeline-row-a-cells');
Finder _lane(String id) =>
    find.byKey(ValueKey<String>('timeline-lane-range-layer-a-$id'));

/// The timeline with A's Transform lanes open.
Future<EditorSessionManager> _openLanes(WidgetTester tester) async {
  final session = await pumpTimelineHost(
    tester,
    _project(),
    surface: const Size(1200, 800),
  );
  session.layerSwitches.toggleLayerLanes(_a);
  await tester.pumpAndSettle();
  if (_lane('position').evaluate().isEmpty) {
    await tester.tap(find.named('timeline-lane-group-toggle-a-transform-group'));
    await tester.pumpAndSettle();
  }
  return session;
}

/// The middle of [frame]'s cell on [row].
Offset _at(WidgetTester tester, Finder row, int frame) => Offset(
  tester.getTopLeft(_lane('position')).dx + _cell * frame + _cell / 2,
  tester.getCenter(row).dy,
);

Future<void> _press(WidgetTester tester, Finder row, int frame) async {
  final mouse = await tester.startGesture(
    _at(tester, row, frame),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

Future<void> _shiftPress(WidgetTester tester, Finder row, int frame) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await _press(tester, row, frame);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

void main() {
  testWidgets('standing on a lane, a Shift press on a lane of its group '
      'selects the lanes between, from the playhead to the cell pressed', (
    tester,
  ) async {
    final session = await _openLanes(tester);
    // Past the letter a lane without a key has on its second frame.
    await _press(tester, _lane('anchor-point'), 2);
    expect(
      session.standing.timelineStandingRow,
      const LaneRowAddress(_a, 'anchor-point'),
      reason: '⛔전제',
    );
    expect(session.currentFrameIndex, 2, reason: '⛔전제');

    await _shiftPress(tester, _lane('scale'), 5);

    final lanes = session.cutLocalLaneRangeSelection.value;
    expect(lanes?.spanLaneIds, ['anchor-point', 'position', 'scale']);
    expect(lanes!.contains(2) && lanes.contains(5), isTrue);
    expect(
      session.standing.timelineStandingRow,
      const LaneRowAddress(_a, 'anchor-point'),
      reason: 'the press selects, it does not stand',
    );
    expect(session.currentFrameIndex, 2);
  });

  testWidgets("standing on A's cells, a Shift press on its Position lane "
      'selects one band from the cells down to the lane', (tester) async {
    final session = await _openLanes(tester);
    await _press(tester, _cells, 1);
    expect(
      session.standing.timelineStandingRow,
      const LayerRowAddress(_a),
      reason: '⛔전제',
    );

    await _shiftPress(tester, _lane('position'), 5);

    final band = session.frameRangeSelection.value;
    expect(
      band?.rows,
      containsAllInOrder(const [
        LayerRowAddress(_a),
        LaneRowAddress(_a, 'position'),
      ]),
    );
    expect(band!.contains(1) && band.contains(5), isTrue);
    expect(session.currentFrameIndex, 1);
  });

  testWidgets('Shift held into a drag on a lane sweeps on from where the '
      'timeline stands — from inside the selection too — and moves no key', (
    tester,
  ) async {
    final session = await _openLanes(tester);
    // Past the letter a lane without a key has on its second frame.
    await _press(tester, _lane('anchor-point'), 2);
    expect(session.currentFrameIndex, 2, reason: '⛔전제');
    // Out of the press before's double-tap window.
    await tester.pump(const Duration(milliseconds: 500));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final from = _at(tester, _lane('scale'), 5);
    final to = _at(tester, _lane('position'), 3);
    final mouse = await tester.startGesture(
      from,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await mouse.moveTo(Offset.lerp(from, to, step / 6)!);
      await tester.pump();
    }
    await mouse.up();
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    final lanes = session.cutLocalLaneRangeSelection.value;
    expect(lanes?.spanLaneIds, ['anchor-point', 'position']);
    expect(lanes!.contains(2) && lanes.contains(3), isTrue);
    expect(lanes.contains(4), isFalse);
    expect(
      session.requireActiveCut.layers.single.transformTrack.position.keys.keys,
      [0, 6],
      reason: 'a Shift drag never moves keys',
    );
    expect(session.currentFrameIndex, 2);
  });
}
