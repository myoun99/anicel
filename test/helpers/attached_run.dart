import 'package:anicel/src/models/attached_layer_resolve.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart'
    show folderStructureProblem;
import 'package:anicel/src/models/layer_id.dart';

/// Whether [rows], a cut's stack, stands as one may: each folder right above
/// what it holds ([folderStructureProblem]), each attach group in one run
/// (R26 #36), and each row of one on the side of the base it says
/// ([ridersStandOnTheirSides]).
bool rowsStandWhole(List<Layer> rows) =>
    folderStructureProblem(rows) == null &&
    {for (final row in rows) ?row.attachedToLayerId}.every(
      (base) =>
          attachedRun(base, rows).length ==
          attachedGroupMembers(base, rows).length,
    ) &&
    ridersStandOnTheirSides(rows);

/// Whether each row of [rows] that rides a base stands over it or under it
/// as its [Layer.attachedPlacement] says: what a fold of one side takes away
/// (I-175) is what is seen on that side.
bool ridersStandOnTheirSides(List<Layer> rows) => rows.indexed.every((it) {
  final (at, row) = it;
  final base = rows.indexWhere((each) => each.id == row.attachedToLayerId);
  return base == -1 ||
      (at < base) == (row.attachedPlacement == AttachedPlacement.below);
});

/// The one RUN [baseId]'s attach group stands in, in stack order — the rows
/// next to the base, with none of another group between: what a test asks
/// where rows were put down by. Every row of the group, wherever it stands,
/// is `attachedGroupMembers`.
List<Layer> attachedRun(LayerId baseId, List<Layer> layers) => layers.sublist(
  attachedGroupStartIndex(baseId, layers),
  attachedGroupEndIndex(baseId, layers),
);
