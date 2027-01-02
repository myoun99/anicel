/// MAKING and UNMAKING an attach relationship (P3 「붙이고 뗀다」) — the
/// model half.
///
/// [attached_layer_resolve.dart] answers what an attach row LOOKS like while
/// it rides a base. This file answers the two structural questions either
/// side of that:
///
/// * **May this row ride that base's timing?** A SYNCED row has no timeline
///   of its own — the base's exposures are the row's — so mounting one over
///   an existing row can only be lossless when the two already agree. That
///   agreement is [attachExposureShape], and it decides SYNCED vs FREE.
/// * **What is the row once it stops riding?** A SYNCED row's timing lives
///   on the base, so detaching has to BAKE it: the derived timeline becomes
///   the row's own. Its pose and FX do NOT bake (user 2026-08-07: "일단은
///   그렇게") — the row visibly jumps, and that is the intended price.
library;

import 'attached_layer_resolve.dart';
import 'attached_mode.dart';
import 'attached_placement.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'timeline_exposure.dart';
import 'timeline_repeat.dart';

/// One row's exposure SHAPE — what a SYNCED mount has to agree on.
///
/// Per AUTHORED drawing block, in frame order: where it starts, how long it
/// holds, and which earlier block shares its cel ([celOrdinal] = the index
/// of that cel's first appearance in this list).
///
/// What it deliberately ignores: the cels' identities (the two rows draw
/// different pictures — that is the point), the inbetween dots, the memos,
/// and the GHOSTS a repeat/hold edge derives (a ghost is not authored
/// timing; the mirror row wears the base's tail anyway).
///
/// Why the reuse pattern belongs in the shape: the links are keyed by BASE
/// CEL, so a base exposing one cel twice makes the attach row expose ONE
/// cel twice as well — that is exactly what cell-level links mean. If the
/// row's two blocks held different pictures, one of them would have no link
/// to live in and would go dark. Counting the pattern as part of the shape
/// turns that silent loss into a FREE mount instead.
List<({int start, int length, int celOrdinal})> attachExposureShape(
  Layer layer,
) {
  final shape = <({int start, int length, int celOrdinal})>[];
  final firstSeen = <FrameId, int>{};
  for (final entry in layer.timeline.entries) {
    final exposure = entry.value;
    final frameId = exposure.frameId;
    final length = exposure.length;
    if (!exposure.isDrawing || exposure.ghost || frameId == null ||
        length == null) {
      continue;
    }
    final ordinal = firstSeen.putIfAbsent(frameId, () => shape.length);
    shape.add((start: entry.key, length: length, celOrdinal: ordinal));
  }
  return shape;
}

/// The cell links a SYNCED mount of [row] onto [base] would store — or null
/// when the two shapes disagree, which is the whole SYNCED/FREE decision.
///
/// COMPLETENESS is the contract: every non-ghost base cel gets a link.
/// A link the mount forgets does not stay forgotten — the repository's
/// always-mirror normalization mints a fresh EMPTY cel for it on the next
/// write, and an empty mirror cel published in silence is the hazard this
/// pairing exists to avoid.
Map<FrameId, FrameId>? attachedLinksForMount({
  required Layer row,
  required Layer base,
}) {
  final rowShape = attachExposureShape(row);
  final baseShape = attachExposureShape(base);
  if (rowShape.length != baseShape.length) {
    return null;
  }
  final rowCels = _blockCelIds(row);
  final baseCels = _blockCelIds(base);
  final links = <FrameId, FrameId>{};
  for (var index = 0; index < baseShape.length; index += 1) {
    if (rowShape[index].start != baseShape[index].start ||
        rowShape[index].length != baseShape[index].length ||
        rowShape[index].celOrdinal != baseShape[index].celOrdinal) {
      return null;
    }
    links[baseCels[index]] = rowCels[index];
  }
  return links;
}

/// The cell links [row], a FREE attach row of [base]'s, takes as it turns
/// SYNCED — or null where it cannot: its blocks are not the base's
/// ([attachedLinksForMount]), and the base's exposures would stand in their
/// place with its pictures unseen under them.
///
/// A row holding nothing has nothing to stand in the place of. It takes no
/// link here and the mirror gives it every one, as it gives a row born
/// synced (`FoldersAndAttachments.addAttachedLayer`). ⛔Not the mount's
/// answer: an empty row dragged onto a base mounts FREE (유저 2026-08-07),
/// where nobody asked for the base's timing — here that is what was asked.
Map<FrameId, FrameId>? attachedLinksForSync({
  required Layer row,
  required Layer base,
}) => row.timeline.isEmpty
    ? const {}
    : attachedLinksForMount(row: row, base: base);

/// Whether rows linked with one another ride synced, each by its own of
/// [links] ([attachedLinksForMount]) — null for one that cannot.
///
/// A synced row's cel is the picture ON a cel of its base (F-278), and the
/// rows of one link are one there: where two show another each over one cel
/// of the base, none is synced, as where a row shows two over it itself
/// ([attachExposureShape]). ↩️Both rode with the one they had, and a copy of
/// their cuts showed the one's in both (2027-01-02).
bool rideSyncedTogether(Iterable<Map<FrameId, FrameId>?> links) {
  final on = <FrameId, FrameId>{};
  return links.every(
    (each) =>
        each != null &&
        each.entries.every(
          (link) => (on[link.key] ??= link.value) == link.value,
        ),
  );
}

/// The cel each authored block of [layer] exposes, in frame order (parallel
/// to [attachExposureShape]).
List<FrameId> _blockCelIds(Layer layer) {
  return [
    for (final entry in layer.timeline.entries)
      if (entry.value.isDrawing &&
          !entry.value.ghost &&
          entry.value.frameId != null &&
          entry.value.length != null)
        entry.value.frameId!,
  ];
}

/// Whether [row] could become an attach row of [base] at all — the kind
/// gate, asked before any timing question.
///
/// Bases are drawing rows and attaches never nest ([canCarryAttachedLayers]).
/// On the riding side the same drawing-kind rule applies, minus the
/// SINGLETON kinds: a cut holds exactly one storyboard row and one camera
/// row, so neither can be somebody's attach row without making that
/// "exactly one" ambiguous.
bool canMountLayerOnBase({required Layer row, required Layer base}) {
  return row.id != base.id &&
      canCarryAttachedLayers(base) &&
      row.kind.isDrawingCel &&
      !row.kind.groupsLayers &&
      !row.kind.isSingletonPerCut;
}

/// The fields an attach/detach edit writes, and nothing else.
///
/// Stated as a value so the command can capture the BEFORE and write the
/// AFTER with the same shape — an undo that restores exactly what was
/// overwritten, rather than a whole-layer snapshot that would also undo
/// edits this command never made.
class LayerAttachment {
  const LayerAttachment({
    required this.attachedToLayerId,
    required this.placement,
    required this.mode,
    required this.timeline,
    required this.baseFrameLinks,
  });

  /// The base this row rides; null = an ordinary row.
  final LayerId? attachedToLayerId;
  final AttachedPlacement placement;
  final AttachedMode mode;

  /// The row's OWN stored timeline: empty while SYNCED (the base's
  /// exposures are the row's), the baked timing once it detaches.
  final Map<int, TimelineExposure> timeline;
  final Map<FrameId, FrameId> baseFrameLinks;

  static LayerAttachment of(Layer layer) => LayerAttachment(
    attachedToLayerId: layer.attachedToLayerId,
    placement: layer.attachedPlacement,
    mode: layer.attachedMode,
    timeline: layer.timeline,
    baseFrameLinks: layer.baseFrameLinks,
  );

  /// This ride moved onto [base], a copy of the base it rides: its side of
  /// the links names the cels [baseMinted] gave that copy — a group copied
  /// together, as the board pastes it and a duplicate takes it (F-681).
  LayerAttachment onCopyOf(LayerId base, Map<FrameId, FrameId> baseMinted) =>
      LayerAttachment(
        attachedToLayerId: base,
        placement: placement,
        mode: mode,
        timeline: timeline,
        baseFrameLinks: {
          for (final link in baseFrameLinks.entries)
            ?baseMinted[link.key]: link.value,
        },
      );

  Layer applyTo(Layer layer) => layer.copyWith(
    attachedToLayerId: attachedToLayerId,
    attachedPlacement: placement,
    attachedMode: mode,
    timeline: timeline,
    baseFrameLinks: baseFrameLinks,
  );
}

/// [attached] as an ORDINARY row again.
///
/// FREE: the pointer is the only thing that goes — the timeline was always
/// its own.
///
/// SYNCED: the derived timeline is BAKED into the row (the mirror cels are
/// real cels, so the pictures were never derived — only the timing was).
/// The base's run-edge properties come along inside the baked blocks, whose
/// marks mirror with them (F-134): without that the repeat/hold tail the
/// user was looking at would vanish on the next edit, which is timing loss
/// nobody asked for. A block with no link is not baked and takes its marks
/// with it — a carrier without a link drops its property, and a pattern
/// bound without one reads as the whole run. Both are the model's own
/// self-healing rules, applied here rather than invented.
///
/// ⚠️Re-mounting SYNCED later cannot restore the timing this row had BEFORE
/// it was first mounted: that timing was replaced by the base's when the
/// mount happened. Undo is the only way back.
Layer detachedLayer({
  required Layer attached,
  required Layer? base,
  required int drawnFrameCount,
}) {
  if (attached.attachedToLayerId == null) {
    return attached;
  }
  if (base == null || !isSyncedAttachedLayer(attached)) {
    // FREE, or a dangling link (the base was deleted out from under it —
    // display already showed nothing, so there is nothing to bake).
    return attached.copyWith(
      attachedToLayerId: null,
      baseFrameLinks: const {},
    );
  }
  final baked = <int, TimelineExposure>{};
  attachedDisplayTimeline(attached: attached, base: base).forEach((
    index,
    exposure,
  ) {
    if (!exposure.ghost) {
      baked[index] = exposure;
    }
  });
  return rederiveRunBehaviors(
    attached.copyWith(
      attachedToLayerId: null,
      baseFrameLinks: const {},
      timeline: baked,
    ),
    drawnFrameCount: drawnFrameCount,
  );
}

/// [standaloneRow] as an attach row of [base], in [mode].
///
/// ⚠️[standaloneRow] must be the row's STANDALONE form — [detachedLayer]'s
/// answer — not a row that still rides some other base. A synced row's own
/// timeline is empty, so measuring it as-is would call every re-mount empty
/// and match it against an empty base.
///
/// SYNCED clears the stored timeline (the base's exposures are the row's
/// now) and stores the complete cell links; FREE keeps the row's timeline
/// and behaviours exactly as they were and stores no links.
LayerAttachment attachmentForMount({
  required Layer standaloneRow,
  required Layer base,
  required AttachedPlacement placement,
  required AttachedMode mode,
}) {
  final links = mode == AttachedMode.synced
      ? attachedLinksForMount(row: standaloneRow, base: base)
      : null;
  // A synced mount with no computable links contradicts the mode decision
  // (same predicate, same inputs), so this cannot fire — but standing down
  // to FREE keeps it impossible for a caller's mistake to publish empty
  // mirror cels.
  return links == null
      ? _freeRide(standaloneRow, base: base, placement: placement)
      : _syncedRide(base: base, placement: placement, links: links);
}

/// [standaloneRow] ([attachmentForMount]'s), a row riding [base], with its
/// timing contract turned to [mode] on the side it rides — null where it
/// cannot turn ([attachedLinksForSync]).
///
/// 🗣️I-229 (유저 2026-12-20): 「어태치 레이어라면 어태치 화살표아이콘 눌러서
/// 어태치타입(프리,싱크) 변경가능하게. 변경시 규칙은 기존 관련 어태치규칙
/// 참고해서 통일」 — turned FREE it keeps the blocks it was seen with, as a
/// row let go does ([detachedLayer]); turned SYNCED it wears the base's, as
/// a row mounted on one it agrees with does.
LayerAttachment? attachmentTurned(
  AttachedMode mode, {
  required Layer standaloneRow,
  required Layer base,
}) {
  final placement = standaloneRow.attachedPlacement;
  return switch (mode) {
    AttachedMode.free => _freeRide(
      standaloneRow,
      base: base,
      placement: placement,
    ),
    AttachedMode.synced => switch (attachedLinksForSync(
      row: standaloneRow,
      base: base,
    )) {
      final links? => _syncedRide(
        base: base,
        placement: placement,
        links: links,
      ),
      null => null,
    },
  };
}

LayerAttachment _freeRide(
  Layer standaloneRow, {
  required Layer base,
  required AttachedPlacement placement,
}) => LayerAttachment(
  attachedToLayerId: base.id,
  placement: placement,
  mode: AttachedMode.free,
  timeline: standaloneRow.timeline,
  baseFrameLinks: const {},
);

LayerAttachment _syncedRide({
  required Layer base,
  required AttachedPlacement placement,
  required Map<FrameId, FrameId> links,
}) => LayerAttachment(
  attachedToLayerId: base.id,
  placement: placement,
  mode: AttachedMode.synced,
  timeline: const {},
  baseFrameLinks: links,
);

/// The attach relationships ONE drop makes and breaks.
///
/// It rides with the placement plan rather than being its own edit because
/// it was the same gesture: one drag, one undo step. Empty is the ordinary
/// case (a move that only re-orders).
class LayerAttachDrop {
  const LayerAttachDrop({
    this.mounts = const [],
    this.sideChanges = const [],
    this.detachIds = const {},
  });

  /// The rows that become attach rows, and what they land on. The MODE is
  /// not here: it is decided across the whole 겸용 link group, which only
  /// the command layer can see.
  ///
  /// A LIST since ⑦: dropping a FOLDER on a base attaches the folder's
  /// MEMBERS, not the folder. An organizer folder is derived from its
  /// members all riding one base ([attachOrganizerBaseOf]) — so "the folder
  /// attaches" is several mounts that share a base and a side, and an
  /// ordinary row drop is the one-element case of the same thing.
  final List<({LayerId layerId, LayerId baseId, AttachedPlacement placement})>
  mounts;

  /// The rows that KEEP their base but crossed its picture — above became
  /// below. Only the side changes: the timing contract, the links and the
  /// cels are untouched, which is what makes re-ordering inside a group an
  /// ordinary move that happens to have a direction.
  ///
  /// A LIST since F-322 (유저 2026-10-09: 「선택범위 드래그로 어태치 조정」):
  /// a selection carried across the base turns every rider in it. It named
  /// the row the pointer held alone, and the others rode the side they had
  /// left — measured 2026-10-10: two riders carried under the conte, the
  /// second still `above`, in the timeline and the conte panel alike.
  final List<({LayerId layerId, AttachedPlacement placement})> sideChanges;

  /// The attach rows this drop turns back into ordinary rows — the row the
  /// pointer held, and any attach row carried along inside a folder.
  final Set<LayerId> detachIds;

  bool get isEmpty =>
      mounts.isEmpty && sideChanges.isEmpty && detachIds.isEmpty;
}
