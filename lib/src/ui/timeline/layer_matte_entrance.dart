import 'package:flutter/material.dart';

import '../../models/layer_id.dart';
import '../widgets/drop_verdict.dart';
import 'axis_turn.dart' show offsetAlong, partAcross, partAlong;
import 'layer_drop_policy.dart' show layerRowsOf;
import 'layer_matte_link.dart';
import 'layer_placement_entrance.dart' show stripPlaceAt;
import 'layer_rail_window.dart' show LayerRailWindow;
import 'property_lane_model.dart' show TimelineDisplayRow;
import 'timeline_edge_auto_pan.dart' show edgeAutoPanApply;
import 'timeline_row_edges.dart';

/// The rows as the place a matte drawn out of a row's button
/// (`LayerMatteButton`) is let go on: the row under it is the one that row
/// is shown through.
///
/// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-19): 「ae는 버튼 드래그해서 다른
/// 행에 두는식으로 마스크 연결 가능하잖아. 그거도 두고싶음」.
///
/// ONE entrance round the rows, and the row it stands on is lit by the rows'
/// own channel — by colour, as a folder a row is dropped into is. It stands
/// round them and not over them, as a file's does (`LayerPlacementEntrance`):
/// a button in them asks it where the buttons of the rows it carries stand
/// ([LayerMatteEntranceState.buttonsOf]).
class LayerMatteEntrance extends StatefulWidget {
  const LayerMatteEntrance({
    super.key,
    required this.rowAxis,
    required this.rows,
    required this.hands,
    required this.child,
  });

  /// The entrance round the rows [context] is in — null for a row only
  /// drawn (the folded panel's).
  static LayerMatteEntranceState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<LayerMatteEntranceState>();

  /// The axis the rows run along: down the rail, across the sheet.
  final Axis rowAxis;

  /// The rows as drawn and where they sit along [rowAxis], read when the
  /// drag moves.
  final ({List<TimelineDisplayRow> rows, TimelineRowEdges edges}) Function()
  rows;

  final LayerMatteHands hands;

  /// The rows, laid from where they begin: its box is the strip [rows]
  /// counts in.
  final Widget child;

  @override
  State<LayerMatteEntrance> createState() => LayerMatteEntranceState();
}

class LayerMatteEntranceState extends State<LayerMatteEntrance> {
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

  /// Told when the rows are carried along under a pointer that stands
  /// still: by their scroll, and by a push of the window their rail stands
  /// in, across them (F-734: a notch over the sheet's headers pushes it, and
  /// the line stayed where the button had been).
  Listenable get rowsMoved => Listenable.merge([
    Scrollable.maybeOf(context, axis: widget.rowAxis)?.position,
    context.findAncestorWidgetOfExactType<LayerRailWindow>()?.rail.offset,
  ]);

  /// Where on the screen the matte button of each of [rows] stands, asked
  /// anew each time it is called: [button] is the one of [pressed], and
  /// stands as far into its row as each does into its own — every row holds
  /// its buttons on its first line. None for a row not drawn, one in a shut
  /// folder.
  ///
  /// Counted from the rows' edges, not asked of the buttons: a row scrolled
  /// out of the view is not built ([TimelineRowEdges.window]), the one the
  /// drag began on as much as another. ⚠️And as the scroll stands them: no
  /// row a section pin holds in view has a matte (`LayerKind.joinsMatte`).
  List<Offset> Function() buttonsOf(
    Iterable<LayerId> rows, {
    required LayerId pressed,
    required Offset button,
  }) {
    final at = _box.globalToLocal(button);
    final across = partAcross(widget.rowAxis, at);
    final into =
        partAlong(widget.rowAxis, at) - (_startsOf([pressed]).firstOrNull ?? 0);
    return () => [
      if (mounted)
        for (final start in _startsOf(rows))
          _box.localToGlobal(
            offsetAlong(
              widget.rowAxis,
              along: start + into,
              across: across,
            ),
          ),
    ];
  }

  RenderBox get _box => context.findRenderObject()! as RenderBox;

  /// Where along them [rows] begin, of those drawn.
  List<double> _startsOf(Iterable<LayerId> rows) {
    final drawn = widget.rows();
    final wanted = rows.toSet();
    return [
      for (final (:rowIndex, :layer) in layerRowsOf(drawn.rows))
        if (wanted.contains(layer.id)) drawn.edges.startOf(rowIndex),
    ];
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
    builder: (context, _, _) => widget.child,
  );
}
