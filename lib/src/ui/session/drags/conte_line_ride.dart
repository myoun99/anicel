import '../../../models/attached_layer_resolve.dart' show isSyncedAttachedLayer;
import '../../../models/block_row_swap.dart';
import '../../../models/cel_bank_lanes.dart';
import '../../../models/cel_rekey.dart' show CelCutCrossing;
import '../../../models/conte_group.dart' show conteRowAtSeat, conteSeatsOf;
import '../../../models/conte_line_move.dart';
import '../../../models/conte_track_lines.dart';
import '../../../models/cut_id.dart';
import '../../../models/drawing_block_move.dart';
import '../../../models/frame_id.dart';
import '../../../models/layer.dart';
import '../../../models/layer_id.dart';
import '../../../models/multi_row_range_move.dart' show planMultiRowRangeMove;
import '../../../models/storyboard_timeline_layout.dart';
import '../../../models/timeline_coverage.dart' show drawingBlocks;
import '../../../models/timeline_exposure.dart';
import '../../../models/timeline_repeat.dart'
    show ghostFreeTimeline, rederiveRunBehaviors;
import '../../../models/track_conte_row.dart'
    show
        conteRowSeatOf,
        conteSeatOn,
        conteSeatsHeldBy,
        trackConteRowId,
        trackConteRowOf;
import '../../../models/track_frame_axis.dart';
import '../../../models/track_frame_range.dart';
import '../../../models/track_id.dart';
import '../../../models/track_transitions.dart' show cutDrawnFrameCount;
import '../../../services/project_lookup.dart' show celBankLanesOf;
import '../../storyboard_layer_policy.dart'
    show
        ConteRowPiece,
        conteRowGlobalFrameOf,
        conteRowPieces,
        cutFloorIn,
        minimumCutDurationFor;
import '../../timeline/timeline_drag_preview.dart';
import '../session_roles.dart';

/// One step of a [ConteLineRide]: the rows it leaves — the conte's, the
/// free rows' the band holds, and the synced rows riding the conte that
/// carry cels — the cuts it lays again, the cels it carries into other
/// cuts' rows, and how far the run went on the track.
typedef ConteLineStep = ({
  List<({Layer before, Layer after})> rows,
  Map<CutId, ({int before, int after})> lengths,
  List<CelCutCrossing> crossings,
  int went,
});

/// The conte's share of a step: the step, how far its run went on the
/// track, and where the run landed.
typedef _ConteShare = ({ConteLineStep step, int went, ConteLinePiece landed});

/// The free rows' share of a step: the frames each went on the track, and
/// the rows they leave.
typedef _FreeShare = ({List<int> wents, ConteLinesLaid? laid});

/// A free row of the band: its seat, its line ([ConteTrackLines.rowAt]),
/// the band's frames on it and where the first block it holds starts, on
/// the line.
typedef _FreeLine = ({
  int seat,
  Layer line,
  int start,
  int endExclusive,
  int groupStart,
});

/// THE TRACK'S CONTE ROWS ON A MOVE OF THE TRACK'S BAND
/// (I-73-cross-cut-sweep ②).
///
/// 🗣️유저 2026-12-01: 「다른컷끼리 콘티행 드래그로 블록 이동한다던가 싹 다」 ·
/// Q1 (12-02 → a): 「블록이 옮겨 가고 컷 길이가 따라간다」. Each row of the
/// band is its seat's line ([ConteTrackLines]) and moves as a row does:
///
/// - the conte's panels as ONE row's blocks ([planConteLineMove]) — through
///   one cut as that cut's row alone takes them, and on into the next, the
///   cuts' lengths following; the synced rows riding it take their cels
///   along ([conteRidersCarried]), Q2 refusing where a cut has no such row;
/// - a free row's blocks along its line ([planDrawingRangeMove]), into the
///   next cut's row at its seat where they pass its first frame;
/// - one row's blocks carried onto another seat ([hop]) land on that
///   seat's line, trading with what they land on, as on the timeline —
///   and several rows' carried together, as the timeline carries a span of
///   several rows.
///
/// 🗣️Q4 (12-02 → a): 「함께 넘어간다 — 패널 위 제자리 그대로」 — a band
/// holding the conte with a free row, moved so the cuts' lengths change,
/// carries the free row's blocks the frames the conte's run goes, onto the
/// rows at their seats of the cut the run joins ([ConteTrackLines.carried]);
/// Q2 where that cut has none. ↩️Until then such a band moved only where
/// the cuts kept their lengths (⚖️mine, 12-02 02:08).
///
/// 🗣️F-650-Q1 (유저 2026-12-05 → selected): 「잡은 것만 넘어가고, 받는
/// 쪽은 밀려난다」 — the rows riding the conte tile their cuts (F-650): the
/// blocks of the cut the run joins move on the frames it opens, each over
/// its panel ([ConteLineRoom]); the free blocks the band does not hold keep
/// their cuts' own frames, and a move that would leave one past its cut's
/// end is none ([_keepsWhatLivesInside]) — a slide along a row stops at its
/// line's end ([_freeSlide]). ⚖️Mine (12-02, card
/// I-73-cross-cut-sweep): a block so carried that would still land on a
/// cell that stays is no step — the band stops, as a row's blocks stop at
/// a neighbour.
///
/// It is the conte rows' part of a band move — one subject beside the S
/// rows' blocks, the lanes and the transition row, going the frames the
/// group goes.
class ConteLineRide {
  ConteLineRide._({
    required ProjectAccess project,
    required List<StoryboardTimelineLayoutEntry> entries,
    required ConteTrackLines lines,
    required ({List<ConteLineCut> line, List<ConteLinePiece> band,
        int runStart})?
    conte,
    required List<_FreeLine> free,
    required TrackId trackId,
    required Set<int> seats,
    required int? grabSeat,
    required int grabFrame,
    required bool held,
  }) : _project = project,
       _entries = entries,
       _lines = lines,
       _conte = conte,
       _free = free,
       _trackId = trackId,
       _seats = seats,
       _grabSeat = grabSeat,
       _grabFrame = grabFrame,
       _held = held;

  /// The ride of [live] on its track's [axis], the hand down on the track's
  /// row and frame [grab] — null where the band holds no whole block of the
  /// track's conte rows.
  static ConteLineRide? of(
    TrackFrameRangeSelection live, {
    required ProjectAccess project,
    required TrackFrameAxis axis,
    required ({LayerId? row, int? frame}) grab,
  }) {
    final seats = {...conteSeatsHeldBy(live)};
    if (seats.isEmpty) {
      return null;
    }
    final entries = [
      for (final entry in axis.entries)
        if (conteRowAtSeat(entry.cut, 0) != null) entry,
    ];
    final lines = ConteTrackLines.of(live.trackId, [
      for (final entry in entries)
        (cut: entry.cut, length: entry.endFrame - entry.startFrame),
    ]);
    final conte = seats.contains(0) ? _conteOf(entries, live) : null;
    final free = [
      for (final seat in seats)
        if (seat != 0)
          ?_freeLineOf(entries, lines, live, seat),
    ];
    if (conte == null && free.isEmpty) {
      return null;
    }
    return ConteLineRide._(
      project: project,
      entries: entries,
      lines: lines,
      conte: conte,
      free: free,
      trackId: live.trackId,
      seats: seats,
      grabSeat:
          switch (grab.row) {
            final row? => conteSeatOn(live.trackId, row),
            null => null,
          } ??
          conteRowSeatOf(live.anchorRow),
      grabFrame: grab.frame ?? conte?.runStart ?? live.startFrame,
      held: grab.row != null && grab.frame != null,
    );
  }

  final ProjectAccess _project;

  /// The track's cuts that hold a conte, in track order, as they lay when
  /// the hand went down — and their conte rows read as lines.
  final List<StoryboardTimelineLayoutEntry> _entries;
  final ConteTrackLines _lines;

  final ({List<ConteLineCut> line, List<ConteLinePiece> band, int runStart})?
  _conte;
  final List<_FreeLine> _free;

  /// The track, and the seats of its conte the band spans.
  final TrackId _trackId;
  final Set<int> _seats;

  /// Where the hand went down on the track.
  final int _grabFrame;

  /// Whether a hand went down there on a row of this track's conte — else
  /// the ride goes with the row it did go down on, or goes as it is asked.
  final bool _held;

  /// The seat the hand went down on — the band's anchor's where it named
  /// none.
  final int? _grabSeat;

  /// The seat a band of ONE row stands on.
  int? get _onlySeat => _seats.length == 1 ? _seats.single : null;

  /// The seat a [hop] counts its rows from: a band of one's, else the one
  /// the hand went down on — as a span's hop counts from the row grabbed.
  int? get _hopSeat => _onlySeat ?? _grabSeat;

  /// Whether [target] is a row a [hop] takes the band's blocks onto:
  /// another of the track's conte rows than the one it counts from.
  bool carriesTo(LayerId target) {
    final from = _hopSeat;
    final to = trackConteRowOf(target);
    return from != null &&
        to != null &&
        to.trackId == _trackId &&
        to.seat != from;
  }

  /// The seat of the row the hand moves: the free row it went down on, else
  /// the conte's — a row that shows the conte's blocks holds none of its
  /// own. Null where the hand is on none of the band's.
  int? get _heldSeat => !_held
      ? null
      : _free.any((free) => free.seat == _grabSeat)
      ? _grabSeat
      : _conte == null
      ? null
      : 0;

  /// How far the row the hand is on goes on the track with the hand [hand]
  /// frames from where it went down — what the rows beside it go with it.
  /// Null where the hand is on none of the band's rows.
  int? goesUnder(int hand) {
    final seat = _heldSeat;
    if (seat == null) {
      return null;
    }
    final lineDelta = _lineDelta(hand);
    return (seat == 0
            ? _conteMove(lineDelta, held: true)?.went
            : _freeSlid(
                _free.firstWhere((free) => free.seat == seat),
                lineDelta,
                held: true,
              )?.went) ??
        0;
  }

  /// How far the band's rows go together when the group goes [delta] frames
  /// along the track, the hand [hand] frames from where it went down: that
  /// far where every row goes there, else as far as the row that goes least
  /// — zero where one stays, or refuses.
  int reach(int delta, {required int hand}) {
    final wents = _wents(delta, hand);
    if (wents == null) {
      return 0;
    }
    var reach = delta;
    for (final went in wents) {
      if (went.abs() < reach.abs()) {
        reach = went;
      }
    }
    return reach;
  }

  /// The frames each row of the band goes on the track when asked for
  /// [delta]; null where one refuses.
  List<int>? _wents(int delta, int hand) {
    final shares = _shares(delta, hand);
    return shares == null
        ? null
        : [?shares.conte?.went, ...shares.free.wents];
  }

  /// The conte's and the free rows' shares of the step [delta] frames along
  /// the track; null where one refuses.
  ///
  /// The conte's is what the hand itself makes of it where that goes as
  /// far: it keeps the hand's say in which of two cuts the run joins
  /// ([planConteLineMove]).
  ({_ConteShare? conte, _FreeShare free})? _shares(int delta, int hand) {
    _ConteShare? conte;
    if (_conte != null) {
      conte = _conteMove(_lineDelta(hand), held: _heldSeat == 0);
      if (conte?.went != delta) {
        conte = _conteMove(_lineDelta(delta), held: false);
      }
      if (conte == null) {
        return null;
      }
    }
    final free = _freeShare(conte, _lineDelta(delta));
    if (free == null) {
      return null;
    }
    final landed = <LayerId, Layer>{
      for (final row in [...?conte?.step.rows]) row.after.id: row.after,
      for (final row in [...?free.laid?.rows]) row.after.id: row.after,
    };
    return _keepsWhatLivesInside(conte?.step.lengths ?? const {}, landed)
        ? (conte: conte, free: free)
        : null;
  }

  /// The free rows' share of a step [lineDelta] frames of the line along,
  /// beside the conte's [conte]: each slid along its line, or — where the
  /// conte's step changes cuts' lengths — carried with its run (Q4,
  /// [_carriedWith]) into the room it opens in the cut it joins
  /// ([_roomOpened], F-650-Q1). Null where one refuses.
  _FreeShare? _freeShare(_ConteShare? conte, int lineDelta) {
    if (_free.isEmpty) {
      return (wents: const [], laid: null);
    }
    if (conte != null && conte.step.lengths.isNotEmpty) {
      final laid = _lines.carried({
        for (final free in _free) free.seat: _carriedWith(free, conte.landed),
      }, room: _roomOpened(conte));
      return laid == null ? null : (wents: [conte.went], laid: laid);
    }
    final wents = <int>[];
    final afters = <int, Layer>{};
    for (final free in _free) {
      final slid = _freeSlid(free, lineDelta, held: false);
      if (slid == null) {
        return null;
      }
      wents.add(slid.went);
      afters[free.seat] = slid.after;
    }
    final laid = _lines.laidBack(afters);
    return laid == null ? null : (wents: wents, laid: laid);
  }

  /// [free]'s blocks as [ConteTrackLines.carried] takes them with the
  /// conte's run landed at [landed]: each onto the cut the run joins, as
  /// many of the track's frames from the run's first panel as it stood
  /// from it before.
  List<ConteLineCarry> _carriedWith(
    _FreeLine free,
    ConteLinePiece landed,
  ) => [
    for (final block in drawingBlocks(ghostFreeTimeline(free.line)))
      if (block.startIndex >= free.start &&
          block.endIndexExclusive <= free.endExclusive)
        if (_lines.cutFrameAt(block.startIndex)
            case (:final cutId, :final own))
          (
            from: cutId,
            own: own,
            to: landed.cutId,
            ownThere:
                landed.start +
                _trackFrameOf(block.startIndex) -
                _conte!.runStart,
          ),
  ];

  /// The frames [conte]'s run opens in the cut it joins — where it lands,
  /// as long as that cut grows — or null where that cut does not grow.
  ConteLineRoom? _roomOpened(_ConteShare conte) {
    final landed = conte.landed;
    final length = conte.step.lengths[landed.cutId];
    final grown = length == null ? 0 : length.after - length.before;
    return grown <= 0
        ? null
        : (cutId: landed.cutId, at: landed.start, length: grown);
  }

  /// The step the band's rows make [delta] frames along the track, the hand
  /// [hand] frames from where it went down — null where it moves nothing, or where the band's rows
  /// would not all go the same frames: a run where it was, in the cut it
  /// was in, or a move refused (a cut left with no panel, below the frames
  /// its camera's keys need or a division of a row riding its conte, or a
  /// cel another lane of its bank still shows; a synced row's cel with no
  /// row to go to, Q2; a free row's block carried onto a cell that stays,
  /// Q4).
  ConteLineStep? step(int delta, {required int hand}) {
    final shares = _shares(delta, hand);
    if (shares == null) {
      return null;
    }
    final (:conte, :free) = shares;
    final wents = {?conte?.went, ...free.wents};
    if (wents.length > 1) {
      return null;
    }
    return (
      rows: [...?conte?.step.rows, ..._rederivedAll(free.laid?.rows)],
      lengths: conte?.step.lengths ?? const {},
      crossings: [...?conte?.step.crossings, ...?free.laid?.crossings],
      went: wents.firstOrNull ?? 0,
    );
  }

  /// The step the band's rows make carried with the hand onto the seat
  /// [target] — a pseudo row of this track's conte — and [delta] frames
  /// along, and the rows they land on. One row's blocks land on that seat's
  /// line and trade with what they land on, as a block carried off its row
  /// on the timeline does ([planDrawingRangeMove], F-384); several rows go
  /// as many seats as the hand went from the one it went down on, as a
  /// span of several rows does ([_carriedTogether]). Null where [target] is
  /// no seat of the track's conte or the one counted from, or the landing
  /// refuses.
  ({ConteLineStep step, LayerId landedOn, List<LayerId> landedRows})? hop(
    LayerId target,
    int delta,
  ) {
    final from = _hopSeat;
    final to = trackConteRowOf(target);
    if (from == null || to == null || !carriesTo(target)) {
      return null;
    }
    if (_onlySeat == null) {
      return _carriedTogether(from, to.seat, target, delta);
    }
    final source = _lines.rowAt(from);
    final landing = _lines.rowAt(to.seat);
    final range = source == null ? null : _rangeOn(from, source);
    if (source == null || landing == null || range == null) {
      return null;
    }
    final plan = planDrawingRangeMove(
      source: source,
      target: landing,
      rangeStartIndex: range.start,
      rangeEndIndexExclusive: range.endExclusive,
      frameDelta: _lineDelta(delta),
      sourceBank: _bankAt(from),
      landing: LandingSwapsThem(_bankAt(to.seat)),
      conte: _lines.framesAt(to.seat),
      cutsAt: _lines.cutsAt,
    );
    final targetAfter = plan?.targetAfter;
    if (plan == null || targetAfter == null) {
      return null;
    }
    final laid = _lines.laidBack({
      from: plan.sourceAfter,
      to.seat: targetAfter,
    });
    if (laid == null) {
      return null;
    }
    return (
      step: (
        rows: _rederivedAll(laid.rows),
        lengths: const {},
        crossings: laid.crossings,
        went: _trackGone(range.groupStart, plan.destinationStartIndex),
      ),
      landedOn: target,
      landedRows: [target],
    );
  }

  /// 🗣️F-660 (유저 2026-12-08): 「같은 선택상황에서 기준인 콘티행 잡고 위로
  /// 이동하면 콘티행블록만 이동함. 분명 선택범위로 3블록 잡은건데도」 — the
  /// band's rows carried [from] the seat the hand went down on [to] another,
  /// every one as many seats, by the planner a span of several rows is
  /// carried by on the timeline ([planMultiRowRangeMove]): the track's seat
  /// lines its rows, top first as the rail draws them, the blocks they land
  /// on going back to the seats the band left. ↩️A band of more than one
  /// row had no hop: it moved nothing, or — a band of synced rows riding
  /// the conte, its trade refused — the conte's row alone.
  ({ConteLineStep step, LayerId landedOn, List<LayerId> landedRows})?
  _carriedTogether(int from, int to, LayerId target, int delta) {
    // Top first, as the rail draws them.
    final seats = conteSeatsOf([for (final entry in _entries) entry.cut]);
    final lines = [for (final seat in seats) ?_lines.rowAt(seat)];
    final held = [
      for (final seat in _seats)
        if (_lines.rowAt(seat) case final line?) ?_rangeOn(seat, line),
    ];
    final rowDelta = seats.indexOf(to) - seats.indexOf(from);
    if (held.isEmpty || lines.length != seats.length) {
      return null;
    }
    final lineDelta = _lineDelta(delta);
    final plan = planMultiRowRangeMove(
      orderedLayers: lines,
      sourceLayerIds: [
        for (final seat in seats)
          if (_seats.contains(seat)) trackConteRowId(_trackId, seat: seat),
      ],
      rangeStartIndex: held.first.start,
      rangeEndIndexExclusive: held.first.endExclusive,
      frameDelta: lineDelta,
      rowDelta: rowDelta,
      bankOf: (line) => _bankAt(trackConteRowOf(line)!.seat),
      conte: _lines.framesAt(0),
      cutsAt: _lines.cutsAt,
    );
    final laid = plan == null
        ? null
        : _lines.laidBack({
            for (final MapEntry(key: line, value: after)
                in plan.layersAfter.entries)
              trackConteRowOf(line)!.seat: after,
          });
    if (laid == null) {
      return null;
    }
    final groupStart = held
        .map((range) => range.groupStart)
        .reduce((a, b) => a < b ? a : b);
    return (
      step: (
        rows: _rederivedAll(laid.rows),
        lengths: const {},
        crossings: laid.crossings,
        went: _trackGone(groupStart, groupStart + lineDelta),
      ),
      landedOn: target,
      landedRows: [
        for (final (index, seat) in seats.indexed)
          if (_seats.contains(seat))
            trackConteRowId(_trackId, seat: seats[index + rowDelta]),
      ],
    );
  }


  /// The band's frames on [line] — the line of [seat], the one row it
  /// holds — and where the first block it holds there starts.
  ({int start, int endExclusive, int groupStart})? _rangeOn(
    int seat,
    Layer line,
  ) {
    if (seat != 0) {
      final free = _free.where((free) => free.seat == seat).firstOrNull;
      return free == null
          ? null
          : (
              start: free.start,
              endExclusive: free.endExclusive,
              groupStart: free.groupStart,
            );
    }
    final band = _conte?.band;
    return band == null ? null : _heldOn(_lines, line, band);
  }

  /// The bank of [seat]'s line: what its cuts keep off it, and each cut's
  /// linked lanes (F-136).
  CelBankLanes _bankAt(int seat) =>
      _banks[seat] ??= _lines.bankAt(seat, bankOf: _bankOf);

  /// Each seat's bank ([_bankAt]) and each cut's row's ([_bankOf]), as the
  /// hand went down: like the lines, they are the project's, which a hand
  /// writes as it lets go. ↩️Asked at every step, of every cut of the track.
  final Map<int, CelBankLanes> _banks = {};
  final Map<(CutId, LayerId), CelBankLanes> _rowBanks = {};

  CelBankLanes _bankOf(CutId cutId, LayerId layerId) =>
      _rowBanks[(cutId, layerId)] ??= celBankLanesOf(
        _project.repository.requireProject(),
        cutId: cutId,
        layerId: layerId,
      );

  /// [free]'s blocks slid [lineDelta] frames along its line — by the hand on
  /// them where [held] — and how far they went on the track, or null —
  /// stopping where the line ends, as a slide on the timeline stops at its
  /// cut's end: a row riding the conte lives inside its cuts (F-650).
  /// 🧪Unbounded, a block slid past the last cut's end landed there and the
  /// write cut its tail off to the cut — a frame of it gone, where the
  /// timeline's hand kept it whole a frame short.
  ({Layer after, int went})? _freeSlid(
    _FreeLine free,
    int lineDelta, {
    required bool held,
  }) {
    if (lineDelta == 0) {
      return null;
    }
    final plan = planDrawingRangeMove(
      source: free.line,
      target: free.line,
      rangeStartIndex: free.start,
      rangeEndIndexExclusive: free.endExclusive,
      frameDelta: lineDelta,
      sourceBank: _bankAt(free.seat),
      landing: const LandingPushesThem(),
      heldAt: held ? _lines.start + _lineFrameAt(_grabFrame) : null,
      conte: _lines.framesAt(free.seat),
    );
    return plan == null
        ? null
        : (
            after: plan.sourceAfter,
            went: _trackGone(free.groupStart, plan.destinationStartIndex),
          );
  }

  /// The conte's step for [lineDelta] frames of its line — by the hand on it
  /// where [held] — how far its run went on the track, and where it landed.
  _ConteShare? _conteMove(int lineDelta, {required bool held}) {
    final conte = _conte!;
    final plan = planConteLineMove(
      line: conte.line,
      band: conte.band,
      frameDelta: lineDelta,
      heldAt: held ? _lineFrameAt(_grabFrame) : null,
      crossingRefused: _crossingRefused,
    );
    if (plan == null) {
      return null;
    }
    final cuts = {for (final entry in _entries) entry.cut.id: entry.cut};
    final riders = conteRidersCarried(cuts, plan.crossings);
    if (riders == null) {
      return null;
    }
    final before = {
      for (final entry in _entries)
        for (final layer in entry.cut.layers) layer.id: layer,
    };
    final went = _landedOnTheTrack(plan) - conte.runStart;
    return (
      step: (
        rows: [
          for (final MapEntry(key: cutId, value: row) in plan.rows.entries)
            (before: before[row.id]!, after: _rederived(cutId, row)),
          for (final MapEntry(key: id, value: row) in riders.rows.entries)
            (before: before[id]!, after: row),
        ],
        lengths: {
          for (final MapEntry(key: cutId, value: length)
              in plan.lengths.entries)
            cutId: (before: cuts[cutId]!.duration, after: length),
        },
        crossings: [...plan.crossings, ...riders.crossings],
        went: went,
      ),
      went: went,
      landed: plan.landed,
    );
  }

  /// [step] as the hand sees it under the drag: the rows, and the cuts laid
  /// again as the release will lay them ([cutTrimPreviewAsReleased]).
  BlockMoveDragPreview previewOf(ConteLineStep step) {
    final rows = {for (final row in step.rows) row.after.id: row.after};
    return BlockMoveDragPreview(
      previewLayers: rows,
      cuts: step.lengths.isEmpty
          ? null
          : cutTrimPreviewAsReleased(
              _project.repository,
              CutTrimDragPreview(
                previewDurations: {
                  for (final MapEntry(key: cutId, value: length)
                      in step.lengths.entries)
                    cutId: length.after,
                },
                previewLayers: rows,
              ),
            ),
      cutCrossings: step.crossings,
    );
  }

  /// [rows] — laid back into their cuts — each with its run edges derived
  /// for its cut, as every move's row is written.
  List<({Layer before, Layer after})> _rederivedAll(
    List<({CutId cutId, Layer before, Layer after})>? rows,
  ) => [
    for (final row in rows ?? const <({CutId cutId, Layer before, Layer after})>[])
      (before: row.before, after: _rederived(row.cutId, row.after)),
  ];

  /// [row] — a row of [cutId] a move laid again — with its run edges
  /// derived for its cut, as every move's row is written.
  Layer _rederived(CutId cutId, Layer row) => rederiveRunBehaviors(
    row,
    drawnFrameCount:
        cutDrawnFrameCount(_project.repository.requireProject(), cutId) ??
        _project.cutById(cutId)?.duration ??
        0,
  );

  /// The line's frames the hand goes when it goes [delta] of the track's
  /// from where it went down.
  int _lineDelta(int delta) =>
      _lineFrameAt(_grabFrame + delta) - _lineFrameAt(_grabFrame);

  /// Where the frame [frame] of the track lies on the line — the frames of
  /// the cuts end to end, a gap between two read as the end of the one
  /// before it.
  int _lineFrameAt(int frame) {
    var line = 0;
    for (final entry in _entries) {
      final length = entry.endFrame - entry.startFrame;
      if (frame < entry.endFrame) {
        return line + (frame - entry.startFrame).clamp(0, length);
      }
      line += length;
    }
    return line;
  }

  /// The frames of the track a block on the line went from [from] to [to]
  /// — the cuts keeping their lengths.
  int _trackGone(int from, int to) => _trackFrameOf(to) - _trackFrameOf(from);

  int _trackFrameOf(int line) {
    final at = _lines.cutFrameAt(line);
    final entry = at == null
        ? null
        : _entries.where((entry) => entry.cut.id == at.cutId).firstOrNull;
    return at == null || entry == null
        ? line
        : conteRowGlobalFrameOf(entry, at.own);
  }

  /// Where the run [plan] lands starts on the track: its cut moved by every
  /// length the move changed before it.
  int _landedOnTheTrack(ConteLineMovePlan plan) {
    var shift = 0;
    for (final entry in _entries) {
      if (entry.cut.id == plan.landed.cutId) {
        return conteRowGlobalFrameOf(entry, plan.landed.start) + shift;
      }
      final length = plan.lengths[entry.cut.id];
      if (length != null) {
        shift += length - (entry.endFrame - entry.startFrame);
      }
    }
    return _conte!.runStart;
  }

  /// Whether a cel leaving [cutId]'s conte would leave a lane of its bank
  /// still showing it — a linked cut's (F-136), or the row's own once it is
  /// [laneAfter].
  bool _crossingRefused(
    CutId cutId,
    FrameId cel,
    Map<int, TimelineExposure> laneAfter,
  ) {
    final row = _conte!.line
        .where((cut) => cut.cutId == cutId)
        .firstOrNull
        ?.row;
    return row == null ||
        _bankOf(cutId, row.id).exposes(cel, lane: laneAfter);
  }

  /// Whether every cut [lengths] shortens keeps what lives inside it, its
  /// own floor ([minimumCutDurationFor]) — a trim stops there, and a move
  /// that would go past it is none: the frames its camera's keys need
  /// (I-73-camera-row-Q4), and the divisions of the rows riding its conte
  /// as [landed] lays them, or as they stand where the move leaves them
  /// (F-650 — a row riding the conte lives inside its cut, as the conte
  /// does).
  bool _keepsWhatLivesInside(
    Map<CutId, ({int before, int after})> lengths,
    Map<LayerId, Layer> landed,
  ) {
    final project = _project.repository.requireProject();
    for (final entry in _entries) {
      final cut = entry.cut;
      final length = lengths[cut.id]?.after;
      if (length != null &&
          length < cut.duration &&
          length <
              cutFloorIn(
                project,
                cut.copyWith(
                  layers: [
                    for (final layer in cut.layers) landed[layer.id] ?? layer,
                  ],
                ),
                minimumCutDurationFor,
              )) {
        return false;
      }
    }
    return true;
  }
}

/// The conte's share of the band: its cuts' rows, the band's pieces of
/// them, and where its first whole panel starts on the track.
({List<ConteLineCut> line, List<ConteLinePiece> band, int runStart})?
_conteOf(
  List<StoryboardTimelineLayoutEntry> entries,
  TrackFrameRangeSelection live,
) {
  final pieces = conteRowPieces(
    entries,
    seat: 0,
    start: live.startFrame,
    endExclusive: live.endFrameExclusive,
  );
  final runStart = _firstWholePanelStart(pieces);
  if (runStart == null) {
    return null;
  }
  return (
    line: [
      for (final entry in entries)
        (cutId: entry.cut.id, row: conteRowAtSeat(entry.cut, 0)!),
    ],
    band: _linePieces(pieces),
    runStart: runStart,
  );
}

/// [pieces] as the line's cuts' pieces.
List<ConteLinePiece> _linePieces(List<ConteRowPiece> pieces) => [
  for (final piece in pieces)
    (
      cutId: piece.entry.cut.id,
      start: piece.start,
      endExclusive: piece.endExclusive,
    ),
];

/// [band]'s frames on [line] — a line of [lines], [band] its pieces of
/// the line's cuts — and where the first block it holds whole there
/// starts; null where it holds none.
({int start, int endExclusive, int groupStart})? _heldOn(
  ConteTrackLines lines,
  Layer line,
  List<ConteLinePiece> band,
) {
  if (band.isEmpty) {
    return null;
  }
  final start = lines.lineFrameOf(band.first.cutId, band.first.start);
  final end = lines.lineFrameOf(band.last.cutId, band.last.endExclusive);
  if (start == null || end == null) {
    return null;
  }
  final first = drawingBlocks(ghostFreeTimeline(line))
      .where(
        (block) =>
            block.startIndex >= start && block.endIndexExclusive <= end,
      )
      .firstOrNull;
  return first == null
      ? null
      : (start: start, endExclusive: end, groupStart: first.startIndex);
}

/// The free row at [seat] the band holds whole blocks of, on its line —
/// null where it holds none, or where a cut's row there is a synced one:
/// its blocks are its conte's, and go with them.
_FreeLine? _freeLineOf(
  List<StoryboardTimelineLayoutEntry> entries,
  ConteTrackLines lines,
  TrackFrameRangeSelection live,
  int seat,
) {
  final pieces = conteRowPieces(
    entries,
    seat: seat,
    start: live.startFrame,
    endExclusive: live.endFrameExclusive,
  );
  if (pieces.any((piece) => isSyncedAttachedLayer(piece.layer))) {
    return null;
  }
  final line = lines.rowAt(seat);
  final held = line == null
      ? null
      : _heldOn(lines, line, _linePieces(pieces));
  return held == null
      ? null
      : (
          seat: seat,
          line: line!,
          start: held.start,
          endExclusive: held.endExclusive,
          groupStart: held.groupStart,
        );
}

/// Where the first panel [pieces] hold whole starts on the track; null
/// where they hold none.
int? _firstWholePanelStart(List<ConteRowPiece> pieces) {
  for (final piece in pieces) {
    for (final block in drawingBlocks(ghostFreeTimeline(piece.layer))) {
      if (block.startIndex >= piece.start &&
          block.endIndexExclusive <= piece.endExclusive) {
        return conteRowGlobalFrameOf(piece.entry, block.startIndex);
      }
    }
  }
  return null;
}
