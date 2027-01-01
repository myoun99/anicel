import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/cut_command_coordinator.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-781 (유저 2027-01-01): 「업계에서는 셀의 마지막 번호에 end를
/// 붙이는거고, 셀이 겸용컷 통틀어서 한장밖에 없을때만 첫장에 토메라고
/// 쓰는것임 … 지금 마지막번호에 end 붙이는게아니라 타임라인상의 마지막인
/// 셀에 end 붙이고있음. 겸용컷 통틀어서 마지막인 번호에 붙이도록」 — asked of
/// two 겸용 cuts as the film lays them, through the writes that change what
/// the other one shows.
void main() {
  const a = CutId('a');
  const b = CutId('b');
  const track = TrackId('t');
  const end = (holdIn: null);
  const held = (holdIn: AppLanguage.ja);

  FrameId idOf(String name) => FrameId('cel-$name');

  /// A lane showing [names] one after the other, two frames each.
  Map<int, TimelineExposure> laneOf(List<String> names) => {
    for (final (at, name) in names.indexed)
      at * 2: TimelineExposure.drawing(idOf(name), length: 2),
  };

  Layer row(CutId cut, List<String> shows, {required List<String> bank}) =>
      Layer(
        id: LayerId('${cut.value}-row'),
        name: 'A',
        frames: [
          for (final name in bank)
            Frame(id: idOf(name), name: name, duration: 1),
        ],
        timeline: laneOf(shows),
        effects: [
          LayerEffect(id: const EffectId('n'), kind: EffectKind.celNumber),
        ],
      );

  Cut cut(CutId id, Layer row) => Cut(
    id: id,
    name: id.value,
    layers: [row],
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 6),
  );

  LayerLinkMember member(CutId cutId) => LayerLinkMember(
    trackId: track,
    cutId: cutId,
    layerId: LayerId('${cutId.value}-row'),
  );

  /// Cut a showing [inA] and cut b [inB], their row one bank — or two, where
  /// they are not [linked].
  ({
    ProjectRepository repository,
    HistoryManager history,
    CutCommandCoordinator commands,
  })
  pair(List<String> inA, List<String> inB, {bool linked = true}) {
    final bank = {...inA, ...inB}.toList();
    final repository = ProjectRepository(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2027),
        tracks: [
          Track(
            id: track,
            name: 'V',
            cuts: [
              cut(a, row(a, inA, bank: linked ? bank : inA)),
              cut(b, row(b, inB, bank: linked ? bank : inB)),
            ],
          ),
        ],
        linkRegistry: LayerLinkRegistry(
          groups: [
            if (linked)
              LayerLinkGroup(id: 'g', members: [member(a), member(b)]),
          ],
        ),
      ),
    );
    final history = HistoryManager();
    return (
      repository: repository,
      history: history,
      commands: CutCommandCoordinator(
        repository: repository,
        historyManager: history,
        editingSession: EditingSessionState(activeCutId: a),
        brushFrameStore: BrushFrameStore(),
      ),
    );
  }

  /// What the film writes under each number [cutId] shows, by its name.
  Map<String, CelNumberLastWord?> wordsIn(
    ProjectRepository repository,
    CutId cutId,
  ) {
    final cut = requireCut(repository.requireProject(), cutId);
    return {
      for (final at in cut.layers.single.timeline.keys)
        for (final written in preorderNodes(
          filmTreeOf(cut, at),
        ).whereType<CompositeCelNumber<CutFrameCompositeRow>>())
          written.letters.text: written.letters.under,
    };
  }

  /// [cutId]'s row made to show [names] — those its bank has not, drawn.
  void show(
    ({
      ProjectRepository repository,
      HistoryManager history,
      CutCommandCoordinator commands,
    })
    on,
    CutId cutId,
    List<String> names,
  ) {
    final before = requireCut(
      on.repository.requireProject(),
      cutId,
    ).layers.single;
    on.history.execute(
      UpdateLayerTimelineCommand(
        repository: on.repository,
        before: before,
        after: before.copyWith(
          timeline: laneOf(names),
          frames: [
            ...before.frames,
            for (final name in names)
              if (before.frameById(idOf(name)) == null)
                Frame(id: idOf(name), name: name, duration: 1),
          ],
        ),
      ),
    );
  }

  test('end stands under the last number of both cuts and no other, whatever '
      'each lane shows last', () {
    final on = pair(['3', '1', '2'], ['5', '4', '2']);
    expect(wordsIn(on.repository, a), {'A3': null, 'A1': null, 'A2': null});
    expect(wordsIn(on.repository, b), {'A5': end, 'A4': null, 'A2': null});
  });

  test('a cut alone ends on its own last number', () {
    final on = pair(['3', '1', '2'], ['5', '4'], linked: false);
    expect(wordsIn(on.repository, a), {'A3': end, 'A1': null, 'A2': null});
    expect(wordsIn(on.repository, b), {'A5': end, 'A4': null});
  });

  test('the only cel of both cuts is held, and where the other cut has one '
      'of its own it is not', () {
    final one = pair(['1'], ['1']);
    expect(wordsIn(one.repository, a), {'A1': held});
    expect(wordsIn(one.repository, b), {'A1': held});
    final two = pair(['1'], ['2']);
    expect(wordsIn(two.repository, a), {'A1': null});
    expect(wordsIn(two.repository, b), {'A2': end});
  });

  test('a cel drawn in the other cut takes the word from this one, and its '
      'undo gives it back', () {
    final on = pair(['1', '2'], ['1']);
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': end});
    show(on, b, ['1', '3']);
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
    expect(wordsIn(on.repository, b), {'A1': null, 'A3': end});
    on.history.undo();
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': end});
    on.history.redo();
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
  });

  test('a cel the other cut shows no more, though the bank keeps it, holds '
      'the word no longer — and again once it is shown', () {
    final on = pair(['1', '2'], ['1', '3']);
    final cels = requireCut(
      on.repository.requireProject(),
      a,
    ).layers.single.frames;
    show(on, b, ['1']);
    final row = requireCut(on.repository.requireProject(), a).layers.single;
    expect(row.frames, cels, reason: '⛔premise: the bank keeps it');
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': end});
    show(on, b, ['1', '3']);
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
  });

  test('the other cut deleted, its cels left in the bank: the word is this '
      'cut\'s last, and goes back with the undo', () {
    final on = pair(['1', '2'], ['5']);
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
    on.commands.deleteCut(cutId: b);
    final row = requireCut(on.repository.requireProject(), a).layers.single;
    expect(
      row.frameById(idOf('5')),
      isNotNull,
      reason: '⛔premise: the bank keeps it',
    );
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': end});
    on.history.undo();
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
  });

  test('a row made independent ends on its own last, and is linked again by '
      'the undo', () {
    final on = pair(['1', '2'], ['5']);
    on.commands.unlinkLayer(cutId: a, layerId: const LayerId('a-row'));
    expect(
      requireCut(on.repository.requireProject(), a).layers.single,
      isA<Layer>().having((row) => row.celsShownBeside, 'beside', isEmpty),
    );
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': end});
    expect(wordsIn(on.repository, b), {'A5': held});
    on.history.undo();
    expect(wordsIn(on.repository, a), {'A1': null, 'A2': null});
  });

  test('a cut of another timeline counts, whichever is open', () {
    final linked = pair(['1', '2'], ['5']).repository.requireProject();
    final cuts = linked.tracks.single.cuts;
    ProjectRepository openAt(TimelineId open) => ProjectRepository(
      initialProject: Project(
        id: linked.id,
        name: linked.name,
        createdAt: linked.createdAt,
        timelines: [
          for (final (at, cut) in cuts.indexed)
            ProjectTimeline(
              id: TimelineId('timeline-$at'),
              number: at + 1,
              tracks: [
                Track(id: TrackId('t$at'), name: 'V', cuts: [cut]),
              ],
            ),
        ],
        currentTimelineId: open,
        linkRegistry: linked.linkRegistry,
      ),
    );
    expect(
      wordsIn(openAt(const TimelineId('timeline-0')), a),
      {'A1': null, 'A2': null},
    );
    expect(wordsIn(openAt(const TimelineId('timeline-1')), b), {'A5': end});
  });

  test('a write that changes nothing any row shows leaves every row the very '
      'one it was', () {
    final on = pair(['1', '2'], ['1', '3']);
    final before = on.repository.requireProject();
    on.repository.updateTrailingFrames(before.trailingFrames + 1);
    final after = on.repository.requireProject();
    expect(
      identical(after.tracks.single.cuts.first, before.tracks.single.cuts.first),
      isTrue,
    );
    expect(
      identical(after.tracks.single.cuts.last, before.tracks.single.cuts.last),
      isTrue,
    );
  });

  test('a row edited with no cel come or gone leaves the cut linked with it '
      'the very one it was', () {
    final on = pair(['1', '2'], ['1', '3']);
    final before = on.repository.requireProject().tracks.single.cuts;
    show(on, a, ['2', '1']);
    final after = on.repository.requireProject().tracks.single.cuts;
    expect(identical(after.first, before.first), isFalse, reason: '⛔premise');
    expect(identical(after.last, before.last), isTrue);
  });

  test('what the others show is in no file', () {
    final on = pair(['1'], ['2']);
    final row = requireCut(on.repository.requireProject(), a).layers.single;
    expect(row.celsShownBeside, {idOf('2')});
    expect(Layer.fromJson(row.toJson()).celsShownBeside, isEmpty);
  });
}
