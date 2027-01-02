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
import 'package:anicel/src/models/storyboard_coverage.dart' show ConteFrames;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transition_geometry.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨A BLOCK LAID ON THE CONTE AND TAKEN BACK LEAVES NO PANEL PAST THE
/// CUT'S END (card a-conte-panel-is-left-past-its-cuts-end, 저장's random
/// test, 2027-01-01).
///
/// Laid on it, the block grows to cover what it left bare, as every panel
/// does; taken back, the panels it had sent away come home — into the frames
/// it had grown over, and what stands there makes way, later. One went past
/// the end of its cut: the screen has none for it, and the file read back
/// was not the one written.
///
/// 🚨And nothing else of a trade is changed by that (유저 2027-01-02:
/// 「기존이랑 무슨동작이 바뀌는거야? 왜 멋대로 바꾸려는거고」): told of no
/// conte, a move is the one 1.0.1 made, and told of one it comes out the
/// same wherever that left every panel in its cut.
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
        int by, {
        ConteFrames? conte,
      })>{
    'by itself': (from, onto, range, by, {conte = whole}) {
      final plan = planDrawingRangeMove(
        source: from,
        target: onto,
        rangeStartIndex: range.start,
        rangeEndIndexExclusive: range.end,
        frameDelta: by,
        sourceBank: CelBankLanes.unshared,
        landing: const LandingSwapsThem(CelBankLanes.unshared),
        conte: conte,
      );
      return plan == null
          ? null
          : (from: plan.sourceAfter, onto: plan.targetAfter!);
    },
    'with the rows beside it': (from, onto, range, by, {conte = whole}) {
      final plan = planMultiRowRangeMove(
        orderedLayers: [from, onto],
        sourceLayerIds: [from.id],
        rangeStartIndex: range.start,
        rangeEndIndexExclusive: range.end,
        frameDelta: by,
        rowDelta: 1,
        bankOf: (_) => CelBankLanes.unshared,
        conte: conte,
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
      test('🎯no panel is past the cut\'s end, and where none was, all is as '
          'the move left it in 1.0.1, however the conte is divided and '
          'wherever the block stood', () {
        var cameIn = 0;
        var asItWas = 0;
        /// [from]'s blocks in [range] carried onto [onto], the conte's row
        /// of the two as its cut's write leaves it.
        ({Layer from, Layer onto}) carried(
          Layer from,
          Layer onto,
          ({int start, int end}) range,
          String said,
        ) {
          final told = carry(from, onto, range, 0)!;
          final untold = carry(from, onto, range, 0, conte: null)!;
          for (final (after, was) in [
            (told.from, untold.from),
            (told.onto, untold.onto),
          ]) {
            if (after.kind != LayerKind.storyboard) {
              expect(shown(after), shown(was), reason: said);
              continue;
            }
            expect(
              [for (final cel in after.timeline.values) cel.frameId],
              unorderedEquals([
                for (final cel in was.timeline.values) cel.frameId,
              ]),
              reason: '$said: no panel lost',
            );
            expect(
              after.timeline.keys.every((start) => start < frames),
              isTrue,
              reason: said,
            );
            if (was.timeline.keys.every((start) => start < frames)) {
              asItWas += 1;
              expect(shown(written(after)), shown(written(was)), reason: said);
            } else {
              cameIn += 1;
            }
          }
          return told;
        }

        for (final divisions in divided) {
          final conte = conteOf(divisions);
          for (var at = 0; at < frames; at += 1) {
            for (final length in [1, 6, 30]) {
              final said = '$divisions, a block at $at of $length';
              final laid = carried(
                drawingOf({at: length}),
                conte,
                (start: at, end: at + length),
                said,
              );
              final after = written(laid.onto);
              final MapEntry(key: start, value: grown) =
                  after.timeline.entries.singleWhere(
                    (block) => block.value.frameId == FrameId('a$at'),
                  );
              carried(
                after,
                laid.from,
                (start: start, end: start + grown.length!),
                '$said, taken back',
              );
            }
          }
        }
        expect(cameIn, isPositive, reason: '⛔premise');
        expect(asItWas, isPositive, reason: '⛔premise');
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

  test('a block landed in front of a conte that begins after its cut\'s '
      'のりしろ lands as it did', () {
    Layer landed(ConteFrames? conte) => planDrawingRangeMove(
      source: drawingOf({2: 3}),
      target: conteOf([4], from: 6),
      rangeStartIndex: 2,
      rangeEndIndexExclusive: 5,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
      conte: conte,
    )!.targetAfter!;
    expect(
      shown(landed((start: 6, endExclusive: 6 + frames))),
      shown(landed(null)),
    );
  });

  test('🚨a trade short of the cut\'s end: the panel come back keeps its '
      'length, and the one after it makes way', () {
    final plan = planDrawingRangeMove(
      source: rowOf('over', LayerKind.storyboard, {0: 4, 4: 3}),
      target: conteOf([5]),
      rangeStartIndex: 0,
      rangeEndIndexExclusive: 4,
      frameDelta: 0,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
      conte: whole,
    )!;
    expect(shown(plan.sourceAfter), {0: 'conte0×5', 5: 'over4×3'});
  });

  for (final (kind, left, said) in [
    (
      LayerKind.storyboard,
      {0: 'over0×4', 4: 'conte4×20'},
      'a row riding the conte keeps what stood in front there, cut short',
    ),
    (
      LayerKind.animation,
      {4: 'conte4×20', 24: 'over0×20'},
      'a drawing row fills no cut, and has it make way past the end as ever',
    ),
  ]) {
    // 🗣️a-trade-with-the-conte-brings-its-length-as-it-did-Q1 (유저
    // 2027-01-02, a): 1.0.1's trade, and only where a block would go past
    // the cut's end the one in front is shortened and stays in front.
    test('🎯a trade that would push a block past the end: $said', () {
      final plan = planDrawingRangeMove(
        source: rowOf('over', kind, {0: 20, 20: 4}),
        target: conteOf([4]),
        rangeStartIndex: 20,
        rangeEndIndexExclusive: 24,
        frameDelta: 0,
        sourceBank: CelBankLanes.unshared,
        landing: const LandingSwapsThem(CelBankLanes.unshared),
        conte: whole,
      )!;
      expect(shown(plan.sourceAfter), left);
      expect(shown(written(plan.targetAfter!)), {
        0: 'conte0×20',
        20: 'over20×4',
      });
    });
  }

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
