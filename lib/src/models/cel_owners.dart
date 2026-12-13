import 'brush_frame_key.dart';
import 'conte/conte_ink_keys.dart';
import 'cut_id.dart';
import 'envelope/cut_envelope_ink_keys.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'layer_kind.dart';
import 'project.dart';
import 'timesheet_ink_keys.dart';
import 'track.dart';
import 'track_id.dart';
import 'viewer_ink_keys.dart';

/// Whether a cel's owner is still in [Project] — each set gathered once, on
/// the first key that asks. What an open prunes the cels it read by, and
/// what a save asks of the cels it would write: the ONE answer to 「does
/// anything in the project still show this picture」, for a drawing and for
/// every sheet's ink alike.
///
/// A drawing belongs to the row its key names, in its cut — the cut's own
/// rows and its track's S and transition rows — and is held while that row
/// lists it among its pictures ([Layer.frames]): a cut that leaves takes
/// its rows' pictures, a row that leaves takes its own, and a picture the
/// row lets go of (its last block deleted, F-136) goes. A linked row's
/// pictures are kept under its group's first member (`canonicalOf`) and
/// are the group's: a picture any member row lists is held
/// ([_picturesListedAt]) — and a linked cut's survive it — the canonical's
/// cels re-key onto the member that takes over (`linksWithoutCuts`). A
/// picture a row lists and no block shows is the row's still.
///
/// A row of a kind this build has no word for ([LayerKind.unread]) holds
/// every picture under its name: which it lists is in what the file wrote,
/// which this build does not read, and the row goes back as it came —
/// 🗣️files-open-across-versions-from-the-public-release-Q3 (유저
/// 2026-12-10, 「메모대로 — 늘 열고, 못 불러온 것은 경고 행으로」), its
/// pictures with it. ↩️It listed none, so an open let them go and its
/// first save took them out of the file (저장 2026-12-11). A track of such a
/// kind ([Track.unread]) holds every picture under its name the same way,
/// and its cuts are in what its file wrote too: while there is one, a
/// sheet's ink of a cut no track this build reads holds may be one of its
/// cuts', and is held.
///
/// A conte entry belongs to its storyboard block ("ink dies with the block"
/// — the block its `ExposureMemo.inkId` names, in its cut); one that names
/// no block — the paper plane an older file kept, gone since the ink is the
/// cells' alone (H44) — holds nothing. An envelope's and a timesheet's
/// belong to the cut the sheet describes — which box or band a stroke sits
/// in is never pruned: swapping the envelope's form back has to bring the
/// writing back with it. A viewer's belongs to the carry of the file it is
/// written on (I-114): a file the pool no longer carries takes it along.
///
/// 🗣️The drawings joined the ink here with keep-every-save-light-and-
/// every-file-small-Q1 (유저 2026-12-03, 「열 때 걷고, 세션 중 저장도 안
/// 쓴다」): a deleted cut's pictures, and a duplicate's undone, had stayed in
/// the file for good — 175 MB for one duplicate, delete and two undos at
/// 352 cuts. ↩️Till then only a sheet's ink was pruned (R5, 07-29).
/// 🗣️And the rows and their pictures with -Q3 (유저 2026-12-03, 「행 · 그림도
/// 같은 법으로」 — 「첨언하자면 지우고 저장한건 사라져야 정상임. 살릴 이유가
/// 없음. 그러니 선택한대로만 하면됨」): 🔬in a 4-cut copy of a 352-cut
/// project, pictures no row listed any more, and those of rows gone from
/// their cut, were 137 MiB of its 375 MB. ↩️A drawing was held by its cut
/// alone (-Q1).
class CelOwners {
  CelOwners(this._project);

  final Project _project;

  /// Each cut's rows: its own, then its track's S and transition rows.
  late final Map<CutId, List<Layer>> _rowsOfCut = {
    for (final track in _project.tracksOfEveryTimeline)
      for (final cut in track.cuts)
        cut.id: [...cut.layers, ...track.seLayers, track.transitionLayer],
  };
  /// Each cut's rows of a kind this build has no word for.
  late final Set<(CutId, LayerId)> _unreadRows = {
    for (final MapEntry(key: cutId, value: rows) in _rowsOfCut.entries)
      for (final row in rows)
        if (row.kind == LayerKind.unread) (cutId, row.id),
  };

  /// The tracks of a kind this build has no word for.
  late final Set<TrackId> _unreadTracks = {
    for (final track in _project.tracksOfEveryTimeline)
      if (track.unread != null) track.id,
  };
  final Map<(CutId, LayerId), Set<FrameId>> _listed = {};
  late final Set<(CutId, String)> _blocks = writtenConteBlocks(_project);
  late final Set<String> _carries = {
    for (final asset in _project.mediaAssets) ?asset.carriedAs?.token,
  };

  bool stillHold(BrushFrameKey key) {
    if (_mayBeOfATrackUnread(key)) {
      return true;
    }
    if (isConteInkKey(key)) {
      final inkId = conteInkRowIdOf(key);
      return inkId != null && _blocks.contains((key.cutId, inkId));
    }
    if (isViewerInkKey(key)) {
      return _carries.contains(viewerInkCarryOf(key));
    }
    if (isEnvelopeInkKey(key) || isTimesheetInkKey(key)) {
      return _rowsOfCut.containsKey(key.cutId);
    }
    return _unreadRows.contains((key.cutId, key.layerId)) ||
        _picturesListedAt(key.cutId, key.layerId).contains(key.frameId);
  }

  /// Whether [key] names a picture of a track of a kind this build has no
  /// word for — a drawing under its name, or a sheet's ink of a cut no
  /// track this build reads holds, while there is one.
  bool _mayBeOfATrackUnread(BrushFrameKey key) {
    if (_unreadTracks.isEmpty) {
      return false;
    }
    if (isConteInkKey(key) || isEnvelopeInkKey(key) ||
        isTimesheetInkKey(key)) {
      return !_rowsOfCut.containsKey(key.cutId);
    }
    return _unreadTracks.contains(key.trackId);
  }

  /// The pictures the row [layerId] of [cutId] lists — with every row it
  /// is linked with, whose pictures are kept under one key (the store's
  /// `canonicalCelKey`) — none where the cut or the row is gone.
  ///
  /// 🚨A LINKED ROW'S PICTURES ARE ITS GROUP'S, whichever member lists them
  /// (card a-drawing-is-gone-after-save-and-reopen, 유저 2026-12-14:
  /// 「CSM14의 컷98의 B+1의 2번 프레임에서 그림 그리고 저장하면
  /// 다시열었을때 사라져있어」 · 「컷98은 컷95랑 겸용컷」). ↩️The group's
  /// first member alone was asked, as if it listed every one: cut 98's B+1
  /// listed the mirror of a picture its B made and cut 95's did not, so the
  /// stroke kept under cut 95's key was no one's — every save left it
  /// out, and every open would have let it go.
  Set<FrameId> _picturesListedAt(CutId cutId, LayerId layerId) =>
      _listed[(cutId, layerId)] ??= {
        for (final row in _sharersOf(cutId, layerId))
          for (final Frame(:id)
              in _rowsOfCut[row.cutId]?.byId(row.layerId)?.frames ??
                  const <Frame>[])
            id,
      };

  /// The rows that share the row [layerId] of [cutId]'s pictures: its
  /// link group's members, or the row alone.
  Iterable<({CutId cutId, LayerId layerId})> _sharersOf(
    CutId cutId,
    LayerId layerId,
  ) {
    final group = _project.linkRegistry.groupOf(
      cutId: cutId,
      layerId: layerId,
    );
    return group == null
        ? [(cutId: cutId, layerId: layerId)]
        : [
            for (final member in group.members)
              (cutId: member.cutId, layerId: member.layerId),
          ];
  }
}
