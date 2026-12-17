import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// 🗣️a-multi-cut-paste-closes-the-gaps-between-cuts (유저 2026-12-16):
/// 「복수선택은 선택한 그대로. 빈공간도 그대로 하는게 법인데. 프레임블록도
/// 그렇게 작동하고. 만약 이어붙인다면 그게 버그임」.
///
/// Every way a block of cuts is put down — a paste, a linked one, one in
/// another project, a 잘라내기's paste back, a duplicate (F-455) — lays
/// them with the gaps they held between them: the one law
/// (`cutLandingInBlock`).
void main() {
  const v = TrackId('v');

  Cut cut(String name, {int gap = 0}) => Cut(
    id: CutId('cut-$name'),
    name: name,
    duration: 4,
    leadingGapFrames: gap,
    canvasSize: const CanvasSize(width: 32, height: 32),
    layers: [Layer(id: LayerId('cut-$name-a'), name: 'A', frames: const [])],
  );

  /// 10 at 0, 11 at 7, 12 at 13, 13 at 22 — four frames each.
  Project spaced() => Project(
    id: const ProjectId('spaced-cuts'),
    name: 'Cuts',
    createdAt: DateTime.utc(2026, 12, 16),
    tracks: [
      Track(
        id: v,
        name: 'V',
        cuts: [
          cut('10'),
          cut('11', gap: 3),
          cut('12', gap: 2),
          cut('13', gap: 5),
        ],
      ),
    ],
  );

  EditorSessionManager session({AppClipboard? board}) {
    final s = EditorSessionManager(
      initialProject: spaced(),
      appClipboard: board,
    );
    addTearDown(s.dispose);
    return s;
  }

  List<Cut> cutsOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single.cuts;

  /// The gaps in front of the cuts from [from] on, [count] of them.
  List<int> gapsFrom(EditorSessionManager s, int from, int count) => [
    for (final cut in cutsOf(s).skip(from).take(count)) cut.leadingGapFrames,
  ];

  /// Standing on the V row with the band over 10 11 12 up.
  StoryboardToolbarPanelContext bandOver10To12(EditorSessionManager s) {
    s.selectGlobalFrame(1);
    s.selectTrackRow(v);
    s.updateStoryboardCutSelectionByFrame(
      anchorGlobalFrame: 1,
      headGlobalFrame: 15,
    );
    expect(
      s.storyboardRows.storyboardSelectedCutIds,
      [const CutId('cut-10'), const CutId('cut-11'), const CutId('cut-12')],
      reason: '⛔전제',
    );
    return StoryboardToolbarPanelContext(s);
  }

  test('🚨a pasted band keeps the gaps between its cuts — after the band, '
      'its first with none', () {
    final s = session();
    final pill = bandOver10To12(s);
    pill.copyFrame();
    pill.pasteIndependentFrame();

    expect([for (final cut in cutsOf(s)) cut.name], [
      '10',
      '11',
      '12',
      '10 Copy',
      '11 Copy',
      '12 Copy',
      '13',
    ]);
    expect(gapsFrom(s, 3, 3), [0, 3, 2]);
  });

  test('pasted into a gap, the first walks into it and the rest keep '
      'theirs', () {
    final s = session();
    bandOver10To12(s).copyFrame();
    s.trackFrameRangeSelection.value = null;
    s.selectGlobalFrame(30);
    s.selectTrackRow(v);
    expect(s.editingSession.gapGlobalFrame, 30, reason: '⛔전제: past 13');

    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    expect(gapsFrom(s, 4, 3), [4, 3, 2], reason: '13 ends at 26');
  });

  test('a linked paste lays its 겸용 cuts the same way', () {
    final s = session();
    final pill = bandOver10To12(s);
    pill.copyFrame();
    pill.pasteLinkedFrame();
    expect(gapsFrom(s, 3, 3), [0, 3, 2]);
  });

  test('a paste in another project lays them the same way', () {
    final board = AppClipboard();
    final there = session(board: board);
    bandOver10To12(there).copyFrame();
    final here = session(board: board);
    final pill = bandOver10To12(here);
    expect(pill.canPasteIndependentFrame, isTrue, reason: '⛔전제');

    pill.pasteIndependentFrame();
    expect(gapsFrom(here, 3, 3), [0, 3, 2]);
  });

  test('a 잘라내기 banks the gaps it lifts, and the paste puts them back', () {
    final s = session();
    bandOver10To12(s).cutRun();
    expect([for (final cut in cutsOf(s)) cut.name], ['13'], reason: '⛔전제');
    s.selectGlobalFrame(cutsOf(s).single.leadingGapFrames);
    s.selectTrackRow(v);

    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    expect(gapsFrom(s, 1, 3), [0, 3, 2]);
  });

  test('a duplicate of the band keeps its gaps too (F-455) — ONE undo', () {
    final s = session();
    bandOver10To12(s);
    final steps = s.historyManager.undoCount;
    s.cutVerbs.duplicateActiveCut();

    expect(gapsFrom(s, 3, 3), [0, 3, 2]);
    expect(s.historyManager.undoCount, steps + 1);
    s.undo();
    expect(gapsFrom(s, 0, 4), [0, 3, 2, 5]);
  });

  // 🗣️-Q1 (유저 2026-12-16 → 「양 끝도 싣는다」): a band begun or ended
  // between cuts carries its empty ends, as a frame band's clip does.
  group('a band\'s empty ends go down with its cuts', () {
    /// Standing on the V row with a band from [from] to 19 up over 11 and
    /// 12 — ended three frames past 12, in the gap before 13.
    StoryboardToolbarPanelContext bandOver11And12(
      EditorSessionManager s, {
      int from = 5,
    }) {
      s.selectGlobalFrame(from);
      s.selectTrackRow(v);
      s.updateStoryboardCutSelectionByFrame(
        anchorGlobalFrame: from,
        headGlobalFrame: 19,
      );
      expect(
        s.storyboardRows.storyboardSelectedCutIds,
        [const CutId('cut-11'), const CutId('cut-12')],
        reason: '⛔전제',
      );
      return StoryboardToolbarPanelContext(s);
    }

    test('🚨begun two frames before 11 and ended three past 12, the paste '
        'lands its first two further in and keeps three clear behind', () {
      final s = session();
      final pill = bandOver11And12(s);
      expect(s.storyboardRows.storyboardBandEdges, (before: 2, after: 3));
      pill.copyFrame();
      pill.pasteIndependentFrame();

      expect([for (final cut in cutsOf(s)) cut.name], [
        '10',
        '11',
        '12',
        '11 Copy',
        '12 Copy',
        '13',
      ]);
      expect(gapsFrom(s, 3, 3), [2, 2, 3]);
    });

    // A sweep on the cut row stretches an end inside a cut to the cut's
    // edge; a range any other writer left there takes that cut whole as
    // well (`cutsIn`), and an empty end it does not have.
    test('a range whose ends fall inside cuts carries no empty end', () {
      final s = session();
      s.trackFrameRangeSelection.value = const TrackFrameRangeSelection(
        trackId: v,
        anchorRow: TrackRowAddress(v),
        startFrame: 8,
        endFrameExclusive: 15,
      );
      expect(
        s.storyboardRows.storyboardSelectedCutIds,
        [const CutId('cut-11'), const CutId('cut-12')],
        reason: '⛔전제',
      );
      expect(s.storyboardRows.storyboardBandEdges, (before: 0, after: 0));
    });

    test('an end begun inside a cut takes the cut whole, and no more', () {
      final s = session();
      final pill = bandOver11And12(s, from: 8);
      expect(s.storyboardRows.storyboardBandEdges, (before: 0, after: 3));
      pill.copyFrame();
      pill.pasteIndependentFrame();
      expect(gapsFrom(s, 3, 3), [0, 2, 3]);
    });

    test('a linked paste lays them the same way', () {
      final s = session();
      final pill = bandOver11And12(s);
      pill.copyFrame();
      pill.pasteLinkedFrame();
      expect(gapsFrom(s, 3, 3), [2, 2, 3]);
    });

    test('a linked paste into another timeline — its 동기컷 — lays them the '
        'same way', () {
      final s = session();
      bandOver11And12(s).copyFrame();
      s.timelineVerbs.addTimeline();
      s.cutVerbs.createCut();
      expect(cutsOf(s), hasLength(2), reason: '⛔전제: a cut to push');
      s.clearFrameRangeSelection();
      s.selectGlobalFrame(1);
      s.selectTrackRow(s.repository.requireProject().tracks.single.id);

      StoryboardToolbarPanelContext(s).pasteLinkedFrame();
      expect(cutsOf(s), hasLength(4), reason: '⛔전제: both put down');
      expect(gapsFrom(s, 1, 3), [2, 2, 3]);
    });

    test('a duplicate carries them too, stood in the gap the band began in '
        '— ONE undo', () {
      final s = session();
      final pill = bandOver11And12(s);
      expect(s.activeCutOrNull, isNull, reason: '⛔전제: stood in the gap');
      expect(pill.canDuplicate, isTrue);
      final steps = s.historyManager.undoCount;
      pill.duplicate();

      expect(gapsFrom(s, 3, 3), [2, 2, 3]);
      expect(s.historyManager.undoCount, steps + 1);
      s.undo();
      expect(gapsFrom(s, 0, 4), [0, 3, 2, 5]);
    });

    test('a 잘라내기 pasted back where its band began stands as it did', () {
      final s = session();
      bandOver11And12(s).cutRun();
      expect([for (final cut in cutsOf(s)) cut.name], ['10', '13']);
      s.trackFrameRangeSelection.value = null;
      s.selectGlobalFrame(5);
      s.selectTrackRow(v);

      StoryboardToolbarPanelContext(s).pasteIndependentFrame();
      expect(gapsFrom(s, 0, 4), [0, 3, 2, 5]);
    });
  });
}
