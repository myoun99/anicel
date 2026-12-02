import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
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
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상 … 선택하면 현재랑
/// 대상이랑 범위선택하는기능. 이는 범위선택가능한 곳 모두」 — the conte
/// panel's frames, as the timeline's
/// (`timeline/a_shift_press_selects_cels_from_where_you_stand_test`).
///
/// A Shift press on a row's frames selects from the row the conte stands on,
/// at the playhead, to the frame pressed — the sweep the rail already makes,
/// across the cut row and the S rows alike — and stands nowhere. On the conte
/// row it selects the panels from the playhead, on the track's band — across
/// the cuts too (I-73-cross-cut-sweep, 유저 2026-12-01: 「다른컷간 블록
/// 선택범위작동하게 … 싹 다」). ↩️It selected the cut's own panels, the
/// cut's selection.
///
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

Future<EditorSessionManager> _pump(WidgetTester tester) => pumpStoryboardHost(
  tester,
  _project(),
  surface: const Size(1400, 900),
  pixelsPerFrame: _cell,
);

Future<void> _press(WidgetTester tester, Finder strip, int frame) async {
  final mouse = await tester.startGesture(
    _at(tester, strip, frame),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  await mouse.up();
  await tester.pumpAndSettle();
}

Future<void> _shiftPress(WidgetTester tester, Finder strip, int frame) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await _press(tester, strip, frame);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
}

void main() {
  testWidgets('standing on S1, a Shift press on the cut row selects from S1 '
      'at the playhead to the cut pressed, and stands where it stood', (
    tester,
  ) async {
    final session = await _pump(tester);
    await _press(tester, _s1Row, 2);
    expect(session.standing.storyboardStandingRow, const LayerRowAddress(_s1));
    expect(session.playheadCursors.trackFrameNow(), 2, reason: '⛔전제');
    expect(session.trackFrameRangeSelection.value, isNull, reason: '⛔전제');

    await _shiftPress(tester, _vRow, 18);

    final band = session.trackFrameRangeSelection.value;
    expect(band?.anchorRow, const LayerRowAddress(_s1));
    expect(
      band?.spanRows,
      containsAllInOrder(const [LayerRowAddress(_s1), TrackRowAddress(_track)]),
    );
    expect(band!.startFrame <= 2 && band.endFrameExclusive > 18, isTrue);
    expect(session.standing.storyboardStandingRow, const LayerRowAddress(_s1));
    expect(session.playheadCursors.trackFrameNow(), 2);
  });

  testWidgets('standing on the cut row, a Shift press on S2 selects from the '
      'cut row up through S1 to S2', (tester) async {
    final session = await _pump(tester);
    await _press(tester, _vRow, 2);
    expect(
      session.standing.storyboardStandingRow,
      const TrackRowAddress(_track),
      reason: '⛔전제',
    );

    await _shiftPress(tester, _s2Row, 8);

    final band = session.trackFrameRangeSelection.value;
    expect(band?.anchorRow, const TrackRowAddress(_track));
    expect(
      band?.spanRows,
      containsAllInOrder(const [
        LayerRowAddress(_s2),
        LayerRowAddress(_s1),
        TrackRowAddress(_track),
      ]),
    );
    expect(band!.startFrame <= 2 && band.endFrameExclusive > 8, isTrue);
    expect(session.playheadCursors.trackFrameNow(), 2);
  });

  testWidgets('on the conte row, a Shift press selects the panels from the '
      'playhead to the panel pressed — across the cuts too', (tester) async {
    final session = await _pump(tester);
    await _press(tester, _conteRow, 1);
    expect(session.playheadCursors.trackFrameNow(), 1, reason: '⛔전제');
    expect(session.trackFrameRangeSelection.value, isNull, reason: '⛔전제');

    await _shiftPress(tester, _conteRow, 8);

    final band = session.trackFrameRangeSelection.value;
    expect(band?.anchorRow, LayerRowAddress(trackConteRowId(_track)));
    expect(band!.contains(1) && band.contains(8), isTrue);
    expect(conteLayersInTheBand(session), {_conte});
    expect(session.playheadCursors.trackFrameNow(), 1);

    // Cut 2's second panel, [18,24) on the track.
    await _shiftPress(tester, _conteRow, 20);

    final across = session.trackFrameRangeSelection.value!;
    expect(across.contains(1) && across.contains(20), isTrue);
    expect(conteLayersInTheBand(session), {_conte, const LayerId('conte-2')});
    expect(session.playheadCursors.trackFrameNow(), 1);
  });

  testWidgets('standing on S1, a Shift press on the transition row selects '
      'from S1 to it, and stands where it stood', (tester) async {
    final session = await _pump(tester);
    await _press(tester, _s1Row, 2);
    expect(session.playheadCursors.trackFrameNow(), 2, reason: '⛔전제');
    final transition = LayerRowAddress(session.activeTrack.transitionLayer.id);

    await _shiftPress(tester, _transitionRow, 8);

    final band = session.trackFrameRangeSelection.value;
    expect(band?.anchorRow, const LayerRowAddress(_s1));
    expect(
      band?.spanRows,
      containsAll(<TimelineRowAddress>[const LayerRowAddress(_s1), transition]),
    );
    expect(band!.startFrame <= 2 && band.endFrameExclusive > 8, isTrue);
    expect(session.standing.storyboardStandingRow, const LayerRowAddress(_s1));
    expect(session.playheadCursors.trackFrameNow(), 2);
  });

  // The cut row stands on the cut pressed at the DOWN, every device; a
  // finger that navigates — the one-finger slot off draw — selects at its
  // release. So the down stands down for a Shift press, or the finger would
  // stand on the cut first and select from there.
  testWidgets("a navigating finger's Shift press on the cut row — a "
      "tablet's keyboard — selects from S1 too, and stands nowhere", (
    tester,
  ) async {
    final kept = AppInput.settings.value;
    addTearDown(() => AppInput.settings.value = kept);
    AppInput.settings.value = kept.copyWith(
      touchDragOneFinger: CanvasTouchDragAction.flip,
    );
    final session = await _pump(tester);
    await _press(tester, _s1Row, 2);
    expect(session.playheadCursors.trackFrameNow(), 2, reason: '⛔전제');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final finger = await tester.startGesture(
      _at(tester, _vRow, 18),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await finger.up();
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    final band = session.trackFrameRangeSelection.value;
    expect(band?.anchorRow, const LayerRowAddress(_s1));
    expect(band!.startFrame <= 2 && band.endFrameExclusive > 18, isTrue);
    expect(session.standing.storyboardStandingRow, const LayerRowAddress(_s1));
    expect(session.playheadCursors.trackFrameNow(), 2);
  });

  testWidgets('a plain press after it stands there and lets the range go '
      '(T10)', (tester) async {
    final session = await _pump(tester);
    await _press(tester, _s1Row, 2);
    await _shiftPress(tester, _vRow, 18);
    expect(session.trackFrameRangeSelection.value, isNotNull, reason: '⛔전제');

    await _press(tester, _s2Row, 8);

    expect(session.trackFrameRangeSelection.value, isNull);
    expect(session.standing.storyboardStandingRow, const LayerRowAddress(_s2));
  });
}
