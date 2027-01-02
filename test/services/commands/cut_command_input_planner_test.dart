import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/commands/cut_command_input_planner.dart';

void main() {
  group('planDuplicateCutCommandInput', () {
    test('plans new IDs and complete maps without mutation', () {
      final source = _cut(
        id: 'cut-1',
        layers: [
          _layer(id: 'layer-1', frames: [_frame('frame-1'), _frame('frame-3')]),
          _layer(id: 'layer-3', frames: [_frame('frame-4')]),
        ],
      );
      final project = _projectWithCuts([
        source,
        _cut(
          id: 'cut-2',
          layers: [
            _layer(id: 'layer-4', frames: [_frame('frame-2')]),
          ],
        ),
      ]);
      final before = project.toJson();

      final plan = planDuplicateCutCommandInput(
        project: project,
        sourceCut: source,
      );

      expect(_allCutIds(project), isNot(contains(plan.newCutId)));
      expect(
        plan.layerIdMap.keys,
        unorderedEquals([const LayerId('layer-1'), const LayerId('layer-3')]),
      );
      expect(
        plan.frameIdMap.keys,
        unorderedEquals([
          const FrameId('frame-1'),
          const FrameId('frame-3'),
          const FrameId('frame-4'),
        ]),
      );
      for (final newLayerId in plan.layerIdMap.values) {
        expect(_allLayerIds(project), isNot(contains(newLayerId)));
      }
      for (final newFrameId in plan.frameIdMap.values) {
        expect(_allFrameIds(project), isNot(contains(newFrameId)));
      }
      for (final entry in plan.layerIdMap.entries) {
        expect(entry.value, isNot(entry.key));
      }
      for (final entry in plan.frameIdMap.entries) {
        expect(entry.value, isNot(entry.key));
      }
      expect(plan.layerIdMap.values.toSet(), hasLength(plan.layerIdMap.length));
      expect(plan.frameIdMap.values.toSet(), hasLength(plan.frameIdMap.length));
      expect(project.toJson(), before);
    });

    test('🚨the same cut duplicated twice on the SAME project is two cuts of '
        'two sets of drawings, on rows of their own', () {
      // A duplicate undone keeps its cels' pictures and its sheets'
      // handwriting in the session under its ids (card
      // `undone-paste-reuses-ids`) — a synced attach row's pictures under
      // the row's own ([LayerId.minted]).
      final source = _cut(
        id: 'cut-1',
        layers: [
          _layer(id: 'layer-1', frames: [_frame('frame-1')]),
        ],
      );
      final project = _projectWithCuts([source]);
      final first = planDuplicateCutCommandInput(
        project: project,
        sourceCut: source,
      );
      final second = planDuplicateCutCommandInput(
        project: project,
        sourceCut: source,
      );

      expect(second.newCutId, isNot(first.newCutId));
      expect(
        second.layerIdMap.values.toSet().intersection(
          first.layerIdMap.values.toSet(),
        ),
        isEmpty,
      );
      expect(
        second.frameIdMap.values.toSet().intersection(
          first.frameIdMap.values.toSet(),
        ),
        isEmpty,
      );
    });

    test('plans an empty source cut without throwing', () {
      final source = _cut(id: 'cut-1', layers: const []);
      final project = _projectWithCuts([source]);
      final before = project.toJson();

      final plan = planDuplicateCutCommandInput(
        project: project,
        sourceCut: source,
      );

      expect(_allCutIds(project), isNot(contains(plan.newCutId)));
      expect(plan.layerIdMap, isEmpty);
      expect(plan.frameIdMap, isEmpty);
      expect(project.toJson(), before);
    });

    test('plans source layers with no frames without throwing', () {
      final source = _cut(
        id: 'cut-1',
        layers: [
          _layer(id: 'layer-1'),
          _layer(id: 'layer-2'),
        ],
      );
      final project = _projectWithCuts([source]);
      final before = project.toJson();

      final plan = planDuplicateCutCommandInput(
        project: project,
        sourceCut: source,
      );

      expect(_allCutIds(project), isNot(contains(plan.newCutId)));
      expect(
        plan.layerIdMap.keys,
        unorderedEquals([const LayerId('layer-1'), const LayerId('layer-2')]),
      );
      expect(plan.layerIdMap.values.toSet(), hasLength(2));
      expect(plan.frameIdMap, isEmpty);
      expect(project.toJson(), before);
    });
  });

  group('planCreateSyncedCutCommandInput', () {
    test('names the new sync the first id no sync of the project holds', () {
      final source = _cut(id: 'cut-1', layers: [_layer(id: 'layer-1')]);
      final project = _projectWithCuts([
        source,
        for (final id in ['cut-2', 'cut-3', 'cut-4', 'cut-5'])
          _cut(id: id, layers: const []),
      ]).copyWith(
        linkRegistry: LayerLinkRegistry(
          syncs: [
            CutSync(id: 'sync-1', cuts: const [CutId('cut-2'), CutId('cut-3')]),
            CutSync(id: 'sync-3', cuts: const [CutId('cut-4'), CutId('cut-5')]),
          ],
        ),
      );

      final plan = planCreateSyncedCutCommandInput(
        project: project,
        sourceCut: source,
      );

      expect(plan.newSyncId, 'sync-2');
    });
  });
}

Project _projectWithCuts(List<Cut> cuts) {
  return Project(
    id: const ProjectId('project-1'),
    name: 'Project',
    tracks: [Track(id: const TrackId('track-1'), name: 'Track 1', cuts: cuts)],
    createdAt: DateTime.utc(2024),
  );
}

Cut _cut({required String id, required List<Layer> layers}) {
  return Cut(
    id: CutId(id),
    name: id,
    layers: layers,
    duration: 1,
    canvasSize: const CanvasSize(width: 1280, height: 720),
  );
}

Layer _layer({required String id, List<Frame> frames = const []}) {
  return Layer(id: LayerId(id), name: id, frames: frames);
}

Frame _frame(String id) {
  return Frame(id: FrameId(id), duration: 1);
}

Set<CutId> _allCutIds(Project project) {
  return {
    for (final track in project.tracks)
      for (final cut in track.cuts) cut.id,
  };
}

Set<LayerId> _allLayerIds(Project project) {
  return {
    for (final track in project.tracks)
      for (final cut in track.cuts)
        for (final layer in cut.layers) layer.id,
  };
}

Set<FrameId> _allFrameIds(Project project) {
  return {
    for (final track in project.tracks)
      for (final cut in track.cuts)
        for (final layer in cut.layers)
          for (final frame in layer.frames) frame.id,
  };
}
