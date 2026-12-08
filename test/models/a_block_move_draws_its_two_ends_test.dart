import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/block_move_ends.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

import '../helpers/run_edge_fixtures.dart'
    show endHoldGhost, endRepeatGhost;

/// 🗣️유저 2026-12-01 (card a-block-drag-draws-its-two-ends-down-the-frame-
/// area): 「움직이는 대상 블록 양끝 … 세로선 … 다른블록에 맞닿으면 세로선
/// 강조선으로 … 줌당기면 맞닿았는지 1코마 떨어져있는지 분간이안가서」 —
/// Q1 「같은 행의 이웃에 맞닿을 때만 강조」, Q2 「안쪽 행이 붙으면 그 행에만
/// 짧은 강조선」. The law the panels draw from, read off the rows as they
/// stood and as the move lands them.
void main() {
  TimelineExposure cel(String name, int length) =>
      TimelineExposure.drawing(FrameId(name), length: length);
  BlockOnRow at(int start, TimelineExposure entry) =>
      (start: start, endExclusive: start + entry.length!, entry: entry);

  final carried = cel('x', 4);
  final neighbour = cel('n', 3);

  /// Row 0 holds [carried] at 0 and [neighbour] at 10, and the move lays
  /// [carried] at [landing] — the band is where it lands.
  BlockMoveEnds? movedTo(int landing, {List<BlockOnRow>? other}) =>
      blockMoveEnds(
        before: [
          [at(0, carried), at(10, neighbour)],
          ?other,
        ],
        landed: {
          0: [at(landing, carried), at(10, neighbour)],
          1: ?other,
        },
        band: (start: landing, endExclusive: landing + 4),
      );

  test('a block one frame short of its neighbour draws both ends plain', () {
    final ends = movedTo(5)!;
    expect((ends.start, ends.endExclusive), (5, 9));
    expect((ends.startTouches, ends.endTouches), (false, false));
    expect(ends.innerTouches, isEmpty);
  });

  test('a block meeting its neighbour with no frame between lights that '
      'end', () {
    final ends = movedTo(6)!;
    expect((ends.start, ends.endExclusive), (6, 10));
    expect((ends.startTouches, ends.endTouches), (false, true));
    expect(ends.innerTouches, isEmpty, reason: 'it is on the outer line');
    final behind = movedTo(13)!;
    expect((behind.start, behind.endExclusive), (13, 17));
    expect((behind.startTouches, behind.endTouches), (true, false));
  });

  test('⛔a block of ANOTHER row ending where it ends is no touch — Q1, '
      'even inside the band', () {
    final ends = movedTo(5, other: [at(9, cel('m', 2))])!;
    expect(ends.endExclusive, 9);
    expect((ends.startTouches, ends.endTouches), (false, false));
    expect(ends.innerTouches, isEmpty);
  });

  test('a row short of the outer end that meets its neighbour is a touch on '
      'that row alone — Q2; a block standing in a gap of the band stays', () {
    final long = cel('a', 12);
    final short = cel('b', 8);
    final staying = cel('s', 2);
    final ends = blockMoveEnds(
      before: [
        [at(0, long)],
        [at(0, short), at(28, staying)],
      ],
      landed: {
        0: [at(20, long)],
        1: [at(20, short), at(28, staying)],
      },
      band: (start: 20, endExclusive: 32),
    )!;
    expect((ends.start, ends.endExclusive), (20, 32));
    expect((ends.startTouches, ends.endTouches), (false, false));
    expect(ends.innerTouches, [(row: 1, frame: 28)]);
  });

  test('⛔a block the move laid outside its band is not one it carries — '
      'what it landed on, sent back', () {
    final back = cel('z', 2);
    final ends = blockMoveEnds(
      before: [
        [at(0, carried)],
        [at(6, back)],
      ],
      landed: {
        0: [at(0, back), at(6, carried)],
      },
      band: (start: 6, endExclusive: 10),
    )!;
    expect((ends.start, ends.endExclusive), (6, 10));
  });

  test('a row\'s blocks are its exposures and its instructions\' spans; '
      '⛔a ghost is none of them', () {
    const span = InstructionEvent(instructionId: 'ol', length: 3);
    final row = Layer(
      id: const LayerId('row'),
      name: 'row',
      frames: const [],
      timeline: {
        0: carried,
        4: const TimelineExposure.drawing(
          FrameId('x'),
          length: 4,
          ghostOf: endHoldGhost,
        ),
      },
      instructions: const {12: span},
    );
    expect(blocksOnRow(row), [
      (start: 0, endExclusive: 4, entry: carried),
      (start: 12, endExclusive: 15, entry: span),
    ]);
  });

  test('⛔a hold or a repeat filling to the block moved is no touch — only '
      'a block\'s own end is (F-675)', () {
    final held = cel('h', 4);
    // A row as the rederive lays it: [held] at 0, its hold filling to
    // [carried] wherever it stands, and [carried]'s own repeat after it.
    Layer rowWith(int landing) => Layer(
      id: const LayerId('row'),
      name: 'row',
      frames: const [],
      timeline: {
        0: held,
        4: TimelineExposure.drawing(
          const FrameId('h'),
          length: landing - 4,
          ghostOf: endHoldGhost,
        ),
        landing: carried,
        landing + 4: const TimelineExposure.drawing(
          FrameId('x'),
          length: 4,
          ghostOf: endRepeatGhost,
        ),
      },
    );
    final ends = blockMoveEnds(
      before: [blocksOnRow(rowWith(10))],
      landed: {0: blocksOnRow(rowWith(14))},
      band: (start: 14, endExclusive: 18),
    )!;
    expect((ends.start, ends.endExclusive), (14, 18));
    expect((ends.startTouches, ends.endTouches), (false, false));
    expect(ends.innerTouches, isEmpty);
  });

  test('a drag that carries no block — a stretched one, a block where it '
      'stood — draws no ends', () {
    expect(
      blockMoveEnds(
        before: [
          [at(0, carried)],
        ],
        landed: {
          0: [at(0, cel('x', 6))],
        },
        band: (start: 0, endExclusive: 6),
      ),
      isNull,
      reason: 'an edge drag stretched it: its entry never stood before',
    );
    expect(movedTo(0), isNull, reason: 'it lies where it stood');
  });
}
