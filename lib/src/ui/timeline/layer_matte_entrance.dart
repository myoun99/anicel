import 'package:flutter/material.dart';

import '../../models/layer_id.dart';
import '../widgets/drop_verdict.dart';
import 'layer_matte_button.dart';
import 'layer_placement_entrance.dart' show stripPlaceAt;
import 'property_lane_model.dart' show TimelineDisplayRow;
import 'timeline_edge_auto_pan.dart' show edgeAutoPanApply;
import 'timeline_row_edges.dart';

/// The rows as the place a matte drawn out of a row's button
/// ([LayerMatteButton]) is let go on: the row under it is the one that row
/// is shown through.
///
/// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-19): 「ae는 버튼 드래그해서 다른
/// 행에 두는식으로 마스크 연결 가능하잖아. 그거도 두고싶음」.
///
/// ONE entrance over the rows, as a file's is (`LayerPlacementEntrance`),
/// and the row it stands on is lit by the rows' own channel — by colour,
/// as a folder a row is dropped into is.
class LayerMatteEntrance extends StatefulWidget {
  const LayerMatteEntrance({
    super.key,
    required this.rowAxis,
    required this.rows,
    required this.hands,
  });

  /// The axis the rows run along: down the rail, across the sheet.
  final Axis rowAxis;

  /// The rows as drawn and where they sit along [rowAxis], read when the
  /// drag moves.
  final ({List<TimelineDisplayRow> rows, TimelineRowEdges edges}) Function()
  rows;

  final LayerMatteHands hands;

  @override
  State<LayerMatteEntrance> createState() => _LayerMatteEntranceState();
}

class _LayerMatteEntranceState extends State<LayerMatteEntrance> {
  /// Where the drag stood last — how far it moves is what reaches into the
  /// edge of the view ([edgeAutoPanApply]).
  Offset? _last;

  /// The row under [globalPosition] if it can lend [drag]'s row its shape —
  /// a lane's, its layer's.
  LayerId? _lentAt(LayerMatteDrag drag, Offset globalPosition) {
    final drawn = widget.rows();
    final at = drawn.edges.rowAt(
      stripPlaceAt(context, widget.rowAxis, globalPosition),
    );
    final under = at == null ? null : drawn.rows[at].layer.id;
    return widget.hands.rowsFor(drag.row).any((row) => row.id == under)
        ? under
        : null;
  }

  void _moved(DragTargetDetails<LayerMatteDrag> details) {
    final at = details.offset;
    final last = _last;
    _last = at;
    // Panned here rather than by the button: the row it stands in may
    // scroll out of the view it is drawn from.
    if (last != null) {
      edgeAutoPanApply(
        context: context,
        update: DragUpdateDetails(globalPosition: at, delta: at - last),
        axis: widget.rowAxis,
      );
    }
    final lent = _lentAt(details.data, at);
    DropVerdictScope.maybeOf(context)?.value = lent != null;
    widget.hands.over(lent);
  }

  /// It left the rows, or was let go on them.
  void _ended() {
    _last = null;
    DropVerdictScope.maybeOf(context)?.value = null;
    widget.hands.over(null);
  }

  @override
  Widget build(BuildContext context) => DragTarget<LayerMatteDrag>(
    onMove: _moved,
    onLeave: (_) => _ended(),
    onAcceptWithDetails: (details) {
      final lent = _lentAt(details.data, details.offset);
      _ended();
      if (lent != null) {
        widget.hands.pick(details.data.row, lent);
      }
    },
    // Nothing of its own: the rows under it keep every pointer.
    builder: (context, _, _) => const SizedBox.expand(),
  );
}
