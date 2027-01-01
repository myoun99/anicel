import '../../models/attached_layer_resolve.dart';
import '../../models/attached_placement.dart';
import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../project_lookup.dart';

/// The rows of [project] that ride one of [going], rows a delete takes, and
/// do not go themselves.
///
/// A delete takes a base with the rows riding it in the cut it is made in,
/// and each from every cut it is linked into — but a linked cut may hang
/// other rows on that base (겸용 변경 pairs two cuts' rows and moves none).
/// Those are let go of there, with the blocks they are seen with.
///
/// ↩️They were left riding a base that was gone: a synced one showed none of
/// its drawings from then on (01-01, the save's random hands).
List<({CutId cutId, LayerId layerId})> ridersLeftBy(
  Project project,
  Set<({CutId cutId, LayerId layerId})> going,
) => [
  for (final cutId in {for (final row in going) row.cutId})
    for (final Layer(:id, :attachedToLayerId)
        in requireCut(project, cutId).layers)
      if (attachedToLayerId case final base?
          when going.contains((cutId: cutId, layerId: base)) &&
              !going.contains((cutId: cutId, layerId: id)))
        (cutId: cutId, layerId: id),
];

/// A folder of [cutId] with no row in it, that stood in [base]'s attach group,
/// on [side] of it, until a delete or a folder's going.
typedef FolderLeftEmpty = ({
  CutId cutId,
  LayerId layerId,
  LayerId base,
  AttachedPlacement side,
});

/// The folders of [cuts] that stood in an attach group in [before] by rows
/// that are gone from [after] — the last each held, or the last of the
/// folder it is in — or by that folder, gone itself: each cut's bottom to
/// top, a folder above those in it.
///
/// ⛔Not one that was empty already and stands in its group still.
List<FolderLeftEmpty> foldersLeftEmpty({
  required Project before,
  required Project after,
  required Iterable<CutId> cuts,
}) => [
  for (final cutId in cuts)
    for (final folder in requireCut(after, cutId).layers.folderLayers)
      if (_groupLeft(
            folder,
            was: requireCut(before, cutId).layers,
            now: requireCut(after, cutId).layers,
          )
          case (:final base, :final side)?)
        (cutId: cutId, layerId: folder.id, base: base, side: side),
];

({LayerId base, AttachedPlacement side})? _groupLeft(
  Layer folder, {
  required List<Layer> was,
  required List<Layer> now,
}) {
  final stood = was.byId(folder.id);
  final base = stood == null ? null : attachGroupBaseOf(stood, was);
  if (stood == null ||
      base == null ||
      now.subtreeMembersOf(folder.id).any((row) => !row.kind.groupsLayers) ||
      attachOrganizerBaseOf(stood, was) == null &&
          attachGroupBaseOf(folder, now) != null) {
    return null;
  }
  return (base: base, side: attachGroupSideOf(stood, was)!);
}
