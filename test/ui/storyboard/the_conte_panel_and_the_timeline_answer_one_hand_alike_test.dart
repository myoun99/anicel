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
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';
import '../storyboard_conte_row_probe.dart';
import '../timeline/timeline_cell_probe.dart';

/// 🗣️검증/서피스 (12-03, card
/// the-conte-panel-and-the-timeline-answer-one-hand-two-ways): one hand on
/// a block answers alike on the timeline and on the conte panel — ① a push
/// of half a cell inside it bands it, ② carried to another row and let go
/// it stands on that row, ③ moved and undone its band goes.
const _trackId = TrackId('t');
const _cellPx = 29.0;
const _names = ['conte', 'over1', 'over2'];

Layer _row(
  String id,
  Map<int, int> blocks, {
  AttachedPlacement? placement,
}) => Layer(
  id: LayerId(id),
  name: id,
  kind: LayerKind.storyboard,
  attachedToLayerId: placement == null ? null : const LayerId('conte'),
  attachedPlacement: placement ?? AttachedPlacement.below,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$id-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in blocks.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$id-${entry.key}'),
        length: entry.value,
      ),
  },
);

/// A cut whose conte holds two rows riding over it: the top one blocks of
/// one cell at frames 0 and 1, the one under it one of a cell at frame 0 —
/// each tiling the cut, as a row riding the conte does (F-650).
Project _project() => Project(
  id: const ProjectId('p'),
  name: 'P',
  createdAt: DateTime.utc(2026, 12, 4),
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
            Layer(
              id: const LayerId('cel'),
              name: 'A',
              frames: const [],
              timeline: const {},
            ),
            _row('conte', {0: 24}),
            _row('over1', {0: 1, 1: 23}, placement: AttachedPlacement.above),
            _row(
              'over2',
              {0: 1, 1: 1, 2: 22},
              placement: AttachedPlacement.above,
            ),
          ],
        ),
      ],
    ),
  ],
);

/// A panel the hand works in: how it opens, where a row's cell is, how it
/// names a row, and the row it says the user stands on.
typedef _Panel = ({
  String name,
  Future<void> Function(WidgetTester tester, EditorSessionManager s) open,
  Rect Function(WidgetTester tester, int seat, int frame) cell,
  TimelineRowAddress Function(int seat) row,
  TimelineRowAddress Function(EditorSessionManager s) standing,
});

Rect _conteCell(WidgetTester tester, int seat, int frame) {
  final key = seat == 0 ? _trackId.value : '${_trackId.value}-conte+$seat';
  final box = tester.renderObject<RenderBox>(conteCellsFinder(key));
  return conteRowPainter(
    tester,
    key,
  ).cellRectFor(frame).shift(box.localToGlobal(Offset.zero));
}

final List<_Panel> _panels = [
  (
    name: 'timeline',
    open: (tester, s) =>
        pumpTimelineHostOn(tester, s, pixelsPerFrame: _cellPx),
    cell: (tester, seat, frame) =>
        timelineCellGlobalRect(tester, _names[seat], frame),
    row: (seat) => LayerRowAddress(LayerId(_names[seat])),
    standing: (s) => s.timelineStandingRow,
  ),
  (
    name: 'conte panel',
    open: (tester, s) => pumpStoryboardHostOn(
      tester,
      s,
      pixelsPerFrame: _cellPx,
      surface: const Size(1900, 1000),
    ),
    cell: _conteCell,
    row: (seat) => LayerRowAddress(trackConteRowId(_trackId, seat: seat)),
    standing: (s) => s.storyboardStandingRow,
  ),
];

/// THE live band, whichever axis holds it: its frames and the row it was
/// swept from.
({int start, int end, TimelineRowAddress row})? _band(
  EditorSessionManager s,
) {
  if (s.frameRangeSelection.value case final cut?) {
    return (
      start: cut.startIndex,
      end: cut.endIndexExclusive,
      row: LayerRowAddress(cut.layerId),
    );
  }
  if (s.trackFrameRangeSelection.value case final track?) {
    return (
      start: track.startFrame,
      end: track.endFrameExclusive,
      row: track.anchorRow,
    );
  }
  return null;
}

/// [id]'s blocks, each start with the cel it shows.
Map<int, FrameId?> _blocksOf(EditorSessionManager s, String id) => {
  for (final MapEntry(key: start, value: block)
      in s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .single
          .layers
          .firstWhere((layer) => layer.id == LayerId(id))
          .timeline
          .entries)
    start: block.frameId,
};

/// A mouse drag from [from] by [by], in [steps] even steps, let go.
Future<void> _drag(
  WidgetTester tester,
  Offset from,
  Offset by, {
  int steps = 8,
}) async {
  final hand = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
  await tester.pump();
  for (var step = 0; step < steps; step += 1) {
    await hand.moveBy(by / steps.toDouble());
    await tester.pump();
  }
  await hand.up();
  await tester.pumpAndSettle();
}

/// 검증's ① hand on the top row's block: pressed 10 px into its cell, a
/// quarter down — where no edge grip stands — and pushed 16 px of the
/// cell's 29, staying in it.
Future<void> _halfCellPush(WidgetTester tester, Rect cell) => _drag(
  tester,
  Offset(cell.left + 10, cell.top + cell.height / 4),
  const Offset(16, 0),
);

void main() {
  opensTheEnginesScreens();
  tearDown(debugClearValueControlPointers);

  for (final panel in _panels) {
    Future<EditorSessionManager> open(WidgetTester tester) async {
      final s = EditorSessionManager(initialProject: _project());
      addTearDown(s.dispose);
      await panel.open(tester, s);
      return s;
    }

    testWidgets('① on the ${panel.name}: a push of half a cell inside a '
        'block bands the block', (tester) async {
      final s = await open(tester);

      await _halfCellPush(tester, panel.cell(tester, 2, 0));

      expect(_band(s), (start: 0, end: 1, row: panel.row(2)));
    });

    testWidgets('② on the ${panel.name}: a block carried down a row and let '
        'go there stands on that row', (tester) async {
      final s = await open(tester);
      final top = panel.cell(tester, 2, 0);
      await _halfCellPush(tester, top);
      expect(panel.standing(s), panel.row(2), reason: '⛔premise');

      final below = panel.cell(tester, 1, 0);
      await _drag(
        tester,
        Offset(top.left + 12, top.center.dy),
        Offset(0, below.center.dy - top.center.dy),
      );

      expect(
        (_blocksOf(s, 'over1')[0], _blocksOf(s, 'over2')[0]),
        (const FrameId('over2-0'), const FrameId('over1-0')),
        reason: '⛔premise: it moved, and traded with the block it landed on',
      );
      expect(s.activeLayerId, const LayerId('over1'));
      expect(panel.standing(s), panel.row(1));
    });

    testWidgets('③ on the ${panel.name}: a block moved and undone lets its '
        'band go', (tester) async {
      final s = await open(tester);
      final top = panel.cell(tester, 2, 0);
      await _halfCellPush(tester, top);
      await _drag(
        tester,
        Offset(top.left + 12, top.center.dy),
        const Offset(_cellPx, 0),
      );
      expect(_band(s), (
        start: 1,
        end: 2,
        row: panel.row(2),
      ), reason: '⛔premise');

      s.undo();
      await tester.pumpAndSettle();

      expect(
        _blocksOf(s, 'over2'),
        {
          0: const FrameId('over2-0'),
          1: const FrameId('over2-1'),
          2: const FrameId('over2-2'),
        },
        reason: '⛔premise: it came home',
      );
      expect(_band(s), isNull);
    });
  }
}
