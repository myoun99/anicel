import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/timeline_row_address.dart'
    show CelNodeHeld, CelNodeRowAddress, SelectableRowAddress;
import '../editor_session_manager.dart';
import '../timeline/layer_rail_columns.dart' show layerRailNameIndent;
import '../timeline/layer_row_drag.dart';
import 'layer_panel_lines.dart' show LayerPanelLaid;

/// Where a layer carried inside its cel would land if let go now: the place
/// [to] in the cel without it ([CelLayersEdited.moved]), under [line] lines
/// of the panel, [depth] folders in.
typedef InnerLayerDrop = ({CelNodePlace to, int line, int depth});

/// What a carry is aimed at: the line under the hand, how far down it the
/// hand is — 0 its top, 1 its bottom —, and what stands there.
typedef InnerLayerAim = ({int line, double down, CelNodeHeld held});

/// Where [carried], all of one cel and its [layers], lands aimed at [aim]: over what stands there or under
/// it, by the half of its line the hand is on — the lower half of a folder is
/// the top of what it holds. Null where that is no other place, or none of
/// its cel.
InnerLayerDrop? innerLayerDropAt(
  CelLayers layers,
  List<CelNodeHeld> carried,
  InnerLayerAim aim,
) {
  final (row: _, cel: _, :at) = aim.held;
  final taken = celPlacesTaken(carried.map((held) => held.at));
  if (carried.any((held) => aim.held.row != held.row) ||
      carried.any((held) => aim.held.cel != held.cel) ||
      at.isEmpty ||
      taken.any((place) => celPlaceIsIn(at, place))) {
    return null;
  }
  final over = aim.down < 0.5;
  final gap = switch (layers.nodeAt(at)) {
    null => null,
    CelFolder(:final nodes) when !over => [...at, nodes.length],
    _ => [...at.take(at.length - 1), at.last + (over ? 1 : 0)],
  };
  if (gap == null) return null;
  final to = celGapWithout(taken, gap);
  return identical(layers.moved(taken, to), layers)
      ? null
      : (to: to, line: aim.line + (over ? 0 : 1), depth: gap.length - 1);
}

/// An inner layer carried over the lines of the layer panel by the drag every
/// row of a rail is carried by ([LayerRowDragTarget]): what is held, where it
/// would land ([innerLayerDropAt]), and there let go, [onMoved].
///
/// 🗣️F-760 (유저 2027-01-01): 「어떤때는 레이어 드래그시작하고, 일반적으로는
/// 패널 스크롤되고 이러니까」. ↩️A drag of its own, off the name alone, began
/// once the hand LEFT the name — which a pull along it did not for as long as
/// the name is, and one down it did at once — and until then the list was
/// free to scroll by it.
///
/// Which of them is held is the rows' own law too: a drag begun on a line
/// selected carries what is selected in its cel, one begun on another sweeps
/// a selection — F-759 (유저 2027-01-01): 「타임라인꺼 그대로 써서 통일」.
final class InnerLayerCarry {
  InnerLayerCarry(this._session, {required this.standing});

  final EditorSessionManager _session;

  /// The line stood on, which a Shift press sweeps from (I-182).
  final SelectableRowAddress Function() standing;

  /// Where what is held would land — null while nothing is, or nowhere.
  ValueListenable<InnerLayerDrop?> get drop => _drop;
  final ValueNotifier<InnerLayerDrop?> _drop = ValueNotifier(null);
  final ValueNotifier<LayerRowDragState?> _lifted = ValueNotifier(null);
  List<CelNodeHeld> _held = const [];

  /// The layers of the cel what is held was taken off, as they stood then.
  ///
  /// 🚨What is held is held by its PLACES, and a place is one of these
  /// layers' alone ([CelNodePlace]): once the cel holds others, the hand
  /// holds nothing, and lets go of nothing. ↩️A Delete pressed under the hand
  /// took what it held, and the layer that moved up into its place was
  /// carried off in its stead (상담 2027-01-01, F-759).
  CelLayers? _takenOff;

  static SelectableRowAddress _lineOf(LayerRowDragSubject subject) =>
      (subject as KeyRowSubject).key as SelectableRowAddress;

  /// What the lines' drags tell.
  late final TimelineRowDragHooks hooks = TimelineRowDragHooks(
    drag: _lifted,
    // The line it lands on is drawn over all of them ([InnerLayersCarried]),
    // and no row draws one.
    onBegin: (subject) {
      _takenOff = switch (_lineOf(subject)) {
        CelNodeRowAddress(:final held) => _layersNow(held),
        _ => null,
      };
      _lifted.value = LayerRowDragState(
        subject: subject,
        caretSlot: -1,
        legal: false,
      );
    },
    onUpdate: (_, _, {pointer}) {},
    onRowTarget: (_, _, _) {},
    onEffectUpdate: (_, _, {onRow}) {},
    onEnd: () {
      final (held, drop) = (_held, _drop.value);
      final stands = held.isNotEmpty && _standsAsTaken(held.first);
      _letGo();
      if (drop != null && stands) _session.celLayers.move(held, drop.to);
    },
    onCancel: _letGo,
    isInRowSelection: (subject) =>
        _session.rowSelectionVerbs.rowIsSelected(_lineOf(subject)),
    onSelectBegin: (subject) =>
        _session.rowSelectionVerbs.beginRowSelection(_lineOf(subject)),
    onShiftSelectBegin: (subject) => _session.rowSelectionVerbs
        .beginRowSelectionFrom(standing(), _lineOf(subject)),
    onSelectEnd: _session.rowSelectionVerbs.endRowSelection,
  );

  /// What a drag begun on [held] carries: what is selected of its cel.
  List<CelNodeHeld> carriedBy(CelNodeHeld held) => [
    for (final it in _session.rowSelectionVerbs.celNodesActedOnBy(held))
      if (it.row == held.row && it.cel == held.cel && it.at.isNotEmpty) it,
  ];

  CelLayers? _layersNow(CelNodeHeld held) =>
      _session.layerById(held.row)?.frameById(held.cel)?.layers;

  /// Whether the cel of [held] holds the very layers it was taken off.
  bool _standsAsTaken(CelNodeHeld held) =>
      _takenOff != null && identical(_layersNow(held), _takenOff);

  void _letGo() {
    _held = const [];
    _takenOff = null;
    _drop.value = null;
    _lifted.value = null;
  }

  /// The hand that took [held] off the [from]th line of [laid] is [steps]
  /// gaps from it, on the line [inRow] from it
  /// ([LayerRowDragTarget.onCrossed]).
  void crossed(
    LayerPanelLaid laid,
    CelNodeHeld held, {
    required int from,
    required ({int steps, int inRow}) hand,
  }) {
    final (:steps, :inRow) = hand;
    final stands = _standsAsTaken(held);
    _held = stands ? carriedBy(held) : const [];
    final line = from + inRow;
    if (!stands || from < 0 || line < 0 || line >= laid.lines.length) {
      _drop.value = null;
      return;
    }
    // Over the line the hand is on where the gap it is nearest is that one's
    // own, under it where it is the next one's.
    final gap = steps > 0 ? steps + 1 : (steps < 0 ? steps : inRow.sign);
    final (:row, :cel, :at) = laid.lines[line];
    final layer = laid.rows[row].layer;
    final layers = layer.frameById(held.cel)?.layers;
    _drop.value = cel == null || at == null || layers == null
        ? null
        : innerLayerDropAt(layers, _held, (
            line: line,
            down: gap <= inRow ? 0 : 1,
            held: (row: layer.id, cel: cel.cel, at: at),
          ));
  }

  void dispose() {
    _drop.dispose();
    _lifted.dispose();
  }
}

/// The lines of the layer panel ([child], each [extent] tall) with a line
/// where what [carry] holds would land.
class InnerLayersCarried extends StatelessWidget {
  const InnerLayersCarried({
    super.key,
    required this.carry,
    required this.extent,
    required this.namesAt,
    required this.child,
  });

  final InnerLayerCarry carry;
  final double extent;

  /// Where the rows' names start.
  final double namesAt;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: child),
      ValueListenableBuilder<InnerLayerDrop?>(
        valueListenable: carry.drop,
        builder: (context, drop, _) => drop == null
            ? const SizedBox.shrink()
            : InnerLayerDropLine(
                drop: drop,
                names: namesAt,
                top: drop.line * extent,
              ),
      ),
    ],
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
