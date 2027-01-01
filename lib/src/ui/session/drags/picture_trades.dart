import 'dart:math' as math;

import '../../../models/attach_picture_trade.dart';
import '../../../models/attached_layer_resolve.dart'
    show attachedRowAsShown, isSyncedAttachedLayer, layerBlocksMove;
import '../../../models/cel_rekey.dart' show CelPictureMove;
import '../../../models/conte_group.dart'
    show conteGroupOf, conteRowAtSeatOf;
import '../../../models/frame_id.dart';
import '../../../models/layer.dart';
import '../../../models/layer_id.dart';
import '../../../models/layer_stack_order.dart' show layerIndexDelta;
import '../../../models/storyboard_timeline_layout.dart'
    show StoryboardTimelineLayoutEntry;
import '../../../models/timeline_coverage.dart';
import '../../../models/timeline_frame_range.dart';
import '../../../models/timeline_row_address.dart' show LayerRowAddress;
import '../../../models/track_conte_row.dart'
    show conteSeatOn, conteSeatsHeldBy;
import '../../../models/track_conte_words_row.dart' show trackConteWordsRowId;
import '../../../models/track_frame_range.dart';
import '../../../models/track_projection_row.dart' show projectionRowIdOf;
import '../../../services/command.dart';
import '../../storyboard_layer_policy.dart'
    show
        ConteRowPiece,
        ConteWordsBlock,
        conteRowGlobalFrameOf,
        conteRowOwnFrameAt,
        conteRowPieces,
        conteWordsRowHolding;
import '../frame_verbs.dart' show blocksLandAsPicturesOn;

/// The attach group a span trades pictures in (F-330): the base and its
/// SYNCED rows, in the order the rows show them, and the base's cels the
/// span covers ([picturesTradedInAttachGroup]).
typedef AttachTrade = ({List<Layer> group, List<FrameId> baseCels});

/// The pictures a step trades ([BlockMoveDragPreview.picturesMoved]), and
/// where the selection goes with them: onto [rows], over the frames of
/// [span] — the blocks the pictures went to.
typedef PictureTrade = ({
  List<CelPictureMove> moves,
  List<LayerId> rows,
  ({int start, int endExclusive}) span,
});

/// How a cut's [PictureTradeScope] reads the hand and answers on the axis a
/// band is stated in — the storyboard's track, where a conte row is each
/// cut's layer at its seat: [rowOf] the cut's row the hand's row names,
/// [rowShownAs] the row a cut's row is drawn as, [frameShownAt] the frame a
/// cut's frame is drawn at.
typedef TradeAxis = ({
  LayerId? Function(LayerId row) rowOf,
  LayerId Function(LayerId row) rowShownAs,
  int Function(int frame) frameShownAt,
});

/// Whether [block] is a real (non-ghost) block lying WHOLE inside
/// [start, endExclusive) — the one rule every begin uses to decide which
/// rows carry something to move (the cross-layer slide's rule, UI-R18 #1).
bool wholeBlockIn(TimelineDrawingBlock block, int start, int endExclusive) =>
    !block.entry.ghost &&
    block.startIndex >= start &&
    block.endIndexExclusive <= endExclusive;

/// The blocks [row] holds whole inside [span] ([wholeBlockIn]).
List<TimelineDrawingBlock> blocksWholeIn(
  TimelineFrameRangeSelection span,
  Layer row,
) => [
  for (final block in drawingBlocks(row.timeline))
    if (wholeBlockIn(block, span.startIndex, span.endIndexExclusive)) block,
];

/// The display row [hop] rows from [layerId] in [rows] — the walk a row
/// hop takes on screen — or null when it leaves the screen.
Layer? rowWalkedTo(List<Layer> rows, LayerId layerId, int hop) {
  final rowIndex = rows.indexWhere((layer) => layer.id == layerId);
  if (rowIndex == -1) {
    return null;
  }
  final landingIndex = rowIndex + hop;
  if (landingIndex < 0 || landingIndex >= rows.length) {
    return null;
  }
  return rows[landingIndex];
}

/// The row whose SEAT the display row [id] shows among [rows] — itself, or,
/// for a SYNCED attach row, the base whose blocks it shows.
///
/// 🚨F-276 (유저 2026-10-04): 「프레임 블록은 이동가능한곳이라면 어디든
/// 이동가능. 지금 어태치 싱크레이어를 가진 레이어의 블록을 다른 레이어로
/// 이동하는게 불가능한데 가능하도록」. A mirror row holds no block of its own:
/// every block it shows is its base's, shown again. So a move never reads
/// it as a row — the row GRABBED, the row POINTED AT and the rows a span
/// COVERS all read the base, the way a lane row reads its owning layer
/// (`resolveBlockMoveTargetLayer`). Reading it as a row of its own is what
/// made a base's block unmovable the moment its mirror was in the selection
/// or under the hand: the mirror has no seat to land on, and the rigid hop
/// counted it as one.
LayerId seatRowOf(Layer? Function(LayerId id) layerById, LayerId id) =>
    switch (layerById(id)) {
      final layer? when isSyncedAttachedLayer(layer) =>
        layer.attachedToLayerId ?? id,
      _ => id,
    };

/// WHERE A SPAN TRADES PICTURES — ONE cut's rows as it shows them, the span
/// over them in the cut's own frames, and the row and frame the hand
/// grabbed it by: the same-frame hop inside the span's attach group
/// (F-330, [tradedTo]) and the landing on the blocks of a row a synced row
/// stands at either end of (F-546 · I-166, [tradedInLanding]).
///
/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — and
/// I-73-cross-cut-sweep ② (12-01): 「다른컷간 블록 선택범위작동하게 … 싹 다」.
/// A timeline span is its cut's; a storyboard band over the track's conte
/// is each cut's it reaches ([TradeAxis]), and each asks its cut here — the
/// timeline's very trades. ↩️They were the drag's own, asked of the active
/// cut alone, and the conte's band reached none of them once it went onto
/// the track.
class PictureTradeScope {
  PictureTradeScope({
    required List<Layer> rows,
    required this.span,
    required this.grabbedRow,
    required this.grabbedFrame,
    required bool Function(Layer row) movesBlocks,
    required Command? Function(List<CelPictureMove> moves) write,
    this.axis,
  }) : _rows = rows,
       _movesBlocks = movesBlocks,
       _write = write {
    attachTrade = _attachTradeOf();
  }

  /// The cut's rows as it shows them, in the order it shows them
  /// ([sectionedLayerOrder]).
  final List<Layer> _rows;

  /// The span, in the cut's own frames, over the cut's rows.
  final TimelineFrameRangeSelection span;

  /// The cut's row the hand went down on — null for a caller that has no
  /// pointer, which holds the span by its anchor.
  final LayerId? grabbedRow;

  /// The frame the hand went down on, in the cut's own frames ([blockHeldAt],
  /// H111).
  final int? grabbedFrame;

  /// Whether a block move takes [row]'s blocks — as a source or a landing.
  final bool Function(Layer row) _movesBlocks;

  /// The command that hangs [moves]' pictures — null where they are no
  /// trade, and while no picture can be written yet.
  final Command? Function(List<CelPictureMove> moves) _write;

  /// How the hand is read and the trade drawn where the span is a band's
  /// piece on another axis; null on the cut's own.
  final TradeAxis? axis;

  /// The attach group the span trades pictures in on the same frames
  /// (F-330), or null when its rows are not one group's.
  late final AttachTrade? attachTrade;

  Layer? _layerById(LayerId id) => _rows.byId(id);

  bool _showsAFile(LayerId row) => _layerById(row)?.mediaReference != null;

  /// Whether [row] is one of the cut's rows.
  bool holds(LayerId row) => _layerById(row) != null;

  /// The command that lands [moves]: this cut's of a trade, or every cut's a
  /// band reaches — they are written by one door ([tradesTogether]).
  Command? write(List<CelPictureMove> moves) => _write(moves);

  /// Whether a row of the span gives pictures to a trade
  /// ([_rowsGivingPictures]).
  bool get givesPictures => _rowsGivingPictures().isNotEmpty;

  /// The row a step's row hop is measured FROM: the row grabbed, read as
  /// its seat ([seatRowOf]), or the span's anchor.
  LayerId get hopOrigin => switch (grabbedRow) {
    final row? => seatRowOf(_layerById, row),
    null => span.layerId,
  };

  /// [span]'s [AttachTrade] — null when its rows are not all of one attach
  /// group, or it covers no whole block of the base. Every row of the group
  /// shows the base's blocks, so the span covers the same ones on each.
  AttachTrade? _attachTradeOf() {
    final seats = {
      for (final id in span.spanLayerIds) seatRowOf(_layerById, id),
    };
    final base = seats.length == 1 ? _layerById(seats.single) : null;
    if (base == null) {
      return null;
    }
    final group = [
      for (final layer in _rows)
        if (layer.id == base.id ||
            (isSyncedAttachedLayer(layer) &&
                layer.attachedToLayerId == base.id))
          layer,
    ];
    final baseCels = [
      for (final block in blocksWholeIn(span, base)) block.frameId,
    ];
    return group.length < 2 || baseCels.isEmpty
        ? null
        : (group: group, baseCels: baseCels);
  }

  /// The trade a step [frameDelta] frames along makes with the hand on
  /// [pointedAt]: on the same frames the group's ([tradedTo]), else the
  /// landing's ([tradedInLanding]). Null where it trades nothing, or with a
  /// row that shows a file.
  ///
  /// 🗣️유저 2026-09-11: 「이미지 · 참조 레이어의 프레임 영역 → 받지
  /// 않는다」, and F-593's 「not a row whose picture is a file's」: dragged
  /// there, as pasted there. ↩️A cel row that shows one traded: a movie has
  /// no pixels of its own, so the drawing that came to its row was under it
  /// unseen, an empty cel where it had been — and gone for good once the
  /// movie was made cels (2027-01-01).
  PictureTrade? traded(int frameDelta, LayerId? pointedAt) {
    final row = pointedAt == null
        ? null
        : axis == null
        ? pointedAt
        : axis!.rowOf(pointedAt);
    final trade =
        (frameDelta == 0 ? tradedTo(row) : null) ??
        tradedInLanding(frameDelta, row);
    if (trade != null &&
        trade.moves.any(
          (move) => _showsAFile(move.fromRow) || _showsAFile(move.toRow),
        )) {
      return null;
    }
    final shownOn = axis;
    return trade == null || shownOn == null
        ? trade
        : (
            moves: trade.moves,
            rows: [for (final row in trade.rows) shownOn.rowShownAs(row)],
            span: (
              start: shownOn.frameShownAt(trade.span.start),
              endExclusive: shownOn.frameShownAt(trade.span.endExclusive),
            ),
          );
  }

  /// The pictures a step on the same frames trades with the hand on
  /// [pointedAt] (F-330): the span's rows carried as many rows of its attach
  /// group as the hand is from the row it grabbed ([attachTrade]). Null
  /// when the span holds no group, the hand is on the row it
  /// grabbed or on none of the group, or the carry trades nothing
  /// ([picturesTradedInAttachGroup]).
  PictureTrade? tradedTo(LayerId? pointedAt) {
    final trade = attachTrade;
    if (trade == null || pointedAt == null) {
      return null;
    }
    final hop = layerIndexDelta(
      trade.group,
      grabbedRow ?? span.layerId,
      pointedAt,
    );
    if (hop == null || hop == 0) {
      return null;
    }
    final moves = picturesTradedInAttachGroup(
      group: trade.group,
      sources: span.spanLayerIds,
      rowDelta: hop,
      baseCels: trade.baseCels,
    );
    if (moves == null) {
      return null;
    }
    final group = [for (final row in trade.group) row.id];
    return (
      moves: moves,
      rows: [
        for (final row in span.spanLayerIds) group[group.indexOf(row) + hop],
      ],
      // A hop on the same frames: the rows' blocks are the ones it left.
      span: (start: span.startIndex, endExclusive: span.endIndexExclusive),
    );
  }

  /// The pictures a step [frameDelta] frames along trades with the hand on
  /// [pointedAt] where a SYNCED row stands on either end of every hop: its
  /// blocks are its base's, so none of them can go, and each row of the span
  /// trades with the blocks it lands on ([picturesTradedInBlocks], F-546).
  ///
  /// Null where a row of the span would land as a move, or where no block
  /// stands at the landing: the step is a move then. ⚠️Mine: the span's rows
  /// land together or not at all as a trade — a block leaving a row and a
  /// picture staying on it want the same frames. A landing that gives a cel
  /// twice cannot be written, and the drag holds ([everyCelGivesOnce]).
  ///
  /// 🗣️I-166 (유저 2026-11-07): 「어태치 싱크행의 블록의 세로 행이동이
  /// 그림교체로 작동하는것처럼 좌우이동도 그림교체로 작동하게」 — for a span
  /// whose pictures come from synced rows alone, the row the hand grabbed is
  /// a landing too: slid along it, its blocks trade with the blocks they
  /// land on, as onto any other row. ↩️It was no landing, and such a span
  /// slid along its own row moved nothing and said to edit the owner. A span
  /// with blocks of its own still slides them along the row it was grabbed
  /// by, a mirror of theirs included (F-546's ⛔slid along by its own mirror).
  PictureTrade? tradedInLanding(int frameDelta, LayerId? pointedAt) {
    if (pointedAt == null) {
      return null;
    }
    final sources = _rowsGivingPictures();
    if (pointedAt == grabbedRow &&
        sources.any((row) => !isSyncedAttachedLayer(row))) {
      return null;
    }
    final hop = layerIndexDelta(
      _rows,
      sources.any((row) => row.id == grabbedRow) ? grabbedRow! : hopOrigin,
      pointedAt,
    );
    final hops = hop == null ? null : _tradingHops(sources, hop);
    if (hops == null) {
      return null;
    }
    final trades = [
      for (final (:row, :landing) in hops)
        ?_tradedOn(landing, from: row, frameDelta: frameDelta),
    ];
    final moves = [for (final trade in trades) ...trade.moves];
    return moves.isEmpty
        ? null
        : (
            moves: moves,
            rows: [for (final (:landing, row: _) in hops) landing.id],
            // The selection stands on the blocks the pictures went to,
            // every row's. ↩️It rode the hand, frame for frame — which
            // stood it across two blocks once a step short of a block's
            // length traded (H111).
            span: (
              start: trades.map((trade) => trade.start).reduce(math.min),
              endExclusive: trades
                  .map((trade) => trade.endExclusive)
                  .reduce(math.max),
            ),
          );
  }

  /// Where each of [sources] lands [hop] rows on — null where one lands as
  /// no trade ([_tradesPictures]).
  List<({Layer row, Layer landing})>? _tradingHops(
    List<Layer> sources,
    int hop,
  ) {
    final hops = <({Layer row, Layer landing})>[];
    for (final row in sources) {
      final landing = rowWalkedTo(_rows, row.id, hop);
      if (landing == null || !_tradesPictures(row, landing)) {
        return null;
      }
      hops.add((row: row, landing: landing));
    }
    return hops;
  }

  /// What the blocks of the span on [from] trade on [landing], the hand
  /// [frameDelta] frames along: the block it holds goes to the block it has
  /// come to stand on ([picturesTradedInBlocks], H111). Null where none
  /// trades.
  ({List<CelPictureMove> moves, int start, int endExclusive})? _tradedOn(
    Layer landing, {
    required Layer from,
    required int frameDelta,
  }) {
    final blocks = blocksWholeIn(span, from);
    final (:held, :at) = blockHeldAt(blocks, grabbedFrame);
    return picturesTradedInBlocks(
      from: from.id,
      cels: [for (final block in blocks) block.frameId],
      onto: landing,
      hand: (held: held, at: at + frameDelta),
    );
  }

  /// The span's rows that give pictures: those that hold a whole block of
  /// it — its rows of their own, or its mirrors where it has none
  /// (`FrameRangeMoveDrag._singleRowOf`).
  List<Layer> _rowsGivingPictures() {
    final rows = [for (final id in span.spanLayerIds) ?_layerById(id)];
    final own = [
      for (final row in rows)
        if (!isSyncedAttachedLayer(row)) row,
    ];
    return [
      for (final row in own.isEmpty ? rows : own)
        if (blocksWholeIn(span, row).isNotEmpty) row,
    ];
  }

  /// Whether a hop from [source] onto [landing] is a trade: a row blocks
  /// land on as pictures ([blocksLandAsPicturesOn]) on one end at least,
  /// and on the other a row a block move would take.
  ///
  /// 🗣️F-593-Q1 (유저 2026-11-15, 「(가) 맞바꾼다 — 싱크행과 같게」): a
  /// picture row holding its picture is such a row, as it is to a paste.
  /// ↩️A synced row was the only one, and a block dragged onto a picture
  /// row moved nothing: its block is pinned.
  bool _tradesPictures(Layer source, Layer landing) {
    final own = [
      for (final row in [source, landing])
        if (!blocksLandAsPicturesOn(row)) row,
    ];
    return own.length < 2 && own.every(_movesBlocks);
  }
}

/// [trades] — each cut's of one step — as ONE: every cut's moves, the rows
/// and frames they all went to. Null where none.
PictureTrade? tradesTogether(List<PictureTrade> trades) => trades.isEmpty
    ? null
    : (
        moves: [for (final trade in trades) ...trade.moves],
        rows: [
          ...{for (final trade in trades) ...trade.rows},
        ],
        span: (
          start: trades.map((trade) => trade.span.start).reduce(math.min),
          endExclusive: trades
              .map((trade) => trade.span.endExclusive)
              .reduce(math.max),
        ),
      );

/// The trades of [live]'s rows of its track's conte ([PictureTradeScope]):
/// each cut's of [entries] the band reaches, over its conte group as the
/// panels draw it ([conteGroupOf]) — the band's seats its span's rows, its
/// frames there the span's — with the hand on the track's row [grab] at
/// the track's frame there read as that cut's row and own frame
/// ([TradeAxis]). [write] hangs their pictures. None where the band holds
/// no conte row.
///
/// 🗣️H75 (유저 2026-11-24): 「콘티레이어도 동일하게 싱크어태치랑 블록
/// 그림교체라던가 가능하게. 제발 이런거 별개규칙 만들지않고 통일」 — the
/// panels' band, on the track since I-73-cross-cut-sweep ②, trades in each
/// cut what the cut's own span trades there.
List<PictureTradeScope> conteTradeScopes(
  TrackFrameRangeSelection live, {
  required List<StoryboardTimelineLayoutEntry> entries,
  required ({LayerId? row, int? frame}) grab,
  required Command? Function(List<CelPictureMove> moves) write,
}) {
  final seats = conteSeatsHeldBy(live);
  return [
    if (seats.isNotEmpty)
      for (final piece in conteRowPieces(
        entries,
        seat: 0,
        start: live.startFrame,
        endExclusive: live.endFrameExclusive,
      ))
        ?_conteTradeScope(
          piece,
          (live: live, seats: seats),
          grab: grab,
          write: write,
        ),
  ];
}

/// The trade of [live]'s words row, over [blocks], its track's: the words
/// change panels as a synced row's pictures change blocks
/// ([conteWordsRowHolding]), on the track's own frames. Null where the band
/// did not sweep the row.
///
/// 🗣️유저 2026-12-14 (card the-memo-row-takes-selection-range-verbs):
/// 「나중엔 메모행도 선택범위관련 동작 작동하게하고싶음」.
PictureTradeScope? conteWordsTradeScope(
  TrackFrameRangeSelection live, {
  required List<ConteWordsBlock> blocks,
  required ({LayerId? row, int? frame}) grab,
  required Command? Function(List<CelPictureMove> moves) write,
}) {
  final row = trackConteWordsRowId(live.trackId);
  return live.coversRow(LayerRowAddress(row))
      ? PictureTradeScope(
          rows: [conteWordsRowHolding(blocks, trackId: live.trackId)],
          span: TimelineFrameRangeSelection(
            layerId: row,
            startIndex: live.startFrame,
            endIndexExclusive: live.endFrameExclusive,
          ),
          grabbedRow: grab.row,
          grabbedFrame: grab.frame,
          movesBlocks: (_) => false,
          write: write,
        )
      : null;
}

/// [piece]'s cut's [PictureTradeScope] of the band [live] over its conte
/// [seats] — null where the cut holds no row at them.
PictureTradeScope? _conteTradeScope(
  ConteRowPiece piece,
  ({TrackFrameRangeSelection live, List<int> seats}) band, {
  required ({LayerId? row, int? frame}) grab,
  required Command? Function(List<CelPictureMove> moves) write,
}) {
  final (:live, :seats) = band;
  final (:entry, layer: _, :start, :endExclusive) = piece;
  final cut = entry.cut;
  final group = conteGroupOf(cut);
  LayerId? rowOf(LayerId id) => switch (conteSeatOn(live.trackId, id)) {
    final seat? => conteRowAtSeatOf(group, seat)?.id,
    null => null,
  };
  final held = [for (final seat in seats) ?conteRowAtSeatOf(group, seat)?.id];
  if (held.isEmpty) {
    return null;
  }
  final anchor = switch (live.anchorRow.blockLayerId) {
    final id? => rowOf(id),
    null => null,
  };
  return PictureTradeScope(
    rows: [
      for (final (seat: _, :row) in group) attachedRowAsShown(row, cut.layers),
    ],
    span: TimelineFrameRangeSelection(
      layerId: anchor ?? held.first,
      startIndex: start,
      endIndexExclusive: endExclusive,
      layerIds: held,
    ),
    grabbedRow: switch (grab.row) {
      final row? => rowOf(row),
      null => null,
    },
    // The frame on the cut's own axis, past its ends where the hand went
    // down in another cut.
    grabbedFrame: switch (grab.frame) {
      final frame? =>
        conteRowOwnFrameAt(entry, entry.startFrame) + frame - entry.startFrame,
      null => null,
    },
    movesBlocks: layerBlocksMove,
    write: write,
    axis: (
      rowOf: rowOf,
      rowShownAs: (row) => projectionRowIdOf(live.trackId, cut, row) ?? row,
      frameShownAt: (own) => conteRowGlobalFrameOf(entry, own),
    ),
  );
}
