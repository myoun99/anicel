import 'package:flutter_test/flutter_test.dart';
import '../helpers/json_round_trip.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_sync.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';

void main() {
  LayerLinkMember member(String cut, String layer, {String track = 't'}) =>
      LayerLinkMember(
        trackId: TrackId(track),
        cutId: CutId(cut),
        layerId: LayerId(layer),
      );

  LayerLinkRegistry registry() => LayerLinkRegistry(
    groups: [
      LayerLinkGroup(
        id: 'g1',
        members: [member('cut-a', 'layer-1'), member('cut-b', 'layer-9')],
      ),
    ],
  );

  group('LayerLinkRegistry', () {
    test('a row pasted linked inside a cut is the n-th there as it is the '
        'n-th here — never the first twice', () {
      final links = LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'g',
            members: [
              member('cut-a', 'a1'),
              member('cut-b', 'b1'),
              member('cut-a', 'a2'),
              member('cut-b', 'b2'),
              member('cut-c', 'c1'),
            ],
          ),
        ],
      );
      LayerId? across(String cut, String layer, String target) =>
          links.counterpartIn(
            cutId: CutId(cut),
            layerId: LayerId(layer),
            targetCutId: CutId(target),
          );

      expect(across('cut-a', 'a1', 'cut-b'), const LayerId('b1'));
      expect(across('cut-a', 'a2', 'cut-b'), const LayerId('b2'));
      expect(across('cut-b', 'b2', 'cut-a'), const LayerId('a2'));
      expect(across('cut-c', 'c1', 'cut-a'), const LayerId('a1'));
      expect(across('cut-a', 'a2', 'cut-c'), isNull, reason: 'no second');
      expect(across('cut-a', 'a2', 'cut-d'), isNull);
    });

    test('a cut links a row while any of its rows is in a group — a sync '
        'alone links none', () {
      final links = registry().copyWith(
        syncs: [
          CutSync(
            id: 's1',
            cuts: const [CutId('cut-c'), CutId('cut-d')],
          ),
        ],
      );
      expect(links.linksARowOf(const CutId('cut-a')), isTrue);
      expect(links.linksARowOf(const CutId('cut-b')), isTrue);
      expect(links.linksARowOf(const CutId('cut-c')), isFalse);
      expect(links.linksARowOf(const CutId('cut-e')), isFalse);
    });

    test('groupOf finds the group of any member; null when unlinked', () {
      final links = registry();
      expect(
        links.groupOf(cutId: const CutId('cut-a'), layerId: const LayerId('layer-1'))?.id,
        'g1',
      );
      expect(
        links.groupOf(cutId: const CutId('cut-b'), layerId: const LayerId('layer-9'))?.id,
        'g1',
      );
      expect(
        links.groupOf(cutId: const CutId('cut-a'), layerId: const LayerId('layer-9')),
        isNull,
      );
    });

    test('useCountOf is the member count for linked layers, 1 otherwise', () {
      final links = registry();
      expect(
        links.useCountOf(cutId: const CutId('cut-b'), layerId: const LayerId('layer-9')),
        2,
      );
      expect(
        links.useCountOf(cutId: const CutId('cut-x'), layerId: const LayerId('layer-1')),
        1,
      );
    });

    test('canonicalCelKey rewrites a member key to the canonical address, '
        'keeps the frame, and is idempotent', () {
      final links = registry();
      const memberKey = BrushFrameKey(
        projectId: ProjectId('p'),
        trackId: TrackId('t'),
        cutId: CutId('cut-b'),
        layerId: LayerId('layer-9'),
        pictureId: PictureId.first(FrameId('frame-7')),
      );

      final canonical = links.canonicalCelKey(memberKey);
      expect(canonical.cutId, const CutId('cut-a'));
      expect(canonical.layerId, const LayerId('layer-1'));
      expect(canonical.pictureId.cel, const FrameId('frame-7'));
      expect(links.canonicalCelKey(canonical), canonical);
    });

    test('canonicalCelKey leaves unlinked keys untouched', () {
      const key = BrushFrameKey(
        projectId: ProjectId('p'),
        trackId: TrackId('t'),
        cutId: CutId('cut-x'),
        layerId: LayerId('layer-1'),
        pictureId: PictureId.first(FrameId('frame-1')),
      );
      expect(registry().canonicalCelKey(key), key);
    });

    test('a member two groups hold answers the first of them', () {
      final links = LayerLinkRegistry(
        groups: [
          LayerLinkGroup(id: 'first', members: [member('cut-a', 'layer-1')]),
          LayerLinkGroup(id: 'second', members: [member('cut-a', 'layer-1')]),
        ],
      );
      final held = links.groupOf(
        cutId: const CutId('cut-a'),
        layerId: const LayerId('layer-1'),
      );

      expect(held?.id, 'first');
    });

    test('toJson/fromJson round-trips', () {
      final links = registry();
      expectJsonRoundTrip(links, LayerLinkRegistry.fromJson);
      expect(LayerLinkRegistry.fromJson(const {'groups': []}).isEmpty, isTrue);
    });

    test('a table\'s syncs round-trip with it, and one with none writes '
        'none — every file without a 동기컷 reads as it did (I-150-Q3)', () {
      final synced = registry().copyWith(
        syncs: [
          CutSync(id: 'sync-1', cuts: const [CutId('cut-a'), CutId('cut-b')]),
        ],
      );
      expectJsonRoundTrip(synced, LayerLinkRegistry.fromJson);
      expect(registry().toJson().containsKey('syncs'), isFalse);
      expect(
        LayerLinkRegistry.fromJson(synced.toJson())
            .syncCanonicalOf(const CutId('cut-b')),
        const CutId('cut-a'),
      );
      expect(synced, isNot(registry()), reason: 'the syncs are the table');
    });

    test('a table with a sync and no group is no empty table', () {
      final synced = LayerLinkRegistry(
        syncs: [
          CutSync(id: 'sync-1', cuts: const [CutId('cut-a'), CutId('cut-b')]),
        ],
      );
      expect(synced.isEmpty, isFalse);
    });

    test('a sync holds two cuts or more', () {
      expect(
        () => CutSync(id: 'lone', cuts: const [CutId('cut-a')]),
        throwsArgumentError,
      );
    });

    test('a group must have at least one member', () {
      expect(
        () => LayerLinkGroup(id: 'empty', members: const []),
        throwsArgumentError,
      );
    });

    test('the registry round-trips through Project JSON; empty registries '
        'leave the legacy JSON untouched', () {
      final plain = createDefaultProject();
      expect(plain.toJson().containsKey('linkRegistry'), isFalse);
      expect(Project.fromJson(plain.toJson()).linkRegistry.isEmpty, isTrue);

      final linked = plain.copyWith(linkRegistry: registry());
      final reopened = Project.fromJson(linked.toJson());
      expect(reopened.linkRegistry, registry());
      expect(
        reopened.linkRegistry
            .groupOf(cutId: const CutId('cut-a'), layerId: const LayerId('layer-1'))
            ?.id,
        'g1',
      );
    });
  });
}
