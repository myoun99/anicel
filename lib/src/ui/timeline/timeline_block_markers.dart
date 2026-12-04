import 'package:flutter/material.dart';

import '../../models/block_marker.dart';
import '../../models/layer.dart';
import '../repaint_props.dart';
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_tooltip.dart';
import '../widgets/ellipsis_text.dart' show PressesGoThrough;
import 'axis_turn.dart';
import 'ruler_marker_layer.dart' show rulerMarkerOutline;
import 'timeline_beat_lines.dart' show timelineBlockPaperShape;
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
/// A hover on one shows its words; a press goes through to the cell under
/// it, as a block warning's does ([PressesGoThrough]).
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

class _BlockMarkerRibbon extends StatelessWidget {
  const _BlockMarkerRibbon({required this.marker, required this.painter});

  final BlockMarker marker;
  final BlockMarkerRibbonPainter painter;

  @override
  Widget build(BuildContext context) {
    final ribbon = CustomPaint(painter: painter);
    return PressesGoThrough(
      child: marker.text.isEmpty
          ? ribbon
          : AppTooltip(
              message: marker.text,
              triggerMode: TooltipTriggerMode.manual,
              child: ribbon,
            ),
    );
  }
}

/// One block marker's ribbon in the box of its cell: the ruler marker's
/// outline across [across], cut to the paper of its [block] — the block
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
    ).shift(offsetAlong(axis, along: blockStart, across: 0));
    canvas
      ..save()
      ..clipRRect(paper)
      ..drawPath(
        rulerMarkerOutline(
          axis,
          rectAlong(
            axis,
            along: (from: 0, to: extentAlong(axis, size)),
            across: across,
          ),
        ),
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
