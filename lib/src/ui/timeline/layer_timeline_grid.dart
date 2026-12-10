import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/layer.dart';
import 'held_row_pin.dart';
import 'timeline_grid_range_gestures.dart';
import 'timeline_scroll_offset_sync.dart';
import 'timeline_frame_axis_follower.dart';
import 'timeline_frame_geometry.dart'
    show TimelineFrameGeometry, TimelineFrameGeometryHandle;
import 'timeline_frame_window.dart' show TimelineNextPage;
import 'timeline_frame_coordinate_policy.dart' show timelineFrameEdge;
import 'layer_drop_policy.dart' show rowsWithSilhouette;
import 'layer_placement_entrance.dart';
import 'layer_controls_row_facts.dart';
import 'layer_row_drag.dart';
import 'timeline_edge_auto_pan.dart';
import 'timeline_frame_range_gesture.dart';
import 'timeline_ruler_cursor_overlay.dart';
import 'memo_token.dart' show ByIdentity, Kept, keptWhileSame;
import 'timeline_frame_scrub.dart';
import 'timeline_frame_cursor_layer.dart';
import 'held_hover.dart';
import 'timeline_frame_grid_stack.dart';
import 'timeline_frame_hover.dart';
import 'timeline_grid_sheet.dart';
import 'timeline_beat_lines.dart';
import 'timeline_frame_range_policy.dart';
import 'timeline_frame_scroll_viewport.dart';
import 'timeline_frame_ruler.dart';
import 'timeline_frame_rows_scroll_body.dart';
import 'layer_rail_window.dart';
import 'rail_column_swipe.dart';
import 'layer_label_controls.dart'
    show SectionBandZone, layerSectionLabelSlotWidth;
import 'timeline_grid_frame.dart';
import 'timeline_grid_metrics.dart';
import 'timeline_horizontal_offset_policy.dart';
import 'timeline_horizontal_scrollbar_rail.dart';
import 'property_lane_model.dart';
import 'timeline_lane_label.dart';
import 'timeline_lane_rows.dart';
import 'timeline_layer_controls_header.dart';
import 'timeline_grid_legend_rail.dart';
import 'timeline_grid_reveal.dart';
import 'timeline_layer_frame_body_layout.dart';
import '../widgets/empty_state_text.dart';
import '../widgets/named.dart';
import '../input/two_axis_drag.dart';
import 'timeline_grid_shell.dart';
import 'laid_zoom.dart';
import 'timeline_layer_controls_row.dart';
import 'timeline_section_policy.dart';
import 'timeline_row_freeze.dart';
import 'timeline_section_runs.dart';
import 'timeline_row_edges.dart';
import 'timeline_row_window_walk.dart';
import 'row_berths.dart';
import 'window_move_keep.dart';
import 'timeline_row_selection_bands.dart' show TimelineRowSelectionBands;
import 'timeline_vertical_scrollbar_rail.dart';
import 'timeline_visible_range.dart';

import '../../models/project_frame_rate.dart';
import '../text/app_strings.dart' show AppText;
import '../layout/device_grid_scroll_controller.dart';
import 'timeline_scroll_viewport.dart';
import 'timeline_grid_hooks.dart';
import 'timeline_swipe_columns.dart';

part 'layer_grid/layer_grid_rail_rows.dart';
part 'layer_grid/layer_grid_scroll.dart';
part 'layer_grid/layer_grid_row_drags.dart';

class LayerTimelineGrid extends StatefulWidget {
  const LayerTimelineGrid({
    super.key,
    required this.hooks,
    required this.layers,
    this.railExtent,
    this.frameAxisOffset,
    this.layerAxisOffset,
    this.metrics = TimelineGridMetrics.defaults,
  });

  final List<Layer> layers;

  /// What the session answers this grid — see [TimelineGridHooks]. The
  /// rail and the sheet read the SAME bundle, so neither can lack an
  /// answer the other has.
  final TimelineGridHooks hooks;

  /// The rail's window size, set by this grid's splitter and persisted by
  /// the workspace. Null = a session-local one of our own (tests, and any
  /// host that has no place to keep it).
  final LayerRailExtent? railExtent;

  /// Where the FRAME axis stands, in pixels — kept by the workspace beside
  /// [railExtent] and for the same reason: it has to outlive this grid.
  /// Null = a session-local one of our own, as with the rail.
  ///
  /// 🚨F-143 (유저 2026-09-16): 「꽤 오른쪽으로 스크롤한채로 접으면
  /// 간편오버레이는 첫 인덱스쪽을 보여주고있어서 … 타임라인 열면
  /// 스크롤바가 왼쪽으로 초기화되있는상태」. Folding the panel disposes this
  /// grid; the offset lived in it, so it went too — the folded row had
  /// nothing to read and the grid that came back started at zero.
  final ValueNotifier<double>? frameAxisOffset;

  /// Where the LAYER axis stands, in pixels down the rows — the project's,
  /// saved with it (F-267): the rows are born there, and every scroll of
  /// them writes it. Null = nobody keeps it; the rows start at the top.
  final ValueNotifier<double>? layerAxisOffset;

  /// Grid geometry; the frame-axis cell width carries the panel zoom.
  final TimelineGridMetrics metrics;

  @override
  State<LayerTimelineGrid> createState() => _LayerTimelineGridState();
}

class _LayerTimelineGridState extends State<LayerTimelineGrid>
    implements TimelineLegendHost, TimelineRevealHost {
  /// The integer rate the grid COUNTS with — the ruler's second marks
  /// and row labels are frame arithmetic, never real time (see
  /// [ProjectFrameRate.countingBase]).
  int get _countingFps => widget.hooks.projectFrameRate.countingBase;

  /// The grid's zoom as it is laid — its place's, heard here: a step lays
  /// the frames and builds no grid, nor the panel and host around it
  /// ([LaidZoom], F-658 ③). What reads the zoom as it builds — the ruler,
  /// the frame area, the frames' scrollbar — is built on it
  /// ([LaidZoom.onTheZoom]); the rail and the rows' model are not.
  late final LaidZoom _laidZoom = LaidZoom(
    asItStands: () =>
        widget.hooks.pixelsPerFrameListenable?.value ??
        widget.metrics.frameCellWidth,
    axis: () => _horizontalScrollController,
    anchorFrame: () => widget.hooks.frameCursor.value,
    lay: _layFrames,
  );

  /// The host's metrics at the zoom the grid is laid at.
  late TimelineGridMetrics _metrics = widget.metrics.atCell(_laidZoom.value);

  /// The frames laid at the zoom shown, where no build reaches them: the
  /// metrics, the cells that paper the view ([_viewportFillFrameCells]), the
  /// frames the rows and the ruler lay out by ([_publishFrames]).
  /// What is built on the zoom reads the rest.
  void _layFrames() {
    _metrics = widget.metrics.atCell(_laidZoom.value);
    _viewportFillFrameCells = endlessViewportFillFrames(
      viewportExtent: _frameViewExtent,
      frameCellExtent: _metrics.frameCellWidth,
    );
    _publishFrames();
  }

  /// How far along the frames the cells' view reaches, as the grid's last
  /// layout measured it — what the cells that paper it are counted for.
  double _frameViewExtent = 0;

  /// Identity-gated RAIL row memo (UI-R7 #1, the frame rows' memo idiom):
  /// a zoom step re-lays-out the frame grid, but the rail's Material-heavy
  /// control rows (tooltips, ink wells, sliders) don't depend on the zoom
  /// — identical inputs hand the SAME widget instance back so Flutter
  /// skips their whole subtree rebuild. What the row shows gates content
  /// ([LayerControlsRowFacts]); callbacks follow the R13-2 rule (host
  /// callbacks close over the stable session only).
  late final KeptLayerControlsRows _railRowMemo = KeptLayerControlsRows(
    _rowDrags.draggable,
  );

  // The rows and the frames are the grid: one sheet, dragged both ways at
  // once (F-351).
  late final TwoAxisScrollController _horizontalScrollController;
  late final TwoAxisScrollController _verticalScrollController;

  /// The frame-axis scroll offset as a NOTIFIER (UI-R9 #12a): a scroll
  /// pixel updates this value only — the ruler's translate and the window
  /// token subscribe, and the grid itself never rebuilds per pixel (the
  /// body is a real scrollable; pixels are free there).
  ///
  /// The host's when it keeps one ([LayerTimelineGrid.frameAxisOffset]) —
  /// the place's the grid shows now, which the follower below holds
  /// ([TimelineFrameAxisFollower.standOn]).
  ValueNotifier<double> get _frameAxisOffset => _frameAxis.frameAxisOffset;

  /// The fallback frame-axis offset for hosts that keep none of their own.
  final ValueNotifier<double> _ownedFrameAxisOffset = ValueNotifier<double>(0);

  /// The fallback rail extent for hosts that keep none of their own.
  LayerRailExtent? _ownedRailExtent;

  // ── the rail rows: their own object, in their own file ──────────────
  //
  // A collaborator (timeline/layer_grid/layer_grid_rail_rows.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _LayerGridRailRows _railRows = _LayerGridRailRows(this);

  /// The quantized frame-window token: the leading visible CELL index.
  /// Changes only on cell-boundary crossings — the grid re-windows the rows
  /// and the ruler from it ([_rewindowFrames]; sub-cell movement rebuilds
  /// nothing).
  final ValueNotifier<int> _frameWindowBucket = ValueNotifier<int>(0);

  /// The frames the cells' rows are laid along, the content's whole — what
  /// each row's box is as long as and a lane row's frames
  /// ([TimelineFrameRowsScrollBody.frames]). Published here, with its
  /// window ([_publishFrames]): where the grid lays out, where a zoom step
  /// lays the frames, and at every bucket crossing — none of which builds
  /// the rows' body (F-658 ③), as the X-sheet's and the conte's frames are
  /// published above their rows.
  final TimelineFrameGeometryHandle _frameGeometry =
      TimelineFrameGeometryHandle(
        const TimelineFrameGeometry(
          frameCellExtent: 1,
          frameStartIndex: 0,
          frameEndIndexExclusive: 0,
        ),
      );

  /// [_frameGeometry] through the frame axis' window — what the cells' rows
  /// are laid in ([TimelineFrameRowsScrollBody.geometry]), the grid sheet
  /// under them and the ruler over them: ONE handle, published above all
  /// three, as the X-sheet's and the conte's are (Q8 「타임라인 · X시트 · 콘티
  /// 한 법」). ↩️The ruler kept a window of its own (11-16): the rows' body
  /// published the rows' while it was laid out, and the ruler beside it may
  /// not be marked from there (Flutter asserts it).
  final TimelineFrameGeometryHandle _windowedFrameGeometry =
      TimelineFrameGeometryHandle(
        const TimelineFrameGeometry(
          frameCellExtent: 1,
          frameStartIndex: 0,
          frameEndIndexExclusive: 0,
        ),
      );

  /// The frames as laid — the zoom the grid is laid at, the frames it
  /// renders and the view it lays them in — published, and their window.
  void _publishFrames() {
    final frames = TimelineFrameGeometry(
      frameCellExtent: _metrics.frameCellWidth,
      frameStartIndex: 0,
      frameEndIndexExclusive: _renderedFrameCount,
      viewExtentPx: _frameViewExtent,
    );
    _frameGeometry.value = frames;
    _windowedFrameGeometry.value = frames.windowedAt(_frameWindowBucket.value);
  }

  /// The window the rows and the ruler are laid in, where the bucket stands
  /// now.
  void _rewindowFrames() {
    _windowedFrameGeometry.value = _frameGeometry.value.windowedAt(
      _frameWindowBucket.value,
    );
  }

  /// The ruler as built, and from what ([keptWhileSame]): the grid is
  /// built again for every announcement but a stand, and the ruler's
  /// LayoutBuilder, handed a new builder each time, built it again — 🔬19
  /// widgets and its two tick layers for an eye toggled (card
  /// an-eye-toggle-holds-the-ui-thread, 11-18, ㉢).
  final Map<Symbol, Kept<Object?>> _keptRuler = {};

  /// The bar's answer, handed to the ruler's moving strip through this and
  /// not through the ruler's build: a new function is the news that the
  /// answer may have moved ([ReadyRunsOfTheDocument]) — an eye toggled
  /// moves it — and only the strip prints it.
  late final ValueNotifier<ReadyRunsIn?> _readyRunsIn = ValueNotifier(
    widget.hooks.readyRunsIn,
  );

  /// The LAYER-axis twin of [_frameWindowBucket]: moves when the scroll
  /// carries the rows into another window ([_LayerGridScroll.standAt]). Only
  /// what lays the window's rows subscribes — the rail's rows, its selection
  /// bands and the cells' rows ([_RowWindowCut]).
  ///
  /// ↩️It gated the grid's whole body under the header (frame-panels-build-
  /// in-one-frame ④, 2026-10-29): a move kept the rows (③) and built the
  /// ruler, the scrollbar, the viewports and the cells' layers around them
  /// again — 119–180 elements a move.
  ///
  /// 🚨It exists because the vertical axis used to answer a row crossing
  /// with `setState(() {})` on this State — which reruns [build] from the
  /// top, and the first thing at the top is `buildTimelineDisplayRows` over
  /// every layer and every open lane. Scrolling a tall stack therefore
  /// rebuilt the row MODEL once per row, to change which slice of it gets
  /// widgets. The frame axis has not done that since UI-R9 #12a; this is
  /// the same shape, on the other axis.
  final ValueNotifier<int> _rowWindowBucket = ValueNotifier<int>(0);

  /// The window the rows are laid in, walked to where the scroll stands
  /// ([TimelineRowWindowWalk]) — a move lays them again through
  /// [_rowWindowBucket].
  late final TimelineRowWindowWalk _rowWalk = TimelineRowWindowWalk(
    view: _rowView,
    relay: () => _rowWindowBucket.value += 1,
  );

  /// Where the rows' view stands: over the rows the pass drew, at the
  /// scroll clamped to them (UI-R9 #9) — none before the pass has laid
  /// out a view, when every row is built.
  TimelineRowView? _rowView() {
    final viewport = _rowViewportExtent;
    if (viewport <= 0) {
      return null;
    }
    final edges = _drawnEdges;
    return (
      edges: edges,
      scrollOffset: _scroll._effectiveVerticalScrollOffset(
        requestedOffset: _verticalScrollOffset,
        viewportHeight: viewport,
        contentHeight: math.max(edges.total, _metrics.layerRowHeight),
      ),
      viewportExtent: viewport,
    );
  }

  double _verticalScrollOffset = 0;

  /// How far the rows' viewport reached in the pass that drew them — what
  /// the scroll's crossing cuts the window against ([_drawnEdges]).
  double _rowViewportExtent = 0;

  /// The rows a section pin keeps at the top of the view in the pass that
  /// drew them, and how far they reach ([timelineFrozenRowCount], F-689) —
  /// none where nothing is pinned.
  ({int count, double extent}) _freeze = (count: 0, extent: 0.0);

  /// The host's record of the layer axis ([LayerTimelineGrid.layerAxisOffset])
  /// followed — the place's the grid shows now, as the frame axis's is.
  late final KeptAxisFollow _keptRows;

  /// The frame axis following its controller (UI-R9 #11/#12a): the
  /// activity watch for the lazy endless SHRINK (never rescale the extent
  /// mid-gesture), the trailing room and the notifiers — one object, the
  /// same one the sheet and the storyboard hold.
  late final TimelineFrameAxisFollower _frameAxis = TimelineFrameAxisFollower(
    controller: _horizontalScrollController,
    frameAxisOffset: widget.frameAxisOffset ?? _ownedFrameAxisOffset,
    frameWindowBucket: _frameWindowBucket,
    cellExtent: () => _metrics.frameCellWidth,
    baseFrameCount: () => _visibleFrameCount,
    viewportFillFrames: () => _viewportFillFrameCells,
    rebuild: _rebuild,
    isMounted: () => mounted,
  );

  /// Where the playing run's next turn stands the frame axis — what the
  /// rows bake that page's tiles for while it plays this one.
  TimelineNextPage? _nextPage() =>
      _frameAxis.nextPage(runFrames: widget.hooks.runFrames);

  /// UI-R9 #9: each axis pulled to the offset the layout resolved, one
  /// frame later — one object per axis, the same one the sheet holds.
  late final TimelineScrollOffsetSync _horizontalSync = TimelineScrollOffsetSync(
    _horizontalScrollController,
    isMounted: () => mounted,
  );
  late final TimelineScrollOffsetSync _verticalSync = TimelineScrollOffsetSync(
    _verticalScrollController,
    isMounted: () => mounted,
  );
  final GlobalKey _rulerScrubViewportKey = GlobalKey();

  /// The sweepable columns — ONE list for both grids ([timelineSwipeColumns]).
  List<RailToggleColumn<TimelineDisplayRow>> _swipeColumns() =>
      timelineSwipeColumns(
        hooks: timelineRailSwipeHooks(widget.hooks, widget.layers),
      );

  @override
  void initState() {
    super.initState();
    // PEN-10: pen-friendly positions — while a stylus is nearby, a
    // coasting fling stops hiding the cells from hit-testing.
    //
    // 🚨★★BORN WHERE THE AXIS STANDS, NOT AT ZERO (F-143). Folding and
    // unfolding the panel remounted this grid (measured: a new controller
    // each time) until the workspace keyed the region (09-28), and builds it
    // afresh again since it is built only while open (10-23); switching
    // the orientation builds it afresh too, while the axis it shares stands
    // elsewhere. A controller born at 0 has no clients in its first layout, so
    // the sync there cannot pull it anywhere — and then the follower's
    // after-layout re-read (F-95) found the newborn 0 and recorded it as a
    // scroll, over the position the host had kept. Born at the kept offset,
    // the re-read reads back what was kept and records nothing.
    _horizontalScrollController = TwoAxisScrollController(
      bornAt: widget.frameAxisOffset ?? _ownedFrameAxisOffset,
    );
    // The rows too, where the project left them (F-267) — and the row
    // window is cut there from the first build, which runs before the
    // scrollable it windows has a position to read.
    final keptRows = widget.layerAxisOffset?.value ?? 0;
    _verticalScrollController = TwoAxisScrollController(
      bornAt: widget.layerAxisOffset,
    );
    _scroll.standAt(keptRows);
    _keptRows = KeptAxisFollow(
      _verticalScrollController,
      widget.layerAxisOffset,
      isMounted: () => mounted,
    );
    _horizontalScrollController.addListener(_frameAxis.handleScroll);
    _verticalScrollController.addListener(_scroll.handleVerticalScroll);
    _laidZoom.hear(widget.hooks.pixelsPerFrameListenable);
    _reveal.follow(null, widget.hooks);
    // Last: the frame axis stands its bucket where the scroll was kept as
    // it is first read above, and the rows' and the ruler's window reads
    // that axis.
    _frameWindowBucket.addListener(_rewindowFrames);
  }

  /// Scrolling to the cursor, by the hand both grids share.
  late final TimelineGridReveal _reveal = TimelineGridReveal(this);

  @override
  TimelineGridMetrics get metrics => _metrics;

  @override
  ScrollController get frameScroll => _horizontalScrollController;

  @override
  ScrollController get rowScroll => _verticalScrollController;

  @override
  TimelineRowEdges get rowEdges => _dragEdges;

  @override
  ({int count, double extent}) get frozenRows => _freeze;

  /// The freeze as a drag under the rows reads it ([RowFreezeScope]).
  RowFreeze get _rowFreeze =>
      RowFreeze(axis: Axis.vertical, lead: _freeze.extent);

  @override
  void didUpdateWidget(covariant LayerTimelineGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    _readyRunsIn.value = widget.hooks.readyRunsIn;
    _reveal.follow(oldWidget.hooks, widget.hooks);
    // 🗣️H78 (유저 2026-11-24 「내부컷도 마찬가지」): another cut's axes are
    // another place — the grid stands where that cut was left, keeping its
    // elements (I-57), and the zoom the cut comes with is no zoom step.
    // ↩️The grid was keyed by its cut: every row was built again on each
    // switch, which I-57 had taken away.
    _frameAxis.standOn(widget.frameAxisOffset ?? _ownedFrameAxisOffset);
    _keptRows.standOn(widget.layerAxisOffset);
    _laidZoom.hear(widget.hooks.pixelsPerFrameListenable);
    // The host's metrics, at the zoom the grid is laid at — and then the
    // zoom as it stands: a step where no place's zoom is heard, none where
    // the grid was handed another place's axis (H78).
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
    _horizontalScrollController
      ..removeListener(_frameAxis.handleScroll)
      ..dispose();
    _keptRows.letGo();
    _verticalScrollController
      ..removeListener(_scroll.handleVerticalScroll)
      ..dispose();
    // ⛔Only our own: the host's has to outlive this grid — that is the
    // whole reason it is the host's.
    _ownedFrameAxisOffset.dispose();
    _frameWindowBucket.dispose();
    _frameWindowBucket.removeListener(_rewindowFrames);
    _rulerScrub.dispose();
    _readyRunsIn.dispose();
    _frameGeometry.dispose();
    _windowedFrameGeometry.dispose();
    _rowWalk.dispose();
    _rowWindowBucket.dispose();
    _ownedRailExtent?.dispose();
    super.dispose();
  }

  /// The layer-axis position, or null when the controller is attached to
  /// anything other than exactly one view: `hasClients` only rules out
  /// zero, and `.offset` asserts on two as well.
  ScrollPosition? get _verticalPosition {
    final positions = _verticalScrollController.positions;
    return positions.length == 1 ? positions.first : null;
  }

  // ── the scroll: its own object, in its own file ─────────────────────
  //
  // A collaborator (timeline/layer_grid/layer_grid_scroll.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _LayerGridScroll _scroll = _LayerGridScroll(this);

  /// The door a collaborator rebuilds through - setState is protected,
  /// and a collaborator is not a subclass.
  void _rebuild(VoidCallback fn) => setState(fn);

  // ── the range gestures: their own object ────────────────────────────
  //
  // The ONE collaborator both grids hold (timeline_grid_range_gestures.dart).
  // The State keeps the entry points its build tree calls.
  late final TimelineGridRangeGestures _rangeGestures =
      TimelineGridRangeGestures(
        hooks: () => widget.hooks,
        metrics: () => _metrics,
        dragRows: () => _dragRows,
        dragEdges: () => _dragEdges,
        rangeMove: _rangeMoveResolver,
        // D42: EVERY range drag (select or move) takes the A5 grip, and the
        // held row is PINNED in the row window while it does.
        pin: _heldRow,
      );

  int get _visibleFrameCount => _rangeGestures.frameRangePolicy.visibleFrameCount;

  /// Frame cells the current viewport needs to be fully papered (UI-R12
  /// #16) — recorded by build's outer LayoutBuilder, like the effective
  /// offsets. Zero until the first layout.
  int _viewportFillFrameCells = 0;

  /// Render extent (UI-R12 #16 contract) — the follower's
  /// ([TimelineFrameAxisFollower.renderedFrameCount]).
  int get _renderedFrameCount => _frameAxis.renderedFrameCount;

  /// What moves the frames under a still pointer — the two scrolls and a
  /// zoom step: the grid's one hover hears it and asks again
  /// ([TimelineFrameScrub.frameHover]).
  late final Listenable _hoversMove = Listenable.merge([
    _horizontalScrollController,
    _verticalScrollController,
    _frameGeometry,
  ]);

  // ── the ruler scrub: the SHARED object ──────────────────────────────
  //
  // [TimelineFrameScrub], the one the X-sheet's rail holds too — the same
  // six members, turned by the axis (the audit's clone scan, round 8).
  late final TimelineFrameScrub _rulerScrub = TimelineFrameScrub(
    axis: Axis.horizontal,
    viewportKey: _rulerScrubViewportKey,
    controller: _horizontalScrollController,
    sinks: () => widget.hooks.scrubSinks,
    frameCellExtent: () => _metrics.frameCellWidth,
    renderedFrameCount: () => _renderedFrameCount,
    scrolledFrameOffset: () => _frameAxis.paintedOffset,
    runway: (hold: () => _frameAxis.hold(), letGo: () => _frameAxis.letGo()),
    hoverMoves: _hoversMove,
  );

  /// The legend over the rail, the x-sheet's hand ([TimelineGridLegendRail]).
  late final TimelineGridLegendRail _legendRail = TimelineGridLegendRail(this);

  @override
  TimelineGridHooks get hooks => widget.hooks;

  @override
  List<Layer> get layers => widget.layers;

  @override
  List<TimelineDisplayRow> get drawnRows => _dragRows;

  /// The display rows of the pass in flight — see [_effectHeaderRows].
  List<TimelineDisplayRow> _dragRows = const [];

  /// The build the rows are laid in: a move of the window keeps what they
  /// built, a build keeps nothing ([WindowMoveKeep]).
  Object _pass = Object();

  /// Where [_dragRows] sit — read by what turns a pointer into a row
  /// between builds (a drag, a placement, a reveal).
  TimelineRowEdges _dragEdges = TimelineRowEdges.uniform(0, 0);

  /// Where the rows the pass DREW sit — [_dragRows], and the silhouette a
  /// file held over the layer area stands in its gap. What the window was
  /// cut from, so the scroll's crossing reads it too.
  TimelineRowEdges _drawnEdges = TimelineRowEdges.uniform(0, 0);

  /// What [_dragEdges] and [_drawnEdges] were laid from ([_layRows]). The
  /// drawn rows stand for the pass: they are its rows, or a list made from
  /// them in it ([rowsWithSilhouette]) — a new pass is a new list either
  /// way.
  ({
    List<TimelineDisplayRow> drawn,
    double view,
    TimelineGridMetrics metrics,
  })?
  _laid;

  /// Lays [rows] into [_dragEdges] and [drawn] — the rows the pass DRAWS —
  /// into [_drawnEdges], both along a view [view] long; the drawn edges
  /// back.
  ///
  /// Laid where the view is measured, since an enlarged graph stands as far
  /// as the view lets one (I-89 ③D) — and once per pass and view: a row
  /// crossing rebuilds the builder that asks, never the rows.
  TimelineRowEdges _layRows(
    List<TimelineDisplayRow> rows,
    List<TimelineDisplayRow> drawn,
    double view,
  ) {
    if (_laid case (
      drawn: final laidDrawn,
      view: final laidView,
      metrics: final laidMetrics,
    ) when identical(laidDrawn, drawn) &&
        laidView == view &&
        laidMetrics == _metrics) {
      return _drawnEdges;
    }
    _laid = (drawn: drawn, view: view, metrics: _metrics);
    TimelineRowEdges lay(List<TimelineDisplayRow> laid) =>
        timelineRowEdgesOf(laid, _metrics, view: view);
    _dragEdges = lay(rows);
    return _drawnEdges = identical(drawn, rows) ? _dragEdges : lay(drawn);
  }

  /// The row, made draggable. The wrapper is built fresh every pass and the
  /// memoized row travels through it untouched — the drag state lives in a
  /// notifier the wrapper subscribes to, so a caret moving does not
  /// invalidate one cached row.
  ///
  /// A5 (2026-08-17): the row a drag gesture is HOLDING — move or select,
  /// layer row or fx header. Everything about why it exists, and why it is
  /// a plain field rather than a notifier, is on [HeldRowPin]; every drag
  /// surface of this grid takes and releases the SAME one.
  final HeldRowPin _heldRow = HeldRowPin();

  // ── the row drags: their own object ─────────────────────────────────
  //
  // A collaborator (timeline/layer_grid/layer_grid_row_drags.dart, a part of this
  // library). The State keeps the entry points its build tree calls.
  late final _LayerGridRowDrags _rowDrags = _LayerGridRowDrags(this);

  /// The section ZONES over the rail rows' reserved band slots (UI-R7 #2):
  /// one tinted zone per section run — the pre-R5 gutter bracket inside
  /// the rows (upright label centered across the run, tap = section
  /// flyout).
  ///
  /// Fed the FULL display-row list, never the window (A3 2026-08-17): a
  /// zone spans its section's first-to-last row in content coordinates, so
  /// the label sits at the section's true middle and scrolls away with the
  /// content instead of chasing the viewport, and a section scrolled out of
  /// view keeps its bracket mounted (reserve space, swap content). The
  /// x-sheet (full `entries`) and the storyboard (full group Column)
  /// already anchor their bands this way — the three surfaces share the
  /// same run functions on full lists now. Runs tile contiguously from row
  /// zero ([timelineSectionRuns] assigns every row a section), so the
  /// Column needs no leading spacer.
  Widget _sectionBandOverlay(
    List<TimelineDisplayRow> rows,
    TimelineRowEdges edges,
  ) {
    final runs = timelineSectionRuns(rows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final run in runs)
          KeyedSubtree(
            key: ValueKey<String>('section-bracket-${run.section.name}'),
            child: SectionBandZone(
              label: timelineSectionLabel(run.section),
              extent: timelineSectionRunExtent(run, edges),
            ),
          ),
      ],
    );
  }

  /// Resolves range-move row deltas against the rows built this pass.
  final TimelineRangeMoveRowResolver _rangeMoveResolver =
      TimelineRangeMoveRowResolver();

  /// The rows this pass builds. See [_RowWindow].
  _RowWindow _rowWindowFor(
    List<TimelineDisplayRow> rows,
    TimelineRowEdges edges,
  ) {
    final laid =
        _rowWalk.laid() ??
        TimelineVisibleRange(startIndex: 0, endIndexExclusive: rows.length);
    // F-689: the frozen rows are the band's ([_frozenWindow]) — the body
    // under it builds none of them.
    final frozen = math.min(_freeze.count, rows.length);
    final rowWindow = frozen == 0
        ? laid
        : TimelineVisibleRange(
            startIndex: math.max(laid.startIndex, frozen),
            endIndexExclusive: math.max(laid.endIndexExclusive, frozen),
          );
    final windowRows = rows.sublist(
      rowWindow.startIndex,
      rowWindow.endIndexExclusive,
    );
    final leadingRowSpacerHeight = edges.startOf(rowWindow.startIndex);
    final trailingRowSpacerHeight =
        edges.total - edges.startOf(rowWindow.endIndexExclusive);
    // A5: the row a drag is holding stays
    // built when the window slides past it —
    // otherwise its State (and the pan
    // recognizer in it) is disposed and the
    // grip silently releases mid-gesture.
    // O(1): exactly one extra row, carved out
    // of the spacer it falls in.
    final heldRow = _heldRow.held;
    var pinnedIndex = -1;
    if (heldRow != null) {
      pinnedIndex = rows.indexWhere((row) => row.address == heldRow);
      if (pinnedIndex < frozen ||
          pinnedIndex >= rowWindow.startIndex &&
              pinnedIndex < rowWindow.endIndexExclusive) {
        // Already built — by the window, or frozen, by the band.
        pinnedIndex = -1;
      }
    }
    final pinnedBefore = pinnedIndex >= 0 && pinnedIndex < rowWindow.startIndex;
    final pinnedAfter = pinnedIndex >= rowWindow.endIndexExclusive;
    return _RowWindow(
      range: rowWindow,
      rows: windowRows,
      edges: edges,
      leadingSpacerHeight: leadingRowSpacerHeight,
      trailingSpacerHeight: trailingRowSpacerHeight,
      pinnedIndex: pinnedIndex,
      pinnedBefore: pinnedBefore,
      pinnedAfter: pinnedAfter,
      berths: _rowBerths.berthsFor(
        rows,
        world: widget.hooks.substrateGeneration,
      ),
      pass: (_pass, edges),
    );
  }

  /// The frozen rows' window (F-689): every one of them, built wherever the
  /// scroll stands — the band holds them in view.
  _RowWindow _frozenWindow(
    List<TimelineDisplayRow> rows,
    TimelineRowEdges edges,
  ) {
    final count = math.min(_freeze.count, rows.length);
    return _RowWindow(
      range: TimelineVisibleRange(startIndex: 0, endIndexExclusive: count),
      rows: rows.sublist(0, count),
      edges: edges,
      leadingSpacerHeight: 0,
      trailingSpacerHeight: edges.total - edges.startOf(count),
      pinnedIndex: -1,
      pinnedBefore: false,
      pinnedAfter: false,
      berths: _rowBerths.berthsFor(
        rows,
        world: widget.hooks.substrateGeneration,
      ),
      pass: (_pass, edges),
    );
  }

  /// THE FROZEN ROWS' BAND over a pane of the body [extent] long (F-689):
  /// [pane] — the pane's own layers, laid as the body lays them — cut to
  /// the frozen rows and held at the view's top once the scroll has brought
  /// them there ([ScrollStillHold.atLeadingEdge]), on the grid's ground and
  /// taking every press inside it, so nothing of the rows scrolled under it
  /// shows or is pressed. A scroll moves its layer and builds nothing. Null
  /// where nothing is frozen.
  Widget? _frozenBand({
    required double extent,
    required Widget Function() pane,
  }) {
    final frozen = _freeze.extent;
    if (_freeze.count == 0 || frozen <= 0) {
      return null;
    }
    return ScrollStill(
      controller: _verticalScrollController,
      axisDirection: AxisDirection.down,
      hold: ScrollStillHold.atLeadingEdge,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: double.infinity,
          height: frozen,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minHeight: extent,
                maxHeight: extent,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: RowFreezeScope(
                    freeze: _rowFreeze,
                    onTheBand: true,
                    child: pane(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Which elements each row is built in — the rail's and the cells' alike.
  final RowBerths _rowBerths = RowBerths();

  /// The cells themselves: one row of frame cells per row the window
  /// builds, scrolled with the rail beside it.
  ///
  /// One of the three slots `TimelineFrameGridStack` layers. It takes the
  /// row window as one value and unpacks it under the names the tree below
  /// already uses — see [_RowWindow].
  Widget _buildFrameRowsBody(
    List<TimelineDisplayRow> rows,
    _RowWindow window,
    TimelineRangeGestureCallbacks? rangeGesture,
    TimelineLaneRangeCallbacks? laneRange,
  ) {
    final rowWindow = window.range;
    final windowRows = window.rows;
    final edges = window.edges;
    final leadingRowSpacerHeight = window.leadingSpacerHeight;
    final trailingRowSpacerHeight = window.trailingSpacerHeight;
    final pinnedIndex = window.pinnedIndex;
    // A graph's lanes hold no cells, so nothing of theirs on this side has
    // a gesture to keep alive — their graph is drawn whole by the window.
    final pinsCells = pinnedIndex >= 0 && rows[pinnedIndex].graph == null;
    final pinnedBefore = window.pinnedBefore && pinsCells;
    final pinnedAfter = window.pinnedAfter && pinsCells;
    return TimelineFrameRowsScrollBody(
      rows: windowRows,
      edges: edges,
      berths: window.berths,
      pass: window.pass,
      firstRowIndex: rowWindow.startIndex,
      leadingLayerSpacerHeight: leadingRowSpacerHeight,
      trailingLayerSpacerHeight: trailingRowSpacerHeight,
      // A5/D42: the held row rides
      // the CELLS window too — its
      // gesture layer must survive a
      // vertical auto-pan sliding
      // the window past it.
      pinnedLeadingRow: pinnedBefore ? rows[pinnedIndex] : null,
      pinnedLeadingOffset: pinnedBefore ? edges.startOf(pinnedIndex) : 0,
      pinnedTrailingRow: pinnedAfter ? rows[pinnedIndex] : null,
      pinnedTrailingOffset: pinnedAfter
          ? edges.startOf(pinnedIndex) -
                edges.startOf(rowWindow.endIndexExclusive)
          : 0,
      hooks: widget.hooks,
      windowBucket: _frameWindowBucket,
      frameAxisController: _horizontalScrollController,
      nextPage: _nextPage,
      frames: _frameGeometry,
      geometry: _windowedFrameGeometry,
      zoom: _laidZoom.shown,
      metrics: _metrics,
      rangeGesture: rangeGesture,
      laneRange: laneRange,
    );
  }

  /// The header's ruler, kept while what it reads stands ([_rulerFacts]).
  Widget _ruler(double headerHeight) => keptWhileSame(
    _keptRuler,
    #ruler,
    _rulerFacts(headerHeight),
    () => TimelineFrameAreaEdge(
      child: LayoutBuilder(
        builder: (context, constraints) => _rulerIn(
          constraints.hasBoundedWidth ? constraints.maxWidth : 0.0,
          headerHeight,
        ),
      ),
    ),
  );

  /// The ruler in a view [viewportWidth] wide.
  Widget _rulerIn(double viewportWidth, double headerHeight) {
    // R9 #3: the clamp answers ONE question — does the controller need
    // correcting after a viewport resize. What the ruler renders and
    // hit-tests at is the scroll position itself.
    _horizontalSync.synchronize(
      _scroll.effectiveHorizontalScrollOffset(
        requestedOffset: _frameAxisOffset.value,
        viewportWidth: viewportWidth,
      ),
    );
    // The rows' own end, through the axis' one law (F-220). ↩️Count × cell:
    // 0.4px short of the rows at the 19.2 a cut opens at (F-403).
    final contentWidth = timelineFrameEdge(
      _renderedFrameCount,
      _metrics.frameCellWidth,
    );
    return TimelineFrameScrubArea(
      key: const ValueKey<String>('timeline-frame-ruler-scrub-area'),
      scrub: _rulerScrub,
      child: SizedBox(
        key: _rulerScrubViewportKey,
        width: viewportWidth,
        height: headerHeight,
        child: _rulerFollowing(
          contentWidth: contentWidth,
          headerHeight: headerHeight,
          strip: _rulerStrip(viewportWidth, headerHeight, contentWidth),
        ),
      ),
    );
  }

  /// The ruler's strip, [contentWidth] long.
  ///
  /// PRO-TIMELINE scrolling (UI-R15): the strip builds ONCE at full width —
  /// its painter windows itself off the live offset (repaint-only), sub-cell
  /// pixels move the TRANSLATE alone, and the bucket re-windowing is gone.
  /// Ticks/warming still rebuild just this one host. The ruler is SPLIT
  /// (the storyboard's shape, now shared): a static strip that lays out a
  /// glyph per labeled frame, and a thin overlay carrying everything that
  /// moves. Keeping the cursor tint in the strip meant every SEEK
  /// re-recorded the whole O(frames) glyph pass; and the cached bar reads
  /// DERIVED state (composites self-validate, nothing raises an
  /// "invalidated" event), so it must be cheap to repaint rather than gated.
  Widget _rulerStrip(
    double viewportWidth,
    double headerHeight,
    double contentWidth,
  ) {
    final hooks = widget.hooks;
    return SizedBox(
      width: contentWidth,
      height: headerHeight,
      child: Stack(
        children: [
          RepaintBoundary(
            child: TimelineFrameRuler(
              frameStartIndex: 0,
              frameEndIndexExclusive: _renderedFrameCount,
              playhead: hooks.frameCursor,
              hover: _rulerScrub.hover,
              playbackFrameCount: hooks.playbackFrameCount,
              noriShiro: hooks.noriShiro,
              leadingFrameSpacerWidth: 0,
              trailingFrameSpacerWidth: 0,
              metrics: _metrics,
              framesPerSecond: _countingFps,
              rulerView: hooks.rulerView,
              pages: hooks.sheetPages,
              windowBucket: _frameWindowBucket,
              viewportMainExtent: viewportWidth,
              geometry: _windowedFrameGeometry,
              dragPreview: hooks.dragPreview,
              markers: hooks.rulerMarkers,
              previewCutId: hooks.cutEndDrag?.cutId,
              endLineDrag: hooks.cutEndDrag,
            ),
          ),
          Positioned.fill(child: _rulerCursorOverlay(viewportWidth)),
        ],
      ),
    );
  }

  /// The [strip] in the ruler's view, following the frames' scroll.
  Widget _rulerFollowing({
    required double contentWidth,
    required double headerHeight,
    required Widget strip,
  }) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: contentWidth,
      maxWidth: contentWidth,
      minHeight: headerHeight,
      maxHeight: headerHeight,
      // Per-pixel scrolls move the TRANSLATE only; the content is the
      // stable child below.
      //
      // R9 #3: the RAW scroll position, overscroll included. Clamping here
      // pinned the ruler at the end while the body kept sliding — this
      // file's own contract, broken by the clamp meant for a different job
      // (deciding whether the CONTROLLER needs correcting after a viewport
      // resize).
      //
      // 🚨★★★F-32's OTHER HALF, and it is the SAME asymmetry with the halves
      // swapped: here the CELLS land on the device grid and the RULER kept
      // the raw fraction.
      //
      // 🧪Measured at ratio 1.5, offset 1.5: ruler 453.5 vs cells 453.667.
      // ⛔I had read this file and written 「both halves carry the raw
      // offset, so they agree」 — reading was wrong and the measurement is
      // what caught it.
      //
      // ↩️F-95: the offset came from a NOTIFIER a resize past the end never
      // reached. The follower reads the position when it paints, with the
      // cells' correction on it.
      child: ScrollFollower(
        controller: _horizontalScrollController,
        axisDirection: AxisDirection.right,
        child: strip,
      ),
    ),
  );

  /// The ruler's moving strip — the playhead's tint and the green bar —
  /// hearing the bar's answer itself ([_readyRunsIn]).
  Widget _rulerCursorOverlay(double viewportWidth) =>
      ValueListenableBuilder<ReadyRunsIn?>(
        valueListenable: _readyRunsIn,
        builder: (context, readyRunsIn, _) => TimelineRulerCursorOverlay(
          keyValue: 'timeline-ruler-cursor-overlay',
          playhead: widget.hooks.frameCursor,
          repaintSignal: widget.hooks.frameReadySignal,
          windowBucket: _frameWindowBucket,
          viewportMainExtent: viewportWidth,
          geometry: _windowedFrameGeometry,
          renderedFrames: _renderedFrameCount,
          cellWidth: _metrics.frameCellWidth,
          readyRunsIn: readyRunsIn,
        ),
      );

  /// What the ruler reads of the grid and its hooks that can change
  /// ([_keptRuler]) — but its view's width, which its LayoutBuilder hears
  /// itself, and the bar's answer, which its strip does ([_readyRunsIn]).
  /// The scrub, the scroll and the window handles are this grid's own.
  ///
  /// ⚠️A field missing here keeps the ruler across a change of it.
  Object _rulerFacts(double headerHeight) {
    final hooks = widget.hooks;
    final markers = hooks.rulerMarkers;
    return (
      headerHeight: headerHeight,
      frames: _renderedFrameCount,
      metrics: _metrics,
      framesPerSecond: _countingFps,
      playhead: hooks.frameCursor,
      readySignal: hooks.frameReadySignal,
      playbackFrameCount: hooks.playbackFrameCount,
      noriShiro: (hooks.noriShiro, hooks.noriShiro?.call()),
      rulerView: hooks.rulerView,
      pages: hooks.sheetPages,
      dragPreview: hooks.dragPreview,
      // The marker verbs keep the session and the holder they were made
      // for; what they mark is here.
      markers: (markers?.holder, markers?.markers, markers?.dragPreview),
      trimmed: hooks.cutEndDrag?.cutId,
    );
  }

  /// The grid sheet under the cells (I-44): every row's ground, every
  /// frame line and every row seam, once. [rows] is the list the rows body
  /// draws from, so the two agree on which row is where.
  Widget _buildGridSheet(
    List<TimelineDisplayRow> rows,
    TimelineRowEdges edges,
  ) {
    return TimelineRowsGridSheet(
      key: const ValueKey<String>('timeline-grid-sheet'),
      rows: rows,
      edges: edges,
      frameCellExtent: _metrics.frameCellWidth,
      activeLayer: widget.hooks.activeLayer,
      standing: widget.hooks.currentRowHooks?.currentRow,
      geometry: _windowedFrameGeometry,
      windowBucket: _frameWindowBucket,
    );
  }

  /// The cursor over the cells — the playhead, the drag preview and the
  /// selection band, drawn once above every row.
  ///
  /// The third of `TimelineFrameGridStack`'s slots. It reads the rows for
  /// where they sit and the hooks for the bands; the two extents are what
  /// the stack already sized the layer to.
  Widget _buildPlayhead(
    List<TimelineDisplayRow> rows,
    TimelineRowEdges edges,
    double verticalContentHeight,
    double viewportWidth,
  ) {
    return TimelineCursorLayer(
      currentRow: widget.hooks.currentRowHooks?.currentRow,
      frameCursor: widget.hooks.frameCursor,
      frameRangeSelection: widget.hooks.rangeHooks?.selection,
      // R27 #14: the lane
      // span draws the SAME
      // band here.
      laneRangeSelection: widget.hooks.laneRange?.selection,
      dragPreview: widget.hooks.dragPreview,
      hover: _rulerScrub.frameHover.at,
      rows: rows,
      edges: edges,
      activeLayer: widget.hooks.activeLayer,
      frameStartIndex: 0,
      frameEndIndexExclusive: _renderedFrameCount,
      leadingFrameSpacerWidth: 0,
      metrics: _metrics,
      crossAxisExtent: verticalContentHeight,
      windowBucket: _frameWindowBucket,
      viewportMainExtent: viewportWidth,
    );
  }

  /// The frame cells and everything layered on them, in the width the rail
  /// left over.
  ///
  /// The last slot of `TimelineLayerFrameBodyLayout`. It is composition:
  /// it sizes the area, then hands the rows body, the grid sheet and the
  /// playhead to `TimelineFrameGridStack`. ⚠️Five parameters, and every
  /// one is passed straight through to a slot below — this method owns
  /// no logic of its own, which is why it may carry that many.
  ///
  /// 🚨A ZOOM STEP BUILDS NO ROWS BODY (F-658 ③, the conte's law): the
  /// body is built here, with the grid, and handed whole to what a step
  /// builds again — the area's viewport, its sheet, its playhead and its
  /// end line, which read the zoom as they build — so a step finds the
  /// same widget and goes no further into it. Its rows read the frames as
  /// laid ([_frameGeometry]), and its lane rows hear the step themselves.
  /// ↩️The whole area was built on the zoom, the body and every row's box
  /// with it.
  Widget _buildFrameGridArea(
    List<TimelineDisplayRow> rows,
    _RowWindowCut window,
    TimelineRangeGestureCallbacks? rangeGesture,
    TimelineLaneRangeCallbacks? laneRange,
    double verticalContentHeight,
  ) {
    // Where on the frames the pointer hovers over the rows (I-211-Q1): the
    // grid's one hover, the ruler's too.
    final rowsBody = RowFreezeScope(
      freeze: _rowFreeze,
      child: _rowsBodyHovered(rows, window, rangeGesture, laneRange),
    );
    // F-689: the frozen rows' own body, on no screen of the engine — the
    // band holds them still, and a screen moves its tiles with the scroll
    // it hears. Its hover is the frozen rows': the band does not scroll
    // down the rows.
    final frozenRowsBody = _freeze.count == 0
        ? null
        : HeldHoverRegion<TimelineFrameHover>(
            hover: _rulerScrub.frameHover,
            scrolled: () => Offset(_frameAxis.paintedOffset, 0),
            at: (local) => timelineFrameHoverAt(
              local,
              axis: Axis.horizontal,
              frames: _frameGeometry.value,
              rows: (
                edges: window.edges,
                addressOf: timelineDisplayRowAddressOf(rows),
              ),
            ),
            child: _rowBerths.counting(
              _buildFrameRowsBody(
                rows,
                _frozenWindow(rows, window.edges),
                rangeGesture,
                laneRange,
              ),
            ),
          );
    return _frameGridAreaOf(
      rowsBody,
      frozenRowsBody,
      rows,
      window,
      verticalContentHeight,
    );
  }

  /// The rows the scroll carries, where the pointer hovers over them on the
  /// frames (I-211-Q1): the grid's one hover, the ruler's too.
  Widget _rowsBodyHovered(
    List<TimelineDisplayRow> rows,
    _RowWindowCut window,
    TimelineRangeGestureCallbacks? rangeGesture,
    TimelineLaneRangeCallbacks? laneRange,
  ) {
    return HeldHoverRegion<TimelineFrameHover>(
      hover: _rulerScrub.frameHover,
      scrolled: () => Offset(
        _frameAxis.paintedOffset,
        _verticalPosition?.pixels ?? 0,
      ),
      at: (local) => timelineFrameHoverAt(
        local,
        axis: Axis.horizontal,
        frames: _frameGeometry.value,
        rows: (
          edges: window.edges,
          addressOf: timelineDisplayRowAddressOf(rows),
        ),
      ),
      child: _rowBerths.counting(
        window.laid(
          (window) =>
              _buildFrameRowsBody(rows, window, rangeGesture, laneRange),
        ),
      ),
    );
  }

  /// The frame area around [rowsBody] — the rows the scroll carries — and,
  /// held over them, [frozenRowsBody]'s band where rows are frozen (F-689).
  Widget _frameGridAreaOf(
    Widget rowsBody,
    Widget? frozenRowsBody,
    List<TimelineDisplayRow> rows,
    _RowWindowCut window,
    double verticalContentHeight,
  ) {
    return Expanded(
      child: KeyedSubtree(
        key: const ValueKey<String>('timeline-frame-grid-area'),
        // D8: the frame area's
        // LEFT edge hairline.
        // D8-2: the ruler wears
        // the SAME widget above
        // — one line, two areas.
        child: TimelineFrameAreaEdge(
          child: _laidZoom.onTheZoom(
            () => LayoutBuilder(builder: (context, constraints) {
              final viewportWidth = constraints.hasBoundedWidth
                  ? constraints.maxWidth
                  : 0.0;
              _frameAxis.rereadAfterLayout();
              _horizontalSync.synchronize(
                _scroll.effectiveHorizontalScrollOffset(
                  requestedOffset: _frameAxisOffset.value,
                  viewportWidth: viewportWidth,
                ),
              );

              // PRO-TIMELINE scrolling
              // (UI-R15): the body builds
              // ONCE for the full frame
              // bounds — the drawing rows'
              // painters window themselves
              // off the live offset
              // (repaint-only), sparse
              // rows re-window internally
              // under the bucket, and the
              // overlays position
              // content-absolutely. A
              // scroll rebuilds NOTHING
              // here.
              final totalFrameContentWidth = timelineFrameEdge(
                _renderedFrameCount,
                _metrics.frameCellWidth,
              );
              TimelineFrameGridStack stackOf(
                Widget body, {
                bool onTheEngine = true,
              }) => TimelineFrameGridStack(
                  onTheEngine: onTheEngine,
                  rowsBody: body,
                  // UI-R13 #7 → I-44:
                  // one sheet under EVERY
                  // row — grounds, lines
                  // and seams.
                  gridSheet: _buildGridSheet(rows, window.edges),
                  // UI-R18 #14: the end
                  // line grows a trim
                  // grip and follows the
                  // live preview.
                  cutEndDrag: widget.hooks.cutEndDrag,
                  dragPreview: widget.hooks.dragPreview,
                  frameCellExtent: _metrics.frameCellWidth,
                  playbackFrameCount: widget.hooks.playbackFrameCount,
                  // のりしろ: the blue
                  // line runs through
                  // the body too, and
                  // the wash starts
                  // behind it.
                  noriShiro: widget.hooks.noriShiro,
                  // The cursor layer decides
                  // per frame what to show —
                  // the slot itself is static
                  // so ticks rebuild nothing
                  // here.
                  playheadExtent: totalFrameContentWidth,
                  playhead: _buildPlayhead(
                    rows,
                    window.edges,
                    verticalContentHeight,
                    viewportWidth,
                  ),
                );
              final band = frozenRowsBody == null
                  ? null
                  : _frozenBand(
                      extent: verticalContentHeight,
                      pane: () => stackOf(frozenRowsBody, onTheEngine: false),
                    );
              // One stack whether a band is held or not, so a pin builds
              // nothing of the rows' again.
              return TimelineFrameScrollViewport(
                controller: _horizontalScrollController,
                contentWidth: totalFrameContentWidth,
                contentHeight: verticalContentHeight,
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    stackOf(rowsBody),
                    if (band != null)
                      Positioned.fill(
                        key: const ValueKey<String>('timeline-frozen-band'),
                        child: band,
                      ),
                  ],
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    const bottomScrollbarRailHeight = timelineBottomScrollbarRailHeight;
    final rows = widget.hooks.displayRows(
      widget.layers,
      lanesForLayer: widget.hooks.lanesOf,
    );
    // The row drag counts ROWS and lands on SLOTS, and only this list knows
    // how many rows sit between two fx headers (their members may be
    // twirled open). Held for the wrappers built below in the same pass.
    _dragRows = rows;
    // ⚠️The drag's edges are laid from [rows], never from these: a file
    // held over the layer area is DRAWN as a row in its gap, and the gap it
    // stands in is counted on the list that does not have it
    // ([rowsWithSilhouette] says why).
    final drawnRows = rowsWithSilhouette(rows, widget.hooks.dragPreview?.value);
    final rangeGesture = _rangeGestures.rangeGestureFor(rows);
    final laneRange = _rangeGestures.laneRangeFor(rows, band: rangeGesture);
    // ⛔The gestures above take the REAL rows: nothing can be selected,
    // dragged or edited on a row that does not exist yet.
    _pass = Object();

    // The law, the glide stop and the overscroll clamp — [TimelineGridShell]
    // carries the PEN-9 / PEN-12 #7 / D43-2 decisions for both grids.
    return TimelineGridShell(
      ground: colorScheme.surfaceContainerHighest,
      framesPerSecond: _countingFps,
      activeLayer: widget.hooks.activeLayer,
      controllers: [_horizontalScrollController, _verticalScrollController],
      layers: widget.layers,
      attachGroups: widget.hooks.attachGroups,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportHeight = constraints.hasBoundedHeight
              ? (constraints.maxHeight - bottomScrollbarRailHeight)
                    .clamp(0.0, double.infinity)
                    .toDouble()
              : 0.0;
          // The splitter's value is read HERE and nowhere deeper. The
          // rail itself keeps being laid out at its natural width, so a
          // drag frame re-lays-out the window box and the frame area and
          // rebuilds not one rail row — which is why the extent is a
          // listenable instead of a metrics field (a metrics field is a
          // memo key, and the frame geometry already paid that price
          // once at ~60% of a step).
          return ValueListenableBuilder<double?>(
            valueListenable: _railRows._railExtent,
            builder: (context, _, child) {
              // What the panel can spare for the rail — the ONE value
              // every part of the rail reads ([layerRailAvailableExtent]).
              final availableRailExtent = layerRailAvailableExtent(
                constraints,
                railAxis: Axis.horizontal,
                scrollbarLaneExtent: _metrics.verticalScrollbarWidth,
              );
              final railWindowExtent = layerRailWindowOnTheGrid(
                context,
                _railRows._railExtent,
                naturalExtent: _railRows.naturalRailWidth,
                availableExtent: availableRailExtent,
              );
              // Viewport paper fill (UI-R12 #16): however wide the cell
              // area is, cells run to its edge — recorded here so every
              // consumer of [_renderedFrameCount] below sees it
              // (build-recorded like the effective offsets) — and by a zoom
              // step, which builds none of this ([_layFrames]).
              _frameViewExtent = constraints.hasBoundedWidth
                  ? timelineGridFrameViewIn(
                      context,
                      width: constraints.maxWidth,
                      railWindowExtent: railWindowExtent,
                      barWidth: _metrics.verticalScrollbarWidth,
                    )
                  : 0.0;
              _viewportFillFrameCells = endlessViewportFillFrames(
                viewportExtent: _frameViewExtent,
                frameCellExtent: _metrics.frameCellWidth,
              );
              // And the frames the rows lay out by, published from here —
              // above the rows and the ruler both, so the rows' body is
              // built by no publishing of its own.
              _publishFrames();

              return KeyedSubtree(
                key: const ValueKey<String>('timeline-scrollbar-area'),
                child: Stack(
                  children: [
                    Column(
                      children: [
                        Expanded(
                          // 🎯The layer-axis window token gates only what
                          // lays the window's rows ([_RowWindowCut]) — never
                          // `build`, whose first act is
                          // `buildTimelineDisplayRows` over every layer and
                          // every open lane, and never this pass's frame
                          // around the rows (④).
                          child: LayoutBuilder(
                              builder: (context, constraints) {
                                final headerHeight =
                                    _metrics.layerRowHeight;
                                final bodyViewportHeight =
                                    constraints.hasBoundedHeight
                                    ? (constraints.maxHeight - headerHeight)
                                          .clamp(0.0, double.infinity)
                                          .toDouble()
                                    : viewportHeight;
                                _rowViewportExtent = bodyViewportHeight;
                                final drawnEdges = _layRows(
                                  rows,
                                  drawnRows,
                                  bodyViewportHeight,
                                );
                                final frozenRows = timelineFrozenRowCount(
                                  timelineSectionRuns(drawnRows),
                                  widget.hooks.pinnedSections,
                                );
                                _freeze = (
                                  count: frozenRows,
                                  extent: drawnEdges.startOf(frozenRows),
                                );
                                // The rows reach where their edges end — an
                                // open graph's room included (I-89 ③).
                                //
                                // ⛔D43-2 (유저 확정, 2026-08-21): the viewport is NOT
                                // a floor on this, and a version of this file that made
                                // it one is reverted. 「레이어가 없는곳에 그리드를
                                // 만들란게아니야. 행이 없는곳은 지금까지처럼 그리드
                                // 없어도 되고」 — the report was about the empty cells
                                // INSIDE a row, and stretching the content to the
                                // viewport answered a question nobody asked while
                                // leaving the real one open.
                                //
                                // ★The real cause is one layer up: a row paints an
                                // OPAQUE full-width ground, and the line overlay sits
                                // UNDER the rows — so the overlay is covered for the
                                // whole width of every row that draws one, and shows
                                // only where no row does (lane rows, and past the last
                                // row). ⇒ the empty cells' lines are the ROW's to draw
                                // ([TimelineRowCellsPainter.rowGround]), not the
                                // overlay's to reach further.
                                final verticalContentHeight = math.max(
                                  // The DRAWN rows: a silhouette standing in
                                  // a gap makes the content one row taller,
                                  // and a scroll extent that forgot it would
                                  // clip the row it pushed down.
                                  drawnEdges.total,
                                  _metrics.layerRowHeight,
                                );
                                // Layer-axis window: only the rows in view (and
                                // a wheel notch more on each side,
                                // [timelineRowWindowMargin]) are built; spacers
                                // preserve the scroll
                                // geometry of the rest. The cursor and preview
                                // overlays keep the FULL row list — their offsets are
                                // absolute. Without a real viewport measurement
                                // (unbounded hosts) every row builds, like before.
                                // The offset is CLAMPED to the current content before
                                // windowing (UI-R9 #9): lane collapses shrink the rows
                                // under a stale scroll offset, and the raw value would
                                // inflate the leading spacer (sections pushed down).
                                // The clamp is read fresh off the position every build
                                // so it can never outlive the shrink that caused it
                                // (UI-R5 #3 — see [_readVerticalScrollOffset]).
                                _scroll.readVerticalScrollOffset();
                                final effectiveVerticalScrollOffset =
                                    _scroll._effectiveVerticalScrollOffset(
                                      requestedOffset:
                                          _verticalScrollOffset,
                                      viewportHeight: bodyViewportHeight,
                                      contentHeight: verticalContentHeight,
                                    );
                                _verticalSync.synchronize(
                                  effectiveVerticalScrollOffset,
                                );
                                // 🚨THE window is what the rail and the frame
                                // rows both draw from, so the silhouette
                                // enters here — once, for both — and every
                                // surface fed by it must be fed the SAME
                                // list: the window's indices (the pinned row
                                // among them) point into it. Cut again
                                // each time the window walks ([_rowWalk]).
                                final window = _RowWindowCut(
                                  drawnEdges,
                                  _rowWindowBucket,
                                  () => _rowWindowFor(drawnRows, drawnEdges),
                                );
                                // I-1: the toggle columns a swipe may
                                // paint down. Read once per pass — the
                                // bands are geometry, and the swipe's
                                // own callbacks index into this list.
                                final swipeColumns = _swipeColumns();

                                return Column(
                                  children: [
                                    KeyedSubtree(
                                      key: const ValueKey<String>(
                                        'timeline-sticky-header-row',
                                      ),
                                      child: TimelineGridHeaderRow(
                                        barWidth:
                                            _metrics.verticalScrollbarWidth,
                                        height: headerHeight,
                                        rulerView: widget.hooks.rulerView,
                                        onRulerViewChanged:
                                            widget.hooks.onRulerViewChanged,
                                        // The legend rides INSIDE the rail's
                                        // window: it is the rail's own top row,
                                        // not a strip beside it, so one cut and
                                        // one push serve both (the user's rule —
                                        // "the legend and the rows are one body,
                                        // like the ruler and the cells").
                                        legend: LayerRailWindow(
                                          axis: Axis.horizontal,
                                          rail: _railRows._railExtent,
                                          naturalExtent:
                                              _railRows.naturalRailWidth,
                                          availableExtent: availableRailExtent,
                                          // Kept (UI-R7 #1): zoom steps hand
                                          // the header back whole. 🚨On a
                                          // layer of its own (I-57, 10-14):
                                          // the grid laid out again painted
                                          // it whole — 🔬255 of a notify's
                                          // 567 render objects.
                                          child: _railRows.legendHeader(),
                                        ),
                                        // D8-2 (유저 2026-08-22): the ruler
                                        // takes the frame area's own leading
                                        // edge — 「프레임영역은 기본 뭔가
                                        // 바뀌면 룰러랑 통일임」. Same widget
                                        // as the body's, so this cannot fall
                                        // behind the rows again.
                                        ruler: _laidZoom.onTheZoom(
                                          () => _ruler(headerHeight),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: TimelineGridBodyRow(
                                        barWidth:
                                            _metrics.verticalScrollbarWidth,
                                        railWindowExtent: railWindowExtent,
                                        bar: TimelineVerticalScrollbarRail(
                                          controller:
                                              _verticalScrollController,
                                          viewportHeight: bodyViewportHeight,
                                          contentHeight: verticalContentHeight,
                                        ),
                                        body: Stack(
                                          children: [
                                            ScrollConfiguration(
                                              // The pinned rail IS the scrollbar — the
                                              // desktop auto-overlay would double it
                                              // over the cells (UI-R10 #22 unification).
                                              behavior:
                                                  ScrollConfiguration.of(
                                                    context,
                                                  ).copyWith(
                                                    scrollbars: false,
                                                  ),
                                              child: TwoAxisDrag(
                                                axes: [
                                                  _verticalScrollController,
                                                  _horizontalScrollController,
                                                ],
                                                zoom: widget.hooks.zoomAt(
                                                  _horizontalScrollController,
                                                ),
                                                child: TimelineScrollViewport(
                                                  viewportKey: const ValueKey<String>(
                                                    'timeline-vertical-scroll-viewport',
                                                  ),
                                                  controller:
                                                      _verticalScrollController,
                                                  axis: Axis.vertical,
                                                  child: KeyedSubtree(
                                                    key: const ValueKey<String>(
                                                      'timeline-scrollable-body',
                                                    ),
                                                    child: TimelineLayerFrameBodyLayout(
                                                      layerControlsRail:
                                                          _rowBerths.counting(
                                                            _railRows
                                                                .buildLayerControlsRail(
                                                                  drawnRows,
                                                                  availableRailExtent,
                                                                  window,
                                                                  swipeColumns,
                                                                ),
                                                          ),
                                                      railGap: TimelineGridRailGap(
                                                        barWidth: _metrics
                                                            .verticalScrollbarWidth,
                                                      ),
                                                      frameGridArea:
                                                          _buildFrameGridArea(
                                                            drawnRows,
                                                            window,
                                                            rangeGesture,
                                                            laneRange,
                                                            verticalContentHeight,
                                                          ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            // The room under the rail's rows is
                                            // the layer area's entrance too: past
                                            // the last row is the foot, where an
                                            // ACTION with no row stands (F-372).
                                            // ⛔Not by making the rows reach it —
                                            // the content stops at the rows
                                            // (D43-2 above).
                                            if (bodyViewportHeight >
                                                verticalContentHeight)
                                              if (_railRows.placementEntrance(
                                                    key: const ValueKey<String>(
                                                      'timeline-layer-placement-room',
                                                    ),
                                                    lead: verticalContentHeight,
                                                  )
                                                  case final room?)
                                                Positioned(
                                                  left: 0,
                                                  top: verticalContentHeight,
                                                  width: railWindowExtent,
                                                  bottom: 0,
                                                  child: room,
                                                ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                          ),
                        ),
                        TimelineGridBottomRow(
                          keyPrefix: 'timeline',
                          barWidth: _metrics.verticalScrollbarWidth,
                          height: bottomScrollbarRailHeight,
                          // The rail's own bar — the second of the panel's
                          // three. The rail is not a Scrollable (it is a
                          // clipped box), so this one is offset-driven.
                          railBar: LayerRailScrollbar(
                            axis: Axis.horizontal,
                            rail: _railRows._railExtent,
                            naturalExtent: _railRows.naturalRailWidth,
                            availableExtent: availableRailExtent,
                            laneExtent: bottomScrollbarRailHeight,
                            keyPrefix: 'timeline',
                          ),
                          frameBar: _laidZoom.onTheZoom(
                            () => LayoutBuilder(
                              builder: (context, constraints) =>
                                  TimelineHorizontalScrollbarRail(
                                    key: const ValueKey<String>(
                                      'timeline-horizontal-scrollbar',
                                    ),
                                    controller: _horizontalScrollController,
                                    viewportWidth: constraints.hasBoundedWidth
                                        ? constraints.maxWidth
                                        : 0.0,
                                    contentWidth: timelineFrameEdge(
                                      _renderedFrameCount,
                                      _metrics.frameCellWidth,
                                    ),
                                    height: bottomScrollbarRailHeight,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    timelineGridGrip(
                      railWindowExtent: railWindowExtent,
                      splitter: LayerRailSplitter(
                        key: const ValueKey<String>(
                          'timeline-rail-splitter',
                        ),
                        axis: Axis.horizontal,
                        extent: _railRows._railExtent,
                        naturalExtent: _railRows.naturalRailWidth,
                        availableExtent: availableRailExtent,
                      ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Which rows a build pass actually puts on screen, and what stands in
/// for the ones it does not.
///
/// Seven locals said this before it had a name, which meant anything
/// that wanted them had to take seven arguments. The window is one
/// idea: a range, the slice it selects, the spacers holding the place
/// of the rows above and below it, and the one row A5 pins outside it.
class _RowWindow {
  const _RowWindow({
    required this.range,
    required this.rows,
    required this.edges,
    required this.leadingSpacerHeight,
    required this.trailingSpacerHeight,
    required this.pinnedIndex,
    required this.pinnedBefore,
    required this.pinnedAfter,
    required this.berths,
    required this.pass,
  });

  final TimelineVisibleRange range;

  /// The slice of the grid's rows [range] selects.
  final List<TimelineDisplayRow> rows;

  /// Where ALL the grid's rows sit — [range] indexes it, as it indexes the
  /// list [rows] was cut from.
  final TimelineRowEdges edges;

  final double leadingSpacerHeight;
  final double trailingSpacerHeight;

  /// The row a drag is holding, when the window has slid past it, or
  /// -1. ⛔It is built anyway and carved out of whichever spacer it
  /// falls in — see the comment where this is computed: without it the
  /// row's State goes with the window and the grip releases mid-gesture.
  final int pinnedIndex;

  final bool pinnedBefore;
  final bool pinnedAfter;

  /// Where each of the grid's rows is built ([RowBerths]) — the window's
  /// and the held row's alike.
  final RowBerthMap berths;

  /// The grid's build the rows are laid in, and the edges they are laid on
  /// — what the rows a window move keeps were built in ([WindowMoveKeep]).
  /// 🚨The edges are laid anew for a view of another height below the
  /// grid's build ([_layRows]), and an enlarged graph stands as far as the
  /// view lets one (I-89 ③D): a resized panel is a pass of its own.
  final Object pass;
}

/// The rows' window as one lay of the grid's rows cuts it — again each
/// time the scroll carries it ([token]), and once per carry for every
/// surface that lays it: the rail's rows, its selection bands and the
/// cells' rows lay ONE window.
///
/// 🚨Only what [laid] builds hears the token (frame-panels-build-in-one-
/// frame ④, 2026-10-29): the pass's frame around the rows — the ruler,
/// the scrollbar, the viewports, the cells' layers — is the pass's alone.
final class _RowWindowCut {
  _RowWindowCut(this.edges, this.token, this._cut);

  /// Where all the rows of this lay sit — what every window is cut from.
  final TimelineRowEdges edges;

  /// Moves when the scroll carries the rows into another window.
  final ValueListenable<int> token;

  final _RowWindow Function() _cut;
  int? _cutAt;
  _RowWindow? _window;

  /// The window where the scroll stands now.
  _RowWindow get now {
    if (_cutAt != token.value || _window == null) {
      _cutAt = token.value;
      _window = _cut();
    }
    return _window!;
  }

  /// [build]'s rows of the window, laid again each time it moves.
  Widget laid(Widget Function(_RowWindow window) build) =>
      ValueListenableBuilder<int>(
        valueListenable: token,
        builder: (context, _, _) => build(now),
      );
}
