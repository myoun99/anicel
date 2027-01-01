import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_repository.dart';

import '../helpers/two_linked_cuts.dart';

void main() {
  test('execute applies after layer and undo restores before layer', () {
    final before = Layer(
      id: const LayerId('layer-1'),
      name: 'Layer 1',
      frames: [Frame(id: const FrameId('a'), duration: 1)],
    );
    final after = before.copyWith(
      timeline: {0: const TimelineExposure.drawing(FrameId('a'), length: 4)},
    );
    final repository = ProjectRepository(initialProject: _project(before));
    final history = HistoryManager();

    history.execute(
      UpdateLayerTimelineCommand(
        repository: repository,
        before: before,
        after: after,
      ),
    );

    expect(_layer(repository).timeline[0]?.length, 4);

    history.undo();

    expect(_layer(repository), before);

    history.redo();

    expect(_layer(repository), after);
  });

  // The linked row keeps the cels only IT names as another's are written
  // (`_land`), and this one is no such cel: it was asked for, and let go of,
  // and no row shows it.
  test('a cel let go of leaves the rows linked with it, and is back with the '
      'undo', () {
    Layer row(String id) => Layer(
      id: LayerId(id),
      name: 'A',
      frames: [
        for (final cel in ['a', 'b']) Frame(id: FrameId(cel), duration: 1),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('a'), length: 1),
      },
    );
    final before = row('layer-1');
    final linked = row('layer-2');
    final repository = ProjectRepository(
      initialProject: _project(before, linked: linked),
    );
    final history = HistoryManager();
    Layer there() => repository.requireProject().tracks.single.cuts.last.layers
        .single;
    // As it stands in the project, which is not as it was made here: a row is
    // told what the rows linked with it show from the first
    // ([Layer.celsShownBeside]).
    final stood = there();
    expect(stood.celsShownBeside, {const FrameId('a')}, reason: 'premise');

    history.execute(
      UpdateLayerTimelineCommand(
        repository: repository,
        before: before,
        after: before.copyWith(frames: [before.frames.first]),
      ),
    );

    expect([for (final cel in there().frames) cel.id.value], ['a']);
    expect(there().timeline, linked.timeline);

    history.undo();
    expect(there(), stood);
  });

  // Nobody else writes the cels of a row linked with none: what it is
  // written to is what it was handed, whatever stands there.
  test('a row linked with none is written word for word, and undone so', () {
    final before = Layer(
      id: const LayerId('layer-1'),
      name: 'Layer 1',
      frames: [Frame(id: const FrameId('a'), duration: 1)],
    );
    final after = before.copyWith(
      frames: [...before.frames, Frame(id: const FrameId('b'), duration: 1)],
    );
    final repository = ProjectRepository(
      initialProject: _project(
        before.copyWith(
          frames: [Frame(id: const FrameId('c'), duration: 1)],
        ),
      ),
    );
    final command = UpdateLayerTimelineCommand(
      repository: repository,
      before: before,
      after: after,
    )..execute();
    expect(_layer(repository), after);
    command.undo();
    expect(_layer(repository), before);
  });

  // ↩️The blocks went with the cel: each step that writes a bank had to ask
  // the rows linked with its own first, and eight did not (상담 · 관제
  // 2027-01-01).
  test('🚨a write that hands a row a bank of its own takes no block of a row '
      'linked with it — and a cel none shows goes', () {
    final cuts = TwoLinkedCuts();
    Layer at(CutId cut) => cuts.rowOf(cut);
    final was = [at(TwoLinkedCuts.one), at(cuts.two)];
    final alone = Frame(id: const FrameId('alone'), duration: 1);
    Command handing(CutId cut) => UpdateLayerTimelineCommand(
      repository: cuts.s.repository,
      before: at(cut),
      after: at(cut).copyWith(
        frames: [alone],
        timeline: {0: TimelineExposure.drawing(alone.id, length: 1)},
      ),
    );

    final first = handing(TwoLinkedCuts.one)..execute();
    expect(at(cuts.two).timeline, was.last.timeline);
    expect(at(cuts.two).frames, [...was.last.frames, alone]);
    expect(at(TwoLinkedCuts.one).frames, at(cuts.two).frames);

    final second = handing(cuts.two)..execute();
    for (final cut in [TwoLinkedCuts.one, cuts.two]) {
      expect(at(cut).frames, [alone], reason: 'its last block went');
    }

    second.undo();
    first.undo();
    expect([at(TwoLinkedCuts.one), at(cuts.two)], was);
  });

  test('🚨nor of the last of three linked rows, where the second shows '
      'none', () {
    final cuts = TwoLinkedCuts();
    final s = cuts.s;
    s.selectCut(TwoLinkedCuts.one);
    s.cutVerbs.createLinkedCutFromActiveCut();
    final three = s.requireActiveCut.id;
    Layer at(CutId cut) => cuts.rowOf(cut);
    final lane = at(TwoLinkedCuts.one).timeline;
    for (final (cut, its) in [(cuts.two, null), (three, lane)]) {
      s.repository.replaceLayer(
        layer: at(cut).copyWith(timeline: its ?? const {}),
      );
    }
    final was = at(three);
    expect(was.timeline.values.single.frameId, cuts.cel, reason: '⛔premise');

    final one = at(TwoLinkedCuts.one);
    final command = UpdateLayerTimelineCommand(
      repository: s.repository,
      before: one,
      after: one.copyWith(frames: const [], timeline: const {}),
    )..execute();
    // Not the row whole: what the rows beside it show is told it anew.
    expect(at(three).timeline, was.timeline);
    expect(at(three).frames, was.frames);
    expect(at(TwoLinkedCuts.one).frames, was.frames);
    command.undo();
    expect(at(TwoLinkedCuts.one), one);
  });

  // 관제 2027-01-01: an undo goes back to what the write stood on, and not to
  // what it was read from.
  test('🚨of two writes of one bank, the second undone alone leaves the cel '
      'the first brought', () {
    final cuts = TwoLinkedCuts();
    final read = [cuts.rowOf(TwoLinkedCuts.one), cuts.rowOf(cuts.two)];
    UpdateLayerTimelineCommand bringing(Layer row, String cel) =>
        UpdateLayerTimelineCommand(
          repository: cuts.s.repository,
          before: row,
          after: row.copyWith(
            frames: [...row.frames, Frame(id: FrameId(cel), duration: 1)],
          ),
        );
    List<List<FrameId>> banks() => [
      for (final cut in [TwoLinkedCuts.one, cuts.two])
        [for (final cel in cuts.rowOf(cut).frames) cel.id],
    ];
    const x = FrameId('x');
    const y = FrameId('y');

    final first = bringing(read.first, 'x')..execute();
    final second = bringing(read.last, 'y')..execute();
    expect(banks(), List.filled(2, [cuts.cel, x, y]));

    second.undo();
    expect(banks(), List.filled(2, [cuts.cel, x]));
    first.undo();
    expect(banks(), List.filled(2, [cuts.cel]));
  });
}

Project _project(Layer layer, {Layer? linked}) {
  return Project(
    id: const ProjectId('project-1'),
    name: 'Project',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: const TrackId('track-1'),
        name: 'Track',
        cuts: [
          Cut(
            id: const CutId('cut-1'),
            name: 'Cut',
            duration: 1,
            canvasSize: const CanvasSize(width: 100, height: 100),
            layers: [layer],
          ),
          if (linked != null)
            Cut(
              id: const CutId('cut-2'),
              name: 'Linked',
              duration: 1,
              canvasSize: const CanvasSize(width: 100, height: 100),
              layers: [linked],
            ),
        ],
      ),
    ],
    linkRegistry: LayerLinkRegistry(
      groups: [
        if (linked != null)
          LayerLinkGroup(
            id: 'link',
            members: [
              for (final (cut, row) in [('cut-1', layer), ('cut-2', linked)])
                LayerLinkMember(
                  trackId: const TrackId('track-1'),
                  cutId: CutId(cut),
                  layerId: row.id,
                ),
            ],
          ),
      ],
    ),
  );
}

Layer _layer(ProjectRepository repository) {
  return repository.requireProject().tracks.single.cuts.single.layers.single;
}
