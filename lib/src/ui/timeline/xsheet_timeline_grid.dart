import '../widgets/ellipsis_text.dart';
import '../widgets/empty_state_text.dart';
import '../widgets/named.dart';
import '../widgets/tick_layer.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../text/app_face.dart';
import '../text/app_strings.dart' show AppText;
import '../theme/app_theme.dart';
import 'layer_label_controls.dart';
import 'layer_rail_columns.dart';
import 'rail_column_swipe.dart';
import 'ruler_marker_layer.dart';
import 'layer_rail_window.dart';

import 'timeline_grid_range_gestures.dart';
import 'timeline_scroll_offset_sync.dart';
import 'timeline_frame_axis_follower.dart';
import 'timeline_cell_style.dart';
import 'timeline_frame_coordinate_policy.dart'
    show frameRangeVisibleWidth, timelineFrameEdge;
import 'timeline_frame_ruler_painter.dart' show TimelineRulerScale;
import 'timeline_ruler_playhead_writing.dart';
import '../../models/project_frame_rate.dart';
import 'timeline_row_selection_bands.dart' show TimelineRowSelectionBands;
import 'layer_drop_policy.dart'
    show effectHeaderRowsOf, rowsWithSilhouette;
import 'layer_matte_entrance.dart';
import 'layer_placement_entrance.dart';
import 'layer_row_drag.dart';
import 'layer_controls_row_facts.dart';
import 'timeline_cells_row_facts.dart';
import 'timeline_edge_auto_pan.dart';
import 'timeline_frame_range_gesture.dart';
import 'timeline_ruler_cursor_overlay.dart';
import 'timeline_frame_geometry.dart'
    show
        TimelineFrameAxisBox,
        TimelineFrameGeometry,
        TimelineFrameGeometryHandle;
import 'timeline_frame_scrub.dart';
import 'timeline_frame_cursor_layer.dart';
import 'timeline_frame_range_policy.dart';
import 'timeline_frame_window.dart';
import '../text/laid_out_glyph.dart';
import 'timeline_glyph_cache.dart';
import 'property_lane_model.dart';
import 'memo_token.dart' show ByIdentity;
import 'row_berths.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_lane_label.dart';
import 'timeline_lane_rows.dart';
import 'timeline_horizontal_offset_policy.dart';
import '../input/two_axis_drag.dart';
import 'timeline_grid_shell.dart';
import 'timeline_horizontal_scrollbar_rail.dart';
import 'timeline_ruler_cut_end_boundary.dart';
import 'timeline_ruler_norishiro_boundary.dart';
import 'timeline_section_policy.dart';
import 'timeline_row_freeze.dart';
import 'timeline_section_runs.dart';
import 'timeline_vertical_scrollbar_rail.dart';
import 'timeline_visible_range.dart';
import 'timeline_lane_graph.dart' show timelineFrameSide, timelineRowBuiltNow;
import 'timeline_row_edges.dart';
import 'laid_zoom.dart';
import 'held_hover.dart';
import 'timeline_frame_hover.dart';
import 'timeline_frame_grid_stack.dart';
import 'timeline_grid_sheet.dart';
import 'timeline_layer_controls_row.dart';
import '../layout/device_grid_scroll_controller.dart';
import 'frame_ruler_view.dart';
import 'timeline_grid_hooks.dart';
import 'timeline_grid_legend_rail.dart';
import 'timeline_grid_reveal.dart';
import 'timeline_swipe_columns.dart';
import '../repaint_props.dart';
import '../text/word_bake.dart' show RepaintOnWordBakes;

part 'xsheet_grid/xsheet_grid_frame_scroll.dart';
part 'xsheet_grid/xsheet_grid_headers.dart';
part 'xsheet_grid/xsheet_grid_columns.dart';

/// The vertical X-sheet: the SAME grid logic as the horizontal
/// [LayerTimelineGrid], transposed.
///
/// The transposition is a metrics trick: the frame axis runs vertically, so
/// [_metrics.frameCellWidth] is the frame ROW height and
/// [_metrics.layerRowHeight] is the layer COLUMN width. Every policy the
/// horizontal grid uses — frame range, offset resolution, the frame window,
/// coordinate conversion, cell style/block visuals, selected exposure
/// range, playhead visibility, cut-end boundary — is reused unchanged with
/// the axes swapped; only the thin widget composition differs.
class XSheetTimelineGrid extends StatefulWidget {
  const XSheetTimelineGrid({
    super.key,
    required this.hooks,
    required this.layers,
    this.railExtent,
    this.frameAxisOffset,
    this.layerAxisOffset,
    this.metrics = defaultMetrics,
  });

  final List<Layer> layers;

  /// What the session answers this grid — see [TimelineGridHooks]. The
  /// rail and the sheet read the SAME bundle, so neither can lack an
  /// answer the other has.
  final TimelineGridHooks hooks;

  /// The header block's window size, set by this sheet's splitter and
  /// persisted by the workspace. Null = a session-local one of our own.
  final LayerRailExtent? railExtent;

  /// Where the FRAME axis stands — the rail's [LayerTimelineGrid
  /// .frameAxisOffset], transposed: kept by the workspace so a fold does
  /// not throw it away (F-143). Null = a session-local one of our own.
  final ValueNotifier<double>? frameAxisOffset;

  /// Where the LAYER axis stands — the rail's [LayerTimelineGrid
  /// .layerAxisOffset], transposed: across the columns, the project's
  /// (F-267). Null = nobody keeps it; the columns start at the left.
  final ValueNotifier<double>? layerAxisOffset;

  /// Grid geometry (transposed); frameCellWidth carries the frame-axis zoom
  /// as the frame ROW height here.
  final TimelineGridMetrics metrics;

  /// TRANSPOSED metrics: frameCellWidth = frame row height, layerRowHeight
  /// = layer column width, layerControlsWidth = frame-number rail width.
  /// No section gutter here — the X-sheet's section axis is horizontal and
  /// section controls live on the column headers.
  ///
  /// R10 R6: every number here is now the timeline's, turned on its side.
  /// They used to be 36/164/72 — hand-tuned, and free to drift the moment
  /// anyone touched the timeline. A column is exactly as wide as a row is
  /// tall now, which is what makes the two grids read as one grid.
  static const TimelineGridMetrics defaultMetrics = TimelineGridMetrics(
    // A frame ROW is as tall as a frame CELL is wide.
    frameCellWidth: timelineFrameCellWidth,
    // A layer COLUMN is as wide as a layer ROW is tall — 164 → 28. This is
    // the change that makes everything in the header stand up: nothing
    // reads horizontally in 28px.
    layerRowHeight: timelineLayerRowHeight,
    // The frame-number RAIL is as wide as the ruler is tall — 72 → 28. If
    // the seconds label gets tight it is fixed in the SHARED ruler, so both
    // panels get better at once (no per-panel exception).
    layerControlsWidth: timelineFrameRulerExtent,
    sectionLabelGutterWidth: 0,
  );

  /// The section band above the layer headers: the paper sheet's
  /// ACTION/SE/CAM group headings, each wrapping its columns. It is the
  /// rail's reserved section SLOT stood up, so it is that slot's extent.
  static const double _sectionBandHeight = layerSectionLabelSlotWidth;

  /// ★ The header block is the timeline's rail, turned on its side — EVERY
  /// control single file, plus a name as generous as the rail's own name
  /// column and what the rail gave up of it ([_nameTheRailGaveUp]).
  /// A control the rail gains or sheds the block gains or sheds with it,
  /// with nothing to remember; the rail's names are the rail's own.
  ///
  /// R10 R6 shed columns a short panel could not afford; the user's call
  /// was the opposite — "타임라인에 있는거 싹다 넣어. 뭐 빼지말고" — and
  /// R6a answered it by scaling the whole column down. Both are gone. The
  /// block is ALWAYS this tall, and a panel that cannot spend it sees a
  /// narrower WINDOW onto it (the rail-window round): the tail is cut, the
  /// splitter says where, and nothing inside rearranges.
  ///
  /// [optionalColumns] is the HOST's answer about which optional columns
  /// exist at all — the legend beside the headers must size from the same
  /// answer or its icons stop naming the columns under them.
  static double naturalHeaderBlockExtent({
    required LayerRailOptionalColumns optionalColumns,
    required LayerRailColumnWidths columns,
  }) =>
      _sectionBandHeight +
      (layerRailLeadingWidth - layerSectionLabelSlotWidth) +
      _naturalNameExtent(columns) +
      _laneGraphRoom +
      layerRailTrailingWidth(
        columns: columns,
        optionalColumns: optionalColumns,
      ) +
      _headerBorderExtent;

  /// What the block keeps past the rail stood up (I-89-Q17 A, 유저
  /// 2026-10-12: 「시트 머리는 지금 높이 그대로(+22)」): a header graph's
  /// slot gave it this room from 10-11, a stood-up lane stands its pin and
  /// chips in it, and the rail's answer to I-89 Q1 took the slot and left
  /// the room. Taken off, the lanes shed both — the pin and chips are what
  /// a column pays last.
  static const double _laneGraphRoom = 22;

  /// The NAME's share of the rail — what the horizontal row's `Expanded`
  /// resolves to once every slot has been served, the onion's and the
  /// blend's among them — read off the rail's own width
  /// ([timelineLayerControlsWidthFor]) and its own slots
  /// ([layerRailTrailingWidth]), so the stood-up rail grows as the rail
  /// does under the OS text size. ↩️The slots were listed here by hand, at
  /// 1×: the rail paid its lane value column's growth and the sheet did not.
  ///
  /// Less the room the rail pays a lane's value HANDS
  /// ([layerLaneValueHandsWidth]): the sheet writes a lane's value row
  /// turned on its side, at the rail's length, in the lane's own column,
  /// where it fits under the lane's name (유저 2026-10-11: 「머리칸이라기보다
  /// 편집숫자들 … 진짜로 90도눕혀서 쓰는것처럼 하면 길이 다 타임라인이랑
  /// 똑같이 들어갈거같은데」). 🔬Paid, the header took 76 of a bottom dock
  /// that stops at 640 (`EditorPanelLayoutModel.maxDockExtent`): its frame
  /// rows went from about four to two (2026-10-10), and once the value was
  /// turned the block no longer fit the tallest dock at all — the window
  /// cut its tail, the SE speaker and the opacity and blend columns with it
  /// (2026-10-11). Asked with the rail's full length on offer, the user
  /// kept this one (유저 2026-10-11 「여쭐것 둘다 문제없음」).
  static double _naturalNameExtent(LayerRailColumnWidths columns) =>
      timelineLayerControlsWidthFor(columns) +
      _nameTheRailGaveUp -
      layerLaneValueHandsWidth -
      layerRailLeadingWidth -
      layerRailTrailingWidth(
        columns: columns,
        optionalColumns: (onion: true, blend: true),
      );

  /// What the rail's names gave up and the sheet's kept (F-409, 유저
  /// 2026-10-19: 「x시트는 가로모드랑 레이어영역 총 길이 안맞춰도됨. 버튼이나
  /// 패딩개선등 통일할건 통일하지만 x시트는 애초에 지금도 fx부분 보면 공간
  /// 부족하거나 하니 총 길이는 유지해도됨」): the rail went 519 → 461 for its
  /// names alone, and the block keeps the length it had.
  /// 58 → 78 (I-177, 2026-11-17): the rail went 461 → 441 for the blend
  /// column the S row's Total gave back, and the block keeps its length
  /// still — the sheet's names take the 20. 🔬Shed, the block stood 20
  /// short and a stood-up lane's column no longer paid its graph chips.
  /// ⚠️That the block keeps its length here is this lane's reading of the
  /// rule above, not the user's word on I-177.
  static const double _nameTheRailGaveUp = 78;

  /// The column header's own hairlines, top and bottom.
  static const double _headerBorderExtent = 2;

  @override
  State<XSheetTimelineGrid> createState() => _XSheetTimelineGridState();
}

class _XSheetTimelineGridState extends State<XSheetTimelineGrid>
    implements TimelineLegendHost, TimelineRevealHost {
  /// The integer rate the grid COUNTS with — the ruler's second marks
  /// and row labels are frame arithmetic, never real time (see
  /// [ProjectFrameRate.countingBase]).
  int get _countingFps => widget.hooks.projectFrameRate.countingBase;

  /// Resolves range-move column deltas against the entries built this pass.
  final TimelineRangeMoveRowResolver _rangeMoveResolver =
      TimelineRangeMoveRowResolver();

  /// What moves the frames under a still pointer — the two scrolls and a
  /// zoom step: the grid's one hover hears it and asks again
  /// ([TimelineFrameScrub.frameHover]).
  late final Listenable _hoversMove = Listenable.merge([
    _frameScrollController,
    _layerScrollController,
    _frameGeometry,
  ]);

  /// The frames the columns are laid along, the content's whole — what
  /// each column's box is as long as ([_XSheetGridColumns._gatedColumn]),
  /// the timeline's rows' frames turned on their side. Its identity
  /// outlives zoom steps, and its listeners are render objects only: the
  /// sheet publishes it where it lays out and where a step lays the frames
  /// ([_XSheetGridFrameScroll.publishFrameGeometry]), and a step builds no
  /// column (F-658 ③).
  final ValueNotifier<TimelineFrameGeometry> _frameGeometry = ValueNotifier(
    const TimelineFrameGeometry(
      frameCellExtent: 1,
      frameStartIndex: 0,
      frameEndIndexExclusive: 0,
    ),
  );

  /// [_frameGeometry] through the frame axis' window — what every column
  /// follows (R28 #4, the timeline's rule transposed): a column is laid at
  /// a constant pixel window instead of `frames * cellHeight`, so a zoom
  /// step re-lays-out one box per column rather than everything inside it.
  /// Every kind, the sparse ones too: their span overlays are placed at
  /// layout time ([TimelineFrameSpanLayout]).
  final ValueNotifier<TimelineFrameGeometry> _windowedFrameGeometry =
      ValueNotifier(
        const TimelineFrameGeometry(
          frameCellExtent: 1,
          frameStartIndex: 0,
          frameEndIndexExclusive: 0,
        ),
      );

  /// The frame-axis viewport recorded by the last build — the window's
  /// extent, needed again when the bucket moves or the zoom steps outside
  /// a build.
  double _frameViewportExtent = 0;

  /// The fallback rail extent for hosts that keep none of their own.
  LayerRailExtent? _ownedRailExtent;

  // ── the rail scrub: the SHARED object ───────────────────────────────
  //
  // [TimelineFrameScrub], the one the timeline's ruler holds too — the same
  // six members, turned by the axis (the audit's clone scan, round 8).
  late final TimelineFrameScrub _railScrub = TimelineFrameScrub(
    axis: Axis.vertical,
    viewportKey: _railScrubViewportKey,
    controller: _frameScrollController,
    sinks: () => widget.hooks.scrubSinks,
    frameCellExtent: () => _metrics.frameCellWidth,
    renderedFrameCount: () => _frameScroll.renderedFrameCount,
    scrolledFrameOffset: () => _frameAxis.paintedOffset,
    runway: (hold: () => _frameAxis.hold(), letGo: () => _frameAxis.letGo()),
    hoverMoves: _hoversMove,
  );

  /// The fallback rail extent for hosts that keep none of their own — the
  /// window the splitter sizes and the workspace persists.
  LayerRailExtent get _railExtent =>
      widget.railExtent ?? (_ownedRailExtent ??= LayerRailExtent());

  // ── the column headers: their own object ────────────────────────────
  //
  // A collaborator (timeline/xsheet_grid/xsheet_grid_headers.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _XSheetGridHeaders _headers = _XSheetGridHeaders(this);

  // ── the columns: their own object, in their own file ────────────────
  //
  // A collaborator (timeline/xsheet_grid/xsheet_grid_columns.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _XSheetGridColumns _columns = _XSheetGridColumns(this);

  // ── the frame scroll: its own object, in its own file ───────────────
  //
  // A collaborator (timeline/xsheet_grid/xsheet_grid_frame_scroll.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _XSheetGridFrameScroll _frameScroll = _XSheetGridFrameScroll(this);

  /// The door a collaborator rebuilds through - setState is protected,
  /// and a collaborator is not a subclass.
  void _rebuild(VoidCallback fn) => setState(fn);

  /// The per-build gesture bundle (rebuilt in [build], consumed by the
  /// column builder).
  TimelineRangeGestureCallbacks? _rangeGesture;

  /// The per-build LANE gesture bundle (B4-④): the host's callbacks with
  /// the escalation seam wrapped in — a lane-anchored drag that leaves its
  /// own group joins the cells law, exactly as on the horizontal grid.
  TimelineLaneRangeCallbacks? _laneRange;

  // The layers and the frames are the sheet: one sheet, dragged both ways
  // at once (F-351).
  late final TwoAxisScrollController _frameScrollController;
  late final TwoAxisScrollController _layerScrollController;

  /// Frame-axis offset + window bucket notifiers (UI-R9 #12a, the
  /// horizontal grid's structure transposed): scroll pixels move the rail
  /// translate only; cell crossings re-window the columns; the grid never
  /// rebuilds per pixel.
  ///
  /// The host's when it keeps one — the place's the sheet shows now, as on
  /// the rail ([TimelineFrameAxisFollower.standOn]).
  ValueNotifier<double> get _frameAxisOffset => _frameAxis.frameAxisOffset;
  final ValueNotifier<double> _ownedFrameAxisOffset = ValueNotifier<double>(0);
  final ValueNotifier<int> _frameWindowBucket = ValueNotifier<int>(0);

  /// The host's record of the layer axis ([XSheetTimelineGrid
  /// .layerAxisOffset]) followed — the place's the sheet shows now, as the
  /// frame axis's is.
  late final KeptAxisFollow _keptColumns;

  /// The frame axis following its controller — the rail's follower, the
  /// same object, transposed by nothing but which controller it holds.
  late final TimelineFrameAxisFollower _frameAxis = TimelineFrameAxisFollower(
    controller: _frameScrollController,
    frameAxisOffset: widget.frameAxisOffset ?? _ownedFrameAxisOffset,
    frameWindowBucket: _frameWindowBucket,
    cellExtent: () => _metrics.frameCellWidth,
    baseFrameCount: () => _rangeGestures.frameRangePolicy.visibleFrameCount,
    viewportFillFrames: () => _viewportFillFrameCells,
    rebuild: _rebuild,
    isMounted: () => mounted,
  );

  /// Where the playing run's next turn stands the frame axis — what the
  /// columns bake that page's tiles for while it plays this one.
  TimelineNextPage? _nextPage() =>
      _frameAxis.nextPage(runFrames: widget.hooks.runFrames);

  /// UI-R9 #9, transposed to y: the frame axis pulled to the offset the
  /// layout resolved, one frame later — the rail's object.
  late final TimelineScrollOffsetSync _frameSync = TimelineScrollOffsetSync(
    _frameScrollController,
    isMounted: () => mounted,
  );
  final GlobalKey _railScrubViewportKey = GlobalKey();

  /// The sheet's zoom as it is laid — its place's, heard here: a step lays
  /// the frames and builds no sheet, nor the panel and host around it
  /// ([LaidZoom], F-658 ③). What reads the zoom as it builds — the frame
  /// rail, the frames' viewport and scrollbar — is built on it
  /// ([LaidZoom.onTheZoom]); the headers and the columns' model are not.
  late final LaidZoom _laidZoom = LaidZoom(
    asItStands: () =>
        widget.hooks.pixelsPerFrameListenable?.value ??
        widget.metrics.frameCellWidth,
    axis: () => _frameScrollController,
    anchorFrame: () => widget.hooks.frameCursor.value,
    lay: _layFrames,
  );

  /// The host's metrics at the zoom the sheet is laid at.
  late TimelineGridMetrics _metrics = widget.metrics.atCell(_laidZoom.value);

  /// The frames laid at the zoom shown, where no build reaches them: the
  /// metrics, the cells that paper the view ([_viewportFillFrameCells]) and
  /// the frames the columns lay out by ([_frameGeometry]).
  /// What is built on the zoom reads the rest.
  void _layFrames() {
    _metrics = widget.metrics.atCell(_laidZoom.value);
    _viewportFillFrameCells = endlessViewportFillFrames(
      viewportExtent: _frameViewportExtent,
      frameCellExtent: _metrics.frameCellWidth,
    );
    _frameScroll.publishFrameGeometry();
  }

  /// The frame axis read again where the layout corrected it, and pulled to
  /// the offset it resolves ([TimelineFrameAxisFollower.rereadAfterLayout])
  /// — by the frames' viewport, built on the zoom: every pass of the sheet
  /// and every zoom step, AFTER its jump, as the timeline's frame area does.
  /// With no columns there is no viewport, and the axis has no scroll to
  /// follow. ⛔Not where the step lays the frames: that is before the jump,
  /// and the pull would take the axis back to where the step left it.
  void _followTheFrameAxis(double viewExtent) {
    _frameAxis.rereadAfterLayout();
    _frameSync.synchronize(
      _frameScroll.effectiveFrameScrollOffset(
        requestedOffset: _frameAxisOffset.value,
        viewportExtent: viewExtent,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // PEN-10: pen-friendly positions — while a stylus is nearby, a
    // coasting fling stops hiding the cells from hit-testing.
    // Born where the axis stands, as on the rail (F-143) — an orientation
    // switch or an unfold builds this sheet afresh, and a newborn 0 would be
    // recorded as a scroll.
    _frameScrollController = TwoAxisScrollController(
      bornAt: widget.frameAxisOffset ?? _ownedFrameAxisOffset,
    );
    // The columns too, where the project left them (F-267).
    _layerScrollController = TwoAxisScrollController(
      bornAt: widget.layerAxisOffset,
    );
    _frameScrollController.addListener(_frameAxis.handleScroll);
    _keptColumns = KeptAxisFollow(
      _layerScrollController,
      widget.layerAxisOffset,
      isMounted: () => mounted,
    );
    _frameWindowBucket.addListener(_frameScroll.handleFrameWindowBucket);
    _laidZoom.hear(widget.hooks.pixelsPerFrameListenable);
    _reveal.follow(null, widget.hooks);
  }

  /// Scrolling to the cursor, by the hand both grids share.
  late final TimelineGridReveal _reveal = TimelineGridReveal(this);

  @override
  TimelineGridMetrics get metrics => _metrics;

  @override
  ScrollController get frameScroll => _frameScrollController;

  @override
  ScrollController get rowScroll => _layerScrollController;

  @override
  TimelineRowEdges get rowEdges => _dragEdges;

  @override
  RowFreeze get rowFreeze => _rowFreeze;

  @override
  bool isFrozenRow(int index) =>
      _freeze.count > 0 && index >= _dragRows.length - _freeze.count;

  /// The columns a section pin freezes at the sheet's right end in the
  /// pass that drew them, and how far they reach (F-689-Q3) — none where
  /// nothing is pinned.
  ({int count, double extent}) _freeze = (count: 0, extent: 0.0);

  /// The freeze as a drag over the columns reads it ([RowFreezeScope]).
  RowFreeze get _rowFreeze =>
      RowFreeze(axis: Axis.horizontal, trail: _freeze.extent);

  @override
  void didUpdateWidget(covariant XSheetTimelineGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reveal.follow(oldWidget.hooks, widget.hooks);
    // 🗣️H78: another cut's axes are another place, as on the rail.
    _frameAxis.standOn(widget.frameAxisOffset ?? _ownedFrameAxisOffset);
    _keptColumns.standOn(widget.layerAxisOffset);
    _laidZoom.hear(widget.hooks.pixelsPerFrameListenable);
    // The host's metrics, at the zoom the sheet is laid at — and then the
    // zoom as it stands, the timeline's way (the playhead ROW held where it
    // stands, else the top-edge frame): a step where no place's zoom is
    // heard, none where the sheet was handed another place's axis (H78).
    _metrics = widget.metrics.atCell(_laidZoom.value);
    _laidZoom.show(
      anchored: identical(widget.frameAxisOffset, oldWidget.frameAxisOffset),
    );
  }

  @override
  void dispose() {
    _reveal.follow(widget.hooks, null);
    _laidZoom.dispose();
    _frameAxis.dispose();
    _frameScrollController
      ..removeListener(_frameAxis.handleScroll)
      ..dispose();
    _keptColumns.letGo();
    _layerScrollController.dispose();
    _frameWindowBucket.removeListener(_frameScroll.handleFrameWindowBucket);
    _frameGeometry.dispose();
    _windowedFrameGeometry.dispose();
    _railScrub.dispose();
    // ⛔Only our own — the host's outlives this sheet by design.
    _ownedFrameAxisOffset.dispose();
    _frameWindowBucket.dispose();
    _ownedRailExtent?.dispose();
    super.dispose();
  }

  // ── the range gestures: their own object ────────────────────────────
  //
  // The ONE collaborator both grids hold (timeline_grid_range_gestures.dart).
  // The State keeps the entry points its build tree calls.
  //
  // No pin: this grid's LayerRailWindow is a paint clip, every column stays
  // built, so nothing can unmount a held row mid-gesture.
  late final TimelineGridRangeGestures _rangeGestures =
      TimelineGridRangeGestures(
        hooks: () => widget.hooks,
        metrics: () => _metrics,
        dragRows: () => _dragRows,
        dragEdges: () => _dragEdges,
        rangeMove: _rangeMoveResolver,
      );

  /// Frame cells the current viewport needs to be fully papered (UI-R12
  /// #16) — recorded by build's outer LayoutBuilder. Zero until layout.
  int _viewportFillFrameCells = 0;

  /// The legend in the corner, the rail's hand ([TimelineGridLegendRail]).
  late final TimelineGridLegendRail _legendRail = TimelineGridLegendRail(this);

  @override
  TimelineGridHooks get hooks => widget.hooks;

  @override
  List<Layer> get layers => widget.layers;

  @override
  List<TimelineDisplayRow> get drawnRows => _dragRows;

  /// The row's fold twirl — [timelineGroupFoldFor] bound to this grid's hooks.
  TimelineGroupFold _groupFoldFor(TimelineDisplayRow row) =>
      timelineGroupFoldFor(
        row: row,
        attachGroups: widget.hooks.attachGroups,
        onToggle: widget.hooks.onToggleGroupFold,
      );

  /// The display entries of the pass in flight, for the drag's row → slot
  /// conversion (see [effectHeaderRowsOf]).
  List<TimelineDisplayRow> _dragRows = const [];

  /// Where [_dragRows] sit across the sheet — what a pointer's x is read
  /// in, beside the list it is counted in.
  TimelineRowEdges _dragEdges = TimelineRowEdges.uniform(0, 0);

  /// Which elements each column is built in — its header's and its cells'
  /// alike, as the rail's rows and the timeline's cells are ([RowBerths]).
  final RowBerths _rowBerths = RowBerths();

  /// The berths of the columns the pass in flight DRAWS.
  late RowBerthMap _berths;

  Widget _buildRailSplitter(_SheetGeometry geometry) {
    final availableHeaderExtent = geometry.availableHeaderExtent;
    final naturalHeaderBlockExtent = geometry.naturalHeaderBlockExtent;
    return LayerRailSplitter(
      key: const ValueKey<String>('xsheet-rail-splitter'),
      axis: Axis.vertical,
      extent: _railExtent,
      naturalExtent: naturalHeaderBlockExtent,
      availableExtent: availableHeaderExtent,
    );
  }

  /// The grid sheet under the columns (I-44) — the timeline's, turned on
  /// its side: every column's ground, every frame line and every column
  /// seam, once.
  Widget _buildGridSheet(
    List<TimelineDisplayRow> entries,
    TimelineRowEdges edges,
  ) {
    return TimelineRowsGridSheet(
      key: const ValueKey<String>('xsheet-grid-sheet'),
      axis: Axis.vertical,
      rows: entries,
      edges: edges,
      frameCellExtent: _metrics.frameCellWidth,
      activeLayer: widget.hooks.activeLayer,
      standing: widget.hooks.currentRowHooks?.currentRow,
      geometry: _windowedFrameGeometry,
      windowBucket: _frameWindowBucket,
    );
  }

  Widget _buildFrameVerticalViewport(
    Widget columns,
    Widget? frozenColumns,
    List<TimelineDisplayRow> entries,
    _SheetGeometry geometry,
  ) {
    Widget stackOf(Widget body, {bool onTheEngine = true}) =>
        _frameStackOf(body, entries, geometry, onTheEngine: onTheEngine);
    return SingleChildScrollView(
      key: const ValueKey<String>('xsheet-frame-vertical-viewport'),
      controller: _frameScrollController,
      child: DeviceGridScrollBody(
        controller: _frameScrollController,
        axisDirection: AxisDirection.down,
        child: SizedBox(
          height: _frameScroll._totalFrameContentHeight,
          // The timeline's stack, turned on its side: the grid sheet under
          // the columns (D32, I-44), the cursor layer over them, and where
          // the film stops stated over everything (the user's layer order).
          //
          // 🚨Built for the full frames, as the timeline's rows body is — a
          // scroll rebuilds nothing here: the columns and the cursor window
          // themselves off the bucket. ↩️The stack sat in a builder of the
          // bucket and handed the lanes and the cursor its window, so every
          // crossing built the whole frame body again
          // (xsheet-bucket-crossing-rebuilds-the-frame-body, 10-30).
          //
          // F-689-Q3: and the frozen columns' band held over it at the
          // right end — one stack whether a band is held or not, so a pin
          // builds nothing of the columns again.
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              stackOf(columns),
              if (frozenColumns == null
                      ? null
                      : _frozenBand(
                          extent: geometry.columnsContentWidth,
                          pane: () =>
                              stackOf(frozenColumns, onTheEngine: false),
                        )
                  case final band?)
                Positioned.fill(
                  key: const ValueKey<String>('xsheet-frozen-band'),
                  child: band,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// The timeline's frame stack turned on its side over [body], a pane of
  /// the columns — on the engine's screen where [onTheEngine].
  TimelineFrameGridStack _frameStackOf(
    Widget body,
    List<TimelineDisplayRow> entries,
    _SheetGeometry geometry, {
    bool onTheEngine = true,
  }) => TimelineFrameGridStack(
    axis: Axis.vertical,
    onTheEngine: onTheEngine,
    rowsBody: body,
    gridSheet: _buildGridSheet(entries, geometry.columnEdges),
    playheadExtent: _frameScroll._totalFrameContentHeight,
    playhead: _buildCursorLayer(
      entries,
      geometry.columnEdges,
      geometry.bodyViewportHeight,
    ),
    cutEndDrag: widget.hooks.cutEndDrag,
    dragPreview: widget.hooks.dragPreview,
    frameCellExtent: _metrics.frameCellWidth,
    playbackFrameCount: widget.hooks.playbackFrameCount,
    noriShiro: widget.hooks.noriShiro,
  );

  /// The cursor layer carries the playhead + selection visuals; ticks
  /// repaint it alone. Over the full frames, windowed off the bucket — the
  /// timeline's own (`LayerTimelineGrid._buildPlayhead`).
  Widget _buildCursorLayer(
    List<TimelineDisplayRow> entries,
    TimelineRowEdges edges,
    double bodyViewportHeight,
  ) {
    return TimelineCursorLayer(
      axis: Axis.vertical,
      currentRow: widget.hooks.currentRowHooks?.currentRow,
      selectedSemanticsKey: const ValueKey<String>('xsheet-selected-cell'),
      frameRangeSelection: widget.hooks.rangeHooks?.selection,
      // R27 #14: one band for cells and lanes alike.
      laneRangeSelection: widget.hooks.laneRange?.selection,
      dragPreview: widget.hooks.dragPreview,
      hover: _railScrub.frameHover.at,
      frameCursor: widget.hooks.frameCursor,
      rows: entries,
      edges: edges,
      activeLayer: widget.hooks.activeLayer,
      frameStartIndex: 0,
      frameEndIndexExclusive: _frameScroll.renderedFrameCount,
      leadingFrameSpacerWidth: 0,
      metrics: _metrics,
      crossAxisExtent: edges.total,
      windowBucket: _frameWindowBucket,
      viewportMainExtent: bodyViewportHeight,
    );
  }

  Widget _buildLayerHorizontalViewport(
    ColorScheme colorScheme,
    List<TimelineDisplayRow> entries,
    List<TimelineSectionRun> sectionRuns,
    _SheetGeometry geometry,
  ) {
    final availableHeaderExtent = geometry.availableHeaderExtent;
    final naturalHeaderBlockExtent = geometry.naturalHeaderBlockExtent;
    final splitterSlotExtent = geometry.splitterSlotExtent;
    final columnsContentWidth = geometry.columnsContentWidth;
    // The columns the scroll carries: those a pin freezes stand in its
    // band (F-689-Q3).
    final carriedEnd = entries.length - _freeze.count;
    // 🚨A ZOOM STEP BUILDS NO COLUMN (F-658 ③, the conte's law): built
    // here, with the sheet, and handed whole to the frames' viewport a step
    // builds again — the step finds the same widget and goes no further
    // into it. Its boxes read the frames as laid ([_frameGeometry]), and
    // its lane columns hear the step themselves. ↩️Built inside the
    // viewport, on the zoom, every column's box with it.
    // Where on the frames the pointer hovers over the columns (I-211-Q1):
    // the sheet's one hover, the rail's too — the timeline's way turned on
    // its side.
    final columns = HeldHoverRegion<TimelineFrameHover>(
      hover: _railScrub.frameHover,
      scrolled: () => Offset(
        singleScrollPixelsOf(_layerScrollController) ?? 0,
        _frameAxis.paintedOffset,
      ),
      at: (local) => timelineFrameHoverAt(
        local,
        axis: Axis.vertical,
        frames: _frameGeometry.value,
        rows: (
          edges: geometry.columnEdges,
          addressOf: timelineDisplayRowAddressOf(entries),
        ),
      ),
      child: _rowBerths.counting(
        _columns.buildColumns(entries, geometry.columnEdges, to: carriedEnd),
      ),
    );
    // F-689-Q3: the frozen columns' own body, on no screen of the engine —
    // the band holds them still, and a screen moves its tiles with the
    // scroll it hears. Its hover is the frozen columns': the band does not
    // scroll across the columns.
    final frozenColumns = _freeze.count == 0
        ? null
        : HeldHoverRegion<TimelineFrameHover>(
            hover: _railScrub.frameHover,
            scrolled: () => Offset(0, _frameAxis.paintedOffset),
            at: (local) => timelineFrameHoverAt(
              local,
              axis: Axis.vertical,
              frames: _frameGeometry.value,
              rows: (
                edges: geometry.columnEdges,
                addressOf: timelineDisplayRowAddressOf(entries),
              ),
            ),
            child: _rowBerths.counting(
              _columns.buildColumns(
                entries,
                geometry.columnEdges,
                from: carriedEnd,
              ),
            ),
          );
    // Every drag over the columns, and a file let go over them, told where
    // the frozen columns stand (F-689-Q3).
    return RowFreezeScope(
      freeze: _rowFreeze,
      child: SingleChildScrollView(
        key: const ValueKey<String>('xsheet-layer-horizontal-viewport'),
        controller: _layerScrollController,
        scrollDirection: Axis.horizontal,
        child: DeviceGridScrollBody(
          controller: _layerScrollController,
          axisDirection: AxisDirection.right,
          child: SizedBox(
            width: columnsContentWidth,
            child: Column(
              children: [
                // The header's wheel is its window's, as its pan is: a notch
                // pushes the window down the headers, and with Shift the
                // layers across, as a notch over the cells does (F-447-Q1,
                // [PanSlideRegion]).
                // ↩️F-159 (유저 2026-09-18: 「x시트에서 레이어 영역의 휠을
                // 통한 스크롤이 작동안함. 타임라인이랑 법 통일」) took every
                // notch here for the layers. F-447 (유저 10-23: 「x시트의
                // 레이어영역의 휠조작이 작동안함 … 프레임 영역이랑 법
                // 통일」) asked again, and its Q1 chose the area's own law —
                // the pan's.
                LayerRailWindow(
                  axis: Axis.vertical,
                  rail: _railExtent,
                  naturalExtent: naturalHeaderBlockExtent,
                  availableExtent: availableHeaderExtent,
                  child: Column(
                    children: [
                      // The paper sheet's group headings: one
                      // bracket cell per section run, wrapping
                      // its columns.
                      // The frozen sections' brackets held with their
                      // columns (F-689-Q3).
                      Stack(
                        children: [
                          _sectionBandRow(sectionRuns, geometry, named: true),
                          if (_frozenBand(
                                extent: columnsContentWidth,
                                pane: () =>
                                    _sectionBandRow(sectionRuns, geometry),
                              )
                              case final band?)
                            Positioned.fill(
                              key: const ValueKey<String>(
                                'xsheet-frozen-band-sections',
                              ),
                              child: band,
                            ),
                        ],
                      ),
                      // 🆕F-26 (유저 2026-08-24):
                      // 「선택범위ui도 예전모습 그대로
                      // **하나하나 실루엣 선택**되고
                      // 있음」 — the sheet ringed each
                      // selected column on its own
                      // while the rail drew ONE band
                      // per contiguous run. Same
                      // widget, turned on its side.
                      //
                      // The lines a carry draws over ALL of the strip
                      // ([RailRowLines]): a line's word is wider than a
                      // column, and the columns after it painted over it
                      // (F-393 ②).
                      RailRowLines(
                        drag: widget.hooks.rowDragHooks?.drag,
                        // 🚨The rail's bulk-drag, TURNED ON ITS SIDE. Same
                        // widget, same columns; the x-sheet is the rail
                        // transposed, so the sweep runs ACROSS the layer
                        // columns instead of down the rows — over the
                        // frozen columns' band too, which stands inside it
                        // as the timeline's does: a press on a pinned
                        // column's eye is the sweep's (F-689-Q3).
                        child: RailColumnSwipe<TimelineDisplayRow>(
                          axis: Axis.horizontal,
                          columns: _columns.swipeColumns(),
                          rowsIn: (from, to) => _columns.columnsIn(
                            from,
                            to,
                            entries,
                            geometry.columnEdges,
                          ),
                          child: Stack(
                            children: [
                              _rowBerths.counting(
                                Row(
                                  children: _headers.headers(
                                    entries,
                                    geometry.columnEdges,
                                    to: carriedEnd,
                                  ),
                                ),
                              ),
                              if (widget.hooks.rowSelection case final selection?)
                                Positioned.fill(
                                  child: TimelineRowSelectionBands(
                                    axis: Axis.vertical,
                                    selection: selection,
                                    rows: [
                                      for (final entry in entries) entry.address,
                                    ],
                                    edges: geometry.columnEdges,
                                    crossExtent: _headers.naturalHeaderExtent,
                                  ),
                                ),
                              // F-689-Q3: the frozen columns' headers, held at the
                              // right end over the headers scrolled under them.
                              if (_frozenBand(
                                    extent: columnsContentWidth,
                                    pane: () => _frozenHeaders(
                                      entries,
                                      geometry,
                                      from: carriedEnd,
                                    ),
                                  )
                                  case final band?)
                                Positioned.fill(
                                  key: const ValueKey<String>(
                                    'xsheet-frozen-band-headers',
                                  ),
                                  child: band,
                                ),
                              // The sheet's header strip is the rail turned on its
                              // side, so it is the same place entrance, along x.
                              if (widget.hooks.onDropMediaAssetBetweenLayers
                                  case final onDrop?)
                                Positioned.fill(
                                  child: LayerPlacementEntrance(
                                    key: const ValueKey<String>(
                                      'xsheet-layer-placement-entrance',
                                    ),
                                    rowAxis: Axis.horizontal,
                                    rows: () =>
                                        (rows: _dragRows, edges: _dragEdges),
                                    onHover:
                                        widget.hooks.rowDragHooks?.onPlacementHover,
                                    onLeave:
                                        widget.hooks.rowDragHooks?.onPlacementLeave,
                                    accepts:
                                        widget.hooks.rowDragHooks?.acceptsPlacement,
                                    onDrop: onDrop,
                                  ),
                                ),
                              if (widget.hooks.layerMatte case final hands?)
                                Positioned.fill(
                                  child: LayerMatteEntrance(
                                    key: const ValueKey<String>(
                                      'xsheet-layer-matte-entrance',
                                    ),
                                    rowAxis: Axis.horizontal,
                                    rows: () =>
                                        (rows: _dragRows, edges: _dragEdges),
                                    hands: hands,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Reserves the gap the splitter
                // floats over.
                SizedBox(height: splitterSlotExtent),
                Expanded(
                  child: ScrollConfiguration(
                    // The rail between the frame numbers
                    // and the cells is THE scrollbar; the
                    // desktop auto-overlay was the
                    // duplicate (UI-R10 #22).
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: _laidZoom.onTheZoom(() {
                      _followTheFrameAxis(geometry.bodyViewportHeight);
                      return _buildFrameVerticalViewport(
                        columns,
                        frozenColumns,
                        entries,
                        geometry,
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The paper sheet's group headings: one bracket cell per section run,
  /// wrapping its columns — [named] where a probe measures where the band
  /// sits against the headers it caps (F-32); the frozen band's copy is not.
  Widget _sectionBandRow(
    List<TimelineSectionRun> sectionRuns,
    _SheetGeometry geometry, {
    bool named = false,
  }) => Row(
    key: named ? const ValueKey<String>('xsheet-section-band-row') : null,
    children: [
      for (final run in sectionRuns)
        _XSheetSectionBandCell(
          run: run,
          height: XSheetTimelineGrid._sectionBandHeight,
          extent: timelineSectionRunExtent(run, geometry.columnEdges),
        ),
    ],
  );

  /// The frozen columns' headers as the strip lays them (F-689-Q3): their
  /// headers from [from] on, the selection's bands over them and the lines
  /// a carry draws at their edges.
  Widget _frozenHeaders(
    List<TimelineDisplayRow> entries,
    _SheetGeometry geometry, {
    required int from,
  }) => RailRowLines(
    drag: widget.hooks.rowDragHooks?.drag,
    child: Stack(
      children: [
        _rowBerths.counting(
          Row(
            children: _headers.headers(
              entries,
              geometry.columnEdges,
              from: from,
            ),
          ),
        ),
        if (widget.hooks.rowSelection case final selection?)
          Positioned.fill(
            child: TimelineRowSelectionBands(
              axis: Axis.vertical,
              selection: selection,
              rows: [for (final entry in entries) entry.address],
              edges: geometry.columnEdges,
              crossExtent: _headers.naturalHeaderExtent,
            ),
          ),
      ],
    ),
  );

  /// The frozen columns' band over a strip of the sheet [extent] across,
  /// [pane] its layers as the strip lays them ([FrozenRowsBand], F-689-Q3)
  /// — null where nothing is frozen.
  Widget? _frozenBand({
    required double extent,
    required Widget Function() pane,
  }) => frozenRowsBandsOf(
    freeze: _rowFreeze,
    controller: _layerScrollController,
    extent: extent,
    pane: pane,
  )[FrozenEdge.trail];

  Widget _buildVerticalScrollbar(_SheetGeometry geometry) {
    final bodyViewportHeight = geometry.bodyViewportHeight;
    final totalFrameContentHeight = _frameScroll._totalFrameContentHeight;
    return TimelineVerticalScrollbarRail(
      key: const ValueKey<String>('xsheet-vertical-scrollbar'),
      controller: _frameScrollController,
      viewportHeight: bodyViewportHeight,
      contentHeight: totalFrameContentHeight,
    );
  }

  Widget _buildRailCursorOverlay(_SheetGeometry geometry) {
    final bodyViewportHeight = geometry.bodyViewportHeight;
    return TimelineRulerCursorOverlay(
      keyValue: 'xsheet-rail-cursor-overlay',
      axis: Axis.vertical,
      playhead: widget.hooks.frameCursor,
      repaintSignal: widget.hooks.frameReadySignal,
      windowBucket: _frameWindowBucket,
      viewportMainExtent: bodyViewportHeight,
      geometry: _windowedFrameGeometry,
      renderedFrames: _frameScroll.renderedFrameCount,
      cellWidth: _metrics.frameCellWidth,
      readyRunsIn: widget.hooks.readyRunsIn,
    );
  }

  Widget _buildRailScrubArea(_SheetGeometry geometry) {
    final bodyViewportHeight = geometry.bodyViewportHeight;
    final totalFrameContentHeight = _frameScroll._totalFrameContentHeight;
    return TimelineFrameScrubArea(
      key: const ValueKey<String>('xsheet-frame-rail-scrub-area'),
      scrub: _railScrub,
      child: ClipRect(
        key: _railScrubViewportKey,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minHeight: totalFrameContentHeight,
          maxHeight: totalFrameContentHeight,
          minWidth: _metrics.layerControlsWidth,
          maxWidth: _metrics.layerControlsWidth,
          // Pixels move the TRANSLATE only; the
          // rail painter windows itself off the
          // offset (UI-R15 — no bucket rebuild).
          //
          // R9 #3 (transposed): the RAW scroll
          // position, overscroll included —
          // the clamp is for correcting the
          // CONTROLLER, not for paint.
          //
          // 🚨★★★F-32: THE SAME
          // CORRECTION THE CELLS GET.
          //
          // 유저: 「해당 레이어 영역
          // 자체가 밀림 … 띠가 살짝
          // 아래로 2px정도?」 — and it
          // only happens 「스크롤에
          // 따라」, which is the tell.
          //
          // The frame CELLS scroll
          // through
          // [DeviceGridScrollBody],
          // which cancels the offset's
          // sub-device-pixel fraction.
          // This rail moved by a RAW
          // translate, so it kept that
          // fraction — 🧪measured at
          // ratio 1.5: rail 360.0 vs
          // cells 359.667, a third of a
          // logical pixel apart, at
          // rest identical.
          //
          // ⛔Not a rounding of its own
          // here: the correction is
          // that widget's, and a second
          // copy of the arithmetic is
          // how the two drift apart
          // again the next time either
          // is touched.
          //
          // ↩️F-95: the translate read a
          // NOTIFIER that a resize past
          // the end never reached; the
          // follower reads the position
          // when it paints.
          child: ScrollFollower(
            controller: _frameScrollController,
            axisDirection: AxisDirection.down,
            child: Builder(
              builder: (context) {
                return SizedBox(
                  width: _metrics.layerControlsWidth,
                  height: totalFrameContentHeight,
                  child: Stack(
                    children: [
                      // SPLIT (shared with the
                      // horizontal rulers): the
                      // numbers are static, so a
                      // seek no longer re-records
                      // a glyph per frame; the
                      // tint and the cached bar
                      // ride the overlay below.
                      // UI-R15: full bounds — the
                      // rail painter windows
                      // itself off the offset.
                      RepaintBoundary(
                        child: _XSheetFrameNumberRail(
                          frameStartIndex: 0,
                          frameEndIndexExclusive: _frameScroll.renderedFrameCount,
                          playhead: widget.hooks.frameCursor,
                          hover: _railScrub.hover,
                          playbackFrameCount: widget.hooks.playbackFrameCount,
                          leadingFrameSpacerHeight: 0,
                          trailingFrameSpacerHeight: 0,
                          metrics: _metrics,
                          framesPerSecond: _countingFps,
                          rulerView: widget.hooks.rulerView,
                          pages: widget.hooks.sheetPages,
                          windowBucket: _frameWindowBucket,
                          viewportMainExtent: bodyViewportHeight,
                          geometry: _windowedFrameGeometry,
                          markers: widget.hooks.rulerMarkers,
                        ),
                      ),
                      Positioned.fill(
                        child: _buildRailCursorOverlay(geometry),
                      ),
                      // 🚨F-244: the two marks
                      // a drag moves, on a layer
                      // of their own — as the
                      // timeline ruler's, and drawn
                      // live as its are
                      // (`TimelineFrameRuler`).
                      TickOverlay(
                        alwaysLive: true,
                        children: [
                          // UI-R18 #14: the rail's
                          // line follows the live
                          // trim preview so it
                          // never splits from the
                          // body's — and flies the
                          // rulers' flag, held as
                          // theirs is (H106).
                          RulerEndLine(
                            axis: Axis.vertical,
                            playbackFrameCount:
                                widget.hooks.playbackFrameCount,
                            metrics: _metrics,
                            dragPreview: widget.hooks.dragPreview,
                            cutId: widget.hooks.cutEndDrag?.cutId,
                            drag: widget.hooks.cutEndDrag,
                          ),
                          // The のりしろ mark,
                          // transposed: a length
                          // below the cut's end,
                          // riding a drag as the
                          // timeline ruler's does.
                          TimelineRulerNoriShiro(
                            dragPreview: widget.hooks.dragPreview,
                            cutId: widget.hooks.cutEndDrag?.cutId,
                            playbackFrameCount:
                                widget.hooks.playbackFrameCount,
                            noriShiro: widget.hooks.noriShiro,
                            metrics: _metrics,
                            axis: Axis.vertical,
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const layerAxisScrollbarExtent = timelineBottomScrollbarRailHeight;

    // The law, the glide stop and the overscroll clamp — [TimelineGridShell]
    // carries the PEN-9 / PEN-12 #7 / D43-2 decisions for both grids; this
    // is the horizontal grid's twin.
    return TimelineGridShell(
      ground: colorScheme.surfaceContainerHighest,
      framesPerSecond: _countingFps,
      seLinesRead: widget.hooks.seLinesRead,
      activeLayer: widget.hooks.activeLayer,
      controllers: [_frameScrollController, _layerScrollController],
      layers: widget.layers,
      attachGroups: widget.hooks.attachGroups,
      child: ValueListenableBuilder<double?>(
        valueListenable: _railExtent,
        builder: (context, _, _) => LayoutBuilder(
          builder: (context, constraints) {
            // The header block is ALWAYS its natural extent; the splitter
            // says how much of it the panel shows. R10 R6 packed the name
            // and R6a scaled the whole column — both are retired, and with
            // them the arithmetic that had to guarantee the sheet a
            // minimum reserve the header could not eat.
            final naturalHeaderBlockExtent = _headers._naturalHeaderBlockExtent;
            // What the sheet can spare for the header block — the ONE
            // value the window, scrollbar and splitter read
            // ([layerRailAvailableExtent]; the header is the rail stood
            // up, so its axis is vertical).
            final availableHeaderExtent = layerRailAvailableExtent(
              constraints,
              railAxis: Axis.vertical,
              scrollbarLaneExtent: layerAxisScrollbarExtent,
            );
            final headerBlockHeight = layerRailWindowOnTheGrid(
              context,
              _railExtent,
              naturalExtent: naturalHeaderBlockExtent,
              availableExtent: availableHeaderExtent,
            );
            // The grip's own slot gives ground last: in a panel so short
            // that even a zero-height window plus 5px would overflow
            // (the header sweep goes down to 20px), the slot is what
            // shrinks rather than a yellow stripe appearing.
            final splitterSlotExtent = constraints.hasBoundedHeight
                ? math.min(
                    LayerRailSplitter.thickness,
                    math.max(
                      0.0,
                      constraints.maxHeight -
                          layerAxisScrollbarExtent -
                          headerBlockHeight,
                    ),
                  )
                : LayerRailSplitter.thickness;
            final bodyViewportHeight = constraints.hasBoundedHeight
                ? (constraints.maxHeight -
                          layerAxisScrollbarExtent -
                          headerBlockHeight -
                          splitterSlotExtent)
                      .clamp(0.0, double.infinity)
                      .toDouble()
                : 0.0;
            // Recorded for what lays the frames outside any build — the
            // window on a bucket crossing, the cells on a zoom step.
            // ⚠️Before the geometry is published: the window is laid over
            // this extent.
            _frameViewportExtent = bodyViewportHeight;
            // Viewport paper fill (UI-R12 #16): the frame column runs to the
            // body's bottom edge — recorded before every consumer of
            // [_renderedFrameCount] below.
            _viewportFillFrameCells = endlessViewportFillFrames(
              viewportExtent: _frameViewportExtent,
              frameCellExtent: _metrics.frameCellWidth,
            );
            // And the frames the columns lay out by, published from here —
            // above the columns and the frame-number rail both, so the
            // columns are built by no publishing of their own.
            _frameScroll.publishFrameGeometry();

            // Hidden sections contribute no columns; the section band above
            // the headers carries each section's bracket (shared row/run
            // policy with the horizontal grid).
            final entries = widget.hooks.displayRows(
              widget.layers,
              lanesForLayer: widget.hooks.lanesOf,
              // R9 #23: the sheet's lanes open LEFTWARD — one axis rule
              // with the horizontal grid's downward one, so "further from
              // the layer means applied later" reads the same in both.
              lanesPrecedeLayer: true,
            );
            // The row drag counts COLUMNS and lands on slots; only this
            // list knows how many columns sit between two fx headers.
            _dragRows = entries;
            // The columns' view: the sheet less the frame-number rail and
            // the scrollbar column beside it (the row of three below) —
            // as far as an enlarged graph stands (I-89 ③D).
            final columnsView = constraints.hasBoundedWidth
                ? math.max(
                    0.0,
                    constraints.maxWidth -
                        _metrics.layerControlsWidth -
                        _metrics.verticalScrollbarWidth,
                  )
                : 0.0;
            TimelineRowEdges lay(List<TimelineDisplayRow> laid) =>
                timelineRowEdgesOf(laid, _metrics, view: columnsView);
            _dragEdges = lay(entries);
            // ⚠️AFTER the line above: the sheet draws the silhouette column
            // the timeline draws, and the gap is counted on the list
            // without it ([rowsWithSilhouette]).
            final drawnEntries = rowsWithSilhouette(
              entries,
              widget.hooks.dragPreview?.value,
            );
            // Over the DRAWN columns: the headers and the cells are both
            // built from them.
            _berths = _rowBerths.berthsFor(
              drawnEntries,
              world: widget.hooks.substrateGeneration,
            );
            // Drawn, so the content is one column wider while a file
            // hovers — an extent that forgot it would clip the column it
            // pushed along.
            final columnEdges = identical(drawnEntries, entries)
                ? _dragEdges
                : lay(drawnEntries);
            // The bundles are FIELDS here (the x-sheet reads them from more
            // than one builder), so the assignment stays and only the
            // construction moved.
            _rangeGesture = _rangeGestures.rangeGestureFor(entries);
            _laneRange = _rangeGestures.laneRangeFor(
              entries,
              band: _rangeGesture,
            );
            // The DRAWN columns: the band brackets what is on screen, and a
            // silhouette column standing in the drawing section belongs
            // inside that bracket.
            final sectionRuns = timelineSectionRuns(drawnEntries);
            // F-689-Q3: the columns a section pin freezes, from the right
            // end the sections stand at.
            final frozenColumns = timelineFrozenRowCount(
              sectionRuns.reversed,
              widget.hooks.pinnedSections,
            );
            _freeze = (
              count: frozenColumns,
              extent:
                  columnEdges.total -
                  columnEdges.startOf(drawnEntries.length - frozenColumns),
            );

            // ONE value for the seven numbers above — see [_SheetGeometry].
            final geometry = _SheetGeometry(
              availableHeaderExtent: availableHeaderExtent,
              naturalHeaderBlockExtent: naturalHeaderBlockExtent,
              splitterSlotExtent: splitterSlotExtent,
              bodyViewportHeight: bodyViewportHeight,
              columnEdges: columnEdges,
            );
            // The DRAWN end, following a live trim so the blue line, the wash
            // edge and the ruler's letters never split from the red line
            // mid-drag (one function, four surfaces).

            return Stack(
              children: [
                Column(
                  children: [
                    // The LAYER axis runs across the sheet, so its scrollbar is
                    // the strip along the top — and the corner at its start, over
                    // the frame axis's bar (F-459-Q1), holds the seconds toggle.
                    SizedBox(
                      height: layerAxisScrollbarExtent,
                      child: Row(
                        children: [
                          TimelineRulerViewCorner(
                            key: const ValueKey<String>(
                              'xsheet-time-display-toggle-button',
                            ),
                            width: _metrics.verticalScrollbarWidth,
                            height: layerAxisScrollbarExtent,
                            rulerView: widget.hooks.rulerView,
                            onChanged: widget.hooks.onRulerViewChanged,
                          ),
                          SizedBox(width: _metrics.layerControlsWidth),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, constraints) =>
                                  TimelineHorizontalScrollbarRail(
                                    key: const ValueKey<String>(
                                      'xsheet-horizontal-scrollbar',
                                    ),
                                    controller: _layerScrollController,
                                    viewportWidth:
                                        constraints.hasBoundedWidth
                                        ? constraints.maxWidth
                                        : 0.0,
                                    contentWidth: math.max(
                                      geometry.columnsContentWidth,
                                      _metrics.layerRowHeight,
                                    ),
                                    height: layerAxisScrollbarExtent,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ONE column, split by the splitter: the RAIL's
                          // own bar above it, the FRAME axis's below. The
                          // column was already here at 14px carrying only the
                          // frame bar — widening it and halving it was the
                          // whole change (the user saw this before I did).
                          // It stands at the sheet's far left — F-459-Q1
                          // (유저 2026-10-23): 「x시트의 왼쪽 끝을 원함. 룰러랑
                          // 칸 사이가 아님」. ↩️F-409 had stood it at the far
                          // right; before that it stood between the
                          // frame-number rail and the cells.
                          SizedBox(
                            width: _metrics.verticalScrollbarWidth,
                            child: Column(
                              children: [
                                LayerRailScrollbar(
                                  axis: Axis.vertical,
                                  rail: _railExtent,
                                  naturalExtent: naturalHeaderBlockExtent,
                                  availableExtent: availableHeaderExtent,
                                  laneExtent:
                                      _metrics.verticalScrollbarWidth,
                                  keyPrefix: 'xsheet',
                                ),
                                SizedBox(height: splitterSlotExtent),
                                Expanded(
                                  child: _laidZoom.onTheZoom(
                                    () => _buildVerticalScrollbar(geometry),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: _metrics.layerControlsWidth,
                            child: Column(
                              children: [
                                // R10 R6: the corner is the LEGEND COLUMN now.
                                // It used to read 'Frame' and label nothing —
                                // the sheet was the one grid whose columns had
                                // no headings at all. Same legend widget as the
                                // timeline's, stood up, so each icon lands on
                                // the header slot it names — and inside the same
                                // window, so the two are cut at one line.
                                LayerRailWindow(
                                  axis: Axis.vertical,
                                  rail: _railExtent,
                                  naturalExtent: naturalHeaderBlockExtent,
                                  availableExtent: availableHeaderExtent,
                                  child: _legendRail.header(
                                    axis: Axis.vertical,
                                    metrics: _metrics,
                                    railExtent: naturalHeaderBlockExtent,
                                  ),
                                ),
                                SizedBox(height: splitterSlotExtent),
                                Expanded(
                                  child: _laidZoom.onTheZoom(
                                    () => _buildRailScrubArea(geometry),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: widget.layers.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: EmptyStateText(
                                      AppText.strings.tlNoLayers,
                                      place: EmptyStatePlace.list,
                                    ),
                                  )
                                : ScrollConfiguration(
                                    // The custom rails ARE the scrollbars — the
                                    // desktop auto-overlay doubled the vertical one
                                    // (UI-R10 #22).
                                    behavior: ScrollConfiguration.of(
                                      context,
                                    ).copyWith(scrollbars: false),
                                    child: TwoAxisDrag(
                                      axes: [
                                        _layerScrollController,
                                        _frameScrollController,
                                      ],
                                      zoom: widget.hooks.zoomAt(
                                        _frameScrollController,
                                      ),
                                      child: _buildLayerHorizontalViewport(
                                        colorScheme,
                                        // THE drawing entrance — the columns
                                        // and their headers come from here,
                                        // so the silhouette column enters
                                        // once, for both.
                                        drawnEntries,
                                        sectionRuns,
                                        geometry,
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                // The grip floats over the 5px slot all three columns
                // reserve, over the headers. It starts after the
                // frame-number rail: that column is the FRAME axis's and
                // the splitter has nothing to say about it — and the bar
                // column stands before it since F-459-Q1.
                Positioned(
                  left:
                      _metrics.verticalScrollbarWidth +
                      _metrics.layerControlsWidth,
                  right: 0,
                  top: layerAxisScrollbarExtent + headerBlockHeight,
                  height: splitterSlotExtent,
                  child: _buildRailSplitter(geometry),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The vertical frame-number rail: the X-sheet counterpart of the
/// horizontal grid's frame header row, sharing its styling and dim rules.
class _XSheetFrameNumberRail extends StatelessWidget {
  const _XSheetFrameNumberRail({
    required this.frameStartIndex,
    required this.frameEndIndexExclusive,
    required this.playbackFrameCount,
    required this.leadingFrameSpacerHeight,
    required this.trailingFrameSpacerHeight,
    required this.metrics,
    this.framesPerSecond = 24,
    this.rulerView = FrameRulerView.frames,
    this.pages,
    this.windowBucket,
    this.viewportMainExtent = 0,
    this.geometry,
    this.playhead,
    this.hover,
    this.markers,
  });

  final int frameStartIndex;
  final int frameEndIndexExclusive;
  final int playbackFrameCount;
  final double leadingFrameSpacerHeight;
  final double trailingFrameSpacerHeight;
  final TimelineGridMetrics metrics;
  final int framesPerSecond;
  final FrameRulerView rulerView;

  /// How many frames a page of the cut's X-sheet holds — where the page
  /// view starts the rail's numbers again ([TimelineRulerScale.pages]).
  final TimelineRulerPages? pages;

  /// PRO-TIMELINE scrolling (UI-R15→R16): the painter windows itself off
  /// the quantized bucket — pass full bounds, repaint per span crossing.
  final ValueListenable<int>? windowBucket;
  final double viewportMainExtent;

  /// The window box the rail is laid in — its sheet's columns'
  /// ([TimelineRulerScale.geometry]).
  final TimelineFrameGeometryHandle? geometry;

  /// The playhead the rail writes its own pair at (I-16) — a null VALUE
  /// writes none; a rail without one (null) mounts the writing for its
  /// [markers] alone.
  final ValueListenable<int?>? playhead;

  /// The frame a pointer hovers over on the rail (I-209), written as the
  /// playhead's pair is — its scrub's (`TimelineFrameScrub.hover`); null
  /// writes none.
  final ValueListenable<int?>? hover;

  /// The cut's markers and their verbs (I-169) — the ruler's, down the
  /// rail's leading half.
  final RulerMarkerHooks? markers;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final height =
        leadingFrameSpacerHeight +
        frameRangeVisibleWidth(
          startFrameIndex: frameStartIndex,
          endFrameIndexExclusive: frameEndIndexExclusive,
          frameCellWidth: metrics.frameCellWidth,
        ) +
        trailingFrameSpacerHeight;
    // PAINTERIZED (UI-R14 #1, the ruler's UI-R13 #1 treatment — 통일화):
    // the whole rail is one CustomPaint; per-frame row widgets are gone.
    // Tests probe [TimelineRulerScale.modelAt]/`cellRectFor` through the
    // 'xsheet-frame-rail-paint' key; selection stays on the rail's
    // viewport-level scrub listener.
    final scale = TimelineRulerScale(
      axis: Axis.vertical,
      frameStartIndex: frameStartIndex,
      frameEndIndexExclusive: frameEndIndexExclusive,
      playbackFrameCount: playbackFrameCount,
      leadingFrameSpacer: leadingFrameSpacerHeight,
      crossExtent: metrics.layerControlsWidth,
      metrics: metrics,
      colorScheme: colorScheme,
      face: appFaceOf(DefaultTextStyle.of(context).style),
      numberType: XSheetFrameRailPainter.numberType,
      secondsFontSize: 8,
      framesPerSecond: framesPerSecond,
      rulerView: rulerView,
      pages: pages,
      windowBucket: windowBucket,
      viewportMainExtent: viewportMainExtent,
      geometry: geometry,
      // The RAIL grays its past-playback tail where the ruler does
      // not (UI-R18 #9) — see [TimelineRulerScale.pastPlaybackWash].
      pastPlaybackWash: AppColors.washUp.withValues(alpha: 0.72),
    );
    return SizedBox(
      key: const ValueKey<String>('xsheet-frame-number-rail'),
      width: metrics.layerControlsWidth,
      height: height,
      child: timelineRulerStripWithWriting(
        strip: CustomPaint(
          key: const ValueKey<String>('xsheet-frame-rail-paint'),
          painter: XSheetFrameRailPainter(scale: scale),
        ),
        writingKey: const ValueKey<String>('xsheet-rail-playhead-writing'),
        markersKey: const ValueKey<String>('xsheet-rail-markers'),
        writing: TimelineRulerPlayheadWritingPainter(
          scale: scale,
          playhead: playhead,
          hover: hover,
          layout: XSheetFrameRailPainter.glyphsAt,
          markers: markers,
        ),
      ),
    );
  }
}

/// The X-sheet frame rail as ONE CustomPainter (UI-R14 #1 — the shared
/// ruler's UI-R13 #1 treatment, transposed): number rows, the seconds
/// column, selection tint, playback dimming and the cached strip paint
/// in a single pass. Public for the test probe.
class XSheetFrameRailPainter extends CustomPainter
    with RepaintOnProps, RepaintOnWordBakes {
  XSheetFrameRailPainter({required this.scale})
    : super(repaint: scale.repaint);

  /// The frame scale this rail draws — the ruler's, field for field
  /// ([TimelineRulerScale]), the rect and the model with it. Only the paint
  /// is this rail's own.
  final TimelineRulerScale scale;

  @override
  void paintWords(Canvas canvas, Size size) {
    final colorScheme = scale.colorScheme;
    final linePaint = Paint()..strokeWidth = 1;
    // D8 (2026-08-18): the rail used to stroke a faint RECT around every
    // row — no cadence, no 6f/second strengthening, half a pixel off the
    // ruler's snap: one of the "미묘하게 다른 가이드선". It lays its paper
    // and its writing through the very call the horizontal ruler lays its
    // own with ([TimelineRulerScale.paintWindow] — once "the transposed
    // same thing", now the same code); the structural right edge still
    // paints once below.
    scale.paintWindow(canvas, glyphsAt);
    // The cached-range strip moved to [TimelineRulerCursorOverlay] (in its
    // vertical form, hugging the right edge): cached-ness is derived state
    // with no invalidation event, so it must repaint freely rather than
    // ride this gated painter.

    // The structural right edge, full strength, whatever the zoom.
    canvas.drawLine(
      Offset(size.width - 0.5, 0),
      Offset(size.width - 0.5, size.height),
      linePaint..color = colorScheme.outlineVariant,
    );
  }

  /// Where the rail writes at [frameIndex] — the second on the row's
  /// leading corner and the number centred — and with [current] the
  /// playhead's own pair there (I-16), in [timelineRulerPlayheadInk] as the
  /// ruler writes it.
  static List<TimelineGlyphPlacement> glyphsAt(
    TimelineRulerScale scale,
    int frameIndex, {
    required bool current,
  }) {
    final writing = scale.writingAt(frameIndex, current: current);
    final rect = scale.cellRectFor(frameIndex);
    final colorScheme = scale.colorScheme;
    final glyphs = <TimelineGlyphPlacement>[];
    // Seconds on the row's leading CORNER (UI-R10 #27): the second (counted
    // from 0, [timelineRulerSecondsLabel]) prints bold on its boundary row.
    //
    // R10 R6: the rail narrowed 72 → 28 with the frame-number rail now
    // derived from the ruler's height, and a centred 14pt three-digit
    // number filled the whole 28px — straight through a seconds glyph
    // that sat beside it. Both numbers converge on the SHARED ruler's
    // answers instead of the sheet growing an exception: the corner
    // placement ([secondsCornerGlyph]) and the 11pt base.
    // ⚠️A point smaller than the horizontal ruler: the rail narrowed to
    // 28px (R10 R6). The CORNER is the shared answer, the size is not.
    final second = secondsCornerGlyph(rect, (
      text: writing.second,
      fontSize: scale.secondsFontSize,
      color: scale.secondsInk(current: current),
      face: scale.face,
    ));
    if (second != null) {
      glyphs.add(second);
    }
    if (writing.number.isNotEmpty) {
      // Set in the type the cadence measured ([TimelineRulerScale.numberType]).
      final style = styleInked(
        scale.numberTypeAt(everyFrame: scale.labelEveryFrames == 1),
        scale.modelAt(frameIndex).outsidePlaybackRange
            ? colorScheme.onSurfaceVariant.withValues(alpha: 0.55)
            : colorScheme.onSurface,
      );
      final painter = laidOutGlyph(
        writing.number,
        scale.inkOf(style, current: current),
      );
      // Every row's number stands in a row of its own, so every one narrows
      // into it the way the ruler's do ([TimelineRulerScale.numberFitIn]).
      final fit = scale.numberFitIn(rect, painter);
      glyphs.add((
        painter: painter,
        offset: Offset(
          rect.center.dx - painter.width * fit.x / 2,
          rect.center.dy - painter.height / 2,
        ),
        fit: fit,
      ));
    }
    return glyphs;
  }

  /// The type the RAIL sets its numbers in ([TimelineRulerScale.numberType]):
  /// fitted into its row, at every cadence.
  ///
  /// R9 #4: the number SHRINKS to fit its row before it thins out — the
  /// horizontal ruler's rule, through the same helper. The 14 was
  /// hard-coded, so a zoomed-out row printed a 14pt glyph into a 6px
  /// slot.
  static TextStyle numberType(
    TimelineRulerScale scale, {
    required bool everyFrame,
  }) => styleSized(
    scale.face,
    // 14 → 11, the SHARED ruler's base (R10 R6). The 14 was the sheet's
    // own number, affordable only while the rail was 72 wide.
    timelineFittedGlyphFontSize(
      11,
      scale.metrics.frameCellWidth,
      crossExtent: scale.crossExtent,
    ),
  );

  // Shared laid-out-TextPainter cache (UI-R16): rail numbers repeat
  // across repaints — fresh layout per label was the debug hot spot.
  @override
  Object get props => (scale.drawn,);

  // ↩️Every row got a node, because "the rail numbers every frame" — which
  // stopped being so when its numbers began to thin with the ruler's
  // (R9 #4). A node stands where a number is written, the ruler's code
  // ([TimelineRulerScale.windowSemantics]).
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => scale.windowSemantics();
}

/// One cell of the section band above the layer headers: the paper sheet's
/// group heading wrapping its columns. Display-only — section visibility
/// lives on the toolbar toggles. The band label is horizontal already (the
/// band runs along the layer axis here).
class _XSheetSectionBandCell extends StatelessWidget {
  const _XSheetSectionBandCell({
    required this.run,
    required this.extent,
    required this.height,
  });

  /// Resolved per layout: the strip gives ground with the block (R10 R6).
  final double height;

  final TimelineSectionRun run;
  final double extent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: Container(
        width: extent,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.washDown,
          border: Border.all(color: colorScheme.outline, width: 1),
        ),
        // The band runs ALONG the layer axis, so its label stays
        // horizontal. It used to SHRINK into a narrow run; the rail-window
        // round retired that everywhere on screen, so a one-column run
        // ellipsises like any other label that outgrows its slot.
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: EllipsisText(
              timelineSectionLabel(run.section),
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 9,
                letterSpacing: 1.2,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The x-sheet's per-pass geometry: what one build computed from its
/// constraints and rows, and every slot below it reads.
///
/// Seven locals in one builder scope said this before it had a name,
/// which meant the layer viewport slot needed ten parameters to leave
/// build. The same finding as the layer grid's [_RowWindow]: when the
/// parameter list explodes, something has no name.
///
/// ⛔Not the zoom, nor what it lays — the frames' extent: a zoom step
/// builds no sheet ([LaidZoom]), so what reads it reads it as laid
/// ([_XSheetGridFrameScroll._totalFrameContentHeight]).
class _SheetGeometry {
  const _SheetGeometry({
    required this.availableHeaderExtent,
    required this.naturalHeaderBlockExtent,
    required this.splitterSlotExtent,
    required this.bodyViewportHeight,
    required this.columnEdges,
  });

  /// What the sheet can spare for the header block, or null when the
  /// height is unbounded.
  final double? availableHeaderExtent;
  final double naturalHeaderBlockExtent;
  final double splitterSlotExtent;
  final double bodyViewportHeight;

  /// Where the DRAWN columns sit across the sheet — the rail's
  /// [TimelineRowEdges], turned on its side.
  final TimelineRowEdges columnEdges;

  double get columnsContentWidth => columnEdges.total;
}
