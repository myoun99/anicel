import '../../models/attached_layer_resolve.dart'
    show
        attachGroupBaseOf,
        attachGroupSideOf,
        attachedGroupEndIndex,
        attachedGroupStartIndex,
        newAttachedRowIndex;
import '../../models/attached_placement.dart';
import '../../models/conte_group.dart' show conteGroupOf;
import '../../models/conte_key.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart' show Layer, LayerStackQueries;
import '../../models/layer_folder.dart' show LayerFolderQueries;
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/layer_link_registry.dart' show LayerLinkRegistry;
import '../../models/new_row_placement.dart' show newRowPlacement;
import '../../models/project.dart';
import '../../models/transform_track.dart';
import '../project_lookup.dart';

/// The (cut, layer) addresses a MIRRORED property edit must apply to:
/// every member of [layerId]'s link group, or just itself when unlinked.
///
/// Commands touching shared layer properties (name, mark, kind, blend,
/// static opacity, structure, the transform switch, whether it prints on the
/// sheet, its clip and its track matte, and an FX chain's SHAPE) fan out
/// through this inside ONE command execution, which is what makes the mirror
/// drift-free and single-undo. Per-use, and never through here: the LANE
/// VALUES (timeline entries, effect parameter values and their keyframe
/// tracks, transform tracks) and whether a use SHOWS the layer (the eye —
/// `UpdateLayerDisplayCommand`). Sharing a lane's numbers is the named-union
/// link's job, not the mirror's.
///
/// ↩️This used to read 「레인만 각자, 나머지는 하나」 and list the eye and
/// static opacity as shared. T9 (유저 확정 2026-08-13, `1d110b574` 「A link
/// shares the drawing, not the eye」) made the three display values each
/// use's own, and retired the sentence. ↩️Of the three, the BLEND and the
/// STATIC OPACITY came back (유저 2026-10-04, F-278: 「겸용컷 블렌드모드도
/// 공유하도록 하자 … 불투명도도 공유하도록 … 보이기만 독립적으로 하고」) —
/// the eye alone is each use's own.
List<({CutId cutId, LayerId layerId})> linkMirrorTargets(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  final group = project.linkRegistry.groupOf(cutId: cutId, layerId: layerId);
  if (group == null) {
    return [(cutId: cutId, layerId: layerId)];
  }
  return [
    for (final member in group.members)
      (cutId: member.cutId, layerId: member.layerId),
  ];
}

/// The names the cels have on the rows beside ([cutId], [layerId]): the
/// others of its cut, and of each cut with a use of its cel bank — those
/// uses are the same cels, and are not asked.
Set<FrameId> celNamesBeside(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  final uses = linkMirrorTargets(project, cutId: cutId, layerId: layerId);
  final itself = {for (final use in uses) use.layerId};
  return {
    for (final cut in {for (final use in uses) use.cutId})
      for (final row in requireCut(project, cut).layers)
        if (!itself.contains(row.id))
          for (final cel in row.frames) cel.id,
  };
}

/// The ROWS of [linkMirrorTargets]: every use of the row, by the id the
/// rail keeps its view state by — the twirls and the folds, which a linked
/// row wears as one (F-302).
List<LayerId> linkMirrorRows(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) => [
  for (final target in linkMirrorTargets(
    project,
    cutId: cutId,
    layerId: layerId,
  ))
    target.layerId,
];

/// 🚨★★★THE CONTE ROWS OF A TRACK WEAR ONE HEAD (I-73).
///
/// 유저 2026-10-08: 「콘티레이어 권고한대로 머리만 한벌 ok. 맘에드는
/// 생각이야. 겸용컷이랑 같은 느낌이네」 · 「6. 이거만 눈이랑 불투명도조차
/// 링크하도록. 그거마저 머리로서 하나로되도록 통일 프레임 이름으로
/// 링크하는거 자체는 컷 기준으로 내부에서만 이름같으면, 겸용컷에서만
/// 이름같으면 이런식은 지키는게 나을듯」. The storyboard draws a track's
/// conte as ONE set of rows over all its cuts, so each of those rows has one
/// head: its name, its label, its blend, its static opacity, its eye, the
/// shape of its fx. What stays each cut's own is what the row HOLDS — its
/// panels, its pictures, the values and keys of its fx.
///
/// Every (cut, row) of [layerId]'s track that is the same row of the
/// track's conte as [layerId] — the conte itself in every cut that has one,
/// or the rows that name its row of the structure ([Layer.conteKey]) — the
/// row itself first. Empty for a row riding no conte.
///
/// ↩️It found them by SEAT. Since F-343 they are the rows of one row of
/// the track's structure, and the structure lays the head on every one of
/// them whatever wrote it (`trackWithItsConteLaid`) — a head edit still
/// walks them ([headMirrorTargets]) for the link group each one has.
///
/// The row's cut is FOUND, not handed in: a rail that draws one head for
/// every cut presses it under whichever cut is active, and a layer id is
/// its own address — unique across the project.
///
/// ⛔NOT a link group, and it must not be made one: a link group shares the
/// cel bank and the named keys' values ([linkMirrorTargets] answers for
/// those too), and two cuts' conte rows in one group would turn every pair
/// of same-named panels into one picture. The head is a relation of its own
/// — the track's structure, which holds no picture.
List<({CutId cutId, LayerId layerId})> conteHeadTargets(
  Project project,
  LayerId layerId,
) => _rowsAtOnePlace(
  project,
  layerId,
  placeOf: (cut) => _contePlaceOf(cut, layerId),
  rowAt: _conteRowAt,
);

/// Where [layerId] stands in [cut]'s conte: the conte itself (no key), or
/// the row of the structure its key names — null when it is neither.
({ConteKey? key})? _contePlaceOf(Cut cut, LayerId layerId) {
  for (final (:seat, :row) in conteGroupOf(cut)) {
    if (row.id == layerId) {
      final key = seat == 0 ? null : row.conteKey;
      return seat == 0 || key != null ? (key: key) : null;
    }
  }
  return null;
}

/// [cut]'s row at [place] of its conte ([_contePlaceOf]) — null where it
/// holds none, and the lowest of them where a step has put two there.
Layer? _conteRowAt(Cut cut, ({ConteKey? key}) place) {
  final key = place.key;
  for (final (:seat, :row) in conteGroupOf(cut).reversed) {
    if (key == null ? seat == 0 : seat != 0 && row.conteKey == key) {
      return row;
    }
  }
  return null;
}

/// Every (cut, row) of the track that holds [layerId] — the row itself
/// first — at the place [placeOf] finds it at in its cut: the rows ONE head
/// is worn by across a track ([conteHeadTargets], [cameraHeadTargets]).
/// Empty where no cut holds it at such a place.
///
/// The place is asked of the cut holding the row alone. ↩️It was asked of
/// every cut before it: 🔬a third of what a 1500-cut film's last cuts
/// still took to stand in, the rail asking it of each fx group it shows
/// (`takeFxToBake`; 저장 2026-12-28).
List<({CutId cutId, LayerId layerId})> _rowsAtOnePlace<P extends Object>(
  Project project,
  LayerId layerId, {
  required P? Function(Cut cut) placeOf,
  required Layer? Function(Cut cut, P place) rowAt,
}) {
  final holding = cutIdOfLayer(project, layerId, standing: null);
  final at = holding == null ? null : cutPositionOf(project, holding);
  final place = at == null ? null : placeOf(at.cut);
  if (at == null || place == null) {
    return const [];
  }
  return [
    (cutId: at.cutId, layerId: layerId),
    for (final other in at.track.cuts)
      if (other.id != at.cutId)
        if (rowAt(other, place) case final row?)
          (cutId: other.id, layerId: row.id),
  ];
}

/// 🚨A TRACK'S CAMERAS WEAR ONE HEAD TOO — ITS NAME, ITS FX SWITCH, ITS EYE
/// AND ITS OPACITY (I-73 ④, F-363).
///
/// 유저 2026-10-09: 「그럼 카메라행도 글로벌? 콘티행처럼 머리 같도록
/// 할까하는데. 눈 불투명도는 물론 통일하고」, and of the head that drew
/// (I-73-camera-row-Q1): 「좋은데 색라벨은 컷마다 있는게 좋을거같은데」. The
/// storyboard draws a track's cameras as ONE row, so the row's name, its fx
/// switch — the camera work on or off — and its eye and opacity — the
/// camera view on or off, and how dark it lays the outside of the frame —
/// are one for every cut of the track. ⛔The colour label stays each cut's
/// own: the row draws each cut's keys and line in it.
///
/// ↩️The eye and the opacity were the camera VIEW's, no layer's at all: two
/// notifiers the window held, which no file kept. 유저 2026-10-15 (F-363):
/// 「카메라 불투명도는 레이어랑 통일. 레이어가 눈이랑 불투명도 바꾸면 언두
/// 저장되니까. 기본적으로 레이어 버튼은 그게 기준」.
///
/// Every (cut, camera row) of the track [layerId]'s camera stands on — the
/// row itself first. Empty for any other row.
///
/// ⛔Not a link group either: what a camera HOLDS — its keys, their names
/// and values — stays each cut's own, as a conte row's panels do.
List<({CutId cutId, LayerId layerId})> cameraHeadTargets(
  Project project,
  LayerId layerId,
) => _rowsAtOnePlace(
  project,
  layerId,
  // A cut has one camera row: its place is the row itself.
  placeOf: (cut) => cut.layers.cameraLayer?.id == layerId ? () : null,
  rowAt: (cut, _) => cut.layers.cameraLayer,
);

/// The addresses a HEAD edit lands on: the row's link group
/// ([linkMirrorTargets]), the rows of the same row of its track's conte
/// ([conteHeadTargets]) and, of a camera field ([cameraHead]), every
/// camera of the track ([cameraHeadTargets]) — the closure of the three,
/// the row itself first and each address once. A 겸용 sibling's conte on
/// another track brings that track's conte rows with it: one head is one
/// head.
///
/// What walks it: a row's name, label, blend, static opacity and fold, its
/// transform switch and the shape of its effect chain. ⛔Never the named
/// keys' space or the cel bank — those are the link group's alone.
///
/// ⚠️The track's conte rows are walked though the structure lays the head
/// on them (F-343): it lays them within the TRACK, and a link group leaves
/// it. ↩️F-343 walked the link group alone, and a 겸용 sibling on another
/// track was left wearing the old head — the walk reaches it through the
/// conte row of the track it is linked to.
///
/// [cameraHead]: whether the field is one a track's cameras wear as one as
/// well — the name, the transform switch, the twirl and the static opacity,
/// and not the label.
List<({CutId cutId, LayerId layerId})> headMirrorTargets(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  bool cameraHead = false,
}) {
  final conteHeads = _onceAFamily((row) => conteHeadTargets(project, row));
  final cameraHeads = _onceAFamily(
    (row) => cameraHeadTargets(project, row),
  );
  return _closedFrom(
    project,
    cutId: cutId,
    layerId: layerId,
    next: (at) => [
      ...linkMirrorTargets(project, cutId: at.cutId, layerId: at.layerId),
      ...conteHeads(at.layerId),
      if (cameraHead) ...cameraHeads(at.layerId),
    ],
  );
}

/// [rowsOf] — [conteHeadTargets] or [cameraHeadTargets] — asked once a
/// FAMILY by one walk ([_closedFrom]), not once a row: empty for a row
/// whose answer the walk already holds.
///
/// Each answer ([_rowsAtOnePlace]) names the row asked, then every other
/// cut's row at its place — and each of THOSE answers with every cut's row
/// at that place: the same rows, whichever of them is asked. So past the
/// row asked and one row its answer names, the rest add nothing.
///
/// 🔬a-shift-click-over-cuts-hangs-the-app-at-1500-cuts (2026-11-30): every
/// row of a conte family was asked, each answer a walk of every cut — the
/// cut count squared, on a twirl of the conte row's lanes and on every
/// build of them (a group's rasterize asks its bake, `takeFxToBake`). A
/// press on another cut with the lanes down held the app 0.25 s at 20 cuts,
/// 1.2 s at 100 and 8.8 s at 300 (a test build, S5_BA's copies).
List<({CutId cutId, LayerId layerId})> Function(LayerId row) _onceAFamily(
  List<({CutId cutId, LayerId layerId})> Function(LayerId row) rowsOf,
) {
  final answered = <LayerId>{};
  return (row) {
    if (!answered.add(row)) {
      return const [];
    }
    final rows = rowsOf(row);
    answered.addAll([for (final other in rows.skip(2)) other.layerId]);
    return rows;
  };
}

/// ([cutId], [layerId]) and every address [next] reaches from it, and from
/// those, the row itself first and each address once.
List<({CutId cutId, LayerId layerId})> _closedFrom(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  required Iterable<({CutId cutId, LayerId layerId})> Function(
    ({CutId cutId, LayerId layerId}) at,
  )
  next,
}) {
  // From the cut that HOLDS the row ([conteHeadTargets] says why): the
  // registry keys a row's group by its own cut, and would call a row
  // addressed under another one unlinked.
  final reached = [
    (
      // Never null: [cutId] is stood in.
      cutId: cutWritingRow(project, layerId, standing: cutId)!,
      layerId: layerId,
    ),
  ];
  final seen = {reached.first};
  for (var index = 0; index < reached.length; index += 1) {
    for (final target in next(reached[index])) {
      if (seen.add(target)) {
        reached.add(target);
      }
    }
  }
  return reached;
}

/// The ROWS of [headMirrorTargets] — what [linkMirrorRows] is to the link
/// group: every row a head edit is written to, by id.
List<LayerId> headMirrorRows(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  bool cameraHead = false,
}) => [
  for (final target in headMirrorTargets(
    project,
    cutId: cutId,
    layerId: layerId,
    cameraHead: cameraHead,
  ))
    target.layerId,
];

/// The rows an EYE write to [layerIds] lands on, once each: each row alone
/// — a row's eye is each use's own (T9, `UpdateLayerDisplayCommand`), and a
/// track's conte rows have theirs laid by its structure (F-343) — but for a
/// CAMERA, every camera of its track ([cameraHeadTargets]), whose head the
/// eye is (F-363).
List<LayerId> eyeMirrorRows(Project project, Iterable<LayerId> layerIds) => {
  for (final layerId in layerIds)
    ...switch (cameraHeadTargets(project, layerId)) {
      [] => [layerId],
      final cameras => [for (final camera in cameras) camera.layerId],
    },
}.toList();

/// The rows that EXIST as one with ([cutId], [layerId]) — every use of it:
/// what a merge and a bake ask after (a row with a self in its own cut,
/// whose drawing another row there still wears).
///
/// A linked row is one layer seen from several cuts ([linkMirrorTargets]).
/// And a ROW OF A TRACK'S CONTE — an attach row, or a 공정 folder filing
/// them — is one row of its structure (I-73, the drawn proposal 유저 took
/// on 2026-10-08: 「머리 — … 어태치 구성 … — 트랙의 모든 컷이 하나」, and
/// F-343): it exists in every cut of the track at once, each cut's own link
/// group with it.
///
/// ⛔Not what a DELETE takes ([deleteMirrorTargets]): a row pasted linked
/// into its own cut is another use, and its delete leaves the row it was
/// pasted from. ↩️The delete took this, and the copy's delete took its
/// source with it (Q1 2026-11-23).
///
/// ⛔Not the conte itself. A cut has a conte or has none, cut by cut — the
/// rail keeps the button that makes one in every cut that has none — so
/// one cut's is that cut's alone (and its link group's).
List<({CutId cutId, LayerId layerId})> existenceMirrorTargets(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) => _ridesAConte(project, layerId)
    ? headMirrorTargets(project, cutId: cutId, layerId: layerId)
    : linkMirrorTargets(project, cutId: cutId, layerId: layerId);

/// The rows a DELETE of ([cutId], [layerId]) takes with it — the row's
/// self in every cut ([selvesInEveryCut]) and, for a ROW OF A TRACK'S
/// CONTE, its row of the structure in every cut of the track, each with
/// its selves (I-73, F-343). Taken from one cut alone, the structure would
/// give it back to that cut, empty.
///
/// 🗣️a-row-pasted-linked-takes-its-source-when-deleted-Q1 (유저 2026-11-23:
/// 「그 줄만 지운다 — 겸용 컷 사이는 지금대로」): a row pasted linked into
/// its own cut is ANOTHER use of the drawing, not the row's self — its
/// delete leaves the row it was pasted from, and the 겸용 cuts lose its
/// self there as before.
List<({CutId cutId, LayerId layerId})> deleteMirrorTargets(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  if (!_ridesAConte(project, layerId)) {
    return selvesInEveryCut(project, cutId: cutId, layerId: layerId);
  }
  final conteHeads = _onceAFamily((row) => conteHeadTargets(project, row));
  return _closedFrom(
    project,
    cutId: cutId,
    layerId: layerId,
    next: (at) => [
      ...selvesInEveryCut(project, cutId: at.cutId, layerId: at.layerId),
      ...conteHeads(at.layerId),
    ],
  );
}

/// Whether a DELETE of ([cutId], [layerId]), a direction row, leaves one in
/// every cut it is taken from ([deleteMirrorTargets]) — the sheet's floor: a
/// cut holds one direction row at the least (`withEnsuredSectionLayers`).
///
/// Asked of every cut since a direction row links (F-744): the row's self
/// goes from the 겸용 cuts with it, and one of them can hold it alone.
bool deleteLeavesADirectionRow(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) => deleteMirrorTargets(project, cutId: cutId, layerId: layerId).every(
  (from) =>
      requireCut(project, from.cutId).layers
          .where((layer) => layer.kind == LayerKind.instruction)
          .length >
      1,
);

/// Whether [layerId] is a row of its track's conte structure.
bool _ridesAConte(Project project, LayerId layerId) =>
    conteHeadTargets(project, layerId).isNotEmpty &&
    layerAnywhereOrNull(project, layerId)?.conteKey != null;

/// ([cutId], [layerId]) and its self in every other cut its link group
/// reaches — the n-th of its uses in [cutId] is the n-th there
/// ([LayerLinkRegistry.counterpartIn], I-150) — and never another use in
/// [cutId] itself.
List<({CutId cutId, LayerId layerId})> selvesInEveryCut(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  final registry = project.linkRegistry;
  final group = registry.groupOf(cutId: cutId, layerId: layerId);
  if (group == null) {
    return [(cutId: cutId, layerId: layerId)];
  }
  return [
    (cutId: cutId, layerId: layerId),
    for (final other in {for (final member in group.members) member.cutId})
      if (other != cutId)
        if (registry.counterpartIn(
              cutId: cutId,
              layerId: layerId,
              targetCutId: other,
            )
            case final self?)
          (cutId: other, layerId: self),
  ];
}

/// The transform track ([cutId], [layerId]) keys: the row's own, except the
/// CAMERA row's — the row is its cut's transform header (F-17), and its
/// lanes live on [Cut.camera].
TransformTrack transformTrackOfRow(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
}) {
  final layer = requireLayerAnywhere(project, layerId);
  return layer.kind == LayerKind.camera
      ? requireCut(project, cutId).camera.track
      : layer.transformTrack;
}

/// Every row a write of [after] over ([cutId], [layerId])'s transform track
/// reaches, with the track each one ends up holding: the row itself, with
/// every NAMED key the write moved set on its other keys of that name, and
/// then each 겸용 sibling holding those names.
///
/// "Same name, same value": a transform's lanes are otherwise each use's
/// own ("레인만 각자"), so a named key is the ONLY way a transform number
/// crosses cuts. One law for a layer's transform and a cut's camera (유저
/// 2026-09-11: 「트랜스폼이나 카메라나 똑같으니까 법 싹 하나로 통일해줘」) —
/// which is why every track here is read through [transformTrackOfRow].
List<({CutId cutId, LayerId layerId, TransformTrack track})>
namedTransformWrites(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  required TransformTrack after,
}) {
  final changes = transformNamedKeyChanges(
    transformTrackOfRow(project, cutId: cutId, layerId: layerId),
    after,
  );
  final writes = [
    (
      cutId: cutId,
      layerId: layerId,
      track: transformTrackWithNamedKeys(after, changes),
    ),
  ];
  if (changes.isEmpty) {
    return writes;
  }
  for (final target in linkMirrorTargets(
    project,
    cutId: cutId,
    layerId: layerId,
  )) {
    if (target.cutId == cutId && target.layerId == layerId) {
      continue;
    }
    final current = transformTrackOfRow(
      project,
      cutId: target.cutId,
      layerId: target.layerId,
    );
    final next = transformTrackWithNamedKeys(current, changes);
    if (next != current) {
      writes.add((cutId: target.cutId, layerId: target.layerId, track: next));
    }
  }
  return writes;
}

/// The 겸용 (linked) sibling cuts of [cutId] — where NEW structure has to
/// appear too, because layer existence is shared structure.
///
/// A cut qualifies only when EVERY linked layer of [cutId] has a
/// counterpart in it (the mirrors' rule: a partial match means the
/// structure diverged, so we stand down rather than guess). A cut whose
/// layers are all unlinked has no siblings at all.
///
/// A row of a track's conte ([Layer.conteKey]) is that TRACK'S (F-343), and a
/// cut of another track is not asked for one. ↩️It was: where a timeline's
/// conte had a row more, its cuts linked with one another there were linked
/// with none of the other timeline's, and a row added to a 동기컷 there was
/// not in the cut it is one with (2027-01-02, 1.0.1 too).
List<CutId> linkedCutSiblings(Project project, {required CutId cutId}) =>
    linkedSiblingsOf(requireCut(project, cutId), project);

/// What a cut of a block is a 겸용 of in it ([linksWithinBlock]): the place of
/// that cut, and by each of its rows the one linked with it here.
typedef LinkWithinBlock = ({int at, Map<LayerId, LayerId> rows});

/// For each cut of [block] — cuts put down together, a copy's or a
/// duplicate's — the first cut before it in [block] that is its 겸용 sibling
/// ([linkedCutSiblings]); null where none is. What the block's copies are
/// made 겸용 of among themselves, row by row.
///
/// 🗣️F-720 (유저 2026-12-16): 「겸용컷끼리 선택해서 붙여넣은건데도 겸용이
/// 풀림. 서로 겸용될 대상 존재하는채로 붙여넣으면 겸용인상태이도록. 없으면
/// 무시」 — a sibling outside the block is no partner.
List<LinkWithinBlock?> linksWithinBlock(Project project, List<CutId> block) => [
  for (final (at, cutId) in block.indexed)
    switch (_placeOfFirst(
      block.take(at),
      linkedCutSiblings(project, cutId: cutId),
    )) {
      final place? => (
        at: place,
        rows: {
          for (final row in requireCut(project, block[place]).layers)
            row.id: ?project.linkRegistry.counterpartIn(
              cutId: block[place],
              layerId: row.id,
              targetCutId: cutId,
            ),
        },
      ),
      null => null,
    },
];

int? _placeOfFirst(Iterable<CutId> earlier, List<CutId> siblings) {
  for (final (place, cutId) in earlier.indexed) {
    if (siblings.contains(cutId)) {
      return place;
    }
  }
  return null;
}

/// [linkedCutSiblings] of a cut at hand, in whichever timeline of [project]
/// it stands.
List<CutId> linkedSiblingsOf(Cut cut, Project project) {
  final registry = project.linkRegistry;
  final cutId = cut.id;
  if (!registry.linksARowOf(cutId)) {
    return const [];
  }
  var linkedLayerCount = 0;
  var ofTheConte = 0;
  final counterpartsByCut = <({CutId cutId, bool onItsTrack}), int>{};
  for (final layer in cut.layers) {
    final group = registry.groupOf(cutId: cutId, layerId: layer.id);
    if (group == null) {
      continue;
    }
    final track = group.members
        .firstWhere((member) => member.cutId == cutId)
        .trackId;
    final isOfTheConte = layer.conteKey != null;
    linkedLayerCount += 1;
    ofTheConte += isOfTheConte ? 1 : 0;
    // Per LAYER, per cut: "has a counterpart there" is a boolean — a cut
    // holding TWO members of one group (link-duplicate inside a linked
    // cut) used to count 2 against this layer's 1 and fail the
    // full-match test below, silently excluding a genuine 겸용 sibling.
    // A resize then broke the size lockstep, and the sibling's first
    // stroke destroyed the shared cel bank (adversarial review).
    final cutsWithCounterpart = {
      for (final member in group.members)
        if (member.cutId != cutId)
          if (member.trackId == track || !isOfTheConte)
            (cutId: member.cutId, onItsTrack: member.trackId == track),
    };
    for (final target in cutsWithCounterpart) {
      counterpartsByCut[target] = (counterpartsByCut[target] ?? 0) + 1;
    }
  }
  return [
    for (final MapEntry(key: target, value: held) in counterpartsByCut.entries)
      if (held == linkedLayerCount - (target.onItsTrack ? 0 : ofTheConte))
        target.cutId,
  ];
}

/// The cuts whose pictures lie on one paper with [cutId]'s, itself first:
/// each with a row that keeps its cels with a row of one of them. A cel
/// lies on one paper, whatever cuts show it.
///
/// ⚠️Not the [linkedCutSiblings], who hold every linked row there is here.
/// ↩️A canvas took those along: a cut shown in two timelines, linked in one
/// of them with a cut whose conte has a row more, kept its old size in the
/// other, and the rows whose pictures are kept there showed empty in every
/// one of the cuts (01-01, 1.0.1 too).
List<CutId> cutsOnOnePaper(Project project, {required CutId cutId}) {
  final cuts = [cutId];
  for (var at = 0; at < cuts.length; at += 1) {
    for (final group in project.linkRegistry.groups) {
      if (group.members.any((row) => row.cutId == cuts[at])) {
        cuts.addAll({
          for (final row in group.members)
            if (!cuts.contains(row.cutId)) row.cutId,
        });
      }
    }
  }
  return cuts;
}

/// [cutId]'s 겸용 — its [linkedCutSiblings] but its own 동기컷's other cuts,
/// the cut itself standing in other timelines (I-150-Q3: 「배지에도
/// 겸용이란 이름이아니라 동기컷? 뭐 그런식으로 따로 표시」).
List<CutId> linkedCutsBeyondItsSync(Project project, {required CutId cutId}) {
  final itself = project.linkRegistry.syncOf(cutId)?.cuts ?? const <CutId>[];
  return [
    for (final sibling in linkedCutSiblings(project, cutId: cutId))
      if (!itself.contains(sibling)) sibling,
  ];
}

/// [cutId]'s 겸용 group as CUTS, in TRACK order: the cut itself and its
/// [linkedCutSiblings] — the cut alone when it is linked to none. The FIRST
/// is the group's owner.
///
/// Track order, never 「the open cut first」: a group is one thing to
/// whatever reads it — the envelope's CUT lines and its ink's owner, the
/// export's joined cut name, the cut a cel is composited in (F-300) — and
/// what it reads must not depend on which sibling happens to be open.
///
/// ↩️Each of those walked the tracks for itself.
List<Cut> linkedCutGroupInTrackOrder(Project project, {required CutId cutId}) =>
    LinkedCutGroups(project).of(requireCut(project, cutId));

/// [linkedCutGroupInTrackOrder] for a reader asking of every cut: the tracks
/// are walked once, not once to each cut.
///
/// ⚠️F-531: 400 cuts spent a third of the conte's reading walking them
/// (12ms of 37ms, measured), and that grows with the square of the cuts.
final class LinkedCutGroups {
  LinkedCutGroups(this._project);

  final Project _project;

  late final Map<CutId, ({int place, Cut cut})> _placed = {
    for (final (place, cut) in [
      for (final track in _project.tracks) ...track.cuts,
    ].indexed)
      cut.id: (place: place, cut: cut),
  };

  /// [cut]'s group, in track order. A member no track holds is left out.
  List<Cut> of(Cut cut) {
    final siblings = linkedSiblingsOf(cut, _project);
    if (siblings.isEmpty) {
      return [cut];
    }
    final members = [
      for (final id in {cut.id, ...siblings})
        ?_placed[id],
    ]..sort((a, b) => a.place.compareTo(b.place));
    return [for (final member in members) member.cut];
  }
}

/// [layerId]'s counterpart inside [targetCutId] — the member of its link
/// group that lives there, or null when the row does not reach that cut.
///
/// A new row's ANCHORS (its folder, the base it attaches to) are ids from
/// the origin cut; a mirrored copy has to point at the sibling's own rows
/// instead, and a missing counterpart means the structure diverged there.
LayerId? linkCounterpartIn(
  Project project, {
  required CutId cutId,
  required LayerId layerId,
  required CutId targetCutId,
}) => project.linkRegistry.counterpartIn(
  cutId: cutId,
  layerId: layerId,
  targetCutId: targetCutId,
);

/// How the rows of [sibling] stand after the same MOVE that left [source]'s
/// as they are given — [movedIds] the run that travelled, [folderIds] the
/// rows it put in another folder — with the folders it changes there. Null
/// where the sibling shares none of the moved rows, or not the folder they
/// joined, or takes that one along — as the folder that moved, one in it, or
/// one filing what rides the base that moved: the structures have diverged,
/// and the mirrors' rule is to stand down rather than guess.
///
/// Stack ORDER is shared structure, like existence and kind, so a row moved
/// in one use site moves in all of them. It cannot be copied verbatim: a
/// sibling holds rows the source does not (its own SE/CAM fixtures,
/// unlinked rows), so the run is put where a row added there would be
/// ([mirroredSeat]). A folder takes along what it holds THERE, and a base the
/// rows riding it there.
///
/// ↩️It took what it holds in the source: a row that is in it here and out of
/// it there was moved beside it, and named where the run landed - so the
/// folder went into no other there (상담, 01-01).
///
/// Its side of the base it rides there is what its rows there say, which the
/// move has turned with those here. ↩️A folder's was told by the stack it had
/// not moved in yet: let go under the base, it stood over it in the other
/// cut, with the rows that ride below (01-01, against 1.0.1). ↩️And then by
/// its side here, which may be of another base: let go under one the other
/// cut has none of, it went under the one it rode there still (01-02).
///
/// ↩️It stood above its neighbour below whatever folder either was in. The
/// two cuts' rows in orders of their own (겸용 변경 pairs them and moves
/// none), a row put in a folder was left among the rows outside it — and
/// what was mirrored beside it next stood there too.
({List<LayerId> order, Map<LayerId, LayerId?> folderIds})?
mirroredPlacementAfterMove(
  LayerLinkRegistry links, {
  required CutRows source,
  required Set<LayerId> movedIds,
  required Map<LayerId, LayerId?> folderIds,
  required CutRows sibling,
}) {
  LayerId? there(LayerId row) => links.counterpartIn(
    cutId: source.cutId,
    layerId: row,
    targetCutId: sibling.cutId,
  );

  LayerId? folderAmong(LayerId? folderId, Set<LayerId> among) => sibling.layers
      .ancestryOf(folderId)
      .where((folder) => among.contains(folder.id))
      .firstOrNull
      ?.id;
  LayerId? baseOf(Layer row) => attachGroupBaseOf(row, sibling.layers);
  // What moved of itself, not with a folder it is in.
  final alone = [
    for (final Layer(:id, :folderId) in source.layers)
      if (movedIds.contains(id) && !movedIds.contains(folderId))
        if (there(id) case final itself?)
          if (sibling.layers.byId(itself) case final row?) (from: id, row: row),
  ];
  final aloneIds = {for (final (from: _, :row) in alone) row.id};
  // One that rides another of them THERE goes with it, and one in a folder
  // that moved there with that, unless it was put in another here.
  final tops = [
    for (final each in alone)
      if (!aloneIds.difference({each.row.id}).contains(baseOf(each.row)) &&
          (folderIds.containsKey(each.from) ||
              folderAmong(each.row.folderId, aloneIds) == null))
        each,
  ];
  if (tops.isEmpty) {
    return null;
  }
  final topIds = {for (final (from: _, :row) in tops) row.id};
  // Each goes with what it holds and what rides it THERE, as those stand.
  LayerId goesWith(Layer row) => topIds.contains(row.id)
      ? row.id
      : folderAmong(row.folderId, topIds) ?? baseOf(row) ?? row.id;
  final moved = {
    for (final (from: _, row: top) in tops)
      for (final row in sibling.layers)
        if (goesWith(row) == top.id) row.id,
  };
  final bases = {
    for (final (from: _, :row) in tops)
      if (baseOf(row) case final base when !moved.contains(base)) base,
  };
  final rides = bases.length == 1 ? bases.single : null;
  final riding = sibling.layers
      .where((row) => moved.contains(row.id))
      .where((row) => row.attachedToLayerId == rides)
      .firstOrNull;
  // They land in ONE folder: the one they joined, or where they stayed in the
  // one they were in, the first's own there. Rows that ride a base have their
  // seat by it, whatever folder is there.
  final joining = tops
      .where((each) => folderIds.containsKey(each.from))
      .firstOrNull;
  final LayerId? landsIn;
  if (joining == null) {
    landsIn = tops.first.row.folderId;
  } else if (folderIds[joining.from] case final joined?) {
    landsIn = there(joined);
    if (rides == null &&
        (landsIn == null || folderAmong(landsIn, moved) != null)) {
      return null;
    }
  } else {
    landsIn = null;
  }
  final rest = [
    for (final row in sibling.layers)
      if (!moved.contains(row.id)) row,
  ];
  final seat = mirroredSeat(
    links,
    source: (
      cutId: source.cutId,
      layers: source.layers,
      index: source.layers.indexWhere((row) => movedIds.contains(row.id)),
    ),
    sibling: (cutId: sibling.cutId, layers: rest),
    home: (
      folderId: landsIn,
      rides: rides,
      side: riding?.attachedPlacement ?? AttachedPlacement.above,
    ),
  );
  final landed = [
    for (final row in sibling.layers)
      if (moved.contains(row.id))
        // What rides a base there is filed with it, where it was.
        if (topIds.contains(row.id) ||
            folderAmong(row.folderId, moved) == null)
          row.copyWith(folderId: seat.folderId)
        else
          row,
  ];
  final laid = _ridersBroughtToTheirBases(
    [
      ...rest.take(seat.index),
      ...landed,
      ...rest.skip(seat.index),
    ],
    {for (final id in movedIds) ?there(id)},
  );
  return (
    order: [for (final row in laid) row.id],
    folderIds: {
      for (final row in laid)
        if (row.folderId != sibling.layers.byId(row.id)!.folderId)
          row.id: row.folderId,
    },
  );
}

/// [rows] with each of [moved] that rides a base and stands out of its run,
/// or across the base from its side, brought to that run's end on its side:
/// one that came in a folder which holds other rows there, and so is none of
/// the group's, or that is in none there and did not come. A folder is on the
/// side it stands on.
///
/// ↩️It was left in that folder, which went where its folder did: the row
/// rode a base another group and a folder stood between (01-01, the save's
/// random hands).
List<Layer> _ridersBroughtToTheirBases(List<Layer> rows, Set<LayerId> moved) {
  var laid = rows;
  for (final row in rows) {
    final base = laid.byId(row.attachedToLayerId ?? row.id);
    if (base == null || base.id == row.id || !moved.contains(row.id)) {
      continue;
    }
    final at = laid.indexOf(row);
    final under = at < laid.indexOf(base);
    if (at >= attachedGroupStartIndex(base.id, laid) &&
        at < attachedGroupEndIndex(base.id, laid) &&
        (row.kind.groupsLayers ||
            under == (row.attachedPlacement == AttachedPlacement.below))) {
      continue;
    }
    final others = [
      for (final other in laid)
        if (other.id != row.id) other,
    ];
    laid = others
      ..insert(
        newAttachedRowIndex(base.id, others, row.attachedPlacement),
        row.copyWith(folderId: base.folderId),
      );
  }
  return laid;
}

/// A cut's rows as a seat is looked for among them: the cut's own, or the
/// working copy of a command still laying them.
typedef CutRows = ({CutId cutId, List<Layer> layers});

/// A seat among them: a row inserted at [index] stands above those before
/// it.
typedef CutSeat = ({CutId cutId, List<Layer> layers, int index});

/// What a row is of in a cut: the folder it is in, and the base it rides, on
/// which side of it (none: it rides none).
typedef RowHome = ({
  LayerId? folderId,
  LayerId? rides,
  AttachedPlacement side,
});

/// Where a row at [source]'s seat stands in [sibling]: its seat among the
/// rows there ([mirroredInsertionIndex]), in the folder of its [home] there
/// where it may stand in that one.
///
/// An attach group is one run, and what files its rows holds no other: a row
/// of none stands past the group and out of its folders, one that rides
/// stands in the group — where its folder holds other rows there, in the
/// base's folder, by the row of the group it stands by.
///
/// ⛔ONE law for every row a 겸용 cut takes because its twin did — a row
/// added (`AddLayerCommand`), a linked paste (`LinkDuplicateLayerCommand`),
/// a row only one of two cuts made 겸용 held (`ConvertToLinkedCutCommand`,
/// which put it on top of the stack) — and for the rows moved there
/// ([mirroredPlacementAfterMove]).
///
/// ↩️The two cuts were taken to file alike and to group alike, and the seat
/// alone was asked: a row pasted past a group in one cut stood in the middle
/// of it in the other, whose group had a row more, and one of a folder that
/// files a base's rows in the other stood among those (01-01, the save's
/// random hands).
({int index, LayerId? folderId}) mirroredSeat(
  LayerLinkRegistry registry, {
  required CutSeat source,
  required CutRows sibling,
  required RowHome home,
}) {
  final (:folderId, :rides, :side) = home;
  final rows = sibling.layers;
  int seatIn(LayerId? folder) => mirroredInsertionIndex(
    registry,
    source: source,
    sibling: sibling,
    folderId: folder,
  );
  final base = rides == null ? null : rows.byId(rides);
  if (base == null) {
    final filing = rows
        .ancestryOf(folderId)
        .where((folder) => attachGroupBaseOf(folder, rows) != null)
        .lastOrNull;
    final folder = filing == null ? folderId : filing.folderId;
    return (
      index: newRowPlacement(rows, seatIn(folder)).index,
      folderId: folder,
    );
  }
  final at = rows.indexOf(base);
  final (start, end) = (
    attachedGroupStartIndex(base.id, rows),
    attachedGroupEndIndex(base.id, rows),
  );
  if (folderId != base.folderId &&
      _filesTheRowsOf(base, folderId, rows, side: side)) {
    return (index: seatIn(folderId), folderId: folderId);
  }
  // ↩️Where the base is in a folder here and its twin in none, or in another,
  // the group's end was its seat whatever it stood by: a row added next to
  // the conte stood next to it in one cut and past its rows in the other, and
  // the conte's structure read two rows of it (2027-01-02, 1.0.1 too).
  final index = seatIn(base.folderId);
  final (from, to) = side == AttachedPlacement.below
      ? (start, at)
      : (at + 1, end);
  return (
    index: index >= from && index <= to
        ? index
        : newAttachedRowIndex(base.id, rows, side),
    folderId: base.folderId,
  );
}

/// Whether [folder] files rows riding [base] on [side] of it in [rows]: one
/// that does, or an empty one at that end of their run — by itself, or in
/// one that holds nothing but such.
bool _filesTheRowsOf(
  Layer base,
  LayerId? folder,
  List<Layer> rows, {
  required AttachedPlacement side,
}) {
  final over = rows.ancestryOf(folder);
  if (over.isEmpty) {
    return false;
  }
  if (attachGroupBaseOf(over.first, rows) case final filed?) {
    return filed == base.id && attachGroupSideOf(over.first, rows) == side;
  }
  final outer = over
      .where((it) => it.folderId == base.folderId)
      .firstOrNull;
  if (outer == null) {
    return false;
  }
  final held = rows.subtreeMembersOf(outer.id);
  return held.every((row) => row.kind.groupsLayers) &&
      rows.indexOf(outer) ==
          switch (side) {
            AttachedPlacement.above =>
              attachedGroupEndIndex(base.id, rows) + held.length,
            AttachedPlacement.below =>
              attachedGroupStartIndex(base.id, rows) - 1,
          };
}

/// Where a layer inserted at [source]'s index among its cut's rows must sit
/// in [sibling]'s own list, in [folderId] there (none = the top level) —
/// where [mirroredSeat] starts from.
///
/// The layer list runs bottom-up (inserting ABOVE a row is `index + 1`),
/// so this walks DOWN from the insertion point for the nearest LINKED
/// neighbour and lands just above that neighbour's counterpart. Rows the
/// sibling does not share (its own SE/CAM fixtures) are skipped rather
/// than counted, which is what keeps the two lists from drifting apart
/// when their fixture rows differ. No linked neighbour below the
/// insertion point means the bottom of the sibling's list — of
/// [folderId]'s run, for a row in one.
///
/// A counterpart that stands in another folder than the source's neighbour
/// does is no place to stand by: one deeper than [folderId] is passed with
/// the folder it is in, one outside it is skipped. ↩️The two stacks were
/// taken to nest alike, which holds between the cuts a 겸용 was made of and
/// not between two that were each their own (겸용 변경): the row would have
/// stood in the middle of a folder's run without belonging to it
/// ([folderStructureProblem]).
int mirroredInsertionIndex(
  LayerLinkRegistry registry, {
  required CutSeat source,
  required CutRows sibling,
  required LayerId? folderId,
}) {
  final below = source.layers.take(source.index).toList();
  for (final neighbour in below.reversed) {
    final there = registry.counterpartIn(
      cutId: source.cutId,
      layerId: neighbour.id,
      targetCutId: sibling.cutId,
    );
    final seat = _seatAboveIn(sibling.layers, there, folderId);
    if (seat != null) {
      return seat;
    }
  }
  if (folderId == null) {
    return 0;
  }
  final bottomOfTheFolder = sibling.layers.indexWhere(
    (row) =>
        row.id == folderId ||
        sibling.layers.isInsideFolder(row.folderId, folderId),
  );
  return bottomOfTheFolder == -1 ? sibling.layers.length : bottomOfTheFolder;
}

/// The seat right above [row] in [layers], for a row of the folder
/// [folderId] (none = the top level): above [row] itself, or above the
/// folder of that level it is in — null where [row] is not there, or not
/// under [folderId].
int? _seatAboveIn(List<Layer> layers, LayerId? row, LayerId? folderId) {
  final at = layers.indexWhere((layer) => layer.id == row);
  if (at == -1) {
    return null;
  }
  // From the row outward, up to the folder it is to stand in.
  final outward = [layers[at], ...layers.ancestryOf(layers[at].folderId)];
  final level = folderId == null
      ? outward.length
      : outward.indexWhere((layer) => layer.id == folderId);
  // -1: elsewhere. 0: [row] is that folder, whose members stand below it.
  return level < 1 ? null : layers.indexOf(outward[level - 1]) + 1;
}
