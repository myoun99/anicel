import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_join.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/track_id.dart';

/// The join-or-open behind every link command (the audit's clone scan,
/// 2026-09-03). The first test is the one a mutant that ALWAYS opened a
/// new group survived at command level: no command test linked a third
/// cut to an already-linked pair, so the join arm went unmeasured.
void main() {
  const track = TrackId('v');
  LayerLinkMember member(String cut, String layer) => LayerLinkMember(
    trackId: track,
    cutId: CutId(cut),
    layerId: LayerId(layer),
  );

  test('an origin that already has a group takes the joiner INTO it', () {
    final groups = [
      LayerLinkGroup(
        id: 'g1',
        members: [member('c1', 'a'), member('c2', 'a2')],
      ),
      LayerLinkGroup(
        id: 'g2',
        members: [member('c1', 'b'), member('c2', 'b2')],
      ),
    ];

    final joined = linkGroupsJoined(
      groups,
      origin: member('c1', 'a'),
      joiner: member('c3', 'a3'),
      plannedGroupId: 'unused',
    );

    expect(joined.length, 2, reason: 'a third member, not a second group');
    expect(joined[0].id, 'g1');
    expect(joined[0].members, [
      member('c1', 'a'),
      member('c2', 'a2'),
      member('c3', 'a3'),
    ]);
    expect(joined[1], groups[1], reason: 'the other group is untouched');
    expect(
      groups[0].members.length,
      2,
      reason: 'the input list is not mutated',
    );
  });

  test('an origin in no group opens one under the planned id', () {
    final joined = linkGroupsJoined(
      const [],
      origin: member('c1', 'a'),
      joiner: member('c2', 'a2'),
      plannedGroupId: 'planned',
    );

    expect(joined, [
      LayerLinkGroup(
        id: 'planned',
        members: [member('c1', 'a'), member('c2', 'a2')],
      ),
    ]);
  });

  test('the canonical member is the origin — it holds the pixels', () {
    final joined = linkGroupsJoined(
      const [],
      origin: member('c9', 'z'),
      joiner: member('c1', 'z1'),
      plannedGroupId: 'p',
    );
    expect(joined.single.canonical, member('c9', 'z'));
  });

  // 🗣️F-398 ⑤: a row stands in one group — a joiner in a group already
  // brings it along, after the origin's members.
  group('a joiner in a group already', () {
    final theirs = LayerLinkGroup(
      id: 'theirs',
      members: [member('c3', 'a3'), member('c4', 'a4')],
    );

    test('joins its whole group to the origin\'s, and the group is gone', () {
      final joined = linkGroupsJoined(
        [
          LayerLinkGroup(
            id: 'ours',
            members: [member('c1', 'a'), member('c2', 'a2')],
          ),
          theirs,
        ],
        origin: member('c1', 'a'),
        joiner: member('c4', 'a4'),
        plannedGroupId: 'unused',
      );

      expect(joined, [
        LayerLinkGroup(
          id: 'ours',
          members: [
            member('c1', 'a'),
            member('c2', 'a2'),
            member('c3', 'a3'),
            member('c4', 'a4'),
          ],
        ),
      ]);
    });

    test('opens the planned group with the origin first when the origin is '
        'in none', () {
      final joined = linkGroupsJoined(
        [theirs],
        origin: member('c1', 'a'),
        joiner: member('c3', 'a3'),
        plannedGroupId: 'planned',
      );

      expect(joined, [
        LayerLinkGroup(
          id: 'planned',
          members: [member('c1', 'a'), member('c3', 'a3'), member('c4', 'a4')],
        ),
      ]);
    });

    test('in the origin\'s own group, leaves the groups as they are', () {
      final joined = linkGroupsJoined(
        [theirs],
        origin: member('c3', 'a3'),
        joiner: member('c4', 'a4'),
        plannedGroupId: 'unused',
      );

      expect(joined, [theirs]);
    });
  });

  group('🚨the n-th use of a link in one cut is the n-th in every other', () {
    LayerLinkRegistry linked(List<List<LayerLinkMember>> groups) =>
        LayerLinkRegistry(
          groups: [
            for (final (at, members) in groups.indexed)
              LayerLinkGroup(id: 'g$at', members: members),
          ],
        );

    /// Each row of [cut] in the cut [there].
    Map<String, String?> selves(
      LayerLinkRegistry links,
      String cut,
      List<String> rows,
      String there,
    ) => {
      for (final row in rows)
        row: links
            .counterpartIn(
              cutId: CutId(cut),
              layerId: LayerId(row),
              targetCutId: CutId(there),
            )
            ?.value,
    };

    test('whichever of the pairs is joined first', () {
      final making = LinksInTheMaking(
        linked([
          [member('c1', 'a'), member('c1', 'b')],
        ]),
      );
      for (final row in ['b', 'a']) {
        making.join(
          origin: member('c1', row),
          joiner: member('c2', '${row}2'),
          plannedGroupId: null,
        );
      }
      expect(selves(making.links, 'c1', ['a', 'b'], 'c2'), {
        'a': 'a2',
        'b': 'b2',
      });
      expect(making.links.groups.single.canonical, member('c1', 'a'));
    });

    test('and in the cuts that came linked with either', () {
      final making = LinksInTheMaking(
        linked([
          [
            for (final cut in ['1', '3']) ...[
              member('c$cut', 'a$cut'),
              member('c$cut', 'b$cut'),
            ],
          ],
          [
            for (final cut in ['2', '4']) ...[
              member('c$cut', 'b$cut'),
              member('c$cut', 'a$cut'),
            ],
          ],
        ]),
      );
      for (final row in ['b', 'a']) {
        making.join(
          origin: member('c1', '${row}1'),
          joiner: member('c2', '${row}2'),
          plannedGroupId: null,
        );
      }
      for (final cut in ['2', '3', '4']) {
        expect(selves(making.links, 'c1', ['a1', 'b1'], 'c$cut'), {
          'a1': 'a$cut',
          'b1': 'b$cut',
        }, reason: 'c$cut');
      }
    });
  });

  test('no planned id for an unlinked origin is a programming error', () {
    expect(
      () => linkGroupsJoined(
        const [],
        origin: member('c1', 'a'),
        joiner: member('c2', 'a2'),
        plannedGroupId: null,
      ),
      throwsStateError,
    );
  });
}
