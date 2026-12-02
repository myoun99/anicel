import 'dart:collection';

import 'attached_layer_resolve.dart' show isSyncedAttachedLayer;
import 'audio_clip.dart';
import 'cel_bank_lanes.dart';
import 'cel_rekey.dart' show CelCutCrossing;
import 'conte_group.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'storyboard_coverage.dart' show storyboardConteStart;
import 'timeline_exposure.dart';
import 'timeline_repeat.dart' show ghostFreeTimeline;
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
/// cut holds outside them is data it does not show — a free row's past
/// its end — and stays where it is; the first cut's in front of the line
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
      (identical(cut, _cuts.first) || own >= cut.conteStart) &&
      (identical(cut, _cuts.last) || own < cut.conteStart + cut.length);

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
  ConteLinesLaid? laidBack(Map<int, Layer> afters) {
    // Where each cel stands before and after: the cut and seat whose row
    // shows it.
    final before = <FrameId, _Place>{};
    final after = <FrameId, _Place>{};
    // A cel shown from two places once the edit is done is no edit.
    bool shownAt(FrameId cel, _Place place) {
      final there = after[cel];
      if (there != null && there != place) {
        return false;
      }
      after[cel] = place;
      return true;
    }

    final timelines = <_Place, SplayTreeMap<int, TimelineExposure>>{};
    for (final MapEntry(key: seat, value: line) in afters.entries) {
      for (final (index, cut) in _cuts.indexed) {
        final row = conteRowAtSeat(cut.cut, seat);
        if (row == null) {
          continue;
        }
        final place = (cut: index, seat: seat);
        final kept = SplayTreeMap<int, TimelineExposure>();
        for (final MapEntry(key: own, value: exposure)
            in ghostFreeTimeline(row).entries) {
          final cel = _cel(exposure);
          if (cel != null) {
            before[cel] = place;
          }
          if (!_onTheLine(cut, own)) {
            kept[own] = exposure;
            if (cel != null && !shownAt(cel, place)) {
              return null;
            }
          }
        }
        timelines[place] = kept;
      }
      for (final MapEntry(key: at, value: exposure)
          in line.timeline.entries) {
        final index = _indexAt(at);
        final place = (cut: index, seat: seat);
        final lane = timelines[place];
        if (lane == null) {
          return null;
        }
        final cut = _cuts[index];
        lane[cut.conteStart + at - cut.lineStart] = exposure;
        if (_cel(exposure) case final cel? when !shownAt(cel, place)) {
          return null;
        }
      }
    }
    final crossings = <CelCutCrossing>[
      for (final MapEntry(key: cel, value: to) in after.entries)
        if (before[cel] case final from?
            when from.cut != to.cut || from.seat != to.seat)
          (
            from: _cuts[from.cut].cut.id,
            fromRow: _rowAt(from)!.id,
            to: _cuts[to.cut].cut.id,
            toRow: _rowAt(to)!.id,
            cel: cel,
          ),
    ];
    final frames = <FrameId, Frame>{};
    final sounds = <FrameId, List<AudioClip>>{};
    for (final seat in afters.keys) {
      for (final cut in _cuts) {
        final row = conteRowAtSeat(cut.cut, seat);
        for (final frame in row?.frames ?? const <Frame>[]) {
          frames[frame.id] = frame;
        }
        for (final clip in row?.audioClips ?? const <AudioClip>[]) {
          (sounds[clip.frameId] ??= []).add(clip);
        }
      }
    }
    final rows = <({CutId cutId, Layer before, Layer after})>[];
    for (final MapEntry(key: place, value: timeline) in timelines.entries) {
      final row = _rowAt(place)!;
      final leaving = {
        for (final crossing in crossings)
          if (crossing.fromRow == row.id) crossing.cel,
      };
      final arriving = [
        for (final crossing in crossings)
          if (crossing.toRow == row.id) crossing.cel,
      ];
      if (arriving.any((cel) => row.frames.any((frame) => frame.id == cel))) {
        return null;
      }
      final laid = row.copyWith(
        timeline: timeline,
        frames: [
          for (final frame in row.frames)
            if (!leaving.contains(frame.id)) frame,
          for (final cel in arriving) frames[cel]!,
        ],
        audioClips: [
          for (final clip in row.audioClips)
            if (!leaving.contains(clip.frameId)) clip,
          for (final cel in arriving) ...?sounds[cel],
        ],
      );
      final relaid = !_sameTimeline(ghostFreeTimeline(row), timeline);
      if (relaid && isSyncedAttachedLayer(row)) {
        return null;
      }
      if (relaid || leaving.isNotEmpty || arriving.isNotEmpty) {
        rows.add((cutId: _cuts[place.cut].cut.id, before: row, after: laid));
      }
    }
    return (rows: rows, crossings: crossings);
  }
}

typedef _LineCut = ({Cut cut, int length, int conteStart, int lineStart});

/// A row of the lines: the index of its cut, and its seat.
typedef _Place = ({int cut, int seat});

FrameId? _cel(TimelineExposure exposure) =>
    exposure.isDrawing && !exposure.ghost ? exposure.frameId : null;

bool _sameTimeline(
  Map<int, TimelineExposure> a,
  Map<int, TimelineExposure> b,
) {
  if (a.length != b.length) {
    return false;
  }
  for (final MapEntry(:key, :value) in a.entries) {
    if (b[key] != value) {
      return false;
    }
  }
  return true;
}
