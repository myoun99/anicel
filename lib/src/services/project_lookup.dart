import '../models/attached_layer_resolve.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_size.dart';
import '../models/cel_bank_lanes.dart';
import '../models/cel_pictures.dart';
import '../models/cut.dart';
import '../models/cut_position.dart';
import '../models/track_id.dart';
import '../models/cut_id.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_effect.dart';
import '../models/layer_id.dart';
import '../models/layer_link_registry.dart';
import '../models/media_asset.dart';
import '../models/project.dart';
import '../models/timeline_exposure.dart';
import '../models/track.dart';
import '../models/track_row_twirls.dart';

/// Read-only lookups into the `Project` -> `Track` -> `Cut` -> `Layer`
/// hierarchy, shared by the edit commands and coordinator that previously each
/// carried a private copy of the same track/cut walk.

/// ⚠️[cutPositionOf] moved among the models (`cut_position.dart`) so that
/// the のりしろ a cut owes could find its cut by the one walk too — a model
/// cannot import this file. Re-exported here because this is where the
/// lookups are looked up.
export '../models/cut_position.dart' show CutPosition, cutPositionOf;

/// The tracks of [project] this build reads, in its order: a track of a
/// kind it has no word for ([Track.unread]) shows nothing and takes
/// nothing — it stands where it stood, a warning on the conte's rail
/// (🗣️files-open-across-versions-from-the-public-release-Q4, 「제자리에
/// 고정 — 지우기만 된다」).
Iterable<Track> tracksRead(Project project) =>
    project.tracks.where((track) => track.unread == null);

/// The track a fallback to 「the」 track takes: the first of [tracksRead],
/// or null where this build reads none.
Track? firstTrackRead(Project project) => tracksRead(project).firstOrNull;

/// The key the brush stores keep [cut]'s picture [pictureId] on row [layerId]
/// under, in [project]: on the track holding the cut — the first track read
/// ([firstTrackRead]) for a cut no track holds.
///
/// A project as it WILL stand keys a cut not made yet where it will be
/// made: the conte's next cut is drawn into before it exists (H44).
///
/// ONE KEY A CEL, for as long as the project lives ([_celKeys]): a project
/// is never changed, only made anew, so what it keys a cel by stays true
/// for as long as it does — the law [cutPositionOf] keeps its walk by.
/// 🔬A key was made at every ask, and every frame a run signs asks one of
/// each cel it stacks: over ten seconds of conte play on the Surface's
/// 1500-cut test file 278,427 keys — 13.4 of the 61.9 MB the UI isolate's
/// live heap grew by, held by the readings kept of 13,396 frames (12-03,
/// card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
BrushFrameKey brushFrameKeyIn(
  Project project,
  Cut cut,
  LayerId layerId,
  PictureId pictureId,
) => (_celKeys[project] ??= {})[(cut.id, layerId, pictureId)] ??=
    BrushFrameKey(
  projectId: project.id,
  trackId:
      cutPositionOf(project, cut.id)?.trackId ??
      firstTrackRead(project)?.id ??
      const TrackId(''),
  cutId: cut.id,
  layerId: layerId,
  pictureId: pictureId,
);

/// [brushFrameKeyIn]'s keys of each project instance, held weakly — they
/// go when the project does.
final Expando<Map<(CutId, LayerId, PictureId), BrushFrameKey>> _celKeys =
    Expando('cel keys');

/// The cut of [project]'s current timeline ([Project.tracks]) holding row
/// [layerId], with the row: the cut [standingIn] names where it is one of
/// them, else the first the walk meets — null where no cut holds it.
///
/// 🔬Walked once a project, and read off what it found from then on
/// ([_rowHolders]) — [cutPositionOf]'s law: a project is never changed,
/// only made anew, so what one walk found of it stays true for as long as
/// it lives. ↩️Each ask walked every row of every cut, and a big row's
/// picture painter asks it of every block in its window at every paint —
/// at every zoom step, and at a low zoom every block of the film (F-658,
/// 유저 2026-12-08: 「낮은줌에서 특히 느리고」).
({Cut cut, Layer row})? rowInHandIn(
  Project project,
  LayerId layerId, {
  required CutId? standingIn,
}) {
  final holders = (_rowHolders[project] ??= _rowHoldersIn(
    project.tracks,
  ))[layerId];
  return holders == null ? null : holders.byId[standingIn] ?? holders.head;
}

/// The cuts holding a row: the first of them ([head]), and the first under
/// each id ([byId]) — each with the row as that cut holds it.
typedef _RowHolders = ({
  ({Cut cut, Layer row}) head,
  Map<CutId, ({Cut cut, Layer row})> byId,
});

/// [rowInHandIn]'s walk of each project instance, by row — held weakly: it
/// goes when the project does.
final Expando<Map<LayerId, _RowHolders>> _rowHolders = Expando(
  'row holders',
);

/// Every row of every cut of [tracks], walked in order: a row's head is the
/// first cut holding it, and a cut id held twice is the first cut of it that
/// holds the row.
Map<LayerId, _RowHolders> _rowHoldersIn(List<Track> tracks) {
  final found = <LayerId, _RowHolders>{};
  for (final track in tracks) {
    for (final cut in track.cuts) {
      for (final row in cut.layers) {
        final held = (cut: cut, row: row);
        final holders = found[row.id] ??= (head: held, byId: {});
        holders.byId.putIfAbsent(cut.id, () => held);
      }
    }
  }
  return found;
}

/// The cuts of [project]'s current timeline ([Project.tracks]) holding any
/// of [rows] — none for rows no cut holds (a track's own, an id nobody
/// answers to).
///
/// 🔬Each row looked for once a project — [rowInHandIn]'s law — and the rows
/// of one ask in one walk: a drag asks for the same few at every step of the
/// hand, and the project under it stands until the release. ⚠️Not off
/// [rowInHandIn]'s own walk, which puts every row of the film: 37,500 of them
/// at 1500 cuts, for the one row a comma moves.
Set<CutId> cutsHoldingAnyOf(Project project, Iterable<LayerId> rows) {
  final found = _cutsHolding[project] ??= {};
  final sought = {
    for (final row in rows)
      if (!found.containsKey(row)) row,
  };
  if (sought.isNotEmpty) {
    for (final row in sought) {
      found[row] = [];
    }
    for (final track in project.tracks) {
      for (final cut in track.cuts) {
        for (final layer in cut.layers) {
          if (sought.contains(layer.id)) {
            found[layer.id]!.add(cut.id);
          }
        }
      }
    }
  }
  return {for (final row in rows) ...found[row]!};
}

/// [cutsHoldingAnyOf]'s finds of each project instance, by row — held
/// weakly: they go when the project does.
final Expando<Map<LayerId, List<CutId>>> _cutsHolding = Expando(
  'cuts holding a row',
);

/// [cutPositionOf], throwing a [StateError] when no cut matches.
CutPosition requireCutPosition(Project project, CutId cutId) =>
    cutPositionOf(project, cutId) ??
    (throw StateError('Cut not found: $cutId'));

/// Returns the cut matching [cutId] anywhere in [project]. Throws a [StateError]
/// if no cut matches.
Cut requireCut(Project project, CutId cutId) =>
    requireCutPosition(project, cutId).cut;

/// Returns the layer matching [layerId] within the cut matching [cutId]. Throws
/// a [StateError] if the cut or the layer is missing.
Layer requireLayer(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  if (requireCut(project, cutId).layers.byId(layerId) case final layer?) {
    return layer;
  }

  throw StateError('Layer not found in cut $cutId: $layerId');
}

/// The whole ATTACH GROUP [layerId] belongs to, inside [cutId]'s cut —
/// with the track and cut that were walked to find it.
///
/// 🚨ONE LAW, and it had been written twice. Both link-group commands
/// (링크 복제 and 독립시키기) opened with the same eight lines: find the
/// cut, find the layer, resolve its attach BASE, take the group's rows,
/// and throw when none comes back. Neither of them is about
/// resolving a group — they are about what to do with one — and a second
/// copy of a lookup that throws is where the two messages drift.
///
/// ⚠️A group is never legitimately empty: [attachBaseIdOf] answers the
/// layer's own id when it is not attached to anything, so the group
/// always holds at least that layer. An empty one means the base names a
/// layer this cut does not have.
({Track track, Cut cut, LayerId baseId, List<Layer> members})
requireAttachedGroup(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  final position = requireCutPosition(project, cutId);
  final source = requireLayer(project, cutId: cutId, layerId: layerId);
  final baseId = attachBaseIdOf(source);
  final members = attachedGroupMembers(baseId, position.cut.layers);
  if (members.isEmpty) {
    throw StateError('Attach base not found: $baseId');
  }
  return (
    track: position.track,
    cut: position.cut,
    baseId: baseId,
    members: members,
  );
}

/// The exposure BLOCK starting at [blockStartIndex] on [layer] — the one a
/// memo is addressed to. Throws when no block starts there, and when the
/// cell is a GHOST: a ghost exposure is rederived by the run pass, so a
/// memo written on it would be gone on the next derive. The repository's
/// write and the coordinator's pre-history check both ask this before
/// touching a memo, in these words.
TimelineExposure requireMemoBlockAt(Layer layer, int blockStartIndex) {
  final entry = layer.timeline[blockStartIndex];
  if (entry == null || !entry.isDrawing) {
    throw StateError(
      'No exposure block starts at $blockStartIndex on ${layer.id}.',
    );
  }
  if (entry.ghost) {
    throw StateError(
      'A ghost exposure is rederived, so it cannot hold a memo '
      '(${layer.id} at $blockStartIndex).',
    );
  }
  return entry;
}

/// The cut holding [layerId], or null for a track's own rows (and
/// unknown ids). Layer ids are globally unique: a cut of any timeline
/// ([Project.tracksOfEveryTimeline]).
///
/// The cut stood in ([standing] — null for an asker that stands in none) is
/// looked in first, for nearly every row asked about is one of its own: a
/// project is made anew by every write, and the row of a cut far into a
/// film was a look past every cut before it.
///
/// Found by the looks that find the layer ([_RowsAnywhere]). ↩️It walked
/// the rows of every cut for itself at each ask, and the rail asks it of
/// each of its rows at every cut stood in, a track's own past the whole
/// film: 🔬on Surface, 1500 cuts, the frame the last were stood in by
/// took 114–160 ms, and 25 with this (저장 2026-12-28).
CutId? cutIdOfLayer(
  Project project,
  LayerId layerId, {
  required CutId? standing,
}) => _rowAnywhere(project, layerId, standing: standing)?.cut?.id;

/// The cut an edit of [layerId] is WRITTEN in: the cut that holds it, stood
/// in or not — and [standing], the cut the edit is made from, for a row no
/// cut holds (a track's own row) or an id no row answers to. Null only for
/// such a row with nothing stood in: a gap.
///
/// 🗣️I-89-Q23 (유저 2026-10-16): 「강제로 서있게해서 고치는건 유저에게
/// 선택지가 제공안되는거라 불편함. 안서고 고치고싶을때의 대응이 안되기때문
/// … 안서고 고친다는게 이번에 처음 생기니 다른곳에서도 쓸수있으니 제대로
/// 모듈/법통일」 — the line a header graph draws for a cut not stood in is
/// edited there, where it is. ↩️The rows the storyboard presses under any
/// cut (I-73) found their cut this way already, each writing the find out:
/// two controllers, the head walk, six of the session's verbs and the
/// camera row's lanes. They ask here, with the lane verbs.
CutId? cutWritingRow(
  Project project,
  LayerId layerId, {
  required CutId? standing,
}) => cutIdOfLayer(project, layerId, standing: standing) ?? standing;

/// The cut itself that [cutWritingRow] names — null in a gap, and for a cut
/// no track holds.
///
/// ↩️The stack and the pose space below, the lane verbs and the pixel verbs
/// each looked the id up for itself.
Cut? cutHoldingTheWriteOf(
  Project project,
  LayerId layerId, {
  required CutId? standing,
}) {
  final cutId = cutWritingRow(project, layerId, standing: standing);
  return cutId == null ? null : cutPositionOf(project, cutId)?.cut;
}

/// The stack [layerId]'s row stands in — the layers of the cut writing it
/// ([cutWritingRow]), wherever that is: the storyboard's rail presses the
/// conte rows of cuts that are not the one stood in (I-73). Null in a gap.
/// What a fold asks of the row's attach group ([groupFoldOpen]).
List<Layer>? stackWritingRow(
  Project project,
  LayerId layerId, {
  required CutId? standing,
}) => cutHoldingTheWriteOf(project, layerId, standing: standing)?.layers;

/// [attachRowWearsBaseComposite] asked of the cut holding [layer], wherever
/// it is — what a lane verb names a row by id from. A track's own row, which
/// no cut holds, wears nothing of a base's. [standing] as [cutIdOfLayer]
/// takes it.
bool rowWearsBaseComposite(
  Project project,
  Layer layer, {
  required CutId? standing,
}) {
  final cutId = cutIdOfLayer(project, layer.id, standing: standing);
  final cut = cutId == null ? null : cutPositionOf(project, cutId)?.cut;
  return cut != null && attachRowWearsBaseComposite(layer, cut.layers);
}

/// The space [layer] is posed in ([LayerKind.poseSpace]): the project's
/// shot, or the canvas of the cut writing it ([cutWritingRow]) — null for a
/// cut's row with no cut to be posed in.
///
/// ↩️Three readers asked the cut stood in for the canvas (I-89-Q23), and
/// one required it — a row posed in the shot threw in a gap.
CanvasSize? rowPoseSpace(
  Project project,
  Layer layer, {
  required CutId? standing,
}) => layer.kind.poseSpace(
  shot: project.cameraSize,
  canvas: cutHoldingTheWriteOf(
    project,
    layer.id,
    standing: standing,
  )?.canvasSize,
);

/// The rows that use ([cutId], [layerId])'s cels besides it — its 겸용
/// siblings in other cuts and its link-duplicated twins in its own — each as
/// [laid] has it, where the step that asks lays that row too; none for a row
/// linked with no other.
///
/// 🚨WHO HOLDS A ROW'S BANK, ASKED IN ONE PLACE: whether another row still
/// shows a cel is asked of these ([celBankLanesOf]), and a write of the bank
/// is written to these (`UpdateLayerTimelineCommand`). ↩️Each counted for
/// itself, and a fix of one left the other as it was (상담 2027-01-01).
///
/// ⛔A 동기컷 is ONE cut (I-150-Q3: 「실질 같은컷 취급」): not the row itself
/// in the sync's other cuts ([LayerLinkRegistry.linkedBeyondItsSync]), and
/// another row once however many timelines show it ([eachSyncOnce]) — what
/// is written to the one is laid on the others whole as the step ends
/// ([projectWithItsSyncsAligned]), and until then they stand as before it.
/// ↩️They were asked, and showed it still: no cel such a cut let go of ever
/// left its bank, and no panel of its conte went to another cut.
List<({CutId cutId, Layer layer})> rowsOfItsBankBeside(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  Map<LayerId, Layer> laid = const {},
}) {
  final others = project.linkRegistry.linkedBeyondItsSync(
    cutId: cutId,
    layerId: layerId,
  );
  if (others.isEmpty) {
    return const [];
  }
  final once = project.linkRegistry.syncs.isEmpty
      ? null
      : eachSyncOnce(project, [
          for (final member in others) member.cutId,
        ], standing: cutId);
  return [
    for (final member in others)
      if (once == null || once.contains(member.cutId))
        (
          cutId: member.cutId,
          layer:
              laid[member.layerId] ??
              requireLayer(
                project,
                cutId: member.cutId,
                layerId: member.layerId,
              ),
        ),
  ];
}

/// [cuts] with each 동기컷 among them once: as the cut [standing], else the
/// one in the timeline open — whose content the others take
/// ([projectWithItsSyncsAligned]) — else the sync's first, as that law reads
/// them.
Set<CutId> eachSyncOnce(
  Project project,
  Iterable<CutId> cuts, {
  required CutId standing,
}) {
  final registry = project.linkRegistry;
  late final open = {
    for (final track in project.tracks)
      for (final cut in track.cuts) cut.id,
  };
  final asked = cuts.toSet();
  CutId once(CutId cut) {
    final same = [
      for (final shown in registry.syncOf(cut)?.cuts ?? [cut])
        if (asked.contains(shown)) shown,
    ];
    return same.length == 1
        ? cut
        : same.contains(standing)
        ? standing
        : same.where(open.contains).firstOrNull ?? same.first;
  }

  return {for (final cut in asked) once(cut)};
}

/// The lanes of every OTHER use of ([cutId], [layerId])'s cel bank
/// ([rowsOfItsBankBeside]), or [CelBankLanes.unshared] when the row is not
/// linked (F-136).
///
/// Each as its cut SHOWS it ([attachedRowAsShown]): a synced row keeps no
/// blocks of its own and shows its cels by its base's. ↩️Asked for its own
/// it showed none, and a block of the row linked with it, let go of its
/// base, took the cel from under it — carried onto another row, or deleted
/// with what was drawn there (01-01, 1.0.1 too).
CelBankLanes celBankLanesOf(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  Map<LayerId, Layer> laid = const {},
}) {
  final others = rowsOfItsBankBeside(
    project,
    cutId: cutId,
    layerId: layerId,
    laid: laid,
  );
  return others.isEmpty
      ? CelBankLanes.unshared
      : CelBankLanes(
          [
            for (final (:cutId, :layer) in others)
              if (isSyncedAttachedLayer(layer))
                attachedRowAsShown(layer, [
                  for (final row in requireCut(project, cutId).layers)
                    laid[row.id] ?? row,
                ]).timeline
              else
                layer.timeline,
          ],
          rows: {for (final (cutId: _, :layer) in others) layer.id},
        );
}

/// [celBankLanesOf] the row [layerId] in the cut it is in, [standing] the
/// one stood in — or [CelBankLanes.unshared] for a track's own row, whose
/// bank is nobody else's.
///
/// ↩️It was asked of the cut stood in: under a band over the track's conte
/// (I-73-cross-cut-sweep) the row is in another, and is linked with nothing
/// there — so a panel deleted in one took its picture from the cut linked
/// with it (2027-01-01).
CelBankLanes celBankLanesOfRow(
  Project project,
  LayerId layerId, {
  required CutId? standing,
  Map<LayerId, Layer> laid = const {},
}) => switch (cutIdOfLayer(project, layerId, standing: standing)) {
  final cutId? => celBankLanesOf(
    project,
    cutId: cutId,
    layerId: layerId,
    laid: laid,
  ),
  null => CelBankLanes.unshared,
};

/// Which cel the row [layerId] has under the id [cel], to be told from
/// others: the same one where the id is and the rows keep their pictures at
/// one home ([LayerLinkRegistry.canonicalOf]) — [standing] as [cutIdOfLayer]
/// takes it.
///
/// ⛔Never by the id alone. Rows that were linked keep the ids they had once
/// the link is cut (`UnlinkLayerCommand`), each of a cel of its own from
/// then on. ↩️What a hand held on the second of two such rows was taken as
/// held on the first, by the id they share, and a Delete took layers of it
/// nobody had selected (F-759, 검증 2027-01-01).
CelOnRow celOnRow(
  Project project,
  LayerId layerId,
  FrameId cel, {
  required CutId? standing,
}) => (
  home: switch (cutIdOfLayer(project, layerId, standing: standing)) {
    final cutId? =>
      project.linkRegistry
              .groupOf(cutId: cutId, layerId: layerId)
              ?.canonical
              .layerId ??
          layerId,
    null => layerId,
  },
  cel: cel,
);

/// A cel by the row its pictures are kept under and its id ([celOnRow]).
typedef CelOnRow = ({LayerId home, FrameId cel});

/// The cel [cel] of the row [layerId] as it would be told of by each row
/// that shares it, were that row the home of its own pictures ([celOnRow]):
/// what is kept of a cel under all of these is found again from every one of
/// them after its link is cut, or the home's row is gone.
Iterable<CelOnRow> celOnEachRowSharing(
  Project project,
  LayerId layerId,
  FrameId cel, {
  required CutId? standing,
}) => [
  for (final row in {
    layerId,
    ...celBankLanesOfRow(project, layerId, standing: standing).rows,
  })
    (home: row, cel: cel),
];

/// The rows one step lays, each less the cels the step orphaned
/// ([layerLeavingWhatItOrphaned]) — asked of its bank as the whole step
/// leaves it: a cel one of two linked rows lets go of is the other's where
/// it takes it in the same step, and gone where both let go of it.
///
/// ↩️Each row asked the other's lane as it stood before the step: a linked
/// paste swept the block it had just laid, its picture with it, and a cel
/// deleted from both rows at once stayed in their bank, shown nowhere
/// (상담 2027-01-01).
List<({Layer before, Layer after})> leavingWhatTheyOrphaned(
  Project project,
  List<({Layer before, Layer after})> edits, {
  required CutId? standing,
}) {
  final laid = {for (final (before: _, :after) in edits) after.id: after};
  return [
    for (final (:before, :after) in edits)
      (
        before: before,
        after: layerLeavingWhatItOrphaned(
          before,
          after,
          bank: celBankLanesOfRow(
            project,
            before.id,
            standing: standing,
            laid: laid,
          ),
        ),
      ),
  ];
}

/// The pictures of the cels [rows] — rows of one link group — name, each
/// once: what is theirs of the bank the group keeps its cels in.
///
/// ⚠️Of EVERY row, never of one for all: a row riding a base names the
/// mirrors of the cels its own cut has shown, and a cel another cut's names
/// is in the bank as well. ↩️A cut deleted, or let go of its links, handed
/// on what one row named, and the drawings of the others' went with it
/// (12-31, 1.0.1 too).
Set<PictureId> picturesOfLinkedRows(
  Project project,
  Iterable<LayerLinkMember> rows,
) => {
  for (final row in rows)
    ...requireLayer(
      project,
      cutId: row.cutId,
      layerId: row.layerId,
    ).frames.expand(picturesOf),
};

/// What ([cutId], [attached])'s link group says about its mirror cels
/// ([AttachedMirrorGroup]) — null when no other row is linked to it.
///
/// ⚠️Read by the write normalization, which sees a project between a
/// command's writes: a member whose row is not there yet (or any more) is
/// passed over, not required.
AttachedMirrorGroup? attachedMirrorGroupOf(
  Project project, {
  required CutId cutId,
  required Layer attached,
}) {
  final group = project.linkRegistry.groupOf(
    cutId: cutId,
    layerId: attached.id,
  );
  if (group == null) {
    return null;
  }
  return (
    mintedUnder: group.canonical.layerId,
    others: [
      for (final member in group.members)
        if (member.cutId != cutId || member.layerId != attached.id)
          ?cutPositionOf(project, member.cutId)?.cut.layers.byId(
            member.layerId,
          ),
    ],
  );
}

/// Returns the layer matching [layerId] anywhere in [project] — cut layers
/// AND the tracks' track-owned SE rows (the same reach as the repository's
/// updateLayerAnywhere seam). Layer ids are globally unique, so the flag
/// commands (mark/timesheet/clip) resolve through this instead of
/// the cut-scoped [requireLayer], which track SE rows are not in.
/// [requireLayerAnywhere] that answers null instead of throwing — for the
/// read paths (the storyboard's row-addressed editors) where a stale id is
/// a no-op, not a crash.
Layer? layerAnywhereOrNull(Project project, LayerId layerId) =>
    _rowAnywhere(project, layerId)?.row;

/// A row and the cut it stands in — none for a track's own.
typedef _RowAnywhere = ({Layer row, Cut? cut});

/// The row of [layerId] anywhere in [project], and where it stands
/// ([layerAnywhereOrNull], [cutIdOfLayer]) — null for an id nobody
/// answers to.
_RowAnywhere? _rowAnywhere(
  Project project,
  LayerId layerId, {
  CutId? standing,
}) => (_rowsAnywhere[project] ??= _RowsAnywhere()).byId(
  project,
  layerId,
  standing: standing,
);

/// What [_rowAnywhere] found of each project instance — held weakly: it
/// goes when the project does.
///
/// 🔬Kept a project — [cutPositionOf]'s law: a project is never changed,
/// only made anew, so what was found of it stays true for as long as it
/// lives. ↩️Each ask walked every row of every track: the conte rail asks it
/// of each conte seat's head (its fx state, `RowWrittenById.rowWrittenById`)
/// several times a build, and builds at every zoom step. 🔬Surface Pro 11,
/// the user's OP (300 seats, 360 rows), profile (검증 12-08): this walk under
/// `_conteSeatShown`, 19–27% of a zoom frame's layout (F-658, 유저
/// 2026-12-08: 「콘티패널 줌 … 느리고」).
final Expando<_RowsAnywhere> _rowsAnywhere = Expando('rows anywhere');

/// The rows looked for in one project, by id: each LOOKED for along the
/// stacks until the looks have passed as many as the project holds, and
/// every row put by id from then on.
///
/// 🔬A project is made anew by every write, and most are asked for the heads
/// of a few seats, which stand in the first cuts. ↩️The first ask put every
/// row by id — at 1500 cuts 13–16 ms of a hand's one long frame (검증/서피스,
/// 2026-12-24, card a-cut-hand-still-walks-every-cut-of-a-long-film), where
/// one look the whole way is a quarter of the putting (test VM). A look for
/// each of many would be a walk each: a head edit asks for its row in every
/// cut.
final class _RowsAnywhere {
  final Map<LayerId, _RowAnywhere?> _looked = {};
  int _passed = 0;
  Map<LayerId, _RowAnywhere>? _all;

  _RowAnywhere? byId(Project project, LayerId layerId, {CutId? standing}) {
    if (_all case final all?) {
      return all[layerId];
    }
    if (_looked.containsKey(layerId)) {
      return _looked[layerId];
    }
    final stoodIn = standing == null
        ? null
        : cutPositionOf(project, standing)?.cut;
    if (stoodIn?.layers.byId(layerId) case final row?) {
      return _looked[layerId] = (row: row, cut: stoodIn);
    }
    if (_passed >= _stacksIn(project)) {
      return (_all = _putById(project))[layerId];
    }
    return _looked[layerId] = _look(project, layerId);
  }

  /// The first row of [layerId] the walk meets ([projectRowStacks]).
  _RowAnywhere? _look(Project project, LayerId layerId) {
    for (final stack in projectRowStacks(project)) {
      _passed += 1;
      if (stack.rows.byId(layerId) case final row?) {
        return (row: row, cut: stack.cut);
      }
    }
    return null;
  }

  /// How many stacks [projectRowStacks] walks: a track's own, and its cuts'.
  static int _stacksIn(Project project) => project.tracksOfEveryTimeline.fold(
    0,
    (stacks, track) => stacks + 1 + track.cuts.length,
  );

  /// Every row of [project] by id, each the first of that id the walk
  /// meets.
  static Map<LayerId, _RowAnywhere> _putById(Project project) {
    final found = <LayerId, _RowAnywhere>{};
    for (final (:rows, :cut, track: _) in projectRowStacks(project)) {
      for (final row in rows) {
        found.putIfAbsent(row.id, () => (row: row, cut: cut));
      }
    }
    return found;
  }
}

/// Every layer [project] holds, wherever it lives: each track's own SE
/// rows, its transition row, then every cut's layers — in that order, which
/// is the order [layerAnywhereOrNull] finds by.
///
/// 🚨★★★ONE WALK FOR 「every layer in the project」 (F-131, 2026-09-15). It
/// was written out three times — finding a layer by id, collecting the ids
/// in use, editing a layer by id — and the collecting one walked CUT layers
/// only. So a new row could be minted the id of a track SE row (both came
/// from one counter, which began again with every session), and the finder,
/// which checks SE rows first, then sent the new row's writes to the SE row:
/// frames and an attach arrow appeared on S3. The finder and the collector
/// read this walk now. [updateLayerAnywhere] rebuilds the tree and cannot,
/// so its reach is pinned against this walk by test.
///
/// The walk itself is [projectRowStacks]: a caller that also needs what
/// holds each layer reads [projectLayersWithOwners], rather than walking a
/// fourth time.
Iterable<Layer> projectLayersAnywhere(Project project) =>
    projectLayersWithOwners(project).map((owned) => owned.layer);

/// Every effect [project] holds — each track's own chain and every row's
/// ([projectLayersAnywhere]): what the open door asks of the plugins this
/// device has not (`InstalledFxPlugins.missingFrom`) and of the kinds this
/// build has no word for (`unreadPartsOf`).
Iterable<LayerEffect> projectEffectsAnywhere(Project project) sync* {
  for (final track in project.tracksOfEveryTimeline) {
    yield* track.effects;
  }
  for (final row in projectLayersAnywhere(project)) {
    yield* row.effects;
  }
}

/// [projectLayersAnywhere] with what holds each layer: its track, and its
/// cut — null for the track's own SE and transition rows.
Iterable<({Track track, Cut? cut, Layer layer})> projectLayersWithOwners(
  Project project,
) sync* {
  for (final (:track, :cut, :rows) in projectRowStacks(project)) {
    for (final layer in rows) {
      yield (track: track, cut: cut, layer: layer);
    }
  }
}

/// [projectLayersWithOwners] a STACK at a time — a track's own rows, then
/// each cut's: what is asked of a cut's rows together, or kept on their
/// list, which every copy of the cut that left them alone hands on.
Iterable<({Track track, Cut? cut, List<Layer> rows})> projectRowStacks(
  Project project,
) sync* {
  for (final track in project.tracksOfEveryTimeline) {
    yield (
      track: track,
      cut: null,
      rows: [...track.seLayers, track.transitionLayer],
    );
    for (final cut in track.cuts) {
      yield (track: track, cut: cut, rows: cut.layers);
    }
  }
}

Layer requireLayerAnywhere(Project project, LayerId layerId) {
  // The TRANSITION row is track-owned too, and it reaches a cut's row
  // list as a display clone — so an id arriving here from the rows the
  // user can see may well be that one; [layerAnywhereOrNull] walks them all.
  final layer = layerAnywhereOrNull(project, layerId);
  if (layer == null) {
    throw StateError('Layer not found: $layerId');
  }
  return layer;
}

/// [rowId]'s twirls wherever its row is — a track's own row's
/// ([trackRowTwirlsOf]: the V row's, by its lane carrier, are its
/// track's), else a layer row's own (F-360); null where no row is.
RowTwirls? rowTwirlsOf(Project project, LayerId rowId) {
  if (trackRowTwirlsOf(project, rowId) case final own?) {
    return own;
  }
  final row = layerAnywhereOrNull(project, rowId);
  return row == null
      ? null
      : (
          lanesExpanded: row.lanesExpanded,
          expandedLaneGroups: row.expandedLaneGroups,
        );
}

/// Whether a file of this [kind] can hold sound at all.
///
/// 🚨★★★**A MOVIE HAS A SOUNDTRACK. A STILL DOES NOT.** That is a fact about
/// the formats, not a preference — a PNG has nowhere to put an audio track —
/// and it is the whole rule behind which pool entries the conform is offered.
///
/// 🪦What stood here before was `kind == audio`, and it was a SCAR. A conform
/// used to read the whole container into a `Uint8List` before any decoder
/// saw it, so warming a pool blind meant a 3GB reference video read into
/// memory on every project open — the filter made that stop, and it also
/// made a movie's sound unreachable. 「The importer cannot see video audio」
/// stood as a bug for months while its cause sat here looking like a
/// decision. The cause is gone: the decoder takes a path plus a span
/// ([MediaByteSource.span]), and the identity check in front of it streams.
///
/// ⛔Dropping the filter ENTIRELY was the first attempt and it was wrong in
/// the other direction: a still with no conform can never match one, so
/// every open would fingerprint every PNG and PDF in the pool, forever, to
/// learn what its format already says. A predicate rather than the old
/// inline test, so a new kind has to answer this instead of inheriting an
/// answer nobody chose for it.
bool mediaKindCanCarrySound(MediaAssetKind kind) => switch (kind) {
  MediaAssetKind.audio || MediaAssetKind.video => true,
  MediaAssetKind.image || MediaAssetKind.pdf => false,
};

/// Every path in [project] the audio conform can serve: the SE clips, which
/// are sound by construction, plus the pool entries whose kind can hold it —
/// a movie among them, because a movie has a soundtrack.
Set<String> projectAudioSourcePaths(Project project) => {
  for (final track in project.tracks)
    for (final layer in track.seLayers)
      for (final clip in layer.audioClips) clip.filePath,
  for (final asset in project.mediaAssets)
    if (mediaKindCanCarrySound(asset.kind)) asset.path,
};

/// Every pool path whose bytes the project should carry.
///
/// ONE question: the asset's own [MediaAsset.carried], where the import
/// window's copy-or-reference answer lives. The kind once chose the DEFAULT
/// of that answer at import — a ceiling until 2026-08-14, a default until
/// 2026-09-16, nothing since (the decisions are on `seedImportSettings`). A
/// sound left outside on purpose, because the original is shared with
/// another tool, stays outside.
///
/// ⚠️ The POOL only. SE clips reference audio by path and are warmed by
/// [projectAudioSourcePaths], but a clip is not a registration — what the
/// project stores is what the pool holds, and a clip pointing at an
/// unregistered file stays a reference like any other.
Set<String> projectArchivedMediaPaths(Project project) => {
  for (final carry in projectMediaCarries(project).keys) carry.poolPath,
};

/// [projectArchivedMediaPaths] as the carries themselves — what the save
/// streams, and what each one's bytes are named from ([MediaAsset.carry]) —
/// and the file each was taken from.
Map<MediaCarry, KeptFrom> projectMediaCarries(Project project) => {
  // `carried` is the whole answer now. It used to be ANDed with the kind,
  // which meant a movie the user had explicitly asked the project to hold
  // was dropped on the way to the archive — the flag said yes and the save
  // said no, with nothing on screen explaining the disagreement.
  for (final asset in project.mediaAssets)
    ?asset.carry: asset.keptFrom,
};

// 🪦`projectMediaCarryOf` stood here: [Project.mediaAssetByPath] with its
// own loop, `?.carry` at the end (audit 09-25). The carry the pool names at
// a path is `project.mediaAssetByPath(path)?.carry` — see
// `ProjectFile.mediaCarryFor` for why it is the pool's answer and not the
// path's.

/// Every layer id the project already holds, as raw strings.
///
/// The set a MINT is checked against: a counter alone cannot answer
/// "is this id free?", because the project can arrive from disk holding
/// ids the counter never issued. One walk, handed to a caller minting
/// many ids so it does not re-walk per id.
///
/// ⚠️The walk is [projectLayersAnywhere] — the tracks' SE and transition
/// rows included. Until F-131 this set held cut layers only, and a mint
/// checked against it could hand out an SE row's id.
Set<String> projectLayerIdValues(Project project) => {
  for (final layer in projectLayersAnywhere(project)) layer.id.value,
};
