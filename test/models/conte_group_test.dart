import 'dart:collection' show SplayTreeMap;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_group.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

/// 🗣️I-73 (유저 2026-10-08): 「콘티레이어 권고한대로 머리만 한벌 ok」 ·
/// 「7. 맞음」 (the conte rows under the V row: +N · the base · −N). A cut's
/// conte is a GROUP — the base and the attach rows riding it — and a row's
/// SEAT is what names it the same way in every cut.
void main() {
  Layer row(
    String id, {
    LayerKind kind = LayerKind.storyboard,
    String? ridesOn,
    AttachedPlacement placement = AttachedPlacement.above,
    String? folder,
  }) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: const [],
    timeline: const {},
    attachedToLayerId: ridesOn == null ? null : LayerId(ridesOn),
    attachedPlacement: placement,
    folderId: folder == null ? null : LayerId(folder),
  );

  Cut cutOf(String id, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: 12,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  /// An attach row BELOW [base].
  Layer under(String id, String base) =>
      row(id, ridesOn: base, placement: AttachedPlacement.below);

  /// A group's rows as `(seat, id)`, top row first.
  List<(int, String)> seatsOf(Cut cut) => [
    for (final seat in conteGroupOf(cut)) (seat.seat, seat.row.id.value),
  ];

  /// The cut's list runs bottom-up: `[below…, base, above…]`.
  Cut full() => cutOf('full', [
    row('cel', kind: LayerKind.animation),
    under('conte-2', 'conte'),
    under('conte-1', 'conte'),
    row('conte'),
    row('conte+1', ridesOn: 'conte'),
    row('conte+2', ridesOn: 'conte'),
  ]);

  group('the cut\'s conte is its storyboard row that rides no other', () {
    test('🚨an attach row BELOW the conte is a storyboard row too, and '
        'stands before it in the list — it is not the cut\'s conte', () {
      // Measured 2026-10-08 on the app: 「the first storyboard row」 named
      // `conte-2` here.
      expect(storyboardLayerForCut(full())?.id, const LayerId('conte'));
      expect(
        [for (final layer in storyboardLayersOfCut(full())) layer.id.value],
        ['conte'],
        reason: 'one conte, whatever rides it',
      );
    });

    test('a cut with none has none — and its attach rows are not one', () {
      expect(
        storyboardLayerForCut(
          cutOf('bare', [row('cel', kind: LayerKind.animation)]),
        ),
        isNull,
      );
      final orphaned = cutOf('orphaned', [
        row('conte+1', ridesOn: 'gone'),
      ]);
      expect(storyboardLayerForCut(orphaned), isNull);
      expect(cutAcceptsAnotherStoryboardLayer(orphaned), isTrue);
    });

    test('a cut that has its conte takes no second one — but the conte '
        'itself may be asked again', () {
      expect(cutAcceptsAnotherStoryboardLayer(full()), isFalse);
      expect(
        cutAcceptsAnotherStoryboardLayer(
          full(),
          exceptLayerId: const LayerId('conte'),
        ),
        isTrue,
      );
      expect(
        cutAcceptsAnotherStoryboardLayer(
          full(),
          exceptLayerId: const LayerId('conte+1'),
        ),
        isFalse,
        reason: 'an attach row is not the conte it would be excepted as',
      );
    });

    test('a singleton kind is held by the row that stands by itself', () {
      expect(
        holdsSingletonOfKind(full().layers, LayerKind.storyboard),
        isTrue,
      );
      expect(
        holdsSingletonOfKind([
          row('conte+1', ridesOn: 'gone'),
        ], LayerKind.storyboard),
        isFalse,
        reason: 'a row riding another is not the cut\'s one',
      );
      expect(holdsSingletonOfKind(full().layers, LayerKind.camera), isFalse);
    });
  });

  group('a cut\'s panels', () {
    Cut panelled(int duration) => cutOf('panelled', [
      Layer(
        id: const LayerId('conte'),
        name: 'conte',
        kind: LayerKind.storyboard,
        frames: [
          for (final id in ['1', '2']) Frame(id: FrameId(id), duration: 1),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('1'), length: 5),
          5: const TimelineExposure.drawing(FrameId('2'), length: 7),
        },
      ),
    ]).copyWith(duration: duration);

    List<(int, int)> spansOf(Cut cut) => [
      for (final panel in contePanelsOf(cut))
        (panel.startIndex, panel.endIndexExclusive),
    ];

    test('its conte\'s blocks under the coverage rule, and one over the '
        'whole cut where it has none', () {
      expect(spansOf(panelled(12)), [(0, 5), (5, 12)]);
      expect(spansOf(cutOf('bare', const [])), [(0, 12)]);
    });

    test('are read once for a cut, and anew for the cut an edit makes', () {
      final cut = panelled(12);
      expect(identical(contePanelsOf(cut), contePanelsOf(cut)), isTrue);
      expect(spansOf(cut.copyWith(duration: 9)), [(0, 5), (5, 9)]);
      expect(spansOf(cut), [(0, 5), (5, 12)]);
    });
  });

  test('🚨whether a cut holds a conte is read off its rows once, and anew '
      'for the cut an edit makes', () {
    final conte = _CountedRow({
      0: const TimelineExposure.drawing(FrameId('1'), length: 12),
    });
    final cut = cutOf('counted', [conte]);

    expect(cutHoldsConte(cut), isTrue);
    final read = conte.reads;
    expect(read, greaterThan(0), reason: '⛔CONTROL: the row was asked');
    expect(cutHoldsConte(cut), isTrue);
    expect(conte.reads, read);

    expect(cutHoldsConte(cut.copyWith(layers: [_CountedRow({})])), isFalse);
    expect(cutHoldsConte(cutOf('bare', const [])), isFalse);
    expect(cutHoldsConte(cut), isTrue, reason: 'the cut it was');
  });

  group('the seats of a group', () {
    test('top row first: the rows above from the farthest, the base, the '
        'rows below from the nearest', () {
      expect(
        seatsOf(full()),
        [
          (2, 'conte+2'),
          (1, 'conte+1'),
          (0, 'conte'),
          (-1, 'conte-1'),
          (-2, 'conte-2'),
        ],
      );
    });

    // 🗣️I-99 (유저 2026-10-28): 「콘티행은 어태치폴더 못가진다는데 그게 일단
    // 버그임. 법 통일해서 가질수있게하고 진행」. ↩️The folder was passed over,
    // and the conte panel drew none.
    test('🚨an organizer folder of the group holds a seat of its own, over '
        'the rows it files — as the timeline draws it', () {
      final filed = cutOf('filed', [
        row(
          'conte-1',
          ridesOn: 'conte',
          placement: AttachedPlacement.below,
          folder: 'low',
        ),
        row('low', kind: LayerKind.folder),
        row('conte'),
        row('conte+1', ridesOn: 'conte', folder: 'process'),
        row('process', kind: LayerKind.folder),
        row('conte+2', ridesOn: 'conte'),
      ]);

      expect(
        seatsOf(filed),
        [
          (3, 'conte+2'),
          (2, 'process'),
          (1, 'conte+1'),
          (0, 'conte'),
          (-1, 'low'),
          (-2, 'conte-1'),
        ],
      );
    });

    test('a folder that files rows of ANOTHER base — or files nothing — is '
        'no seat of the conte', () {
      final mixed = cutOf('mixed', [
        row('cel', kind: LayerKind.animation),
        row('cel+1', kind: LayerKind.animation, ridesOn: 'cel', folder: 'f'),
        row('f', kind: LayerKind.folder),
        row('conte'),
        row('empty', kind: LayerKind.folder),
      ]);

      expect([for (final seat in conteGroupOf(mixed)) seat.seat], [0]);
    });

    test('a row riding ANOTHER base is no seat of the conte — under it or '
        'over it', () {
      final mixed = cutOf('mixed', [
        row('cel', kind: LayerKind.animation),
        row('cel+1', kind: LayerKind.animation, ridesOn: 'cel'),
        row('conte'),
        row('top', kind: LayerKind.animation),
        row('top+1', kind: LayerKind.animation, ridesOn: 'top'),
      ]);

      expect(
        [for (final seat in conteGroupOf(mixed)) seat.seat],
        [0],
      );
      expect(conteSeatOf(mixed, const LayerId('cel+1')), isNull);
      expect(conteSeatOf(mixed, const LayerId('top+1')), isNull);
    });

    test('a seat finds its row, and a row its seat', () {
      expect(conteSeatOf(full(), const LayerId('conte-2')), -2);
      expect(conteSeatOf(full(), const LayerId('conte')), 0);
      expect(conteSeatOf(full(), const LayerId('cel')), isNull);
      expect(conteRowAtSeat(full(), 1)?.id, const LayerId('conte+1'));
      expect(conteRowAtSeat(full(), 3), isNull);
    });

    test('a cut with no conte has no group', () {
      final bare = cutOf('bare', [row('cel', kind: LayerKind.animation)]);
      expect(conteGroupOf(bare), isEmpty);
      expect(conteSeatOf(bare, const LayerId('cel')), isNull);
      expect(conteRowAtSeat(bare, 0), isNull);
    });

    test('🚨a cut\'s group is read once — every ask is handed that list, '
        'and no reader can change it (I-57)', () {
      final cut = full();
      final group = conteGroupOf(cut);

      expect(identical(conteGroupOf(cut), group), isTrue);
      expect(group.removeLast, throwsUnsupportedError);
    });

    test('a cut edited is another cut, and its group is read off it', () {
      final cut = full();
      expect(seatsOf(cut).first, (2, 'conte+2'), reason: 'premise');

      final edited = cut.copyWith(
        layers: [...cut.layers, row('conte+3', ridesOn: 'conte')],
      );

      expect(seatsOf(edited).first, (3, 'conte+3'));
      expect(seatsOf(cut).first, (2, 'conte+2'), reason: 'the cut it was');
    });
  });

  group('the seats of a TRACK\'s cuts', () {
    Cut above(String id) => cutOf(id, [
      row('$id-conte'),
      row('$id-conte+1', ridesOn: '$id-conte'),
    ]);
    Cut below(String id) => cutOf(id, [
      under('$id-conte-2', '$id-conte'),
      under('$id-conte-1', '$id-conte'),
      row('$id-conte'),
    ]);
    Cut bare(String id) =>
        cutOf(id, [row('$id-cel', kind: LayerKind.animation)]);

    test('every seat any cut holds, top row first', () {
      expect(conteSeatsOf([above('a'), bare('b'), below('c')]), [1, 0, -1, -2]);
    });

    test('the base\'s seat is there before any cut has a conte', () {
      expect(conteSeatsOf([bare('a'), bare('b')]), [0]);
      expect(conteSeatsOf(const []), [0]);
    });

    test('the row that speaks for a seat is the first cut\'s that holds '
        'one', () {
      final cuts = [bare('a'), below('b'), above('c')];
      expect(conteHeadRowAt(cuts, 0)?.id, const LayerId('b-conte'));
      expect(conteHeadRowAt(cuts, 1)?.id, const LayerId('c-conte+1'));
      expect(conteHeadRowAt(cuts, -2)?.id, const LayerId('b-conte-2'));
      expect(conteHeadRowAt(cuts, 2), isNull);
    });
  });
}

/// A conte row that counts each read of its blocks.
class _CountedRow extends Layer {
  _CountedRow(Map<int, TimelineExposure> timeline)
    : super(
        id: const LayerId('conte'),
        name: 'conte',
        kind: LayerKind.storyboard,
        frames: const [],
        timeline: timeline,
      );

  int reads = 0;

  @override
  SplayTreeMap<int, TimelineExposure> get timeline {
    reads += 1;
    return super.timeline;
  }
}
