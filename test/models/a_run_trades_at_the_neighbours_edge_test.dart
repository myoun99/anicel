import 'package:anicel/src/models/block_run_move.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-30 (card a-block-trades-places-by-a-rule-the-hand-expects,
/// Q1 → b): 「드래그는 커서랑 떨어지는게 싫었던건데, 절반은 그걸 애매하게
/// 지킬뿐이라 솔직히 떨어질거면 확실히 떨어지되 직관성을 최대한 살리는게
/// 좋아보여. 경계넘으면 방식으로.」 — a run trades places with a neighbour the
/// moment the cursor crosses that neighbour's edge, whichever frame of the
/// run the hand took.
///
/// ↩️T14 (2026-08-14) had it trade once the run reached the seat it would
/// sit in. ⚠️One rule for the frame rows, the cuts, the conte's line and the
/// ruler's markers.
void main() {
  /// The blocks of a row as `(start, length)`, as the slots the rule reads.
  List<BlockMoveSlot> slotsAt(List<(int, int)> blocks) {
    final gaps = leadingGapsOf(
      starts: [for (final (start, _) in blocks) start],
      lengths: [for (final (_, length) in blocks) length],
    );
    return [
      for (final (index, (_, length)) in blocks.indexed)
        (leadingGap: gaps[index], length: length),
    ];
  }

  /// Where each block of [blocks] starts, [run] of them dragged [delta] by a
  /// hand down on [heldAt] — none where it is null.
  List<int> starts(
    List<(int, int)> blocks,
    int run,
    int delta, {
    int? heldAt,
    int? end,
  }) {
    final layout = planBlockRunMove(
      slots: slotsAt(blocks),
      runStart: run,
      runEnd: run,
      frameDelta: delta,
      heldAt: heldAt,
      axisEndExclusive: end,
    );
    return [
      for (var index = 0; index < blocks.length; index += 1)
        layout.startOf(index),
    ];
  }

  group('🎯the moment the cursor is over the neighbour', () {
    // The user's own pair: one frame beside ten.
    const short = [(0, 1), (1, 10)];
    const long = [(0, 10), (10, 1)];

    test('one frame passes ten in one', () {
      expect(starts(short, 0, 1, heldAt: 0), [10, 0]);
      expect(
        starts(short, 0, 10, heldAt: 0),
        [10, 0],
        reason: 'and is under the hand again once that has gone as far',
      );
      expect(starts(short, 0, 11, heldAt: 0), [11, 1]);
    });

    test('ten pass one by the hand\'s own way to it, however near it took '
        'them', () {
      expect(starts(long, 0, 1, heldAt: 9, end: 11), [1, 0]);
      expect(starts(long, 0, 5, heldAt: 4, end: 11), [0, 10]);
      expect(starts(long, 0, 6, heldAt: 4, end: 11), [1, 0]);
      expect(starts(long, 0, 9, heldAt: 0, end: 11), [0, 10]);
      expect(starts(long, 0, 10, heldAt: 0, end: 11), [1, 0]);
    });

    test('leftward it is the neighbour\'s last frame', () {
      expect(starts(long, 1, -1, heldAt: 10), [1, 0]);
      expect(starts(short, 1, -1, heldAt: 1), [10, 0]);
      expect(starts(short, 1, -3, heldAt: 4), [0, 1]);
      expect(starts(short, 1, -4, heldAt: 4), [10, 0]);
    });

    test('a neighbour jumped over is passed as surely as one gone over', () {
      const row = [(0, 3), (3, 1), (4, 1), (5, 4)];
      expect(starts(row, 0, 2, heldAt: 2), [2, 0, 1, 5]);
      expect(starts(row, 0, 3, heldAt: 2), [6, 0, 1, 2]);
      expect(starts(row, 3, -4, heldAt: 5), [4, 7, 8, 0]);
      expect(starts(row, 3, -2, heldAt: 5), [0, 7, 8, 3]);
    });
  });

  test('the empty frames before a neighbour are gone through first, and the '
      'run waits against it for the hand', () {
    const row = [(0, 2), (4, 3)];
    expect(starts(row, 0, 1, heldAt: 0), [1, 4]);
    expect(starts(row, 0, 2, heldAt: 0), [2, 4]);
    expect(starts(row, 0, 3, heldAt: 0), [2, 4], reason: 'against it');
    expect(starts(row, 0, 4, heldAt: 0), [4, 1], reason: 'the hand is on 4');
  });

  test('held by an empty frame past the run, it still goes through the '
      'frames before the neighbour first', () {
    // A band of 0..5 with a block on its first two frames.
    const row = [(0, 2), (6, 3)];
    expect(starts(row, 0, 1, heldAt: 5), [1, 6]);
    expect(starts(row, 0, 4, heldAt: 5), [4, 6]);
    expect(starts(row, 0, 5, heldAt: 5), [5, 2]);
  });

  test('the neighbour stands where the run was, never before it', () {
    const row = [(18, 1), (19, 10), (29, 2)];
    expect(starts(row, 0, 1, heldAt: 18), [28, 18, 29]);
    expect(starts(row, 1, -1, heldAt: 19), [28, 18, 29]);
  });

  test('past the end of the axis it stands on the last seat', () {
    const row = [(0, 2), (2, 3)];
    expect(starts(row, 0, 40, heldAt: 1, end: 5), [3, 0]);
  });

  group('with no hand on it', () {
    test('it goes what it is asked and no further, and stops short where it '
        'cannot stand there', () {
      const row = [(0, 1), (1, 10)];
      expect(starts(row, 0, 1), [0, 1]);
      expect(starts(row, 0, 9), [0, 1]);
      expect(starts(row, 0, 10), [10, 0]);
      expect(starts(row, 1, -1), [10, 0]);
    });

    test('it passes a neighbour that stands in its way and none beside it', () {
      const row = [(0, 1), (21, 10)];
      expect(starts(row, 0, 20), [20, 21]);
      expect(starts(row, 0, 21), [21, 11]);
    });
  });

  /// Every row of three blocks 1–3 long with up to 2 empty frames before
  /// each, with every run of them.
  Iterable<(List<BlockMoveSlot>, int, int)> rows() sync* {
    for (var at = 0; at < 729; at += 1) {
      int digit(int place) => at ~/ [1, 3, 9, 27, 81, 243][place] % 3;
      final slots = [
        for (var block = 0; block < 3; block += 1)
          (leadingGap: digit(block), length: digit(block + 3) + 1),
      ];
      for (var run = 0; run < 3; run += 1) {
        for (var last = run; last < 3; last += 1) {
          yield (slots, run, last);
        }
      }
    }
  }

  /// What is wrong with [layout] as a move of [run]..[last] by [delta]: two
  /// blocks over one frame, or a block that neither moves nor was passed
  /// away from its place.
  String? faultOf(
    BlockRunMoveLayout layout,
    List<BlockMoveSlot> slots,
    int run,
    int last,
  ) {
    if (layout.leadingGaps.any((gap) => gap < 0)) {
      return 'over one another';
    }
    final from = slotStartsOf(slots);
    final went = layout.startOf(run) - from[run];
    final before = layout.order.indexOf(run);
    final span = from[last] + slots[last].length - from[run];
    for (var block = 0; block < slots.length; block += 1) {
      if (block >= run && block <= last) {
        if (layout.startOf(block) - from[block] != went) {
          return 'the run came apart';
        }
        continue;
      }
      final wasBefore = block < run;
      final isBefore = layout.order.indexOf(block) < before;
      if (wasBefore == isBefore && layout.startOf(block) != from[block]) {
        return 'block $block was pushed';
      }
      final passed = wasBefore != isBefore;
      final (low, high) = (from[run], from[run] + span);
      if (passed &&
          layout.startOf(block) != from[block] &&
          (layout.startOf(block) < low && !wasBefore ||
              layout.startOf(block) + slots[block].length > high &&
                  wasBefore)) {
        return 'block $block went past where the run was';
      }
    }
    return null;
  }

  test('🚨on every row of three, by every run, from every frame of it: the '
      'blocks it is over are the ones it passed, nothing else is moved', () {
    final faults = <String>[];
    for (final (slots, run, last) in rows()) {
      final from = slotStartsOf(slots);
      final end = from[last] + slots[last].length;
      for (var held = from[run]; held < end; held += 1) {
        for (var delta = -9; delta <= 9; delta += 1) {
          final layout = planBlockRunMove(
            slots: slots,
            runStart: run,
            runEnd: last,
            frameDelta: delta,
            heldAt: held,
          );
          final cursor = held + delta;
          final passed = [
            for (var block = 0; block < 3; block += 1)
              if (block > last && cursor >= from[block] ||
                  block < run && cursor < from[block] + slots[block].length)
                block,
          ];
          final traded = [
            for (var block = 0; block < 3; block += 1)
              if (block > last &&
                      layout.startOf(block) < layout.startOf(run) ||
                  block < run && layout.startOf(block) > layout.startOf(run))
                block,
          ];
          final fault = '$passed' == '$traded'
              ? faultOf(layout, slots, run, last)
              : 'over $passed, passed $traded';
          if (fault != null) {
            faults.add('$slots run $run..$last held $held by $delta: $fault');
          }
          // The row beside it, asked to go as far, lands the same.
          final beside = planBlockRunMove(
            slots: slots,
            runStart: run,
            runEnd: last,
            frameDelta: layout.startOf(run) - from[run],
          );
          if ('${beside.starts}${beside.order}' !=
              '${layout.starts}${layout.order}') {
            faults.add('$slots run $run..$last held $held by $delta: the row '
                'beside it lands elsewhere');
          }
        }
      }
    }
    expect(faults.take(5), isEmpty, reason: '${faults.length} in all');
  });

  test('🚨asked with no hand, it goes no further than it is asked', () {
    final faults = <String>[];
    for (final (slots, run, last) in rows()) {
      final from = slotStartsOf(slots);
      for (var delta = -9; delta <= 9; delta += 1) {
        final layout = planBlockRunMove(
          slots: slots,
          runStart: run,
          runEnd: last,
          frameDelta: delta,
        );
        final went = layout.startOf(run) - from[run];
        final fault = went * delta < 0 || went.abs() > delta.abs()
            ? 'went $went'
            : faultOf(layout, slots, run, last);
        if (fault != null) {
          faults.add('$slots run $run..$last by $delta: $fault');
        }
      }
    }
    expect(faults.take(5), isEmpty, reason: '${faults.length} in all');
  });
}
