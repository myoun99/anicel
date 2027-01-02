import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/cut_command_coordinator.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show coveringCelFor;
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_repository.dart';

/// 🗣️F-398 (유저 2026-10-18): 「관련 링크안되는것들 다른것도 조사 법 통일」 —
/// a cut converted to 겸용 with a cut that already has a sibling: the rows
/// the origin takes in from it are added rows there, and the sibling takes
/// them too.
void main() {
  const origin = CutId('origin');
  const sibling = CutId('sibling');
  const target = CutId('target');

  Layer row(String id, String name) =>
      Layer(id: LayerId(id), name: name, frames: const []);

  Cut cut(CutId id, List<Layer> layers) => Cut(
    id: id,
    name: id.value,
    layers: layers,
    duration: 12,
    canvasSize: const CanvasSize(width: 100, height: 100),
  );

  LayerLinkMember member(CutId cutId, String layer) => LayerLinkMember(
    trackId: const TrackId('t'),
    cutId: cutId,
    layerId: LayerId(layer),
  );

  /// [cuts] on one track, their A rows linked as [linkedA] says, and their B
  /// rows as [linkedB] does.
  ProjectRepository repositoryOf(
    List<Cut> cuts,
    List<LayerLinkMember> linkedA, {
    List<LayerLinkMember> linkedB = const [],
  }) => ProjectRepository(
    initialProject: Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026, 10, 21),
      tracks: [Track(id: const TrackId('t'), name: 'V', cuts: cuts)],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(id: 'link-a', members: linkedA),
          if (linkedB.isNotEmpty) LayerLinkGroup(id: 'link-b', members: linkedB),
        ],
      ),
    ),
  );

  void convert(ProjectRepository repository, [HistoryManager? history]) =>
      CutCommandCoordinator(
        repository: repository,
        editingSession: EditingSessionState(activeCutId: origin),
        historyManager: history ?? HistoryManager(),
        brushFrameStore: BrushFrameStore(),
      ).convertCutToLinked(originCutId: origin, targetCutId: target);

  List<Layer> layersIn(ProjectRepository repository, CutId id) => repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((cut) => cut.id == id)
      .layers;

  List<LayerId> idsIn(ProjectRepository repository, CutId id) => [
    for (final layer in layersIn(repository, id)) layer.id,
  ];

  test('a row only the target holds lands in the origin\'s sibling too, '
      'linked with it — and the undo takes it back', () {
    final repository = repositoryOf(
      [
        cut(origin, [row('a-origin', 'A')]),
        cut(sibling, [row('a-sibling', 'A')]),
        cut(target, [row('a-target', 'A'), row('b-target', 'B')]),
      ],
      [member(origin, 'a-origin'), member(sibling, 'a-sibling')],
    );
    final history = HistoryManager();

    convert(repository, history);

    final registry = repository.requireProject().linkRegistry;
    final inOrigin = registry.counterpartIn(
      cutId: target,
      layerId: const LayerId('b-target'),
      targetCutId: origin,
    );
    final inSibling = registry.counterpartIn(
      cutId: target,
      layerId: const LayerId('b-target'),
      targetCutId: sibling,
    );
    expect(inOrigin, isNotNull, reason: '⛔전제: the origin took it');
    expect(idsIn(repository, sibling), [const LayerId('a-sibling'), inSibling]);
    expect(inSibling, isNot(inOrigin));
    expect(
      registry
          .groupOf(cutId: target, layerId: const LayerId('a-target'))
          ?.members
          .map((member) => member.layerId),
      unorderedEquals([
        const LayerId('a-origin'),
        const LayerId('a-sibling'),
        const LayerId('a-target'),
      ]),
      reason: 'the pair joined the group the sibling stands in already',
    );

    history.undo();
    expect(idsIn(repository, sibling), [const LayerId('a-sibling')]);
    expect(idsIn(repository, origin), [const LayerId('a-origin')]);

    history.redo();
    expect(idsIn(repository, sibling).last, inSibling, reason: 'the same row');
  });

  test('a conte row only the target holds is born covering the origin and '
      'its sibling alike, each over a fresh panel of its own (F-99)', () {
    const targetPanel = FrameId('panel-target');
    final cel = coveringCelFor(frameId: targetPanel, cutDuration: 12);
    final repository = repositoryOf(
      [
        cut(origin, [row('a-origin', 'A')]),
        cut(sibling, [row('a-sibling', 'A')]),
        cut(target, [
          row('a-target', 'A'),
          Layer(
            id: const LayerId('conte-target'),
            name: 'Conte',
            kind: LayerKind.storyboard,
            frames: [cel.frame],
            timeline: cel.timeline,
          ),
        ]),
      ],
      [member(origin, 'a-origin'), member(sibling, 'a-sibling')],
    );

    convert(repository);

    final registry = repository.requireProject().linkRegistry;
    final panels = <FrameId?>{targetPanel};
    for (final into in [origin, sibling]) {
      final copyId = registry.counterpartIn(
        cutId: target,
        layerId: const LayerId('conte-target'),
        targetCutId: into,
      );
      final copy = layersIn(repository, into).singleWhere(
        (layer) => layer.id == copyId,
      );
      expect(copy.timeline.keys, [0], reason: '${into.value}: born covering');
      expect(copy.timeline[0]!.length, 12, reason: '${into.value}: its cut');
      expect(
        panels.add(copy.timeline[0]!.frameId),
        isTrue,
        reason: '${into.value}: a panel no other copy is on',
      );
    }
  });

  Layer conte(String id) => Layer(
    id: LayerId(id),
    name: 'Conte',
    kind: LayerKind.storyboard,
    frames: const [],
  );

  Layer noteOn(String base) => Layer(
    id: const LayerId('note'),
    name: 'Note',
    frames: const [],
    attachedToLayerId: LayerId(base),
  );

  // ↩️It was given one more of it, and both were drawn there: the target had
  // let go of the row, and its sibling and the origin were 겸용 in it still
  // (2027-01-02, 1.0.1 too).
  test('🎯a sibling of the target that is 겸용 in the origin\'s row already '
      'keeps the one it has', () {
    final repository = repositoryOf(
      [
        cut(origin, [row('a-origin', 'A'), row('b-origin', 'B')]),
        cut(sibling, [row('a-sibling', 'A'), row('b-sibling', 'B')]),
        cut(target, [row('a-target', 'A')]),
      ],
      [member(target, 'a-target'), member(sibling, 'a-sibling')],
      linkedB: [member(origin, 'b-origin'), member(sibling, 'b-sibling')],
    );

    convert(repository);

    expect(idsIn(repository, target), hasLength(2), reason: 'B came over');
    expect(idsIn(repository, sibling), [
      const LayerId('a-sibling'),
      const LayerId('b-sibling'),
    ]);
  });

  test('🎯a sibling with a conte of its own keeps it, and takes none of the '
      'one that comes', () {
    final repository = repositoryOf(
      [
        cut(origin, [row('a-origin', 'A')]),
        cut(sibling, [row('a-sibling', 'A'), conte('conte-sibling')]),
        cut(target, [row('a-target', 'A'), conte('conte-target')]),
      ],
      [member(origin, 'a-origin'), member(sibling, 'a-sibling')],
    );

    convert(repository);

    expect(idsIn(repository, origin), hasLength(2), reason: 'it came over');
    expect(idsIn(repository, sibling), [
      const LayerId('a-sibling'),
      const LayerId('conte-sibling'),
    ]);
  });

  test('🎯a row riding one the two cuts pair and the sibling has not stays '
      'out of it; on one the sibling has, it rides that one there', () {
    for (final held in [false, true]) {
      final repository = repositoryOf(
        [
          cut(origin, [row('a-origin', 'A'), row('b-origin', 'B')]),
          cut(sibling, [
            row('a-sibling', 'A'),
            if (held) row('b-sibling', 'B'),
          ]),
          cut(target, [
            row('a-target', 'A'),
            row('b-target', 'B'),
            noteOn('b-target'),
          ]),
        ],
        [member(origin, 'a-origin'), member(sibling, 'a-sibling')],
        linkedB: [
          if (held) ...[
            member(origin, 'b-origin'),
            member(sibling, 'b-sibling'),
          ],
        ],
      );

      convert(repository);

      expect(
        layersIn(repository, origin).last.attachedToLayerId,
        const LayerId('b-origin'),
        reason: 'it came over',
      );
      expect(
        [
          for (final layer in layersIn(repository, sibling))
            layer.attachedToLayerId,
        ],
        held
            ? [null, null, const LayerId('b-sibling')]
            : [null],
      );
    }
  });

  test('a target the origin is 겸용 with already is no sibling of its own: '
      'its row is not copied into it again', () {
    final repository = repositoryOf(
      [
        cut(origin, [row('a-origin', 'A')]),
        cut(target, [row('a-target', 'A'), row('b-target', 'B')]),
      ],
      [member(origin, 'a-origin'), member(target, 'a-target')],
    );

    convert(repository);

    expect(idsIn(repository, target), [
      const LayerId('a-target'),
      const LayerId('b-target'),
    ]);
    expect(idsIn(repository, origin), hasLength(2), reason: 'B came over');
  });
}
