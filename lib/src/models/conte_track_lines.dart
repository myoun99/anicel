import 'dart:collection';

import '../core/collection_equality.dart' show mapEquals;
import 'attached_layer_resolve.dart' show isSyncedAttachedLayer;
import 'audio_clip.dart';
import 'block_row_swap.dart' show blocksLandedOn;
import 'cel_bank_lanes.dart';
import 'cel_rekey.dart' show CelCutCarry, CelCutCrossing;
import 'conte_group.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'storyboard_coverage.dart'
    show ConteFrames, storyboardConteStart;
import 'timeline_coverage.dart' show drawingBlocks;
import 'timeline_exposure.dart';
import 'timeline_repeat.dart' show ghostFreeTimeline;
import 'timeline_splice.dart' show shiftTimelineFrom, splitTimelineAt;
import 'track_conte_row.dart' show trackConteRowId;
import 'track_id.dart';

/// One cut of a track's conte lines, as the track lays it: the cut, and
/// how many of the track's frames it spans.
typedef ConteLinesCut = ({Cut cut, int length});

/// The rows an edit of a track's conte lines leaves, cut by cut, and the
/// cels it carried from one cut's row into another's.
typedef ConteLinesLaid = ({
  List<({CutId cutId, Layer before, Layer after})> rows,
  List<CelCutCrossing> crossings,
});

/// A block [ConteTrackLines.carried] moves: the one starting at [own] on
/// the row of the cut [from] at its seat, onto the row of the cut [to] at
/// the same seat, starting at [ownThere] — each in its cut's own frames.
typedef ConteLineCarry = ({CutId from, int own, CutId to, int ownThere});

/// The frames a run of the conte's panels opens in the cut [cutId] it
/// joins: from frame [at] of the cut's own on, the row's blocks move on
/// [length] frames — each staying over the panel it stood on.
typedef ConteLineRoom = ({CutId cutId, int at, int length});

/// A TRACK'S CONTE GROUP READ AS ONE CUT'S (I-73-cross-cut-sweep ②).
///
/// 🗣️유저 2026-12-01: 「다른컷간 블록 선택범위작동하게 … 진짜 일반 어태치행이랑
/// 가까워지도록 하는식 다른컷끼리 콘티행 드래그로 블록 이동한다던가 싹 다」 —
/// each seat of the conte, its cuts' layers there laid end to end, is ONE
/// row ([rowAt]): what a verb of a row asks of a cut's own layer it asks of
/// this one, and [laidBack] lays the answer back into the cuts.
///
/// The line's frames are the cuts' end to end — the gaps between cuts not
/// counted, as the conte's own line reads them ([planConteLineMove]) — in
/// the FIRST cut's own frames: a track of one cut is that cut, frame for
/// frame, so every verb answers it exactly as it answers the cut's rows.
///
/// A cut shows its rows from where its conte begins (after the のりしろ an
/// O.L leaves in front, F-227) for as many frames as it spans. A block a
/// cut holds outside them is data it does not show — only a file's that
/// arrives so: a row riding the conte lives inside its cut (F-650) — and
/// stays where it is; the first cut's in front of the line
/// and the last cut's past its end are on the line, where no other cut
/// stands.
class ConteTrackLines {
  ConteTrackLines._(this._trackId, this._cuts);

  /// The lines of [cuts] — the track's cuts that hold a conte, in track
  /// order — on the track [trackId].
  factory ConteTrackLines.of(TrackId trackId, List<ConteLinesCut> cuts) {
    final laid = <_LineCut>[];
    for (final (:cut, :length) in cuts) {
      final conteStart = storyboardConteStart(
        storyboardLayerForCut(cut)?.timeline,
      );
      laid.add((
        cut: cut,
        length: length,
        conteStart: conteStart,
        lineStart: laid.isEmpty
            ? conteStart
            : laid.last.lineStart + laid.last.length,
      ));
    }
    return ConteTrackLines._(trackId, laid);
  }

  final TrackId _trackId;
  final List<_LineCut> _cuts;

  /// The frame every line starts on: the first cut's conte start.
  int get start => _cuts.isEmpty ? 0 : _cuts.first.lineStart;

  /// The frames the line at [seat] tiles: from the line's [start] to the end
  /// of the last cut holding a row there; null where none does.
  ConteFrames? framesAt(int seat) {
    for (final cut in _cuts.reversed) {
      if (conteRowAtSeat(cut.cut, seat) != null) {
        return (start: start, endExclusive: cut.lineStart + cut.length);
      }
    }
    return null;
  }

  /// Where each cut but the first begins on the line.
  List<int> get cutsAt => [for (final cut in _cuts.skip(1)) cut.lineStart];

  /// Where frame [own] of the cut [cutId]'s rows lies on the line; null
  /// for a cut not on it.
  int? lineFrameOf(CutId cutId, int own) {
    for (final cut in _cuts) {
      if (cut.cut.id == cutId) {
        return cut.lineStart + own - cut.conteStart;
      }
    }
    return null;
  }

  /// The cut whose frames the line's frame [line] is, and that frame in
  /// the cut's own — in front of the line the first cut's, past its end
  /// the last's.
  ({CutId cutId, int own})? cutFrameAt(int line) {
    final cut = _cutAt(line);
    return cut == null
        ? null
        : (cutId: cut.cut.id, own: cut.conteStart + line - cut.lineStart);
  }

  _LineCut? _cutAt(int line) => _cuts.isEmpty ? null : _cuts[_indexAt(line)];

  /// The index of the cut [_cutAt] answers; never asked of no cuts.
  int _indexAt(int line) {
    for (final (index, cut) in _cuts.indexed) {
      if (line < cut.lineStart + cut.length) {
        return index;
      }
    }
    return _cuts.length - 1;
  }

  Layer? _rowAt(_Place place) =>
      conteRowAtSeat(_cuts[place.cut].cut, place.seat);

  /// Whether [cut]'s own key [own] stands on the line.
  bool _onTheLine(_LineCut cut, int own) =>
      (cut.cut.id == _cuts.first.cut.id || own >= cut.conteStart) &&
      (cut.cut.id == _cuts.last.cut.id || own < cut.conteStart + cut.length);

  /// THE ROW AT [seat] READ AS ONE: each cut's layer there, its blocks on
  /// the line, its cels and sounds all together — the first cut's layer
  /// in every other respect. Null where no cut holds a layer at the seat,
  /// or where two cuts' layers there name different cels alike.
  ///
  /// It is ghost-free: what [laidBack] writes is too, and each cut's row
  /// derives its repeats again for itself.
  Layer? rowAt(int seat) {
    final timeline = SplayTreeMap<int, TimelineExposure>();
    final frames = <FrameId, Frame>{};
    final sounds = <AudioClip>[];
    final links = <FrameId, FrameId>{};
    Layer? first;
    for (final cut in _cuts) {
      final row = conteRowAtSeat(cut.cut, seat);
      if (row == null) {
        continue;
      }
      first ??= row;
      for (final MapEntry(key: own, value: exposure)
          in ghostFreeTimeline(row).entries) {
        if (_onTheLine(cut, own)) {
          timeline[cut.lineStart + own - cut.conteStart] = exposure;
        }
      }
      for (final frame in row.frames) {
        final held = frames[frame.id];
        if (held != null && !identical(held, frame)) {
          return null;
        }
        frames[frame.id] = frame;
      }
      sounds.addAll(row.audioClips);
      links.addAll(row.baseFrameLinks);
    }
    return first?.copyWith(
      id: trackConteRowId(_trackId, seat: seat),
      timeline: timeline,
      frames: [...frames.values],
      audioClips: sounds,
      baseFrameLinks: links,
    );
  }

  /// The lanes [seat]'s line keeps that are not on it — each cut's blocks
  /// off the line — and every other lane [bankOf] names for a cut's layer
  /// there (a linked cut's, F-136): the line's bank, as a cut's row's.
  CelBankLanes bankAt(
    int seat, {
    required CelBankLanes Function(CutId cutId, LayerId layerId) bankOf,
  }) => CelBankLanes([
    for (final cut in _cuts)
      if (conteRowAtSeat(cut.cut, seat) case final row?) ...[
        {
          for (final MapEntry(key: own, value: exposure)
              in ghostFreeTimeline(row).entries)
            if (!_onTheLine(cut, own)) own: exposure,
        },
        ...bankOf(cut.cut.id, row.id).others,
      ],
  ]);

  /// [afters] — rows [rowAt] read, by their seats, as an edit leaves them —
  /// laid back into the cuts: each block into the cut whose frames it
  /// starts on, each cel into the row of the cut and seat that shows it
  /// now, its sounds with it. Only the rows that changed. Null where a cel
  /// would be shown by two cuts' rows, or arrive where a cel of its name
  /// already is — or where a block would be laid on a row that shows its
  /// conte's blocks ([isSyncedAttachedLayer]), which holds none of its own.
  ConteLinesLaid? laidBack(Map<int, Layer> afters) => _laid(
    afters.keys,
    (seat, cels, timelines) =>
        _keepOffTheLine(seat, cels, timelines) &&
        _layOn(seat, afters[seat]!, cels, timelines),
  );

  /// [carries], by seat, done: each block lifted off its cut's row and laid
  /// on the row at the same seat of the cut it goes to, its cel and sounds
  /// with it — the rows that changed, as [laidBack] answers — the row of
  /// the cut the run joins making the [room] it opens first ([_open]). Null
  /// where a block is not there, a cut gone to has no row at the seat or
  /// one that shows its conte's blocks ([isSyncedAttachedLayer]), a block
  /// would land on one that stays, or a cel would be shown from two rows.
  ConteLinesLaid? carried(
    Map<int, List<ConteLineCarry>> carries, {
    ConteLineRoom? room,
  }) => _laid(carries.keys, (seat, cels, timelines) {
    _readWhole(seat, cels, timelines);
    final landings = _lifted(seat, carries[seat]!, timelines);
    if (landings == null) {
      return false;
    }
    if (room != null) {
      _open(room, seat, timelines);
    }
    return _landed(seat, landings, cels, timelines);
  });

  /// The rows at [seats], each seat's laid into the cuts' lanes by [lay] —
  /// false where it refuses — with the cels that cross from row to row:
  /// the rows that changed ([_rowsLaid]), or null.
  ConteLinesLaid? _laid(
    Iterable<int> seats,
    bool Function(int seat, _CelPlaces cels, _Lanes timelines) lay,
  ) {
    final cels = _CelPlaces();
    final timelines = <_Place, SplayTreeMap<int, TimelineExposure>>{};
    for (final seat in seats) {
      if (!lay(seat, cels, timelines)) {
        return null;
      }
    }
    final crossings = _crossingsOf(cels);
    final rows = _rowsLaid(timelines, crossings, seats);
    return rows == null ? null : (rows: rows, crossings: crossings);
  }

  /// Each cut's row at [seat], whole, into [timelines], and where each of
  /// its cels stands into [cels].
  void _readWhole(
    int seat,
    _CelPlaces cels,
    _Lanes timelines,
  ) {
    for (final (index, cut) in _cuts.indexed) {
      final row = conteRowAtSeat(cut.cut, seat);
      if (row == null) {
        continue;
      }
      final place = (cut: index, seat: seat);
      final timeline = SplayTreeMap.of(ghostFreeTimeline(row));
      for (final exposure in timeline.values) {
        if (_cel(exposure) case final cel?) {
          cels.before[cel] = place;
        }
      }
      timelines[place] = timeline;
    }
  }

  /// [blocks] lifted off the rows at [seat] read into [timelines], each with
  /// the lane it goes to and where; null where one is not there or the cut
  /// it goes to has no row there.
  List<_Landing>? _lifted(
    int seat,
    List<ConteLineCarry> blocks,
    _Lanes timelines,
  ) {
    final landings = <_Landing>[];
    for (final carry in blocks) {
      final from = timelines[(cut: _indexOf(carry.from), seat: seat)];
      final to = timelines[(cut: _indexOf(carry.to), seat: seat)];
      final exposure = from?.remove(carry.own);
      if (to == null || exposure == null) {
        return null;
      }
      landings.add((lane: to, at: carry.ownThere, exposure: exposure));
    }
    return landings;
  }

  /// The row at [seat] of the cut a run joins, in [timelines], pushed on to
  /// open the [room] the run makes there.
  ///
  /// 🗣️F-650-Q1 (유저 2026-12-05 → selected): 「잡은 것만 넘어가고, 받는
  /// 쪽은 밀려난다」 — a row riding the conte tiles its cut (F-650), so the
  /// cut a run joins has a block on every frame it lands on: they move on
  /// the frames the run opens, a block it lands inside cut there, each
  /// staying over its panel. The blocks the band does not hold keep their
  /// own frames where the run leaves.
  void _open(ConteLineRoom room, int seat, _Lanes timelines) {
    final opening = timelines[(cut: _indexOf(room.cutId), seat: seat)];
    if (opening == null) {
      return;
    }
    final opened = shiftTimelineFrom(
      splitTimelineAt(opening, room.at),
      room.at,
      room.length,
    );
    opening
      ..clear()
      ..addAll(opened);
  }

  /// [landings] laid in their lanes of [timelines]; false where one lands
  /// on a block that stays — asked as a move's landing asks it
  /// ([blocksLandedOn]) — or a cel at [seat] would be shown from two rows.
  /// ⚖️Mine: what a move's landing sends back (F-384), a carry stops at, as
  /// a row's blocks stop at a neighbour.
  bool _landed(
    int seat,
    List<_Landing> landings,
    _CelPlaces cels,
    _Lanes timelines,
  ) {
    for (final (:lane, :at, :exposure) in landings) {
      final span = (start: at, length: exposure.length ?? 1);
      if (blocksLandedOn(drawingBlocks(lane), [span]).isNotEmpty) {
        return false;
      }
      lane[at] = exposure;
    }
    return timelines.entries.every(
      (lanes) =>
          lanes.key.seat != seat ||
          cels.allShownAt(lanes.key, lanes.value.values),
    );
  }

  int _indexOf(CutId cutId) => _cuts.indexWhere((cut) => cut.cut.id == cutId);

  /// Each cut's row at [seat] into [timelines] with only its blocks off the
  /// line, and where each of its cels stood before into [cels]; false
  /// where a cel kept off the line is shown from another row too.
  bool _keepOffTheLine(
    int seat,
    _CelPlaces cels,
    _Lanes timelines,
  ) {
    _readWhole(seat, cels, timelines);
    for (final (index, cut) in _cuts.indexed) {
      final place = (cut: index, seat: seat);
      final kept = timelines[place];
      kept?.removeWhere((own, _) => _onTheLine(cut, own));
      if (kept != null && !cels.allShownAt(place, kept.values)) {
        return false;
      }
    }
    return true;
  }

  /// [line]'s blocks into [timelines], each into the row at [seat] of the
  /// cut whose frames it starts on; false where that cut has none, or a
  /// cel would be shown from two rows.
  bool _layOn(
    int seat,
    Layer line,
    _CelPlaces cels,
    _Lanes timelines,
  ) {
    for (final MapEntry(key: at, value: exposure)
        in line.timeline.entries) {
      final index = _indexAt(at);
      final place = (cut: index, seat: seat);
      final lane = timelines[place];
      if (lane == null) {
        return false;
      }
      final cut = _cuts[index];
      lane[cut.conteStart + at - cut.lineStart] = exposure;
      if (_cel(exposure) case final cel? when !cels.shownAt(cel, place)) {
        return false;
      }
    }
    return true;
  }

  /// The cels [cels] finds shown from another row than before.
  List<CelCutCrossing> _crossingsOf(_CelPlaces cels) => [
    for (final MapEntry(key: cel, value: to) in cels.after.entries)
      if (cels.before[cel] case final from?
          when from.cut != to.cut || from.seat != to.seat)
        (
          from: _cuts[from.cut].cut.id,
          fromRow: _rowAt(from)!.id,
          to: _cuts[to.cut].cut.id,
          toRow: _rowAt(to)!.id,
          cel: cel,
        ),
  ];

  /// Each row [timelines] lays anew, with the cels [crossings] carries in
  /// and out of it and their sounds — the rows at [seats]; null where a
  /// cel arrives where one of its name is, or a block on a row that shows
  /// its conte's blocks.
  List<({CutId cutId, Layer before, Layer after})>? _rowsLaid(
    _Lanes timelines,
    List<CelCutCrossing> crossings,
    Iterable<int> seats,
  ) {
    final carry = CelCutCarry([
      for (final seat in seats)
        for (final cut in _cuts) ?conteRowAtSeat(cut.cut, seat),
    ], crossings);
    final rows = <({CutId cutId, Layer before, Layer after})>[];
    for (final MapEntry(key: place, value: timeline) in timelines.entries) {
      final row = _rowAt(place)!;
      final laid = carry.relaid(row, timeline);
      if (laid == null) {
        return null;
      }
      final relaid = !mapEquals(ghostFreeTimeline(row), timeline);
      if (relaid && isSyncedAttachedLayer(row)) {
        return null;
      }
      if (relaid || carry.touches(row.id)) {
        rows.add((cutId: _cuts[place.cut].cut.id, before: row, after: laid));
      }
    }
    return rows;
  }
}

/// Where each cel stands before an edit of the lines and after it: the
/// row — cut and seat — that shows it.
class _CelPlaces {
  final before = <FrameId, _Place>{};
  final after = <FrameId, _Place>{};

  /// [cel] shown from [place] once the edit is done; false where it is
  /// shown from another place too — a cel shown from two is no edit.
  bool shownAt(FrameId cel, _Place place) {
    final there = after[cel];
    if (there != null && there != place) {
      return false;
    }
    after[cel] = place;
    return true;
  }

  /// Each cel of [exposures] shown from [place] ([shownAt]); false where
  /// one is shown from another place too.
  bool allShownAt(_Place place, Iterable<TimelineExposure> exposures) {
    for (final exposure in exposures) {
      if (_cel(exposure) case final cel? when !shownAt(cel, place)) {
        return false;
      }
    }
    return true;
  }
}

typedef _LineCut = ({Cut cut, int length, int conteStart, int lineStart});

/// A row of the lines: the index of its cut, and its seat.
typedef _Place = ({int cut, int seat});

/// The rows of the lines being laid, each as its timeline.
typedef _Lanes = Map<_Place, SplayTreeMap<int, TimelineExposure>>;

/// A block [ConteTrackLines.carried] lays: the lane it lands on, where,
/// and the block.
typedef _Landing = ({
  SplayTreeMap<int, TimelineExposure> lane,
  int at,
  TimelineExposure exposure,
});

FrameId? _cel(TimelineExposure exposure) =>
    exposure.isDrawing && !exposure.ghost ? exposure.frameId : null;
