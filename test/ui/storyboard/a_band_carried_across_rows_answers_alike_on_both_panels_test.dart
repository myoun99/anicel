import 'package:flutter/gestures.dart';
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
import 'package:anicel/src/models/track_conte_row.dart' show conteRowSeatOf;
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import '../storyboard_conte_row_probe.dart';
import '../timeline/timeline_cell_probe.dart';

/// 🗣️F-660 (유저 2026-12-08): 「선택한 블록중 위인, B+1의 블록쪽을 드래그해서
/// 한칸내리면 정상작동하는데 언두하고 동일한 동작 다시하면 … 기준레이어랑
/// -1레이어랑 블록 뒤바뀌는듯함」 · 「기준인 콘티행 잡고 위로 이동하면 콘티행
/// 블록만 이동함. 분명 선택범위로 3블록 잡은건데도」 — a band over the conte
/// and the rows riding it, carried across rows by the hand on any of its
/// blocks, lands alike on the timeline and on the conte panel, synced rows
/// riding or free; undone, it lets its band go; and the same hand again
/// lands as the first did.
const _trackId = TrackId('t');
const _cellPx = 29.0;

/// Seat → the row's id: two rows riding over the conte, two under it.
const _seats = {2: 'o2', 1: 'o1', 0: 'conte', -1: 'u1', -2: 'u2'};

/// Every row's blocks: the band takes the one at 4.
const _blocks = {0: 4, 4: 4, 8: 4, 12: 12};

Layer _row(String id, {AttachedMode? mode, AttachedPlacement? placement}) =>
    Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.storyboard,
      attachedToLayerId: mode == null ? null : const LayerId('conte'),
      attachedPlacement: placement ?? AttachedPlacement.above,
      attachedMode: mode ?? AttachedMode.free,
      frames: [
        for (final start in _blocks.keys)
          Frame(id: FrameId('$id-$start'), duration: 1),
      ],
      timeline: {
        for (final MapEntry(key: start, value: length) in _blocks.entries)
          start: TimelineExposure.drawing(
            FrameId('$id-$start'),
            length: length,
          ),
      },
    );

Project _project(AttachedMode mode) => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 8),
  tracks: [
    Track(
      id: _trackId,
      name: 'V',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'c',
          duration: 24,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            for (final seat in [-2, -1])
              _row(
                _seats[seat]!,
                mode: mode,
                placement: AttachedPlacement.below,
              ),
            _row('conte'),
            for (final seat in [1, 2]) _row(_seats[seat]!, mode: mode),
          ],
        ),
      ],
    ),
  ],
);

/// The cel [row] shows at frame 4: a synced row's is its own of the
/// conte's block there.
FrameId _celAt4(String row, AttachedMode mode) => FrameId(
  row == 'conte' || mode == AttachedMode.free ? '$row-4' : 'conte-4',
);

/// The panel's cell of [seat] at [frame].
typedef _Cell = Rect Function(int seat, int frame);

Rect _conteCell(WidgetTester tester, int seat, int frame) {
  final key = seat == 0
      ? _trackId.value
      : '${_trackId.value}-conte${seat > 0 ? '+' : ''}$seat';
  final box = tester.renderObject<RenderBox>(conteCellsFinder(key));
  return conteRowPainter(
    tester,
    key,
  ).cellRectFor(frame).shift(box.localToGlobal(Offset.zero));
}

/// What the rows hold over frames 0..12: every block's cel, and the red of
/// the picture each row shows at 4.
String _held(EditorSessionManager s, AttachedMode mode) {
  final cut = s.repository.requireProject().tracks.single.cuts.single;
  String blocksOf(String id) => [
    for (final MapEntry(key: start, value: exposure)
        in cut.layers.firstWhere((l) => l.id == LayerId(id)).timeline.entries)
      if (start < 12) '$start:${exposure.frameId?.value}/${exposure.length}',
  ].join(' ');
  return [
    for (final id in _seats.values)
      '$id ${blocksOf(id)} red ${redOfCel(s, LayerId(id), _celAt4(id, mode))}',
  ].join(' | ');
}

/// THE live band, whichever axis holds it.
Object? _band(EditorSessionManager s) =>
    s.frameRangeSelection.value ?? s.trackFrameRangeSelection.value;

/// The seats the live band stands on, top first.
List<int> _bandSeats(EditorSessionManager s) {
  final seatOf = {
    for (final MapEntry(key: seat, value: id) in _seats.entries) id: seat,
  };
  return [
    if (s.frameRangeSelection.value case final cut?)
      for (final id in cut.spanLayerIds) ?seatOf[id.value],
    if (s.trackFrameRangeSelection.value case final band?)
      for (final row in band.spanRows) ?conteRowSeatOf(row),
  ]..sort((a, b) => b.compareTo(a));
}

/// A mouse drag from [from] to [to] in eight even steps, let go.
Future<void> _drag(WidgetTester tester, Offset from, Offset to) async {
  final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  for (var step = 1; step <= 8; step += 1) {
    await hand.moveTo(Offset.lerp(from, to, step / 8)!);
    await tester.pump();
  }
  await hand.up();
  await tester.pumpAndSettle();
}

/// The hand: the block at 4 banded over the seats 1 to -1, the band's
/// block on [grab] carried [rowsDown] rows down.
Future<void> _bandAndCarry(
  WidgetTester tester,
  _Cell cell, {
  required int grab,
  required int rowsDown,
}) async {
  await _drag(tester, cell(1, 4).center, cell(-1, 7).center);
  await _drag(tester, cell(grab, 5).center, cell(grab - rowsDown, 5).center);
}

/// What the hand leaves on a panel: after the carry, after its undo (and
/// whether the band went), and after the same hand again.
typedef _Left = ({
  String before,
  String carried,
  List<int> landed,
  String undone,
  bool bandWent,
  String again,
});

Future<_Left> _onPanel(
  WidgetTester tester, {
  required bool conte,
  required AttachedMode mode,
  required int grab,
  required int rowsDown,
}) async {
  final s = EditorSessionManager(initialProject: _project(mode));
  addTearDown(s.dispose);
  if (conte) {
    await pumpStoryboardHostOn(
      tester,
      s,
      pixelsPerFrame: _cellPx,
      surface: const Size(1900, 1000),
    );
  } else {
    await pumpTimelineHostOn(tester, s, pixelsPerFrame: _cellPx);
  }
  standUpTheCanvasOn(
    s,
    s.brushFrameKeyForCut(
      s.requireActiveCut,
      const LayerId('conte'),
      const PictureId.first(FrameId('conte-0')),
    ),
  );
  var red = 20;
  for (final id in _seats.values) {
    paint(s, LayerId(id), _celAt4(id, mode), red);
    red += 20;
  }
  Rect cell(int seat, int frame) => conte
      ? _conteCell(tester, seat, frame)
      : timelineCellGlobalRect(tester, _seats[seat]!, frame);

  final before = _held(s, mode);
  await _bandAndCarry(tester, cell, grab: grab, rowsDown: rowsDown);
  final carried = _held(s, mode);
  final landed = _bandSeats(s);
  s.undo();
  await tester.pumpAndSettle();
  final undone = _held(s, mode);
  final bandWent = _band(s) == null;
  await _bandAndCarry(tester, cell, grab: grab, rowsDown: rowsDown);
  return (
    before: before,
    carried: carried,
    landed: landed,
    undone: undone,
    bandWent: bandWent,
    again: _held(s, mode),
  );
}

void main() {
  opensTheEnginesScreens();
  tearDown(debugClearValueControlPointers);

  for (final mode in AttachedMode.values) {
    for (final grab in [1, 0, -1]) {
      for (final rowsDown in [1, -1]) {
        testWidgets('${mode.name} rows riding, the band grabbed on seat '
            '$grab and carried $rowsDown row(s) down: both panels alike, '
            'the undo lets the band go, the same hand again lands the '
            'same', (tester) async {
          final timeline = await _onPanel(
            tester,
            conte: false,
            mode: mode,
            grab: grab,
            rowsDown: rowsDown,
          );
          final panel = await _onPanel(
            tester,
            conte: true,
            mode: mode,
            grab: grab,
            rowsDown: rowsDown,
          );
          expect(
            timeline.carried,
            isNot(timeline.before),
            reason: '⛔premise: the timeline carries the band',
          );
          expect(panel.carried, timeline.carried, reason: 'the carry');
          expect(
            [timeline.landed, panel.landed],
            [
              for (final _ in [1, 2]) [1 - rowsDown, -rowsDown, -1 - rowsDown],
            ],
            reason: 'the band stands on the rows it went to',
          );
          expect(
            [timeline.undone, panel.undone],
            [timeline.before, timeline.before],
            reason: 'its undo puts back what the hand found',
          );
          expect(
            [timeline.bandWent, panel.bandWent],
            [true, true],
            reason: 'undone, the band goes on both panels',
          );
          expect(
            [timeline.again, panel.again],
            [timeline.carried, timeline.carried],
            reason: 'the same hand again lands as the first did',
          );
        });
      }
    }
  }
}
