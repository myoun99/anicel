// CREATING A LINKED CUT ROUND-TRIPS: THE NEW CUT LANDS AFTER ITS SOURCE
// WITH EACH PLANNED LAYER LINKED TO ITS ORIGINAL, THE SESSION MOVES ONTO
// IT, AND UNDO TAKES ALL THREE BACK.
//
// No test named this command file (audit 2026-09-03); the coordinator
// tests reach it through createLinkedCut. These pins drive it directly.
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/conte/conte_camera_room.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/services/commands/create_linked_cut_command.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/services/project_repository.dart';

void main() {
  const newCutId = CutId('linked-cut-under-test');
  const linkedLayerId = LayerId('linked-layer-under-test');

  late ProjectRepository repository;
  late EditingSessionState editingSession;
  late Cut source;
  late Layer sourceLayer;

  setUp(() {
    repository = ProjectRepository(initialProject: createDefaultProject());
    source = repository.requireProject().tracks.first.cuts.first;
    sourceLayer = source.layers.first;
    editingSession = EditingSessionState(activeCutId: source.id);
  });

  Track track() => repository.requireProject().tracks.first;

  CreateLinkedCutCommand command() => CreateLinkedCutCommand(
    repository: repository,
    editingSession: editingSession,
    sourceCutId: source.id,
    newCutId: newCutId,
    newName: 'Linked',
    layerIdMap: {sourceLayer.id: linkedLayerId},
    newGroupIdBySource: {sourceLayer.id: 'group-under-test'},
    coveringFrameIdBySource: const {},
  );

  test('execute lands the linked cut after its source and moves onto it', () {
    command().execute();
    final cuts = track().cuts;
    final sourceIndex = cuts.indexWhere((cut) => cut.id == source.id);
    final newIndex = cuts.indexWhere((cut) => cut.id == newCutId);
    expect(newIndex, sourceIndex + 1);
    final linked = cuts[newIndex];
    expect(linked.name, 'Linked');
    expect(
      linked.duration,
      defaultCutDuration,
      reason: '↩️F-97: as long as a new cut, not as its source',
    );
    expect(linked.layers.any((layer) => layer.id == linkedLayerId), isTrue);
    expect(editingSession.activeCutId, newCutId);

    final registry = repository.requireProject().linkRegistry;
    final group = registry.groupOf(cutId: newCutId, layerId: linkedLayerId);
    expect(group, isNotNull);
    expect(
      group!.contains(cutId: source.id, layerId: sourceLayer.id),
      isTrue,
      reason: 'the copy is linked to its original',
    );
  });

  test('undo removes the cut, the link, and returns to the source cut', () {
    final groupsBefore = repository.requireProject().linkRegistry.groups.length;
    final cutsBefore = track().cuts.length;
    final create = command();
    create.execute();
    create.undo();
    expect(track().cuts.length, cutsBefore);
    expect(track().cuts.any((cut) => cut.id == newCutId), isFalse);
    expect(
      repository.requireProject().linkRegistry.groups.length,
      groupsBefore,
    );
    expect(editingSession.activeCutId, source.id);
  });

  test('🎯a new panel joins the rows linked with the source beside the cels '
      'they hold: one only such a row shows stays with it', () {
    CreateLinkedCutCommand bornCovering(String said) => CreateLinkedCutCommand(
      repository: repository,
      editingSession: editingSession,
      sourceCutId: source.id,
      newCutId: CutId('cut-$said'),
      newName: said,
      layerIdMap: {sourceLayer.id: LayerId('row-$said')},
      newGroupIdBySource: {sourceLayer.id: 'group-under-test'},
      coveringFrameIdBySource: {sourceLayer.id: FrameId('panel-$said')},
    );
    Layer rowOf(String said) => track().cuts
        .firstWhere((cut) => cut.id == CutId('cut-$said'))
        .layers
        .byId(LayerId('row-$said'))!;
    bornCovering('one').execute();
    // The source lets go of the panel the other shows.
    repository.updateLayer(
      layerId: sourceLayer.id,
      update: (row) => row.copyWith(frames: const []),
    );
    final before = rowOf('one');

    final another = bornCovering('two')..execute();

    expect(
      [for (final cel in rowOf('one').frames) cel.id.value],
      ['panel-one', 'panel-two'],
    );
    expect(rowOf('one').timeline, before.timeline);

    another.undo();
    expect(rowOf('one'), before);
  });

  test('🎯the panels of two rows linked beside each other leave both with the '
      'undo', () {
    final beside = sourceLayer.copyWith(id: const LayerId('beside'));
    LayerLinkMember member(LayerId row) => LayerLinkMember(
      trackId: track().id,
      cutId: source.id,
      layerId: row,
    );
    repository.setCutLayers(
      cutId: source.id,
      layers: [sourceLayer, beside, ...source.layers.skip(1)],
    );
    repository.updateProject(
      (project) => project.copyWith(
        linkRegistry: LayerLinkRegistry(
          groups: [
            LayerLinkGroup(
              id: 'pair',
              members: [member(sourceLayer.id), member(beside.id)],
            ),
          ],
        ),
      ),
    );
    List<Layer> rows() => track().cuts.first.layers.take(2).toList();
    final before = rows();
    const panels = [FrameId('panel'), FrameId('panel beside')];

    final create = CreateLinkedCutCommand(
      repository: repository,
      editingSession: editingSession,
      sourceCutId: source.id,
      newCutId: newCutId,
      newName: 'Linked',
      layerIdMap: {
        sourceLayer.id: linkedLayerId,
        beside.id: const LayerId('linked-beside'),
      },
      newGroupIdBySource: const {},
      coveringFrameIdBySource: {
        sourceLayer.id: panels.first,
        beside.id: panels.last,
      },
    )..execute();

    for (final row in rows()) {
      expect([for (final cel in row.frames) cel.id], containsAll(panels));
    }
    create.undo();
    expect(rows(), before);
  });

  test('undo before execute is refused', () {
    expect(command().undo, throwsStateError);
  });

  test('🎯the new 겸용 cut starts with what its pair shares — the guides, '
      'the label, the sheet, the conte cells\' room and the staff every '
      'edit writes onto both', () {
    final guides = CutGuides(
      guides: [
        DrawingGuide(
          id: const GuideId('sym'),
          name: 'Axis',
          shape: SymmetryShape(
            axis: GuideAxis(
              origin: CanvasPoint(x: 10, y: 20),
              angleDegrees: 30,
            ),
          ),
        ),
      ],
    );
    const mark = LayerMark(process: LayerProcess.key);
    const staff = {'key': '大川', 'rough-key': '林'};
    repository.updateCutGuides(cutId: source.id, guides: guides);
    repository.updateCutMetadata(
      cutId: source.id,
      metadata: source.metadata.copyWith(
        mark: mark,
        sheetKind: TimesheetSheetKind.threeSeconds,
        conteCameraRoom: ConteCameraRoom.inCell,
        staff: staff,
      ),
    );

    command().execute();
    final linked = track().cuts.firstWhere((cut) => cut.id == newCutId);

    expect(linked.guides, guides);
    expect(linked.metadata.mark, mark);
    expect(linked.metadata.sheetKind, TimesheetSheetKind.threeSeconds);
    expect(linked.metadata.conteCameraRoom, ConteCameraRoom.inCell);
    expect(linked.metadata.staff, staff);
  });
}
