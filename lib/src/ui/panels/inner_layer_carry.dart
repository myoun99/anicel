import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../input/control_press_claim.dart' show pointerIsStillOn;
import '../session/cel_layer_verbs.dart' show CelNodeHeld;
import '../timeline/layer_rail_columns.dart' show layerRailNameIndent;
import '../widgets/carry_edge_pan.dart';
import '../widgets/icon_button_box.dart' show FaceGround;
import '../widgets/owning_draggable.dart';
import 'layer_panel_lines.dart' show LayerPanelLaid;

/// Where a layer carried inside its cel would land if let go now: the place
/// [to] in the cel without it ([CelLayersEdited.moved]), under [line] lines
/// of the panel, [depth] folders in.
typedef InnerLayerDrop = ({CelNodePlace to, int line, int depth});

/// What a carry is aimed at: the line under the hand, how far down it the
/// hand is — 0 its top, 1 its bottom —, and what stands there.
typedef InnerLayerAim = ({int line, double down, CelNodeHeld held});

/// Where [carried], of [layers], lands aimed at [aim]: over what stands
/// there or under it, by the half of its line the hand is on — the lower
/// half of a folder is the top of what it holds. Null where that is no other
/// place, or none of its cel: a cel's layers go nowhere but in it.
InnerLayerDrop? innerLayerDropAt(
  CelLayers layers,
  CelNodeHeld carried,
  InnerLayerAim aim,
) {
  final (row: _, cel: _, :at) = aim.held;
  if (aim.held.row != carried.row ||
      aim.held.cel != carried.cel ||
      at.isEmpty ||
      _isIn(at, carried.at)) {
    return null;
  }
  final over = aim.down < 0.5;
  final gap = switch (layers.nodeAt(at)) {
    null => null,
    CelFolder(:final nodes) when !over => [...at, nodes.length],
    _ => [...at.take(at.length - 1), at.last + (over ? 1 : 0)],
  };
  if (gap == null) return null;
  final to = _without(carried.at, gap);
  return listEquals(to, carried.at)
      ? null
      : (to: to, line: aim.line + (over ? 0 : 1), depth: gap.length - 1);
}

/// Whether [place] is [node] or something it holds.
bool _isIn(CelNodePlace place, CelNodePlace node) =>
    place.length >= node.length &&
    listEquals(place.sublist(0, node.length), node);

/// The gap [gap] of the cel as it stands, in the cel without what stands at
/// [taken]: one lower wherever that stood under it.
CelNodePlace _without(CelNodePlace taken, CelNodePlace gap) {
  final last = taken.length - 1;
  final shifts =
      gap.length > last &&
      listEquals(gap.sublist(0, last), taken.sublist(0, last)) &&
      gap[last] > taken[last];
  return [
    for (final (depth, at) in gap.indexed)
      if (depth == last && shifts) at - 1 else at,
  ];
}

/// The part of an inner layer's row it is carried by — its name: a drag that
/// leaves it carries [held] ([OwningDraggable.stillOnTheThing]), and the
/// list pans under it ([CarryEdgePan]). Where the hand is is where the drag
/// says it is: what it is over is asked by the hand, not by what it holds.
class InnerLayerGrip extends StatelessWidget {
  const InnerLayerGrip({super.key, required this.held, required this.child});

  final CelNodeHeld held;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => OwningDraggable<CelNodeHeld>(
      data: held,
      stillOnTheThing: (global) => pointerIsStillOn(context, global),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: FaceGround(
        ground: null,
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: room,
            child: Opacity(opacity: 0.85, child: child),
          ),
        ),
      ),
      onDragStarted: () => CarryEdgePan.of(context)?.carrying = true,
      onDragEnd: (_) => CarryEdgePan.of(context)?.carrying = false,
      child: child,
    ),
  );
}

/// The lines of the layer panel ([child], laid as [laid] says) with an inner
/// layer carried over them: a line where it would land ([innerLayerDropAt]),
/// and there let go, [onMoved].
class InnerLayersCarried extends StatefulWidget {
  const InnerLayersCarried({
    super.key,
    required this.laid,
    required this.namesAt,
    required this.onMoved,
    required this.child,
  });

  final LayerPanelLaid laid;

  /// Where the rows' names start.
  final double namesAt;
  final void Function(CelNodeHeld carried, CelNodePlace to) onMoved;
  final Widget child;

  @override
  State<InnerLayersCarried> createState() => _InnerLayersCarriedState();
}

class _InnerLayersCarriedState extends State<InnerLayersCarried> {
  final ValueNotifier<InnerLayerDrop?> _drop = ValueNotifier(null);

  @override
  void dispose() {
    _drop.dispose();
    super.dispose();
  }

  InnerLayerDrop? _dropOf(CelNodeHeld carried, Offset hand) {
    final laid = widget.laid;
    if (hand.dy < 0 || hand.dy >= laid.lineEdges.total) return null;
    final down = hand.dy / laid.lineEdges.extentOf(0);
    final line = down.floor();
    final (:row, :cel, :at) = laid.lines[line];
    final layer = laid.rows[row].layer;
    final layers = layer.frameById(carried.cel)?.layers;
    return cel == null || layers == null
        ? null
        : innerLayerDropAt(layers, carried, (
            line: line,
            down: down - line,
            held: (row: layer.id, cel: cel.cel, at: at),
          ));
  }

  @override
  Widget build(BuildContext context) => DragTarget<CelNodeHeld>(
    onMove: (carried) => _drop.value = _dropOf(
      carried.data,
      (context.findRenderObject()! as RenderBox).globalToLocal(carried.offset),
    ),
    onLeave: (_) => _drop.value = null,
    onAcceptWithDetails: (carried) {
      final drop = _drop.value;
      _drop.value = null;
      if (drop != null) widget.onMoved(carried.data, drop.to);
    },
    builder: (context, _, _) => Stack(
      children: [
        Positioned.fill(child: widget.child),
        ValueListenableBuilder<InnerLayerDrop?>(
          valueListenable: _drop,
          builder: (context, drop, _) => drop == null
              ? const SizedBox.shrink()
              : InnerLayerDropLine(
                  drop: drop,
                  names: widget.namesAt,
                  top: drop.line * widget.laid.lineEdges.extentOf(0),
                ),
        ),
      ],
    ),
  );
}

/// The line a carried layer would land on.
class InnerLayerDropLine extends StatelessWidget {
  const InnerLayerDropLine({
    super.key,
    required this.drop,
    required this.names,
    required this.top,
  });

  final InnerLayerDrop drop;

  /// Where the rows' names start, and the line down the list.
  final double names;
  final double top;

  static const double _thickness = 2;

  @override
  Widget build(BuildContext context) => Positioned(
    left: names + layerRailNameIndent(drop.depth),
    right: 0,
    top: top - _thickness / 2,
    height: _thickness,
    child: IgnorePointer(
      child: ColoredBox(color: Theme.of(context).colorScheme.primary),
    ),
  );
}
