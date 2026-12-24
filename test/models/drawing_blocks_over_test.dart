import 'dart:collection';
import 'dart:math' as math;

import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

/// The blocks a stretch of a row shows, found by the keys: the very ones a
/// walk of the whole row finds, over every stretch — a film's conte asks its
/// sound rows a cut at a time (card
/// a-cut-hand-still-walks-every-cut-of-a-long-film).
void main() {
  SplayTreeMap<int, TimelineExposure> rowOf(Map<int, int> lengths) =>
      SplayTreeMap.of({
        for (final MapEntry(key: start, value: length) in lengths.entries)
          start: TimelineExposure.drawing(FrameId('f$start'), length: length),
      });

  List<int> over(Map<int, int> lengths, int start, int endExclusive) => [
    for (final block in drawingBlocksOver(
      rowOf(lengths),
      start: start,
      endExclusive: endExclusive,
    ))
      block.startIndex,
  ];

  test('a block held into the stretch, the ones that start in it, and not '
      'one that starts where it ends or ended where it starts', () {
    const row = {0: 4, 6: 6, 12: 3, 20: 4};
    expect(over(row, 8, 20), [6, 12]);
    expect(over(row, 4, 6), <int>[], reason: 'the hole between two');
    expect(over(row, 4, 7), [6]);
    expect(over(row, 0, 100), [0, 6, 12, 20]);
    expect(over(row, 24, 100), <int>[]);
    expect(over(const {}, 0, 10), <int>[]);
  });

  test('over any stretch of any row, what a walk of the row finds', () {
    final random = math.Random(1224);
    for (var turn = 0; turn < 200; turn += 1) {
      final lengths = <int, int>{};
      var at = random.nextInt(4);
      for (var block = random.nextInt(8); block > 0; block -= 1) {
        final length = 1 + random.nextInt(5);
        lengths[at] = length;
        at += length + random.nextInt(4);
      }
      final start = random.nextInt(at + 4);
      final end = start + 1 + random.nextInt(12);
      expect(
        over(lengths, start, end),
        [
          for (final MapEntry(key: head, value: length) in lengths.entries)
            if (head < end && head + length > start) head,
        ],
        reason: '$lengths over $start–$end',
      );
    }
  });
}
