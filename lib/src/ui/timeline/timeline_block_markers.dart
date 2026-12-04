import 'package:flutter/material.dart';

import '../../models/block_marker.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../repaint_props.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_tooltip.dart';
import 'axis_turn.dart';
import 'ruler_marker_layer.dart' show rulerMarkerOutline;
import 'timeline_beat_lines.dart' show timelineBlockPaperShape;
import 'timeline_cut_end_handle.dart' show WholeFramesGrip;
import 'timeline_frame_geometry.dart';
import 'timeline_frame_span_layout.dart';

/// Where a block MARKER stands across its row (I-186): in the part of the
/// row's [writing] band past a word of [wordExtent] centred in it — under
/// the block's name, its cel number and its dot, which stay to be read.
///
/// 🗣️I-186-Q1 (유저 2026-12-04, C with a note): 「그 리본의 홈을 더 올려서
/// B처럼 할수있나? 즉 이름보단 아래있어서 이름 보이게하면서 모양은 B? 블록
/// 실루엣 안나가고 딱맞는 그런거 알아서」 — the ruler marker's ribbon (B),
/// under the name rather than over it, inside the block's silhouette.
({double from, double to}) timelineBlockMarkerAcross(
  ({double from, double to}) writing, {
  required double wordExtent,
}) => (from: (writing.from + writing.to + wordExtent) / 2, to: writing.to);

/// The markers [layer]'s blocks hold on the frames of [frameStartIndex,
/// frameEndIndexExclusive) (I-186): one ribbon over each one's cell, the
/// ruler marker's own ([rulerMarkerOutline]) in its colour, across where
/// [across] says, cut to its block's paper.
///
/// A hover on one shows its words, and it is dragged by the whole-frames
/// grip as a ruler's marker is (I-186-Q3), through the verbs its panel
/// hands down ([BlockMarkerDragScope]). Laid inside its row's presses
/// (`timelineRowCellsPaintArea`), a tap on it is its cell's.
List<Widget> timelineRowBlockMarkers({
  required Layer layer,
  required int frameStartIndex,
  required int frameEndIndexExclusive,
  required TimelineFrameGeometryHandle geometry,
  required double crossAxisExtent,
  required ({double from, double to}) across,
  required Axis axis,
  String keyPrefix = 'timeline',
}) => [
  for (final MapEntry(key: start, value: block) in layer.timeline.entries)
    if (!block.ghost)
      for (final MapEntry(key: offset, value: marker) in block.markers.entries)
        if (start + offset >= frameStartIndex &&
            start + offset < frameEndIndexExclusive)
          TimelineFrameSpan(
            placement: TimelineFrameSpanPlacement(
              startIndex: start + offset,
              endIndexExclusive: start + offset + 1,
            ),
            child: KeyedSubtree(
              key: ValueKey<String>(
                '$keyPrefix-block-marker-${layer.id}-${start + offset}',
              ),
              child: _BlockMarkerRibbon(
                marker: marker,
                layerId: layer.id,
                painter: BlockMarkerRibbonPainter(
                  geometry: geometry,
                  frame: start + offset,
                  block: (start: start, endExclusive: start + block.length!),
                  crossAxisExtent: crossAxisExtent,
                  across: across,
                  axis: axis,
                  color: rulerMarkerRibbon(marker.color),
                ),
              ),
            ),
          ),
];

/// What a panel hands its rows to drag their blocks' markers (I-186-Q3):
/// the marker on a row's frame — the panel's axis, as the press found it —
/// moved by whole frames.
typedef BlockMarkerDragVerbs = ({
  bool Function(LayerId layerId, int frame) onBegin,
  ValueChanged<int> onUpdate,
  VoidCallback onEnd,
  VoidCallback onCancel,
});

/// The [BlockMarkerDragVerbs] of the panel below — read at the press, as
/// its press menu's are (`PressMenuScope`). Where none stands above, a
/// marker is not dragged.
class BlockMarkerDragScope extends InheritedWidget {
  const BlockMarkerDragScope({
    super.key,
    required this.verbs,
    required super.child,
  });

  final BlockMarkerDragVerbs verbs;

  static BlockMarkerDragVerbs? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BlockMarkerDragScope>()?.verbs;

  @override
  bool updateShouldNotify(BlockMarkerDragScope oldWidget) => false;
}

/// One marker in its cell's box: the ribbon in its band across, and the
/// grip the band is — the rest of the cell stays the cell's.
class _BlockMarkerRibbon extends StatelessWidget {
  const _BlockMarkerRibbon({
    required this.marker,
    required this.layerId,
    required this.painter,
  });

  final BlockMarker marker;
  final LayerId layerId;
  final BlockMarkerRibbonPainter painter;

  @override
  Widget build(BuildContext context) {
    final axis = painter.axis;
    final across = painter.across;
    BlockMarkerDragVerbs? verbs() => BlockMarkerDragScope.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 🚨A PRESS ON A MARKER IS THE MARKER'S — the ruler marker's law
        // (I-169): the strong claim, so a tap on the band picks no cell;
        // the double click stays the cell's, as the ruler's does.
        final ribbon = WholeFramesGrip(
          axis: axis,
          // The cell the span laid, at this zoom.
          cellExtent: extentAlong(axis, constraints.biggest),
          cursor: AppCursors.pressWhen(live: true),
          onBegin: () => verbs()?.onBegin(layerId, painter.frame) ?? false,
          onUpdate: (frames) => verbs()?.onUpdate(frames),
          onEnd: () => verbs()?.onEnd(),
          onCancel: () => verbs()?.onCancel(),
          child: CustomPaint(painter: painter),
        );
        return Padding(
          padding: axis == Axis.horizontal
              ? EdgeInsets.only(
                  top: across.from,
                  bottom: painter.crossAxisExtent - across.to,
                )
              : EdgeInsets.only(
                  left: across.from,
                  right: painter.crossAxisExtent - across.to,
                ),
          // 🚨The hover alone summons the words: a hold on a marker is its
          // cell's menu (I-188), which a tooltip's own press would take.
          child: marker.text.isEmpty
              ? ribbon
              : AppTooltip(
                  message: marker.text,
                  triggerMode: TooltipTriggerMode.manual,
                  child: ribbon,
                ),
        );
      },
    );
  }
}

/// One block marker's ribbon in its band of its cell ([across]): the ruler
/// marker's outline, cut to the paper of its [block] — the block
/// paper's one shape ([timelineBlockPaperShape], F-270: 「바탕색 실루엣이
/// 블록이랑 딱 맞춰서」), so a marker on a block's first or last cell keeps
/// to the block's rounded corner and has no silhouette of its own to get
/// wrong. Public for the test probe.
class BlockMarkerRibbonPainter extends CustomPainter with RepaintOnProps {
  BlockMarkerRibbonPainter({
    required this.geometry,
    required this.frame,
    required this.block,
    required this.crossAxisExtent,
    required this.across,
    required this.axis,
    required this.color,
  });

  /// Where the frames stand — read at the paint, so the block's ends are
  /// the cells' own edges at every zoom.
  final TimelineFrameGeometryHandle geometry;
  final int frame;
  final ({int start, int endExclusive}) block;
  final double crossAxisExtent;
  final ({double from, double to}) across;
  final Axis axis;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final frames = geometry.value;
    final blockStart = frames.edgeAt(block.start) - frames.edgeAt(frame);
    final paper = timelineBlockPaperShape(
      axis: axis,
      along: frames.edgeAt(block.endExclusive) - frames.edgeAt(block.start),
      rowExtent: crossAxisExtent,
      frameCellExtent: frames.frameCellExtent,
    ).shift(offsetAlong(axis, along: blockStart, across: -across.from));
    canvas
      ..save()
      ..clipRRect(paper)
      ..drawPath(
        rulerMarkerOutline(axis, Offset.zero & size),
        Paint()..color = color,
      )
      ..restore();
  }

  @override
  Object get props => (
    frame,
    block,
    crossAxisExtent,
    across,
    axis,
    color,
    geometry.value.frameCellExtent,
  );
}
