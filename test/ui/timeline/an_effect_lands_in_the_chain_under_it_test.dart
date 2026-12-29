import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId, effectLaneId;
import 'package:anicel/src/ui/timeline/layer_row_drag.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29: 「지금 여러개 선택하고 이동하면 선택된것들이아니라 한
/// fx만 움직여지네?」 · 「다 기존재료 쓰면 되는것들인데」. Where a dragged fx
/// header lands is read off the row under it — one function, every rail's.
void main() {
  const one = EffectId('one');
  const two = EffectId('two');
  const other = EffectId('other');

  Layer layer(String id, List<EffectId> effects) => Layer(
    id: LayerId(id),
    name: id,
    frames: const [],
    effects: [
      for (final effect in effects)
        LayerEffect.defaults(id: effect, kind: EffectKind.blur),
    ],
  );
  final a = layer('a', [one, two]);
  final b = layer('b', [other]);
  final folded = layer('folded', [other]);

  TimelineDisplayRow lane(Layer layer, String laneId, {bool heads = true}) =>
      TimelineDisplayRow.lane(
        layer,
        PropertyLaneRow(
          laneId: laneId,
          label: laneId,
          keyMarks: const {},
          isGroupHeader: heads,
        ),
        layerIndex: 0,
      );
  final rows = <TimelineDisplayRow?>[
    TimelineDisplayRow.layer(a, layerIndex: 0),
    lane(a, effectGroupLaneId(one)),
    lane(a, effectGroupLaneId(two)),
    TimelineDisplayRow.layer(b, layerIndex: 1),
    lane(b, effectGroupLaneId(other)),
    lane(b, effectLaneId(other, 'blurriness'), heads: false),
    TimelineDisplayRow.layer(folded, layerIndex: 2),
    null,
  ];

  /// The header at row 1 dragged until the gap before row [gap] is nearest,
  /// the pointer in row [row] — on it squarely, when [squarely].
  ({LayerId row, List<EffectId> effects, int slot, bool onRow})? dropAt(
    int row, {
    required int gap,
    bool squarely = false,
  }) => effectDropUnder(
    (rows: rows, from: 1),
    steps: gap > 1 ? gap - 2 : gap - 1,
    over: squarely ? row - 1 : null,
    inRow: row - 1,
  );

  test('in its own chain, the gap it is nearest', () {
    for (final (gap, slot) in [(1, 0), (3, 2)]) {
      final landed = dropAt(gap == 1 ? 1 : 2, gap: gap)!;
      expect(landed.row, a.id);
      expect(landed.effects, [one, two]);
      expect(landed.slot, slot, reason: 'gap $gap');
      expect(landed.onRow, isFalse);
    }
  });

  test('🎯in another row\'s chain, the gap there — past an effect\'s own '
      'lanes, the one after it', () {
    for (final (row, gap, slot) in [(4, 4, 0), (4, 5, 1), (5, 6, 1)]) {
      final landed = dropAt(row, gap: gap)!;
      expect(landed.row, b.id);
      expect(landed.effects, [other]);
      expect(landed.slot, slot, reason: 'row $row, gap $gap');
      expect(landed.onRow, isFalse);
    }
  });

  test('🎯squarely on another row, that row — and on one that shows no fx, '
      'wherever on it', () {
    for (final landed in [
      dropAt(3, gap: 3, squarely: true)!,
      dropAt(6, gap: 6, squarely: true)!,
      dropAt(6, gap: 7)!,
    ]) {
      expect(landed.onRow, isTrue);
      expect(landed.slot, 1, reason: 'at its chain\'s end');
    }
    expect(dropAt(6, gap: 7)!.row, folded.id);
  });

  test('its own layer\'s row is no other row: the first gap', () {
    final landed = dropAt(0, gap: 0, squarely: true)!;
    expect(landed.row, a.id);
    expect(landed.slot, 0);
    expect(landed.onRow, isFalse);
  });

  test('a row that wears no layer takes none', () {
    expect(dropAt(7, gap: 8), isNull);
  });
}
