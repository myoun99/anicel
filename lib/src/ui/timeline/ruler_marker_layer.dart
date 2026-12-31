import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/ruler_marker.dart';
import '../../models/se_dialogue_spacing.dart';
import '../repaint_props.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_tooltip.dart';
import '../widgets/press_menu_region.dart';
import '../widgets/tick_layer.dart';
import 'axis_turn.dart';
import 'dialogue_fit_text.dart';
import 'press_menu_scope.dart' show MarkerPressMenu, PressMenuScope;
import 'timeline_cut_end_handle.dart' show WholeFramesGrip;
import 'timeline_double_tap.dart';
import 'timeline_drag_preview.dart';
import 'timeline_frame_coordinate_policy.dart' show frameAtVisibleX;
import 'timeline_frame_ruler_painter.dart' show TimelineRulerScale;

/// What a ruler is handed to show its markers, move them and open one
/// (I-169): whose they are ([holder]), the set the project holds
/// ([markers]), the drag channel a step is read off ([dragPreview]), and the
/// session's verbs.
///
/// One value for every ruler that takes markers — the timeline's, the
/// X-sheet's rail and the conte panel's — so the three cannot be handed
/// three halves.
class RulerMarkerHooks {
  const RulerMarkerHooks({
    required this.holder,
    required this.markers,
    required this.dragPreview,
    required this.onBeginDrag,
    required this.onUpdateDrag,
    required this.onEndDrag,
    required this.onCancelDrag,
    required this.onOpen,
    required this.onDelete,
  });

  final RulerMarkerHolder holder;
  final RulerMarkers markers;
  final ValueListenable<TimelineDragPreview?> dragPreview;

  /// Starts a drag of the marker at this place of [markers], the hand down
  /// on this frame of the ruler.
  final bool Function(int index, int frame) onBeginDrag;

  /// Reports the cumulative whole-frame delta since the drag began.
  final ValueChanged<int> onUpdateDrag;
  final VoidCallback onEndDrag;
  final VoidCallback onCancelDrag;

  /// The marker standing over this frame opens, or a new one is made
  /// there: a double click on a marker and its menu's Edit (I-202), on its
  /// first frame; the ruler's menu's add, where none stands (F-670).
  final ValueChanged<int> onOpen;

  /// A marker's menu's Delete (I-202): the marker at this place of
  /// [markers] taken off.
  final ValueChanged<int> onDelete;
}

/// How much of a ruler's breadth its markers stand in: the half the seconds
/// are written in — the top of a ruler that runs across, the leading side of
/// a rail that runs down.
///
/// 🗣️I-169-Q1 (유저 2026-11-13): 「룰러 한 칸에서 위쪽절반은 마크위젯,
/// 아래는 기존처럼 룰러위젯으로 대응하도록 … 룰러위젯 드래그해서 바로바로
/// 움직일수있게」 — a press on a marker is the marker's, and the other half
/// of the cell stays the ruler's to scrub by.
const double rulerMarkerBandShare = 0.5;

/// How far into its ribbon a marker's notch is cut — the bookmark's tail the
/// mock-up drew, the same on a point and on a span (I-169-Q4: 「깃발이랑
/// 동일한 모양으로 옆으로 늘린모양으로. 즉 모양 통일」) — and into the end
/// line's flag, which flies that tail from its pole (H106).
const double rulerMarkerNotchShare = 0.3;

/// A marker's letters: the SE block's law as it stands
/// ([DialogueFitText]), a glyph to a frame.
///
/// 🗣️I-169-Q4 (유저 2026-11-13): 「글자 어느정도 작게해서 넣어서 … 글자는
/// 약간 칸마다 1글자씩 보인단느낌? … 그냥 그런거없이 심플하게 se블록
/// 텍스트에서 쓰는 법 그대로 쓰자」. So a text longer than its marker narrows
/// into it as a dialogue does into its block, and none of it is left out.
const SeDialogueSpacing _letterSpacing = SeDialogueSpacing(komaPerGlyph: 1);
const double _letterSize = 9;

/// Where [marker] stands on the strip [scale] draws: over its frames, in
/// the markers' half of the breadth.
Rect rulerMarkerRect(TimelineRulerScale scale, RulerMarker marker) {
  final axis = scale.axis;
  return rectAlong(
    axis,
    along: (
      from: startAlong(axis, scale.cellRectFor(marker.start)),
      to: endAlong(axis, scale.cellRectFor(marker.endExclusive - 1)),
    ),
    across: (from: 0, to: scale.crossExtent * rulerMarkerBandShare),
  );
}

/// The frame of [scale]'s strip a point of it stands in.
int _frameAt(TimelineRulerScale scale, Offset local) => frameAtVisibleX(
  visibleX: partAlong(scale.axis, local),
  frameStartIndex: scale.frameStartIndex,
  frameCellWidth: scale.metrics.frameCellWidth,
  leadingFrameSpacerWidth: scale.leadingFrameSpacer,
);

/// A ruler's MARKERS, over its strip and under the playhead's writing
/// (I-169): each a ribbon over its frames wearing its text, dragged by the
/// whole-frames grip and opened by a double click on it — and the ruler's
/// press menu, which makes one (F-670), opened by a right click or a double
/// click on a cell no marker stands over (F-709).
///
/// 🗣️I-169-Q1 (유저 2026-11-13): 「룰러는 따로 움직일상황 많으니 층 나눠서
/// 효율적으로 하는건 알아서 맡김」 — on a layer of their own ([TickLayer]): a
/// drag's step lays out and paints the ribbons, and the strip under them,
/// a glyph to every numbered frame, stays as it was recorded.
class RulerMarkerLayer extends StatefulWidget {
  const RulerMarkerLayer({super.key, required this.hooks, required this.scale});

  final RulerMarkerHooks hooks;
  final TimelineRulerScale scale;

  @override
  State<RulerMarkerLayer> createState() => _RulerMarkerLayerState();
}

class _RulerMarkerLayerState extends State<RulerMarkerLayer> {
  RulerMarkerHooks get hooks => widget.hooks;
  TimelineRulerScale get scale => widget.scale;

  /// Whether the press coming down now is a double click's second, on the
  /// cell of its first, where no marker stands — told by the double tap,
  /// which hears it first, to the menu's region, which hears it last.
  bool _menuOnThisPress = false;

  bool _takeMenuOnThisPress(PointerDownEvent _) {
    final opens = _menuOnThisPress;
    _menuOnThisPress = false;
    return opens;
  }

  /// The ruler's cell a press landed in, as the double-click gate keeps it
  /// — the frame panels' one gate ([TimelineDoubleTapGate]).
  ({RulerMarkerHolder ruler, int frame}) _cellAt(Offset local) {
    final cells = (
      frameAt: (Offset at) => _frameAt(scale, at),
      axis: scale.axis,
      cellExtent: () => scale.metrics.frameCellWidth,
    );
    return (
      ruler: hooks.holder,
      frame: _frameAt(scale, timelineDoubleTapAim(local, cells)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 🗣️I-169-Q1: 「룰러 칸 자체 더블클릭하면 편집페이지 열리고 … 마커가
    // 생기고 나서라도 더블클릭은 룰러 칸 자체 더블클릭해서 대응하도록」 — the
    // CELL's, either half of it and a marker's ribbon too. The record half
    // stands OUTSIDE the activation half: a press reaches the deepest
    // handler first, so the first press is read before the second one's
    // record replaces it (the cells' order).
    //
    // ↩️F-670 (유저 2026-12-09): 「룰러 더블클릭으로 열리는거 없애고,
    // 우클릭통해서 마커 추가하는 버튼 두도록」 — a double click opens the
    // marker standing over the cell and makes none where none stands; the
    // ruler's press menu makes one. 🗣️I-202 keeps the marker's: 「마커
    // 이름변경 입구는 우클릭/마커에 대한 더블클릭 만 남김」.
    //
    // 🗣️F-709 (유저 2026-12-15): 「룰러는 한 칸에서 길게 눌러서 좀
    // 고민한다던가 하는 상황 많아서 길게누르기가 아니라 같은칸 더블클릭으로
    // 바꾸고싶음. 우클릭창 여는거」 — where no marker stands, the double
    // click opens the ruler's menu on its second press, as a right click
    // does on its own; a hold opens nothing.
    return PressMenuRegion(
      onMenu: (menuContext, held) =>
          PressMenuScope.maybeOf(menuContext)?.ruler(
            menuContext,
            held,
            add: () => hooks.onOpen(_frameAt(scale, held.at)),
          ) ??
          false,
      opensOnHold: false,
      opensOnPress: _takeMenuOnThisPress,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) => TimelineDoubleTapGate.recordTapDown(
          _cellAt(event.localPosition),
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTapDown: (details) {
            final cell = _cellAt(details.localPosition);
            if (!TimelineDoubleTapGate.acceptsActivation(cell)) {
              return;
            }
            if (hooks.markers.indexAt(cell.frame) != null) {
              hooks.onOpen(cell.frame);
            } else {
              _menuOnThisPress = true;
            }
          },
          onDoubleTap: () {},
          child: _ribbons(),
        ),
      ),
    );
  }

  Widget _ribbons() => TickLayer(
    child: ValueListenableBuilder<TimelineDragPreview?>(
      valueListenable: hooks.dragPreview,
      builder: (context, preview, _) => Stack(
        children: [
          for (final (index, marker) in rulerMarkersUnder(
            preview,
            hooks.holder,
            hooks.markers,
          ).inOrder.indexed)
            Positioned.fromRect(
              key: ValueKey<String>('ruler-marker-$index'),
              rect: rulerMarkerRect(scale, marker),
              child: _RulerMarkerRibbon(
                marker: marker,
                axis: scale.axis,
                cellExtent: scale.metrics.frameCellWidth,
                onBegin: (into) =>
                    hooks.onBeginDrag(index, marker.start + into),
                onUpdate: hooks.onUpdateDrag,
                onEnd: hooks.onEndDrag,
                onCancel: hooks.onCancelDrag,
                onEdit: () => hooks.onOpen(marker.start),
                onDelete: () => hooks.onDelete(index),
              ),
            ),
        ],
      ),
    ),
  );
}

/// One marker as its ruler shows it: the ribbon, its text along it, and the
/// grip the whole of it is.
class _RulerMarkerRibbon extends StatelessWidget {
  const _RulerMarkerRibbon({
    required this.marker,
    required this.axis,
    required this.cellExtent,
    required this.onBegin,
    required this.onUpdate,
    required this.onEnd,
    required this.onCancel,
    required this.onEdit,
    required this.onDelete,
  });

  final RulerMarker marker;
  final Axis axis;
  final double cellExtent;

  /// Starts its drag, the hand down this many frames into it.
  final bool Function(int into) onBegin;
  final ValueChanged<int> onUpdate;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

  /// Its menu's two rows (I-202).
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    // The whole text on a hover: a ribbon a frame wide shows a sliver of it.
    // 🚨The hover alone, as a block marker's: a long press on a marker is
    // its menu's (I-202), which a tooltip's own long press would take.
    return AppTooltip(
      message: marker.text,
      triggerMode: TooltipTriggerMode.manual,
      // 🚨A PRESS ON A MARKER IS THE MARKER'S (the control law): the strong
      // claim, so the ruler's scrub under it stands down and no scroller
      // takes a pull across it.
      child: WholeFramesGrip(
        axis: axis,
        cellExtent: cellExtent,
        cursor: AppCursors.pressWhen(live: true),
        onBegin: onBegin,
        onUpdate: onUpdate,
        onEnd: onEnd,
        onCancel: onCancel,
        child: MarkerPressMenu(
          edit: onEdit,
          delete: onDelete,
          child: CustomPaint(
            painter: RulerMarkerRibbonPainter(
              axis: axis,
              color: rulerMarkerRibbon(marker.color),
            ),
            child: _writing(),
          ),
        ),
      ),
    );
  }

  /// Its text along it, clear of the notch: the letters stand on the
  /// ribbon's whole part.
  Widget _writing() => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      return Stack(
        children: [
          Positioned.fromRect(
            rect: rectAlong(
              axis,
              along: (from: 0, to: extentAlong(axis, size)),
              across: (
                from: _ribbonInset,
                to: extentAcross(axis, size) * (1 - rulerMarkerNotchShare),
              ),
            ),
            child: DialogueFitText(
              text: marker.text,
              axis: axis,
              color: rulerMarkerInk,
              frames: marker.length,
              spacing: _letterSpacing,
              fontSize: _letterSize,
            ),
          ),
        ],
      );
    },
  );
}

/// What a ribbon keeps clear of its box's edges: the ruler's own top line
/// across, and half a pixel at each end so two that touch read as two.
const double _ribbonInset = 1;
const double _ribbonEndInset = 0.5;

/// A ribbon's outline in [box], the box its marker stands in
/// ([rulerMarkerRect]): its frames' breadth, a notch cut into the far edge
/// — the bookmark, on a ruler that runs across and on a rail that runs down
/// alike, over one frame or many (I-169-Q4: 「모양 통일」).
///
/// What paints the ribbon and what writes over it read this one outline
/// ([RulerMarkerRibbonPainter], the ruler's writing layer), so the strip's
/// writing shown on a ribbon ends exactly where the ribbon does.
///
/// [hangsFrom] is how far below the box's top edge the ribbon starts: on a
/// ruler, clear of the ruler's own top line. A block's marker hangs from
/// its block's very edge (0 — 🗣️I-186, 유저 2026-12-08: 「블록마커 위에
/// 블록의 빈공간 보이는데, 그런거 없이 딱 붙여서 빈공간없게」).
Path rulerMarkerOutline(
  Axis axis,
  Rect box, {
  double hangsFrom = _ribbonInset,
}) {
  final along = extentAlong(axis, box.size);
  final across = extentAcross(axis, box.size);
  Offset at(double along, double across) =>
      box.topLeft + offsetAlong(axis, along: along, across: across);
  const from = _ribbonEndInset;
  final to = along - _ribbonEndInset;
  return Path()..addPolygon([
    at(from, hangsFrom),
    at(to, hangsFrom),
    at(to, across),
    at(along / 2, across * (1 - rulerMarkerNotchShare)),
    at(from, across),
  ], true);
}

/// A marker's ribbon, in its colour ([rulerMarkerOutline]). Public for the
/// test probe.
class RulerMarkerRibbonPainter extends CustomPainter with RepaintOnProps {
  RulerMarkerRibbonPainter({required this.axis, required this.color});

  final Axis axis;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      rulerMarkerOutline(axis, Offset.zero & size),
      Paint()..color = color,
    );
  }

  @override
  Object get props => (axis, color);
}
