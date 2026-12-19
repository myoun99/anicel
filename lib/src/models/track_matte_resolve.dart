/// Which row a matte takes its shape from as its cut's rows stand — asked
/// alike by the picture, the rail and the exports, of the stack the row is
/// in.
library;

import 'layer.dart';
import 'layer_kind.dart' show LayerKind;
import 'track_matte.dart';

/// The matte [row] of the stack [rows] is shown through, or null for none
/// ([Layer.matte]) — on a row that can have one ([LayerKind.joinsMatte]),
/// naming another row of the stack that draws a picture ([matteRowsOf]).
///
/// ⛔A matte naming no row there — the one it named deleted, the row pasted
/// into another cut — is none: After Effects lets go of it. Asked here, not
/// cleaned up at each verb that deletes a row, so an undo has it back.
TrackMatte? trackMatteOf(List<Layer> rows, Layer row) => switch (row.matte) {
  final matte?
      when row.kind.joinsMatte &&
          matteRowsOf(rows, row).any((lent) => lent.id == matte.row) =>
    matte,
  _ => null,
};

/// The rows of [rows] that can lend [row] their shape ([TrackMatte.row]), as
/// they stand in the stack: every other row with a picture
/// ([LayerKind.joinsMatte]).
Iterable<Layer> matteRowsOf(List<Layer> rows, Layer row) => rows.where(
  (lent) => lent.id != row.id && lent.kind.joinsMatte,
);
