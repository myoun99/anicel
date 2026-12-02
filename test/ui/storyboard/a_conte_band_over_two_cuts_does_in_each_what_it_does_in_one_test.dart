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
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/storyboard_host.dart';
import '../storyboard_conte_row_probe.dart';

/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위작동하게
/// 한다는거 싹 다 가능하게 … 진짜 일반 어태치행이랑 가까워지도록」) — a band
/// over two cuts' conte rows is one band, and a button pressed on it does in
/// each cut exactly what it does on a band over that cut's part alone: the
/// buttons ask the band's blocks wherever they live.
const _track = TrackId('pair');
const _riderRow = 'pair-conte+1';

Layer _row(
  String id,
  Map<int, int> blocks, {
  LayerId? ridesOn,
}) => Layer(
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

Cut _cut(String id, Map<int, int> rider) => Cut(
  id: CutId(id),
  name: id,
  duration: 8,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    _row('$id-conte', {0: 4, 4: 4}),
    _row('$id-over', rider, ridesOn: LayerId('$id-conte')),
  ],
);

/// Two cuts of eight frames, each two panels of four; the free row over
/// the conte holds [1,3) [4,7) in cut one and [0,4) in cut two — no block
/// starts where a sweep presses (a press on a block's first frame takes its
/// lead edge).
Project _project() => Project(
  id: const ProjectId('pair-project'),
  name: 'Pair',
  createdAt: DateTime.utc(2026, 12, 2),
  tracks: [
    Track(
      id: _track,
      name: 'Video',
      cuts: [
        _cut('one', {1: 2, 4: 3}),
        _cut('two', {0: 4}),
      ],
    ),
  ],
);

/// Every cut as `{length, row: {start: what stands there}}` — maps all the
/// way down, which [equals] compares by content (a record compares its maps
/// by identity). What stands at a start is its length, an `x` before it
/// where the cell is empty, and the marks it wears after it.
Map<String, Map<String, Object>> _state(Project project) => {
  for (final cut in project.tracks.single.cuts)
    cut.id.value: {
      'length': cut.duration,
      for (final layer in cut.layers)
        layer.id.value: {
          for (final MapEntry(:key, :value) in layer.timeline.entries)
            if (!value.ghost)
              key:
                  '${value.isDrawing ? '' : 'x'}${value.length ?? 1}'
                  '${value.breakdownMarks.isEmpty ? '' : ' ${value.breakdownMarks}'}',
        },
    },
};

/// Which rows a band sweeps.
enum _Rows { conte, rider, both }

void main() {
  double ppf(WidgetTester tester) =>
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).pixelsPerFrame;

  /// Where cut [cut] starts on the track now.
  int startOf(EditorSessionManager session, String cut) => session
      .projectSettings
      .axisForTrack(_track)
      .entries
      .firstWhere((entry) => entry.cut.id == CutId(cut))
      .startFrame;

  /// A mouse sweep from the track's frame [from] to [to] — inclusive — on
  /// the conte row, the row riding it, or down from the one onto the other.
  Future<void> sweep(WidgetTester tester, int from, int to, _Rows rows) async {
    final conte = conteRowRect(tester, _track.value);
    final rider = conteRowRect(tester, _riderRow);
    final first = rows == _Rows.rider ? rider : conte;
    final gesture = await tester.startGesture(
      Offset(first.left + (from + 0.5) * ppf(tester), first.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveBy(Offset((to - from) * ppf(tester), 0));
    await tester.pump();
    if (rows == _Rows.both) {
      await gesture.moveBy(Offset(0, rider.center.dy - conte.center.dy));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// A mouse press on the conte row at the track's frame [frame], let go
  /// where it went down: it stands there, and lets a band go.
  Future<void> press(WidgetTester tester, int frame) async {
    final conte = conteRowRect(tester, _track.value);
    final gesture = await tester.startGesture(
      Offset(conte.left + (frame + 0.5) * ppf(tester), conte.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Set<LayerId> held(_Rows rows, List<String> cuts) => {
    for (final cut in cuts) ...[
      if (rows != _Rows.rider) LayerId('$cut-conte'),
      if (rows != _Rows.conte) LayerId('$cut-over'),
    ],
  };

  // Each press as the storyboard's toolbar makes it, and the rows a band
  // of it does something on: an X makes an empty cell, which the conte —
  // a covering row — has none of (F-107).
  final verbs =
      <String, (void Function(EditorSessionManager), List<_Rows>)>{
        'a comma of six': (
          (s) => s.edgeDrag.setCommaForStoryboardCursor(6),
          _Rows.values,
        ),
        'delete': ((s) => s.cells.deleteCellAtCurrentFrame(), _Rows.values),
        'an X': (
          (s) => StoryboardToolbarPanelContext(s).blankExposure(),
          const [_Rows.rider, _Rows.both],
        ),
        'the ○': (
          (s) => StoryboardToolbarPanelContext(
            s,
          ).toggleMark(InbetweenMark.one),
          _Rows.values,
        ),
        'a ○ every two': (
          (s) => StoryboardToolbarPanelContext(
            s,
          ).markEvery(2, InbetweenMark.one),
          _Rows.values,
        ),
        '잘라내기': (
          (s) => StoryboardToolbarPanelContext(s).cutRun(),
          _Rows.values,
        ),
        // A band's ＋ fills the gaps it holds (UI-R25 #3), which the conte —
        // a covering row — has none of.
        '＋': (
          (s) => StoryboardToolbarPanelContext(s).createInstance(),
          const [_Rows.rider, _Rows.both],
        ),
      };

  for (final MapEntry(key: name, value: (verb, rowsItActsOn))
      in verbs.entries) {
    for (final rows in rowsItActsOn) {
      testWidgets('$name on a band over two cuts of the ${rows.name} row(s): '
          'in each cut what it does on a band over that cut\'s part alone', (
        tester,
      ) async {
        // Each cut's part alone: cut one's [5,8), then cut two's [0,3),
        // wherever cut two stands by then.
        final alone = await pumpStoryboardHost(
          tester,
          _project(),
          surface: const Size(1900, 800),
        );
        await sweep(tester, 5, 7, rows);
        expect(
          conteLayersInTheBand(alone),
          held(rows, ['one']),
          reason: '⛔전제',
        );
        verb(alone);
        await tester.pumpAndSettle();
        // Swept from its end: a press on a block's first frame takes its
        // lead edge.
        final two = startOf(alone, 'two');
        await sweep(tester, two + 2, two, rows);
        expect(
          conteLayersInTheBand(alone),
          held(rows, ['two']),
          reason: '⛔전제',
        );
        verb(alone);
        await tester.pumpAndSettle();
        final expected = _state(alone.repository.requireProject());
        expect(
          expected,
          isNot(_state(_project())),
          reason: '⛔전제: the verb did something',
        );

        final band = await pumpStoryboardHost(
          tester,
          _project(),
          surface: const Size(1900, 800),
        );
        await sweep(tester, 5, 10, rows);
        expect(
          conteLayersInTheBand(band),
          held(rows, ['one', 'two']),
          reason: '⛔전제',
        );
        verb(band);
        await tester.pumpAndSettle();

        expect(_state(band.repository.requireProject()), expected);
      });
    }
  }

  /// MERGE as the pill presses it, its pictures left out: the rows it
  /// makes are what is read here.
  void merge(EditorSessionManager s) =>
      s.layerMerging.landBlocks(s.layerMerging.planOfBand());

  // 🗣️I-78-Q21 (유저 2026-10-30: 「콘티 행도 블록 병합된다 — 그 컷의 그
  // 행만」) — and so on a band over two cuts' conte, each cut's in that
  // cut, whichever cut the sweep began in.
  testWidgets('🎯MERGE on a band over two cuts of the conte: in each cut '
      'what it does on a band over that cut\'s part alone — swept from '
      'either cut', (tester) async {
    final alone = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    await sweep(tester, 1, 6, _Rows.conte);
    expect(
      conteLayersInTheBand(alone),
      held(_Rows.conte, ['one']),
      reason: '⛔전제',
    );
    merge(alone);
    await tester.pumpAndSettle();
    final aloneTwo = startOf(alone, 'two');
    await sweep(tester, aloneTwo + 6, aloneTwo + 1, _Rows.conte);
    expect(
      conteLayersInTheBand(alone),
      held(_Rows.conte, ['two']),
      reason: '⛔전제',
    );
    merge(alone);
    await tester.pumpAndSettle();
    final expected = _state(alone.repository.requireProject());
    for (final cut in ['one', 'two']) {
      expect(
        expected[cut],
        isNot(_state(_project())[cut]),
        reason: '⛔전제: cut $cut merged',
      );
    }

    for (final from in ['one', 'two']) {
      final band = await pumpStoryboardHost(
        tester,
        _project(),
        surface: const Size(1900, 800),
      );
      final two = startOf(band, 'two');
      await (from == 'one'
          ? sweep(tester, 1, two + 6, _Rows.conte)
          : sweep(tester, two + 6, 1, _Rows.conte));
      expect(
        conteLayersInTheBand(band),
        held(_Rows.conte, ['one', 'two']),
        reason: '⛔전제',
      );
      expect(
        band.activeCutOrNull?.id,
        CutId(from),
        reason: '⛔전제: the playhead in the cut the sweep began in',
      );
      merge(band);
      await tester.pumpAndSettle();

      expect(
        _state(band.repository.requireProject()),
        expected,
        reason: 'swept from cut $from',
      );
    }
  });

  testWidgets('a comma running a block on past its cut\'s end leaves the band '
      'over the line as far as the cut shows it — not over the next cut\'s '
      'blocks', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    await sweep(tester, 5, 7, _Rows.rider);
    expect(
      conteLayersInTheBand(session),
      {const LayerId('one-over')},
      reason: '⛔전제',
    );

    session.edgeDrag.setCommaForStoryboardCursor(6);
    await tester.pumpAndSettle();

    final cutOne = session.repository.requireProject().tracks.single.cuts.first;
    expect(cutOne.duration, 8, reason: '⛔전제: a free row moves no cut end');
    expect(
      cutOne.layers.last.timeline[4]?.length,
      6,
      reason: '⛔전제: the block runs on past the cut\'s end',
    );
    final band = session.trackFrameRangeSelection.value!;
    expect(band.endFrameExclusive, startOf(session, 'two'));
    expect(
      conteLayersInTheBand(session),
      {const LayerId('one-over')},
      reason: 'the band holds no block of the next cut',
    );
  });

  /// The band swept from [from] to [to] on the conte row copied, then
  /// pasted standing in cut one's second panel, the band let go.
  Future<EditorSessionManager> copiedAndPasted(
    WidgetTester tester,
    int from,
    int to,
  ) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    await sweep(tester, from, to, _Rows.conte);
    final copied = StoryboardToolbarPanelContext(session);
    expect(copied.canCopyFrame, isTrue, reason: 'LIVENESS: the copy is lit');
    copied.copyFrame();
    await press(tester, 6);
    expect(session.trackFrameRangeSelection.value, isNull, reason: '⛔전제');
    final pasted = StoryboardToolbarPanelContext(session);
    expect(pasted.canPasteIndependentFrame, isTrue, reason: 'LIVENESS');
    pasted.pasteIndependentFrame();
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('a copy of a band over two cuts of the conte takes the line as '
      'it shows — cut one\'s cells of it, then cut two\'s', (tester) async {
    // Cut one's part of the line alone: its second panel, a band [4,8).
    final alone = _state(
      (await copiedAndPasted(tester, 5, 7)).repository.requireProject(),
    )['one']!;
    expect(alone, isNot(_state(_project())['one']), reason: '⛔전제: it pasted');

    final session = await copiedAndPasted(tester, 5, 10);

    // A conte band holds whole panels: cut one's second, cut two's first.
    final state = _state(session.repository.requireProject());
    final conte = alone['one-conte']! as Map<int, String>;
    expect(
      state['one']!['one-conte'],
      {...conte, conte.keys.last + 4: '4'},
      reason: 'cut one\'s cells of the line pasted as they paste alone, '
          'then cut two\'s four after them',
    );
    expect(
      state['one']!['length'],
      (alone['length']! as int) + 4,
      reason: 'the cut follows its conte',
    );
    expect(state['two'], _state(_project())['two'], reason: 'cut two as it was');
  });

  testWidgets('a paste over a band on one cut\'s part of the line — the '
      'next cut\'s — replaces it there', (tester) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    // Cut one's whole conte: eight cells, so the four they replace show.
    await sweep(tester, 1, 6, _Rows.conte);
    final copied = session.trackFrameRangeSelection.value;
    expect(
      (copied?.startFrame, copied?.endFrameExclusive),
      (0, 8),
      reason: '⛔전제',
    );
    StoryboardToolbarPanelContext(session).copyFrame();
    final two = startOf(session, 'two');
    await sweep(tester, two + 2, two, _Rows.conte);
    expect(
      conteLayersInTheBand(session),
      held(_Rows.conte, ['two']),
      reason: '⛔전제',
    );
    final pasted = StoryboardToolbarPanelContext(session);
    expect(pasted.canPasteIndependentFrame, isTrue, reason: 'LIVENESS');
    pasted.pasteIndependentFrame();
    await tester.pumpAndSettle();

    final state = _state(session.repository.requireProject());
    expect(
      state['two']!['two-conte'],
      {0: '4', 4: '4', 8: '4'},
      reason: 'the panel swept, replaced by the two copied',
    );
    expect(state['two']!['length'], 12);
    expect(state['one'], _state(_project())['one'], reason: 'cut one as it was');
  });

  // 🗣️CLAUDE.md 절대명령 2 — the band answers wherever the playhead
  // stands: a press on the panels stands on the ROW, and the band holds
  // the row in the cut it reaches as a cut's band holds its row wherever
  // the playhead is along it. 🧪Measured 2026-12-02: with the playhead put
  // back in cut one by the ruler, the band stayed lit and copy, cut and
  // both pastes went dark.

  /// A hand on the ruler at the track's frame [frame]: the playhead goes
  /// there, and the band stays.
  Future<void> seek(WidgetTester tester, int frame) async {
    final ruler = tester.getRect(
      find.byKey(const ValueKey<String>('storyboard-frame-ruler')),
    );
    final conte = conteRowRect(tester, _track.value);
    final gesture = await tester.startGesture(
      Offset(conte.left + (frame + 0.5) * ppf(tester), ruler.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// Every button of the panels' pill, as it reads.
  Map<String, Object> pill(EditorSessionManager session) {
    final panel = StoryboardToolbarPanelContext(session);
    return {
      'cut': panel.canCutRun,
      'copy': panel.canCopyFrame,
      'paste': panel.canPasteIndependentFrame,
      'paste linked': panel.canPasteLinkedFrame,
      'delete': panel.deleteSubject,
      'X': panel.canBlankExposure,
      'mark': panel.canToggleMark,
      'mark every': panel.canMarkEvery,
      'comma': panel.canSetComma,
      'rename': panel.canEditInstance,
      'duplicate': panel.canDuplicate,
      'new instance': panel.canCreateInstance,
      'unlink': panel.canUnlink,
      'merge': panel.mergeSubject,
      'auto name': panel.canAutoName,
    };
  }

  /// Cut one's first panel copied, then a band swept over cut two's two
  /// panels — and, [elsewhere], the playhead put in cut one by the ruler.
  Future<EditorSessionManager> bandOnCutTwo(
    WidgetTester tester, {
    required bool elsewhere,
  }) async {
    final session = await pumpStoryboardHost(
      tester,
      _project(),
      surface: const Size(1900, 800),
    );
    await sweep(tester, 1, 2, _Rows.conte);
    StoryboardToolbarPanelContext(session).copyFrame();
    final two = startOf(session, 'two');
    await sweep(tester, two + 1, two + 6, _Rows.conte);
    expect(
      conteLayersInTheBand(session),
      held(_Rows.conte, ['two']),
      reason: '⛔전제: a band on cut two\'s panels',
    );
    if (elsewhere) {
      await seek(tester, 2);
      expect(
        session.activeCutOrNull?.id,
        const CutId('one'),
        reason: '⛔전제: the playhead in cut one',
      );
      expect(
        conteLayersInTheBand(session),
        held(_Rows.conte, ['two']),
        reason: '⛔전제: the band stays',
      );
    }
    return session;
  }

  testWidgets('🎯the pill over a band on cut two\'s panels reads the same '
      'with the playhead put in cut one', (tester) async {
    final there = pill(await bandOnCutTwo(tester, elsewhere: false));
    expect(there['paste'], isTrue, reason: 'LIVENESS');
    expect(pill(await bandOnCutTwo(tester, elsewhere: true)), there);
  });

  final bandVerbs = <String, void Function(EditorSessionManager)>{
    'a paste': (s) => StoryboardToolbarPanelContext(s).pasteIndependentFrame(),
    '잘라내기': (s) => StoryboardToolbarPanelContext(s).cutRun(),
    'delete': (s) => StoryboardToolbarPanelContext(s).deleteSelectionSubject(),
    'the ○': (s) =>
        StoryboardToolbarPanelContext(s).toggleMark(InbetweenMark.one),
    'MERGE': merge,
  };
  for (final MapEntry(key: name, value: verb) in bandVerbs.entries) {
    testWidgets('🎯$name on a band on cut two\'s panels does the same with '
        'the playhead put in cut one', (tester) async {
      Future<Object> after({required bool elsewhere}) async {
        final session = await bandOnCutTwo(tester, elsewhere: elsewhere);
        verb(session);
        await tester.pumpAndSettle();
        return _state(session.repository.requireProject());
      }

      final there = await after(elsewhere: false);
      expect(
        there,
        isNot(_state(_project())),
        reason: 'LIVENESS: $name did something',
      );
      expect(await after(elsewhere: true), there);
    });
  }
}
