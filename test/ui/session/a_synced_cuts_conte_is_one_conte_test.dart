import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowSubject;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/a_folder_made_by_hand.dart';

/// 🗣️I-150-Q3 (유저 2026-11-03): 「추가로 타임라인까지 완벽동기화된 실질
/// 같은컷 취급」 — a 동기컷's conte is ONE conte: its rows stand in one order
/// under one set of names in both timelines, whichever cut of a track they
/// were moved or named on, and an undo leaves both as they were.
///
/// 저장's random hunt found them apart (2027-01-01, cards
/// a-synced-cut-keeps-another-seat-for-its-conte-rows-in-the-other-timeline
/// and a-synced-cuts-conte-row-takes-another-timelines-head).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Project projectOf(EditorSessionManager s) => s.repository.requireProject();

  List<Cut> cutsOf(EditorSessionManager s, int timeline) => [
    for (final track in projectOf(s).timelines[timeline].tracks) ...track.cuts,
  ];

  /// The rows of [cut]'s conte, its base first.
  List<Layer> conteOf(Cut cut) => [
    for (final row in cut.layers)
      if (row.kind == LayerKind.storyboard) row,
  ];

  List<String> namesOf(Cut cut) => [for (final row in conteOf(cut)) row.name];

  /// What each timeline's contes are: of every cut, its rows from the
  /// bottom up, by id and name.
  List<String> contesOf(EditorSessionManager s) => [
    for (final timeline in projectOf(s).timelines)
      for (final track in timeline.tracks)
        for (final cut in track.cuts)
          '${timeline.number} ${cut.id.value}: '
              '${[for (final row in conteOf(cut)) '${row.id}=${row.name}']}',
  ];

  /// Every cut of a sync holds its conte's linked rows in one order, under
  /// one name each.
  void expectOne(EditorSessionManager s, String when) {
    final registry = projectOf(s).linkRegistry;
    final cuts = {
      for (final track in projectOf(s).tracksOfEveryTimeline)
        for (final cut in track.cuts) cut.id: cut,
    };
    for (final sync in registry.syncs) {
      final held = [for (final id in sync.cuts) ?cuts[id]];
      for (final other in held.skip(1)) {
        List<String> shared(Cut cut, Cut beside) => [
          for (final row in conteOf(cut))
            if (registry.counterpartIn(
                  cutId: cut.id,
                  layerId: row.id,
                  targetCutId: beside.id,
                )
                case final id?)
              '${[row.id.value, id.value]..sort()} ${row.name}',
        ];
        expect(
          shared(held.first, other),
          shared(other, held.first),
          reason: when,
        );
      }
    }
  }

  void standIn(EditorSessionManager s, CutId id) {
    s.trackFrameRangeSelection.value = null;
    s.clearFrameRangeSelection();
    var start = 0;
    for (final cut in projectOf(s).tracks.single.cuts) {
      start += cut.leadingGapFrames;
      if (cut.id == id) {
        break;
      }
      start += cut.duration;
    }
    s.selectGlobalFrame(start);
    expect(s.requireActiveCut.id, id, reason: '⛔전제');
  }

  void attachTo(EditorSessionManager s, CutId id) {
    standIn(s, id);
    s.selectLayer(conteOf(s.requireActiveCut).first.id);
    s.folders.addAttachedLayer(AttachedPlacement.above);
  }

  void copy(EditorSessionManager s, CutId id) {
    standIn(s, id);
    s.selectTrackRow(projectOf(s).tracks.single.id);
    StoryboardToolbarPanelContext(s).copyFrame();
  }

  /// Drags [row] of [cut] to the slot [insertAt] of its stack.
  void drag(EditorSessionManager s, CutId cut, LayerId row, int insertAt) {
    standIn(s, cut);
    s.selectLayer(row);
    final verbs = s.layerRowDragVerbs;
    verbs.beginLayerRowDrag(LayerRowSubject(row));
    verbs.updateLayerRowDrag(s.layers, insertAt);
    verbs.endLayerRowDrag();
  }

  const first = CutId('cut-1');

  /// 콘티 with two rows on it, in a cut of the first timeline and in its
  /// copy beside it, and the cut linked into a second timeline, which stands
  /// open.
  ({EditorSessionManager s, CutId synced, CutId beside}) inTwoTimelines() {
    final s = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(s.dispose);
    attachTo(s, first);
    attachTo(s, first);
    copy(s, first);
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    copy(s, first);
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    final synced = cutsOf(s, 1).last.id;
    copy(s, synced);
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    final beside = cutsOf(s, 1).last.id;
    expect(projectOf(s).linkRegistry.syncs, hasLength(1), reason: '⛔전제');
    expect(
      [for (final cut in cutsOf(s, 0)) conteOf(cut).length],
      [3, 3, 0],
      reason: '⛔전제',
    );
    return (s: s, synced: synced, beside: beside);
  }

  for (final onSynced in [true, false]) {
    test('🚨a row of the conte moved on ${onSynced ? 'the synced cut' : 'a '
        'cut beside it'} moves in the other timeline too, in every cut with a '
        'conte there — and an undo leaves both as they were', () {
      final (:s, :synced, :beside) = inTwoTimelines();
      expectOne(s, '⛔전제');
      final before = contesOf(s);
      final on = onSynced ? synced : beside;
      final cut = cutsOf(s, 1).firstWhere((cut) => cut.id == on);
      final rows = conteOf(cut);
      drag(s, on, rows.last.id, cut.layers.indexOf(rows[1]));

      final after = contesOf(s);
      expect(after, isNot(before), reason: '⛔전제: it moved');
      expectOne(s, 'moved');
      final there = cutsOf(s, 0).take(2).toList();
      expect(namesOf(there[1]), namesOf(there[0]));
      expect(
        conteOf(there[1]).map((row) => row.conteKey),
        conteOf(there[0]).map((row) => row.conteKey),
        reason: 'the track\'s other conte stands in the same seats',
      );

      s.undo();
      expect(contesOf(s), before);
      s.redo();
      expect(contesOf(s), after);

      // What the timeline opened lays is what it holds already.
      s.timelineVerbs.openTimeline(projectOf(s).timelines.first.id);
      expect(contesOf(s), after);
      expectOne(s, 'opened');
    });
  }

  /// How each conte of the first timeline is filed: its rows and the folders
  /// over them, from the bottom up.
  List<String> filedOf(EditorSessionManager s) => [
    for (final cut in cutsOf(s, 0))
      '${cut.id}: ${[
        for (final row in cut.layers)
          if (row.kind == LayerKind.storyboard || row.kind.groupsLayers)
            '${row.id} in ${row.folderId}',
      ]}',
  ];

  /// [inTwoTimelines], the first open, with a row of its conte put in a folder
  /// on the cut beside the synced one — which files the synced one's there,
  /// and not in the other timeline.
  ({EditorSessionManager s, CutId synced}) filedInTheFirst() {
    final (:s, :synced, beside: _) = inTwoTimelines();
    s.timelineVerbs.openTimeline(projectOf(s).timelines.first.id);
    standIn(s, cutsOf(s, 0)[1].id);
    s.selectLayer(conteOf(s.requireActiveCut).last.id);
    groupTheActiveAttachIntoAFolder(s);
    Iterable<Layer> foldersOf(Cut cut) =>
        cut.layers.where((row) => row.kind.groupsLayers);
    for (final cut in cutsOf(s, 0).take(2)) {
      expect(
        conteOf(cut).last.folderId,
        foldersOf(cut).single.id,
        reason: '⛔전제',
      );
    }
    expect(
      foldersOf(cutsOf(s, 1).firstWhere((cut) => cut.id == synced)),
      isEmpty,
      reason: '⛔전제',
    );
    return (s: s, synced: synced);
  }

  // ↩️A cut that had the folder by copy, and not by the structure, kept it —
  // out of the conte's group, filing nothing (2027-01-02, 1.0.1 too).
  test('🎯a folder of the conte taken apart in one cut goes from every cut of '
      'the track, and comes back to each with the undo', () {
    final s = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(s.dispose);
    attachTo(s, first);
    s.selectLayer(conteOf(s.requireActiveCut).last.id);
    final folder = groupTheActiveAttachIntoAFolder(s);
    copy(s, first);
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    final filed = filedOf(s);
    expect(
      [
        for (final cut in cutsOf(s, 0).take(2))
          cut.layers.where((row) => row.kind.groupsLayers).length,
      ],
      [1, 1],
      reason: '⛔전제: each has one of its own',
    );

    standIn(s, first);
    s.folders.dissolveFolder(folder);

    for (final cut in cutsOf(s, 0)) {
      expect(cut.layers.where((row) => row.kind.groupsLayers), isEmpty);
    }
    expect(conteOf(cutsOf(s, 0)[1]), hasLength(2));
    s.undo();
    expect(filedOf(s), filed);
  });

  // ↩️Next to the conte in the cut it was added in, and past the conte's rows
  // in the one whose conte is in a folder: the structure read two rows of it,
  // and gave each cut the other's (2027-01-02, 1.0.1 too).
  for (final side in AttachedPlacement.values) {
    test('🎯a row added next to the conte of one of two linked cuts, which '
        'stands in a folder in the other alone, is one row in each '
        '(${side.name})', () {
      final s = EditorSessionManager(initialProject: conteTrackProject());
      addTearDown(s.dispose);
      standIn(s, first);
      s.selectLayer(conteOf(s.requireActiveCut).first.id);
      s.folders.addAttachedLayer(side);
      copy(s, first);
      StoryboardToolbarPanelContext(s).pasteIndependentFrame();
      final copied = s.requireActiveCut.id;
      s.selectLayer(conteOf(s.requireActiveCut).first.id);
      groupTheActiveRowIntoAFolder(s);
      standIn(s, first);
      s.cutVerbs.convertActiveCutToLinked(copied);
      Cut cutOf(CutId id) => cutsOf(s, 0).firstWhere((cut) => cut.id == id);
      Layer conteIn(CutId id) =>
          conteOf(cutOf(id)).firstWhere((row) => row.attachedToLayerId == null);
      expect(conteIn(first).folderId, isNull, reason: '⛔전제');
      expect(conteIn(copied).folderId, isNotNull, reason: '⛔전제');
      expect(namesOf(cutOf(first)), hasLength(2), reason: '⛔전제');

      s.selectLayer(conteIn(first).id);
      s.folders.addAttachedLayer(side);

      expect(namesOf(cutOf(first)), hasLength(3));
      expect(namesOf(cutOf(copied)), namesOf(cutOf(first)));
      expect(
        conteOf(cutOf(copied)).map((row) => row.folderId).toSet(),
        {conteIn(copied).folderId},
      );
      s.undo();
      expect(namesOf(cutOf(first)), hasLength(2));
      expect(namesOf(cutOf(copied)), namesOf(cutOf(first)));
    });
  }

  // ↩️The cut took the other's rows with the folder each is in THERE: none,
  // so its own timeline's conte took that for a row moved out, and let go of
  // the folder in every cut it has (2027-01-02, 1.0.1 too).
  test('🎯a folder of one timeline\'s conte stands as the synced cut is '
      'worked on in the other', () {
    final (:s, :synced) = filedInTheFirst();
    final filed = filedOf(s);
    s.timelineVerbs.openTimeline(projectOf(s).timelines.last.id);
    standIn(s, synced);
    s
      ..selectLayer(conteOf(s.requireActiveCut).first.id)
      ..selectFrameIndex(1)
      ..createDrawingAtCurrentFrame();
    expect(
      conteOf(cutsOf(s, 0).first).first.timeline,
      contains(1),
      reason: '⛔전제: it is carried',
    );

    expect(filedOf(s), filed);
    s.undo();
    expect(filedOf(s), filed);
  });

  test('🎯…and as the synced cut is deleted in the one and comes back', () {
    final (:s, synced: _) = filedInTheFirst();
    final filed = filedOf(s);
    final before = contesOf(s);
    standIn(s, first);
    s.cutVerbs.deleteActiveCut();
    expect(cutsOf(s, 0), hasLength(2), reason: '⛔전제');

    s.undo();

    expect(filedOf(s), filed);
    expect(contesOf(s), before);
  });

  test('🚨a row added to the synced cut\'s conte is in every conte of the '
      'other timeline, and goes from them with its undo', () {
    final (:s, :synced, beside: _) = inTwoTimelines();
    final before = contesOf(s);
    attachTo(s, synced);

    expect(
      [for (final cut in cutsOf(s, 0)) conteOf(cut).length],
      [4, 4, 0],
    );
    expectOne(s, 'added');
    s.undo();
    expect(contesOf(s), before);
  });

  test('🚨a row the conte gives ANOTHER synced cut, with one added to the '
      'first, is one layer in both timelines too', () {
    final (:s, :synced, beside: _) = inTwoTimelines();
    s.timelineVerbs.openTimeline(projectOf(s).timelines.first.id);
    final second = cutsOf(s, 0)[1].id;
    copy(s, second);
    s.timelineVerbs.openTimeline(projectOf(s).timelines.last.id);
    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    final registry = projectOf(s).linkRegistry;
    final there = registry.syncOf(second)!.cuts.last;
    final before = contesOf(s);

    attachTo(s, synced);
    final given = conteOf(
      cutsOf(s, 0).firstWhere((cut) => cut.id == second),
    );
    final twin = conteOf(
      cutsOf(s, 1).firstWhere((cut) => cut.id == there),
    );
    expect(given, hasLength(4), reason: '⛔전제');
    expect(
      [
        for (final row in given)
          projectOf(s).linkRegistry.counterpartIn(
            cutId: second,
            layerId: row.id,
            targetCutId: there,
          ),
      ],
      [for (final row in twin) row.id],
    );
    expectOne(s, 'given');
    s.undo();
    expect(contesOf(s), before);
  });

  test('🚨a cut linked into a timeline whose conte names its row otherwise '
      'is one cut at once — and the undo gives both their names back', () {
    final s = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(s.dispose);
    attachTo(s, first);
    s.layerVerbs.renameLayer(conteOf(s.requireActiveCut).last.id, 'C');
    expect(namesOf(cutsOf(s, 0).first), ['Conte', 'C'], reason: '⛔전제');
    copy(s, first);
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    final own = cutsOf(s, 1).last;
    standIn(s, own.id);
    s.layerVerbs.renameLayer(conteOf(own).last.id, 'D');
    expect(namesOf(cutsOf(s, 1).last), ['Conte', 'D'], reason: '⛔전제');
    final before = contesOf(s);

    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    expect(projectOf(s).linkRegistry.syncs, hasLength(1), reason: '⛔전제');
    expectOne(s, 'linked in');
    expect(namesOf(cutsOf(s, 1).last), ['Conte', 'D']);
    final linked = contesOf(s);

    s.undo();
    expect(contesOf(s), before);
    s.redo();
    expect(contesOf(s), linked);
  });

  // 검증/서피스 2027-01-02, by hand: what the undo leaves is what each
  // timeline lays as it opens — the track's own structure goes back too.
  for (final synced in ['the first cut', 'its copy beside it']) {
    test('🚨$synced linked into a timeline of other names and labels, and '
        'undone: each timeline opens on the names it had', () {
      final s = EditorSessionManager(initialProject: conteTrackProject());
      addTearDown(s.dispose);
      attachTo(s, first);
      copy(s, first);
      StoryboardToolbarPanelContext(s).pasteIndependentFrame();
      standIn(s, first);
      final rows = conteOf(s.requireActiveCut);
      s.layerVerbs
        ..renameLayer(rows.last.id, 'c')
        ..renameLayer(rows.first.id, 'SB');
      copy(s, cutsOf(s, 0)[synced == 'the first cut' ? 0 : 1].id);
      s.timelineVerbs.addTimeline();
      final there = cutsOf(s, 1).last.id;
      standIn(s, there);
      s.layerStack.giveTheCutAConte();
      attachTo(s, there);
      for (final row in conteOf(s.requireActiveCut)) {
        s.layerMarks.setLayerMark(
          row.id,
          const LayerMark(process: LayerProcess.key),
        );
      }
      List<String> headsOf() => [
        for (final timeline in projectOf(s).timelines)
          for (final track in timeline.tracks)
            for (final cut in track.cuts)
              for (final row in conteOf(cut))
                '${cut.id} ${row.id} ${row.name} ${row.mark}',
      ];
      final before = headsOf();
      expect(
        [for (final cut in cutsOf(s, 0).take(2)) namesOf(cut)],
        [
          ['SB', 'c'],
          ['SB', 'c'],
        ],
        reason: '⛔premise',
      );

      StoryboardToolbarPanelContext(s).pasteLinkedFrame();
      expect(projectOf(s).linkRegistry.syncs, hasLength(1), reason: '⛔premise');
      expect(headsOf(), isNot(before), reason: '⛔premise');
      s.undo();
      expect(headsOf(), before);
      for (final timeline in projectOf(s).timelines) {
        s.timelineVerbs.openTimeline(timeline.id);
        expect(headsOf(), before, reason: '${timeline.number} opened');
      }
    });
  }

  test('🚨a name given to a conte\'s row reaches a third timeline, whose cut is '
      'one with another cut of the second, and a fourth by another of the '
      'third', () {
    final (:s, synced: _, :beside) = inTwoTimelines();
    copy(s, beside);
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    copy(s, cutsOf(s, 2).last.id);
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    copy(s, cutsOf(s, 2).last.id);
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    expect(projectOf(s).linkRegistry.syncs, hasLength(3), reason: '⛔전제');
    s.timelineVerbs.openTimeline(projectOf(s).timelines.first.id);
    final before = contesOf(s);

    standIn(s, first);
    s.layerVerbs.renameLayer(conteOf(s.requireActiveCut).last.id, 'N');
    expect(
      [for (final at in [2, 3]) namesOf(cutsOf(s, at).last).last],
      ['N', 'N'],
    );
    expectOne(s, 'named');
    final after = contesOf(s);
    s.undo();
    expect(contesOf(s), before);
    s.redo();
    expect(contesOf(s), after);
    for (final timeline in projectOf(s).timelines) {
      s.timelineVerbs.openTimeline(timeline.id);
      expect(contesOf(s), after, reason: 'opened');
    }

    // In ONE write too: a name given by the verb is written cut by cut, and
    // each write takes it a timeline further.
    s.timelineVerbs.openTimeline(projectOf(s).timelines.first.id);
    s.repository.updateLayer(
      layerId: conteOf(cutsOf(s, 0).first).last.id,
      update: (row) => row.copyWith(name: 'O'),
    );
    expect(
      [for (final at in [0, 1, 2, 3]) namesOf(cutsOf(s, at).last).lastOrNull],
      [null, 'O', 'O', 'O'],
    );
  });

  test('a cut linked into a timeline whose conte has a row more is given it '
      'there, empty, and the cut it is one with is not: the row is that '
      'timeline\'s own (`syncedCopy`)', () {
    final s = EditorSessionManager(initialProject: conteTrackProject());
    addTearDown(s.dispose);
    attachTo(s, first);
    copy(s, first);
    s.timelineVerbs.addTimeline();
    StoryboardToolbarPanelContext(s).pasteIndependentFrame();
    attachTo(s, cutsOf(s, 1).last.id);
    List<int> counts(int timeline) => [
      for (final cut in cutsOf(s, timeline)) conteOf(cut).length,
    ];
    expect(counts(0), [2, 0], reason: '⛔전제');
    expect(counts(1).last, 3, reason: '⛔전제');
    final before = contesOf(s);

    StoryboardToolbarPanelContext(s).pasteLinkedFrame();
    expect(projectOf(s).linkRegistry.syncs, hasLength(1), reason: '⛔전제');
    expect(counts(1).where((count) => count > 0), [3, 3]);
    expect(counts(0), [2, 0]);
    expectOne(s, 'linked in');
    final linked = contesOf(s);
    s.undo();
    expect(contesOf(s), before);
    s.redo();
    expect(contesOf(s), linked);
  });

  // ↩️The row a timeline's conte has more is no row of the other's, and the
  // synced cut and the one linked with it there share it: asked of it too,
  // the cut it is one with counted as linked with neither (2027-01-02).
  for (final onSynced in [true, false]) {
    test('🎯a row added to ${onSynced ? 'the synced cut' : 'a cut linked with '
        'it there'} is in every cut they are, where that timeline\'s conte '
        'has a row more', () {
      final (:s, :synced, :beside) = inTwoTimelines();
      copy(s, synced);
      StoryboardToolbarPanelContext(s).pasteLinkedFrame();
      final linked = s.requireActiveCut.id;
      attachTo(s, beside);
      List<int> rows() => [
        for (final id in [first, synced, linked])
          cutsOfEveryTimelineById(projectOf(s))[id]!.layers.length,
      ];
      final [had, hadThere, hadLinked] = rows();
      expect([hadThere, hadLinked], [had + 1, had + 1], reason: '⛔전제');
      expect({first, synced, beside, linked}, hasLength(4), reason: '⛔전제');

      standIn(s, onSynced ? synced : linked);
      s.layerStack.addLayer();

      expect(rows(), [had + 1, had + 2, had + 2]);
      s.undo();
      expect(rows(), [had, had + 1, had + 1]);
    });
  }

  test('🎲in any order of adding, moving, naming and opening, the 동기컷 is '
      'one cut after each step, and undoing them all leaves every conte as '
      'it was', () {
    for (var seed = 1; seed <= 40; seed += 1) {
      final random = math.Random(seed);
      final (:s, synced: _, beside: _) = inTwoTimelines();
      final started = contesOf(s);
      final steps = s.historyManager.undoCount;
      final told = <String>[];
      for (var step = 0; step < 12; step += 1) {
        final cuts = [
          for (final cut in projectOf(s).tracks.single.cuts)
            if (conteOf(cut).length > 1) cut,
        ];
        final cut = cuts[random.nextInt(cuts.length)];
        final rows = conteOf(cut);
        final row = rows[1 + random.nextInt(rows.length - 1)];
        switch (random.nextInt(6)) {
          case 0:
            told.add('a row on ${cut.id}');
            attachTo(s, cut.id);
          case 1:
            told.add('${row.name} of ${cut.id} named N$step');
            standIn(s, cut.id);
            s.layerVerbs.renameLayer(row.id, 'N$step');
          case 2:
            told.add('the other timeline opened');
            s.timelineVerbs.openTimeline(
              projectOf(s).timelines
                  .firstWhere(
                    (timeline) =>
                        timeline.id != projectOf(s).currentTimelineId,
                  )
                  .id,
            );
          default:
            final to =
                cut.layers.indexOf(rows.first) +
                random.nextInt(rows.length + 1);
            told.add('${row.name} of ${cut.id} dragged to $to');
            drag(s, cut.id, row.id, to);
        }
        expectOne(s, 'seed $seed: $told');
      }
      while (s.historyManager.undoCount > steps) {
        s.undo();
        expectOne(s, 'seed $seed, undone to ${s.historyManager.undoCount}');
      }
      expect(contesOf(s), started, reason: 'seed $seed: $told');
      for (final timeline in projectOf(s).timelines) {
        s.timelineVerbs.openTimeline(timeline.id);
        expect(contesOf(s), started, reason: 'seed $seed, opened: $told');
      }
    }
  });
}
