import 'package:flutter/foundation.dart' show listEquals;

import 'conte_key.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'project.dart';

/// How a row stands in its cut's stack: the folder it is filed in, and the
/// row of the conte's structure it is ([Layer.conteKey]).
typedef RowStanding = ({LayerId id, LayerId? folderId, ConteKey? conteKey});

/// How the rows of cuts stand, each cut's bottom to top.
typedef StacksStanding = Map<CutId, List<RowStanding>>;

/// How the cuts whose rows laying [written] into [laid] moved stood
/// [before]: the rows' order, their folders, and which of the structure's
/// they were (`trackWithItsConteLaid`).
///
/// The undo of the write that was laid puts them back
/// (`RepositoryStepScope`): its own commands put back what they wrote, and
/// the laying says anew where a row stands - of what the structure holds
/// then. ↩️Left to the laying, a folder of the cut's own that the structure
/// had let go of stayed out of it, and the structure gave the cut another
/// beside it; rows the laying had filed in a folder it gave went to the
/// folder over that one (the save's random hands, 2027-01-01).
StacksStanding stacksLaidAnew(Project? before, Project written, Project laid) {
  if (identical(written, laid)) {
    return const {};
  }
  final was = cutsOfEveryTimelineById(before);
  final wrote = cutsOfEveryTimelineById(written);
  return {
    for (final cut in cutsOfEveryTimelineById(laid).values)
      if ((was[cut.id], wrote[cut.id]) case (final old?, final own?)
          when !identical(own, cut) &&
              !listEquals(_standingOf(own), _standingOf(cut)))
        cut.id: _standingOf(old),
  };
}

/// [cut] with its rows standing as [stood] says - itself where they do, or
/// where it holds another row than those, or is without one.
Cut cutStandingAs(Cut cut, List<RowStanding> stood) {
  final rows = {for (final row in cut.layers) row.id: row};
  if (rows.length != stood.length ||
      !stood.every((row) => rows.containsKey(row.id)) ||
      listEquals(_standingOf(cut), stood)) {
    return cut;
  }
  return cut.copyWith(
    layers: [
      for (final (:id, :folderId, :conteKey) in stood)
        rows[id]!.copyWith(folderId: folderId, conteKey: conteKey),
    ],
  );
}

List<RowStanding> _standingOf(Cut cut) => [
  for (final Layer(:id, :folderId, :conteKey) in cut.layers)
    (id: id, folderId: folderId, conteKey: conteKey),
];
