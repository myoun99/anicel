import '../../models/brush_frame_key.dart';
import '../../models/cut_id.dart';
import '../../models/cut_sync.dart';
import '../../models/frame_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../project_lookup.dart' show picturesOfLinkedRows;

/// A stored cel moved: from the address it was kept at, to the one taking
/// it over.
typedef CelRekey = (BrushFrameKey from, BrushFrameKey to);

/// What the link table keeps once cuts leave ([linksWithoutCuts]), and what
/// moves so the pictures keep routing.
typedef LinksLeft = ({LayerLinkRegistry registry, List<CelRekey> rekeys});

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
/// The SYNCS ([CutSync]) the same way: the cuts gone leave theirs, and a
/// sync left with one is a cut of its own again. (Its sheets' handwriting
/// goes on with the step: `sheetsHandedOn`.)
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
  for (final sync in project.linkRegistry.syncs) {
    final left = [
      for (final cut in sync.cuts)
        if (!gone.contains(cut)) cut,
    ];
    if (left.length >= 2) {
      syncs.add(sync.copyWith(cuts: left));
    }
  }
  return (
    registry: project.linkRegistry.copyWith(groups: groups, syncs: syncs),
    rekeys: rekeys,
  );
}
