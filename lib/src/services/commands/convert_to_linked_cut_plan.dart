import '../../models/attached_layer_resolve.dart'
    show attachedBaseOf, attachedRowAsShown, isSyncedAttachedLayer;
import '../../models/cel_pictures.dart'
    show picturesOf, rowNamingItsFamilysCels;
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart'
    show LayerEffect, effectsWithRowsRenamed;
import '../../models/layer_folder.dart'
    show LayerFolderIndex, attachGroupBaseOf;
import '../../models/layer_id.dart';
import '../../models/layer_link_registry.dart';
import '../../models/project.dart';
import '../../models/row_settings.dart';
import '../project_lookup.dart' show attachedMirrorGroupOf;
import 'link_mirror.dart' show CutRows;
import 'one_key_a_name.dart';

/// The 겸용 변경 plan: what linking [targetCutId] to [originCutId] will
/// do, computed BEFORE executing — this is the data the friendly
/// confirmation dialog shows (링크 목록, 교체 장수, 새로 나타나는 항목,
/// 보존 팁, undo 명시), and the command's exact work order.
///
/// Rules (user-confirmed): matching is by NAME ([partnersByOrigin] pairs
/// namesakes) — the SINGLETON kinds (one
/// conte row, one camera row a cut) by KIND; conflicts resolve
/// **원본 승리** exactly once at conversion; unique frames JOIN the
/// shared bank both ways; layers present on one side only UNION into the
/// other with empty timelines (완전 미러).
class ConvertToLinkedCutPlan {
  const ConvertToLinkedCutPlan({
    required this.layerPairs,
    required this.originOnlyLayerIds,
    required this.targetOnlyLayerIds,
    required this.replacedFrames,
    required this.replacedSettings,
    required this.replacedEffects,
    required this.replacedKeys,
    required this.joiningFrameCount,
  });

  /// Matched (origin layer, target layer) pairs that will link — by name,
  /// or by kind for a singleton kind.
  final List<({LayerId originLayerId, LayerId targetLayerId})> layerPairs;

  /// Origin drawing layers with no partner in the target — the target
  /// gains linked copies with empty timelines.
  final List<LayerId> originOnlyLayerIds;

  /// Target drawing layers with no partner in the origin — the origin
  /// gains linked copies with empty timelines.
  final List<LayerId> targetOnlyLayerIds;

  /// The target's drawings the origin's take the place of ("같은 이름의
  /// 그림 n장이 원본 컷의 그림으로 바뀝니다") — by target row, so the 안내문
  /// can name each one (I-18 link-notice-Q1: 「겸용 변환 안내문을 목록으로」),
  /// or by the row linked with that one that alone holds it:
  /// those of a name both sides hold under DIFFERENT ids, and those the two
  /// hold as one cel and changed apart since ([_changedApart]).
  final Map<LayerId, List<FrameId>> replacedFrames;

  /// What the target's rows are set to that becomes the origin's, by target
  /// row ([rowSetAs]) — so the 안내문 names each. Of a row's effects it says
  /// what the going of [replacedEffects] does not.
  final Map<LayerId, List<RowSetting>> replacedSettings;

  /// The effects the target's rows let go of, by target row — the group
  /// wears the origin's chain from here on ([effectsReplacedByLinking]) — so
  /// the 안내문 names each, as it does the drawings.
  final Map<LayerId, List<LayerEffect>> replacedEffects;

  /// The names on the target's rows whose key becomes the origin's, by
  /// target row ([namesReplacedByLinking]) — so the 안내문 names each.
  final Map<LayerId, NamesReplaced> replacedKeys;

  /// How many [replacedFrames] there are.
  int get replacedFrameCount => replacedFrames.values.fold(
    0,
    (count, frames) => count + frames.length,
  );

  /// Target-only frames joining the shared bank (visible from the origin
  /// afterwards — the union is bidirectional).
  final int joiningFrameCount;

  bool get linksAnything =>
      layerPairs.isNotEmpty ||
      originOnlyLayerIds.isNotEmpty ||
      targetOnlyLayerIds.isNotEmpty;
}

/// Per matched layer pair: how the TARGET's frames map into the merged
/// bank (the command executes exactly this).
class LayerMergeResolution {
  const LayerMergeResolution({
    required this.originLayerId,
    required this.targetLayerId,
    required this.retargetedFrameIds,
    required this.joiningFrameIds,
    this.joiningUnder = const {},
    this.picturesHandedOver = const {},
  });

  final LayerId originLayerId;
  final LayerId targetLayerId;

  /// Target frame id → origin frame id, for same-NAME frames with
  /// different ids (원본 승리: exposures retarget, the target's own
  /// picture is superseded).
  final Map<FrameId, FrameId> retargetedFrameIds;

  /// Target-only frames whose cels move into the canonical bank.
  final List<FrameId> joiningFrameIds;

  /// The id a joining frame takes in the bank where it is not its own: the
  /// bank holds another drawing under that one. [retargetedFrameIds] aims
  /// the target's blocks at it.
  final Map<FrameId, FrameId> joiningUnder;

  /// Target frames whose PICTURE goes to the origin frame that takes their
  /// place, which held none — nothing the target drew is let go of. None in
  /// a 겸용 변경, where the origin's stands as it is and the 안내문 has said so.
  final Map<FrameId, FrameId> picturesHandedOver;
}

/// A picture on a row of one of the two cuts.
typedef RowsPicture = ({CutId cutId, Layer row, PictureId picture});

/// Whether the two pictures are one (`BrushFrameStore.knownToShowOnePicture`):
/// the one that takes the other's place, and the target's whose place it is.
typedef ShowOnePicture = bool Function(RowsPicture taker, RowsPicture target);

/// The rows of two cuts that are known to be one, whatever they are called
/// and wherever they stand: by a row of the origin, the one of the target.
final class RowsKnownAsOne {
  /// [pairs] are, and any other may be.
  const RowsKnownAsOne(this.pairs, {this.cels = const {}}) : isAll = false;

  /// [pairs] are, and no other is: two copies, of what their sources were.
  ///
  /// ↩️A row of one name in each, which the sources had let go of each
  /// other, was one again in the copies, and the later cut's showed the
  /// earlier's picture (2027-01-02, 1.0.1 too).
  const RowsKnownAsOne.all(this.pairs, {this.cels = const {}}) : isAll = true;

  static const none = RowsKnownAsOne({});

  final Map<LayerId, LayerId> pairs;

  /// By a cel of the target, the origin's it was copied from, or that was
  /// copied from the one it was: of two in a row that have one name, which
  /// it is ([resolveLayerMerge]).
  final Map<FrameId, FrameId> cels;
  final bool isAll;

  /// The rows of [cut] that can be one with the other cut's, or go to it.
  List<Layer> of(Cut cut) {
    final own = isAll ? {...pairs.keys, ...pairs.values} : null;
    return [
      for (final layer in cut.layers)
        if (layer.kind.linksIntoLinkedCut && (own?.contains(layer.id) ?? true))
          layer,
    ];
  }
}

/// What is known of two cuts that are to be one besides what they hold: the
/// `rows` that are one, and — `showOnePicture` — what the 안내문 says of the
/// drawings is asked of ([ConvertToLinkedCutPlan.replacedFrames]). The
/// command, which links alike whatever they show, asks it of none.
typedef KnownOfTwoCuts = ({
  RowsKnownAsOne rows,
  ShowOnePicture? showOnePicture,
});

/// Computes the 겸용 변경 plan. Pure — safe to call for the dialog and
/// again inside the command.
ConvertToLinkedCutPlan planConvertToLinkedCut({
  required Project project,
  required Cut originCut,
  required Cut targetCut,
  KnownOfTwoCuts known = const (
    rows: RowsKnownAsOne.none,
    showOnePicture: null,
  ),
}) {
  final showOnePicture = known.showOnePicture;
  final originDrawing = known.rows.of(originCut);
  final targetDrawing = known.rows.of(targetCut);
  final links = project.linkRegistry;
  Object originBank(Layer row) =>
      links.bankOf(cutId: originCut.id, layerId: row.id);
  Object targetBank(Layer row) =>
      links.bankOf(cutId: targetCut.id, layerId: row.id);
  final partners = partnersByOrigin(
    links,
    origin: (cutId: originCut.id, layers: originDrawing),
    target: (cutId: targetCut.id, layers: targetDrawing),
    known: known.rows.pairs,
  );
  // The target's row an origin's is linked to once all are: its partner, or
  // the copy the target gains of it — which no row the target has is.
  LayerId? there(LayerId id) =>
      originDrawing.byId(id) == null ? null : partners[id]?.id ?? id;
  final matchedTargetIds = <LayerId>{};
  final matchedOriginIds = <LayerId>{};

  final pairs = <({LayerId originLayerId, LayerId targetLayerId})>[];
  final replaced = <LayerId, Set<FrameId>>{};
  final replacedSettings = <LayerId, List<RowSetting>>{};
  final replacedEffects = <LayerId, List<LayerEffect>>{};
  final replacedKeys = <LayerId, NamesReplaced>{};
  var joining = 0;
  final cels = _CelsOfThePairs(
    project,
    cuts: (origin: originCut, target: targetCut),
    partners: partners,
    copies: known.rows.cels,
  );
  for (final origin in originDrawing) {
    final target = partners[origin.id];
    if (target == null) {
      continue;
    }
    matchedTargetIds.add(target.id);
    matchedOriginIds.add(origin.id);
    // Already linked to each other (e.g. a 겸용 re-run): nothing to do.
    if (originBank(origin) == targetBank(target)) {
      continue;
    }
    pairs.add((originLayerId: origin.id, targetLayerId: target.id));
    for (final (:row, :cel)
        in cels.replaced(origin, target, showOnePicture: showOnePicture)) {
      replaced.putIfAbsent(row, () => {}).add(cel);
    }
    final effects = effectsReplacedByLinking(origin: origin, target: target);
    if (effects.isNotEmpty) {
      replacedEffects[target.id] = effects;
    }
    final settings = rowSettingsApart(
      target.copyWith(
        effects: [
          for (final effect in target.effects)
            if (!effects.contains(effect)) effect,
        ],
      ),
      rowSetAs(origin, row: target, there: there),
    );
    if (settings.isNotEmpty) {
      replacedSettings[target.id] = settings;
    }
    final keys = namesReplacedByLinking(
      project,
      origin: (cutId: originCut.id, layerId: origin.id),
      target: (cutId: targetCut.id, layerId: target.id),
    );
    if (keys.transform.isNotEmpty || keys.effects.isNotEmpty) {
      replacedKeys[target.id] = keys;
    }
    joining += cels.resolutionOf(origin, target).joiningFrameIds.length;
  }

  for (final alone in targetDrawing) {
    if (!matchedTargetIds.contains(alone.id)) {
      for (final (:row, :cel)
          in cels.hungNowhere(alone, showOnePicture: showOnePicture)) {
        replaced.putIfAbsent(row, () => {}).add(cel);
      }
    }
  }

  return ConvertToLinkedCutPlan(
    layerPairs: pairs,
    // Name-matched but ALREADY-LINKED layers are neither pairs nor
    // "only" — filtering on matched ids (not pairs) keeps a 겸용 re-run
    // from inserting duplicate copies of already-linked layers.
    originOnlyLayerIds: [
      for (final origin in originDrawing)
        if (!matchedOriginIds.contains(origin.id)) origin.id,
    ],
    targetOnlyLayerIds: [
      for (final target in targetDrawing)
        if (!matchedTargetIds.contains(target.id)) target.id,
    ],
    replacedFrames: {
      for (final MapEntry(key: row, value: cels) in replaced.entries)
        row: [...cels],
    },
    replacedSettings: replacedSettings,
    replacedEffects: replacedEffects,
    replacedKeys: replacedKeys,
    joiningFrameCount: joining,
  );
}

/// How the cels of the rows that link come to be one bank's, a pair at a
/// time — each row with the cels every row linked with it names
/// ([rowNamingItsFamilysCels]).
class _CelsOfThePairs {
  _CelsOfThePairs(
    this._project, {
    required ({Cut origin, Cut target}) cuts,
    required Map<LayerId, Layer> partners,
    required Map<FrameId, FrameId> copies,
  }) : _originCut = cuts.origin,
       _targetCut = cuts.target,
       _copies = copies,
       _joined = [
         for (final MapEntry(key: id, value: target) in partners.entries)
           (origin: cuts.origin.layers.byId(id)!, target: target),
       ];

  final Project _project;
  final Cut _originCut;
  final Cut _targetCut;

  /// [RowsKnownAsOne.cels].
  final Map<FrameId, FrameId> _copies;

  final List<({Layer origin, Layer target})> _joined;

  final _resolved = <LayerId, LayerMergeResolution>{};

  /// [row] and the rows linked with it.
  List<Layer> _familyOf(Cut cut, Layer row) => [
    row,
    ...?attachedMirrorGroupOf(
      _project,
      cutId: cut.id,
      attached: row,
    )?.others,
  ];

  /// How [target]'s cels come into [origin]'s bank ([resolveLayerMerge]).
  LayerMergeResolution resolutionOf(Layer origin, Layer target) {
    if (_resolved[target.id] case final known?) {
      return known;
    }
    // A row may ride one it is linked with, whose cels are its own: what is
    // asked of it on the way is told as its own names and ids have it.
    // ↩️It asked itself without end (2027-01-02).
    final alone = _resolved[target.id] = _resolve(origin, target, const {});
    final reaimed = _reaimedUnder(target);
    return reaimed.isEmpty
        ? alone
        : _resolved[target.id] = _resolve(origin, target, reaimed);
  }

  LayerMergeResolution _resolve(
    Layer origin,
    Layer target,
    Map<FrameId, FrameId> reaimed,
  ) {
    final origins = _familyOf(_originCut, origin);
    final targets = _familyOf(_targetCut, target);
    return resolveLayerMerge(
      origin: rowNamingItsFamilysCels(origin, origins),
      target: rowNamingItsFamilysCels(target, targets),
      mirrors: mirrorsReplaced(
        mirrorsHeldBy(targets),
        origins: mirrorsHeldBy(origins),
        reaimed: reaimed,
      ),
      copies: _copies,
    );
  }

  /// The cels of the base [target] rides that are the origin's now: the base
  /// has a partner, or a row linked with it has.
  Map<FrameId, FrameId> _reaimedUnder(Layer target) {
    final base = attachedBaseOf(target, _targetCut.layers);
    if (base == null) {
      return const {};
    }
    Object bankOf(Layer row) => _project.linkRegistry.bankOf(
      cutId: _targetCut.id,
      layerId: row.id,
    );
    final bank = bankOf(base);
    for (final (:origin, target: joined) in _joined) {
      if (bankOf(joined) == bank) {
        return resolutionOf(origin, joined).retargetedFrameIds;
      }
    }
    return const {};
  }

  /// The cels of [alone], a row of the target's that joins none of the
  /// origin's, that hang nowhere once its base's cels are the origin's
  /// (`RowsBeingLinked.rehangTheRowsLeft`), each by the row that holds it:
  /// one of its own is on the cel that takes the place of theirs, and shows
  /// another picture.
  Iterable<({LayerId row, FrameId cel})> hungNowhere(
    Layer alone, {
    required ShowOnePicture? showOnePicture,
  }) {
    final family = _familyOf(_targetCut, alone);
    final here = rowNamingItsFamilysCels(alone, family);
    final cutId = _targetCut.id;
    return [
      for (final MapEntry(key: gone, value: taker) in mirrorsReplaced(
        mirrorsHeldBy(family),
        origins: const {},
        reaimed: _reaimedUnder(alone),
      ).entries)
        if (here.frameById(gone) case final cel?
            when showOnePicture == null ||
                _showAnother(
                  (cutId: cutId, row: here, cel: here.frameById(taker)),
                  (cutId: cutId, row: here, cel: cel),
                  showOnePicture,
                ))
          (row: _holderOf(gone, family), cel: gone),
    ];
  }

  /// The row of [family] that names [cel].
  LayerId _holderOf(FrameId cel, List<Layer> family) =>
      family.firstWhere((row) => row.frameById(cel) != null).id;

  /// The cels of [target] the cels of [origin] take the place of, each by
  /// the row that holds it — [target], or one linked with it: those the
  /// resolution says, and where [showOnePicture] is asked, each of the two
  /// rows' that was changed apart ([_changedApart]).
  ///
  /// A synced attach row's goes by the cel it is on, which has the name: two
  /// on cels of one name that show one picture are no replacing, and the
  /// 안내문 is told of none.
  Iterable<({LayerId row, FrameId cel})> replaced(
    Layer origin,
    Layer target, {
    required ShowOnePicture? showOnePicture,
  }) {
    final takers = resolutionOf(origin, target).retargetedFrameIds;
    final family = _familyOf(_targetCut, target);
    final there = rowNamingItsFamilysCels(
      origin,
      _familyOf(_originCut, origin),
    );
    final here = attachedRowAsShown(
      rowNamingItsFamilysCels(target, family),
      _targetCut.layers,
    );
    bool isReplaced(Frame cel) {
      final taker = takers[cel.id];
      if (showOnePicture == null) {
        return taker != null;
      }
      return taker == null
          ? _changedApart(
              cel,
              (cutId: _originCut.id, row: there),
              (cutId: _targetCut.id, row: here),
              showOnePicture,
            )
          : !isSyncedAttachedLayer(target) ||
                _showAnother(
                  (
                    cutId: _originCut.id,
                    row: there,
                    cel: there.frameById(taker),
                  ),
                  (cutId: _targetCut.id, row: here, cel: cel),
                  showOnePicture,
                );
    }

    return [
      for (final cel in here.frames)
        if (isReplaced(cel))
          (row: _holderOf(cel.id, family), cel: cel.id),
    ];
  }
}

/// Whether [cel], which [target] shows, is a cel of [origin]'s too and shows
/// something else there: the two were 겸용 once, and one was drawn on after
/// they were parted. [target] is the row as its cut shows it
/// ([attachedRowAsShown]): a synced attach row keeps no block of its own.
///
/// ↩️One id was taken for one picture ([resolveLayerMerge]'s 「already the
/// same physical cel」), and the 안내문 said nothing of it: what was drawn
/// apart was gone from the cut with the press, and no list had named it
/// (관제 2026-12-31, card a-cel-changed-apart-is-replaced-without-a-word —
/// 1.0.1 does so).
bool _changedApart(
  Frame cel,
  ({CutId cutId, Layer row}) origin,
  ({CutId cutId, Layer row}) target,
  ShowOnePicture showOnePicture,
) {
  final there = origin.row.frameById(cel.id);
  if (there == null ||
      !target.row.timeline.values.any((block) => block.frameId == cel.id)) {
    return false;
  }
  return _showAnother(
    (cutId: origin.cutId, row: origin.row, cel: there),
    (cutId: target.cutId, row: target.row, cel: cel),
    showOnePicture,
  );
}

/// Whether the cel of the target shows something else than the [taker] of
/// its place.
bool _showAnother(
  ({CutId cutId, Layer row, Frame? cel}) taker,
  ({CutId cutId, Layer row, Frame cel}) target,
  ShowOnePicture showOnePicture,
) {
  final (:cutId, :row, :cel) = taker;
  return cel == null ||
      cel.layers != target.cel.layers ||
      picturesOf(target.cel).any(
        (picture) => !showOnePicture(
          (cutId: cutId, row: row, picture: picture.of(cel.id)),
          (cutId: target.cutId, row: target.row, picture: picture),
        ),
      );
}

/// Which cel of their row each of the [rows] of one link has on which of
/// their base's: the cell links of all of them, the first one's first — a
/// row names those of the cels its own cut has shown.
Map<FrameId, FrameId> mirrorsHeldBy(Iterable<Layer> rows) => {
  for (final row in rows.toList().reversed) ...row.baseFrameLinks,
};

/// [mirrors] — a synced attach row's cels, by its base's — as they hang once
/// its base is one with the origin's and the cels [reaimed] are that one's:
/// each on the cel its base shows there, and where the [origins] have one on
/// it, that one.
///
/// 🚨A mirror is the picture ON a base cel (F-278), so it is told by that
/// cel as a drawing is by its name, and 원본 승리 answers for it too. ↩️Its
/// own links were kept as they were: the base showed the cel of the origin
/// that took its namesake's place, the row had nothing on that one, and what
/// was drawn there was seen no more (2027-01-02, 1.0.1 too).
Map<FrameId, FrameId> mirrorsHungOn(
  Map<FrameId, FrameId> mirrors, {
  required Map<FrameId, FrameId> origins,
  required Map<FrameId, FrameId> reaimed,
}) {
  final hung = <FrameId, FrameId>{
    for (final MapEntry(key: cel, value: mirror) in mirrors.entries)
      if (!reaimed.containsKey(cel)) cel: origins[cel] ?? mirror,
  };
  for (final MapEntry(key: cel, value: taker) in reaimed.entries) {
    if (mirrors[cel] case final mirror?) {
      hung[taker] ??= origins[taker] ?? mirror;
    }
  }
  return hung;
}

/// The cels of [mirrors] another takes the place of as they hang there
/// ([mirrorsHungOn]), each with the one that does.
Map<FrameId, FrameId> mirrorsReplaced(
  Map<FrameId, FrameId> mirrors, {
  required Map<FrameId, FrameId> origins,
  required Map<FrameId, FrameId> reaimed,
}) {
  final hung = mirrorsHungOn(mirrors, origins: origins, reaimed: reaimed);
  final kept = {...hung.values};
  return {
    for (final MapEntry(key: cel, value: mirror) in mirrors.entries)
      if (!kept.contains(mirror)) mirror: hung[reaimed[cel] ?? cel]!,
  };
}

/// Which target row each origin row links to, by origin id.
///
/// Rows pair within their NAME — and a SINGLETON kind within its KIND
/// (F-84): each cut holds one conte row and one camera row whatever they are
/// called, and pairing them by name would union a SECOND one into each cut
/// the moment the names differ.
///
/// 🗣️Several rows may share a name — image rows stack as BOOK, BOOK, …
/// (유저 2026-09-25: 「레이어이름+프레임이름 통해서 같은거끼리 짝짓고, 아니면
/// 쌓인 순서대로」). Within a name, rows pair in three passes: the rows
/// already linked to each other (a 겸용 re-run must find its own partner,
/// not a namesake), then the rows sharing a picture NAME, then the rest in
/// stacking order. ↩️It was one map by name, and of two namesakes the last
/// one silently won.
///
/// Pairs are SAME-KIND only: an image row and an animation row can wear one
/// name, and a cross-kind link group would hand a BG picture to a drawing
/// row (and make updateLayerKind's kind-mirror meaningless). A name
/// collision across kinds simply doesn't match.
///
/// 🚨TWO ROWS EITHER CUT HOLDS APART STAY APART. A row brings every row
/// linked with it into its partner's bank (`linkGroupsJoined`), so where two
/// rows of the one cut share a bank and the other's two of their names do
/// not, the second pair would make one bank of those two: its row has no
/// partner, and each cut gains a copy of the other's, as of any row the
/// other has not. ↩️Both paired. Of two the origin held apart, the pictures
/// the first had moved were in the bank no more — blank in both cuts, and
/// gone from the file with the next save; of two the target did, the second
/// showed the first's under one id, and no 안내문 had said so (2026-12-31,
/// card inner-layers-are-proven-from-every-side ②).
///
/// 🚨A ROW RIDING ANOTHER IS TOLD BY THE ONE IT RIDES: it pairs with a row
/// riding its base's partner, and with no other of its name. ↩️By the name
/// alone it took one that rides elsewhere — a base pasted linked, its attach
/// row on the paste alone, against a cut with the one row — and the other
/// cut's was left on no row, seen no more, once the base it rode was deleted
/// (01-01, 1.0.1 too).
///
/// ⛔Not a folder: which group it is of is each cut's own, by what it holds
/// there, and one of its name on another base, or on none, is it where none
/// is on its own. ↩️It was told so too: the conte's structure gives a cut its
/// folders riding none, and each cut gained one more of every such folder
/// (2027-01-01).
///
/// Those [known] to be one ([RowsKnownAsOne]) pair before any of this.
Map<LayerId, Layer> partnersByOrigin(
  LayerLinkRegistry links, {
  required CutRows origin,
  required CutRows target,
  Map<LayerId, LayerId> known = const {},
}) {
  final (cutId: from, layers: origins) = origin;
  final (cutId: into, layers: targets) = target;
  // A cut's ONE row of a kind pairs by that kind; a row riding another is
  // not it — the conte row's attach rows are storyboard rows, and pair by
  // name like every row ([holdsSingletonOfKind]).
  Object pairingKey(Layer layer) =>
      layer.kind.isSingletonPerCut && !isAttachedLayer(layer)
      ? layer.kind
      : (layer.kind, layer.name);
  final targetsByKey = <Object, List<Layer>>{};
  for (final target in targets) {
    targetsByKey.putIfAbsent(pairingKey(target), () => []).add(target);
  }
  final partners = <LayerId, Layer>{};
  final taken = <LayerId>{};
  // The other cut's bank each bank is one with. Those of a link there is
  // pair first: the rows of a link go by one name (`UpdateLayerNameCommand`).
  final oneWith = <Object, Object>{};
  void pair(Layer origin, Layer target) {
    final there = links.bankOf(cutId: into, layerId: target.id);
    final here = links.bankOf(cutId: from, layerId: origin.id);
    if ((oneWith[here] ?? there) == there && (oneWith[there] ?? here) == here) {
      partners[origin.id] = target;
      taken.add(target.id);
      oneWith[there] = here;
      oneWith[here] = there;
    }
  }

  void pairWhere(
    Iterable<Layer> rows,
    bool Function(Layer origin, Layer target) same,
  ) {
    for (final origin in rows) {
      for (final target
          in targetsByKey[pairingKey(origin)] ?? const <Layer>[]) {
        if (!partners.containsKey(origin.id) &&
            !taken.contains(target.id) &&
            same(origin, target)) {
          pair(origin, target);
        }
      }
    }
  }

  final baseHere = _baseOfEach(origins);
  final baseThere = _baseOfEach(targets);
  // Two that ride none are, too — and one whose base has no partner is on
  // no base with any.
  bool onOneBase(Layer origin, Layer target) => switch (baseHere[origin.id]) {
    null => baseThere[target.id] == null,
    final base =>
      partners.containsKey(base) && partners[base]!.id == baseThere[target.id],
  };

  for (final origin in origins) {
    if (known[origin.id] case final there?) {
      if (targets.byId(there) case final target?) {
        pair(origin, target);
      }
    }
  }
  pairWhere(
    origins,
    (origin, target) =>
        links.counterpartIn(
          cutId: from,
          layerId: origin.id,
          targetCutId: into,
        ) ==
        target.id,
  );
  // The rows that ride none first: a base is paired before those on it.
  for (final riding in [false, true]) {
    final rows = origins.where((row) => (baseHere[row.id] != null) == riding);
    pairWhere(rows, (a, b) => onOneBase(a, b) && _shareAPictureName(a, b));
    pairWhere(rows, onOneBase);
  }
  pairWhere(origins.where((row) => row.kind.groupsLayers), (_, _) => true);
  return partners;
}

/// The base whose attach group each of [rows] is of — null for one of none.
Map<LayerId, LayerId?> _baseOfEach(List<Layer> rows) {
  final folders = LayerFolderIndex(rows);
  return {
    for (final row in rows)
      row.id: attachGroupBaseOf(row, rows, folders: folders),
  };
}

/// Whether [origin] and [target] hold a cel of the same name — the name
/// that is a picture's identity on a row (「같은 이름 = 같은 그림」).
bool _shareAPictureName(Layer origin, Layer target) {
  final names = {
    for (final frame in origin.frames)
      if (frame.celNumber != null) frame.celNumber,
  };
  return target.frames.any((frame) => names.contains(frame.celNumber));
}

/// [ConvertToLinkedCutPlan] resolved to display strings — exactly what
/// the 안내문 dialog shows (the session builds this from the plan).
class ConvertToLinkedCutPreviewData {
  const ConvertToLinkedCutPreviewData({
    required this.targetCutName,
    required this.linkingLayerNames,
    required this.layerNamesAppearingInTarget,
    required this.layerNamesAppearingInOrigin,
    required this.replacedDrawings,
    this.replacedSettings = const [],
    this.replacedEffects = const [],
    this.replacedKeys = const [],
    required this.joiningFrameCount,
    required this.linksAnything,
    this.canvasSizesDiffer = false,
  });

  final String targetCutName;
  final List<String> linkingLayerNames;
  final List<String> layerNamesAppearingInTarget;
  final List<String> layerNamesAppearingInOrigin;

  /// The target's drawings the origin's replace, one line each — the list
  /// the 안내문 shows rather than a count (I-18 link-notice-Q1: 「겸용 변환
  /// 안내문을 목록으로」).
  final List<String> replacedDrawings;

  /// What the target's rows are set to that becomes the origin's, one line
  /// each ([ConvertToLinkedCutPlan.replacedSettings]).
  final List<String> replacedSettings;

  /// The target's effects that go, one line each
  /// ([ConvertToLinkedCutPlan.replacedEffects]).
  final List<String> replacedEffects;

  /// The target's named keys that become the origin's, one line each
  /// ([ConvertToLinkedCutPlan.replacedKeys]).
  final List<String> replacedKeys;
  final int joiningFrameCount;
  final bool linksAnything;

  /// The two cuts do not share a canvas size.
  ///
  /// Linking makes them show ONE physical cel, and a size they disagree on
  /// puts that one picture in two differently-shaped frames. Linking still
  /// goes ahead — the origin's size wins, like its pictures do — but the
  /// target's artwork can end up outside the frame, so the 안내문 says to
  /// match the sizes first.
  final bool canvasSizesDiffer;
}

/// The effects of [target] that go when it links to [origin], whose chain
/// the pair wears ([rowSetAs]): each the origin's chain does not hold — and
/// each it holds with other values, on a row whose values are the group's
/// too ([LayerKind.mirrorsEffects]).
///
/// Which rows an effect reads does not make it another one: a copy names its
/// own cut's.
List<LayerEffect> effectsReplacedByLinking({
  required Layer origin,
  required Layer target,
}) {
  LayerEffect namingNone(LayerEffect effect) =>
      effectsWithRowsRenamed([effect], (_) => null).single;
  final kept = {for (final effect in origin.effects) effect.id: effect};
  return [
    for (final effect in target.effects)
      if (switch (kept[effect.id]) {
        null => true,
        final same =>
          same.kind != effect.kind ||
              origin.kind.mirrorsEffects &&
                  namingNone(same) != namingNone(effect),
      })
        effect,
  ];
}

/// The frame-level merge for one matched pair (원본 승리):
/// - same id → one cel, the origin's as it stands ([_changedApart] says of
///   it what the 안내문 has to);
/// - same name, different id → RETARGET (target's picture superseded);
/// - target-only name → JOIN the bank;
/// - one of [mirrors], a synced attach row's that the origin's has another on
///   the base's cel for ([mirrorsReplaced]) → RETARGET to that one.
LayerMergeResolution resolveLayerMerge({
  required Layer origin,
  required Layer target,
  Map<FrameId, FrameId> mirrors = const {},
  Map<FrameId, FrameId> copies = const {},
}) {
  final originByName = <String?, FrameId>{
    for (final frame in origin.frames) frame.name: frame.id,
  };
  final originNames = {
    for (final frame in origin.frames) frame.id: frame.name,
  };

  final retargeted = <FrameId, FrameId>{};
  final joiningIds = <FrameId>[];
  // ↩️THE IMAGE-LAYER EXCEPTION IS GONE (§6-z23 ③, user-confirmed
  // 2026-07-30): two image rows' single unnamed cels matched each other by
  // POSITION — 「the shared BG links without anyone naming a frame」. 유저
  // 2026-09-12 (F-98): 「이미지 레이어는 이름이 없는 상태인데도 겸용컷이랑
  // 링크되는데, 그게아니라 애니메이션 레이어랑 똑같이 이름이 같아야만
  // 링크되도록. 이름 안정해지면 별개것임」 · 2026-10-04: 「물론 이름이 없으면
  // 독립적인 그림이니까 링크 안되는게 맞음」. One rule for every drawing
  // row: the name is the picture's identity, and no name is no identity.
  for (final frame in target.frames) {
    if (originNames.containsKey(frame.id)) {
      continue; // Already the same physical cel.
    }
    final mirror = mirrors[frame.id];
    if (mirror != null) {
      retargeted[frame.id] = mirror;
      continue;
    }
    // ↩️By its name alone, and of two of one name every block showed the one
    // that stood last (2027-01-02, 1.0.1 too).
    final copied = copies[frame.id];
    final originId = copied != null && originNames[copied] == frame.name
        ? copied
        : originByName[frame.name];
    // UNNAMED frames never conflict (no identity to match on) — they
    // join the bank as the target's own cels.
    if (frame.name != null && originId != null) {
      retargeted[frame.id] = originId;
    } else {
      joiningIds.add(frame.id);
    }
  }
  return LayerMergeResolution(
    originLayerId: origin.id,
    targetLayerId: target.id,
    retargetedFrameIds: retargeted,
    joiningFrameIds: joiningIds,
  );
}
