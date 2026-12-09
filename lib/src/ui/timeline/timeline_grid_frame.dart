import 'package:flutter/widgets.dart';

import '../layout/device_grid.dart';
import '../widgets/live_sheet.dart';
import 'frame_ruler_view.dart';
import 'layer_rail_window.dart'
    show LayerRailSplitter, TimelineRulerViewCorner;

// THE GRID'S FRAME, said once for the panels that lay a grid in it — the
// timeline's and the conte panel's:
//
//   [legend      | splitter | corner        | ruler         ]
//   [rail        | splitter | layer-axis bar| frames        ]
//   [rail's bar  | splitter |               | frame-axis bar]
//
// and the grip floating over the splitter's column.
//
// 🚨F-459 (유저 2026-10-23): 「타임라인/콘티패널의 세로 스크롤바, 예전처럼
// 역시 레이어영역이랑 프레임 사이에 두고싶음. 초+코마버튼도 동일. 위치는
// 현재 레이어영역 스플리터의 오른쪽」. ↩️F-409 (유저 2026-10-19) had stood
// the bar and its corner at the frame area's far right 「우선」(c39db2400);
// before that the bar was the grid's LEFT edge, where the splitter, taking
// the gap between the rail and the cells, had pushed it. Each panel wrote
// the three rows out by hand until F-409 said them here once. The export
// board's cels list draws this frame a third time
// (`export_cels_board.dart`), in the export lane's hands.

/// The frame's top row: the legend in the rail's window, the splitter's
/// column, the corner over the layer-axis bar — the ruler's count
/// (I-81) — and the ruler.
class TimelineGridHeaderRow extends StatelessWidget {
  const TimelineGridHeaderRow({
    super.key,
    required this.legend,
    required this.ruler,
    required this.barWidth,
    required this.height,
    required this.rulerView,
    required this.onRulerViewChanged,
    this.cornerKey = const ValueKey<String>(
      'timeline-time-display-toggle-button',
    ),
  });

  final Widget legend;
  final Widget ruler;
  final double barWidth;
  final double height;
  final FrameRulerView rulerView;
  final ValueChanged<FrameRulerView>? onRulerViewChanged;
  final Key cornerKey;

  // 🚨A SHEET UNDER THE ROW ([LiveSheet]): the corner's hover is laid on
  // it, and the dock keeps its image (card a-hover-in-a-capsule-or-a-dock-
  // takes-the-regions-image-again, 2026-11-24). The legend lays a sheet of
  // its own on its plate. ↩️The corner painted its hover in its own
  // picture.
  @override
  Widget build(BuildContext context) => LiveSheet(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        legend,
        const SizedBox(width: LayerRailSplitter.thickness),
        TimelineRulerViewCorner(
          key: cornerKey,
          width: timelineGridBarColumnIn(context, barWidth),
          height: height,
          rulerView: rulerView,
          onChanged: onRulerViewChanged,
        ),
        Expanded(child: ruler),
      ],
    ),
  );
}

/// The frame's middle row: the scroll body (the rail, the gap after it
/// and the frames, in one vertical scroll — [TimelineGridRailGap] is the
/// body's own), and the layer-axis bar standing still over the gap's
/// second column while the body scrolls under it.
class TimelineGridBodyRow extends StatelessWidget {
  const TimelineGridBodyRow({
    super.key,
    required this.body,
    required this.bar,
    required this.barWidth,
    required this.railWindowExtent,
  });

  final Widget body;
  final Widget bar;
  final double barWidth;

  /// How wide the rail's window is laid — the gap starts at its edge.
  final double railWindowExtent;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(child: body),
      Positioned(
        left: railWindowExtent + LayerRailSplitter.thickness,
        top: 0,
        bottom: 0,
        width: timelineGridBarColumnIn(context, barWidth),
        child: bar,
      ),
    ],
  );
}

/// The body's gap between the rail and the frames: the splitter's column,
/// then the layer-axis bar's ([TimelineGridBodyRow] stands the bar in it).
class TimelineGridRailGap extends StatelessWidget {
  const TimelineGridRailGap({super.key, required this.barWidth});

  final double barWidth;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: timelineGridRailGapIn(context, barWidth));
}

/// How wide the gap between a rail's window and the frames is laid in
/// [context] — the splitter's column and the layer-axis bar's, [barWidth]
/// wide — on the device grid: the window's edge is on it
/// ([layerRailWindowOnTheGrid]), so the frames begin on it too, in all
/// three rows (R11, [DeviceGrid.position] from an anchor on the grid).
///
/// 🚨Off it — 21 at 1.25 is 26.25 — the conte panel's cut blocks, put on
/// the grid in their own box, met a quarter of a device pixel off it, and
/// the row's ground showed between two touching cuts
/// (cut-blocks-need-a-line-between-them, measured 12-03).
double timelineGridRailGapIn(BuildContext context, double barWidth) =>
    DeviceGrid.of(context).position(LayerRailSplitter.thickness + barWidth);

/// The layer-axis bar's column in [context] — what the gap
/// ([timelineGridRailGapIn]) leaves after the splitter's: the corner over
/// it, the bar in it and the room under it are one width.
double timelineGridBarColumnIn(BuildContext context, double barWidth) =>
    timelineGridRailGapIn(context, barWidth) - LayerRailSplitter.thickness;

/// How far along the frames their view reaches in [context], in a frame
/// [width] wide whose rail's window is [railWindowExtent] — what the body
/// row lays the frames in: the width less the window and the gap on the
/// device grid ([timelineGridRailGapIn]), as `Row` lays the three. What a
/// panel lays its frames' window over (`TimelineFrameGeometry.viewExtentPx`)
/// and papers its cells to, before any of them is laid out.
///
/// 🚨The gap's own number, not the splitter's and the bar's added: off the
/// grid at 1.25 the view came out 0.2 short of the one the frames stand in
/// (🧪937.4 for 937.6), and a picture cut for it would end short of the
/// view's edge.
double timelineGridFrameViewIn(
  BuildContext context, {
  required double width,
  required double railWindowExtent,
  required double barWidth,
}) => (width - (railWindowExtent + timelineGridRailGapIn(context, barWidth)))
    .clamp(0.0, double.infinity)
    .toDouble();

/// The frame's bottom row: the rail's own bar, the splitter's column, the
/// room under the layer-axis bar, and the frame-axis bar.
class TimelineGridBottomRow extends StatelessWidget {
  const TimelineGridBottomRow({
    super.key,
    required this.keyPrefix,
    required this.railBar,
    required this.frameBar,
    required this.barWidth,
    required this.height,
  });

  final String keyPrefix;
  final Widget railBar;
  final Widget frameBar;
  final double barWidth;
  final double height;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      railBar,
      SizedBox(
        key: ValueKey<String>('$keyPrefix-bottom-scrollbar-splitter-spacer'),
        width: LayerRailSplitter.thickness,
        height: height,
      ),
      SizedBox(
        key: ValueKey<String>('$keyPrefix-vertical-scrollbar-bottom-spacer'),
        width: timelineGridBarColumnIn(context, barWidth),
        height: height,
      ),
      Expanded(child: frameBar),
    ],
  );
}

/// The grip over the splitter's column, which the three rows each reserve
/// right after the rail's window — so one grab spans the legend, the rows
/// and the bar line.
Positioned timelineGridGrip({
  required double railWindowExtent,
  required LayerRailSplitter splitter,
}) => Positioned(
  left: railWindowExtent,
  top: 0,
  bottom: 0,
  width: LayerRailSplitter.thickness,
  child: splitter,
);
