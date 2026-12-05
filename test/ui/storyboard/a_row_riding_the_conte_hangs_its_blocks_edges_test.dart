import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_group.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/storyboard_coverage.dart'
    show storyboardConteStart;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

import '../storyboard_conte_row_probe.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';
import '../timeline/timeline_row_chrome_probe.dart';

/// 🗣️I-73 — the drawn proposal 유저 took on 2026-10-08, of a row riding
/// the conte on the storyboard: 「엣지 — 블록의 양 끝」 · 「끌면 — 콘티
/// 행과 같음」.
///
/// The conte row's edges are the cut's own length and its panels' commas.
/// A row riding the conte hangs its OWN blocks' two edges, on the row under
/// the conte's, and they re-time its blocks as the conte's re-time its
/// panels, the cut riding the row's end (F-650) — in whichever cut the
/// block is, the session standing where it stood.
const _trackId = TrackId('rider-track');

/// The row's word in its keys: the attach row one above the conte.
const _riderRow = 'rider-track-conte+1';

String _riderGrip(String edge, int ordinal) =>
    'block-edge-grip-$edge-'
    '${trackConteRowId(_trackId, seat: 1).value}-$ordinal';

String _panelGrip(String edge, int ordinal) =>
    'block-edge-grip-$edge-${trackConteRowId(_trackId).value}-$ordinal';

Layer _conte(String cut, Map<int, int> panels) => Layer(
  id: LayerId('$cut-conte'),
  name: 'Conte',
  kind: LayerKind.storyboard,
  frames: [
    for (final start in panels.keys)
      Frame(id: FrameId('$cut-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in panels.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$cut-${entry.key}'),
        length: entry.value,
      ),
  },
);

Layer _rider(
  String cut,
  Map<int, int> blocks, {
  AttachedMode mode = AttachedMode.free,
}) => Layer(
  id: LayerId('$cut-over'),
  name: 'Conte+1',
  kind: LayerKind.storyboard,
  attachedToLayerId: LayerId('$cut-conte'),
  attachedPlacement: AttachedPlacement.above,
  attachedMode: mode,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$cut-over-$start'), duration: 1),
  ],
  timeline: {
    for (final entry in blocks.entries)
      entry.key: TimelineExposure.drawing(
        FrameId('$cut-over-${entry.key}'),
        length: entry.value,
      ),
  },
);

Cut _cut(String id, int duration, List<Layer> rows) => Cut(
  id: CutId(id),
  name: id,
  duration: duration,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    Layer(
      id: LayerId('$id-cel'),
      name: 'A',
      frames: const [],
      timeline: const {},
    ),
    ...rows,
  ],
);

/// Cut 1 covers [0,10): its rider holds two blocks of five. Cut 2 covers
/// [10,20): its rider is SYNCED, and owns no timing — the lane it stores,
/// two blocks, is not what it shows, its base's one panel. Cut 3 covers
/// [20,26): its rider holds [0,2) and [2,6). Each rider tiles its cut, as
/// a row riding the conte does (F-650) — ↩️I-73 let cut 3's run on past
/// its end.
Project _project() => Project(
  id: const ProjectId('rider-project'),
  name: 'Riders',
  createdAt: DateTime.utc(2026, 10, 8),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        _cut('cut-1', 10, [
          _conte('cut-1', {0: 5, 5: 5}),
          _rider('cut-1', {0: 5, 5: 5}),
        ]),
        _cut('cut-2', 10, [
          _conte('cut-2', {0: 10}),
          _rider('cut-2', {0: 3, 3: 7}, mode: AttachedMode.synced),
        ]),
        _cut('cut-3', 6, [
          _conte('cut-3', {0: 3, 3: 3}),
          _rider('cut-3', {0: 2, 2: 4}),
        ]),
      ],
    ),
  ],
);

/// The conte as its tab hosts it ([pumpStoryboardHost]).
Future<EditorSessionManager> _openStoryboard(WidgetTester tester) =>
    pumpStoryboardHost(tester, _project(), surface: const Size(1900, 800));

StoryboardPanel _panel(WidgetTester tester) =>
    tester.widget<StoryboardPanel>(find.byType(StoryboardPanel));

Cut _cutById(WidgetTester tester, String id) => _panel(
  tester,
).project.tracks.single.cuts.firstWhere((cut) => cut.id == CutId(id));

/// A cut's rider's stored blocks, as `start: length` in its own frames.
Map<int, int> _riderBlocks(WidgetTester tester, String cut) => {
  for (final entry
      in _cutById(tester, cut).layers
          .firstWhere((layer) => layer.id == LayerId('$cut-over'))
          .timeline
          .entries)
    if (!entry.value.ghost) entry.key: entry.value.length!,
};

Offset _gripCenter(WidgetTester tester, String id) =>
    timelineRowChromeCenter(tester, _riderRow, id, prefix: 'storyboard');

/// Presses the rider row's grip [id] and moves it [frames] whole frames —
/// in two steps, so the drag clears the slop before the delta lands.
Future<TestGesture> _holdGrip(
  WidgetTester tester,
  String id,
  int frames,
) async {
  final gesture = await tester.startGesture(
    _gripCenter(tester, id),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  final step = frames * _panel(tester).pixelsPerFrame / 2;
  await gesture.moveBy(Offset(step, 0));
  await tester.pump();
  await gesture.moveBy(Offset(step, 0));
  await tester.pump();
  return gesture;
}

Future<void> _dragGrip(WidgetTester tester, String id, int frames) async {
  final gesture = await _holdGrip(tester, id, frames);
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  // 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
  // 그림교체라던가 가능하게 … 통일」 — a sweep from the conte up onto the row
  // synced on it is one band over both, the session's, as on the timeline.
  testWidgets('🎯a sweep on the panels from the conte up onto its synced row '
      'selects both rows (H75)', (tester) async {
    final s = await _openStoryboard(tester);
    final conteRow = conteRowRect(tester, _trackId.value);
    final riderRow = conteRowRect(tester, _riderRow);
    final ppf = _panel(tester).pixelsPerFrame;
    // Cut 2 covers [10,20): its rider is the synced one.
    final gesture = await tester.startGesture(
      Offset(conteRow.left + 12 * ppf + ppf / 2, conteRow.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset(4 * ppf, 0));
    await tester.pump();
    await gesture.moveBy(Offset(0, riderRow.center.dy - conteRow.center.dy));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final held = conteLayersInTheBand(s);
    expect(held, contains(const LayerId('cut-2-conte')));
    expect(
      held,
      contains(const LayerId('cut-2-over')),
      reason: 'the hand ended on the synced row',
    );
  });

  // 🗣️H75 (유저 2026-11-27): 「그림교체라던가 잘라내기나 … 행 간
  // 선택이라던가. 다 콘티 레이어에서도 사용가능하게」 — the rows a hand on
  // the panels crosses are the rows the rail draws: a row's lanes twirled
  // open under it are its own, as a lane is its layer's on the timeline.
  // 🗣️I-73-cross-cut-sweep (유저 2026-12-01): 「컷안의 여러콘티행선택은
  // 로컬에선 되는데 콘티패널에선 안되. 난 오늘자 19시빌드야」 — what the
  // hand selected is what the panels show: the band on every row it covers.
  //
  // Cut 1's conte and the row riding it both held by the track's band, and
  // ONE band over both — as the timeline lays one over the rows a selection
  // covers — at the frames selected (cut 1 stands at the track's frame 0).
  void bothRowsWearTheBand(WidgetTester tester, EditorSessionManager s) {
    final conteRow = conteRowRect(tester, _trackId.value);
    final riderRow = conteRowRect(tester, _riderRow);
    final ppf = _panel(tester).pixelsPerFrame;
    expect(
      conteLayersInTheBand(s),
      {const LayerId('cut-1-conte'), const LayerId('cut-1-over')},
      reason: 'both rows selected',
    );
    final selection = s.trackFrameRangeSelection.value!;
    final banded = find.byKey(
      const ValueKey<String>('storyboard-frame-range-selection'),
    );
    final bands = [
      for (var at = 0; at < banded.evaluate().length; at += 1)
        tester.getRect(banded.at(at)),
    ];
    expect(bands, hasLength(1));
    final band = bands.single;
    for (final (row, rect) in [('conte', conteRow), ('rider', riderRow)]) {
      expect(
        band.top <= rect.top + 1 && band.bottom >= rect.bottom - 1,
        isTrue,
        reason: 'the band runs over the $row row: $band over $rect',
      );
    }
    expect(
      band.left,
      moreOrLessEquals(conteRow.left + selection.startFrame * ppf, epsilon: 1),
    );
    expect(
      band.width,
      moreOrLessEquals(
        (selection.endFrameExclusive - selection.startFrame) * ppf,
        epsilon: 1,
      ),
    );
  }

  for (final (name, fromRider) in [('up', false), ('down', true)]) {
    testWidgets('🎯a sweep on the panels $name between the conte and the row '
        'riding it lays the band on both rows', (tester) async {
      final s = await _openStoryboard(tester);
      final conteRow = conteRowRect(tester, _trackId.value);
      final riderRow = conteRowRect(tester, _riderRow);
      final ppf = _panel(tester).pixelsPerFrame;
      final (from, to) = fromRider
          ? (riderRow, conteRow)
          : (conteRow, riderRow);
      final gesture = await tester.startGesture(
        Offset(from.left + 1 * ppf + ppf / 2, from.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(Offset(3 * ppf, 0));
      await tester.pump();
      await gesture.moveBy(Offset(0, to.center.dy - from.center.dy));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      bothRowsWearTheBand(tester, s);
    });
  }

  // 🗣️I-182 (유저 2026-11-30): 「쉬프트 누른채로 대상 … 선택하면 현재랑
  // 대상이랑 범위선택하는기능. 이는 범위선택가능한 곳 모두」.
  for (final (name, standOnRider) in [('rider', false), ('conte', true)]) {
    testWidgets('🎯standing on one of the two rows, a Shift press on the '
        '$name selects from where it stood to there, over both', (
      tester,
    ) async {
      final s = await _openStoryboard(tester);
      final conteRow = conteRowRect(tester, _trackId.value);
      final riderRow = conteRowRect(tester, _riderRow);
      final ppf = _panel(tester).pixelsPerFrame;
      final (stood, pressed) = standOnRider
          ? (riderRow, conteRow)
          : (conteRow, riderRow);
      Future<void> click(Rect row, int frame) async {
        final mouse = await tester.startGesture(
          Offset(row.left + frame * ppf + ppf / 2, row.center.dy),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
      }

      await click(stood, 1);
      // Out of the click before's double-tap window.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await click(pressed, 3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      bothRowsWearTheBand(tester, s);
    });
  }

  group('with the riding row\'s lanes twirled open under it', () {
    Future<({EditorSessionManager s, Rect rider, Rect conte})> open(
      WidgetTester tester,
    ) async {
      final s = await _openStoryboard(tester);
      s.layerSwitches.toggleLayerLanes(const LayerId('cut-1-over'));
      await tester.pumpAndSettle();
      final rider = conteRowRect(tester, _riderRow);
      final conte = conteRowRect(tester, _trackId.value);
      expect(
        conte.top - rider.bottom,
        greaterThan(20),
        reason: '⛔전제: a lane between the two rows',
      );
      return (s: s, rider: rider, conte: conte);
    }

    /// A mouse sweep from the riding row's cell [from], [across] frames on
    /// and then [down] pixels, let go.
    Future<void> sweep(
      WidgetTester tester,
      Rect rider, {
      required int from,
      required int across,
      required double down,
    }) async {
      final ppf = _panel(tester).pixelsPerFrame;
      final gesture = await tester.startGesture(
        Offset(rider.left + from * ppf + ppf / 2, rider.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      await gesture.moveBy(Offset(across * ppf, 0));
      await tester.pump();
      await gesture.moveBy(Offset(0, down));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }

    /// Cut 1's two rows, frame ids by frame.
    List<Map<int, FrameId?>> rowsOfCut1(WidgetTester tester) => [
      for (final id in const ['cut-1-over', 'cut-1-conte'])
        {
          for (final entry
              in _cutById(tester, 'cut-1').layers
                  .firstWhere((layer) => layer.id == LayerId(id))
                  .timeline
                  .entries)
            entry.key: entry.value.frameId,
        },
    ];

    testWidgets('a sweep from the riding row down onto its own lane selects '
        'that row alone', (tester) async {
      final (:s, :rider, conte: _) = await open(tester);

      await sweep(tester, rider, from: 1, across: 2, down: rider.height);

      final held = conteLayersInTheBand(s);
      expect(held.contains(const LayerId('cut-1-over')), isTrue);
      expect(
        held.contains(const LayerId('cut-1-conte')),
        isFalse,
        reason: 'the hand is on the riding row\'s own lane',
      );
    });

    testWidgets('a sweep down into the room of the riding row\'s open '
        'graph, past its lanes, still selects that row alone', (tester) async {
      final (:s, rider: _, conte: lanesOpen) = await open(tester);
      await tester.tap(
        find.named(
          'storyboard-lane-group-graph-'
          '${trackConteRowId(_trackId, seat: 1).value}-'
          '${transformGroupHeaderLane.laneId}',
        ),
      );
      await tester.pumpAndSettle();
      final rider = conteRowRect(tester, _riderRow);
      final conte = conteRowRect(tester, _trackId.value);
      expect(
        conte.top,
        greaterThan(lanesOpen.top + 30),
        reason: '⛔전제: the graph stands open under the lanes',
      );

      await sweep(
        tester,
        rider,
        from: 1,
        across: 2,
        down: conte.top - 4 - rider.center.dy,
      );

      final held = conteLayersInTheBand(s);
      expect(held.contains(const LayerId('cut-1-over')), isTrue);
      expect(held.contains(const LayerId('cut-1-conte')), isFalse);
    });

    testWidgets('…and on past its lanes onto the conte, both rows', (
      tester,
    ) async {
      final (:s, :rider, :conte) = await open(tester);

      await sweep(
        tester,
        rider,
        from: 1,
        across: 2,
        down: conte.center.dy - rider.center.dy,
      );

      final held = conteLayersInTheBand(s);
      expect(held.contains(const LayerId('cut-1-over')), isTrue);
      expect(held.contains(const LayerId('cut-1-conte')), isTrue);
    });

    /// The riding row's first block of cut 1, [0,5), selected — swept
    /// inside it, off its edges' grips.
    Future<void> selectTheFirstBlock(
      WidgetTester tester,
      EditorSessionManager s,
      Rect rider,
    ) async {
      await sweep(tester, rider, from: 1, across: 1, down: 0);
      expect(
        conteLayersInTheBand(s).contains(const LayerId('cut-1-over')),
        isTrue,
        reason: '⛔전제',
      );
    }

    testWidgets('a block carried down onto the riding row\'s own lane stays '
        'on that row', (tester) async {
      final (:s, :rider, conte: _) = await open(tester);
      await selectTheFirstBlock(tester, s, rider);
      final before = rowsOfCut1(tester);

      await sweep(tester, rider, from: 2, across: 0, down: rider.height);

      expect(rowsOfCut1(tester), before);
    });

    testWidgets('…and carried on past its lanes onto the conte, it trades '
        'pictures with the panel there', (tester) async {
      final (:s, :rider, :conte) = await open(tester);
      await selectTheFirstBlock(tester, s, rider);

      await sweep(
        tester,
        rider,
        from: 2,
        across: 0,
        down: conte.center.dy - rider.center.dy,
      );

      expect(rowsOfCut1(tester), [
        {0: const FrameId('cut-1-0'), 5: const FrameId('cut-1-over-5')},
        {0: const FrameId('cut-1-over-0'), 5: const FrameId('cut-1-5')},
      ]);
    });
  });

  testWidgets('🚨each block of a row riding the conte hangs its two edges on '
      'that row — none where the row owns no timing', (tester) async {
    await _openStoryboard(tester);

    expect(
      conteRowBlocks(tester, _riderRow),
      // Cut 2's row wears its base's one panel.
      {0: 5, 5: 5, 10: 10, 20: 2, 22: 4},
      reason: 'fixture: the row as the strip draws it',
    );
    expect(
      _riderBlocks(tester, 'cut-2'),
      {0: 3, 3: 7},
      reason: 'fixture: the synced row stores a lane it does not show',
    );
    expect(
      timelineRowChromeIds(tester, _riderRow, prefix: 'storyboard'),
      [
        for (var ordinal = 0; ordinal < 4; ordinal += 1) ...[
          _riderGrip('start', ordinal),
          _riderGrip('end', ordinal),
        ],
      ],
    );
    final row = conteRowRect(tester, _riderRow);
    for (final id in [_riderGrip('start', 0), _riderGrip('start', 2)]) {
      expect(
        row.contains(_gripCenter(tester, id)),
        isTrue,
        reason: '$id stands on the rider\'s row',
      );
    }
    expect(
      timelineRowChromeIds(tester, _trackId.value, prefix: 'storyboard'),
      [
        for (var ordinal = 0; ordinal < 5; ordinal += 1) ...[
          _panelGrip('start', ordinal),
          _panelGrip('end', ordinal),
        ],
      ],
      reason: 'LIVENESS: the conte row\'s own — every panel\'s two',
    );
  });

  testWidgets('🚨a trailing edge is its block\'s comma and a leading edge '
      'trades with the block in front — the cut riding the row\'s end, as '
      'it rides the conte\'s', (tester) async {
    await _openStoryboard(tester);

    await _dragGrip(tester, _riderGrip('end', 0), 2);
    expect(_riderBlocks(tester, 'cut-1'), {0: 7, 7: 5});
    expect(_cutById(tester, 'cut-1').duration, 12);

    await _dragGrip(tester, _riderGrip('start', 1), -1);
    expect(_riderBlocks(tester, 'cut-1'), {0: 6, 6: 6});

    expect(_cutById(tester, 'cut-1').duration, 12);
    expect(
      conteRowBlocks(tester, _trackId.value),
      {0: 5, 5: 7, 12: 10, 22: 3, 25: 3},
      reason: 'the conte\'s last panel holds to the cut\'s end, and the '
          'cuts after it ride on',
    );
  });

  testWidgets('🚨a block of a cut the session is not in is gripped where it '
      'is: the hand shows it, the release writes it, and the session stands '
      'where it stood', (tester) async {
    final session = await _openStoryboard(tester);
    final standing = (
      cut: session.activeCutOrNull?.id,
      frame: session.currentFrameIndex,
    );
    expect(standing.cut, const CutId('cut-1'), reason: 'fixture');

    final gesture = await _holdGrip(tester, _riderGrip('start', 3), -1);

    expect(
      conteRowBlocks(tester, _riderRow),
      {0: 5, 5: 5, 10: 10, 20: 1, 21: 5},
      reason: 'the strip follows the hand',
    );
    expect(
      _riderBlocks(tester, 'cut-3'),
      {0: 2, 2: 4},
      reason: 'and nothing is written while it is held',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(_riderBlocks(tester, 'cut-3'), {0: 1, 1: 5});
    expect(_cutById(tester, 'cut-3').duration, 6);
    expect(
      (cut: session.activeCutOrNull?.id, frame: session.currentFrameIndex),
      standing,
    );
  });

  group('where the cut cuts a block off', () {
    const ppf = 4.0;

    /// Cuts a [0,24) and b [24,48), an O.L over [18,30) between them: six
    /// frames of it are b's margin, so b's conte begins at its own frame 6
    /// and the strip shows its rows from there. Cut b's rider holds [0,7) —
    /// cut off at the START, one frame of it showing — [14,18), whole, and
    /// [29,35) — cut off at the END, one frame showing: a file that arrives
    /// so, which the write leaves as it is rather than lose a block
    /// (`cutWithCoveringStoryboardRow` REFUSES), though no edit makes it now
    /// (F-650). Cut a's rider tiles its cut.
    ///
    /// At four pixels a frame a grip is wider than a frame.
    Future<EditorSessionManager> open(WidgetTester tester) async {
      Cut cut(String id, Map<int, int> rider) => Cut(
        id: CutId(id),
        name: id,
        duration: 24,
        canvasSize: const CanvasSize(width: 640, height: 360),
        layers: [_conte(id, {0: 12, 12: 12}), _rider(id, rider)],
      );
      final session = await pumpStoryboardHost(
        tester,
        Project(
          id: const ProjectId('ol-riders'),
          name: 'O.L riders',
          createdAt: DateTime.utc(2026, 10, 8),
          tracks: [
            Track(
              id: _trackId,
              name: 'Video',
              cuts: [
                cut('a', {0: 24}),
                cut('b', {0: 7, 14: 4, 29: 6}),
              ],
            ),
          ],
        ),
        surface: const Size(1400, 760),
        pixelsPerFrame: ppf,
      );
      session.transitions.updateTransitionInstructions({
        18: const InstructionEvent(instructionId: 'ol', length: 12),
      });
      await tester.pumpAndSettle();
      return session;
    }

    Cut cutB(EditorSessionManager session) =>
        session.repository.requireProject().tracks.single.cuts.last;

    testWidgets('🚨a block the cut\'s START cuts off shows from the cut\'s '
        'first frame, and hangs no leading grip', (tester) async {
      final session = await open(tester);
      expect(
        storyboardConteStart(storyboardLayerForCut(cutB(session))!.timeline),
        6,
        reason: 'fixture: b\'s conte begins after its margin',
      );
      expect(
        {
          for (final MapEntry(key: start, value: block)
              in conteRowAtSeat(cutB(session), 1)!.timeline.entries)
            if (!block.ghost) start: block.length,
        },
        {0: 7, 14: 4, 29: 6},
        reason: 'fixture: the rider keeps its own frames',
      );

      expect(
        conteRowBlocks(tester, _riderRow),
        // a's [0,24); b's [0,7) from the cut's first frame, [14,18) eight
        // frames in, and [29,35) on the cut's last.
        {0: 24, 24: 1, 32: 4, 47: 1},
      );
      expect(
        timelineRowChromeIds(tester, _riderRow, prefix: 'storyboard'),
        [
          _riderGrip('start', 0),
          _riderGrip('end', 0),
          _riderGrip('end', 1),
          _riderGrip('start', 2),
          _riderGrip('end', 2),
          _riderGrip('start', 3),
        ],
      );
    });

    testWidgets('🚨a grip keeps to the stretch its block is DRAWN in: one '
        'frame of a long block showing, the grip is that frame\'s', (
      tester,
    ) async {
      await open(tester);
      final strip = conteRowRect(tester, _riderRow);
      Rect grip(String id) => timelineRowChromeGlobalRect(
        tester,
        _riderRow,
        id,
        prefix: 'storyboard',
      );
      double at(int frame) => strip.left + frame * ppf;

      // [0,7) of cut b shows as the track's frame 24 alone.
      final trailing = grip(_riderGrip('end', 1));
      expect(trailing.left, greaterThanOrEqualTo(at(24) - 0.01));
      expect(trailing.right, closeTo(at(25), 0.01));
      // [29,35) shows as the track's frame 47 alone.
      final leading = grip(_riderGrip('start', 3));
      expect(leading.left, closeTo(at(47), 0.01));
      expect(leading.right, lessThanOrEqualTo(at(48) + 0.01));
      // LIVENESS: a grip on a block with room is wider than a frame here.
      expect(grip(_riderGrip('start', 2)).width, greaterThan(ppf));
    });
  });
}
