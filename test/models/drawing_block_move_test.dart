import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_row_swap.dart';
import 'package:anicel/src/models/cel_bank_lanes.dart';
import 'package:anicel/src/models/cel_rekey.dart' show CelNamer;
import 'package:anicel/src/models/drawing_block_move.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/storyboard_coverage.dart' show ConteFrames;
import 'package:anicel/src/models/timeline_exposure.dart';

import '../helpers/run_edge_fixtures.dart';

/// Whole-block move planning. A SAME-LAYER slide follows the shared rank
/// rule — free space re-times, a neighbour's midpoint reorders, nothing is
/// pushed — while a CROSS-LAYER move carries the cel and sends the blocks
/// it lands on back to the row it left (F-384); an insertion shoves them
/// instead (leftward pushes clamp at the frame-0 wall).
///
/// A whole block is the block-snapped RANGE of exactly one block: every
/// case here hands [planDrawingRangeMove] `[start, start + length)`, which
/// is what the drag does (the round-8 audit, 2026-09-06, retired the
/// one-block planner that wrote the same sequence twice).
void main() {
  Layer layerWith(
    String id,
    Map<int, TimelineExposure> timeline, {
    List<String> frameIds = const [],
  }) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final frameId in frameIds)
        Frame(id: FrameId(frameId), duration: 1),
    ],
    timeline: timeline,
  );

  /// [row]'s blocks as `start: cel×length`.
  Map<int, String> shown(Layer row) => {
    for (final MapEntry(:key, :value) in row.timeline.entries)
      key: '${value.frameId!.value}×${value.length}',
  };

  /// The one-block move: the block starting at [blockStartIndex] on
  /// [source], as the range of that block alone.
  DrawingBlockMovePlan? planBlock({
    required Layer source,
    required Layer target,
    required int blockStartIndex,
    required int frameDelta,
    int? heldAt,
    ConteFrames? conte,
    CelBankLanes sourceBank = CelBankLanes.unshared,
    LandingOnBlocks landing = const LandingSwapsThem(CelBankLanes.unshared),
    CelNamer? namer,
  }) => planDrawingRangeMove(
    source: source,
    target: target,
    rangeStartIndex: blockStartIndex,
    rangeEndIndexExclusive:
        blockStartIndex + source.timeline[blockStartIndex]!.length!,
    frameDelta: frameDelta,
    sourceBank: sourceBank,
    landing: landing,
    namer: namer,
    heldAt: heldAt,
    conte: conte,
  );

  group('🚨two rows that each have a cel of one name — a row made independent '
      'of its links keeps its cels\' (2026-12-31)', () {
    Layer rowOf(String id, List<int> starts) => layerWith(
      id,
      {
        for (final start in starts)
          start: const TimelineExposure.drawing(FrameId('x'), length: 2),
      },
      frameIds: ['x'],
    );
    FrameId byItsRow(LayerId from, FrameId cel) =>
        FrameId('${cel.value} of ${from.value}');
    List<String> cels(Layer row) => [
      for (final cel in row.frames) '${cel.id.value}',
    ];

    test('🎯trade them, and each lands by a name of its own — cel, block and '
        'the pair its picture goes by', () {
      final plan = planBlock(
        source: rowOf('a', [0]),
        target: rowOf('b', [0]),
        blockStartIndex: 0,
        frameDelta: 0,
        namer: byItsRow,
      )!;

      expect(shown(plan.sourceAfter), {0: 'x of b×2'});
      expect(cels(plan.sourceAfter), ['x of b']);
      expect(shown(plan.targetAfter!), {0: 'x of a×2'});
      expect(cels(plan.targetAfter!), ['x of a']);
      expect(plan.rekeys, [
        (
          from: const LayerId('a'),
          to: const LayerId('b'),
          frameId: const FrameId('x'),
          landsAs: const FrameId('x of a'),
        ),
        (
          from: const LayerId('b'),
          to: const LayerId('a'),
          frameId: const FrameId('x'),
          landsAs: const FrameId('x of b'),
        ),
      ]);
      expect(plan.movedFrameIds, [const FrameId('x')]);
      expect(plan.returnedFrameIds, [const FrameId('x')]);
    });

    test('🎯one set down beside the other leaves two cels, the one that stood '
        'there as it was — pushed out of the way by an insertion too', () {
      for (final (landing, frames) in [
        (
          const LandingSwapsThem(CelBankLanes.unshared),
          {0: 'x of a×2', 6: 'x×2'},
        ),
        (const LandingPushesThem(), {0: 'x of a×2', 6: 'x×2'}),
      ]) {
        final plan = planBlock(
          source: rowOf('a', [0]),
          target: rowOf('b', [6]),
          blockStartIndex: 0,
          frameDelta: 0,
          landing: landing,
          namer: byItsRow,
        )!;

        expect(shown(plan.targetAfter!), frames);
        expect(cels(plan.targetAfter!), ['x', 'x of a']);
        expect(plan.sourceAfter.frames, isEmpty);
      }
    });

    test('⛔CONTROL: a slide along its own row keeps the name, and so does a '
        'landing with nobody to name it', () {
      final row = rowOf('a', [0]);
      final slid = planBlock(
        source: row,
        target: row,
        blockStartIndex: 0,
        frameDelta: 5,
        namer: byItsRow,
      )!;
      expect(shown(slid.sourceAfter), {5: 'x×2'});
      final laid = planBlock(
        source: row,
        target: rowOf('b', [6]),
        blockStartIndex: 0,
        frameDelta: 0,
      )!;
      expect(shown(laid.targetAfter!), {0: 'x×2', 6: 'x×2'});
    });
  });

  group('same-layer slide', () {
    test('remaps the entry and keeps the frames list', () {
      final layer = layerWith(
        'a',
        {0: const TimelineExposure.drawing(FrameId('a-f1'), length: 3)},
        frameIds: ['a-f1'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: 4,
      );

      expect(plan, isNotNull);
      expect(plan!.isCrossLayer, isFalse);
      expect(plan.destinationStartIndex, 4);
      expect(plan.sourceAfter.timeline[0], isNull);
      expect(plan.sourceAfter.timeline[4]!.frameId, const FrameId('a-f1'));
      expect(plan.sourceAfter.timeline[4]!.length, 3);
      expect(plan.sourceAfter.frames, layer.frames);
      expect(plan.movedFrameIds, isEmpty);
    });

    test('rejects a no-op and a fully clamped leftward move', () {
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );

      DrawingBlockMovePlan? plan(int delta) => planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: delta,
      );

      expect(plan(0), isNull, reason: 'zero delta is a no-op');
      expect(
        plan(-1),
        isNull,
        reason: 'the frame-0 wall clamps the move back to its own start',
      );
    });

    test('a range holding no block plans nothing', () {
      // The one-block planner answered null for "no drawing starts here";
      // the range of an empty or ghost-only stretch answers the same.
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          2: const TimelineExposure.drawing(
            FrameId('a-f1'),
            length: 2,
            ghostOf: endHoldGhost,
          ),
        },
        frameIds: ['a-f1'],
      );

      expect(
        planDrawingRangeMove(
          source: layer,
          target: layer,
          rangeStartIndex: 2,
          rangeEndIndexExclusive: 4,
          frameDelta: 3,
          sourceBank: CelBankLanes.unshared,
          landing: const LandingSwapsThem(CelBankLanes.unshared),
        ),
        isNull,
        reason: 'a ghost is derived, not a block to move',
      );
      expect(
        planDrawingRangeMove(
          source: layer,
          target: layer,
          rangeStartIndex: 6,
          rangeEndIndexExclusive: 8,
          frameDelta: 3,
          sourceBank: CelBankLanes.unshared,
          landing: const LandingSwapsThem(CelBankLanes.unshared),
        ),
        isNull,
        reason: 'empty cells are not a block to move',
      );
    });

    test('a drag stops at contact instead of pushing the neighbour', () {
      // a[2,4) b[6,8): held by its last frame, dragging b three frames left
      // would put it over a while the hand is on none of a, so it lands
      // touching a instead — and a does not move. The frame axis used to
      // bulldoze here, shoving a toward the wall to make room.
      final layer = layerWith(
        'a',
        {
          2: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          6: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 6,
        frameDelta: -3,
        heldAt: 7,
      );

      expect(plan, isNotNull);
      expect(plan!.destinationStartIndex, 4);
      expect(plan.sourceAfter.timeline[2]!.frameId, const FrameId('a-f1'));
      expect(plan.sourceAfter.timeline[4]!.frameId, const FrameId('a-f2'));
      expect(plan.sourceAfter.timeline.length, 2);
    });

    test('reaching past the neighbour\'s midpoint REORDERS instead, and the '
        'two blocks TRADE PLACES (R5 #13)', () {
      // a[0,2) b[3,5) c[6,8). Dragging a three right lands it on b's own
      // start, so b heads home and gets as near 3 as a leaves room for —
      // frame 1 — while c, whom nobody disturbed, never moves at all
      // (H9/H10 「최대한 그 길 향해서 이동」).
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          3: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
          6: const TimelineExposure.drawing(FrameId('a-f3'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2', 'a-f3'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: 3,
      );

      expect(plan, isNotNull);
      final timeline = plan!.sourceAfter.timeline;
      expect(plan.destinationStartIndex, 3);
      expect(timeline[1]!.frameId, const FrameId('a-f2'));
      expect(timeline[3]!.frameId, const FrameId('a-f1'));
      expect(timeline[6]!.frameId, const FrameId('a-f3'));
      expect(timeline.length, 3);
    });

    test('a drag that reaches the seat displaces the pair', () {
      // Rightward: a dragged onto b's start takes it, and b — pushed off its
      // own — walks back toward it and stops against a.
      // ⚠️This used to be asserted with a FAR drag (+8) and the name "not a
      // landing in the space beyond", which pinned the old seat-and-stop:
      // the run froze on its seat and the rest of the drag was ignored. The
      // user asked for the opposite (UI 08-14 #5, 「앞뒤 넘어가고나서도 빈
      // 프레임쪽 이동가능해야하는데 이동불가함」), so the exchange is now
      // shown at the seat itself and the space beyond has its own test.
      final rightward = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );
      final right = planBlock(
        source: rightward,
        target: rightward,
        blockStartIndex: 0,
        frameDelta: 5,
      );
      expect(right, isNotNull);
      // a moves to 5, where b was; b backs off exactly the two frames a
      // took, rather than being flung to the head of the row.
      expect(right!.destinationStartIndex, 5);
      expect(right.sourceAfter.timeline[3]!.frameId, const FrameId('a-f2'));
      expect(right.sourceAfter.timeline[5]!.frameId, const FrameId('a-f1'));
      expect(right.sourceAfter.timeline.length, 2);

      // Leftward reads the same way, which is the case the user hit: with
      // empty frames ahead of the pair, carrying the gaps along dropped the
      // dragged block onto the head of the row instead of into its
      // neighbour's place.
      final leftward = layerWith(
        'a',
        {
          4: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          8: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );
      final left = planBlock(
        source: leftward,
        target: leftward,
        blockStartIndex: 8,
        frameDelta: -4,
      );
      expect(left, isNotNull);
      expect(left!.destinationStartIndex, 4);
      expect(left.sourceAfter.timeline[4]!.frameId, const FrameId('a-f2'));
      expect(left.sourceAfter.timeline[6]!.frameId, const FrameId('a-f1'));
      expect(left.sourceAfter.timeline.length, 2);
    });

    test('and the space beyond the seat stays reachable in the same drag', () {
      // UI 08-14 #5: passing a neighbour is not the end of the drag. The
      // timeline keys have to follow the hand past the seat, which is the
      // half of the bug the layout planner alone cannot show.
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );
      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: 8,
      );

      expect(plan, isNotNull);
      expect(plan!.destinationStartIndex, 8, reason: 'where the hand is');
      expect(
        plan.sourceAfter.timeline[5]!.frameId,
        const FrameId('a-f2'),
        reason:
            'and b is home again — a walked far enough past 5 that the '
            'road back is clear (H9/H10)',
      );
      expect(plan.sourceAfter.timeline[8]!.frameId, const FrameId('a-f1'));
      expect(plan.sourceAfter.timeline.length, 2);
    });

    test('R5 #13: the user\'s row — an empty head in front of the pair no '
        'longer swallows the block being dragged', () {
      // Two blocks at the far end of a row that is empty in front of them,
      // which is where the old rule showed itself: the second block's own
      // leading gap is 0, so carrying it to the front parked the block on
      // frame 0 and pushed the eighteen empty frames BETWEEN the two.
      final layer = layerWith(
        'a',
        {
          18: const TimelineExposure.drawing(FrameId('a-f1'), length: 3),
          21: const TimelineExposure.drawing(FrameId('a-f2'), length: 3),
        },
        frameIds: ['a-f1', 'a-f2'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 21,
        // Onto the seat its neighbour's length behind it, which is what
        // asks for a reorder (F/T14). Dragging FURTHER now walks on into
        // the empty head instead of stopping here — that is UI 08-14 #5 and
        // it has its own test; this one is about WHOSE gap the head is.
        frameDelta: -3,
      );

      expect(plan, isNotNull);
      final timeline = plan!.sourceAfter.timeline;
      expect(plan.destinationStartIndex, 18);
      expect(timeline[18]!.frameId, const FrameId('a-f2'));
      expect(timeline[21]!.frameId, const FrameId('a-f1'));
      expect(
        timeline.length,
        2,
        reason: 'the pair trades places and the empty head stays a head',
      );
    });

    test('a row with no gaps has no free space, so every move is a reorder '
        'and the row\'s total length never changes', () {
      // The storyboard row's shape: blocks tile their span edge to edge.
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 3),
          3: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f3'), length: 4),
        },
        frameIds: ['a-f1', 'a-f2', 'a-f3'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: 3,
      );

      expect(plan, isNotNull);
      final timeline = plan!.sourceAfter.timeline;
      // a and b swapped; the row still tiles [0,9) with no hole and no
      // overhang, which is why a gapless row can never overflow its cut.
      expect(timeline.keys, [0, 2, 5]);
      expect(timeline[0]!.frameId, const FrameId('a-f2'));
      expect(timeline[2]!.frameId, const FrameId('a-f1'));
      expect(timeline[5]!.frameId, const FrameId('a-f3'));
      expect(
        timeline.keys.last + timeline[timeline.keys.last]!.length!,
        9,
        reason: 'the total span is preserved exactly',
      );
    });

    test('a row that TILES its cut cannot drag its last block past the cut '
        'end — the only direction that had no neighbour to stop it', () {
      // A storyboard row covering [0,9): the last block has open axis to
      // its right, so without the cut's end nothing would hold it.
      final layer = Layer(
        id: const LayerId('sb'),
        name: 'SB',
        kind: LayerKind.storyboard,
        frames: [
          Frame(id: const FrameId('sb-f1'), duration: 1),
          Frame(id: const FrameId('sb-f2'), duration: 1),
        ],
        timeline: const {
          0: TimelineExposure.drawing(FrameId('sb-f1'), length: 5),
          5: TimelineExposure.drawing(FrameId('sb-f2'), length: 4),
        },
      );

      expect(
        planBlock(
          source: layer,
          target: layer,
          blockStartIndex: 5,
          frameDelta: 3,
          conte: (start: 0, endExclusive: 9),
        ),
        isNull,
        reason: 'the row already fills the cut: there is nowhere to go',
      );

      // An ordinary drawing row keeps the open axis — a block may sit past
      // the end of its cut, which is data the cut simply does not show.
      final cel = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 5),
          5: const TimelineExposure.drawing(FrameId('a-f2'), length: 4),
        },
        frameIds: ['a-f1', 'a-f2'],
      );
      final past = planBlock(
        source: cel,
        target: cel,
        blockStartIndex: 5,
        frameDelta: 3,
        conte: (start: 0, endExclusive: 9),
      );
      expect(past, isNotNull);
      expect(past!.destinationStartIndex, 8);
    });

    test('block-owned dots ride the moved block for free', () {
      final layer = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(
            FrameId('a-f1'),
            length: 2,
            breakdownMarks: {1: InbetweenMark.two},
          ),
          6: const TimelineExposure.drawing(FrameId('a-f1'), length: 1),
        },
        frameIds: ['a-f1'],
      );

      final plan = planBlock(
        source: layer,
        target: layer,
        blockStartIndex: 0,
        frameDelta: 3,
      );
      expect(plan, isNotNull);
      expect(plan!.sourceAfter.timeline[3]!.frameId, const FrameId('a-f1'));
      expect(plan.sourceAfter.timeline[3]!.breakdownOffsets, const [1]);
      expect(plan.sourceAfter.timeline.containsKey(0), isFalse);
    });
  });

  group('cross-layer move', () {
    test('a drop left of frame 0 lands at the wall, as an insertion\'s '
        'does', () {
      final source = layerWith(
        'a',
        {2: const TimelineExposure.drawing(FrameId('a-f1'), length: 2)},
        frameIds: ['a-f1'],
      );
      final target = layerWith('b', {});
      DrawingBlockMovePlan? plan;
      expect(
        () => plan = planBlock(
          source: source,
          target: target,
          blockStartIndex: 2,
          frameDelta: -5,
        ),
        returnsNormally,
      );
      expect(plan!.destinationStartIndex, 0);
      expect(shown(plan!.targetAfter!), {0: 'a-f1×2'});
    });

    test('carries the cel: timelines and frames update on both layers', () {
      final source = layerWith(
        'a',
        {2: const TimelineExposure.drawing(FrameId('a-f1'), length: 3)},
        frameIds: ['a-f1'],
      );
      final target = layerWith(
        'b',
        {0: const TimelineExposure.drawing(FrameId('b-f1'), length: 2)},
        frameIds: ['b-f1'],
      );

      final plan = planBlock(
        source: source,
        target: target,
        blockStartIndex: 2,
        frameDelta: 1,
      );

      expect(plan, isNotNull);
      expect(plan!.isCrossLayer, isTrue);
      expect(plan.destinationStartIndex, 3);
      expect(plan.movedFrameIds, [const FrameId('a-f1')]);
      expect(plan.sourceAfter.timeline, isEmpty);
      expect(plan.sourceAfter.frames, isEmpty);
      expect(plan.targetAfter!.timeline[3]!.frameId, const FrameId('a-f1'));
      expect(plan.targetAfter!.timeline[3]!.length, 3);
      expect(plan.targetAfter!.frames, hasLength(2));
      // The untouched target block survives.
      expect(plan.targetAfter!.timeline[0]!.frameId, const FrameId('b-f1'));
    });

    test('an INSERTION\'s occupied landing pushes the target block out of '
        'the way (rightward default) — a file or a medium put on a row', () {
      final source = layerWith(
        'a',
        {0: const TimelineExposure.drawing(FrameId('a-f1'), length: 3)},
        frameIds: ['a-f1'],
      );
      final target = layerWith(
        'b',
        {2: const TimelineExposure.drawing(FrameId('b-f1'), length: 2)},
        frameIds: ['b-f1'],
      );

      final plan = planBlock(
        source: source,
        target: target,
        blockStartIndex: 0,
        frameDelta: 0,
        landing: const LandingPushesThem(),
      );

      expect(plan, isNotNull);
      expect(plan!.destinationStartIndex, 0);
      expect(plan.targetAfter!.timeline[0]!.frameId, const FrameId('a-f1'));
      expect(plan.returnedFrameIds, isEmpty);
      // [2,4) pushed behind the landed block: [3,5).
      expect(plan.targetAfter!.timeline[3]?.frameId, const FrameId('b-f1'));
      expect(plan.targetAfter!.timeline.length, 2);
    });

    test('…and carried LEFTWARD, it pushes the block it lands on toward '
        'frame 0', () {
      final source = layerWith(
        'a',
        {8: const TimelineExposure.drawing(FrameId('a-f1'), length: 2)},
        frameIds: ['a-f1'],
      );
      final target = layerWith(
        'b',
        {3: const TimelineExposure.drawing(FrameId('b-f1'), length: 3)},
        frameIds: ['b-f1'],
      );

      final plan = planBlock(
        source: source,
        target: target,
        blockStartIndex: 8,
        frameDelta: -4,
        landing: const LandingPushesThem(),
      );

      expect(plan?.destinationStartIndex, 4);
      expect(plan?.targetAfter?.timeline[4]?.frameId, const FrameId('a-f1'));
      // [3,6) pushed ahead of the landed block: [1,4).
      expect(plan?.targetAfter?.timeline[1]?.frameId, const FrameId('b-f1'));
    });

    // 🗣️F-384-Q1 (유저 2026-10-21): 「덮인 블록이 떠난 자리로 — 자리 바꾸기」.
    test('🚨a MOVE sends the block it lands on back to the row it left, on '
        'its own frames — the two rows trade places', () {
      final source = layerWith(
        'a',
        {0: const TimelineExposure.drawing(FrameId('a-f1'), length: 3)},
        frameIds: ['a-f1'],
      );
      final target = layerWith(
        'b',
        {
          1: const TimelineExposure.drawing(FrameId('b-f1'), length: 2),
          6: const TimelineExposure.drawing(FrameId('b-f2'), length: 2),
        },
        frameIds: ['b-f1', 'b-f2'],
      );

      final plan = planBlock(
        source: source,
        target: target,
        blockStartIndex: 0,
        frameDelta: 0,
      )!;

      expect(shown(plan.targetAfter!), {0: 'a-f1×3', 6: 'b-f2×2'});
      expect(shown(plan.sourceAfter), {1: 'b-f1×2'});
      expect(plan.sourceAfter.frames.map((frame) => frame.id), [
        const FrameId('b-f1'),
      ]);
      expect(
        plan.targetAfter!.frames.map((frame) => frame.id),
        unorderedEquals([const FrameId('b-f2'), const FrameId('a-f1')]),
      );
      expect(plan.rekeys, [
        (
          from: const LayerId('a'),
          to: const LayerId('b'),
          frameId: const FrameId('a-f1'),
          landsAs: const FrameId('a-f1'),
        ),
        (
          from: const LayerId('b'),
          to: const LayerId('a'),
          frameId: const FrameId('b-f1'),
          landsAs: const FrameId('b-f1'),
        ),
      ]);
    });

    test('a block standing in a gap between the moved blocks is not landed '
        'on, and stays', () {
      final source = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          4: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2'],
      );
      final target = layerWith(
        'b',
        {2: const TimelineExposure.drawing(FrameId('b-f1'), length: 2)},
        frameIds: ['b-f1'],
      );

      final plan = planDrawingRangeMove(
        source: source,
        target: target,
        rangeStartIndex: 0,
        rangeEndIndexExclusive: 6,
        frameDelta: 0,
        sourceBank: CelBankLanes.unshared,
        landing: const LandingSwapsThem(CelBankLanes.unshared),
      )!;

      expect(shown(plan.targetAfter!), {
        0: 'a-f1×2',
        2: 'b-f1×2',
        4: 'a-f2×2',
      });
      expect(plan.returnedFrameIds, isEmpty);
      expect(plan.sourceAfter.timeline, isEmpty);
    });

    test('a block sent back that meets a block staying on the row it goes '
        'to: that block makes way later, as an insertion pushes', () {
      final source = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          2: const TimelineExposure.drawing(FrameId('a-f2'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f3'), length: 2),
        },
        frameIds: ['a-f1', 'a-f2', 'a-f3'],
      );
      final target = layerWith(
        'b',
        {0: const TimelineExposure.drawing(FrameId('b-f1'), length: 3)},
        frameIds: ['b-f1'],
      );

      final plan = planBlock(
        source: source,
        target: target,
        blockStartIndex: 0,
        frameDelta: 0,
      )!;

      // b-f1 back on [0,3): a-f2 moves on from [2,4) to [3,5), and a-f3
      // already stands clear of it.
      expect(shown(plan.sourceAfter), {
        0: 'b-f1×3',
        3: 'a-f2×2',
        5: 'a-f3×2',
      });
    });

    test('F-136: a block it lands on whose cel ANOTHER lane of the '
        'target\'s bank shows is not sent back — the move is refused', () {
      final source = layerWith(
        'a',
        {0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2)},
        frameIds: ['a-f1'],
      );
      final target = layerWith(
        'b',
        {0: const TimelineExposure.drawing(FrameId('b-f1'), length: 2)},
        frameIds: ['b-f1'],
      );
      DrawingBlockMovePlan? moveOnto(TimelineExposure otherLaneBlock) =>
          planBlock(
            source: source,
            target: target,
            blockStartIndex: 0,
            frameDelta: 0,
            landing: LandingSwapsThem(
              CelBankLanes([
                {4: otherLaneBlock},
              ]),
            ),
          );

      expect(
        moveOnto(const TimelineExposure.drawing(FrameId('b-f1'), length: 1)),
        isNull,
        reason: 'sending it back would take it from the other cut\'s row',
      );
      expect(
        moveOnto(const TimelineExposure.drawing(FrameId('b-f9'), length: 1)),
        isNotNull,
      );
    });

    test('rejects a linked cel (another entry references the frame)', () {
      final source = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2),
          5: const TimelineExposure.drawing(FrameId('a-f1'), length: 1),
        },
        frameIds: ['a-f1'],
      );
      final target = layerWith('b', const {});

      expect(
        planBlock(
          source: source,
          target: target,
          blockStartIndex: 0,
          frameDelta: 0,
        ),
        isNull,
        reason: 'moving the cel would break the link at frame 5',
      );
    });

    test('F-136: a cel ANOTHER lane of the source\'s bank shows — a 겸용 '
        'cut\'s row — is linked from outside too', () {
      final source = layerWith(
        'a',
        {0: const TimelineExposure.drawing(FrameId('a-f1'), length: 2)},
        frameIds: ['a-f1'],
      );
      final target = layerWith('b', const {});
      DrawingBlockMovePlan? moveBeside(TimelineExposure otherLaneBlock) =>
          planBlock(
            source: source,
            target: target,
            blockStartIndex: 0,
            frameDelta: 0,
            sourceBank: CelBankLanes([
              {4: otherLaneBlock},
            ]),
          );

      expect(
        moveBeside(const TimelineExposure.drawing(FrameId('a-f1'), length: 1)),
        isNull,
        reason: 'moving the cel would take it from the other cut\'s row',
      );
      expect(
        moveBeside(const TimelineExposure.drawing(FrameId('a-f9'), length: 1)),
        isNotNull,
        reason: 'a different cel on the other lane is no link',
      );
      expect(
        moveBeside(
          const TimelineExposure.drawing(
            FrameId('a-f1'),
            length: 1,
            ghostOf: endHoldGhost,
          ),
        ),
        isNotNull,
        reason: 'a ghost on the other lane is derived, never a link',
      );
    });

    test('F-134: the moved block\'s run edge mark travels with it', () {
      final source = layerWith(
        'a',
        {
          0: const TimelineExposure.drawing(
            FrameId('a-f1'),
            length: 2,
            endEdge: holdMark,
          ),
        },
        frameIds: ['a-f1'],
      );
      final plan = planBlock(
        source: source,
        target: layerWith('b', const {}),
        blockStartIndex: 0,
        frameDelta: 0,
      )!;
      expect(plan.targetAfter!.timeline[0]!.endEdge, holdMark);
    });
  });
}
