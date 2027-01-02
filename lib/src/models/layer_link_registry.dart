import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'brush_frame_key.dart';
import 'cut_id.dart';
import 'cut_sync.dart';
import 'layer_id.dart';
import 'track_id.dart';

/// One use site of a linked layer: the (track, cut, layer) address of a
/// member. Linked members share the SAME FrameIds by construction (the
/// link-duplicate command copies them verbatim), so resolving a member's
/// cel to the canonical one only rewrites the cut/layer part of the key.
class LayerLinkMember {
  const LayerLinkMember({
    required this.trackId,
    required this.cutId,
    required this.layerId,
  });

  final TrackId trackId;
  final CutId cutId;
  final LayerId layerId;

  Map<String, dynamic> toJson() => {
    'trackId': trackId.toJson(),
    'cutId': cutId.toJson(),
    'layerId': layerId.toJson(),
  };

  factory LayerLinkMember.fromJson(Map<String, dynamic> json) {
    return LayerLinkMember(
      trackId: TrackId.fromJson(json['trackId'] as Map<String, dynamic>),
      cutId: CutId.fromJson(json['cutId'] as Map<String, dynamic>),
      layerId: LayerId.fromJson(json['layerId'] as Map<String, dynamic>),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerLinkMember &&
          other.trackId == trackId &&
          other.cutId == cutId &&
          other.layerId == layerId;

  @override
  int get hashCode => Object.hash(trackId, cutId, layerId);

  @override
  String toString() =>
      'LayerLinkMember(track: $trackId, cut: $cutId, layer: $layerId)';
}

/// One link group: layers that share ONE cel bank ("the picture exists
/// once; the members are windows onto it"). The FIRST member is the
/// CANONICAL one — its (cut, layer) address keys the physical cels in the
/// brush frame store and the .anicel archive; every other member's cel reads
/// and writes resolve to it.
class LayerLinkGroup {
  LayerLinkGroup({required this.id, required List<LayerLinkMember> members})
    : members = frozenList(members) {
    if (members.isEmpty) {
      throw ArgumentError.value(
        members,
        'members',
        'LayerLinkGroup.members must not be empty.',
      );
    }
  }

  final String id;

  /// Use sites, canonical first.
  final List<LayerLinkMember> members;

  LayerLinkMember get canonical => members.first;

  bool contains({required CutId cutId, required LayerId layerId}) {
    for (final member in members) {
      if (member.cutId == cutId && member.layerId == layerId) {
        return true;
      }
    }
    return false;
  }

  LayerLinkGroup copyWith({String? id, List<LayerLinkMember>? members}) {
    return LayerLinkGroup(
      id: id ?? this.id,
      members: members ?? this.members,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'members': members.map((member) => member.toJson()).toList(),
  };

  factory LayerLinkGroup.fromJson(Map<String, dynamic> json) {
    return LayerLinkGroup(
      id: json['id'] as String,
      members: [
        for (final member in json['members'] as List)
          LayerLinkMember.fromJson(member as Map<String, dynamic>),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerLinkGroup &&
          other.id == id &&
          listEquals(other.members, members);

  @override
  int get hashCode => Object.hash(id, Object.hashAll(members));

  @override
  String toString() => 'LayerLinkGroup(id: $id, members: $members)';
}

/// The project's link table: every link group in the film. Lives on the
/// Project model (serialized in project.json) and is pushed into the
/// brush frame store as its canonical-key resolver — cel pixels stay ONE
/// physical entity per group, which is what makes drift impossible and
/// lets revision-based cache validation work unchanged.
class LayerLinkRegistry {
  LayerLinkRegistry({
    List<LayerLinkGroup> groups = const [],
    List<CutSync> syncs = const [],
  }) : groups = frozenList(groups),
       syncs = frozenList(syncs);

  static final LayerLinkRegistry empty = LayerLinkRegistry();

  final List<LayerLinkGroup> groups;

  /// The cuts kept one across timelines (동기컷, [CutSync]) — here beside
  /// the rows kept one, so every step that puts the table back puts both.
  ///
  /// 🚨A table built anew from [groups] alone drops them: a step that
  /// changes the groups goes through [copyWith].
  final List<CutSync> syncs;

  bool get isEmpty => groups.isEmpty && syncs.isEmpty;

  bool get isNotEmpty => !isEmpty;

  /// Each synced cut's sync, read once like [_groupOfMember].
  late final Map<CutId, CutSync> _syncOfCut = {
    for (final sync in syncs)
      for (final cut in sync.cuts) cut: sync,
  };

  /// The sync [cutId] is one of, or null when it is a cut of its own.
  CutSync? syncOf(CutId cutId) => _syncOfCut[cutId];

  /// The cut whose id [cutId]'s sheets keep their handwriting under — its
  /// sync's canonical, or itself.
  CutId syncCanonicalOf(CutId cutId) => _syncOfCut[cutId]?.canonical ?? cutId;

  /// The row (cut, layer) is in every cut of [cutId]'s sync — itself among
  /// them: one row of one cut, wherever the cut stands (I-150-Q3). Itself
  /// alone in a cut of its own.
  List<(CutId, LayerId)> rowAcrossItsSync({
    required CutId cutId,
    required LayerId layerId,
  }) => [
    (cutId, layerId),
    for (final other in syncOf(cutId)?.cuts ?? const <CutId>[])
      if (other != cutId)
        if (counterpartIn(cutId: cutId, layerId: layerId, targetCutId: other)
            case final row?)
          (other, row),
  ];

  /// The members (cut, layer) shares its pictures with as a 겸용: its group
  /// but the row itself in its sync's other cuts ([rowAcrossItsSync]), which
  /// never leave it — what an unlink takes it away from, and what the badge
  /// names as linked (I-150-Q3 · Q6). Empty for a row of a cut of its own
  /// that no group holds, and for a 동기컷's row linked nowhere else.
  List<LayerLinkMember> linkedBeyondItsSync({
    required CutId cutId,
    required LayerId layerId,
  }) {
    final group = groupOf(cutId: cutId, layerId: layerId);
    if (group == null) {
      return const [];
    }
    final itself = syncOf(cutId) == null
        ? null
        : rowAcrossItsSync(cutId: cutId, layerId: layerId);
    return [
      for (final member in group.members)
        if (itself == null
            ? member.cutId != cutId || member.layerId != layerId
            : !itself.contains((member.cutId, member.layerId)))
          member,
    ];
  }

  /// Each member's group, the first to hold it. A registry never changes,
  /// so this is read once.
  ///
  /// ⚠️F-531: a sheet asks this of every row of every cut, and walking the
  /// groups for each answer grew with cuts × rows × groups.
  late final Map<(CutId, LayerId), LayerLinkGroup> _groupOfMember = () {
    final index = <(CutId, LayerId), LayerLinkGroup>{};
    for (final group in groups) {
      for (final member in group.members) {
        index.putIfAbsent((member.cutId, member.layerId), () => group);
      }
    }
    return index;
  }();

  /// The cuts any group holds a row of, read once like [_groupOfMember].
  late final Set<CutId> _linkedCuts = {
    for (final (cut, _) in _groupOfMember.keys) cut,
  };

  /// Whether any row of [cutId] is in a group — what a reader of every cut
  /// of a film asks before it walks a cut's rows: most are in none.
  bool linksARowOf(CutId cutId) => _linkedCuts.contains(cutId);

  /// The group containing (cut, layer), or null when the layer is
  /// unlinked.
  LayerLinkGroup? groupOf({required CutId cutId, required LayerId layerId}) =>
      _groupOfMember[(cutId, layerId)];

  /// The rows of [cutId] linked with each other — one pasted linked beside
  /// the row it was copied from —, a set for each layer a cut shows twice.
  List<Set<LayerId>> rowsLinkedWithin(CutId cutId) => [
    for (final group in groups)
      if ({
            for (final member in group.members)
              if (member.cutId == cutId) member.layerId,
          }
          case final rows when rows.length > 1)
        rows,
  ];

  /// (cut, layer)'s counterpart inside [targetCutId] — the member of its
  /// group that lives there, or null when the row does not reach that cut.
  ///
  /// A cut can hold two members of one group — a row pasted linked inside
  /// it, its copy mirrored into the cuts that share its rows. The n-th of
  /// them, in the group's order, is the n-th there. ↩️It was the first
  /// there, whichever was asked: a 동기컷 with such a row laid both rows onto
  /// that one, and the other timeline's cut held one row twice (I-150,
  /// 2026-11-04).
  ///
  /// Asked of the REGISTRY, so a command still building the next one can
  /// ask the groups it has made so far (겸용 변경 seats a copied attach row
  /// on the row its base was linked to a step earlier).
  LayerId? counterpartIn({
    required CutId cutId,
    required LayerId layerId,
    required CutId targetCutId,
  }) {
    final group = groupOf(cutId: cutId, layerId: layerId);
    if (group == null) {
      return null;
    }
    var nth = 0;
    for (final member in group.members) {
      if (member.cutId == cutId) {
        if (member.layerId == layerId) {
          break;
        }
        nth += 1;
      }
    }
    for (final member in group.members) {
      if (member.cutId == targetCutId) {
        if (nth == 0) {
          return member.layerId;
        }
        nth -= 1;
      }
    }
    return null;
  }

  /// The canonical member for (cut, layer): itself when unlinked,
  /// otherwise its group's first member.
  LayerLinkMember canonicalOf({
    required TrackId trackId,
    required CutId cutId,
    required LayerId layerId,
  }) {
    return groupOf(cutId: cutId, layerId: layerId)?.canonical ??
        LayerLinkMember(trackId: trackId, cutId: cutId, layerId: layerId);
  }

  /// Where the cels (cut, layer) shows are kept, by its cut and its layer:
  /// [canonicalOf] of a reader with no track to name. A group another row
  /// joins is another group, and its pictures are where they were.
  (CutId, LayerId) homeOf({required CutId cutId, required LayerId layerId}) =>
      switch (groupOf(cutId: cutId, layerId: layerId)?.canonical) {
        final kept? => (kept.cutId, kept.layerId),
        null => (cutId, layerId),
      };

  /// What (cut, layer) has in common with every row that shows its cels and
  /// with no other: the group it is linked in, or itself.
  Object bankOf({required CutId cutId, required LayerId layerId}) =>
      groupOf(cutId: cutId, layerId: layerId) ?? (cutId, layerId);

  /// How many use sites share (cut, layer)'s pictures — 1 when unlinked
  /// (the link badge's "N곳에서 사용 중" count).
  int useCountOf({required CutId cutId, required LayerId layerId}) {
    return groupOf(cutId: cutId, layerId: layerId)?.members.length ?? 1;
  }

  /// Whether (cut, layer) shares its pictures with another use site — one
  /// bank of cels, a 동기컷's other selves among them.
  ///
  /// ↩️It was the one question the badge, 독립시키기 and the link-independent
  /// button asked of a row. A 동기컷's row shares its bank with the same row
  /// in other timelines, which no unlink takes it from (I-150-Q3: 「실질
  /// 같은컷 취급」) — those ask [linkedBeyondItsSync].
  bool isLinked({required CutId cutId, required LayerId layerId}) =>
      useCountOf(cutId: cutId, layerId: layerId) > 1;

  /// The CANONICAL cel key for [key]: itself when the layer is unlinked
  /// or already canonical, otherwise the same frame under the group's
  /// canonical (track, cut, layer). Linked members share FrameIds by
  /// construction, so only the address part rewrites. Idempotent —
  /// resolving a canonical key returns it unchanged.
  BrushFrameKey canonicalCelKey(BrushFrameKey key) {
    final group = groupOf(cutId: key.cutId, layerId: key.layerId);
    if (group == null) {
      return key;
    }
    return _at(group.canonical, key);
  }

  /// Every key [key]'s cel is shown at — [key] first, then each other
  /// member of its link group at the same frame — or [key] alone where
  /// the layer is unlinked: what a change to the cel is told as, for every
  /// use of it shows the change (🗣️F-374-Q10, 유저 2026-10-17: 「같은 셀을
  /// 보는 쓰임을 전부 같이」).
  List<BrushFrameKey> celKeysSharing(BrushFrameKey key) {
    final group = groupOf(cutId: key.cutId, layerId: key.layerId);
    if (group == null) {
      return [key];
    }
    return [
      key,
      for (final member in group.members)
        if (!_isAt(member, key)) _at(member, key),
    ];
  }

  static bool _isAt(LayerLinkMember member, BrushFrameKey key) =>
      member.cutId == key.cutId && member.layerId == key.layerId;

  /// [key]'s frame under [member]'s address — [key] itself where it is
  /// there already.
  static BrushFrameKey _at(LayerLinkMember member, BrushFrameKey key) =>
      _isAt(member, key)
      ? key
      : BrushFrameKey(
          projectId: key.projectId,
          trackId: member.trackId,
          cutId: member.cutId,
          layerId: member.layerId,
          pictureId: key.pictureId,
        );

  LayerLinkRegistry copyWith({
    List<LayerLinkGroup>? groups,
    List<CutSync>? syncs,
  }) {
    return LayerLinkRegistry(
      groups: groups ?? this.groups,
      syncs: syncs ?? this.syncs,
    );
  }

  Map<String, dynamic> toJson() => {
    'groups': groups.map((group) => group.toJson()).toList(),
    // Omitted while there is none, as the registry itself is: every file
    // with no synced cut reads as it did.
    if (syncs.isNotEmpty) 'syncs': [for (final sync in syncs) sync.toJson()],
  };

  factory LayerLinkRegistry.fromJson(Map<String, dynamic> json) {
    return LayerLinkRegistry(
      groups: [
        for (final group in json['groups'] as List? ?? const [])
          LayerLinkGroup.fromJson(group as Map<String, dynamic>),
      ],
      syncs: [
        for (final sync in json['syncs'] as List? ?? const [])
          CutSync.fromJson(sync as Map<String, dynamic>),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LayerLinkRegistry &&
          listEquals(other.groups, groups) &&
          listEquals(other.syncs, syncs);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(groups), Object.hashAll(syncs));

  @override
  String toString() => 'LayerLinkRegistry(groups: $groups, syncs: $syncs)';
}
