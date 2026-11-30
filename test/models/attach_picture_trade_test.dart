import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attach_picture_trade.dart';
import 'package:anicel/src/models/cel_rekey.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';

/// F-330 · I-98: a rows' hop on the same frames inside an attach group
/// trades their pictures — each row's cel for the base's cel, by the law a
/// move's landed-on blocks go back by.
void main() {
  // 🗣️H111 (유저 2026-11-30): 「지금 코마수로 따져서 그만큼 이동하면
  // 블록교체엿던거같은데, 쓸데없이 복잡하고 싱크어태치행의 블록 그림교체에서
  // 이상하게 작동하니 심플하게 커서가 다른블록에 닿으면」. ↩️The first block
  // carried went to the block standing where its start had come to.
  group('🎯F-546 · H111: a drag\'s blocks and the blocks they land on', () {
    const from = LayerId('from');
    const onto = LayerId('onto');
    Layer rowOf(Map<int, TimelineExposure> timeline) =>
        Layer(id: onto, name: 'onto', frames: const [], timeline: timeline);
    final row = rowOf({
      for (final start in [0, 2, 4])
        start: TimelineExposure.drawing(FrameId('x$start'), length: 2),
    });

    ({List<CelPictureMove> moves, int start, int endExclusive})? landed(
      List<String> cels, {
      required int at,
      int held = 0,
      Layer? on,
    }) => picturesTradedInBlocks(
      from: from,
      cels: [for (final cel in cels) FrameId(cel)],
      onto: on ?? row,
      hand: (held: held, at: at),
    );

    List<CelPictureMove> traded(
      List<String> cels, {
      required int at,
      int held = 0,
      Layer? on,
    }) => landed(cels, at: at, held: held, on: on)?.moves ?? const [];

    List<CelPictureMove> trade(String cel, String taker) => [
      (
        fromRow: from,
        fromCel: FrameId(cel),
        toRow: onto,
        toCel: FrameId(taker),
      ),
      (
        fromRow: onto,
        fromCel: FrameId(taker),
        toRow: from,
        toCel: FrameId(cel),
      ),
    ];

    test('the block held trades with the block the hand stands on, on any '
        'cell of it — the ones after it with the blocks after', () {
      expect(traded(['a', 'b'], at: 2), [
        ...trade('a', 'x2'),
        ...trade('b', 'x4'),
      ]);
      expect(traded(['a', 'b'], at: 3), [
        ...trade('a', 'x2'),
        ...trade('b', 'x4'),
      ]);
    });

    test('held by a later block, the ones before it trade with the blocks '
        'before the one the hand stands on', () {
      expect(traded(['a', 'b'], held: 1, at: 2), [
        ...trade('a', 'x0'),
        ...trade('b', 'x2'),
      ]);
      expect(traded(['a', 'b', 'c'], held: 1, at: 3), [
        ...trade('a', 'x0'),
        ...trade('b', 'x2'),
        ...trade('c', 'x4'),
      ]);
    });

    test('one that would land past either end of the blocks stays', () {
      expect(traded(['a', 'b'], at: 4), trade('a', 'x4'));
      expect(traded(['a', 'b'], held: 1, at: 1), trade('b', 'x0'));
      expect(traded(['a'], at: 0), trade('a', 'x0'));
    });

    test('with them, the frames the blocks landed on reach — first start to '
        'last end, of those that took one', () {
      ({int start, int endExclusive}) reach(
        List<String> cels, {
        required int at,
        int held = 0,
      }) {
        final trade = landed(cels, at: at, held: held)!;
        return (start: trade.start, endExclusive: trade.endExclusive);
      }

      expect(reach(['a'], at: 3), (start: 2, endExclusive: 4));
      expect(reach(['a', 'b'], at: 1), (start: 0, endExclusive: 4));
      expect(
        reach(['a', 'b'], at: 5),
        (start: 4, endExclusive: 6),
        reason: 'the one past the end took none',
      );
      expect(reach(['a', 'b'], held: 1, at: 0), (start: 0, endExclusive: 2));
    });

    test('nothing where the hand stands on no block: the blocks further on '
        'take none', () {
      expect(landed(['a'], at: 6), isNull);
      expect(traded(['a'], at: 6), isEmpty);
      final gapped = rowOf({
        for (final start in [2, 6])
          start: TimelineExposure.drawing(FrameId('y$start'), length: 2),
      });
      expect(traded(['a'], at: 0, on: gapped), isEmpty, reason: 'before');
      expect(traded(['a'], at: 4, on: gapped), isEmpty, reason: 'between');
      expect(traded(['a'], at: 7, on: gapped), trade('a', 'y6'));
    });

    test('a hand on a ghost stands on the block that casts it: a tail\'s '
        'before it, a lead-in\'s after', () {
      const tail = TimelineRunEdgeGhost(
        side: TimelineRunEdgeSide.end,
        mode: TimelineRunEdgeMode.hold,
      );
      const leadIn = TimelineRunEdgeGhost(
        side: TimelineRunEdgeSide.start,
        mode: TimelineRunEdgeMode.hold,
      );
      final held = rowOf(const {
        0: TimelineExposure.drawing(FrameId('z2'), length: 2, ghostOf: leadIn),
        2: TimelineExposure.drawing(FrameId('z2'), length: 2),
        4: TimelineExposure.drawing(FrameId('z4'), length: 2),
        6: TimelineExposure.drawing(FrameId('z4'), length: 2, ghostOf: tail),
      });
      expect(traded(['a', 'b'], at: 1, on: held), [
        ...trade('a', 'z2'),
        ...trade('b', 'z4'),
      ]);
      expect(traded(['a', 'b'], held: 1, at: 7, on: held), [
        ...trade('a', 'z2'),
        ...trade('b', 'z4'),
      ]);
    });

    test('⚠️Mine: a cel two blocks show trades once', () {
      expect(traded(['a', 'a'], at: 0), trade('a', 'x0'));
    });

    // 🗣️F-628: on their own row, blocks carried onto blocks carried with
    // them are no landing — the one passed goes round to the place left.
    group('🎯F-628: carried along their own row', () {
      CelPictureMove hang(String cel, String taker) => (
        fromRow: onto,
        fromCel: FrameId(cel),
        toRow: onto,
        toCel: FrameId(taker),
      );
      List<CelPictureMove>? along(
        List<String> cels, {
        required int at,
        int held = 0,
      }) => picturesTradedInBlocks(
        from: onto,
        cels: [for (final cel in cels) FrameId(cel)],
        onto: row,
        hand: (held: held, at: at),
      )?.moves;

      test('two carried one on: each goes on, the one passed to the place '
          'they left — held by either', () {
        final turn = [
          hang('x0', 'x2'),
          hang('x2', 'x4'),
          hang('x4', 'x0'),
        ];
        expect(along(['x0', 'x2'], held: 1, at: 4), turn);
        expect(along(['x0', 'x2'], at: 2), turn);
      });

      test('carried one back, the one passed goes round to the far side', () {
        expect(along(['x2', 'x4'], at: 0), [
          hang('x2', 'x0'),
          hang('x0', 'x4'),
          hang('x4', 'x2'),
        ]);
      });

      test('landed on themselves, nothing moves', () {
        expect(along(['x0', 'x2'], at: 0), isEmpty);
      });
    });
  });

  group('🎯H111: the block a hand holds, and the frame it holds it at', () {
    /// Blocks of [length] frames from each of [starts].
    List<TimelineDrawingBlock> blocks(List<int> starts, {int length = 2}) => [
      for (final start in starts)
        TimelineDrawingBlock(
          startIndex: start,
          entry: TimelineExposure.drawing(FrameId('h$start'), length: length),
        ),
    ];

    test('the block the grab stands on, at the grab — any cell of it', () {
      expect(blockHeldAt(blocks([0, 2, 4]), 0), (held: 0, at: 0));
      expect(blockHeldAt(blocks([0, 2, 4]), 3), (held: 1, at: 3));
      expect(blockHeldAt(blocks([0, 2, 4]), 5), (held: 2, at: 5));
    });

    test('with no grab named, the first block at its start', () {
      expect(blockHeldAt(blocks([3, 5]), null), (held: 0, at: 3));
    });

    test('⚠️Mine: a grab on a cell none covers holds the nearest block by '
        'its nearest cell, the earlier of two as near', () {
      // Blocks on 0–1 and 6–7: cells 2 to 5 are empty.
      expect(blockHeldAt(blocks([0, 6]), 2), (held: 0, at: 1));
      expect(blockHeldAt(blocks([0, 6]), 5), (held: 1, at: 6));
      // Blocks on 0–1 and 5–6: frame 3 is two cells from either.
      expect(blockHeldAt(blocks([0, 5]), 3), (held: 0, at: 1));
      expect(blockHeldAt(blocks([4, 6]), 1), (held: 0, at: 4));
      expect(blockHeldAt(blocks([4, 6]), 9), (held: 1, at: 7));
    });
  });

  const baseId = LayerId('base');
  final base = Layer(id: baseId, name: 'A', frames: const []);

  Layer synced(String id, {Map<String, String>? links}) => Layer(
    id: LayerId(id),
    name: id,
    frames: const [],
    attachedToLayerId: baseId,
    baseFrameLinks: {
      for (final MapEntry(:key, :value)
          in (links ?? {'b1': '$id-1', 'b2': '$id-2'}).entries)
        FrameId(key): FrameId(value),
    },
  );

  final above = synced('above');
  final upper = synced('upper');

  /// The trade as `row:cel → row:cel` lines, for reading.
  List<String> read(List<CelPictureMove>? moves) => [
    for (final move in moves!)
      '${move.fromRow.value}:${move.fromCel.value} → '
          '${move.toRow.value}:${move.toCel.value}',
  ];

  test('a row carried one row on trades its picture with that row\'s, cel '
      'by cel', () {
    final moves = picturesTradedInAttachGroup(
      group: [above, base],
      sources: [above.id],
      rowDelta: 1,
      baseCels: const [FrameId('b1'), FrameId('b2')],
    );

    expect(read(moves), [
      'above:above-1 → base:b1',
      'base:b1 → above:above-1',
      'above:above-2 → base:b2',
      'base:b2 → above:above-2',
    ]);
  });

  test('two rows carried over a third: each picture goes one on, and the '
      'row passed over hands its own to the row left', () {
    final moves = picturesTradedInAttachGroup(
      group: [upper, above, base],
      sources: [upper.id, above.id],
      rowDelta: 1,
      baseCels: const [FrameId('b1')],
    );

    expect(read(moves), [
      'upper:upper-1 → above:above-1',
      'above:above-1 → base:b1',
      'base:b1 → upper:upper-1',
    ]);
  });

  test('carried up, the same law the other way', () {
    final moves = picturesTradedInAttachGroup(
      group: [upper, above, base],
      sources: [base.id],
      rowDelta: -2,
      baseCels: const [FrameId('b1')],
    );

    expect(read(moves), [
      'base:b1 → upper:upper-1',
      'upper:upper-1 → base:b1',
    ]);
  });

  test('a cel the selection names twice is traded once', () {
    final moves = picturesTradedInAttachGroup(
      group: [above, base],
      sources: [above.id],
      rowDelta: 1,
      baseCels: const [FrameId('b1'), FrameId('b1')],
    );

    expect(moves, hasLength(2));
  });

  test('no trade: carried off the group, a row not of it, no hop, nothing '
      'selected, or a row with no cel for one of the base\'s', () {
    List<CelPictureMove>? trade(
      List<LayerId> sources,
      int rowDelta, {
      List<Layer>? group,
    }) => picturesTradedInAttachGroup(
      group: group ?? [above, base],
      sources: sources,
      rowDelta: rowDelta,
      baseCels: const [FrameId('b1'), FrameId('b2')],
    );

    expect(trade([base.id], 1), isNull, reason: 'off the group');
    expect(trade([above.id], -1), isNull, reason: 'off the group');
    expect(trade([upper.id], 1), isNull, reason: 'a row not of the group');
    expect(trade([above.id], 0), isNull, reason: 'no hop');
    expect(trade([], 1), isNull, reason: 'nothing selected');
    expect(
      trade(
        [above.id],
        1,
        group: [
          synced('above', links: {'b1': 'above-1'}),
          base,
        ],
      ),
      isNull,
      reason: 'an orphan has nowhere to hang a picture',
    );
  });
}
