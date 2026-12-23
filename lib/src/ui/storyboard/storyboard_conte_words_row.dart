part of '../storyboard_panel.dart';

/// THE TRACK'S WORDS ROW — the conte sheet's CONTENT column as a row at the
/// foot of the track's rows: each conte panel a block, its words in it.
///
/// 🗣️I-219 (유저 2026-12-12): 「내용레이어 … 콘티용지패널에서의 내용칸에
/// 해당하는 텍스트를 표시/편집하기 위한 레이어 … 법 통일할건 통일. 기존에
/// 재료 다 있을테니 … 내용 텍스트는 표시가능한만큼 알아서 보여줌. 블록
/// 내에서. 블록에서 편집버튼 통해서 편집창 열면 내용 편집가능. 블록에
/// 호버하면 툴팁으로 내용 보여줌」. Every piece is one a row has already:
///
/// - its blocks are the conte's panels ([conteWordsBlocksOn]), on the paper
///   a row with no cells under it paints for itself ([SePaperSpan] — the S
///   and transition rows'), in its conte layer's colour label;
/// - its words are the sheet's ([storyboardCellWords]), in the print an S
///   row's block wears its dialogue in ([dialogueFitStyle]), as many lines
///   as the block holds;
/// - its press stands on the row, and a double click opens the block's
///   words — the frame blocks' same-cell double tap (F-255) — as the Edit
///   button does where the row is stood on;
/// - the hover that reads the words whole is the whole block's, mounted
///   last and hearing the hover alone ([timelineBlockWarningBar]'s law,
///   F-495).
///
/// It is no layer: it holds nothing the conte does not, so it carries no
/// grips and no markers of its own. A band sweeps it as it does the conte
/// row ([band]).
class _StoryboardConteWordsRow extends KeptPiece {
  const _StoryboardConteWordsRow({
    required this.trackId,
    required this.layoutEntries,
    required this.height,
    required this.frameGeometry,
    required this.windowBucket,
    this.windowIsStill = false,
    this.onRowFramePress,
    this.onEdit,
    this.band,
    this.pointerRowsAt,
    this.dragPreview,
  });

  /// The track whose row this is — its keys' word.
  final TrackId trackId;

  /// The track's cuts as they lie: what the blocks and their words are
  /// read off.
  final List<StoryboardTimelineLayoutEntry> layoutEntries;

  /// Every words row's height ([StoryboardPanel.conteWordsHeight]).
  final double height;

  /// The panel's live axis and window, which the blocks are laid on.
  final TimelineFrameGeometryHandle frameGeometry;

  /// The bucket the row's window moves by — what its blocks are built for
  /// ([_StoryboardRowWindow]), and the plates of the cuts with no conte are
  /// laid in ([_noConteStretches]), as the conte row's.
  final ValueListenable<int> windowBucket;

  /// Whether the row's window is a still region of its own
  /// ([_storyboardRowBox]) — every row of the panel's strips.
  final bool windowIsStill;

  final StoryboardRowFramePress? onRowFramePress;

  /// A double click on a block, at its GLOBAL frame of this row's track
  /// ([StoryboardPanel.onEditConteWords]).
  final void Function(TrackId trackId, int globalFrame)? onEdit;

  /// The track's band on the panels ([_StoryboardBand]), as the conte row's
  /// — null keeps the row display-only.
  final _StoryboardBand? band;

  /// Where a pointer over the rail stands from this row ([_PointerRowsAt]).
  final _PointerRowsAt? pointerRowsAt;

  /// The drag in flight, whose trade of words the blocks show
  /// ([conteWordsTraded]).
  final ValueListenable<TimelineDragPreview?>? dragPreview;

  /// What the row shows — its cuts by how they lie, as the conte row's
  /// are: words written land a new cut, and so a new entry.
  @override
  Object? get facts => (
    trackId,
    ByList(layoutEntries),
    height,
    ByIdentity(frameGeometry),
    ByIdentity(windowBucket),
    windowIsStill,
    onRowFramePress != null,
    onEdit != null,
    band?.facts,
    pointerRowsAt != null,
    ByIdentity(dragPreview),
  );

  /// 🚨THE BLOCKS ARE BUILT FOR THE PANEL'S WINDOW, as an S row's pieces
  /// are ([_StoryboardRowWindow]). ↩️Every panel of the film was built, and
  /// again with every cut that came or went: 🔬1500 cuts on the Surface
  /// (12-24) — 7,135 blocks, and three cuts deleted held the UI thread 1.6 s.
  @override
  Widget buildKept(BuildContext context) {
    final dragPreview = this.dragPreview ?? _noDragPreview;
    return _storyboardRowBox(
      key: ValueKey<String>('storyboard-conte-words-row-${trackId.value}'),
      geometry: frameGeometry,
      height: height,
      windowIsStill: windowIsStill,
      // A trade that changes makes the window anew: its pieces are kept by
      // where they stand, and a traded word stands where another did.
      child: SlicedListenableBuilder<ByList<CelPictureMove>>(
        listenable: dragPreview,
        slice: () => ByList(_tradedBy(dragPreview.value)),
        builder: (context, traded) =>
            _StoryboardRowWindow<({int startIndex, int endIndexExclusive})>(
              geometry: frameGeometry,
              bucket: windowBucket,
              reach: () => frameGeometry.value.rowDrawnFrames(windowBucket),
              pieces: (context, window, keep) =>
                  _pieces(context, window, keep, traded: traded.value),
            ),
      ),
    );
  }

  /// What [preview] trades on this row.
  List<CelPictureMove> _tradedBy(TimelineDragPreview? preview) {
    final row = trackConteWordsRowId(trackId);
    return [
      for (final move in celPixelsHungBy(preview).pictures)
        if (move.toRow == row) move,
    ];
  }

  /// The cuts [window] reaches, and the panels it does, their words as
  /// [traded] in flight.
  ({List<StoryboardTimelineLayoutEntry> entries, List<ConteWordsBlock> blocks})
  _reachedBy(
    ({int startIndex, int endIndexExclusive}) window, {
    required List<CelPictureMove> traded,
  }) {
    bool reached(int start, int endExclusive) => frameRangesOverlap(
      start,
      endExclusive,
      window.startIndex,
      window.endIndexExclusive,
    );
    // A block stands inside its cut ([conteWordsBlocksOn]): only the cuts
    // the window reaches are asked for theirs.
    final entries = [
      for (final entry in layoutEntries)
        if (reached(entry.startFrame, entry.endFrame)) entry,
    ];
    // In a trade a panel may show the words of one past the window: there
    // the whole row is asked.
    final blocks = [
      for (final block in conteWordsTraded(
        conteWordsBlocksOn(traded.isEmpty ? entries : layoutEntries),
        traded,
        trackId: trackId,
      ))
        if (reached(block.startFrame, block.endFrameExclusive)) block,
    ];
    return (entries: entries, blocks: blocks);
  }

  /// The row's layers over [window], its words as [traded] in flight.
  List<Widget> _pieces(
    BuildContext context,
    ({int startIndex, int endIndexExclusive}) window,
    _KeepPieces keep, {
    required List<CelPictureMove> traded,
  }) {
    final (:entries, :blocks) = _reachedBy(window, traded: traded);
    final onRowFramePress = this.onRowFramePress;
    final onEdit = this.onEdit;
    final band = this.band;
    final row = LayerRowAddress(trackConteWordsRowId(trackId));
    return [
      // 🗣️유저 12-14: 「콘티레이어 없는곳은 메모행도 똑같이 검정색
      // 바탕으로」 — the conte row's plate, bare.
      _noConteStretches(
        context,
        key: ValueKey<String>(
          'storyboard-conte-words-no-conte-${trackId.value}',
        ),
        layoutEntries: layoutEntries,
        geometry: frameGeometry,
        height: height,
        windowBucket: windowBucket,
      ),
      _spanLayer(keep(_blocks(context, entries, blocks))),
      if (onRowFramePress != null || onEdit != null)
        _storyboardRowPressLayer(
          key: ValueKey<String>(
            'storyboard-conte-words-press-${trackId.value}',
          ),
          row: row,
          geometry: frameGeometry,
          frameAt: (local) => _storyboardRowFrameAt(frameGeometry, local.dx),
          onRowFramePress: onRowFramePress,
          onEdit: onEdit == null ? null : (frame) => onEdit(trackId, frame),
          onShiftTap: band?.select.shiftFrom == null
              ? null
              : standDownForTheRange,
        ),
      if (band != null)
        _storyboardRowRangeGestureLayer(
          key: ValueKey<String>(
            'storyboard-conte-words-range-gesture-${trackId.value}',
          ),
          row: row,
          geometry: frameGeometry,
          crossAxisExtent: height,
          band: band,
          pointerRowsAt: pointerRowsAt,
        ),
      // Last, over the press: the hover alone ([PressesGoThrough]).
      _spanLayer(keep(_tips(blocks))),
    ];
  }

  /// Each of [blocks], of the cuts of [entries], on its paper, its words
  /// over it.
  List<Widget> _blocks(
    BuildContext context,
    List<StoryboardTimelineLayoutEntry> entries,
    List<ConteWordsBlock> blocks,
  ) {
    final looks = {
      for (final entry in entries)
        if (storyboardLayerForCut(entry.cut) case final base?)
          entry.cutId: timelineRowLookOf(
            context,
            base,
            ink: timelineDrawingInkColor,
          ),
    };
    return [
      for (final block in blocks)
        _blockSpan(
          block,
          _ConteWordsBlock(
            key: ValueKey<String>(
              'storyboard-conte-words-'
              '${block.cutId.value}-${block.cellIndex}',
            ),
            words: block.words,
            // ⑲: the block is its conte layer's colour label — in its look
            // (I-129), as the conte row's panels are.
            paper: _storyboardPaperSpan(
              frameGeometry,
              startFrame: block.startFrame,
              paper: looks[block.cutId]!.paper!,
            ),
            style: dialogueFitStyle(context, color: looks[block.cutId]!.ink),
          ),
        ),
    ];
  }

  /// The hover over each of [blocks] that has words: them, whole.
  static List<Widget> _tips(List<ConteWordsBlock> blocks) => [
    for (final block in blocks)
      if (block.words.isNotEmpty)
        _blockSpan(
          block,
          key: ValueKey<String>(
            'storyboard-conte-words-tip-span-'
            '${block.cutId.value}-${block.cellIndex}',
          ),
          PressesGoThrough(
            child: AppTooltip(
              key: ValueKey<String>(
                'storyboard-conte-words-tip-'
                '${block.cutId.value}-${block.cellIndex}',
              ),
              message: block.words,
              triggerMode: TooltipTriggerMode.manual,
              child: const SizedBox.expand(),
            ),
          ),
        ),
  ];

  /// [child] laid over [block]'s frames — kept by [key], or by the child's
  /// own.
  static TimelineFrameSpan _blockSpan(
    ConteWordsBlock block,
    Widget child, {
    Key? key,
  }) => TimelineFrameSpan(
    key: key,
    placement: TimelineFrameSpanPlacement(
      startIndex: block.startFrame,
      endIndexExclusive: block.endFrameExclusive,
    ),
    child: child,
  );

  /// A layer of the row's [pieces], each laid by its frames' edges on the
  /// live geometry ([TimelineFrameSpanLayout]).
  Positioned _spanLayer(List<Widget> pieces) => Positioned.fill(
    child: TimelineFrameSpanLayout(
      geometry: frameGeometry,
      crossAxisExtent: height,
      axis: Axis.horizontal,
      children: pieces,
    ),
  );
}

/// One words block: its [paper], and over it its [words] in [style] — as
/// many lines as the block's height holds, the last cut short where they
/// run on (I-219: 「표시가능한만큼 알아서 보여줌. 블록 내에서」).
class _ConteWordsBlock extends StatelessWidget {
  const _ConteWordsBlock({
    super.key,
    required this.words,
    required this.paper,
    required this.style,
  });

  final String words;
  final Widget paper;
  final TextStyle style;

  /// The words' inset from the block's edges.
  static const EdgeInsets _inset = EdgeInsets.symmetric(
    horizontal: 4,
    vertical: 2,
  );

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        paper,
        if (words.isNotEmpty)
          Padding(
            padding: _inset,
            child: ClipRect(
              child: LayoutBuilder(
                builder: (context, box) => EllipsisText(
                  words,
                  style: style,
                  maxLines: _linesIn(context, box.maxHeight),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// How many of the words' lines [height] holds — one at the least, so a
  /// block too short for a line still shows what it begins with.
  int _linesIn(BuildContext context, double height) {
    final painter = TextPainter(
      text: TextSpan(text: words, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );
    final line = painter.preferredLineHeight;
    painter.dispose();
    return line <= 0 ? 1 : math.max(1, (height / line).floor());
  }
}
