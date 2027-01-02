import 'dart:math' as math;

import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../services/commands/update_layer_kind_command.dart'
    show rowsTurningTogether;
import '../../services/editing/default_layer_helpers.dart'
    show cutLengthToTheLastBlockOf, rowCoveringItsCut;
import '../../services/project_lookup.dart'
    show eachSyncOnce, requireCut, requireLayerAnywhere;
import 'active_cut_controllers.dart';
import 'session_roles.dart';

/// A CONTE COVERS ITS CUT: what is done to the rows and the cuts as a row
/// is made the conte, for `LayerSwitchVerbs.changeLayerKind` in its one
/// step.
class ContesCoverTheirCuts {
  ContesCoverTheirCuts({
    required ProjectAccess project,
    required FrameIds frameIds,
    required ActiveCutControllers controllers,
    required void Function(Cut cut, int length) setCutLength,
  }) : _project = project,
       _frameIds = frameIds,
       _controllers = controllers,
       _setCutLength = setCutLength;

  final ProjectAccess _project;
  final FrameIds _frameIds;
  final ActiveCutControllers _controllers;

  /// A cut's end line dragged there (`EdgeDragVerbs.setCutLength`).
  final void Function(Cut cut, int length) _setCutLength;

  /// Lays each row that turns into the conte with the row
  /// ([cutId], [layerId]) over the whole of its cut ([rowCoveringItsCut]),
  /// which ends where the last block of them does by then
  /// ([cutLengthToTheLastBlockOf]) — once for a cut shown in several
  /// timelines ([eachSyncOnce]). ↩️The one pressed alone was: the others were
  /// contes with holes.
  void coverEachCut(CutId cutId, LayerId layerId) {
    final project = _project.repository.requireProject();
    final turning = rowsTurningTogether(
      project,
      cutId: cutId,
      layerId: layerId,
      kind: LayerKind.storyboard,
    );
    final cuts = eachSyncOnce(project, [
      for (final row in turning) row.cutId,
    ], standing: cutId);
    for (final id in cuts) {
      // Each as the ones before it left the track.
      final now = _project.repository.requireProject();
      _setCutLength(
        requireCut(now, id),
        [
          for (final row in turning)
            if (row.cutId == id) cutLengthToTheLastBlockOf(now, row),
        ].reduce(math.max),
      );
    }
    for (final row in turning) {
      if (!cuts.contains(row.cutId)) {
        continue;
      }
      // Each as the ones before it left the bank.
      final now = _project.repository.requireProject();
      final before = requireLayerAnywhere(now, row.layerId);
      final covered = rowCoveringItsCut(
        now,
        row,
        mintCel: () => _frameIds.mintFrameId(row.layerId),
      );
      if (covered != before) {
        _controllers.timelineController.commitLayerTimelineDrag(
          before: before,
          after: covered,
        );
      }
    }
  }
}
