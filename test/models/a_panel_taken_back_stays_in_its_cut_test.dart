import 'dart:collection';

import 'package:anicel/src/models/block_row_swap.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_bank_lanes.dart';
import 'package:anicel/src/models/covering_storyboard_normalize.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_block_move.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/multi_row_range_move.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transition_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨A BLOCK LAID ON THE CONTE AND TAKEN BACK LEAVES THE CONTE AS IT WAS
/// (card a-conte-panel-is-left-past-its-cuts-end, 저장's random test,
/// 2027-01-01).
///
/// Laid on it, the block grows to cover what it left bare, as every panel
/// does; taken back, the panels it had sent away come home — into the frames
/// it had grown over. They were given room as on any row, by pushing what
/// stood there later, and a panel went past the end of its cut: the screen
/// has none for it, and the file read back was not the one written.
void main() {
  const frames = 24;
  const whole = (start: 0, endExclusive: frames);

  Layer rowOf(String id, LayerKind kind, Map<int, int> lengths) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: [
      for (final at in lengths.keys) Frame(id: FrameId('$id$at'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: at, value: length) in lengths.entries)
        at: TimelineExposure.drawing(FrameId('$id$at'), length: length),
    },
  );

  Layer drawingOf(Map<int, int> lengths) =>
      rowOf('a', LayerKind.animation, lengths);

  /// A conte divided at 0 and at each of [divisions].
  Layer conteOf(List<int> divisions, {int from = 0}) {
    final starts = [0, ...divisions, frames];
    return rowOf('conte', LayerKind.storyboard, {
      for (var at = 0; at + 1 < starts.length; at += 1)
        from + starts[at]: starts[at + 1] - starts[at],
    });
  }

  /// [conte] as its cut's write leaves it.
  Layer written(Layer conte, {int head = 0}) => cutWithCoveringStoryboardRow(
    Cut(
      id: const CutId('cut'),
      name: '1',
      duration: frames,
      canvasSize: const CanvasSize(width: 16, height: 9),
      layers: [conte],
    ),
    handles: CutTransitionHandles(head: head, tail: 0),
    previousConteStart: head,
  ).layers.single;

  Map<int, String> shown(Layer row) => {
    for (final MapEntry(:key, :value) in row.timeline.entries)
      key: '${value.frameId!.value}×${value.length}',
  };

  final carries = <String,
      ({Layer from, Layer onto})? Function(
        Layer from,
        Layer onto,
        ({int start, int end}) range,
        int by,
      )>{
    'by itself': (from, onto, range, by) {
      final plan = planDrawingRangeMove(
        source: from,
        target: onto,
        rangeStartIndex: range.start,
        rangeEndIndexExclusive: range.end,
        frameDelta: by,
        sourceBank: CelBankLanes.unshared,
        landing: const LandingSwapsThem(CelBankLanes.unshared),
        conte: whole,
      );
      return plan == null
          ? null
          : (from: plan.sourceAfter, onto: plan.targetAfter!);
    },
    'with the rows beside it': (from, onto, range, by) {
      final plan = planMultiRowRangeMove(
        orderedLayers: [from, onto],
        sourceLayerIds: [from.id],
        rangeStartIndex: range.start,
        rangeEndIndexExclusive: range.end,
        frameDelta: by,
        rowDelta: 1,
        bankOf: (_) => CelBankLanes.unshared,
        conte: whole,
      );
      return plan == null
          ? null
          : (
              from: plan.layersAfter[from.id] ?? from,
              onto: plan.layersAfter[onto.id] ?? onto,
            );
    },
  };

  final divided = [
    for (var first = 0; first < frames; first += 1)
      for (var second = first; second < frames; second += 1)
        [if (first > 0) first, if (second > first) second],
  ];

  for (final MapEntry(key: how, value: carry) in carries.entries) {
    group('carried $how', () {
      test('🎯the panels come back where they were, however the conte is '
          'divided and wherever the block stood', () {
        var pushedOut = 0;
        for (final divisions in divided) {
          final conte = conteOf(divisions);
          for (var at = 0; at < frames; at += 1) {
            for (final length in [1, 6, 30]) {
              final said = '$divisions, a block at $at of $length';
              final laid = carry(
                drawingOf({at: length}),
                conte,
                (start: at, end: at + length),
                0,
              )!;
              final after = written(laid.onto);
              final MapEntry(key: start, value: grown) =
                  after.timeline.entries.singleWhere(
                    (block) => block.value.frameId == FrameId('a$at'),
                  );
              if (after.timeline.length > 1) {
                pushedOut += 1;
              }
              final back = carry(
                after,
                laid.from,
                (start: start, end: start + grown.length!),
                0,
              )!;
              expect(shown(written(back.from)), shown(conte), reason: said);
            }
          }
        }
        expect(pushedOut, isPositive, reason: '⛔premise');
      });

      test('a block past the end of the cut stands on the last of its '
          'frames, and what it lands on elsewhere gives way', () {
        final laid = carry(
          drawingOf({30: 4}),
          conteOf([23]),
          (start: 30, end: 34),
          0,
        )!;
        expect(shown(laid.onto), {
          0: 'conte0×22',
          22: 'conte23×1',
          23: 'a30×1',
        });
        expect(shown(written(laid.onto)), shown(laid.onto));
      });

      test('a row that tiles nothing takes its own back as it did: later, and '
          'past the end', () {
        final laid = carry(
          drawingOf({0: 20, 20: 4}),
          rowOf('b', LayerKind.animation, {4: 16, 21: 2}),
          (start: 20, end: 24),
          -16,
        )!;
        expect(shown(laid.from), {4: 'b4×16', 20: 'a0×20'});
      });

      test('⛔more blocks than the cut has frames: it does not go', () {
        final many = drawingOf({for (var at = 0; at < 40; at += 1) at: 1});
        expect(carry(many, conteOf([]), (start: 0, end: 40), 0), isNull);
        expect(carry(many, conteOf([]), (start: 0, end: 24), 0), isNotNull);
      });
    });
  }

  test('🚨a conte that begins after its cut\'s のりしろ keeps its panels '
      'behind it', () {
    final plan = planDrawingRangeMove(
      source: drawingOf({2: 3}),
      target: conteOf([4], from: 6),
      rangeStartIndex: 2,
      rangeEndIndexExclusive: 5,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
      conte: (start: 6, endExclusive: 6 + frames),
    )!;
    final onto = plan.targetAfter!;
    expect(shown(onto), {6: 'a2×1', 7: 'conte6×3', 10: 'conte10×20'});
    expect(shown(written(onto, head: 6)).keys, [6, 7, 10]);
  });

  test('🚨a row riding it that holds no block yet takes them where they '
      'are, to the last frame of that conte', () {
    final plan = planDrawingRangeMove(
      source: drawingOf({20: 6, 26: 3}),
      target: rowOf('rider', LayerKind.storyboard, const {}),
      rangeStartIndex: 20,
      rangeEndIndexExclusive: 29,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
      conte: (start: 6, endExclusive: 6 + frames),
    )!;
    expect(shown(plan.targetAfter!), {20: 'a20×6', 26: 'a26×3'});
  });

  test('where the block landed is told of the row as it is left', () {
    final plan = planDrawingRangeMove(
      source: drawingOf({30: 4}),
      target: conteOf([]),
      rangeStartIndex: 30,
      rangeEndIndexExclusive: 34,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
      conte: whole,
    )!;
    expect(plan.destinationStartIndex, 23);
  });

  group('a block come back where another starts', () {
    Map<int, String> takenBack(Map<int, int> row, Map<int, int> returned) {
      List<TimelineDrawingBlock> blocksOf(Layer layer) => drawingBlocks(
        SplayTreeMap.of(layer.timeline),
      );
      return {
        for (final MapEntry(:key, :value) in timelineTakingBack(
          rowOf('own', LayerKind.storyboard, row).timeline,
          blocksOf(rowOf('back', LayerKind.animation, returned)),
          tiles: true,
        ).entries)
          key: '${value.frameId!.value}×${value.length}',
      };
    }

    test('has it, and that one follows it past its end', () {
      expect(takenBack({0: 24}, {0: 6}), {0: 'back0×6', 6: 'own0×24'});
    });

    test('— or up to the next division, which stays', () {
      expect(takenBack({0: 4, 4: 20}, {0: 20}), {
        0: 'back0×3',
        3: 'own0×1',
        4: 'own4×20',
      });
    });

    test('— which moves on only where it leaves no frame', () {
      expect(takenBack({0: 1, 1: 1, 2: 22}, {0: 20}), {
        0: 'back0×1',
        1: 'own0×1',
        2: 'own1×1',
        3: 'own2×22',
      });
    });
  });

  test('⛔an insertion of more than the cut has frames for loses none', () {
    final plan = planDrawingRangeMove(
      source: drawingOf({for (var at = 0; at < 30; at += 1) at: 1}),
      target: conteOf([]),
      rangeStartIndex: 0,
      rangeEndIndexExclusive: 30,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingPushesThem(),
      conte: whole,
    )!;
    expect(plan.targetAfter!.timeline, hasLength(31));
  });
}
