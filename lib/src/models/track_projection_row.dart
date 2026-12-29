import 'conte_group.dart';
import 'cut.dart';
import 'cut_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'project.dart';
import 'timeline_row_address.dart';
import 'track_camera_head.dart' show cameraOfCut;
import 'track_camera_row.dart';
import 'track_conte_row.dart';
import 'track_frame_range.dart';
import 'track_id.dart';

/// A TRACK'S PROJECTION ROWS — a cut's own row shown as ONE row on the
/// track's axis, every cut's at its own place (I-73, 유저 2026-10-08: 「즉
/// 새롭게 로컬행을 글로벌행에도 보이게하는걸 생각중」). The track's conte rows
/// ([trackConteRowId], a row a seat) and its camera row ([trackCameraRowId])
/// are the two; the storyboard's S rows shown in a cut are the mirror image
/// of them, a track's row shown on a cut's axis.
///
/// ★ONE row kind with two instances — the shape the first consultation drew
/// (「컷 로컬 행을 트랙 축에 투영한 행이라는 행 종류 하나를 만들고 콘티 행 ·
/// 카메라 행이 그 두 사례가 된다」). What every projection row answers alike
/// is asked here: whose track it is, and which layer of a cut it shows.

/// The track whose projection row [layerId] names — a conte row at any seat,
/// or the camera row; null for every other id.
TrackId? trackIdOfProjectionRow(LayerId layerId) =>
    trackIdOfConteRow(layerId) ?? trackIdOfCameraRow(layerId);

/// Whether [row] is one of a track's projection rows.
bool isTrackProjectionRow(TimelineRowAddress? row) =>
    row is LayerRowAddress && trackIdOfProjectionRow(row.layerId) != null;

/// The layer of [cut] the projection row [row] shows there: the row at its
/// seat of the cut's conte group, or the cut's camera layer. Null where
/// [row] is no projection row, and where the cut holds no row there.
Layer? projectedRowOf(Cut cut, TimelineRowAddress? row) {
  final seat = conteRowSeatOf(row);
  if (seat != null) {
    return conteRowAtSeat(cut, seat);
  }
  return isTrackCameraRow(row) ? cameraOfCut(cut) : null;
}

/// The projection row [row] stands on: [row] itself, or the row one of
/// whose LANES it is (I-73 ④ⓔ — a projection row twirls its lanes down as
/// the timeline's row does) — the lane address's own law, 「standing on a
/// property never costs you the layer」. Null for every other address.
///
/// ⛔Not [isTrackProjectionRow] widened: a lane holds keys, not blocks, and
/// the doors that ask THAT question (the cursor's block, a row's ＋) must
/// go on telling a lane from its row.
LayerRowAddress? projectionRowUnder(TimelineRowAddress? row) => switch (row) {
  LayerRowAddress(:final layerId) || LaneRowAddress(:final layerId)
      when trackIdOfProjectionRow(layerId) != null =>
    LayerRowAddress(layerId),
  _ => null,
};

/// The ROW IN HAND of the projection row [rowId], and the cut it is in:
/// the layer every verb on the row acts on, and the one its rail label
/// wears ([projectionRowInHandOn]). Null for every other id, and while no
/// cut holds a row there.
({Cut cut, Layer row})? projectionRowInHand(
  Project project,
  LayerId rowId, {
  required CutId? standingIn,
}) {
  final trackId = trackIdOfProjectionRow(rowId);
  for (final track in project.tracks) {
    if (track.id == trackId) {
      return projectionRowInHandOn(
        track.cuts,
        LayerRowAddress(rowId),
        standingIn: standingIn,
      );
    }
  }
  return null;
}

/// [projectionRowInHand] over [row]'s own track's [cuts]: the row [row]
/// shows in the cut the session stands in ([standingIn]), where that cut
/// holds one — the timeline's own row, so what is done to it shows there as
/// it would have — else the row that speaks for it, the first of [cuts]
/// that holds one: every head field is one for all of them (I-73,
/// `headMirrorTargets`). Null while none does.
///
/// ★ONE answer for every door that asks which layer a projection row is —
/// a press on its buttons, a verb on a selection holding it, a drag of it,
/// a rename, the label and the lanes it draws. ↩️Each asked its own (the
/// drag and the lanes the cut stood in else the head, the rename and the
/// label the head alone), and a selection holding the row reached no verb
/// at all — its buttons pressed the one row, and Delete took the block
/// under the playhead instead of the rows (the conte panel's audit,
/// 2026-10-10).
///
/// 🔬Walked once a list of cuts and a row, and read off what it found from
/// then on ([_holdersOn]): a track's cuts are a frozen list, made anew at
/// every write, so what one walk of it found stays true for as long as it
/// lives — whichever cut is stood in. ↩️Each ask walked every cut, and the
/// conte rail asks it of each row it lays, many times a build — rebuilt at
/// every cut a run crosses: over the Surface's 1500-cut test file it was
/// 616 of the UI thread's 12,308 sampled ms through 10 s of the conte
/// playback (2026-12-03, card conte-view-playback-costs-three-times-the-
/// cpu-on-a-1500-cut-file).
({Cut cut, Layer row})? projectionRowInHandOn(
  List<Cut> cuts,
  TimelineRowAddress row, {
  required CutId? standingIn,
}) {
  final holders = (_holdersOn[cuts] ??= {})[row] ??= _holdersIn(cuts, row);
  return holders.byId[standingIn] ?? holders.head;
}

/// The cuts of a list that hold a projection row: the first of them
/// ([head]), and the first under each id ([byId]).
typedef _RowHolders = ({
  ({Cut cut, Layer row})? head,
  Map<CutId, ({Cut cut, Layer row})> byId,
});

/// [projectionRowInHandOn]'s walk of each list of cuts, by row — held
/// weakly: it goes when the list does.
final Expando<Map<TimelineRowAddress, _RowHolders>> _holdersOn = Expando(
  'projection row holders',
);

/// Every cut of [cuts] that holds [row], walked in order: the first is the
/// head, and a cut id held twice is the first cut of it that holds the row.
_RowHolders _holdersIn(List<Cut> cuts, TimelineRowAddress row) {
  ({Cut cut, Layer row})? head;
  final byId = <CutId, ({Cut cut, Layer row})>{};
  for (final cut in cuts) {
    final shown = projectedRowOf(cut, row);
    if (shown == null) {
      continue;
    }
    final held = (cut: cut, row: shown);
    head ??= held;
    byId.putIfAbsent(cut.id, () => held);
  }
  return (head: head, byId: byId);
}

/// The row of [band]'s track the panels draw [cut]'s row [row] on
/// ([projectionRowIdOf]), where [band] holds it — null where it does not,
/// or [cut] is on another [track] than the band's.
///
/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록
/// 선택범위작동하게 … 싹 다」) — a press stands on a ROW: a band over the
/// track's conte row in cuts the playhead is not in holds the row a press
/// on the playhead's cut's conte stands on, as a cut's band over a row
/// holds it wherever the playhead is along it (CLAUDE.md 절대명령 2).
LayerId? bandRowShowing(
  TrackFrameRangeSelection band, {
  required TrackId track,
  required Cut cut,
  required LayerId row,
}) {
  final shown = track == band.trackId
      ? projectionRowIdOf(track, cut, row)
      : null;
  return shown != null && band.coversRow(LayerRowAddress(shown))
      ? shown
      : null;
}

/// [projectedRowOf] read backwards: the projection row of [trackId] that
/// shows [cut]'s row [layerId] — the camera row for its camera, the conte
/// row at its seat for a row of its conte group — or null for any other row.
LayerId? projectionRowIdOf(TrackId trackId, Cut cut, LayerId layerId) {
  if (cameraOfCut(cut)?.id == layerId) {
    return trackCameraRowId(trackId);
  }
  final seat = conteSeatOf(cut, layerId);
  return seat == null ? null : trackConteRowId(trackId, seat: seat);
}
