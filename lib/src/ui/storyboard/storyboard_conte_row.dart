part of '../storyboard_panel.dart';

/// One block of a conte row as the edit chrome sees it: a global frame
/// span, which of its two edges are there to grip, and what a grip on one
/// begins.
///
/// One shape of grip, and where it sits decides what it does — so the
/// block says it, and the hooks under it know nothing of cuts, panels or
/// rows ([_StoryboardPanelEdges]).
typedef _StoryboardStripGrip = ({
  int startFrame,
  int endFrameExclusive,
  bool startGrip,
  bool endGrip,
  bool Function(TimelineBlockEdge edge) begin,
});

/// THE TRACK'S CONTE ROW — the cuts' conte layers as ONE row of frame
/// blocks on the track's axis, under the V row.
///
/// 🗣️I-73 (유저 2026-10-08): 「우선 v행은 지금처럼 보여주는건 그대로
/// 보여줘 … 컷 선택만 되도록. 그러고 v행 아래에 콘티행 만들어서 거기서」 ·
/// 「띠 둘만 이사로 가자」 · 「콘티행도 동일하게 하고싶으니까」. The cut
/// block wore each panel's name and comma count in
/// two bands of its own; they are this row's blocks now, drawn by the
/// TIMELINE's row painter on the row [trackConteRowShown] lays out — a
/// panel's name at its head and its length at its end, the print every
/// frame block has — and the pictures stayed above, on the V row.
/// ↩️유저 2026-09-25 had moved that writing off the pictures into the cut
/// block's bands (「띠로 옮긴다 — 이름은 윗 띠, 코마는 아랫 띠」), and
/// 2026-09-26 gave the conte blocks a pair of their own inside the cut's
/// (「내부에 콘티블록 있으면 콘티블록의 띠도 생겨서」).
///
/// Everything a panel answers to is here, where the panel is a block: its
/// press, its range gesture, its selection band, its double click and its
/// edges. The V row above answers for the CUT alone.
///
/// A cut that holds no conte ([cutHoldsConte]) lays no block; its stretch of
/// the row is the button that makes one ([StoryboardConteCreatePainter]). A gap holds
/// nothing.
///
/// THE ATTACH ROWS of the conte are this row again, at their [seat] (유저:
/// 「콘티행도 동일하게 하고싶으니까 어태치 접기펼치기버튼등 동일하게
/// 할수있는거 다 넣는거 잊지말고」; the drawn proposal: 「어태치 행 — 서면
/// 블록 · 끌면 콘티 행과 같음 · 플립 블록 단위 · 삭제 서 있는 블록 · 코마
/// 블록 길이 · 타임라인의 자리 = 그 어태치 행」): each cut's row at that
/// seat, as the timeline shows it, its blocks' two edges their own
/// ([_StoryboardPanelEdges]). What is the CONTE's alone stays on seat 0 —
/// the button that makes a cut's conte, and edges that are the cut's own
/// length.
class _StoryboardConteRow extends KeptPiece with _StoryboardRowRunLabels {
  const _StoryboardConteRow({
    required this.trackId,
    required this.seat,
    this.drawnRows,
    this.pointerRowsAt,
    required this.layoutEntries,
    required this.height,
    required this.frameGeometry,
    required this.windowBucket,
    required this.showSeconds,
    required this.projectFrameRate,
    this.windowIsStill = false,
    this.onRowFramePress,
    this.stripEdges,
    this.stripSelect,
    this.seSelect,
    this.railSweepAt,
    this.moveRows = const [],
    this.onCreateStoryboardLayer,
    this.onEditConteBlock,
    this.conteCelContent,
    this.stepsUntilShown,
    this.pictures,
  });

  /// The track whose row this is — its keys' and its verbs' word.
  final TrackId trackId;

  /// Which row of the track's conte group this is (`models/conte_group
  /// .dart`): 0 the conte, +k the k-th attach row above it, −k below.
  final int seat;

  /// The rows the track's conte group draws, asked at the drag
  /// ([_StoryboardRailRows._conteDrawnRowsOn]) — what a hand that leaves
  /// this row for another lands on ([_rowAtSeatFrom], [_rowAtSeatOver]).
  /// Null: a strip that stands alone, with no row beside it to land on.
  final _ConteDrawnRows? drawnRows;

  /// Where a move's hand stands across the rail, in its drawn rows
  /// ([_PointerRowsAt]) — what [_rowAtSeatFrom] is handed the steps of.
  /// Null counts every row as tall as this one.
  final _PointerRowsAt? pointerRowsAt;

  /// The track's cuts as this step lays them — the V row's own list, so a
  /// cut's panels ride its trim and its move with the block above them.
  final List<StoryboardTimelineLayoutEntry> layoutEntries;

  /// The row's word in its keys: the track's id for the conte — the keys
  /// the row had before it had seats — and the seat's word after it for an
  /// attach row.
  String get _scope => seat == 0
      ? trackId.value
      : '${trackId.value}-'
            '${_StoryboardRowsAndLabels.conteLabelKeyName(seat)}';

  /// Whether the row's window is a still region of its own
  /// ([_storyboardRowBox]) — every row of the panel's strips.
  final bool windowIsStill;

  /// Its label's height ([_StoryboardRowHeights.conte]) — one row.
  @override
  final double height;

  /// The panel's live frame-axis geometry: what the blocks are painted on,
  /// and what the shared gesture reads to turn a pointer position into a
  /// track-global frame.
  ///
  /// ⛔The ZOOM rides here alone, read where it is drawn — no scale beside
  /// it in [facts]: as one, every zoom step built the row again, its
  /// cells, its labels and its pictures' painter (R28 #4's law, the
  /// timeline row's; F-658, 유저 2026-12-08: 「콘티패널 줌 조작할때 …
  /// 느리고」).
  @override
  final TimelineFrameGeometryHandle frameGeometry;

  /// The panel's window, as the V row's blocks painter takes it.
  @override
  final ValueListenable<int> windowBucket;
  @override
  final bool showSeconds;
  @override
  final ProjectFrameRate projectFrameRate;

  /// The cells' press: the ROW ([trackConteRowId]) and the frame under the
  /// pointer, empty cells included.
  final StoryboardRowFramePress? onRowFramePress;

  /// The blocks' edges ([_edges]). Null hangs none.
  final StoryboardStripEdgeCallbacks? stripEdges;

  /// Range selection on the panels — the cut's own, on the cut's own axis.
  /// Null keeps the row display-only.
  final StoryboardStripSelectCallbacks? stripSelect;

  /// THE TRACK'S BAND on the panels (I-73-cross-cut-sweep) — the S rows'
  /// own selection ([_storyboardBandCallbacks]): a sweep from this row
  /// reaches across the cuts and down the rail ([railSweepAt]), and a press
  /// inside the band moves it over [moveRows]. Null keeps the cut's own
  /// selection ([stripSelect]).
  ///
  /// 🗣️유저 2026-12-01: 「다른컷간 블록 선택범위작동하게 한다는거 싹 다
  /// 가능하게 … 진짜 일반 어태치행이랑 가까워지도록」.
  final StoryboardSeSelectCallbacks? seSelect;

  /// What a sweep from this row has swept over the rail
  /// ([_StoryboardRailRows._railSweepOn]).
  final _RailSweepAt? railSweepAt;

  /// The rows a move of the band may land on.
  final List<TimelineDisplayRow> moveRows;

  /// D30: pressed on a no-layer cut's CREATE affordance. The gate and the
  /// dispatch both live with the host's session pair
  /// (canAddLayerOfKind/addLayerOfKind — T25); null keeps the affordance
  /// display-only.
  final ValueChanged<CutId>? onCreateStoryboardLayer;

  /// F-255: a double click on a conte block
  /// ([StoryboardPanel.onEditConteBlock]). Null keeps the block without one.
  final void Function(TrackId trackId, LayerId layerId, int globalFrame)?
  onEditConteBlock;

  /// The unworked-block tint ([StoryboardPanel.conteCelContent]). Null
  /// tints nothing.
  final ConteCelContent? conteCelContent;

  /// How many steps on the playing run shows a cut's frame
  /// ([StoryboardPanel.stepsUntilShown]) — asked of the cut under each of
  /// this row's film frames ([_stepsUntilShownAt]).
  final int? Function(CutId cutId, int frameIndex)? stepsUntilShown;

  /// The pictures a BIG row's blocks show, as a timeline row's
  /// (`TimelineFrameCellsRow.pictures`) — null on a row at its own height.
  final RowPictures? pictures;

  /// How many steps on the playing run shows film frame [frame] of this
  /// row: the cut covering it there, at its own frame — none in a gap.
  int? _stepsUntilShownAt(int frame) {
    final ask = stepsUntilShown;
    if (ask == null) {
      return null;
    }
    final entry = entryLaying(layoutEntries, frame);
    return entry == null ? null : ask(entry.cutId, frame - entry.startFrame);
  }

  /// The panels under [frame]: the covering cut and its layer at this row's
  /// seat — null in gaps and on cuts without one. The panels' GESTURE and
  /// its hit-test gate read this one answer, so what the callbacks would
  /// refuse is exactly what the gate lets fall through.
  ({StoryboardTimelineLayoutEntry entry, Layer layer})? _stripAt(int frame) {
    final entry = entryLaying(layoutEntries, frame);
    if (entry == null) {
      return null;
    }
    final layer = conteRowAtSeat(entry.cut, seat);
    return layer == null ? null : (entry: entry, layer: layer);
  }

  /// The row of [entry]'s cut at the seat [from] names, when [from] is this
  /// track's conte row; null for any other row, and where the cut holds
  /// none at that seat.
  LayerId? _rowFrom(
    TimelineRowAddress? from,
    StoryboardTimelineLayoutEntry entry,
  ) {
    final named = from is LayerRowAddress
        ? trackConteRowOf(from.layerId)
        : null;
    return named == null || named.trackId != trackId
        ? null
        : conteRowAtSeat(entry.cut, named.seat)?.id;
  }

  /// The row [rowDelta] rows from this one as the rail draws them
  /// ([drawnRows] — an open graph's room is no row a hand lands on), in the
  /// cut [row] is a row of ([_rowAtSeatIn]) — null where that cut holds none
  /// there. What a hand over the rows names, as the timeline's rows name
  /// the row under it ([resolveBlockMoveTargetLayer]): a lane lands on its
  /// own seat's row.
  ///
  /// 🗣️H75 (유저 2026-11-27): 「그림교체라던가 잘라내기나 … 행 간
  /// 선택이라던가. 다 콘티 레이어에서도 사용가능하게」. ↩️It counted the
  /// seats alone: with a row's lanes twirled open, a hand over them landed
  /// on the row past them.
  LayerId? _rowAtSeatFrom(LayerId row, int rowDelta) {
    final rows = [
      for (final drawn in drawnRows?.call() ?? const <_ConteDrawnRow>[])
        if (!drawn.room) drawn,
    ];
    final at = rows.indexWhere((drawn) => drawn.seat == seat);
    if (at < 0) {
      return null;
    }
    final target = rows[(at + rowDelta).clamp(0, rows.length - 1)].seat;
    return _rowAtSeatIn(row, target);
  }

  /// The row under a hand [crossOffset] from this row's top, by the heights
  /// the rail draws its rows at — the rail's sweep's own reading
  /// ([rowIndexForCrossOffset], `_sweptOver`) — in the cut [row] is a row
  /// of ([_rowAtSeatIn]).
  LayerId? _rowAtSeatOver(LayerId row, double crossOffset) {
    final rows = drawnRows?.call() ?? const <_ConteDrawnRow>[];
    final at = rows.indexWhere((drawn) => drawn.seat == seat);
    if (at < 0) {
      return null;
    }
    final under = rowIndexForCrossOffset(
      crossOffset: crossOffset,
      anchorIndex: at,
      heights: [for (final drawn in rows) drawn.height],
    );
    return _rowAtSeatIn(row, rows[under].seat);
  }

  /// The row at [target] of the cut [row] is a row of, at whichever seat
  /// ([conteSeatOf]); null where it holds none there.
  ///
  /// 🐞유저 2026-12-02: 「콘티레이어 블록 다른행으로 옮기는거 한칸 옮기고 그
  /// 이상으로 안옮겨지는데」. ↩️The cut was the one whose row at THIS seat was
  /// [row] — but a move's selection rides the row it hopped onto, so past
  /// the first hop no cut answered, the hand's row read as none and the
  /// block went back where it came from.
  LayerId? _rowAtSeatIn(LayerId row, int target) {
    for (final entry in layoutEntries) {
      if (conteSeatOf(entry.cut, row) != null) {
        return conteRowAtSeat(entry.cut, target)?.id;
      }
    }
    return null;
  }

  int _frameAtX(double x) => _storyboardRowFrameAt(frameGeometry, x) ?? 0;

  /// The panels' half of the shared range gesture.
  ///
  /// A panel is a block of a CUT's own row, so its selection is the
  /// cut-local one — the object the timeline's rows sweep, on that cut's
  /// conte layer — which is also why the drag never leaves the cut it
  /// started in: a cut's own index cannot name a frame of another cut. That
  /// is the "clip to the anchor cut" rule, arriving as arithmetic rather
  /// than as a guard ([conteRowOwnFrameAt]; the sweep across cuts is for
  /// later, 유저 2026-10-08).
  ///
  /// The pressed FRAME says which cut, and therefore which conte layer, the
  /// drag is on, and the frames it hands on are that layer's OWN — the conte
  /// begins after the のりしろ an O.L leaves before it (F-227). ↩️It handed
  /// on the frame counted from the cut's start, which in a cut an O.L
  /// arrives into named the block before the one under the pointer
  /// (🧪2026-10-08: a sweep over the first panel selected its のりしろ).
  ///
  /// ↩️F-203 (유저 2026-09-28: 「v행 선택범위로 선택…하고 컷 잡아끌때 띠만
  /// 잡아야 반응하는상황? 그냥 컷 어디 잡아끌든 컷 움직이게」) had this
  /// gesture stand down inside a live CUT selection, because the conte
  /// blocks lay over the cut block and shadowed it. They lie under it now,
  /// on a row no cut selection covers.
  TimelineRangeGestureCallbacks? _stripGesture() {
    if (seSelect case final select?) {
      return _storyboardBandCallbacks(
        row: LayerRowAddress(trackConteRowId(trackId, seat: seat)),
        select: select,
        railSweepAt: railSweepAt,
        rows: moveRows,
        pointerRowsAt: pointerRowsAt,
      );
    }
    final stripSelect = this.stripSelect;
    if (stripSelect == null) {
      return null;
    }
    return TimelineRangeGestureCallbacks(
      isInSelection: (_, frame) {
        final strip = _stripAt(frame);
        final selection = stripSelect.selection.value;
        return strip != null &&
            selection != null &&
            selection.coversLayer(strip.layer.id) &&
            selection.contains(
              conteRowOwnFrameAt(strip.entry, frame),
            );
      },
      // The span runs from the row [from] names — this row for a sweep, the
      // row stood on for a Shift press (I-182: 「현재랑 대상이랑 범위선택」)
      // — over the anchor cut's seats; from a row that is no seat of this
      // track's conte, it runs from this row. ↩️It ran from this row
      // whichever row [from] named (mine, 11-30): a Shift press on the row
      // riding the conte, the conte stood on, selected the riding row alone.
      onSelectUpdate:
          (_, anchorIndex, headIndex, headCrossOffset, {required from}) {
            final strip = _stripAt(anchorIndex);
            if (strip == null) {
              return;
            }
            stripSelect.onDrag(
              layerId: _rowFrom(from, strip.entry) ?? strip.layer.id,
              anchorIndex: conteRowOwnFrameAt(strip.entry, anchorIndex),
              headIndex: conteRowOwnFrameAt(strip.entry, headIndex),
              headLayerId: _rowAtSeatOver(strip.layer.id, headCrossOffset),
            );
          },
      // The cells' press already seeks into the cut, so the tap only drops
      // the selection (R10: standing is handled by the press here).
      onTapClear: (_) => stripSelect.onClear(),
      // Sliding the panels: the same move the timeline's rows do, on the
      // cut's own axis. The pressed frame says which cut — and therefore
      // which conte layer — the drag belongs to, exactly as the select
      // half reads it.
      onMoveBegin: (_, frame) {
        final strip = _stripAt(frame);
        return strip != null &&
            (stripSelect.move?.onBegin(
                  strip.layer.id,
                  conteRowOwnFrameAt(strip.entry, frame),
                ) ??
                false);
      },
      // 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
      // 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — the
      // row under the hand is named, as on the timeline, and the move's own
      // trades answer. ↩️None was ever named: 「a cut has exactly one conte
      // layer, so there is nowhere sideways to land」 (07-27), which the
      // conte group's seats (I-73, 10-08) undid — a block on the panels
      // never traded with a synced row.
      onMoveUpdate: (frameDelta, rowDelta) {
        final row = stripSelect.selection.value?.layerId;
        stripSelect.move?.onUpdate(
          frameDelta,
          row == null ? null : _rowAtSeatFrom(row, rowDelta),
        );
      },
      onMoveEnd: stripSelect.move?.onEnd ?? _noMove,
      onMoveCancel: stripSelect.move?.onCancel ?? _noMove,
      shiftFrom: stripSelect.shiftFrom,
      pointerRowsAt: pointerRowsAt,
    );
  }

  /// THE cells' press on this row: the row stood on at [frame] — the
  /// timeline's cell contract, through the storyboard's one press — and
  /// then, where the cut under it holds no conte ([cutHoldsConte]), the
  /// button that makes one.
  ///
  /// D30: the create judges THIS build's cuts — the snapshot the `+` was
  /// drawn from — so running after the press's activation cannot widen it.
  ///
  /// 🚨H13 (유저 2026-08-22) — **NO ACTIVE-CUT RULE.**
  ///
  /// > 「컷블록에 스토리보드레이어 없을때 뜨는 스토리보드레이어 추가버튼,
  /// > **액티브컷에만 띄우는게아니라 그런 규칙 두지말고** 그냥 다른
  /// > 컷블록도 없으면 띄우도록」
  ///
  /// Every cut that holds no conte wears the `+`, so pressing a `+` the user
  /// can SEE creates: the press lands in the cut first (its seek), and the
  /// host makes the layer in the cut the press just made active.
  void _pressed(TimelineRowAddress row, int frame) {
    onRowFramePress?.call(row, frame);
    final entry = entryLaying(layoutEntries, frame);
    if (seat == 0 && entry != null && !cutHoldsConte(entry.cut)) {
      onCreateStoryboardLayer?.call(entry.cutId);
    }
  }

  /// F-255 (유저 2026-10-01: 「이름변경 입구 확대 … 콘티블록이나 컷블록에도
  /// 통일적용」): a double click on a conte block opens its name — the frame
  /// block's own double tap, on the cell it is.
  void Function(int frame)? get _edit {
    final onEditConteBlock = this.onEditConteBlock;
    if (onEditConteBlock == null) {
      return null;
    }
    return (frame) {
      final strip = _stripAt(frame);
      if (strip != null) {
        onEditConteBlock(trackId, strip.layer.id, frame);
      }
    };
  }

  /// What the row shows — its cuts by how they lie
  /// ([StoryboardTimelineLayoutEntry.==]: the very cuts, at the same
  /// places), which is all its blocks, its buttons and its edges are made
  /// of.
  ///
  /// 🚨I-57 (10-14): built again with the panel on every notify and every
  /// cut crossed, the row built its cells again — 🔬what they say to a
  /// screen reader was the largest part of a crossing's semantics on the
  /// AMMI OP.
  @override
  Object? get facts => (
    trackId,
    seat,
    drawnRows != null,
    pointerRowsAt != null,
    ByList(layoutEntries),
    height,
    ByIdentity(frameGeometry),
    ByIdentity(windowBucket),
    showSeconds,
    projectFrameRate,
    windowIsStill,
    onRowFramePress != null,
    stripEdges != null,
    stripSelect != null,
    seSelect != null,
    railSweepAt != null,
    ByList([for (final row in moveRows) row.address]),
    onCreateStoryboardLayer != null,
    onEditConteBlock != null,
    conteCelContent != null,
    stepsUntilShown != null,
    ByIdentity(pictures),
  );

  @override
  Widget buildKept(BuildContext context) =>
      TimelineRowPointerStateHolder(
        builder: (grips, hoveredBlock) => _row(context, grips, hoveredBlock),
      );

  /// The row, its [grips]' state held for its edges to tell and its cells
  /// to draw by (F-604, [TimelineRowPaperGrips]), and the block it hovers
  /// held for its block pictures' plates ([hoveredBlock], F-667).
  Widget _row(
    BuildContext context,
    ValueNotifier<TimelineRowGripState> grips,
    ValueNotifier<int?> hoveredBlock,
  ) {
    final shown = trackConteRowShown(trackId, layoutEntries, seat: seat);
    final headShown = _headShown();
    final stripGesture = _stripGesture();
    final strip = stripEdges;
    final edges = strip == null
        ? null
        : _edges(strip, _blocks(context, shown, headShown), grips);
    final stripSelect = this.stripSelect;
    final edit = _edit;
    return _storyboardRowBox(
      key: ValueKey<String>('storyboard-conte-row-$_scope'),
      geometry: frameGeometry,
      height: height,
      windowIsStill: windowIsStill,
      // A block in thumbnail mode follows the pointer as a cut block does,
      // the timeline row's way (F-667) — hit where the row's own layers are
      // hit ([BlockHoverRegion] says why not `opaque: false`).
      child: BlockHoverRegion<int>(
        hovered: hoveredBlock,
        blockAt: pictures == null ? null : (local) => _blockAt(shown, local),
        hitTestBehavior: HitTestBehavior.deferToChild,
        child: Stack(
          children: [
            _cells(
              context,
              shown,
              headShown: headShown,
              paperGrips: edges?.paperGrips,
            ),
            // Each panel's length at its end — the timeline row's own print
            // (F-228), over the paper and under everything that answers.
            _runLabels(
              context,
              shown,
              shown: headShown,
              celContent: _celContent(shown),
            ),
            ?_blockPictures(context, shown, hoveredBlock),
            // Where each cut begins — the projection rows' dashed line, the
            // camera row's own ([StoryboardCutStartsPainter]).
            _StoryboardCutStarts(
              paintKey: ValueKey<String>('storyboard-conte-cut-starts-$_scope'),
              starts: [for (final entry in layoutEntries) entry.startFrame],
              geometry: frameGeometry,
              windowBucket: windowBucket,
            ),
            if (seat == 0) _createButtons(context),
            // The cells' press — the S rows' and the transition row's own
            // layer, addressed to this row ([trackConteRowId], the id the
            // row's shown layer wears). Translucent and mounted BEFORE the
            // gesture and the grips, so they keep their priority.
            if (onRowFramePress != null ||
                onCreateStoryboardLayer != null ||
                edit != null)
              _storyboardRowPressLayer(
                key: ValueKey<String>('storyboard-conte-press-$_scope'),
                row: LayerRowAddress(shown.id),
                geometry: frameGeometry,
                frameAt: (local) => _frameAtX(local.dx),
                onRowFramePress: _pressed,
                onStand: onRowFramePress,
                onEdit: edit,
                onShiftTap:
                    (seSelect?.shiftFrom ?? stripSelect?.shiftFrom) == null
                    ? null
                    : standDownForTheRange,
              ),
            // Mounted UNDER the grips so the edges keep priority.
            if (stripGesture != null) _gestureSlot(shown, stripGesture),
            // Its blocks' markers, each cut's row's: over the range gesture,
            // under the edges — the timeline row's order.
            _storyboardBlockMarkers(
              context,
              layer: shown,
              geometry: frameGeometry,
              height: height,
              big: pictures != null,
            ),
            // THE EDGES ride ABOVE the range gesture so an edge keeps its
            // priority over it; the middles keep the rest.
            if (edges != null)
              Positioned.fill(
                key: ValueKey<String>('storyboard-edit-chrome-slot-$_scope'),
                child: edges,
              ),
          ],
        ),
      ),
    );
  }

  /// The block of [shown] whose frames hold [local], by its start
  /// ([BlockHoverRegion]).
  ///
  /// ⛔SECOND — the timeline row's `TimelineFrameCellsRow._blockAt` asks
  /// the same of its layer (F-667). Two, so not merged (3의 규칙); a third
  /// asker of a row's block at a frame merges the three beside
  /// [timelineRowBlocks].
  int? _blockAt(Layer shown, Offset local) {
    final frame = _frameAtX(local.dx);
    for (final (start, length) in timelineRowBlocks(shown)) {
      if (frame >= start && frame < start + length) {
        return start;
      }
    }
    return null;
  }

  /// The row [shown] as its cells draw its blocks: the head's eye
  /// ([headShown]), its cels and the host's ground.
  TimelineBlockRow _blocks(
    BuildContext context,
    Layer shown,
    bool headShown,
  ) => (
    layer: shown,
    shown: headShown,
    content: _celContent(shown),
    ground: TimelineGridLaw.maybeOf(context)?.ground,
  );

  /// The row's edges, over its blocks ([_StoryboardPanelEdges]) — on them
  /// as [row] draws them, the cells' own (I-129) — telling [grips] what
  /// the pointer does to them.
  _StoryboardPanelEdges _edges(
    StoryboardStripEdgeCallbacks stripEdges,
    TimelineBlockRow row,
    ValueNotifier<TimelineRowGripState> grips,
  ) => _StoryboardPanelEdges(
    trackId: trackId,
    seat: seat,
    scope: _scope,
    layoutEntries: layoutEntries,
    stripEdges: stripEdges,
    row: row,
    height: height,
    frameGeometry: frameGeometry,
    windowBucket: windowBucket,
    paperGripState: grips,
    // F-667: in thumbnail mode the triangles keep to the bands, as the
    // timeline's big row's and a cut block's do.
    gripBand: pictures == null ? null : panelBandHeight,
  );

  /// THE blocks — the timeline's own row painter, on the cuts' conte layers
  /// as one row ([trackConteRowShown]): one painter for the whole film,
  /// windowed like the V row's above it.
  ///
  /// Held to the cuts that HAVE a conte layer. The row's painter marks the
  /// first cell of every empty run (the timesheet's X), and here a stretch
  /// with no block is not an empty drawing — it is a cut with no conte
  /// layer, which wears its button, or a gap, where there is no cut at all.
  Widget _cells(
    BuildContext context,
    Layer shown, {
    required bool headShown,
    required TimelineRowPaperGrips? paperGrips,
  }) {
    // I-44: the HOST's ground and lines, stated once by its law — as the
    // timeline's rows read them.
    final law = TimelineGridLaw.maybeOf(context);
    final clip = _ConteCutsClip(
      geometry: frameGeometry,
      spans: _cutSpans(laysCells: true),
    );
    return Positioned.fill(
      child: ClipPath(
        clipBehavior: Clip.hardEdge,
        clipper: clip,
        // A layer of its own, as the timeline's rows lay theirs.
        child: TimelineGridScreenSlot(
          clip: clip,
          child: CustomPaint(
            key: ValueKey<String>('storyboard-conte-cells-$_scope'),
            painter: TimelineRowCellsPainter(
              layer: shown,
              geometry: frameGeometry,
              crossAxisExtent: height,
              exposureStateForLayer: timelineOwnCelsStateAt,
              celForLayer: timelineOwnCelAt,
              colorScheme: Theme.of(context).colorScheme,
              baseTextStyle: DefaultTextStyle.of(context).style,
              windowBucket: windowBucket,
              paperGround: law?.ground,
              blockFrameLines: law?.blockFrameLines ?? false,
              unnamedMark: TimelineGridLaw.unnamedMarkOf(context),
              framesPerSecond: law?.framesPerSecond ?? 0,
              celContent: _celContent(shown),
              shown: headShown,
              // Baked as the timeline's rows are, in a world no live cut
              // moves (TimelineTileRasterSource.followsTheLiveCut).
              tileStore: TimelineGridTileStore.instance,
              stepsUntilShown: _stepsUntilShownAt,
              substrateGeneration: filmSubstrateGeneration,
              followsTheLiveCut: false,
              devicePixelRatio: EffectiveDevicePixelRatio.of(context),
              // The edges are the paper's corners, inked: drawn with it,
              // as the timeline's rows draw theirs (F-604).
              paperGrips: paperGrips,
              // I-187-Q13: where the blocks show their pictures, the words
              // leave the strip for the band above it.
              blockPictures: pictures != null,
            ),
          ),
        ),
      ),
    );
  }

  /// A big row's frame blocks in thumbnail mode — the timeline row's own
  /// painter ([TimelineRowBlockPicturesPainter]) on the row as one
  /// ([shown]), each block asking its cut's row ([_picturesOnTheTrack]).
  ///
  /// 🗣️F-639 (유저 2026-12-03): 「콘티레이어 로컬에서는 펼쳤을때 썸네일
  /// 보이는데 왜 콘티패널에선 블록에서 펼쳤을때 안보이는지? 왜 통일
  /// 안한건지?」 ↩️The row stood big with its blocks bare: the pictures
  /// were the timeline's cells row's alone.
  ///
  /// ⚖️Spelled beside `TimelineFrameCellsRow._blockPictures`
  /// (near-miss-copies-in-the-timeline-and-conte ②, 2026-12-04): the
  /// painter is the one law and both hand it the cut block's plate; what
  /// differs is what they hand it — the track's pictures here, the row as
  /// it shows there. Two spellings, so 3의 규칙: a third merges them.
  Widget? _blockPictures(
    BuildContext context,
    Layer shown,
    ValueListenable<int?> hovered,
  ) {
    final pictures = this.pictures;
    if (pictures == null) {
      return null;
    }
    return Positioned.fill(
      child: CustomPaint(
        painter: TimelineRowBlockPicturesPainter(
          layer: shown,
          geometry: frameGeometry,
          crossAxisExtent: height,
          axis: Axis.horizontal,
          pictures: _picturesOnTheTrack(pictures),
          colorScheme: Theme.of(context).colorScheme,
          hovered: hovered,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          windowBucket: windowBucket,
        ),
      ),
    );
  }

  /// The rows this one lays the blocks of: each cut's row at this seat.
  List<LayerId> get _rowsLaid => [
    for (final entry in layoutEntries)
      if (conteRowAtSeat(entry.cut, seat) case final row?) row.id,
  ];

  /// [pictures] asked on this row's TRACK axis: a block at a film frame
  /// shows what its cut's row at this seat shows at the frame it was laid
  /// from ([conteOwnFrameAt]), and the row hears every such row's notices.
  RowPictures _picturesOnTheTrack(RowPictures pictures) {
    final rows = _rowsLaid;
    return (
      standsAt: pictures.standsAt,
      at: (_, frame, {required shownHeight}) {
        final strip = _stripAt(frame);
        if (strip == null) {
          return null;
        }
        final own = conteOwnFrameAt(
          strip.entry.cut,
          frame - strip.entry.startFrame,
        );
        return own == null
            ? null
            : pictures.at(strip.layer.id, own, shownHeight: shownHeight);
      },
      noticesFor: (_) => Listenable.merge([
        for (final row in rows) pictures.noticesFor(row),
      ]),
      cursor: pictures.cursor,
    );
  }

  /// Whether the row's eye shows its blocks (I-129): its HEAD's, as the
  /// folders of the head's cut gate it ([railEyesOf]) — the row wears its
  /// head's eye as it wears its head's colour label ([trackConteRowShown]).
  /// One eye answers for every cut's blocks because a track's conte lays
  /// ONE head on its row in every cut, the eye with it ([ConteHead], F-343
  /// — 유저 2026-10-08: 「이거만 눈이랑 불투명도조차 링크하도록. 그거마저
  /// 머리로서 하나로되도록 통일」).
  bool _headShown() =>
      _conteHeadEye([
        for (final entry in layoutEntries) entry.cut,
      ], seat)?.shown ??
      true;

  /// The timeline's unworked-block tint (R26 #44) on this row's blocks,
  /// each one's cel asked of the cut it stands in and that cut's row at
  /// this seat ([_stripAt]) — the timeline's rows ask the active cut
  /// alone, and this row crosses every cut. None without
  /// [conteCelContent].
  ///
  /// 🗣️F-357 (유저 2026-10-14): 「콘티패널의 콘티레이어 프레임블록,
  /// 타임라인패널처럼 그림없으면 연해지는거 왜 통일안했는지? 법 통일해서
  /// 적용」. ↩️The row was laid over the film (I-73) with no tint at all.
  ///
  /// 🚨ONE SOURCE FOR ONE LAYING, kept on [shown] — which is itself kept
  /// while the cuts lie alike ([trackConteRowShown]), so the frames name
  /// the same cuts. The painter compares the fact by value, and a closure
  /// made on each build is a new fact every time: the row painted the
  /// whole film's conte cells again for a build that moved none of them
  /// (I-57).
  TimelineCelContentSource? _celContent(Layer shown) {
    final content = conteCelContent;
    if (content == null) {
      return null;
    }
    final kept = _celContents[shown];
    if (kept != null && kept.content == content) {
      return kept.source;
    }
    // The cel the block at [frame] shows and the cut it lies in — null on a
    // cell no block covers, where neither the grey nor the red is.
    ({Cut cut, LayerId layer, FrameId cel})? celAt(Layer row, int frame) {
      final cel = coveringDrawingBlockAt(row.timeline, frame)?.frameId;
      final strip = _stripAt(frame);
      return cel == null || strip == null
          ? null
          : (cut: strip.entry.cut, layer: strip.layer.id, cel: cel);
    }

    final source = TimelineCelContentSource(
      hasContent: (row, frame) => switch (celAt(row, frame)) {
        null => true,
        (:final cut, :final layer, :final cel) => content.holdsAPicture(
          cut,
          layer,
          cel,
        ),
      },
      cannotRead: (row, frame) => switch (celAt(row, frame)) {
        null => false,
        (:final cut, :final layer, :final cel) => content.cannotBeRead(
          cut,
          layer,
          cel,
        ),
      },
      revision: CelContentRevision.acrossRows(content.revision, _rowsLaid),
    );
    _celContents[shown] = (content: content, source: source);
    return source;
  }

  /// [_celContent]'s source for each row as laid, with what it asks.
  static final Expando<
    ({ConteCelContent content, TimelineCelContentSource source})
  >
  _celContents = Expando('conte cel contents');

  /// The button of every cut that holds no conte ([cutHoldsConte])
  /// ([StoryboardConteCreatePainter]) — drawn, never pressed: the cells'
  /// press under it answers ([_pressed]).
  Widget _createButtons(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey<String>('storyboard-conte-create-$_scope'),
          painter: StoryboardConteCreatePainter(
            spans: _cutSpans(laysCells: false),
            geometry: frameGeometry,
            crossAxisExtent: height,
            colorScheme: Theme.of(context).colorScheme,
            baseTextStyle: DefaultTextStyle.of(context).style,
            windowBucket: windowBucket,
          ),
        ),
      ),
    ),
  );

  /// THE range gesture — the timeline's, not a copy of it: a pan paints a
  /// run of panels, a pan starting inside the selection slides it.
  ///
  /// Hit-testing gates the gesture to frames that HAVE panels: its pan
  /// claims the arena at DOWN (eager), so a press it cannot answer — a gap,
  /// a cut without a conte layer — never reaches it. ↩️On the cut block that
  /// press died silently under it (the real-device "no selection where there
  /// is no cut block"): the cut's own gesture lay beneath. Nothing of THIS
  /// row answers a drag where it holds no panel (🧪2026-10-08: with the gate
  /// open every press, sweep and double click here read the same), so the
  /// gate is what keeps it that way for whatever is laid under the row next.
  Widget _gestureSlot(
    Layer shown,
    TimelineRangeGestureCallbacks stripGesture,
  ) => Positioned.fill(
    key: ValueKey<String>('storyboard-strip-gesture-slot-$_scope'),
    child: HitGate(
      admits: (position) => _stripAt(_frameAtX(position.dx)) != null,
      // The gesture layer fills its Stack, so it needs one of its own here
      // — a second Positioned around it would be two ParentDataWidgets on
      // one render object.
      child: Stack(
        children: [
          TimelineFrameRangeGestureLayer(
            row: LayerRowAddress(shown.id),
            geometry: frameGeometry,
            crossAxisExtent: height,
            callbacks: stripGesture,
          ),
        ],
      ),
    ),
  );

  /// The cuts that lay cells on this row ([_laysCells]) — or lay none — in
  /// order, each as its frames `[start, endExclusive)` on the track's axis.
  List<({int start, int endExclusive})> _cutSpans({
    required bool laysCells,
  }) => [
    for (final entry in layoutEntries)
      if (_laysCells(entry.cut) == laysCells)
        (start: entry.startFrame, endExclusive: entry.endFrame),
  ];

  /// Whether [cut] lays cells on this row: a row at its seat, and on the
  /// conte's own seat a conte ([cutHoldsConte]) — the rest of that seat is
  /// the ＋'s ([_createButtons], H76).
  bool _laysCells(Cut cut) =>
      seat == 0 ? cutHoldsConte(cut) : conteRowAtSeat(cut, seat) != null;
}

/// A CONTE ROW'S EDGES, at its blocks' boundaries — the timeline's chrome
/// layer, as the timeline's rows mount it: on the blocks' paper, in the
/// blocks' own corners. The row mounts it over its blocks
/// ([_StoryboardConteRow]).
///
/// One shape of grip, and where it sits decides what it does:
///
/// - on the CONTE (seat 0) the first panel's leading edge is the CUT's lead
///   edge, and every trailing edge is its panel's comma with the cut's
///   length riding the row end (edge unification — the division verb is
///   gone);
/// - on a row riding it, a block's two edges are that block's alone, as
///   its grips on the timeline are (I-73 — the drawn proposal 유저 took on
///   2026-10-08: 「엣지 — 블록의 양 끝」).
///
/// ↩️They stood in the conte blocks' two bands inside the cut block, a
/// triangle taking one band whole and never a picture (I-52, 유저
/// 2026-09-28: 「썸네일이 존재하는 블록은 엣지를 썸네일 안가리도록 …
/// 띠에만」). A block of this row has a picture of its own where the row
/// stands big (I-187), and there they keep to its bands again ([gripBand],
/// F-667).
class _StoryboardPanelEdges extends StatelessWidget {
  const _StoryboardPanelEdges({
    required this.trackId,
    required this.seat,
    required this.scope,
    required this.layoutEntries,
    required this.stripEdges,
    required this.row,
    required this.height,
    required this.frameGeometry,
    required this.windowBucket,
    required this.paperGripState,
    required this.gripBand,
  });

  final TrackId trackId;

  /// Which row of the track's conte group this is ([_StoryboardConteRow]).
  final int seat;

  /// The row's word in its keys (`_StoryboardConteRow._scope`).
  final String scope;

  /// The track's cuts as this step lays them — the conte row's own list.
  final List<StoryboardTimelineLayoutEntry> layoutEntries;
  final StoryboardStripEdgeCallbacks stripEdges;

  /// The row the blocks are drawn as ([TimelineRowEditChromeLayer.gripRow])
  /// — its paper the ground the grips' ink is read off.
  final TimelineBlockRow row;

  /// The conte row's height.
  final double height;
  final TimelineFrameGeometryHandle frameGeometry;
  final ValueListenable<int> windowBucket;

  /// What the pointer does to the edges, told for the row's cells to draw
  /// them by ([TimelineRowEditChromeLayer.paperGrips]).
  final ValueNotifier<TimelineRowGripState> paperGripState;

  /// The bands the triangles keep to where the blocks show their pictures
  /// ([TimelineRowChromeResolver.gripBand]) — null where they take half the
  /// paper.
  final double? gripBand;

  /// The edges as the row's cells draw them with their paper (F-604):
  /// where this layer stands them, in the inks it tells.
  TimelineRowPaperGrips get paperGrips => TimelineRowPaperGrips(
    resolver: _resolver(_grips()),
    state: paperGripState,
    gripGround: _ground,
    gripRow: row,
  );

  /// The grips sit on this row's blocks, and the blocks are the row's
  /// colour label (⑲) — the ground law reads their ink off it.
  Color get _ground => layerMarkColor(row.layer.mark);

  /// Where [grips] stand on the row.
  TimelineRowChromeResolver _resolver(List<_StoryboardStripGrip> grips) =>
      TimelineRowChromeResolver(
        gripBlocks: [
          for (var index = 0; index < grips.length; index += 1)
            (
              ordinal: index,
              startIndex: grips[index].startFrame,
              endIndexExclusive: grips[index].endFrameExclusive,
              startGrip: grips[index].startGrip,
              endGrip: grips[index].endGrip,
            ),
        ],
        gripIdScope: trackConteRowId(trackId, seat: seat).value,
        layer: null,
        baseLayer: null,
        // I-44: the chrome stands on the block's PAPER — the row short of
        // its seam — so the edge triangles sit in the paper's own corners.
        crossAxisExtent: timelineRowPaperExtent(height),
        axis: Axis.horizontal,
        includeRunEdges: false,
        gripBand: gripBand,
      );

  /// One entry per block of the row, in track order — what the edit chrome
  /// hangs its grips on.
  List<_StoryboardStripGrip> _grips() => [
    for (final entry in layoutEntries)
      ...seat == 0 ? _panelGrips(entry) : _riderGrips(entry),
  ];

  /// The conte's PANELS in [entry]'s cut.
  ///
  /// A cut edge is always on its panels (design, user's rule 2026-07-25):
  /// the first panel's leading edge IS the cut's start and the last panel's
  /// trailing edge IS its length. ↩️Those were the cut's ONLY grips while
  /// the panels were drawn inside the cut block; the cut block wears its own
  /// two now, on the V row (I-73), and these stay the panels'.
  ///
  /// EVERY panel hangs a leading grip (user's rule 2026-08-02). R4 had left
  /// it on the first panel alone, because P5 #8's interior front grips
  /// DELEGATED to the previous panel's back grip — two handles doing one
  /// thing. They are not that any more: a front grip takes the frames off
  /// the cut's HEAD and a back grip off its TAIL, so the two edges of one
  /// boundary name two edits.
  ///
  /// An inner trailing edge needs its panel's own TIMELINE key (the block
  /// its comma resizes), which the coverage cell cannot answer — the first
  /// cell's startIndex is clamped to 0 whatever its key says — so the keys
  /// are read off the row alongside the cells.
  List<_StoryboardStripGrip> _panelGrips(StoryboardTimelineLayoutEntry entry) {
    final layer = storyboardLayerForCut(entry.cut);
    if (layer == null) {
      return const [];
    }
    final cells = storyboardCoverageCells(
      timeline: layer.timeline,
      cutDuration: entry.duration,
    );
    final keys = storyboardDivisionKeys(
      timeline: layer.timeline,
      cutDuration: entry.duration,
    );
    return [
      for (var index = 0; index < cells.length; index += 1)
        (
          startFrame: entry.startFrame + cells[index].startIndex,
          endFrameExclusive: entry.startFrame + cells[index].endIndexExclusive,
          startGrip: true,
          endGrip: true,
          begin: _panelEdge(
            entry.cutId,
            panelIndex: index,
            commaBlockKey: index == cells.length - 1 || index >= keys.length
                ? null
                : keys[index],
          ),
        ),
    ];
  }

  /// What a grip on the panel at [panelIndex] of [cutId] begins.
  ///
  /// [panelIndex] is the panel's CUT-LOCAL ordinal: a leading grip is the
  /// same verb whatever the ordinal — the cut's lead edge, with this panel
  /// the one that gives up the commas — and the ordinal is what tells the
  /// session WHICH panel that is. [commaBlockKey] is the CUT-LOCAL timeline
  /// key of the block the trailing edge comma-resizes, or null when that
  /// edge is the cut's own length instead (the last panel — it goes through
  /// the cut-edge begin).
  ///
  /// R10 R4: no impersonation. A grip reports the edge it IS, and the rule
  /// that decides what moves lives one layer down, in the session — which
  /// is where the "a front edge inside a cut is really the previous back
  /// edge" trick belonged all along.
  bool Function(TimelineBlockEdge edge) _panelEdge(
    CutId cutId, {
    required int panelIndex,
    required int? commaBlockKey,
  }) =>
      (edge) => edge == TimelineBlockEdge.start || commaBlockKey == null
      ? stripEdges.onCutEdgeBegin(cutId, edge, panelIndex)
      : stripEdges.onCommaBegin(cutId, commaBlockKey);

  /// The blocks of [entry]'s row at this seat — its own stored ones, as the
  /// timeline's row hangs them ([timelineLayerGripBlocks]) — where the strip
  /// shows them: held inside the cut's conte, a block that runs past an end
  /// cut off there ([trackConteRowShown]).
  ///
  /// An edge that is not where the row draws it has no grip — what a sound
  /// spilling in from an earlier cut follows on the timeline (UI-R7 #6). A
  /// SYNCED row hangs none at all: it owns no timing, and its base's grips
  /// move both (W5).
  List<_StoryboardStripGrip> _riderGrips(StoryboardTimelineLayoutEntry entry) {
    final row = conteRowAtSeat(entry.cut, seat);
    if (row == null || isSyncedAttachedLayer(row)) {
      return const [];
    }
    // The conte's frames, in the row's own.
    final first = conteRowOwnFrameAt(entry, entry.startFrame);
    final end = first + entry.duration;
    return [
      for (final block in timelineLayerGripBlocks(row))
        if (block.endIndexExclusive > first && block.startIndex < end)
          (
            startFrame: conteRowGlobalFrameOf(
              entry,
              math.max(block.startIndex, first),
            ),
            endFrameExclusive: conteRowGlobalFrameOf(
              entry,
              math.min(block.endIndexExclusive, end),
            ),
            startGrip: block.startIndex >= first,
            endGrip: block.endIndexExclusive <= end,
            begin: (edge) => stripEdges.onRowEdgeBegin(
              entry.cutId,
              row.id,
              block.startIndex,
              edge,
            ),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final grips = _grips();
    return TimelineRowEditChromeLayer(
      paintName: 'storyboard-edit-chrome-$scope',
      gripGround: _ground,
      gripRow: row,
      // The cells draw the edges with their paper; this layer takes their
      // pointer and tells the cells what it rests on (F-604).
      paperGrips: paperGripState,
      // The blocks' own window: the row spans the whole film, and the grips
      // are drawn where the view can reach, as the blocks under them are.
      windowBucket: windowBucket,
      // No layer: these blocks are rows of many cuts, and the row has no
      // run edges for a LayerId to name.
      layerId: null,
      resolver: _resolver(grips),
      geometry: frameGeometry,
      axis: Axis.horizontal,
      // The row closes the identity in, by ordinal — the grip hooks
      // themselves know nothing about cuts, panels or rows.
      grips: TimelineRowGripCallbacks(
        onBegin: (_, ordinal, edge) =>
            ordinal >= 0 &&
            ordinal < grips.length &&
            grips[ordinal].begin(edge),
        onUpdate: stripEdges.onUpdate,
        onEnd: stripEdges.onEnd,
        onCancel: stripEdges.onCancel,
      ),
      runEdit: null,
    );
  }
}

/// Holds the conte row's cells to the stretches of the track whose cut has
/// a conte layer ([_StoryboardConteRow]) — re-cut on a zoom step, which
/// moves the frames and builds nothing. The tiles the row lays on its
/// grid's screen are held to them too ([TimelineGridScreenSlot.clip]).
class _ConteCutsClip extends TimelineGridScreenClip {
  _ConteCutsClip({required this.geometry, required this.spans})
    : super(reclip: timelineFrameDrawing(geometry));

  final TimelineFrameGeometryHandle geometry;
  final List<({int start, int endExclusive})> spans;

  @override
  List<Rect> rectsIn(Size size) {
    final frames = geometry.value;
    return [
      for (final span in spans)
        Rect.fromLTRB(
          frames.edgeAt(span.start),
          0,
          frames.edgeAt(span.endExclusive),
          size.height,
        ),
    ];
  }

  @override
  bool shouldReclip(_ConteCutsClip oldClipper) =>
      !identical(oldClipper.geometry, geometry) ||
      !listEquals(oldClipper.spans, spans);
}

/// THE CONTE ROW'S CREATE BUTTON — over every cut that holds no conte,
/// each its own: a plate the shape of the block that will stand there, with
/// the `+` where a panel's name would.
///
/// 🗣️유저 2026-09-26: 「지금 콘티블록 생성버튼이 중앙에있는데 그게아니라
/// 띠에? 콘티블록의 블록이름이 위치할 띠 쪽에 그냥 콘티블록 상단띠 전면을
/// 생성버튼으로 하는게 좋을지도?」 — the button takes the place the conte
/// blocks were always going to take, whole. That place was the cut block's
/// inner top band; it is the cut's stretch of this row now (I-73 — the
/// drawn proposal 유저 took on 2026-10-08: 「콘티 레이어가 없는 컷. 그
/// 구간이 비어 있고 ＋ 가 있습니다」). ↩️A 22px square centred in the strip
/// before 09-26, gone on any strip too narrow or too flat to hold it.
///
/// D30: an icon, not copy — and painted, like the blocks beside it: a film
/// of cuts with no conte layer costs a draw call a cut, never a widget.
/// Where it is drawn is where it is pressed ([_StoryboardConteRow._pressed]
/// reads the same cuts).
class StoryboardConteCreatePainter extends CustomPainter with RepaintOnProps {
  StoryboardConteCreatePainter({
    required this.spans,
    required this.geometry,
    required this.crossAxisExtent,
    required this.colorScheme,
    required this.baseTextStyle,
    required this.windowBucket,
  }) : super(
         repaint: Listenable.merge([
           timelineFrameDrawing(geometry),
           windowBucket,
         ]),
       );

  /// The cuts that wear the button, each as its frames on the track's axis.
  final List<({int start, int endExclusive})> spans;
  final TimelineFrameGeometryHandle geometry;
  final double crossAxisExtent;
  final ColorScheme colorScheme;
  final TextStyle baseTextStyle;
  final ValueListenable<int> windowBucket;

  /// How far the view reaches along the frames — the live geometry's
  /// ([TimelineFrameGeometry.viewExtentPx]).
  double get viewportMainExtent => geometry.value.viewExtentPx;

  /// Each button's plate inside the visible window, row-local — THE probe
  /// surface, and what [paint] lays down.
  List<RRect> plates() {
    final frames = geometry.value;
    final cell = frames.frameCellExtent;
    if (cell <= 0) {
      return const [];
    }
    final window = visibleFrameWindowFor(
      bucket: windowBucket,
      viewportMainExtent: viewportMainExtent,
      cellExtent: cell,
      frameStartIndex: 0,
      frameEndIndexExclusive: 1 << 30,
    );
    return [
      for (final span in spans)
        if (span.endExclusive > window.startIndex &&
            span.start < window.endIndexExclusive)
          timelineBlockPaperShape(
            axis: Axis.horizontal,
            along: frames.edgeAt(span.endExclusive) - frames.edgeAt(span.start),
            rowExtent: crossAxisExtent,
            frameCellExtent: cell,
          ).shift(Offset(frames.edgeAt(span.start), 0)),
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    // The plate a cut block is made of — what its inner band wore while the
    // button stood there.
    final plate = storyboardCutBlockBackgroundColor(
      colorScheme,
      hovered: false,
    );
    final fill = Paint()..color = plate;
    for (final shape in plates()) {
      canvas.drawRRect(shape, fill);
      canvas.save();
      canvas.clipRRect(shape);
      StoryboardCutBlocksPainter.paintBandWord(
        canvas,
        text: '+',
        style: StoryboardCutBlocksPainter.bandWordStyleOn(baseTextStyle),
        band: shape.outerRect,
        alignRight: false,
        ground: plate,
      );
      canvas.restore();
    }
  }

  @override
  // Geometry and the window are absent on purpose — they arrive through
  // `repaint`.
  Object get props => (
    ByList(spans),
    crossAxisExtent,
    colorScheme,
    baseTextStyle,
  );
}

/// The eye of the row that speaks for [seat] among [cuts] ([conteHeadAt]),
/// as the folders of its cut gate it: the ONE eye every cut's row at that
/// seat wears on the storyboard, its blocks and its keys alike (F-343,
/// I-129) - or null while no cut holds a row there.
RailEye? _conteHeadEye(Iterable<Cut> cuts, int seat) {
  final head = conteHeadAt(cuts, seat);
  return head == null ? null : _cutsOwnEye(head.cut, head.row);
}
