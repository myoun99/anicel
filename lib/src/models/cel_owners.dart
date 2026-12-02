import 'brush_frame_key.dart';
import 'conte/conte_ink_keys.dart';
import 'cut_id.dart';
import 'project.dart';
import 'viewer_ink_keys.dart';

/// Whether a cel's owner is still in [Project] — each set gathered once, on
/// the first key that asks. What an open prunes the cels it read by, and
/// what a save asks of the cels it would write: the ONE answer to 「does
/// anything in the project still show this picture」, for a drawing and for
/// every sheet's ink alike.
///
/// A drawing belongs to its cut: a cut that leaves takes its pictures, and
/// a linked cut's survive it — the canonical's cels re-key onto the member
/// that takes over (`linksWithoutCuts`). A conte entry belongs to its
/// storyboard block ("ink dies with the block" — the block its
/// `ExposureMemo.inkId` names, in its cut); one that names no block — the
/// paper plane an older file kept, gone since the ink is the cells' alone
/// (H44) — holds nothing. An envelope's and a timesheet's belong to the cut
/// the sheet describes — which box or band a stroke sits in is never
/// pruned: swapping the envelope's form back has to bring the writing back
/// with it. A viewer's belongs to the carry of the file it is written on
/// (I-114): a file the pool no longer carries takes it along.
///
/// 🗣️The drawings joined the ink here with keep-every-save-light-and-
/// every-file-small-Q1 (유저 2026-12-03, 「열 때 걷고, 세션 중 저장도 안
/// 쓴다」): a deleted cut's pictures, and a duplicate's undone, had stayed in
/// the file for good — 175 MB for one duplicate, delete and two undos at
/// 352 cuts. ↩️Till then only a sheet's ink was pruned (R5, 07-29).
class CelOwners {
  CelOwners(this._project);

  final Project _project;
  late final Set<CutId> _cuts = {
    for (final track in _project.tracksOfEveryTimeline)
      for (final cut in track.cuts) cut.id,
  };
  late final Set<(CutId, String)> _blocks = writtenConteBlocks(_project);
  late final Set<String> _carries = {
    for (final asset in _project.mediaAssets) ?asset.carriedAs?.token,
  };

  bool stillHold(BrushFrameKey key) {
    if (isConteInkKey(key)) {
      final inkId = conteInkRowIdOf(key);
      return inkId != null && _blocks.contains((key.cutId, inkId));
    }
    if (isViewerInkKey(key)) {
      return _carries.contains(viewerInkCarryOf(key));
    }
    return _cuts.contains(key.cutId);
  }
}
