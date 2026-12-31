import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/cut_sync.dart';
import '../../models/cut_sync_alignment.dart' show sheetInkKeyOfCut;
import '../../models/frame_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../brush_frame_store.dart';
import '../project_lookup.dart' show picturesOfLinkedRows;

/// A stored cel moved: from the address it was kept at, to the one taking
/// it over.
typedef CelRekey = (BrushFrameKey from, BrushFrameKey to);

/// A 동기컷's sheets moved: the handwriting kept under [from] — its sync's
/// canonical cut, gone — kept under [to], the cut that takes it over
/// ([CutSync.canonical]).
typedef SheetInkMove = (CutId from, CutId to);

/// What the link table keeps once cuts leave ([linksWithoutCuts]), and what
/// moves so the pictures and the sheets keep routing.
typedef LinksLeft = ({
  LayerLinkRegistry registry,
  List<CelRekey> rekeys,
  List<SheetInkMove> inkMoves,
});

/// 링크 정리 — WHAT THE LINK GROUPS KEEP ONCE THE ROWS [gone] SAYS LEAVE:
/// each of them removed, a group left with one dissolved. A group whose
/// CANONICAL member leaves promotes its first survivor, and the group's
/// cels re-key onto it ([rekeys]) so pixels keep routing — a lone survivor
/// too, or its now self-resolving reads find nothing. Survivors keep their
/// order, so the promoted canonical is exactly the one re-keyed onto.
///
/// 🚨EVERY DOOR A ROW LEAVES ITS GROUP BY ASKS THIS before it goes: a cut
/// ([linksWithoutCuts]), a timeline with its cuts, and a row by itself
/// (`DeleteLayerCommand`). ↩️A row by itself did not: it took its whole
/// group with it, until 🗣️Q1 2026-11-23 「그 줄만 지운다」 left the other
/// uses of it in its cut — and the one the pictures were kept under gone,
/// they stood with nothing on any of their cels (1.0.1, found 01-01).
({List<LayerLinkGroup> groups, List<CelRekey> rekeys}) linkGroupsWithout(
  Project project,
  bool Function(LayerLinkMember row) gone,
) {
  final groups = <LayerLinkGroup>[];
  final rekeys = <CelRekey>[];
  for (final group in project.linkRegistry.groups) {
    final survivors = [
      for (final member in group.members)
        if (!gone(member)) member,
    ];
    if (survivors.length >= 2) {
      groups.add(group.copyWith(members: survivors));
    }
    final canonical = group.canonical;
    if (survivors.isEmpty || !gone(canonical)) {
      continue;
    }
    final promoted = survivors.first;
    BrushFrameKey under(LayerLinkMember row, PictureId picture) =>
        BrushFrameKey(
          projectId: project.id,
          trackId: row.trackId,
          cutId: row.cutId,
          layerId: row.layerId,
          pictureId: picture,
        );
    for (final picture in picturesOfLinkedRows(project, group.members)) {
      rekeys.add((under(canonical, picture), under(promoted, picture)));
    }
  }
  return (groups: groups, rekeys: rekeys);
}

/// WHAT THE LINK TABLE KEEPS ONCE [gone] CUTS LEAVE: the groups without
/// their rows ([linkGroupsWithout]).
///
/// The SYNCS ([CutSync]) the same way: the cuts gone leave theirs, a sync
/// left with one is a cut of its own again, and a sync whose CANONICAL
/// leaves gives its sheets' handwriting to its first survivor
/// ([inkMoves]) — the paper the others were writing on.
///
/// ⛔Dead members must never linger in the table: mirror fan-outs would hit
/// missing layers. A cut deleted (`DeleteCutCommand`) and a timeline deleted
/// (I-150) leave the same way. The write gate holds that of every row
/// (`projectWithItsLinksStanding`) and moves no cel; a cut leaving is swept
/// here, ahead of it, for the pictures it has to hand on.
LinksLeft linksWithoutCuts(Project project, Set<CutId> gone) {
  final (:groups, :rekeys) = linkGroupsWithout(
    project,
    (row) => gone.contains(row.cutId),
  );
  final syncs = <CutSync>[];
  final inkMoves = <SheetInkMove>[];
  for (final sync in project.linkRegistry.syncs) {
    final left = [
      for (final cut in sync.cuts)
        if (!gone.contains(cut)) cut,
    ];
    if (left.length >= 2) {
      syncs.add(sync.copyWith(cuts: left));
    }
    if (left.isNotEmpty && gone.contains(sync.canonical)) {
      inkMoves.add((sync.canonical, left.first));
    }
  }
  return (
    registry: project.linkRegistry.copyWith(groups: groups, syncs: syncs),
    rekeys: rekeys,
    inkMoves: inkMoves,
  );
}

/// [moves] made in each of [stores]: every sheet ink a gone canonical kept —
/// a conte block's, a timesheet page's — kept under the cut taking it over,
/// the same block, the same page ([sheetInkKeyOfCut]). A store holding no
/// such ink is left as it was. Answers what each store laid, for the undo to
/// take back.
List<CelsLaid> moveSheetInk(
  Iterable<BrushFrameStore> stores,
  List<SheetInkMove> moves,
) => [
  if (moves.isNotEmpty)
    for (final store in stores)
      store.rekeyFrames([
        for (final (from, to) in moves)
          for (final key in store.celKeysOfCut(from))
            if (sheetInkKeyOfCut(key, to) case final moved?) (key, moved),
      ]),
];
