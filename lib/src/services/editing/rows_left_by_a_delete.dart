import '../../models/attached_layer_mount.dart';
import '../../models/attached_layer_resolve.dart';
import '../../models/attached_mode.dart';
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
/// on [side] of it, until a delete or a folder's going — or stands among the
/// rows of it ([emptyFoldersAmongAGroup]).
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
}) => _emptyFolders(
  after,
  cuts,
  (cutId, folder, now) =>
      _groupLeft(folder, was: requireCut(before, cutId).layers, now: now),
);

/// The folders of [cuts] with no row in them that stand among the rows of an
/// attach group, of it or not: each cut's bottom to top, a folder above those
/// in it.
///
/// A group is one run, and a drag can leave a folder inside one: the last of
/// the rows it was of the group by carried off it, or rows from both sides of
/// it let go on a base together.
List<FolderLeftEmpty> emptyFoldersAmongAGroup(
  Project project, {
  required Iterable<CutId> cuts,
}) => _emptyFolders(
  project,
  cuts,
  (_, folder, layers) => attachGroupAround(folder, layers),
);

/// [folder] riding [base] of [layers] itself on [side] of it, as one that
/// holds no row of the group is of it (F-139) — null where it is of a group
/// already, or [base] is not there.
///
/// ⛔Nor on its cut's [conte]: that group is laid from the track's structure,
/// which has an empty folder step out of it. ↩️Hung on it, one the structure
/// had given the cut was a row of the group and was taken away with the step,
/// and the undo, which had it to let go of, threw (상담 2027-01-01).
LayerAttachment? folderKeptInItsGroup(
  LayerId folder,
  List<Layer> layers, {
  required AttachGroupSide group,
  required LayerId? conte,
}) =>
    switch ((layers.byId(folder), layers.byId(group.base))) {
      (final row?, final base?)
          when attachGroupBaseOf(row, layers) == null && base.id != conte =>
        attachmentForMount(
          standaloneRow: row,
          base: base,
          placement: group.side,
          mode: AttachedMode.free,
        ),
      _ => null,
    };

/// [layers] with each folder a write left empty among an attach group's rows
/// riding its base ([folderKeptInItsGroup]) — for a write that lays a cut's
/// rows whole, as a merge does. The outermost first: what is in one that
/// rides is of its group.
List<Layer> foldersKeptAmongTheirGroups(
  List<Layer> layers, {
  required LayerId? conte,
}) {
  var laid = layers;
  for (final folder in [...layers.folderLayers].reversed) {
    final group = _holdsNoRow(folder, laid)
        ? attachGroupAround(folder, laid)
        : null;
    final riding = group == null
        ? null
        : folderKeptInItsGroup(folder.id, laid, group: group, conte: conte);
    if (riding != null) {
      laid = [
        for (final row in laid)
          if (row.id == folder.id) riding.applyTo(row) else row,
      ];
    }
  }
  return laid;
}

bool _holdsNoRow(Layer folder, List<Layer> layers) =>
    layers.subtreeMembersOf(folder.id).every((row) => row.kind.groupsLayers);

/// An attach group by its base, and a side of it.
typedef AttachGroupSide = ({LayerId base, AttachedPlacement side});

/// The folders of [cuts] with no row in them that [groupOf] finds an attach
/// group for, each cut's bottom to top.
List<FolderLeftEmpty> _emptyFolders(
  Project project,
  Iterable<CutId> cuts,
  AttachGroupSide? Function(CutId cutId, Layer folder, List<Layer> layers)
  groupOf,
) => [
  for (final cutId in cuts)
    if (requireCut(project, cutId).layers case final layers)
      for (final folder in layers.folderLayers)
        if (_holdsNoRow(folder, layers))
          if (groupOf(cutId, folder, layers) case (:final base, :final side)?)
            (cutId: cutId, layerId: folder.id, base: base, side: side),
];

/// The attach group [folder] stands among the rows of in [layers], with rows
/// of it on both sides, and the side of its base that is — none: null.
AttachGroupSide? attachGroupAround(Layer folder, List<Layer> layers) {
  Set<LayerId> groupsOf(Iterable<Layer> rows) => {
    for (final row in rows) attachGroupBaseOf(row, layers) ?? row.id,
  };
  final at = layers.indexOf(folder);
  final base = groupsOf(
    layers.take(at),
  ).intersection(groupsOf(layers.skip(at + 1))).firstOrNull;
  return base == null
      ? null
      : (
          base: base,
          side: layers.take(at).any((row) => row.id == base)
              ? AttachedPlacement.above
              : AttachedPlacement.below,
        );
}

AttachGroupSide? _groupLeft(
  Layer folder, {
  required List<Layer> was,
  required List<Layer> now,
}) {
  final stood = was.byId(folder.id);
  final base = stood == null ? null : attachGroupBaseOf(stood, was);
  if (stood == null ||
      base == null ||
      attachOrganizerBaseOf(stood, was) == null &&
          attachGroupBaseOf(folder, now) != null) {
    return null;
  }
  return (base: base, side: attachGroupSideOf(stood, was)!);
}
