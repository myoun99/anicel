import 'dart:collection';
import 'dart:math' as math;

import '../core/collection_equality.dart' show listsMatch;
import '../core/signed_memo.dart';
import '../models/attached_layer_resolve.dart' show attachedRowAsShown;
import '../models/cel_rekey.dart' show CelPictureMove;
import '../models/conte_group.dart';
import '../models/cut.dart';
import '../models/cut_camera.dart' show cameraDrawnFrameFloor;
import '../models/cut_id.dart';
import '../models/frame.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_folder.dart';
import '../models/layer_id.dart';
import '../models/layer_kind.dart';
import '../models/layer_mark.dart';
import '../models/storyboard_coverage.dart';
import '../models/storyboard_timeline_layout.dart';
import '../models/timeline_exposure.dart';
import '../models/timeline_row_address.dart';
import '../models/timeline_splice.dart' show captureTimelineRun;
import '../models/project.dart';
import '../models/track_camera_head.dart' show cameraHeadOf;
import '../models/track_camera_row.dart';
import '../models/track_conte_row.dart';
import '../models/track_conte_words_row.dart';
import '../models/track_id.dart';
import '../models/track_projection_row.dart';
import '../models/track_transitions.dart' show cutDrawnFrameCount;
import '../services/editing/default_cut_helpers.dart' show cameraRowBornName;
import '../services/editing/default_layer_helpers.dart' show conteRowBornName;
import 'timeline/property_lane_model.dart' show folderBandOf;

/// ⚠️Which row is a cut's conte — [storyboardLayerForCut] and its two
/// neighbours — moved inward (`models/conte_group.dart`) so that the
/// commands and the repository ask the same question: `services/` cannot
/// import this file, and each had spelled 「the first storyboard row」 for
/// itself. Re-exported here because this is where the storyboard's layer
/// questions are looked up.
export '../models/conte_group.dart'
    show
        cutAcceptsAnotherStoryboardLayer,
        storyboardLayerForCut,
        storyboardLayersOfCut;

/// THE LAYER A STORYBOARD PROJECTION ROW HAS IN HAND: the layer of [cut]
/// that [row] shows there ([projectedRowOf] — a seat of its conte group, or
/// its camera layer), while it is the layer the timeline stands on
/// ([activeLayerId]).
///
/// A projection row is ONE row over every cut ([trackConteRowId],
/// [trackCameraRowId]), so what it stands on is resolved each time it is
/// asked. Standing there seats the timeline on that layer of the cut the
/// session stands in (`Standing.layerAProjectionStandSeats`), and the verbs
/// that act on the timeline's own row — the frame buttons, the shove, the
/// row's whole span — are this row's for as long as that stays so. Null
/// where [row] is no projection row, where the cut has no layer there,
/// where there is no cut (a gap), and once another layer has been picked in
/// the timeline: that one is the timeline panel's subject, not this row's.
///
/// ↩️`conteLayerInHand` while the conte rows were the only projection rows;
/// the camera row asks the same question (I-73 ④, 「타임라인의 자리 = 카메라
/// 행」).
Layer? projectedLayerInHand({
  required TimelineRowAddress? row,
  required Cut? cut,
  required LayerId? activeLayerId,
}) {
  final layer = cut == null ? null : projectedRowOf(cut, row);
  return layer != null && layer.id == activeLayerId ? layer : null;
}

/// [entry]'s cut's PANELS, under the coverage rule — what the V row's strip
/// paints a picture for, what the conte row under it hangs its edge grips
/// on, and what the wash of the cut you stand on parts around
/// (`storyboardCutWashOn`). A cut with no storyboard row answers with ONE
/// cell over the whole cut, so no reader has an empty case to handle.
///
/// ★One reading, because it had become three: the strip's painter and the
/// row's grips each spelled it out, and the flip was about to be the third
/// (유저 2026-09-24: 「콘티레이어 있으면 콘티레이어 블록기준」). ↩️The flip
/// read it as a list of blocks on the track's axis
/// (`storyboardPanelsOnTrack`) while the V row's flip counted panels; the
/// conte row's flip counts the blocks of [trackConteRowShown] now, as every
/// layer row's does (I-73). ↩️And the strip's painter was handed a map of
/// every cut's, made anew at each step of a drag for the few it draws.
List<StoryboardCoverageCell> storyboardCellsOf(
  StoryboardTimelineLayoutEntry entry,
) => contePanelsOf(entry.cut);

/// THE TRACK'S CONTE ROW AS IT IS DRAWN (I-73, 유저 2026-10-08: 「v행 아래에
/// 콘티행 만들어서 거기서」 · 「콘티행도 동일하게 하고싶으니까」): the cuts'
/// conte layers laid on the TRACK's axis as ONE row of blocks, each cut's
/// panels at the cut's own place, so the storyboard draws them with the
/// timeline's own row painter — a panel's name at its head and its length
/// at its end, the frame block's print, where the cut block's inner bands
/// used to carry them.
///
/// The blocks are the row's stored ones as the coverage rule reads them
/// ([storyboardTimelineFilledToCover], the rewrite the repository itself
/// keeps): tiled over the cut and counted in the CONTE's frames, so a cut
/// an O.L arrives into shows its panels from its own start and not the
/// のりしろ before it (F-227). A cut with no conte layer, and a gap, hold
/// nothing here.
///
/// An ATTACH row of the conte ([seat] other than 0) is laid the same way:
/// each cut's row at that seat as the timeline shows it
/// ([attachedRowAsShown] — a synced row wears its base's blocks), the cells
/// of it that fall inside the conte ([captureTimelineRun], which cuts a
/// block that straddles an end there).
///
/// The row wears its head's name and colour label ([conteHeadRowAt]).
///
/// 🚨ONE ROW FOR ONE LAYING (I-57, 10-14). Made anew on every call, the
/// row was a new layer on every build of the storyboard — a cut crossed
/// under the playhead among them — and the timeline's row painter knows
/// its row by identity: each build repainted the whole film's conte cells
/// and said every one of them again to a screen reader (🔬the largest cost
/// of a crossing's frame on the AMMI OP). So the row is kept on the
/// track's id for what it was last laid from, and handed back while that
/// is the same ([_ConteLaying]): each cut's place and length, and the very
/// rows of its conte group.
///
/// ↩️Kept for the very CUTS ([StoryboardTimelineLayoutEntry.==]) until
/// 11-22: every edit inside a cut makes a new cut, so a lane twirled on
/// the camera row — one flag of a layer no conte row reads — laid the
/// whole film's conte row again, and the row painter painted it again
/// (card a-twirl-repaints-the-film-views-cut-band; 🔬the test VM, three
/// cuts: four twirls, the band four times, an image each).
///
/// And one answer for ONE LIST of them, read off it at every ask after the
/// first: every view of a laying is handed the same list ([layoutOfTrack]),
/// which is never changed. ↩️Each of the four that ask in a step of a drag
/// laid the list out and compared it, cut by cut, to be told the row was
/// kept (a-storyboard-drag-asks-every-cut-at-every-step).
Layer trackConteRowShown(
  TrackId trackId,
  List<StoryboardTimelineLayoutEntry> entries, {
  int seat = 0,
}) => (_conteRowsOf[entries] ??= {})[(trackId, seat)] ??= _conteRowKept(
  trackId,
  [
    for (final entry in entries)
      (
        startFrame: entry.startFrame,
        duration: entry.duration,
        group: conteGroupOf(entry.cut),
      ),
  ],
  seat,
);

/// [trackConteRowShown]'s rows of each list of cuts, held weakly on it.
final Expando<Map<(TrackId, int), Layer>> _conteRowsOf = Expando(
  'the conte rows of a list of cuts',
);

/// The row [laid] lays: the one shown last while it lies as that one did.
Layer _conteRowKept(TrackId trackId, List<_ConteLaying> laid, int seat) =>
    _conteRowsShownAt(
      seat,
    ).resolve(trackId, laid, () => _conteRowLaid(trackId, laid, seat));

/// WHAT A TRACK'S CONTE ROW IS LAID FROM, a cut: where the cut starts on
/// the track, how long it is, and its conte group ([conteGroupOf]).
///
/// 🚨The row's memo is kept by a list of these AND the row is made from
/// that list alone ([_conteRowLaid] takes no cut): what the making reads
/// is what the keeping compares, so a row can not be handed back stale for
/// something the key forgot.
typedef _ConteLaying = ({int startFrame, int duration, List<ConteSeat> group});

/// Whether two layings lay the same row: the same places and lengths, and
/// the very same rows at the same seats.
///
/// The rows by IDENTITY, as every kept row knows its model (a layer's deep
/// `==` walks every frame of it): a row of the group edited is a new
/// layer, and a layer outside the group is not asked.
bool _laidAlike(List<_ConteLaying> kept, List<_ConteLaying> asked) =>
    listsMatch(
      kept,
      asked,
      (a, b) =>
          a.startFrame == b.startFrame &&
          a.duration == b.duration &&
          listsMatch(
            a.group,
            b.group,
            (x, y) => x.seat == y.seat && identical(x.row, y.row),
          ),
    );

/// The conte rows last shown of each track, a memo per seat — each on the
/// track's id, which every version of the track shares, so they go with the
/// project.
///
/// ⚠️By seat in a MAP: a seat is any number — the rows riding below the
/// conte sit at negative ones ([conteGroupOf]), where a list indexed from
/// 0 throws building the rail.
final Map<int, SignedMemo<List<_ConteLaying>, Layer>> _conteRowsShown = {};

SignedMemo<List<_ConteLaying>, Layer> _conteRowsShownAt(int seat) =>
    _conteRowsShown.putIfAbsent(
      seat,
      () => SignedMemo('conte rows shown', same: _laidAlike),
    );

/// [trackConteRowShown] made from [laid].
Layer _conteRowLaid(TrackId trackId, List<_ConteLaying> laid, int seat) {
  // The layer sorts them: they are only gathered here.
  final timeline = <int, TimelineExposure>{};
  final frames = <Frame>[];
  for (final laying in laid) {
    final cells = _conteCellsOf(laying, seat);
    if (cells == null) {
      continue;
    }
    frames.addAll(cells.row.frames);
    for (final MapEntry(key: conteFrame, value: block)
        in cells.blocks.entries) {
      timeline[laying.startFrame + conteFrame] = block;
    }
  }
  final groups = [for (final laying in laid) laying.group];
  return Layer(
    id: trackConteRowId(trackId, seat: seat),
    name: conteRowNameAmong(groups, seat: seat),
    kind: LayerKind.storyboard,
    mark: conteHeadRowAmong(groups, seat)?.mark ?? LayerMark.none,
    frames: frames,
    timeline: timeline,
  );
}

/// The frame of [cut]'s own rows that a track's conte row lays at
/// [fromCutStart] frames past the cut's start on the track — the laying
/// above read back ([_conteCellsOf]: the cut's start is where its conte
/// starts). Null where the cut has no conte.
int? conteOwnFrameAt(Cut cut, int fromCutStart) {
  final base = conteRowAtSeatOf(conteGroupOf(cut), 0);
  return base == null
      ? null
      : storyboardConteStart(base.timeline) + fromCutStart;
}

/// A cut's row at a seat and its blocks counted in the CONTE's frames — 0
/// at the cut's start on the track.
typedef _ConteCells = ({Layer row, Map<int, TimelineExposure> blocks});

/// The cells of a cut's row at [seat] ([_conteCellsReadOff]), read once for
/// a conte group and a length: where the cut stands on the track moves none
/// of them, and a write hands on the group of every cut it left alone.
///
/// ↩️A film's row is laid anew when any cut of it changed, and it read the
/// cells of every cut again (검증/서피스, 2026-12-24: 11–14 of a cut hand's
/// ~230 ms at 1500 cuts, card a-cut-hand-still-walks-every-cut-of-a-long-
/// film).
_ConteCells? _conteCellsOf(_ConteLaying laying, int seat) => _conteCells
    .putIfAbsent(seat, () => SignedMemo("a conte row's cells"))
    .resolve(
      laying.group,
      laying.duration,
      () => _conteCellsReadOff(laying.group, laying.duration, seat),
    );

/// [_conteCellsOf]'s memo for each seat, as [_conteRowsShown] keeps its own.
final Map<int, SignedMemo<int, _ConteCells?>> _conteCells = {};

/// The cells of the row at [seat] of a cut [duration] frames long, read off
/// its conte [group]; null where the cut holds no row there, or nothing of
/// it to show.
_ConteCells? _conteCellsReadOff(
  List<ConteSeat> group,
  int duration,
  int seat,
) {
  // The cut's conte — its group's base ([storyboardLayerForCut]).
  final base = conteRowAtSeatOf(group, 0);
  if (base == null) {
    return null;
  }
  final conteStart = storyboardConteStart(base.timeline);
  if (seat == 0) {
    final tiled = storyboardTimelineFilledToCover(
      timeline: base.timeline,
      cutDuration: duration,
      conteStart: conteStart,
    );
    return tiled == null
        ? null
        : (
            row: base,
            blocks: {
              for (final MapEntry(key: ownFrame, value: block)
                  in tiled.entries)
                ownFrame - conteStart: block,
            },
          );
  }
  final row = conteRowAtSeatOf(group, seat);
  if (row == null) {
    return null;
  }
  // The row as the timeline's rows show it: a synced attach row its mirror
  // of the conte, and a 공정 folder its BAND — the union of the rows it
  // files (I-99), the display clone the timeline draws a folder's row with.
  //
  // Both are asked of the GROUP's rows, in the cut's stack order (the
  // group lists them top row first): an attach row's base is the conte,
  // and a folder of the group files only the conte's attach rows
  // ([attachGroupBaseOf]) — every row either reads is in the group.
  //
  // Stack order because both take a stack, and for nothing laid here:
  // the base is found by its id and a band is the UNION of its rows'
  // blocks, so no order of these rows lays another row (🔬11-22: handed
  // top row first, every pin of the row stays green — an equivalent
  // mutant, not a missing pin).
  final layers = [for (final seated in group.reversed) seated.row];
  final shown = row.kind.groupsLayers
      ? folderBandOf(row, layers.subtreeMembersOf(row.id))
      : attachedRowAsShown(row, layers);
  return (
    row: shown,
    blocks: captureTimelineRun(
      timeline: shown.timeline,
      index: conteStart,
      count: duration,
    ).exposures,
  );
}

/// THE TRACK'S CAMERA ROW AS THE WALKS SEE IT (I-73 ④): a row on the
/// track's axis that holds no block — the timeline's camera row keeps keys,
/// not blocks ([LayerKind.hasBlocks]) — so a flip walks it a frame at a
/// time and the flip window draws it empty, as that row's are. It goes by
/// its head's name ([trackCameraRowName]).
Layer trackCameraRowShown(
  TrackId trackId,
  Iterable<Cut> cuts, {
  required CutId? standingIn,
}) => Layer(
  id: trackCameraRowId(trackId),
  name: trackCameraRowName(cuts, standingIn: standingIn),
  kind: LayerKind.camera,
  frames: const [],
);

/// The name a track's camera row goes by wherever it is written — its rail
/// label, the flip window: its head's, the camera layer of the cut
/// [standingIn] when that cut is one of [cuts], and otherwise (a gap,
/// another track's cut) the name the track's cameras wear as one
/// ([cameraHeadOf], I-73-camera-row-Q1) — or, with no camera at all, the
/// name one is born with ([cameraRowBornName]). ONE answer, the lesson
/// [trackConteRowName] learned. ↩️The gap read the program language's word
/// for the kind, so the row's name changed language as the playhead left a
/// cut (F-322: 「멋대로 한글로 콘티라고 하지말것」, of the conte row's).
String trackCameraRowName(Iterable<Cut> cuts, {required CutId? standingIn}) {
  for (final cut in cuts) {
    if (cut.id == standingIn) {
      final camera = cut.layers.cameraLayer;
      if (camera != null) {
        return camera.name;
      }
    }
  }
  return cameraHeadOf(cuts)?.name ?? cameraRowBornName;
}

/// The name a track's conte row goes by wherever it is written — its rail
/// label, the flip window: its head's ([conteHeadRowAt], the first of the
/// cuts that holds a row at [seat]), and the name a conte row is born with
/// while no cut has one ([conteRowBornName]). ↩️That was the program
/// language's word for the kind — 「콘티」 in Korean, until the first panel
/// made a row named Conte: 🗣️F-322 (유저 2026-10-09) 「그냥 통일. 멋대로
/// 한글로 콘티라고 하지말것」.
///
/// ⚠️ONE answer. The rail read the kind's word and the row as drawn an
/// empty name, so a film with no conte layer yet named the row on its rail
/// and left it nameless in the flip window (🧪2026-10-08, before it landed).
String trackConteRowName(Iterable<Cut> cuts, {int seat = 0}) =>
    conteRowNameAmong(cuts.map(conteGroupOf), seat: seat);

/// [trackConteRowName] asked of the cuts' conte groups — the one answer,
/// for the row as drawn, which holds the groups it is laid from and not
/// the cuts ([trackConteRowShown]).
String conteRowNameAmong(Iterable<List<ConteSeat>> groups, {int seat = 0}) =>
    conteHeadRowAmong(groups, seat)?.name ?? conteRowBornName;

/// The frame of [entry]'s cut — in the CUT's own frames, its rows' keys —
/// that the track's frame [globalFrame] shows on a conte row, held inside
/// the cut: the conte begins [storyboardConteStart] frames into its base
/// (F-227), so a track frame counted from the cut's start is that much
/// short of the key it stands on.
///
/// ↩️It took the row as well and read the start off it, which was the cut's
/// conte layer while the row had one seat. An attach row's own first block
/// says nothing of where the conte begins — its BASE's does — so the cut
/// is asked ([storyboardLayerForCut]).
int conteRowOwnFrameAt(StoryboardTimelineLayoutEntry entry, int globalFrame) {
  final last = entry.duration - 1;
  final conteFrame = (globalFrame - entry.startFrame).clamp(
    0,
    last < 0 ? 0 : last,
  );
  return _conteStartOf(entry) + conteFrame;
}

/// Where [ownFrame] of [entry]'s cut stands on the track's axis —
/// [conteRowOwnFrameAt] read the other way.
int conteRowGlobalFrameOf(StoryboardTimelineLayoutEntry entry, int ownFrame) =>
    entry.startFrame + ownFrame - _conteStartOf(entry);

/// [entry]'s cut's own frames [start] to [endExclusive] as they stand on
/// the track's axis, held inside the cut ([conteRowGlobalFrameOf]) — null
/// where the cut shows none of them.
({int start, int endExclusive})? conteRowSpanOnTrack(
  StoryboardTimelineLayoutEntry entry,
  int start,
  int endExclusive,
) {
  final from = math.max(entry.startFrame, conteRowGlobalFrameOf(entry, start));
  final to = math.min(
    entry.endFrame,
    conteRowGlobalFrameOf(entry, endExclusive),
  );
  return to > from ? (start: from, endExclusive: to) : null;
}

int _conteStartOf(StoryboardTimelineLayoutEntry entry) =>
    storyboardConteStart(storyboardLayerForCut(entry.cut)?.timeline);

/// One block of a track's words row (I-219): the conte panel [cellIndex]
/// of [cutId] — a cell of the cut, as the conte sheet and the words'
/// writer count them — over the track's frames [startFrame] to
/// [endFrameExclusive], and the [words] written on it.
typedef ConteWordsBlock = ({
  CutId cutId,
  int cellIndex,
  int startFrame,
  int endFrameExclusive,
  String words,
});

/// The words row's blocks over [entries] — one track's cuts as they lie:
/// every panel of every cut that holds a conte base
/// ([storyboardLayerForCut]), and none of a cut that holds none — there is
/// no panel for words to hang on (🗣️I-219: 「콘티레이어가 존재해야
/// 편집가능해지는 레이어」).
List<ConteWordsBlock> conteWordsBlocksOn(
  Iterable<StoryboardTimelineLayoutEntry> entries,
) => [
  for (final entry in entries)
    if (storyboardLayerForCut(entry.cut) case final base?)
      ..._conteWordsBlocksOf(entry, base),
];

/// [entry]'s cut's panels as the words row lays them: its cells, which
/// count the conte's frames — from the cut's start on the track
/// ([conteRowOwnFrameAt]) — each that holds a block. A cell with none
/// (`frameId`: a cut whose panels are all gone) is no panel the words
/// could hang on, and the sheet refuses words there too; the conte row
/// lays no block there.
List<ConteWordsBlock> _conteWordsBlocksOf(
  StoryboardTimelineLayoutEntry entry,
  Layer base,
) {
  final conteStart = storyboardConteStart(base.timeline);
  return [
    for (final (index, cell) in contePanelsOf(entry.cut).indexed)
      if (cell.frameId != null)
        (
          cutId: entry.cutId,
          cellIndex: index,
          startFrame: entry.startFrame + cell.startIndex,
          endFrameExclusive: entry.startFrame + cell.endIndexExclusive,
          words: storyboardCellWords(
            base.timeline,
            cell,
            conteStart: conteStart,
          ),
        ),
  ];
}

/// [trackId]'s words row as a trade reads a row: [blocks] on the track's
/// frames, a SYNCED attach row of the conte's — its blocks are the conte's,
/// and what each holds is its own ([_conteWordsCelOf]): the words.
Layer conteWordsRowHolding(
  List<ConteWordsBlock> blocks, {
  required TrackId trackId,
}) => Layer(
  id: trackConteWordsRowId(trackId),
  name: '',
  kind: LayerKind.storyboard,
  attachedToLayerId: trackConteRowId(trackId),
  frames: [
    for (final block in blocks)
      Frame(id: _conteWordsCelOf(block), duration: 1),
  ],
  timeline: {
    for (final block in blocks)
      block.startFrame: TimelineExposure.drawing(
        _conteWordsCelOf(block),
        length: block.endFrameExclusive - block.startFrame,
      ),
  },
);

/// The cel [block] is on [conteWordsRowHolding]'s row, named by where it
/// starts there.
FrameId _conteWordsCelOf(ConteWordsBlock block) =>
    FrameId('${block.startFrame}');

/// [blocks] of [trackId]'s words row with the words [moves] trade among
/// them each where it goes — as they stand where no move is that row's.
List<ConteWordsBlock> conteWordsTraded(
  List<ConteWordsBlock> blocks,
  List<CelPictureMove> moves, {
  required TrackId trackId,
}) {
  final row = trackConteWordsRowId(trackId);
  final from = {
    for (final move in moves)
      if (move.toRow == row) move.toCel: move.fromCel,
  };
  if (from.isEmpty) {
    return blocks;
  }
  final words = {
    for (final block in blocks) _conteWordsCelOf(block): block.words,
  };
  return [
    for (final block in blocks)
      (
        cutId: block.cutId,
        cellIndex: block.cellIndex,
        startFrame: block.startFrame,
        endFrameExclusive: block.endFrameExclusive,
        words: words[from[_conteWordsCelOf(block)]] ?? block.words,
      ),
  ];
}

/// The block of [blocks] over the track's [frame]; null in a gap and on a
/// cut that holds no conte.
ConteWordsBlock? conteWordsBlockAt(
  Iterable<ConteWordsBlock> blocks,
  int frame,
) {
  for (final block in blocks) {
    if (frame >= block.startFrame && frame < block.endFrameExclusive) {
      return block;
    }
  }
  return null;
}


/// A conte row of a track's band as one cut holds it: the cut's [entry],
/// its [layer] at the row's seat, and the band's frames on it in that
/// layer's own keys, [start] to [endExclusive].
typedef ConteRowPiece = ({
  StoryboardTimelineLayoutEntry entry,
  Layer layer,
  int start,
  int endExclusive,
});

/// THE CONTE ROW AT [seat] OVER A TRACK'S FRAMES [start] TO
/// [endExclusive], cut by cut (I-73-cross-cut-sweep): each of [entries] —
/// the track's cuts — the frames reach, as it holds the row
/// ([conteRowAtSeat]) and in its own keys ([conteRowOwnFrameAt]). A cut
/// holding no layer at the seat has no piece, and neither has a gap.
///
/// 🗣️유저 2026-12-01: 「다른컷간 블록 선택범위작동하게 … 진짜 일반
/// 어태치행이랑 가까워지도록」 — the conte row is one row on the track, and
/// every cut keeps its own layer of it: what a band over the row holds is
/// asked here, once, by every verb of the band.
List<ConteRowPiece> conteRowPieces(
  Iterable<StoryboardTimelineLayoutEntry> entries, {
  required int seat,
  required int start,
  required int endExclusive,
}) => [
  for (final entry in entries)
    if ((
          first: math.max(start, entry.startFrame),
          last: math.min(endExclusive, entry.endFrame) - 1,
        )
        case (:final first, :final last) when first <= last)
      if (conteRowAtSeat(entry.cut, seat) case final layer?)
        (
          entry: entry,
          layer: layer,
          start: conteRowOwnFrameAt(entry, first),
          endExclusive: conteRowOwnFrameAt(entry, last) + 1,
        ),
];

/// The shortest [cut] may become with its panels standing where they are:
/// no storyboard drawing outside it (user's rule 2026-07-27) — what a panel's
/// own length and a move on the conte's line stop at. ↩️The cut's own end
/// stopped here too; it brings the panels in now ([shortestCutLengthFor]).
///
/// The storyboard row lives INSIDE its cut — that is the whole basis of
/// the conte, where a cell is a panel OF this cut. Everything else keeps
/// the plain one-frame floor.
///
/// This is the invariant's near half. The far half is that the row is born
/// covering the cut, so the two together mean the coverage rule never has
/// a hole to repair.
///
/// The CAMERA lives inside its cut the same way (I-73-camera-row-Q4, 유저
/// 2026-10-09: 「밖엔 애초에 존재못하게하는게 지금구조잖아」): the end pushes
/// the keys it meets in, and stops where they have no frames left
/// ([cameraDrawnFrameFloor]) — counted in the frames the cut is drawn for,
/// [drawnFrameCount], so the のりしろ it owes is no length to trim.
int minimumCutDurationFor(Cut cut, {required int drawnFrameCount}) =>
    math.max(
      minimumCutDurationForStoryboardRows(cut.layers),
      minimumCutDurationForCamera(cut, drawnFrameCount: drawnFrameCount),
    );

/// The shortest the END of [cut] may leave it: a frame to each panel of its
/// conte, or of the row riding it that has the most — an end brought in
/// takes them from the last back ([panelsEndingAt]) — and a frame to each
/// of its camera's keys.
///
/// 🗣️F-756 (유저 2026-12-30): 「패널갯수가 3개면 각각 1코마가 최소한이니까 컷
/// 길이를 최소한으로 … 0+3정도가 된다거나」.
int shortestCutLengthFor(Cut cut, {required int drawnFrameCount}) => [
  1,
  minimumCutDurationForCamera(cut, drawnFrameCount: drawnFrameCount),
  for (final layer in cut.layers)
    if (layer.kind == LayerKind.storyboard)
      layer.timeline.values
          .where((exposure) => exposure.isDrawing && !exposure.ghost)
          .length,
].reduce(math.max);

/// The storyboard half of [minimumCutDurationFor], read off a cut's
/// [layers] — its conte and every row riding it, each a row that lives
/// inside its cut ([layerCoversWithoutGaps], F-650): the furthest of their
/// floors ([minimumCutDurationForStoryboardRow]), 1 where it holds none —
/// each counted from where the CONTE begins: a row riding it may be in
/// hand with its first blocks lifted, and its own first block is no start.
///
/// ↩️It read the conte alone, and the conte's last comma drew the cut in
/// past a division of a row riding it.
int minimumCutDurationForStoryboardRows(Iterable<Layer> layers) {
  final conteStart = storyboardConteStart(
    layers.where(isConteBase).firstOrNull?.timeline,
  );
  return [
    1,
    for (final layer in layers)
      if (layer.kind == LayerKind.storyboard)
        minimumCutDurationForStoryboardRow(layer, conteStart: conteStart),
  ].reduce(math.max);
}

/// The camera's half of [minimumCutDurationFor] alone — what a FRONT edge
/// shrink is bounded by too, where the conte's floor is its first panel's
/// own rather than its last division.
int minimumCutDurationForCamera(Cut cut, {required int drawnFrameCount}) =>
    cameraDrawnFrameFloor(cut.camera, drawnFrameCount: drawnFrameCount) -
    (drawnFrameCount - cut.duration);

/// A cut's floor read in the frames it is drawn for — the whole of
/// [minimumCutDurationFor] or its camera's half alone.
typedef CutFloor = int Function(Cut cut, {required int drawnFrameCount});

/// [floorOf] of [cut] as [project] draws it — the frames its transitions
/// ask with it ([cutDrawnFrameCount]), its own length where no track holds
/// it. What a trim, a conte edit's end and a band that changes the cuts'
/// lengths each stop at.
int cutFloorIn(Project project, Cut cut, CutFloor floorOf) => floorOf(
  cut,
  drawnFrameCount: cutDrawnFrameCount(project, cut.id) ?? cut.duration,
);

/// The same floor, read off the ROW rather than off the cut.
///
/// A drag holds its row's next form in hand and has not written it yet, so
/// asking the cut — which reaches the repository — answers about the row as
/// it was BEFORE the gesture. Mixing that stale floor with a previewed row
/// end is what let a shrink pin the duration ABOVE the row's end and commit
/// the pair out of sync; the same drag then read as flapping, and the next
/// one collapsed the cut onto the row it had already broken.
///
/// Counted in the CONTE's frames: a cut an O.L arrives into keeps its
/// panels after the のりしろ it owes ([storyboardConteStart], F-227), and
/// those frames are its first panel held back, not length to trim — from
/// [conteStart], where the cut's conte begins.
int minimumCutDurationForStoryboardRow(
  Layer row, {
  required int conteStart,
}) {
  var lastDivision = conteStart;
  for (final entry in row.timeline.entries) {
    if (entry.value.isDrawing && !entry.value.ghost) {
      lastDivision = entry.key > lastDivision ? entry.key : lastDivision;
    }
  }
  return lastDivision - conteStart + 1;
}
