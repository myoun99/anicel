import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️I-73-cross-cut-sweep Q4 (유저 2026-12-02 → a): 「함께 넘어간다 — 패널 위
/// 제자리 그대로」 — a band holding the conte and the free row over it,
/// dragged so a panel changes cut, carries the free row's blocks it holds
/// the frames the panel goes, into the row over the conte of the cut the
/// panel joins. The free blocks it does not hold keep their cuts' own
/// frames.
///
/// Q2 (「내려놓지 않는다 — 원래 자리로」, for a cut with no row at the seat)
/// has no case here: the track's conte gives every cut a row at each of its
/// seats (F-343, `conteFillId`), an empty one where the cut has none of its
/// own.
const _track = 'carry-track';
const _rider = '$_track-conte+1';

Layer _row(String id, Map<int, int> blocks, {LayerId? ridesOn}) => Layer(
  id: LayerId(id),
  name: id,
  kind: LayerKind.storyboard,
  attachedToLayerId: ridesOn,
  attachedPlacement: AttachedPlacement.above,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1, strokes: const []),
  ],
  timeline: {
    for (final MapEntry(key: start, value: length) in blocks.entries)
      start: TimelineExposure.drawing(FrameId('$id-$start'), length: length),
  },
);

Cut _cut(String id, int panels, Map<int, int>? rider) => Cut(
  id: CutId(id),
  name: id,
  duration: panels * 5,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    _row('$id-conte', {for (var at = 0; at < panels * 5; at += 5) at: 5}),
    if (rider != null) _row('$id-over', rider, ridesOn: LayerId('$id-conte')),
  ],
);

/// Cut one covers [0,15) with three panels of five, cut two [15,25) with
/// two; over cut one's conte a free row holding [1,4), over cut two's the
/// blocks [two] — no row of its own where null.
Project _project({Map<int, int>? one, Map<int, int>? two = const {7: 2}}) =>
    Project(
      id: const ProjectId('carry-project'),
      name: 'Carry',
      createdAt: DateTime.utc(2026, 12, 2),
      tracks: [
        Track(
          id: const TrackId(_track),
          name: 'Video',
          cuts: [
            _cut('one', 3, one ?? const {1: 3}),
            _cut('two', 2, two),
          ],
        ),
      ],
    );

/// Every cut as `{length, row: {start: 'cel/length'}}` — maps all the way
/// down, which [equals] compares by content — with each row's cels.
Map<String, Object> _state(Project project) => {
  for (final cut in project.tracks.single.cuts)
    cut.id.value: {
      'length': cut.duration,
      for (final layer in cut.layers) ...{
        layer.id.value: {
          for (final MapEntry(:key, :value) in layer.timeline.entries)
            if (!value.ghost) key: '${value.frameId?.value}/${value.length}',
        },
        '${layer.id.value} cels': {
          for (final frame in layer.frames) frame.id.value,
        },
      },
    },
};

void main() {
  double ppf(WidgetTester tester) =>
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).pixelsPerFrame;

  Offset at(WidgetTester tester, String row, num frame) {
    final rect = conteRowRect(tester, row);
    return Offset(rect.left + (frame + 0.5) * ppf(tester), rect.center.dy);
  }

  /// A mouse sweep on the conte row from the track's frame [from] to [to],
  /// then down onto the free row over it — both rows held.
  Future<void> sweepBoth(WidgetTester tester, int from, int to) async {
    final gesture = await tester.startGesture(
      at(tester, _track, from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(at(tester, _track, to));
    await tester.pump();
    await gesture.moveTo(at(tester, _rider, to));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// A mouse press on the conte row at [from], moved [by] frames in
  /// [steps] steps and held.
  Future<TestGesture> drag(
    WidgetTester tester,
    int from,
    int by, {
    int steps = 2,
  }) async {
    final gesture = await tester.startGesture(
      at(tester, _track, from),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var step = 0; step < steps; step += 1) {
      await gesture.moveBy(Offset(by * ppf(tester) / steps, 0));
      await tester.pump();
    }
    return gesture;
  }

  /// The band over cut one's first panel and the free block over it,
  /// carried [by] frames from inside it and held.
  Future<(EditorSessionManager, TestGesture)> carryFirst(
    WidgetTester tester,
    Project project,
    int by, {
    int steps = 2,
  }) async {
    final session = await pumpStoryboardHost(
      tester,
      project,
      surface: const Size(1900, 800),
    );
    // From the panel's end: a press on a block's first frame takes its
    // lead edge.
    await sweepBoth(tester, 3, 0);
    final band = session.trackFrameRangeSelection.value;
    expect(
      (band?.startFrame, band?.endFrameExclusive),
      (0, 5),
      reason: '⛔전제: the band holds cut one\'s first panel',
    );
    expect(
      conteLayersInTheBand(session),
      {const LayerId('one-conte'), const LayerId('one-over')},
      reason: '⛔전제: and the free block over it',
    );
    return (session, await drag(tester, 2, by, steps: steps));
  }

  testWidgets('🎯carried a frame past cut one\'s end, the free block goes '
      'with the panel into cut two\'s row over the conte — on the panel '
      'where it stood', (tester) async {
    final (session, gesture) = await carryFirst(tester, _project(), 11);

    final preview = session.dragPreview.value;
    expect(
      cutsReLaidBy(preview)?.previewDurations,
      {const CutId('one'): 10, const CutId('two'): 15},
      reason: 'LIVENESS: the panel joins cut two under the hand',
    );
    expect(
      (preview as BlockMoveDragPreview?)
          ?.previewLayers[const LayerId('two-over')]
          ?.timeline[1]
          ?.frameId,
      const FrameId('one-over-1'),
      reason: 'the free block rides with it under the hand',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    final state = _state(session.repository.requireProject());
    expect(state['one'], {
      'length': 10,
      'one-conte': {0: 'one-conte-5/5', 5: 'one-conte-10/5'},
      'one-conte cels': {'one-conte-5', 'one-conte-10'},
      'one-over': <int, String>{},
      'one-over cels': <String>{},
    });
    expect(
      state['two'],
      {
        'length': 15,
        'two-conte': {
          0: 'one-conte-0/5',
          5: 'two-conte-0/5',
          10: 'two-conte-5/5',
        },
        'two-conte cels': {'one-conte-0', 'two-conte-0', 'two-conte-5'},
        'two-over': {1: 'one-over-1/3', 7: 'two-over-7/2'},
        'two-over cels': {'one-over-1', 'two-over-7'},
      },
      reason:
          'the free block one frame into the panel, as it stood; the block '
          'it did not hold on its own frames of cut two',
    );
    expect(
      conteLayersInTheBand(session),
      {const LayerId('two-conte'), const LayerId('two-over')},
      reason: 'the band went with them',
    );
  });

  testWidgets('carried back a frame past cut two\'s start, the free block '
      'goes with the panel into cut one', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(one: const {7: 2}, two: const {1: 3}),
      surface: const Size(1900, 800),
    );
    await sweepBoth(tester, 18, 15);
    expect(
      conteLayersInTheBand(session),
      {const LayerId('two-conte'), const LayerId('two-over')},
      reason: '⛔전제',
    );
    final gesture = await drag(tester, 17, -1);
    await gesture.up();
    await tester.pumpAndSettle();

    final state = _state(session.repository.requireProject());
    expect((state['one']! as Map)['length'], 20, reason: '⛔전제: it joined');
    expect(
      (state['one']! as Map)['one-over'],
      {7: 'one-over-7/2', 16: 'two-over-1/3'},
      reason: 'one frame into the panel, which stands at cut one\'s 15',
    );
    expect((state['one']! as Map)['one-over cels'], {
      'one-over-7',
      'two-over-1',
    });
    expect((state['two']! as Map)['two-over'], <int, String>{});
  });

  testWidgets('⚖️a free block that would land on one that stays is no step '
      '— the band stays where it was', (tester) async {
    final project = _project(two: const {2: 2});
    // In one step: on the way the band would make a step inside cut one,
    // which a later refusal holds.
    final (session, gesture) = await carryFirst(
      tester,
      project,
      11,
      steps: 1,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    expect(_state(session.repository.requireProject()), _state(project));
  });

  testWidgets('a cut with no free row of its own over its conte takes the '
      'block on the row the track\'s conte gives it there', (tester) async {
    final (session, gesture) = await carryFirst(
      tester,
      _project(two: null),
      11,
    );
    await gesture.up();
    await tester.pumpAndSettle();

    final two = _state(session.repository.requireProject())['two']! as Map;
    expect(two['length'], 15, reason: '⛔전제: the panel joined cut two');
    expect(
      two['conte-fill:one-over@two'],
      {1: 'one-over-1/3'},
      reason: 'one frame into the panel, on the row at the free row\'s seat',
    );
  });

  testWidgets('one undo puts both cuts\' rows back', (tester) async {
    final project = _project();
    final (session, gesture) = await carryFirst(tester, project, 11);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      _state(session.repository.requireProject()),
      isNot(_state(project)),
      reason: '⛔전제: it moved',
    );

    session.undo();
    await tester.pumpAndSettle();

    expect(_state(session.repository.requireProject()), _state(project));
  });
}
