import 'brush_frame_key.dart';
import 'cel_pictures.dart';
import 'conte/conte_ink_keys.dart';
import 'cut_id.dart';
import 'envelope/cut_envelope_ink_keys.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'layer_kind.dart';
import 'layer_link_registry.dart' show LayerLinkMember;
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
/// A drawing belongs to the rows its pictures are kept under — the cut's
/// own rows and its track's S and transition rows — and is held while one
/// of them lists it among its pictures ([Layer.frames]): a cut that leaves
/// takes its rows' pictures, a row that leaves takes its own, and a
/// picture the row lets go of (its last block deleted, F-136) goes. A
/// linked row's pictures are kept, as the store keeps them, under its
/// group's first member ([homeOf]), and are every member's: a picture
/// any of them lists is held — and a linked cut's survive it — the
/// canonical's cels re-key onto the member that takes over
/// (`linksWithoutCuts`). A picture a row lists and no block shows is the
/// row's still.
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
  /// Every row, under the home its pictures are kept at ([homeOf]).
  late final Map<(CutId, LayerId), List<Layer>> _rowsAtHome = () {
    final rows = <(CutId, LayerId), List<Layer>>{};
    for (final track in _project.tracksOfEveryTimeline) {
      for (final cut in track.cuts) {
        for (final row in _rowsOfCut[cut.id] ?? const <Layer>[]) {
          (rows[_homeOf(track.id, cut.id, row.id)] ??= []).add(row);
        }
      }
    }
    return rows;
  }();

  /// The homes a row of a kind this build has no word for is kept at.
  late final Set<(CutId, LayerId)> _unreadHomes = {
    for (final MapEntry(key: home, value: rows) in _rowsAtHome.entries)
      if (rows.any((row) => row.kind == LayerKind.unread)) home,
  };

  /// The tracks of a kind this build has no word for.
  late final Set<TrackId> _unreadTracks = {
    for (final track in _project.tracksOfEveryTimeline)
      if (track.unread != null) track.id,
  };
  final Map<(CutId, LayerId), Set<PictureId>> _listed = {};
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
    final home = _homeOf(key.trackId, key.cutId, key.layerId);
    return _unreadHomes.contains(home) ||
        _picturesAt(home).contains(key.pictureId);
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

  /// The pictures the rows kept at [home] list — none where no row is.
  Set<PictureId> _picturesAt((CutId, LayerId) home) => _listed[home] ??= {
    for (final row in _rowsAtHome[home] ?? const <Layer>[])
      for (final cel in row.frames) ...picturesOf(cel),
  };

  /// The home the pictures of the row [layerId] of [cutId] are kept at —
  /// the store's: a linked row's is its group's canonical member's, as
  /// the store's link resolver (`canonicalCelKey`) reads it, any other
  /// row's its own. A key the store keeps is at its home already.
  ///
  /// 🚨ONE HOME, ASKED OF BOTH SIDES (card
  /// a-drawing-is-gone-after-save-and-reopen, 유저 2026-12-14:
  /// 「CSM14의 컷98의 B+1의 2번 프레임에서 그림 그리고 저장하면
  /// 다시열었을때 사라져있어」 · 「컷98은 컷95랑 겸용컷」 · 「해당건 최대한
  /// 근본적/구조적으로 해결해줘」). A row is filed under its home, and the
  /// key asked is read at its own, so the rows that answer are the ones
  /// whose pictures the store keeps where the key is. ↩️The key's cut and
  /// row were read as the one row that lists it: a key the store had
  /// moved home to cut 95 asked cut 95's rows alone, and the mirror cut
  /// 98's B+1 made of a picture cut 98's B drew was no one's — every
  /// save left it out, and every open would have let it go. ↩️Then (the
  /// same night) the key's group was walked here for its members: a
  /// second reading of where a linked row's pictures are, beside the
  /// store's.
  ///
  /// The names a save gives the pictures of a cel's layers are asked here
  /// too (`CelLayersAsRows`): each is called by its home.
  LayerLinkMember homeOf({
    required TrackId trackId,
    required CutId cutId,
    required LayerId layerId,
  }) => _project.linkRegistry.canonicalOf(
    trackId: trackId,
    cutId: cutId,
    layerId: layerId,
  );

  /// The home [cel] is kept at ([homeOf]).
  LayerLinkMember homeOfCel(BrushFrameKey cel) => homeOf(
    trackId: cel.trackId,
    cutId: cel.cutId,
    layerId: cel.layerId,
  );

  /// [homeOf], as the rows are filed by it.
  (CutId, LayerId) _homeOf(TrackId trackId, CutId cutId, LayerId layerId) {
    final home = homeOf(trackId: trackId, cutId: cutId, layerId: layerId);
    return (home.cutId, home.layerId);
  }
}
