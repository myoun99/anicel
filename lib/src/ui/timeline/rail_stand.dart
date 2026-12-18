import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../models/layer_id.dart';
import '../../models/timeline_row_address.dart';
import 'berth_row.dart';

/// WHERE THE STAND IS, FOR THE ROWS OF A RAIL — heard once, above them: the
/// LAYER stood on over a grid, whose rows are layers, and the ROW stood on
/// over the conte's rail, whose rows are addresses of their own.
///
/// 🔬I-22-rest (11-01, S5_BA 컷352, 디버그): a stand changes one colour on
/// two rows, and no grid is built again for it. So a row asks here whether
/// it is the one stood on ([standsOnRow]), by the layer it stands for now,
/// and only the plates of the two rows the stand moved between hear it.
///
/// ⛔One listener, above the rows: one on each row would be a State in
/// every row, which the row body may not have (`RowPlate`'s chain,
/// a_row_body_is_light_boxes_test).
///
/// ⚠️A row asks by the layer it stands for, so a cut switch builds each kept
/// row's plate, as it does its eye: one build a row, and a plate is one box.
/// Told by what the grid builds, as it was, the rows would have to be laid
/// again at every stand, about 2ms where this is two plates.
///
/// 🔬The conte's rail was told so until 12-19 (card
/// a-conte-rail-pick-builds-the-host-and-the-canvas): a row
/// picked on it built its whole host, 323 of the pick's 600 builds, for a
/// colour on two rows.
class RailStand<K extends Object> extends StatelessWidget {
  const RailStand({super.key, required this.stood, required this.child});

  final ValueListenable<K?> stood;
  final Widget child;

  /// Whether the row at [context] is the one stood on — [context] rebuilt
  /// when it stops or starts being: the row of [address], or the layer its
  /// berth wears where it is given none. Null where no kept row stands
  /// above or no rail does (a row told by what builds it).
  ///
  /// ⛔The berth is heard only under a grid's stand. 🔬Card
  /// a-cut-change-rebuilds-the-conte-seats-looking-up-every-layer (12-09):
  /// the conte panel's rail has none — its rows are lit by their own
  /// addresses, as what builds them says — yet its plates heard which
  /// layer each conte seat and the camera row wore, the cut stood in's, so
  /// every cut a scrub crossed built each of their plates and painted each
  /// label again whole, its names and its chips, for an answer of null.
  static bool? standsOnRow(
    BuildContext context, {
    TimelineRowAddress? address,
  }) {
    if (address != null) {
      return _standsOn<TimelineRowAddress>(context, address);
    }
    if (context.getInheritedWidgetOfExactType<_Stood<LayerId>>() == null) {
      return null;
    }
    final layerId = BerthRow.of(context)?.id;
    return layerId == null ? null : _standsOn<LayerId>(context, layerId);
  }

  static bool? _standsOn<K extends Object>(BuildContext context, K row) {
    final stand = InheritedModel.inheritFrom<_Stood<K>>(context, aspect: row);
    return stand == null ? null : stand.row == row;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<K?>(
    valueListenable: stood,
    builder: (context, row, child) => _Stood<K>(row: row, child: child!),
    child: child,
  );
}

/// The stand as its dependents ask it: each by what its row is, so a stand
/// wakes the row it left and the row it reached.
class _Stood<K extends Object> extends InheritedModel<K> {
  const _Stood({required this.row, required super.child});

  final K? row;

  @override
  bool updateShouldNotify(_Stood<K> oldWidget) => oldWidget.row != row;

  @override
  bool updateShouldNotifyDependent(
    _Stood<K> oldWidget,
    Set<K> dependencies,
  ) => dependencies.contains(oldWidget.row) || dependencies.contains(row);
}
