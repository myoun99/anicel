import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../widgets/ellipsis_text.dart' show HoverUnderScope;
import '../widgets/tick_layer.dart';
import 'axis_turn.dart' show alongBox;
import 'timeline_beat_lines.dart';
import 'timeline_body_cut_end_boundary.dart';
import 'timeline_body_norishiro_boundary.dart';
import 'timeline_cut_end_handle.dart';
import 'timeline_drag_preview.dart';
import '../layout/device_grid.dart';
import 'timeline_frame_coordinate_policy.dart'
    show timelineFrameEdge, timelineFrameEdgeOnTheGrid;
import 'timeline_grid_screen.dart';

/// A trim in flight: both hooks present. The four cut-end overlays split on
/// THIS, once — static when there is none, following the preview otherwise.
typedef _LiveTrim = ({
  TimelineCutEndDragCallbacks drag,
  ValueListenable<TimelineDragPreview?> preview,
});

/// The frame cells and everything layered on them, in z-order: the grid
/// sheet under the rows, the playhead over them, and where the film stops
/// stated over everything — the out-of-cut wash, the のりしろ mark, the
/// cut-end line and, while a cut is being trimmed, its grip.
///
/// Both grids mount this. The x-sheet is the timeline turned on its side, so
/// it passes [axis] and every overlay turns with it — it used to carry the
/// four overlays of its own, transposed by hand, and `one_cut_end_stack_test`
/// is what keeps that copy from growing back.
class TimelineFrameGridStack extends StatelessWidget {
  const TimelineFrameGridStack({
    super.key,
    this.axis = Axis.horizontal,
    required this.rowsBody,
    this.gridSheet,
    required this.playheadExtent,
    required this.playhead,
    this.cutEndDrag,
    this.dragPreview,
    required this.frameCellExtent,
    required this.playbackFrameCount,
    this.noriShiro,
  });

  /// The FRAME axis: horizontal in the timeline, vertical in the x-sheet.
  final Axis axis;
  final Widget rowsBody;

  /// The grid sheet (UI-R13 #7 → I-44): spans EVERY row — SE, camera,
  /// lanes — under the rows, over the panel's ground: the rows' grounds,
  /// every frame line and every row seam.
  final Widget? gridSheet;

  /// The playhead's extent along the frame axis — the content's. Its cross
  /// extent is the layer's own.
  final double playheadExtent;
  final Widget playhead;

  /// End-line drag hooks (UI-R18 #14): with these set the boundary grows a
  /// grip that end-trims the active cut, and the LINE follows the live trim
  /// preview through [dragPreview]; null keeps the static line.
  final TimelineCutEndDragCallbacks? cutEndDrag;
  final ValueListenable<TimelineDragPreview?>? dragPreview;

  /// One frame along the frame axis, in content pixels. Every offset the
  /// overlays draw at is a frame count times this — the cut end included,
  /// which the stack once also took as a second parameter and trusted to
  /// agree.
  final double frameCellExtent;
  final int playbackFrameCount;

  /// How many frames the cut is DRAWN for — its 尺 plus the のりしろ a
  /// transition span crossing one of its boundaries asks for. Null (or equal to
  /// [playbackFrameCount]) is every cut nothing crosses: no blue line, and the
  /// wash starts at the cut end exactly as it always did.
  ///
  /// Asked wherever the stack hears a drag, so the blue line and the wash's
  /// edge ride a transition span dragged over the cut's boundary
  /// (`TimelineGridHooks.noriShiro`).
  final TimelineNoriShiro Function()? noriShiro;

  _LiveTrim? get _liveTrim {
    final drag = cutEndDrag;
    final preview = dragPreview;
    if (drag == null || preview == null) return null;
    return (drag: drag, preview: preview);
  }

  /// Where the cut ends in content pixels, following a live trim — on
  /// [grid], as the last block's far edge is painted
  /// ([timelineFrameEdgeOnTheGrid]): the line stands on the device column
  /// the block ends on (cut-blocks-need-a-line-between-them, 12-03).
  double _cutEndOffset(TimelineDragPreview? preview, DeviceGrid grid) =>
      timelineFrameEdgeOnTheGrid(
        timelineFrameEdge(
          timelineCutEndPreviewFrameCount(
            preview: preview,
            cutId: cutEndDrag?.cutId,
            playbackFrameCount: playbackFrameCount,
          ),
          frameCellExtent,
        ),
        frameCellExtent,
        grid,
      );

  /// Where the DRAWN end sits in content pixels, following a live trim so the
  /// blue line and the wash edge never split from the red line mid-drag.
  double _drawnEndOffset(TimelineDragPreview? preview, DeviceGrid grid) =>
      timelineDrawnEndOffset(
        preview: preview,
        cutId: cutEndDrag?.cutId,
        playbackFrameCount: playbackFrameCount,
        drawnFrameCount: noriShiro?.call().drawnFrameCount,
        frameCellExtent: frameCellExtent,
        grid: grid,
      );

  @override
  Widget build(BuildContext context) {
    final gridSheet = this.gridSheet;
    final stack = Stack(
      children: [
        // D32 (2026-08-18): the grid sits UNDER the rows — an opaque beat
        // line glowing over a blue paper block was the report. This is
        // also the z-order the storyboard always had — three panels, one
        // stacking. Empty cells paint nothing (UI-R21 #2), so the grid
        // shows wherever there is no paper.
        // 🚨I-44: and a block is where it does NOT show — 「블록에 존재하는
        // 그리드선만 싹 삭제」. The blocks used to draw seams of their own on
        // their paper (heldSeamLineFor); they draw paper alone now, and the
        // only line crossing a block is the row seam, which the paper stops
        // short of ([timelineRowPaperExtent]). 유저 2026-09-24 made the frame
        // lines on a block a switch (on by default): where it is on, the
        // paper carries this sheet's own lines ([timelineBlockFrameLine]).
        // 🚨On a layer that is a tick's, not a bare boundary: a stand
        // rebuilds the sheet for the two rows' grounds, and rebuilt in the
        // grid's layout scope it laid the rows' viewport out again and
        // repainted it (a-row-pick-breaks-the-timeline-dock-image, 11-06).
        if (gridSheet != null)
          Positioned.fill(
            child: IgnorePointer(child: TickLayer(child: gridSheet)),
          ),
        // Over the sheet, under the rows: their tiles on the GPU's screen
        // (grid-on-the-engine ④).
        TimelineGridScreenHost(child: rowsBody),
        _playheadSlot(),
        _whereTheFilmStops(DeviceGrid.of(context)),
      ],
    );
    // F-495-Q1: the grip lies over every row, and a block's warning under
    // it still hears the hover ([HoverGoesUnder]).
    return HoverUnderScope(child: stack);
  }

  /// The out-of-cut wash and the cut-end line are the TOP layers (the
  /// user's layer order 2026-08-02): where the film stops is stated over
  /// everything, cursor and selection included. The wash being its own
  /// layer at all is what lets a cut-length drag repaint one rect instead of
  /// re-baking every row's tiles.
  ///
  /// 🚨F-244: what follows a drag here is asked on EVERY step of every drag,
  /// so it lays out and paints on a layer of its own — rebuilt bare in the
  /// grid's layout scope, a step laid that scope out again and repainted
  /// everything around it.
  ///
  /// 🔬And it keeps itself while what it is drawn from stands: the grids are
  /// built again for every announcement, and the layer was built, laid out
  /// and painted again for an eye toggled (card
  /// an-eye-toggle-holds-the-ui-thread, 11-18). A trim's hooks keep the cut
  /// they trim and the session; what they draw at is here.
  Widget _whereTheFilmStops(DeviceGrid grid) => TickOverlay.kept(
    facts: (
      axis: axis,
      ratio: grid.ratio,
      frameCellExtent: frameCellExtent,
      playbackFrameCount: playbackFrameCount,
      drawnFrameCount: noriShiro?.call().drawnFrameCount,
      noriShiro: noriShiro,
      trimmed: cutEndDrag?.cutId,
      dragPreview: dragPreview,
    ),
    keptChildren: () => [
      _wash(grid),
      // Over the wash, under nothing: one continuous mark with the ruler's.
      _noriShiro(grid),
      _cutEndLine(grid),
      ?_grip(),
    ],
  );

  /// The playhead rides its OWN layer: a cursor move repaints just that
  /// layer instead of re-rasterizing the whole grid. The layer brings it —
  /// `TimelineCursorLayer` is a `TickLayer`, which has to hold its boundary
  /// together with a layout scope of its own (I-22 ③). ⛔So no boundary
  /// here as well: wrapped around that one it would hold nothing back.
  Widget _playheadSlot() {
    return Positioned(
      left: 0,
      top: 0,
      child: alongBox(axis, playheadExtent, child: playhead),
    );
  }

  /// 🚨The wash starts at the DRAWN end, not the cut end (user 2026-08-11):
  /// のりしろ frames are drawn material, so shading them as "outside the
  /// cut" was the wash claiming territory it does not own. Without a handle
  /// the two are the same number and nothing changes.
  Widget _wash(DeviceGrid grid) {
    final live = _liveTrim;
    if (live == null) {
      return TimelineOutsideCutWash(
        axis: axis,
        outsideStart: _drawnEndOffset(null, grid),
      );
    }
    return ValueListenableBuilder<TimelineDragPreview?>(
      valueListenable: live.preview,
      builder: (context, preview, _) => TimelineOutsideCutWash(
        axis: axis,
        outsideStart: _drawnEndOffset(preview, grid),
      ),
    );
  }

  Widget _noriShiro(DeviceGrid grid) {
    final live = _liveTrim;
    if (live == null) {
      return TimelineBodyNoriShiroBoundary(
        axis: axis,
        left: _drawnEndOffset(null, grid),
        cutEnd: _cutEndOffset(null, grid),
      );
    }
    return ValueListenableBuilder<TimelineDragPreview?>(
      valueListenable: live.preview,
      builder: (context, preview, _) => TimelineBodyNoriShiroBoundary(
        axis: axis,
        left: _drawnEndOffset(preview, grid),
        cutEnd: _cutEndOffset(preview, grid),
      ),
    );
  }

  Widget _cutEndLine(DeviceGrid grid) {
    final live = _liveTrim;
    if (live == null) {
      return TimelineBodyCutEndBoundary(
        axis: axis,
        left: _cutEndOffset(null, grid),
      );
    }
    return ValueListenableBuilder<TimelineDragPreview?>(
      valueListenable: live.preview,
      builder: (context, preview, _) => TimelineBodyCutEndBoundary(
        axis: axis,
        left: _cutEndOffset(preview, grid),
      ),
    );
  }

  /// The grip needs only the hooks: it repositions from the preview itself
  /// while its own drag runs, and stands at the static end otherwise.
  Widget? _grip() {
    final drag = cutEndDrag;
    if (drag == null) return null;
    return TimelineCutEndDragHandle(
      axis: axis,
      cellExtent: frameCellExtent,
      playbackFrameCount: playbackFrameCount,
      callbacks: drag,
      dragPreview: dragPreview,
    );
  }
}
