import 'package:flutter/material.dart';

import '../../models/block_marker.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/row_block_markers.dart' show markedBlocksOf;
import '../repaint_props.dart';
import '../effective_device_pixel_ratio.dart';
import '../theme/app_theme.dart' show AppCursors;
import '../theme/ruler_marker_palette.dart';
import '../widgets/app_tooltip.dart';
import 'axis_turn.dart';
import 'press_menu_scope.dart' show MarkerPressMenu;
import 'ruler_marker_layer.dart' show rulerMarkerOutline;
import 'timeline_beat_lines.dart' show timelineBlockPaperShape;
import 'timeline_cell_style.dart' show timelineBlockNameFontSize;
import 'timeline_cut_end_handle.dart' show WholeFramesGrip;
import 'timeline_frame_geometry.dart';
import 'timeline_frame_span_layout.dart';
import 'timeline_grid_metrics.dart' show timelineBigRowRows;
import 'timeline_row_cells_painter.dart' show timelineRowWritingAcross;

/// Where a block MARKER stands across its row (I-186): hung from the top of
/// the row's [writing] band down to a word of [wordExtent] centred in it —
/// over the block's name, its cel number and its dot, which stay to be
/// read.
///
/// 🗣️I-186 (유저 2026-12-06, on the build): 「디자인 이게아님. 프레임 마커처럼
/// 블록 위에 붙어서 마커가 달려있어야함」 — the ruler marker hangs from the
/// top of its strip, so this one hangs from the top of its block (B of the
/// Q1 mock-up), and the name stays clear under it as Q1 asked (「이름
/// 보이게」). ↩️It stood under the name, at the block's foot (Q1's C raised).
({double from, double to}) timelineBlockMarkerAcross(
  ({double from, double to}) writing, {
  required double wordExtent,
}) => (from: writing.from, to: (writing.from + writing.to - wordExtent) / 2);

/// Where a block marker stands across a row [crossAxisExtent] across, as
/// [context] writes its blocks' words: hung over them
/// ([timelineBlockMarkerAcross]) on the band its row writes in
/// ([timelineBlockMarkerRowExtent]) — the timeline's rows and the conte
/// panel's alike (block-markers-5).
({double from, double to}) timelineBlockMarkerAcrossOn(
  BuildContext context, {
  required double crossAxisExtent,
  required bool big,
}) => timelineBlockMarkerAcross(
  timelineRowWritingAcross(
    timelineBlockMarkerRowExtent(crossAxisExtent, big: big),
    blockPictures: false,
    devicePixelRatio: EffectiveDevicePixelRatio.of(context),
  ),
  wordExtent: timelineBlockNameFontSize(DefaultTextStyle.of(context).style),
);

/// The row a block marker is sized by: a big row's ONE row of
/// [timelineBigRowRows] (I-187), so a marker is the size it is on the row
/// at its own height however tall the row stands.
///
/// 🗣️I-186 (유저 2026-12-08, on the latest code): 「레이어 펼쳐서
/// 썸네일모드시 마커 작아지는데 마커 크기는 유지」. ↩️A big row's marker hung
/// over the band its blocks write their names in above their pictures —
/// 13px — and shrank to a sliver.
double timelineBlockMarkerRowExtent(
  double crossAxisExtent, {
  required bool big,
}) => big ? crossAxisExtent / timelineBigRowRows : crossAxisExtent;

/// The markers [layer]'s blocks hold (I-186) — its exposures', or the
/// transition row's spans' ([markedBlocksOf]): one ribbon over each one's
/// cell as [geometry] lays it, the ruler marker's own ([rulerMarkerOutline])
/// in its colour, across where [across] says, cut to its block's paper.
///
/// Past the axis' end too: the sounds after a cut's hold theirs where a
/// wider view finds them, and no row is built again for an end that grows
/// (`timelineRowBuiltTo`).
///
/// A hover on one shows its words, and it is dragged by the whole-frames
/// grip as a ruler's marker is (I-186-Q3), through the verbs its panel
/// hands down ([BlockMarkerScope]); a double tap on it opens its own window,
/// and a right click or a long press its menu (I-202).
///
/// 🚨LAID OVER THE ROW'S RANGE LAYER, as the edge grips are: a row's pan
/// is its range sweep's (`TimelineFrameRangeGestureLayer`), which stands
/// over the cells, so a marker laid among them was never pressed — 유저
/// 2026-12-06 on the build: 「이거 조작불가능한데」.
List<Widget> timelineRowBlockMarkers({
  required Layer layer,
  required TimelineFrameGeometryHandle geometry,
  required double crossAxisExtent,
  required ({double from, double to}) across,
  required Axis axis,
  String keyPrefix = 'timeline',
}) {
  final held = [
    for (final (:start, :length, :markers) in markedBlocksOf(layer))
      for (final MapEntry(key: offset, value: marker) in markers.entries)
        (
          frame: start + offset,
          marker: marker,
          block: (start: start, endExclusive: start + length),
        ),
  ];
  return [
    for (final (nth, (:frame, :marker, :block)) in held.indexed)
      TimelineFrameSpan(
        placement: TimelineFrameSpanPlacement(
          startIndex: frame,
          endIndexExclusive: frame + 1,
        ),
        // 🚨BY ITS PLACE AMONG THE ROW'S MARKERS, as a ruler's are
        // (`RulerMarkerLayer`) — every one counted, the ones off screen
        // too — NOT by its frame: a drag shows the marker on the frame
        // the hand has reached, and keyed by its frame it was a new
        // ribbon there, the grip it was held by gone with the old one
        // (🔬검증/서피스 12-08 on the build: two and three cells dragged,
        // one moved, and the release unheard).
        child: KeyedSubtree(
          key: ValueKey<String>('$keyPrefix-block-marker-${layer.id}-#$nth'),
          child: _BlockMarkerRibbon(
            marker: marker,
            layerId: layer.id,
            painter: BlockMarkerRibbonPainter(
              geometry: geometry,
              frame: frame,
              block: block,
              crossAxisExtent: crossAxisExtent,
              across: across,
              axis: axis,
              color: rulerMarkerRibbon(marker.color),
            ),
          ),
        ),
      ),
  ];
}

/// What a panel hands its rows for their blocks' markers, each on a row's
/// frame — the panel's axis, as the press found it: the drag by whole
/// frames (I-186-Q3), and the marker's own window and its removal (I-202).
typedef BlockMarkerVerbs = ({
  bool Function(LayerId layerId, int frame) onBegin,
  ValueChanged<int> onUpdate,
  VoidCallback onEnd,
  VoidCallback onCancel,
  void Function(LayerId layerId, int frame) onOpen,
  void Function(LayerId layerId, int frame) onDelete,
});

/// The [BlockMarkerVerbs] of the panel below — read at the press, as its
/// press menu's are (`PressMenuScope`). Where none stands above, a marker
/// is neither dragged nor opened.
class BlockMarkerScope extends InheritedWidget {
  const BlockMarkerScope({
    super.key,
    required this.verbs,
    required super.child,
  });

  final BlockMarkerVerbs verbs;

  static BlockMarkerVerbs? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<BlockMarkerScope>()?.verbs;

  @override
  bool updateShouldNotify(BlockMarkerScope oldWidget) => false;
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

  /// A frame's extent at this zoom, which the grip counts the hand's travel
  /// by — the ruler marker's (`frameCellWidth`). Read again as the span
  /// lays the cell anew, which a zoom does ([LayoutBuilder]).
  ///
  /// ↩️The cell the span laid, which a zoom between whole pixels lays a
  /// pixel wider or narrower from cell to cell: the travel was counted
  /// again by each cell the marker reached, and a hand moving on stood it
  /// back and forth (🔬block-markers-5: 16, 15, 18 frames on 128px at
  /// 7.68px a frame).
  double get _frameExtent => painter.geometry.value.frameCellExtent;

  @override
  Widget build(BuildContext context) {
    final axis = painter.axis;
    final across = painter.across;
    final frame = painter.frame;
    BlockMarkerVerbs? verbs() => BlockMarkerScope.maybeOf(context);
    return LayoutBuilder(
      builder: (context, _) {
        // 🚨A PRESS ON A MARKER IS THE MARKER'S — the ruler marker's law
        // (I-169): the strong claim, so a tap on the band picks no cell.
        final grip = WholeFramesGrip(
          axis: axis,
          cellExtent: _frameExtent,
          cursor: AppCursors.pressWhen(live: true),
          onBegin: (_) => verbs()?.onBegin(layerId, frame) ?? false,
          onUpdate: (frames) => verbs()?.onUpdate(frames),
          onEnd: () => verbs()?.onEnd(),
          onCancel: () => verbs()?.onCancel(),
          child: MarkerPressMenu(
            edit: () => verbs()?.onOpen(layerId, frame),
            delete: () => verbs()?.onDelete(layerId, frame),
            child: CustomPaint(painter: painter),
          ),
        );
        // 🗣️I-202 (유저 2026-12-08): 「블록의 마커를 더블클릭하면 블록
        // 이름편집말고 마커 편집창 열리게 … 그리고 블록쪽만 더블클릭된거면
        // 마커편집창 없애고 예전처럼 이름편집만」 — the marker's double click
        // is the marker's own. ↩️It opened its cell, the block's window with
        // the marker under the block's fields (I-186).
        final ribbon = GestureDetector(
          onDoubleTap: () => verbs()?.onOpen(layerId, frame),
          child: grip,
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
          // 🚨The hover alone summons the words: a press on a marker is
          // its grip's (above), which a tooltip's own press would take.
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
        rulerMarkerOutline(axis, Offset.zero & size, hangsFrom: 0),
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
