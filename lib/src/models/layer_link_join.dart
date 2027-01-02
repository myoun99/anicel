import 'cut_id.dart';
import 'layer_link_registry.dart';

/// [groups] with [joiner] added to the group that holds [origin], or a
/// new group of the two under [plannedGroupId] when [origin] is in none.
/// A missing planned id is a programming error: the planner names a
/// group for every origin it hands out.
///
/// 🚨A ROW STANDS IN ONE GROUP. A [joiner] that is in a group already
/// brings its whole group along, after [origin]'s members — the origin's
/// side keeps the pictures (its first member stays the canonical) — and
/// its old group is gone. 🗣️F-398 ⑤ (유저 2026-10-18: 「관련 링크안되는것들
/// 다른것도 조사 법 통일」): a cut converted to 겸용 with a cut 겸용 already
/// put the target's row in the origin's group while it stood in its own.
///
/// 🚨ONE law. The linked-cut creation, the linked-cut conversion and the
/// link-duplicate each carried this join-or-open (the audit's clone
/// scan, 2026-09-03); the conversion's private helper is the one that
/// stays.
List<LayerLinkGroup> linkGroupsJoined(
  List<LayerLinkGroup> groups, {
  required LayerLinkMember origin,
  required LayerLinkMember joiner,
  required String? plannedGroupId,
}) {
  int indexOf(LayerLinkMember member) => groups.indexWhere(
    (group) => group.contains(cutId: member.cutId, layerId: member.layerId),
  );
  final originIndex = indexOf(origin);
  final joinerIndex = indexOf(joiner);
  if (originIndex != -1 && originIndex == joinerIndex) {
    return groups;
  }
  final joining = joinerIndex == -1 ? [joiner] : groups[joinerIndex].members;
  if (originIndex != -1) {
    final existing = groups[originIndex];
    return [
      for (var i = 0; i < groups.length; i += 1)
        if (i == originIndex)
          existing.copyWith(members: [...existing.members, ...joining])
        else if (i != joinerIndex)
          groups[i],
    ];
  }
  return [
    for (var i = 0; i < groups.length; i += 1)
      if (i != joinerIndex) groups[i],
    LayerLinkGroup(
      id:
          plannedGroupId ??
          (throw StateError('No planned group id for ${origin.layerId}')),
      members: [origin, ...joining],
    ),
  ];
}

/// Rows of one cut linked to those of another, a pair at a time: each two
/// are ONE row, seen from two cuts ([join]) — and the table by then
/// ([links]).
///
/// 🚨How the linked-cut creation, the synced one and the conversion link
/// them all: a cut may hold a row and its linked copy, and which of the two
/// a row of another cut is, is told by its place among that cut's uses
/// ([LayerLinkRegistry.counterpartIn]). So the uses each cut has of a link
/// are kept in one order, whatever order the pairs come in.
///
/// ↩️Each joined them as the cut's rows stand. A row pasted linked UNDER its
/// own comes first there and is the second of its link: it was the other
/// cut's for its own — deleted, the wrong one of the two went there — and in
/// a cut made linked the attach row of each was seated on the other's, left
/// on no row and seen no more once that one was deleted (01-01, 1.0.1 too).
final class LinksInTheMaking {
  LinksInTheMaking(this._before) : _links = _before;

  final LayerLinkRegistry _before;

  /// The table with every pair joined so far.
  LayerLinkRegistry get links => _links;
  LayerLinkRegistry _links;

  /// What each row linked before is in every cut it is in: the n-th use
  /// there of its link.
  late final _wasOneOf = () {
    final uses = <(String, CutId), int>{};
    return {
      for (final link in _before.groups)
        for (final row in link.members)
          row: (
            link.id,
            uses.update(
              (link.id, row.cutId),
              (nth) => nth + 1,
              ifAbsent: () => 0,
            ),
          ),
    };
  }();

  /// What each joined so far is one with, both by [_itself].
  final _oneWith = <Object, Object>{};

  /// Links [joiner], and every row it is linked with, to [origin]
  /// ([linkGroupsJoined]).
  void join({
    required LayerLinkMember origin,
    required LayerLinkMember joiner,
    required String? plannedGroupId,
  }) {
    final (one, other) = (_itself(origin), _itself(joiner));
    if (one != other) {
      _oneWith[other] = one;
    }
    _links = _links.copyWith(
      groups: [
        for (final link in linkGroupsJoined(
          _links.groups,
          origin: origin,
          joiner: joiner,
          plannedGroupId: plannedGroupId,
        ))
          if (link.contains(cutId: origin.cutId, layerId: origin.layerId))
            _countedAlike(link)
          else
            link,
      ],
    );
  }

  /// What [row] is one with by now, whichever cut it is asked in.
  Object _itself(LayerLinkMember row) {
    var itself = _wasOneOf[row] ?? row;
    for (var one = _oneWith[itself]; one != null; one = _oneWith[one]) {
      itself = one;
    }
    return itself;
  }

  /// [link] with the uses each cut has of it in one order, that of the first
  /// to hold them: its first member stays the first.
  LayerLinkGroup _countedAlike(LayerLinkGroup link) {
    final alike = <Object, List<LayerLinkMember>>{};
    for (final row in link.members) {
      (alike[_itself(row)] ??= []).add(row);
    }
    final uses = <CutId, List<LayerLinkMember>>{};
    for (final row in alike.values.expand((rows) => rows)) {
      (uses[row.cutId] ??= []).add(row);
    }
    return link.copyWith(
      members: [
        for (final row in link.members) uses[row.cutId]!.removeAt(0),
      ],
    );
  }
}
