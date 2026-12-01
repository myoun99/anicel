import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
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
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🐞유저 2026-12-02: 「콘티패널에서 트랜지션레이어 빈공간 선택범위하고
/// 다른곳 콘티레이어 블록 클릭하면 선택범위 안풀리고 로컬에서는 제대로
/// 풀리네. 왜 안풀리는거지? 진짜 몇번째 만나는건지 모를정도의 비통일이 또
/// 아직도 또 발생했네」 — T10 (「클릭하고 떼면 뭐든 비우게」): a tap lets
/// every selection go, whichever row it lands on and whichever kind is
/// live — the one door ([RangeSelections.clearTimelineSelections]).
///
/// The matrix: each kind the conte panel's rows sweep × each row tapped.
/// ⚠️Every press is a real mouse on a row's frames.
/// ⚠️Every press is a real mouse on a row's frames.
const _track = TrackId('t');
const _s1 = LayerId('S1');
const _s2 = LayerId('S2');
const _conte = LayerId('conte-1');
const _cell = 30.0;

Frame _panel(String id) =>
    Frame(id: FrameId(id), duration: 6, name: id, strokes: const []);

Cut _cut(String id, LayerId conte) => Cut(
  id: CutId(id),
  name: id,
  duration: 12,
  canvasSize: const CanvasSize(width: 64, height: 64),
  camera: CutCamera.empty(),
  layers: [
    Layer(
      id: conte,
      name: 'Conte',
      kind: LayerKind.storyboard,
      frames: [_panel('$id-a'), _panel('$id-b')],
      timeline: {
        0: TimelineExposure.drawing(FrameId('$id-a'), length: 6),
        6: TimelineExposure.drawing(FrameId('$id-b'), length: 6),
      },
    ),
  ],
);

Layer _sound(LayerId id, int at) {
  final sound = FrameId('${id.value}-f');
  return Layer(
    id: id,
    name: id.value,
    kind: LayerKind.se,
    frames: [Frame(id: sound, duration: 2, name: 'One', strokes: const [])],
    timeline: {at: TimelineExposure.drawing(sound, length: 2)},
  );
}

/// Two twelve-frame cuts, each with two six-frame panels; S1 holds a sound
/// at 2, S2 (one slot up, above S1 on the rail) one at 8.
Project _project() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 11, 30),
  tracks: [
    Track(
      id: _track,
      name: 'V',
      cuts: [_cut('c1', _conte), _cut('c2', const LayerId('conte-2'))],
      seLayers: [_sound(_s1, 2), _sound(_s2, 8)],
    ),
  ],
);

final _s1Row = find.byKey(const ValueKey<String>('storyboard-se-row-0-1'));
final _s2Row = find.byKey(const ValueKey<String>('storyboard-se-row-0-2'));
final _vRow = find.byKey(const ValueKey<String>('storyboard-track-row-t'));
final _conteRow = find.byKey(
  const ValueKey<String>('storyboard-conte-row-t'),
);
final _transitionRow = find.byKey(
  const ValueKey<String>('storyboard-transition-row-t'),
);

/// The middle of [frame]'s cell on [strip].
Offset _at(WidgetTester tester, Finder strip, int frame) => Offset(
  tester.getRect(_s1Row).left + _cell * frame + _cell / 2,
  tester.getCenter(strip).dy,
);
/// The conte's Position lane, twirled down under its row.
final _positionLane = find.byKey(
  const ValueKey<String>('storyboard-conte-lane-position-row-t'),
);

/// The panels, the conte's Transform lanes twirled down so a lane is there
/// to sweep and to tap.
Future<EditorSessionManager> _pump(WidgetTester tester) async {
  final session = await pumpStoryboardHost(
    tester,
    _project(),
    surface: const Size(1400, 900),
    pixelsPerFrame: _cell,
  );
  await tester.tap(find.named('storyboard-lane-toggle-conte-1'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.named(
      'storyboard-lane-group-toggle-${trackConteRowId(_track).value}-'
      'transform-group',
    ),
  );
  await tester.pumpAndSettle();
  expect(_positionLane, findsOneWidget, reason: '⛔전제: a lane to sweep');
  return session;
}

/// A mouse drag down the rail's labels from S1's to the cut row's, let go —
/// the rows between selected.
Future<void> _sweepLabels(WidgetTester tester) async {
  final mouse = await tester.startGesture(
    tester.getCenter(_s1Label),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await mouse.moveTo(tester.getCenter(_vLabel));
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

final _s1Label = find.byKey(const ValueKey<String>('storyboard-se-label-t-1'));
final _vLabel = find.byKey(const ValueKey<String>('storyboard-track-label-t'));

Future<void> _press(WidgetTester tester, Finder strip, int frame) async {
  final mouse = await tester.startGesture(
    _at(tester, strip, frame),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

/// A mouse sweep along [strip] from [from]'s cell to [to]'s, let go.
Future<void> _sweep(
  WidgetTester tester,
  Finder strip,
  int from,
  int to,
) async {
  final mouse = await tester.startGesture(
    _at(tester, strip, from),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (var at = from + 1; at <= to; at += 1) {
    await mouse.moveTo(_at(tester, strip, at));
    await tester.pump();
  }
  await mouse.up();
  await tester.pumpAndSettle();
}

/// What is live, by kind; empty when nothing is.
List<String> _live(EditorSessionManager session) => [
  if (session.frameRangeSelection.value != null) 'cut-local frames',
  if (session.trackFrameRangeSelection.value != null) 'track frames',
  if (session.laneRangeSelection.value != null) 'lanes',
  if (session.rowSelection.value.isNotEmpty) 'rows',
];

void main() {
  // Each row the panel sweeps: what it is called, its strip, the frames
  // swept (none of them a frame tapped below).
  final swept = [
    ('the transition row\'s empty frames', _transitionRow, 2, 5),
    ('an S row', _s1Row, 1, 4),
    ('the cut row', _vRow, 1, 4),
    ('the conte\'s panels', _conteRow, 1, 4),
    ('a lane of the conte', _positionLane, 1, 4),
  ];
  // Each row a tap lands on, at a frame no sweep above reaches.
  final tapped = [
    ('a conte block', _conteRow, 9),
    ('a sound on S2', _s2Row, 8),
    ('the cut row', _vRow, 20),
    ('the transition row', _transitionRow, 20),
    ('a lane of the conte', _positionLane, 20),
  ];
  for (final (selection, sweptRow, from, to) in swept) {
    for (final (target, tappedRow, frame) in tapped) {
      testWidgets('🎯$selection swept, a tap on $target lets it go', (
        tester,
      ) async {
        final session = await _pump(tester);
        await _sweep(tester, sweptRow, from, to);
        expect(_live(session), isNotEmpty, reason: '⛔전제: swept');

        await _press(tester, tappedRow, frame);

        expect(_live(session), isEmpty);
      });
    }
  }
  for (final (target, tappedRow, frame) in tapped) {
    testWidgets('🎯rows selected by their labels, a tap on $target lets '
        'them go', (tester) async {
      final session = await _pump(tester);
      await _sweepLabels(tester);
      expect(_live(session), ['rows'], reason: '⛔전제: selected');

      await _press(tester, tappedRow, frame);

      expect(_live(session), isEmpty);
    });
  }
}
