/// Pure resolution for ATTACH LAYERS (W5): an attach layer has no timeline
/// of its own — at any frame it shows the cel its [Layer.baseFrameLinks]
/// maps from the BASE layer's exposed cel. Cell-level links mean linked-cel
/// reuse on the base re-uses the attached cel too, and comma drags follow
/// for free.
library;

import 'dart:collection';

import '../core/collection_equality.dart' show listEquals;
import '../core/mapped_or_same.dart';
import '../core/signed_memo.dart';
import 'attached_mode.dart';
import 'attached_placement.dart';
import 'cel_rekey.dart' show CelRekey;
import 'conte_group.dart' show ridesTheConte;
import 'cut.dart';
import 'cut_id.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_folder.dart';

export 'layer_folder.dart'
    show attachFolderLevelsAbove, attachGroupBaseOf, attachOrganizerBaseOf;
import 'layer_id.dart';
import 'layer_kind.dart' show LayerKind;
import '../core/first_unused.dart' show firstUnusedName;
import 'layer_stack_order.dart';
import 'project.dart' show Project, cutsOfEveryTimelineById;
import 'timeline_coverage.dart';
import 'timeline_exposure.dart';

/// ⚠️[isAttachedLayer] moved next to the field it reads (`layer.dart`) so
/// that the SHEET gate could ask it too — `models/layer.dart` cannot
/// import this file back. Re-exported here because this is where the
/// attach questions are looked up.
export 'layer.dart' show isAttachedLayer;

/// Whether [layer] is a SYNCED attach row (UI-R21 #3): its cels ride the
/// base's timeline through the cell links and the row mirrors as ghosts.
/// The TIMING standdowns apply to this mode only — a FREE attach row
/// authors its own timeline like any drawing layer.
bool isSyncedAttachedLayer(Layer layer) =>
    isAttachedLayer(layer) && layer.attachedMode == AttachedMode.synced;

/// Whether [layer]'s blocks move — a block move's source or landing: a
/// plain drawing-section row. A SYNCED attach row's timing is its base's
/// and an image row's one block is pinned (the rows whose timing is not
/// their own), and an SE row's blocks are sounds. FREE attach rows move
/// blocks like any drawing layer (UI-R21 #3).
bool layerBlocksMove(Layer layer) =>
    !isSyncedAttachedLayer(layer) &&
    !layer.kind.holdsSingleCel &&
    layer.kind.holdsDrawings &&
    layer.kind != LayerKind.se;

/// Whether pictures can be put on [layer] as frames of its own (유저
/// 2026-09-11: 「이미지 · 참조 레이어의 프레임 영역 → 받지 않는다」): a row a
/// dragged block may land on — that law, asked rather than restated, and it
/// already turns an image row away — minus a reference row, whose cells come
/// from its file.
bool layerTakesPlacedFrames(Layer layer) =>
    layerBlocksMove(layer) && layer.mediaReference == null;

/// Whether [layer] can carry attach layers (v1: drawing kinds only, no
/// nesting — an attach layer is never itself a base).
bool canCarryAttachedLayers(Layer layer) =>
    !isAttachedLayer(layer) && layer.kind.isDrawingCel;

/// The base layer [attached] rides, looked up in [layers]; null when the
/// link dangles (base deleted out from under it — display/composite skip
/// such rows).
Layer? attachedBaseOf(Layer attached, List<Layer> layers) {
  final baseId = attached.attachedToLayerId;
  return baseId == null ? null : layers.byId(baseId);
}

/// The attach layers riding [baseId], in [layers] list order (the list
/// keeps them adjacent to the base: [below…, base, above…]).
List<Layer> attachedLayersOf(LayerId baseId, List<Layer> layers) {
  return [
    for (final layer in layers)
      if (layer.attachedToLayerId == baseId) layer,
  ];
}

/// The attach layer's cel id at [frameIndex]: the base's exposed cel picks
/// the linked cel; null when the base shows nothing there or the base cel
/// has no link on this layer.
FrameId? attachedFrameIdAt({
  required Layer attached,
  required Layer base,
  required int frameIndex,
}) {
  final baseFrameId = exposedFrameIdAt(base.timeline, frameIndex);
  if (baseFrameId == null) {
    return null;
  }
  return attached.baseFrameLinks[baseFrameId];
}

/// The attach layer's cel at [frameIndex] (see [attachedFrameIdAt]); null
/// when unlinked or the linked cel no longer exists.
Frame? resolveAttachedFrameAt({
  required Layer attached,
  required Layer base,
  required int frameIndex,
}) {
  final frameId = attachedFrameIdAt(
    attached: attached,
    base: base,
    frameIndex: frameIndex,
  );
  if (frameId == null) {
    return null;
  }
  return attached.frameById(frameId);
}

/// The BASE cel that [attached]'s own cel [attachedFrameId] mirrors —
/// [Layer.baseFrameLinks] read backwards; null when no base cel links to
/// it.
///
/// Read off the links of the very layer given, so a row painted from a
/// drag's preview names its cels by what it SHOWS (F-147).
FrameId? attachedBaseFrameIdOf(Layer attached, FrameId attachedFrameId) {
  for (final link in attached.baseFrameLinks.entries) {
    if (link.value == attachedFrameId) {
      return link.key;
    }
  }
  return null;
}

/// The attach layer's DERIVED timeline: the base's drawing blocks with each
/// linked base cel replaced by the linked attach cel (unlinked blocks and
/// orphan links show as empty cells). Read-only display material — the
/// attach layer's stored timeline stays empty.
///
/// Mirrored entries render as ordinary BLOCKS (the synced-block UI): the
/// mirror cels are real drawable cels, so the row reads like a normal
/// drawing row — block chrome, the per-cell "no picture yet" tint, the
/// active-cell ring. What stands down is TIMING, and that is enforced
/// row-wise (the session's synced-row gates + the grip/run-edge kind
/// gates), not through the ghost flag. Only the base's OWN ghost entries
/// (repeat/hold run-edge instances) keep [ghost] — derived twice over,
/// they still print text-only with their [TimelineExposure.ghostOf]
/// intact (UI-R24 #2), which is all the painter reads.
SplayTreeMap<int, TimelineExposure> attachedDisplayTimeline({
  required Layer attached,
  required Layer base,
}) {
  final timeline = SplayTreeMap<int, TimelineExposure>();
  final ownFrameIds = {for (final frame in attached.frames) frame.id};
  for (final entry in base.timeline.entries) {
    final baseFrameId = entry.value.frameId;
    final length = entry.value.length;
    if (!entry.value.isDrawing || baseFrameId == null || length == null) {
      continue;
    }
    final linked = attached.baseFrameLinks[baseFrameId];
    if (linked == null || !ownFrameIds.contains(linked)) {
      continue;
    }
    timeline[entry.key] = TimelineExposure.drawing(
      linked,
      length: length,
      ghostOf: entry.value.ghostOf,
      // 🚨F-48 (유저 2026-08-28): 「싱크 어태치레이어에 **동화 중간나누기 점이
      // 반영이안됨. 싱크되도록**」. 이 목록에서 점만 빠져 있었다 — 블록 경계와
      // 길이는 따라오는데 그 안의 나누기만 베이스에 남았다.
      //
      // ⛔싱크가 세우는 것은 **타이밍 편집**이지 표시가 아니다(이 파일 위쪽의
      // 계약: 「What stands down is TIMING」). 점은 블록이 자기 안을 어떻게
      // 나누는지에 대한 **표시**이고, 미러 행은 그 블록을 그대로 보여 준다.
      breakdownMarks: entry.value.breakdownMarks,
      // 🗣️I-186-Q4 (유저 2026-12-08): 「베이스의 블록에, 싱크행마다 따로」 —
      // the row's OWN markers of this block, held on the base's block by
      // the cel the row shows here. ↩️It showed the base's markers, as a
      // showing of the block like the dots.
      markers: entry.value.mirrorMarkers[linked] ?? const {},
      // F-134: a block's run edge marks mirror with it, so a bake
      // ([detachedLayer]) keeps the tail the row was showing.
      startEdge: entry.value.startEdge,
      endEdge: entry.value.endEdge,
    );
  }
  return timeline;
}

/// [base] holding the markers [shown] — a SYNCED attach row as it shows
/// [base]'s blocks ([attachedDisplayTimeline]), its markers edited — puts on
/// each of them ([TimelineExposure.mirrorMarkers], I-186-Q4): what a
/// marker verb on that row writes, the inverse of the showing.
///
/// Its markers ALONE: the dots and the drawings it shows are its base's
/// (F-48), and no press of theirs reaches a synced row
/// (`LayerMarks._takesMarks`).
Layer baseWithMirrorMarkersOf(Layer base, Layer shown) {
  var changed = false;
  final timeline = SplayTreeMap<int, TimelineExposure>.from(base.timeline);
  for (final MapEntry(key: start, value: block) in shown.timeline.entries) {
    final under = timeline[start];
    final cel = block.frameId;
    if (under == null || cel == null || block.ghost) {
      continue;
    }
    final next = under.copyWith(
      mirrorMarkers: {...under.mirrorMarkers, cel: block.markers},
    );
    if (next != under) {
      timeline[start] = next;
      changed = true;
    }
  }
  return changed ? base.copyWith(timeline: timeline) : base;
}

/// [layer] as a cut SHOWS it: a SYNCED attach row as its mirror of the base
/// ([attachedDisplayLayer] — its stored timeline is empty by design), every
/// other row as it is. A FREE attach row owns its timeline (UI-R21 #3), and
/// a synced row whose base is gone has nothing to mirror.
///
/// 🚨F-183 ① (유저 2026-09-26): 「어태치 동기 레이어는 해당 레이어의
/// 어니언스킨on해도 안보임. 어태치 프리는 보이는데」. The rows drew the
/// mirror, and the onion skin planned from the stored row, found no exposure
/// and drew no ghost — two readers of one row, one of them asking the wrong
/// form. Both read this now.
Layer attachedRowAsShown(Layer layer, List<Layer> cutLayers) {
  if (!isSyncedAttachedLayer(layer)) {
    return layer;
  }
  final base = attachedBaseOf(layer, cutLayers);
  return base == null
      ? layer
      : attachedDisplayLayer(attached: layer, base: base);
}

/// The attach layer as a cut-local DISPLAY clone whose timeline mirrors the
/// base through the cell links — the same read-via-display-clone pattern
/// the track SE rows use: every read path (rows, selection, brush frame
/// resolution) sees the derived exposures, while writes address the REAL
/// layer through commands.
///
/// The mirrored ghost entries keep their stamps (UI-R24 #2), so the cells
/// painter reads the base's hold/repeat modes straight off the mirror row
/// and prints the same dashes.
///
/// 🚨ONE CLONE PER PAIR OF INSTANCES (F-166 「선을 긋기 시작해서 0.1초 뒤
/// 버벅임」, measured 2026-09-24 on the real Windows app, FU cut 301). Every
/// read of the cut's rows (`LayerController.layers`) made every synced row's
/// clone anew — a copy of the base's whole timeline — and the timeline's
/// unworked-block tint asks for the active layer once per CELL during a
/// stroke, which reads the rows to check that layer still exists. In the
/// first 80 ms after a pen-down a fifth of the UI thread went to these
/// clones — and on Windows the UI thread is the window's thread, so the
/// pen's moves pile up and coalesce meanwhile, and the start of a circle
/// comes out straight. Both inputs are immutable, so their identities are
/// the whole key: a changed row or base is a new instance and misses, and
/// a miss costs what every call cost before.
Layer attachedDisplayLayer({required Layer attached, required Layer base}) =>
    _displayClones.resolve(attached, base, () {
      final display = attached.copyWith(
        timeline: attachedDisplayTimeline(attached: attached, base: base),
      );
      _mirroredBases[display] = base;
      return display;
    });

/// The base a clone [attachedDisplayLayer] made mirrors — null for every
/// other layer.
///
/// 🚨The mirror PRINTS its base's cel names (UI-R24 #2), so what the row
/// shows is the clone's cells AND the base's cels: a reader that keeps what
/// the row showed across a new clone (the timeline's tiles, F-244) has to
/// ask this as well as the clone.
Layer? attachedDisplayBaseOf(Layer display) => _mirroredBases[display];

/// The base each clone mirrors, held weakly like the clones themselves.
final Expando<Layer> _mirroredBases = Expando('attached display base');

/// The last clone made of each attach row instance, by the base instance it
/// mirrored — held weakly, so it goes when the row instance does.
final SignedMemo<Layer, Layer> _displayClones = SignedMemo(
  'attached display clone',
  same: identical,
);

/// The mirror cel id a SYNCED attach row uses for [baseFrameId] (UI-R23 #7
/// v2, auto-mirroring). DETERMINISTIC — reconciliation after an undo/redo
/// or a re-executed command re-mints the identical id, so links, brush
/// frame keys and history replay all stay stable.
///
/// [mintedUnder] is the row the cel is minted under: the attach row itself,
/// or the first member of its link group ([AttachedMirrorGroup.mintedUnder])
/// — so two cuts that come to mirror one base cel in the same write name
/// the same cel.
FrameId attachedMirrorCelId(LayerId mintedUnder, FrameId baseFrameId) =>
    FrameId.mirror(under: mintedUnder, base: baseFrameId);

/// What a synced attach row's LINK GROUP says about its mirror cels: the
/// row new ones are minted under, and the group's other rows, whose links
/// a row lacking one takes.
///
/// 🚨F-278 (유저 2026-10-04): 「이미지레이어의 싱크어태치레이어의 그림이
/// 링크컷끼리 공유안됨. 같은 프레임이름인데도 … 이름이 서로 같은 블록인데도
/// 링크안됨」. A linked row's pictures are ONE bank its group shares, and a
/// mirror cel is the attach row's picture OF a base cel — but each row
/// minted its own (`attach-mirror-<this row>-…`), so two 겸용 cuts showing
/// the same base cel drew on two different attach cels. 🧪Measured on both
/// an animation and an image base: an attach row added to linked cuts, and
/// two cuts converted, each came out with a mirror per cut.
typedef AttachedMirrorGroup = ({LayerId mintedUnder, List<Layer> others});

/// [cut] with every SYNCED attach row's mirror COMPLETED (UI-R23 #7 v2,
/// the always-mirror invariant): one own cel + cell link per base cel, so
/// the row mirrors the base's whole timeline in real time no matter how
/// the base gained the cel (create, cross-row move, paste, redo, load).
///
/// Runs on every repository write as a NORMALIZATION — pure adds only:
/// missing links gain the cel the row's link group already mirrors that
/// base cel with ([mirrorGroupOf]), or a fresh empty one; links whose cel
/// object is missing (while their base cel lives) get the cel
/// re-materialized under the SAME id; orphan links (base cel deleted) stay
/// untouched by design (audio-clip semantics — the cel comes back with the
/// base cel). Identity-preserving: an already-complete cut returns the SAME
/// instance (no-op writes stay no-ops for dirty tracking).
///
/// ↩️Untouched HERE, not for good (2026-11-12, 관제 — card
/// `undo-leaves-empty-mirror-cels-on-a-synced-attach-row`): a link this pass
/// GAVE in a history step goes with that step's undo
/// ([attachedMirrorsGiven]). Kept, every base cel made and undone left its
/// empty cel and link on the row for good — 🔬three rounds left four cels to
/// the base's one, the saved JSON 278 B longer a round, and a bake undone
/// left thirteen. The orphan above is a link a DELETE leaves, which no step
/// gave, and it stays. The cel still comes back with the base cel: its id
/// is the base cel's, so the redo's pass gives it again.
///
/// [mirrorGroupOf] answers null for a row no other row is linked to. It is
/// asked only of a row that lacks a link.
Cut cutWithReconciledAttachedMirrors(
  Cut cut, {
  AttachedMirrorGroup? Function(Layer attached)? mirrorGroupOf,
}) {
  final layers = mappedOrSame(
    cut.layers,
    (layer) => _reconciledMirrorRow(layer, cut.layers, mirrorGroupOf),
  );
  return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
}

/// [layer] with its mirror completed against its base in [layers] when it
/// is a synced attach row with a living base — else [layer] itself.
Layer _reconciledMirrorRow(
  Layer layer,
  List<Layer> layers,
  AttachedMirrorGroup? Function(Layer attached)? mirrorGroupOf,
) {
  if (!isSyncedAttachedLayer(layer)) {
    return layer;
  }
  final base = attachedBaseOf(layer, layers);
  if (base == null) {
    return layer; // Dangling link — display skips the row; nothing to add.
  }
  final ownFrameIds = {for (final frame in layer.frames) frame.id};
  List<Frame>? addedFrames;
  Map<FrameId, FrameId>? addedLinks;
  // Asked once, and only when a link is missing.
  AttachedMirrorGroup? group;
  var groupAsked = false;
  for (final entry in base.timeline.entries) {
    final baseFrameId = entry.value.frameId;
    if (!entry.value.isDrawing || entry.value.ghost || baseFrameId == null) {
      continue;
    }
    final linked =
        layer.baseFrameLinks[baseFrameId] ?? addedLinks?[baseFrameId];
    if (linked != null) {
      // Link present — re-materialize the cel if its object went missing.
      if (!ownFrameIds.contains(linked)) {
        (addedFrames ??= []).add(
          Frame(id: linked, duration: 1),
        );
        ownFrameIds.add(linked);
      }
      continue;
    }
    if (!groupAsked) {
      group = mirrorGroupOf?.call(layer);
      groupAsked = true;
    }
    final shared = _mirrorCelOfGroup(group, baseFrameId);
    final celId =
        shared?.id ??
        _freeMirrorCelId(
          [layer, ...?group?.others],
          mintedUnder: group?.mintedUnder ?? layer.id,
          baseCel: baseFrameId,
        );
    if (ownFrameIds.add(celId)) {
      (addedFrames ??= []).add(
        shared ?? Frame(id: celId, duration: 1),
      );
    }
    (addedLinks ??= {})[baseFrameId] = celId;
  }
  if (addedFrames == null && addedLinks == null) {
    return layer;
  }
  return layer.copyWith(
    frames: [...layer.frames, ...?addedFrames],
    baseFrameLinks: addedLinks == null
        ? null
        : {...layer.baseFrameLinks, ...addedLinks},
  );
}

/// The id the new mirror of [baseCel] takes in the bank of [rows], a synced
/// attach row and the uses of it: its mirror's ([attachedMirrorCelId]) — and
/// where they keep another cel's picture under that one, the mirror of that
/// in turn.
///
/// ⛔The law of `SyncedCelIds`: a new cel takes no id its bank holds. A cel
/// that left the base by another name has its picture kept here for it
/// ([mirrorKeepingCelsBy]): the one of its old name, come to the base after
/// it, showed that picture for its own, and a line drawn on it was drawn on
/// both (2026-12-31).
FrameId _freeMirrorCelId(
  List<Layer> rows, {
  required LayerId mintedUnder,
  required FrameId baseCel,
}) {
  var id = attachedMirrorCelId(mintedUnder, baseCel);
  while (rows.any((row) => row.baseFrameLinks.containsValue(id))) {
    id = attachedMirrorCelId(mintedUnder, id);
  }
  return id;
}

/// [row], where it is a synced attach row, with its picture of each base cel
/// of [called] kept by the name that cel goes by now — [row] itself where it
/// has none of one.
///
/// 🚨The picture is back the moment the block is (F-276), whatever the cel
/// is called by then: kept by the name it left under, a cel that had been
/// named apart on its way ([CelRekey.landsAs]) came home to an empty one
/// (2026-12-31, the reading of card inner-layers-are-proven-from-every-side).
Layer mirrorKeepingCelsBy(Layer row, Map<FrameId, FrameId> called) =>
    called.keys.any(row.baseFrameLinks.containsKey)
    ? row.copyWith(
        baseFrameLinks: {
          for (final MapEntry(key: baseCel, value: cel)
              in row.baseFrameLinks.entries)
            called[baseCel] ?? baseCel: cel,
        },
      )
    : row;

/// The cel [group]'s other rows already mirror [baseFrameId] with — the
/// first of them, in the group's order — or null when none does. A link
/// whose cel object is missing comes back under the same id, as a row's own
/// does.
Frame? _mirrorCelOfGroup(AttachedMirrorGroup? group, FrameId baseFrameId) {
  for (final other in group?.others ?? const <Layer>[]) {
    final linked = other.baseFrameLinks[baseFrameId];
    if (linked != null) {
      return other.frameById(linked) ??
          Frame(id: linked, duration: 1);
    }
  }
  return null;
}

/// A cell link a write gave a synced attach row ([attachedMirrorsGiven]):
/// the row and its cut, the base cel it mirrors, the row's own cel for it,
/// and whether that cel came onto the row with the link.
typedef AttachedMirrorGiven = ({
  CutId cutId,
  LayerId rowId,
  FrameId baseCel,
  FrameId cel,
  bool celCame,
});

/// The cell links the synced attach rows of [after] hold that the same row
/// of [before] did not — what the always-mirror pass
/// ([cutWithReconciledAttachedMirrors]) gave them in a write, or the write
/// itself. A row [before] did not hold is the write's whole, and goes with
/// its undo whole.
///
/// The undo of the step that gave them takes them back
/// ([cutWithoutAttachedMirrors], `RepositoryStepScope`): the step's own undo
/// puts back what it wrote — the base cel it made — and the pass only ever
/// adds, so the link and the empty cel it minted stayed on the row.
List<AttachedMirrorGiven> attachedMirrorsGiven(
  Project? before,
  Project? after,
) {
  if (after == null || identical(before, after)) {
    return const [];
  }
  final was = cutsOfEveryTimelineById(before);
  return [
    for (final track in after.tracks)
      for (final cut in track.cuts)
        if (was[cut.id] case final old? when !identical(old, cut))
          ..._mirrorsGivenIn(old, cut),
  ];
}

/// [attachedMirrorsGiven] of one cut: [cut]'s links its synced attach rows
/// hold that the same row of [old] did not.
Iterable<AttachedMirrorGiven> _mirrorsGivenIn(Cut old, Cut cut) sync* {
  final had = {for (final row in old.layers) row.id: row};
  for (final row in cut.layers) {
    if (had[row.id] case final before?) {
      yield* _mirrorsGivenTo(row, since: before, cutId: cut.id);
    }
  }
}

/// The links [row], a synced attach row of cut [cutId], holds that it did
/// not as it was [since].
Iterable<AttachedMirrorGiven> _mirrorsGivenTo(
  Layer row, {
  required Layer since,
  required CutId cutId,
}) sync* {
  if (identical(since.baseFrameLinks, row.baseFrameLinks) ||
      !isSyncedAttachedLayer(row)) {
    return;
  }
  for (final MapEntry(key: baseCel, value: cel) in row.baseFrameLinks.entries) {
    if (since.baseFrameLinks[baseCel] != cel) {
      yield (
        cutId: cutId,
        rowId: row.id,
        baseCel: baseCel,
        cel: cel,
        celCame: since.frameById(cel) == null,
      );
    }
  }
}

/// [row], of cut [cutId], without the links it was given as it was [since],
/// and without the cels that came with them: what a write of the same step
/// is laid over. ↩️The empty cels the pass had given the row were read as
/// what a row linked with it had written: they stayed in the bank, and the
/// undo left them there (저장 2027-01-01).
Layer withoutMirrorsGiven(
  Layer row, {
  required Layer since,
  required CutId cutId,
}) => _withoutLinksGiven(row, [
  ..._mirrorsGivenTo(row, since: since, cutId: cutId),
]);

/// [cut] with each link of [given] its row still holds taken off it, and
/// each cel that came with one where no link of the row is left on it —
/// what the undo of the step that gave them owes ([attachedMirrorsGiven]).
///
/// A link the base still shows a cel through is given again by the pass
/// that lays the undo's write, under the same id ([attachedMirrorCelId]),
/// so nothing here asks what the base shows.
Cut cutWithoutAttachedMirrors(Cut cut, List<AttachedMirrorGiven> given) {
  final mine = [
    for (final link in given)
      if (link.cutId == cut.id) link,
  ];
  if (mine.isEmpty) {
    return cut;
  }
  final layers = mappedOrSame(
    cut.layers,
    (row) => _withoutLinksGiven(row, mine),
  );
  return identical(layers, cut.layers) ? cut : cut.copyWith(layers: layers);
}

/// [row] without the links of [given] it still holds, and without the cels
/// that came with them that no link of its own is left on — whether the
/// link goes here or went with the step's own undo: a row turned synced in
/// the step is free again by then, its links off with the turn and the
/// empty cels the pass gave it still on (I-229).
Layer _withoutLinksGiven(Layer row, List<AttachedMirrorGiven> given) {
  final links = {...row.baseFrameLinks};
  final came = <FrameId>{};
  for (final link in given) {
    if (link.rowId != row.id) {
      continue;
    }
    if (links[link.baseCel] == link.cel) {
      links.remove(link.baseCel);
    }
    if (link.celCame) {
      came.add(link.cel);
    }
  }
  final gone = came.difference(links.values.toSet());
  final frames = [
    for (final frame in row.frames)
      if (!gone.contains(frame.id)) frame,
  ];
  if (links.length == row.baseFrameLinks.length &&
      frames.length == row.frames.length) {
    return row;
  }
  return row.copyWith(baseFrameLinks: links, frames: frames);
}

/// The index of [baseId]'s attach group's FIRST row — the below-placement
/// attach rows (and their organizer folders) that sit before the base in
/// the stack. Equal to the base's index when nothing rides below. A
/// missing base answers [layers.length] — paired with
/// [attachedGroupEndIndex]'s same answer, the slice is EMPTY rather than
/// silently spanning the whole stack.
int attachedGroupStartIndex(LayerId baseId, List<Layer> layers) {
  var start = layers.indexWhere((layer) => layer.id == baseId);
  if (start == -1) {
    return layers.length;
  }
  while (start > 0 && _ofAttachGroup(layers[start - 1], baseId, layers)) {
    start -= 1;
  }
  return start;
}

/// Whether [layer] is a row of [baseId]'s attach group other than the base:
/// one riding it, or an organizer folder over rows that do — the one test
/// the group's run ([attachedGroupSlice]) and its members wherever they
/// stand ([attachedGroupMembers]) are read by.
bool _ofAttachGroup(Layer layer, LayerId baseId, List<Layer> layers) =>
    layer.attachedToLayerId == baseId ||
    attachOrganizerBaseOf(layer, layers) == baseId;

/// The index just past [baseId]'s attach group — base plus its contiguous
/// attach rows AND their organizer folder rows — in [layers]; insertion
/// point for "add above the group". (A group slice is
/// `[attachedGroupStartIndex, attachedGroupEndIndex)` — the start walks
/// the below side the same way.)
int attachedGroupEndIndex(LayerId baseId, List<Layer> layers) {
  var end = layers.indexWhere((layer) => layer.id == baseId);
  if (end == -1) {
    return layers.length;
  }
  end += 1;
  while (end < layers.length && _ofAttachGroup(layers[end], baseId, layers)) {
    end += 1;
  }
  return end;
}

/// Where a NEW row riding [baseId] on its [placement] side lands in
/// [layers] when no row of the group was stood on. The group reads
/// `[below…, base, above…]`: a new below goes bottommost (before the
/// existing belows and their organizer folders), a new above topmost (past
/// the group).
///
/// The copy 겸용 변경 makes of a row only one of its cuts holds joins its
/// group here. ↩️The add did too, until I-159 stood it beside the row it
/// is added from ([newAttachedRowBeside]). A missing base answers
/// `layers.length` either way: the end of the stack.
int newAttachedRowIndex(
  LayerId baseId,
  List<Layer> layers,
  AttachedPlacement placement,
) => placement == AttachedPlacement.below
    ? attachedGroupStartIndex(baseId, layers)
    : attachedGroupEndIndex(baseId, layers);

/// Where a NEW attach row added from [stood] — a base, or a row riding one
/// — lands in [layers]: directly on [side] of [stood], in [stood]'s folder,
/// on the side of the base [stood] stands on (a base's own: [side]).
///
/// 🗣️I-159 (유저 2026-11-04): 「아래/위의 어태치레이어 추가는 서있는걸
/// 기준으로. 지금 위의 어태치행에 서있어도 아래 어태치레이어 추가하면
/// 무조건 기준레이어의 밑에 생기는데, 서있는 어태치행을 기준으로 그 아래나
/// 위에 생기게하도록」. ↩️The add went to the far end of [side]
/// ([newAttachedRowIndex]) whichever row was stood on, and one added from
/// a row in a 공정 folder of [side] to that folder's top (the SIBLING rule)
/// — beside a row is in that row's folder now, wherever it stands in it.
///
/// A [stood] missing from [layers] answers `layers.length`: the end of the
/// stack, as a missing base does.
({int index, AttachedPlacement placement, LayerId? folderId})
newAttachedRowBeside(
  Layer stood,
  List<Layer> layers,
  AttachedPlacement side,
) {
  final at = layers.indexWhere((layer) => layer.id == stood.id);
  return (
    index: at == -1
        ? layers.length
        : side == AttachedPlacement.below
        ? at
        : at + 1,
    placement: isAttachedLayer(stood) ? stood.attachedPlacement : side,
    folderId: stood.folderId,
  );
}

/// The attach group [member] belongs to, named by its BASE: the row it
/// rides, or itself when it IS the base.
LayerId attachBaseIdOf(Layer member) => member.attachedToLayerId ?? member.id;

/// [baseId]'s whole attach group in stack order — the base, the
/// below-placement rows that sit before it, the above-placement rows after
/// it, and the organizer folder rows on either side.
///
/// Resolve to the group's base first ([attachBaseIdOf]), then take the
/// contiguous run — below-side rows and organizer folder rows included (the
/// gate scans the same slice).
///
/// A missing base answers `layers.length` on both ends, so the slice is
/// EMPTY rather than silently spanning the whole stack — the contract
/// [attachedGroupStartIndex] and [attachedGroupEndIndex] already document.
List<Layer> attachedGroupSlice(LayerId baseId, List<Layer> layers) =>
    layers.sublist(
      attachedGroupStartIndex(baseId, layers),
      attachedGroupEndIndex(baseId, layers),
    );

/// [baseId]'s attach group WHEREVER ITS ROWS STAND in [layers], in stack
/// order: the base, the rows riding it and the organizer folders over them
/// — the [attachedGroupSlice] when none stands apart from the run. Empty
/// for a missing base, as the slice is.
///
/// What a track's conte structure reads a cut's conte by (F-343): a row
/// riding the conte is a seat of it wherever it stands — the seats count it
/// so (`conteGroupOf`) — and the laying gathers the group back into one
/// run, which nothing else may stand inside (R26 #36, `newRowPlacement`).
List<Layer> attachedGroupMembers(LayerId baseId, List<Layer> layers) {
  if (!layers.any((layer) => layer.id == baseId)) {
    return const [];
  }
  return [
    for (final layer in layers)
      if (layer.id == baseId || _ofAttachGroup(layer, baseId, layers)) layer,
  ];
}

/// A fresh attach-row name, signed by placement (UI-R20 #11, the
/// mathematical read): rows stacking ABOVE the base are `+1`, `+2`, …,
/// rows below are `-1`, `-2`, … — each side numbers its own.
///
/// R26 #29: the sign hangs off the BASE's name, no space — a row attached
/// above layer `B` is `B+1`, below is `B-1`.
///
/// 🚨F-292 (유저 2026-10-05): 「어태치 레이어 생성시 이미 있는 레이어가
/// 생성되기도함. A랑 A-2만 있을때 추가하면 A-2가 만들어짐 … ABCD라는 이름을
/// 나눠쓰는 규칙 그대로 쓰면서 통일할거 통일해서 제대로 순서대로 생성하도록」.
/// ↩️The number was the side's COUNT plus one, so a side that had lost a
/// row handed out a name still in use. It is the first one no attach row
/// of [base] wears (`firstUnusedName`) — the cels' own rule, and the
/// fifth row kind to name itself by it: A with A-2 gets A-1.
///
/// 🗣️F-397 (유저 2026-10-18): 「-1을 붙이거나 -1이 있으면 -2를 붙이는
/// 이름규칙이 기준 레이어의 어태치상태만을 보도록. 지금 BOOK이라는
/// 이미지레이어가 여러개있고 … BOOK이라는 어태치가 아무것도 없는 레이어에
/// 어태치추가시 BOOK-5로 명명되길래 발견했음」. ↩️F-292 read every row of
/// [layers]: image rows after BG all wear BOOK, so each one's attach rows
/// took the numbers from the next one's.
String nextAttachedLayerName(
  Layer base,
  List<Layer> layers,
  AttachedPlacement placement,
) => attachedLayerNameAmong(
  base.name,
  {for (final layer in attachedLayersOf(base.id, layers)) layer.name},
  placement,
);

/// [nextAttachedLayerName] among [used] names, for a base named [baseName]
/// whose cut is not asked — the rows an older Anicel is shown a cel's layers
/// as are named by it (`rowsOfCelLayersIn`), as the CLIP STUDIO import's were
/// till a cel held them (유저 10-09: 「레이어이름은 들쭉날쭉하니까
/// 무시해도되. 그래서 그냥 우리방식대로 A라는 기준레이어랑 A-1 이런식으로
/// 해줘」).
String attachedLayerNameAmong(
  String baseName,
  Set<String> used,
  AttachedPlacement placement,
) => firstUnusedName(
  used,
  (index) => _defaultAttachName(baseName, placement, index),
);

/// What a default attach name puts between the base's name and the number
/// on [placement]'s side.
String _signOf(AttachedPlacement placement) =>
    placement == AttachedPlacement.above ? '+' : '-';

/// `B+2`: the [index]th default name on [placement]'s side of a base named
/// [baseName].
String _defaultAttachName(
  String baseName,
  AttachedPlacement placement,
  int index,
) => '$baseName${_signOf(placement)}$index';

/// The number [name] wears as a default attach name on [placement]'s side
/// of a base named [baseName] — 2 for `B+2` above `B` — or null when it is
/// a name of its own.
int? _defaultAttachNumber(
  String name,
  String baseName,
  AttachedPlacement placement,
) {
  final prefix = '$baseName${_signOf(placement)}';
  if (!name.startsWith(prefix)) {
    return null;
  }
  final number = int.tryParse(name.substring(prefix.length));
  return number != null &&
          number > 0 &&
          name == _defaultAttachName(baseName, placement, number)
      ? number
      : null;
}

/// 🗣️I-122 (유저 2026-10-22): 「어태치 레이어 드래그로 순서 바꿀때 이름
/// 기본값인 상태 그대로라면 … 이름의 +1 +2같은 숫자도 새 순서에 맞춰서
/// 바뀌도록」 — and F-436 ③ (same day): 「어태치 레이어를 다른 기준 레이어에
/// 어태치 시키는등에도 레이어이름+4등 기본값인 상태면 … 장착하려는 대상에
/// 맞춰서 변경되도록」.
///
/// The renames a write that moved attach rows' SEATS owes. On each side of
/// a group whose seats changed, the rows that wore a default name where
/// they stood BEFORE the write take the numbers that side already wore,
/// plus a fresh one — the first unused, as a new row's is
/// ([attachedLayerNameAmong]) — for each row that arrived from another
/// base or the other side; and they are handed out again by seat, the
/// nearest the base wearing the lowest. A name of the user's own stays as
/// written, and a side whose seats did not change is not touched: the
/// numbers move with the rows, they are not packed — a deleted row's gap
/// stays a gap, as a base's rename keeps its riders' numbers.
///
/// I-159 (「이름도 그에 맞춰서 재정렬」): a row the write MADE counts as one
/// that stood there already, wearing the name it was born with — the first
/// unused ([nextAttachedLayerName]) — so a row added beside another takes
/// its seat's number as a moved one does.
Map<LayerId, String> attachNamesForMovedSeats(
  List<Layer> before,
  List<Layer> after,
) {
  final was = {for (final layer in before) layer.id: layer};
  final renames = <LayerId, String>{};
  for (final base in after) {
    for (final placement in AttachedPlacement.values) {
      final seats = _seatsOf(base.id, placement, after);
      final seatsBefore = _seatsOf(base.id, placement, before);
      if (seats.isEmpty ||
          listEquals(
            [for (final row in seats) row.id],
            [for (final row in seatsBefore) row.id],
          )) {
        continue;
      }
      final kept = <int>[];
      final named = <Layer>[];
      var arrived = 0;
      for (final row in seats) {
        final old = was[row.id] ?? row;
        final oldBase = was[old.attachedToLayerId];
        if (oldBase == null) {
          continue;
        }
        final number = _defaultAttachNumber(
          old.name,
          oldBase.name,
          old.attachedPlacement,
        );
        if (number == null) {
          continue;
        }
        named.add(row);
        if (oldBase.id == base.id && old.attachedPlacement == placement) {
          kept.add(number);
        } else {
          arrived += 1;
        }
      }
      final numbers = [...kept];
      for (var number = 1; arrived > 0; number += 1) {
        if (!kept.contains(number)) {
          numbers.add(number);
          arrived -= 1;
        }
      }
      numbers.sort();
      for (final (seat, row) in named.indexed) {
        final name = _defaultAttachName(base.name, placement, numbers[seat]);
        if (name != row.name) {
          renames[row.id] = name;
        }
      }
    }
  }
  return renames;
}

/// [baseId]'s attach rows on [placement]'s side, nearest the base first —
/// the stack runs `[below…, base, above…]`, so an above row's seat counts up
/// it and a below row's down it.
List<Layer> _seatsOf(
  LayerId baseId,
  AttachedPlacement placement,
  List<Layer> layers,
) {
  final side = [
    for (final row in attachedLayersOf(baseId, layers))
      if (row.attachedPlacement == placement) row,
  ];
  return placement == AttachedPlacement.above
      ? side
      : side.reversed.toList();
}

/// Whether [layer] wears its BASE's composite instead of authoring its own
/// (R9): true for an attach ROW — but one riding the conte (I-99) — and for
/// the 공정 organizer FOLDER that holds attach rows.
///
/// This is a LAYER-level question, not a kind-level one — a folder is a
/// folder either way, and only its membership says whether it is inside an
/// attach group. That is why it lives here rather than beside the
/// `layerKind*` predicates: the kind cannot answer it.
///
/// What it gates: the fx switch, the Transform group, the Effects groups
/// and the reference fx ([layerHasFxToLose]). What it does NOT gate: the
/// eye, the static opacity, the blend and the fold, which stay the
/// organizer's whole reason to exist (user, 2026-07-31: "그냥 블렌드
/// 두는게 나을수도있단생각 들기시작했어").
///
/// An attach ROW is asked through [fxCarrierOf], so the rows the panels
/// draw without fx are exactly the rows the composite lays without their
/// own — the conte's riders are neither (I-99).
bool attachRowWearsBaseComposite(Layer layer, List<Layer> layers) =>
    layer.attachedToLayerId != null
    ? fxCarrierOf(layer, layers)?.id != layer.id
    : attachOrganizerBaseOf(layer, layers) != null;

/// The row whose fx — the transform, the animated opacity, the effect
/// chain — [layer] wears: its BASE for an attach row, itself for any other.
/// Null for an attach row whose base is gone: a dangling link wears
/// nothing.
///
/// 🗣️A ROW RIDING THE CONTE WEARS ITS OWN (I-99, 유저 2026-10-28): Q1
/// 「콘티의 어태치 행만」, Q2 「애초에 기준이랑 어태치랑 fx 완전독립. 별개
/// 레이어처럼 fx작동」 — so it is its own carrier, and none of the base's
/// fx reaches it. Every other attach row still wears its base's (R9).
///
/// ⛔A FOLDER is not that row, even one carrying the conte link itself: an
/// EMPTY 공정 folder mounted on the conte holds its own `attachedToLayerId`
/// (F-139), and Q1 left the folders wearing the base's.
Layer? fxCarrierOf(Layer layer, List<Layer> layers) =>
    layer.attachedToLayerId == null ||
        (!layer.kind.groupsLayers && ridesTheConte(layer, layers))
    ? layer
    : attachedBaseOf(layer, layers);

/// Whether [layer] would LOSE fx by becoming part of an attach group.
///
/// 🚨★★★「fx」 IS EVERYTHING THE FX PANEL SHOWS. 유저 2026-08-29: 「fx펼쳐서
/// 있는건 모두 fx취급하고싶어. **통일**이야. 즉 se행의 네임태그든 트랜스폼이든
/// 추가fx든 싹다」 — so this asks all four in ONE place. Asking them at four
/// call sites is how they drift, and the notice would then be right about
/// one of them and silent about the others.
///
/// The four match exactly what [attachRowWearsBaseComposite] gates: the fx
/// switch, the Transform group, the Effects groups and the reference fx. A
/// row that wears its base's composite authors none of them.
///
/// 🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4 (유저 2026-11-11
/// 「참조라고 법 다른거 두지않고 법 통일. 어태치줄의 참조fx는없앰.」): the
/// reference fx is the fourth — a file that moved by it stands where it is
/// laid once the row wears its base's. ↩️It was not lost, and not asked.
///
/// ⚠️Untouched fx is not a loss — a default transform and an empty chain
/// have nothing to warn about, and a dialog nobody needed is a dialog people
/// learn to dismiss.
bool layerHasFxToLose(Layer layer) =>
    layer.effects.isNotEmpty ||
    layer.transformTrack.isNotEmpty ||
    layer.seNameTag != null ||
    !(layer.mediaReference?.standsWhereLaid ?? true);

/// The direction the row's ATTACH ARROW points, or null when the row is
/// not part of an attach group (R10 R3, the arrow's move into the sheet
/// slot).
///
/// Two rules, one answer:
/// - An attach ROW inside a 공정 organizer folder points at its FOLDER, by
///   STACK ORDER against it — not at the group's base, and not through its
///   own [Layer.attachedPlacement]. R5 #16: it used to COPY the folder's
///   answer, so a folder sitting above the base drew ↗ on rows that sit
///   below the folder, and the arrow pointed away from the only thing it
///   is next to. An arrow says what this row hangs off; inside a folder
///   that is the folder.
///   ↩️F-81 (유저 2026-09-11): 「어태치폴더까지만 어태치 아이콘 생기고, 그 안의
///   레이어나 폴더들은 어태치 아이콘 안생기도록」. A row INSIDE an attach
///   folder — a leaf or a nested folder — draws no arrow at all now; the
///   folder's own arrow says what the group hangs off. What R5 #16 fixed
///   cannot come back: there is no member arrow left to copy.
/// - The FOLDER's own direction comes from STACK ORDER against its base:
///   above the base is [AttachedPlacement.above], below is `below`. A
///   folder never carries `attachedPlacement` — reading it would silently
///   answer `above` for every folder, because that is the field's default.
///
/// [layers] MUST be the model stack, bottom → top. A display order flips
/// the folder answer silently: the horizontal rail renders
/// `sectionedLayerOrder(...).reversed`, and passing that inverts every
/// organizer folder's arrow on that surface alone. Call this once where
/// the model order is in hand and pass a RESOLVER down — the rails take
/// `attachArrowPlacementOf`, never the list, so the trap cannot be
/// re-sprung by a caller that happens to hold the wrong list.
AttachedPlacement? attachArrowPlacement(Layer layer, List<Layer> layers) {
  // ⛔THE SILENCING IS ASKED FIRST (F-81, 2026-09-16). A folder NESTED in an
  // attach folder resolves the GROUP's base through its parent, so asking
  // [_organizerFolderPlacement] first handed that folder the group's own
  // arrow — 「그 안의 레이어나 폴더들은 어태치 아이콘 안생기도록」 is exactly
  // what the order was hiding. The folder that SPEAKS for the group still
  // answers below: its own walk starts at its parent, and the outermost
  // attach folder has none.
  if (_speakingOrganizerAbove(layer, layers)) {
    return null;
  }
  return attachGroupSideOf(layer, layers);
}

/// What [layers]' attach rows are to their bases, as a rail's rows are
/// told: each row's arrow ([attachArrowPlacement]) and each base's rows by
/// side ([attachGroupRowsBySide]) — read once, where the MODEL stack is in
/// hand.
final class AttachStands {
  AttachStands.of(List<Layer> layers)
    : _arrows = {
        for (final layer in layers)
          layer.id: ?attachArrowPlacement(layer, layers),
      },
      groups = attachGroupRowsBySide(layers);

  const AttachStands._none() : _arrows = const {}, groups = const {};

  static const AttachStands none = AttachStands._none();

  final Map<LayerId, AttachedPlacement> _arrows;
  final AttachGroups groups;

  AttachedPlacement? arrowOf(LayerId layerId) => _arrows[layerId];
}

/// Whether an attach FOLDER above [layer] draws the group's arrow, in which
/// case the row inside it wears its kind and no arrow at all (유저
/// 2026-09-11: 「어태치폴더까지만 어태치 아이콘 생기고, 그 안의 레이어나
/// 폴더들은 어태치 아이콘 안생기도록」).
///
/// ⛔It asks whether that folder's arrow can be PLACED, not merely whether a
/// folder is there. With the base row gone the folder has no side to point
/// at — and silencing its members off the folder's mere presence left a
/// dangling group with no arrow anywhere, which is the one state where the
/// member's own side is all that is left to show.
bool _speakingOrganizerAbove(Layer layer, List<Layer> layers) {
  var folder = layers.folderById(layer.folderId);
  while (folder != null) {
    if (_organizerFolderPlacement(folder, layers) != null) {
      return true;
    }
    folder = layers.folderById(folder.folderId);
  }
  return false;
}

/// The stack-order direction of an organizer FOLDER against its base, or
/// null when [layer] is not one. [folders] as [attachOrganizerBaseOf] takes
/// it.
AttachedPlacement? _organizerFolderPlacement(
  Layer layer,
  List<Layer> layers, {
  LayerFolderIndex? folders,
}) {
  final baseId = attachOrganizerBaseOf(layer, layers, folders: folders);
  if (baseId == null) {
    return null;
  }
  return _stackPlacement(layers, subject: layer.id, anchor: baseId);
}

/// The side of its base [layer] sits on in its attach group — what its
/// ARROW says where it draws one ([attachArrowPlacement] is this, less the
/// rows a folder above speaks for), and the half of the base's fold that
/// takes it off the screen (I-175) — or null outside every attach group.
/// An organizer folder's by the stack, against its base; an attach row's
/// its own [Layer.attachedPlacement], as its seat counts (`_seatsOf`).
///
/// [layers] MUST be the model stack, bottom → top ([attachArrowPlacement]
/// says why). [folders] as [attachOrganizerBaseOf] takes it.
AttachedPlacement? attachGroupSideOf(
  Layer layer,
  List<Layer> layers, {
  LayerFolderIndex? folders,
}) =>
    _organizerFolderPlacement(layer, layers, folders: folders) ??
    (layer.attachedToLayerId == null ? null : layer.attachedPlacement);

/// Each attach group's rows by side, by its base ([attachGroupRowsBySide]);
/// a side with none has no entry.
typedef AttachGroups = Map<LayerId, Map<AttachedPlacement, List<Layer>>>;

/// Every attach group of [stack] — a cut's layers, bottom → top — by its
/// base, each row on its side ([attachGroupSideOf]): what a half of the
/// base's fold takes off the screen, and whose eyes the half's colour asks
/// (I-175). ONE walk for one base ([attachGroupSidesOf]) and for all
/// ([attachRowsFoldedAway], the rail's eyes).
///
/// [stack] MUST be the model order ([attachArrowPlacement] says why): a
/// rail showing a display order is handed this, worked out where the model
/// order is in hand, never the list.
AttachGroups attachGroupRowsBySide(List<Layer> stack) {
  final folders = LayerFolderIndex(stack);
  final groups = <LayerId, Map<AttachedPlacement, List<Layer>>>{};
  for (final layer in stack) {
    if (attachGroupBaseOf(layer, stack, folders: folders) case final baseId?
        when baseId != layer.id) {
      if (attachGroupSideOf(layer, stack, folders: folders) case final side?) {
        ((groups[baseId] ??= {})[side] ??= []).add(layer);
      }
    }
  }
  return groups;
}

/// The sides [baseId]'s attach group has rows on ([attachGroupRowsBySide]) —
/// the halves its fold button shows (I-175; a half with none is an empty
/// place). [stack] is its cut's, bottom → top — walked once for both
/// sides, not once a side (F-620: a rail asks it twice of every row).
Set<AttachedPlacement> attachGroupSidesOf(LayerId baseId, List<Layer> stack) =>
    attachGroupSidesIn(attachGroupRowsBySide(stack), baseId);

/// [attachGroupSidesOf], read off [groups] already walked.
Set<AttachedPlacement> attachGroupSidesIn(AttachGroups groups, LayerId baseId) {
  final group = groups[baseId];
  return {
    for (final side in AttachedPlacement.values)
      if (group?[side]?.isNotEmpty ?? false) side,
  };
}

/// The sides of [baseId]'s attach group a press reaches: [side], or with
/// none every side the group has rows on (🗣️I-175-Q5 (가) 「양쪽 다 —
/// 지금처럼」: the folder button folds a selected base's both) — of the
/// sides it has rows on.
Set<AttachedPlacement> attachSidesReached(
  LayerId baseId,
  List<Layer> stack, {
  AttachedPlacement? side,
}) => sidesReachedAmong(attachGroupSidesOf(baseId, stack), side: side);

/// [attachSidesReached] of a group that has rows on [sides].
Set<AttachedPlacement> sidesReachedAmong(
  Set<AttachedPlacement> sides, {
  AttachedPlacement? side,
}) => side == null ? sides : sides.intersection({side});

/// Whether [layer]'s fold a press reaches is open: a folder's own
/// ([Layer.collapsed]) whichever half was pressed (🗣️I-175-Q3 (가) 「폴더도
/// 접힌다」); a base's attach rows on the sides [attachSidesReached] names.
/// Null where [layer] folds nothing there. [stack] is its cut's, bottom →
/// top.
bool? groupFoldOpen(
  Layer layer,
  List<Layer> stack, {
  AttachedPlacement? side,
}) => groupFoldOpenOn(layer, attachGroupSidesOf(layer.id, stack), side: side);

/// [groupFoldOpen] of a row whose attach group has rows on [sides] — what
/// a rail holding a display order asks ([AttachGroups]).
bool? groupFoldOpenOn(
  Layer layer,
  Set<AttachedPlacement> sides, {
  AttachedPlacement? side,
}) {
  if (layer.kind.groupsLayers) {
    return !layer.collapsed;
  }
  final reached = sidesReachedAmong(sides, side: side);
  if (reached.isEmpty) {
    return null;
  }
  return !layer.foldedAttaches.containsAll(reached);
}

/// The rows of [stack] — a cut's layers, bottom → top — that their base's
/// fold takes off the screen: each on a side the base folded
/// (`Layer.foldedAttaches`, I-175), on the side [attachGroupSideOf] puts it.
Set<LayerId> attachRowsFoldedAway(List<Layer> stack) {
  if (!stack.any((layer) => layer.foldedAttaches.isNotEmpty)) {
    return const {};
  }
  final byId = {for (final layer in stack) layer.id: layer};
  return {
    for (final MapEntry(key: baseId, value: sides)
        in attachGroupRowsBySide(stack).entries)
      for (final MapEntry(key: side, value: rows) in sides.entries)
        if (byId[baseId]?.foldedAttaches.contains(side) ?? false)
          for (final row in rows) row.id,
  };
}

/// Which side of [anchor] [subject] sits on in the model stack, or null
/// when either is missing — a dangling anchor (deleting a base out from
/// under its group is a supported state) answers -1, which must not read
/// as "below". [layerIndexDelta]'s null IS that guarantee.
AttachedPlacement? _stackPlacement(
  List<Layer> layers, {
  required LayerId subject,
  required LayerId anchor,
}) {
  final delta = layerIndexDelta(layers, anchor, subject);
  if (delta == null) {
    return null;
  }
  return delta > 0 ? AttachedPlacement.above : AttachedPlacement.below;
}
