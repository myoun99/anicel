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
/// grips, no range gesture and no markers of its own.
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

  /// The bucket the row's window moves by — what the plates of the cuts
  /// with no conte are laid in ([_noConteStretches]), as the conte row's.
  final ValueListenable<int> windowBucket;

  /// Whether the row's window is a still region of its own
  /// ([_storyboardRowBox]) — every row of the panel's strips.
  final bool windowIsStill;

  final StoryboardRowFramePress? onRowFramePress;

  /// A double click on a block, at its GLOBAL frame of this row's track
  /// ([StoryboardPanel.onEditConteWords]).
  final void Function(TrackId trackId, int globalFrame)? onEdit;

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
  );

  @override
  Widget buildKept(BuildContext context) {
    final blocks = conteWordsBlocksOn(layoutEntries);
    final onRowFramePress = this.onRowFramePress;
    final onEdit = this.onEdit;
    return _storyboardRowBox(
      key: ValueKey<String>('storyboard-conte-words-row-${trackId.value}'),
      geometry: frameGeometry,
      height: height,
      windowIsStill: windowIsStill,
      child: Stack(
        children: [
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
          _spanLayer(_blocks(context, blocks)),
          if (onRowFramePress != null || onEdit != null)
            _storyboardRowPressLayer(
              key: ValueKey<String>(
                'storyboard-conte-words-press-${trackId.value}',
              ),
              row: LayerRowAddress(trackConteWordsRowId(trackId)),
              geometry: frameGeometry,
              frameAt: (local) =>
                  _storyboardRowFrameAt(frameGeometry, local.dx),
              onRowFramePress: onRowFramePress,
              onEdit: onEdit == null
                  ? null
                  : (frame) => onEdit(trackId, frame),
            ),
          // Last, over the press: the hover alone ([PressesGoThrough]).
          _spanLayer(_tips(blocks)),
        ],
      ),
    );
  }

  /// Each of [blocks] on its paper, its words over it.
  List<Widget> _blocks(BuildContext context, List<ConteWordsBlock> blocks) {
    final looks = {
      for (final entry in layoutEntries)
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

  /// [child] laid over [block]'s frames.
  static TimelineFrameSpan _blockSpan(ConteWordsBlock block, Widget child) =>
      TimelineFrameSpan(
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
