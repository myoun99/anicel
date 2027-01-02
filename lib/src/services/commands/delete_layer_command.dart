import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../brush_frame_store.dart';
import '../editing/links_without_cuts.dart' show linkGroupsWithout;
import 'link_registry_snapshot_command.dart';
import '../project_lookup.dart';
import 'link_mirror.dart';

/// Deletes a layer — and, when it is LINKED, its self in every other cut
/// of its group in the same command ("완전 링크": the layer is ONE thing
/// seen from several cuts, so deleting it deletes it everywhere; the UI
/// shows the friendly warning before calling) — but not another use of it
/// in its own cut ([selvesInEveryCut], 🗣️Q1 2026-11-23 「그 줄만 지운다」).
/// The emptied link groups dissolve, and a group that stays keeps its
/// pictures, whichever of its rows go ([linkGroupsWithout]). One undo
/// reinserts every row at its exact index and restores the registry.
///
/// A row of a track's conte, deleted ITSELF ([withItsConteRow]), goes from
/// every cut of the track the same way — it is one row of the track's
/// conte structure (I-73, F-343, [deleteMirrorTargets]).
class DeleteLayerCommand extends LinkRegistrySnapshotCommand {
  DeleteLayerCommand({
    required super.repository,
    required this.brushFrameStore,
    required this.cutId,
    required this.layerId,
    this.withItsConteRow = false,
  });

  /// Where the pictures the rows left are to show are kept — null where the
  /// session keeps none.
  final BrushFrameStore? brushFrameStore;

  final CutId cutId;
  final LayerId layerId;

  /// Whether the delete takes this row's row of its track's conte structure
  /// from every cut with it ([deleteMirrorTargets]) — the row deleted
  /// for itself. False for a row that goes because something it stands in
  /// goes: a cut's conte taking its attach rows along is that CUT's
  /// delete, and reaches no other cut's rows but through a link.
  final bool withItsConteRow;

  List<({CutId cutId, LayerId layerId, Layer layer, int index})>? _targets;

  /// The pictures handed on to the rows left, for the undo to take back.
  CelsLaid? _handedOn;

  @override
  String get description => 'Delete layer $layerId';

  @override
  void execute() {
    final project = repository.requireProject();
    _targets ??= [
      for (final target
          in withItsConteRow
              ? deleteMirrorTargets(project, cutId: cutId, layerId: layerId)
              : selvesInEveryCut(project, cutId: cutId, layerId: layerId))
        () {
          final cut = requireCut(project, target.cutId);
          final index = cut.layers.indexWhere(
            (layer) => layer.id == target.layerId,
          );
          if (index == -1) {
            throw StateError(
              'Layer not found in cut ${target.cutId}: ${target.layerId}',
            );
          }
          return (
            cutId: target.cutId,
            layerId: target.layerId,
            layer: cut.layers[index],
            index: index,
          );
        }(),
    ];
    // R28 #14: a cut may end up with NO layers. The floor used to live
    // here as well as in the coordinator's section rules; both are gone —
    // an empty cut is a representable state (the canvas shows its blank
    // paper, and drawing refuses with the R26 #35 notice).
    snapshotRegistry(project);
    // While the rows stand and the table links them: the keys are the raw
    // ones the store holds the cels under.
    final rows = {
      for (final target in _targets!) (target.cutId, target.layerId),
    };
    _handedOn = brushFrameStore?.rekeyFrames(
      linkGroupsWithout(
        project,
        (row) => rows.contains((row.cutId, row.layerId)),
      ).rekeys,
    );
    // One write of the track's conte (F-343): a row of its structure goes
    // from every cut here, cut by cut, and laid between two of them the
    // structure would give it back to the cuts it had gone from.
    repository.asOneConteWrite(() {
      for (final target in _targets!) {
        repository.deleteLayer(cutId: target.cutId, layerId: target.layerId);
      }
    });
    markExecuted();
  }

  @override
  void undoBeforeRegistry() {
    _handedOn?.takeBack();
    // …and comes back to every cut the same way, as one write: laid
    // between two of them, the structure would have given a cut the row
    // that is about to come back to it.
    repository.asOneConteWrite(() {
      for (final target in _targets!) {
        repository.insertLayer(
          cutId: target.cutId,
          layer: target.layer,
          index: target.index,
        );
      }
    });
  }
}
