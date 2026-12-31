import 'dart:collection';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/block_row_swap.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_bank_lanes.dart';
import 'package:anicel/src/models/conte_line_move.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_block_move.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-73-cross-cut-sweep ② Q1 (유저 2026-12-02 → a): 「블록이 옮겨 가고 컷
/// 길이가 따라간다」 — a track's conte is one row for a move: the rule every
/// row's blocks move by, its cut boundaries riding the panels.
Layer _conte(String cut, List<int> lengths, {int from = 0}) {
  final timeline = SplayTreeMap<int, TimelineExposure>();
  var at = from;
  for (final (index, length) in lengths.indexed) {
    timeline[at] = TimelineExposure.drawing(
      FrameId('$cut-p$index'),
      length: length,
    );
    at += length;
  }
  return Layer(
    id: LayerId('$cut-conte'),
    name: 'conte',
    kind: LayerKind.storyboard,
    frames: [
      for (var index = 0; index < lengths.length; index += 1)
        Frame(id: FrameId('$cut-p$index'), duration: 1),
    ],
    timeline: timeline,
  );
}

/// The cels [row] shows, in order, with their lengths.
List<(String, int)> _panels(Layer row) => [
  for (final entry in row.timeline.entries)
    (entry.value.frameId!.spelling, entry.value.length!),
];

void main() {
  final a = (cutId: const CutId('a'), row: _conte('a', [5, 5, 5]));
  final b = (cutId: const CutId('b'), row: _conte('b', [5, 5]));

  ConteLineMovePlan? move(
    List<ConteLinePiece> band,
    int delta, {
    List<ConteLineCut>? line,
    int? heldAt,
  }) => planConteLineMove(
    line: line ?? [a, b],
    band: band,
    frameDelta: delta,
    heldAt: heldAt,
  );

  const firstOfA = (cutId: CutId('a'), start: 0, endExclusive: 5);
  const firstOfB = (cutId: CutId('b'), start: 0, endExclusive: 5);

  test('inside one cut it is the move that cut\'s row alone makes — up to '
      'the seat at the cut\'s end, which the next test pushes past', () {
    for (final delta in [-9, -6, -5, -4, -1, 1, 4, 5]) {
      final alone = planDrawingRangeMove(
        source: a.row,
        target: a.row,
        rangeStartIndex: 5,
        rangeEndIndexExclusive: 10,
        frameDelta: delta,
        sourceBank: CelBankLanes.unshared,
        landing: const LandingPushesThem(),
        conte: (start: 0, endExclusive: 15),
      );
      final line = move([
        (cutId: const CutId('a'), start: 5, endExclusive: 10),
      ], delta);
      expect(
        line?.rows[const CutId('a')]?.timeline,
        alone?.sourceAfter.timeline,
        reason: 'delta $delta',
      );
      expect(line?.lengths ?? const {}, isEmpty, reason: 'delta $delta');
    }
  });

  test('🎯on to the seat after the cut\'s last panel it stays in the cut; '
      'pushed a frame past it, it joins the next — the cuts\' lengths '
      'following', () {
    final stays = move([firstOfA], 10)!;
    expect(_panels(stays.rows[const CutId('a')]!), [
      ('a-p1', 5),
      ('a-p2', 5),
      ('a-p0', 5),
    ]);
    expect(stays.lengths, isEmpty);
    expect(stays.crossings, isEmpty);

    final joins = move([firstOfA], 11)!;
    expect(_panels(joins.rows[const CutId('a')]!), [
      ('a-p1', 5),
      ('a-p2', 5),
    ]);
    expect(_panels(joins.rows[const CutId('b')]!), [
      ('a-p0', 5),
      ('b-p0', 5),
      ('b-p1', 5),
    ]);
    expect(joins.lengths, {const CutId('a'): 10, const CutId('b'): 15});
    expect(joins.crossings, [
      (
        from: const CutId('a'),
        fromRow: const LayerId('a-conte'),
        to: const CutId('b'),
        toRow: const LayerId('b-conte'),
        cel: const FrameId('a-p0'),
      ),
    ]);
    expect(joins.landed, (cutId: const CutId('b'), start: 0, endExclusive: 5));
    expect(
      joins.rows[const CutId('b')]!.frames.map((frame) => frame.id.value),
      containsAll(['a-p0', 'b-p0', 'b-p1']),
    );
    expect(
      joins.rows[const CutId('a')]!.frames.map((frame) => frame.id.value),
      isNot(contains('a-p0')),
    );
  });

  group('🎯by a hand on it', () {
    /// Each cut's panels once the first of a's (0..4 of the line) is dragged
    /// by its last frame, 4, on to the line's frame [cursor].
    (List<String>, List<String>) draggedTo(int cursor) {
      final plan = move([firstOfA], cursor - 4, heldAt: 4);
      return (
        [
          for (final (cel, _) in _panels(
            plan?.rows[const CutId('a')] ?? a.row,
          ))
            cel,
        ],
        [
          for (final (cel, _) in _panels(
            plan?.rows[const CutId('b')] ?? b.row,
          ))
            cel,
        ],
      );
    }

    test('it trades places with the panel it is over', () {
      const second = (['a-p1', 'a-p0', 'a-p2'], ['b-p0', 'b-p1']);
      expect(
        [for (final at in [5, 7, 9]) '${draggedTo(at)}'],
        List.filled(3, '$second'),
      );
    });

    test('over a cut\'s last panel, the near half is the end of that cut and '
        'the far half the head of the next', () {
      const end = (['a-p1', 'a-p2', 'a-p0'], ['b-p0', 'b-p1']);
      const head = (['a-p1', 'a-p2'], ['a-p0', 'b-p0', 'b-p1']);
      expect(
        ['${draggedTo(10)}', '${draggedTo(12)}'],
        ['$end', '$end'],
      );
      expect(
        ['${draggedTo(13)}', '${draggedTo(14)}'],
        ['$head', '$head'],
      );
    });

    test('and back over a cut\'s first, the near half is the head of that '
        'cut and the far half the end of the one before', () {
      (List<String>, int) lastTo(int cursor) {
        // b's second panel, 20..24 of the line, by its first frame.
        final plan = move(
          [(cutId: const CutId('b'), start: 5, endExclusive: 10)],
          cursor - 20,
          heldAt: 20,
        )!;
        return ([plan.landed.cutId.value], plan.landed.start);
      }

      expect('${lastTo(19)}${lastTo(17)}', '([b], 0)([b], 0)');
      expect('${lastTo(16)}${lastTo(15)}', '([a], 15)([a], 15)');
    });

    test('over none yet, a frame on from a cut\'s end is into the next', () {
      final plan = move(
        [(cutId: const CutId('a'), start: 10, endExclusive: 15)],
        1,
        heldAt: 11,
      )!;
      expect(plan.landed, (
        cutId: const CutId('b'),
        start: 0,
        endExclusive: 5,
      ));
    });
  });

  test('past the next cut\'s first panel it stands between its panels', () {
    final plan = move([firstOfA], 15)!;
    expect(_panels(plan.rows[const CutId('b')]!), [
      ('b-p0', 5),
      ('a-p0', 5),
      ('b-p1', 5),
    ]);
    expect(plan.landed, (cutId: const CutId('b'), start: 5, endExclusive: 10));
  });

  test('leftward the same sentence: a cut\'s first panel pushed a frame '
      'back joins the cut before it', () {
    final plan = move([firstOfB], -1)!;
    expect(_panels(plan.rows[const CutId('a')]!).last, ('b-p0', 5));
    expect(_panels(plan.rows[const CutId('b')]!), [('b-p1', 5)]);
    expect(plan.lengths, {const CutId('a'): 20, const CutId('b'): 5});
    expect(plan.landed, (cutId: const CutId('a'), start: 15, endExclusive: 20));
  });

  test('a band over two cuts\' panels joins them in one cut', () {
    final plan = move([
      (cutId: const CutId('a'), start: 10, endExclusive: 15),
      firstOfB,
    ], 1)!;
    expect(_panels(plan.rows[const CutId('a')]!), [
      ('a-p0', 5),
      ('a-p1', 5),
    ]);
    expect(_panels(plan.rows[const CutId('b')]!), [
      ('a-p2', 5),
      ('b-p0', 5),
      ('b-p1', 5),
    ]);
    expect(plan.lengths, {const CutId('a'): 10, const CutId('b'): 15});
  });

  test('a move that would leave a cut no panel is none', () {
    final lone = (cutId: const CutId('b'), row: _conte('b', [5]));
    expect(move([firstOfB], -1, line: [a, lone]), isNull);
    expect(move([firstOfB], -6, line: [a, lone]), isNull);
  });

  test('a cel something else in its cut still shows does not cross — '
      'asked with the lane its row is left', () {
    Map<int, TimelineExposure>? asked;
    final plan = planConteLineMove(
      line: [a, b],
      band: [firstOfA],
      frameDelta: 11,
      crossingRefused: (cut, cel, laneAfter) {
        asked = laneAfter;
        return cut == const CutId('a') && cel == const FrameId('a-p0');
      },
    );
    expect(plan, isNull);
    expect(asked?.values.map((entry) => entry.frameId?.value), [
      'a-p1',
      'a-p2',
    ]);
  });

  test('a cut the O.L arrives into keeps its panels after the のりしろ', () {
    final arriving = (cutId: const CutId('b'), row: _conte('b', [5, 5], from: 3));
    final plan = move([firstOfA], 11, line: [a, arriving])!;
    expect(
      plan.rows[const CutId('b')]!.timeline.keys.toList(),
      [3, 8, 13],
    );
    expect(plan.landed, (cutId: const CutId('b'), start: 3, endExclusive: 8));
  });

  group('the rows riding the conte', () {
    Layer rider(String cut, Map<String, String> links) => Layer(
      id: LayerId('$cut-over'),
      name: 'over',
      kind: LayerKind.storyboard,
      attachedToLayerId: LayerId('$cut-conte'),
      attachedPlacement: AttachedPlacement.above,
      attachedMode: AttachedMode.synced,
      frames: [
        for (final cel in links.values)
          Frame(id: FrameId(cel), duration: 1),
      ],
      timeline: const {},
      baseFrameLinks: {
        for (final MapEntry(:key, :value) in links.entries)
          FrameId(key): FrameId(value),
      },
    );

    Cut cut(String id, Layer conte, [Layer? over]) => Cut(
      id: CutId(id),
      name: id,
      duration: 10,
      canvasSize: const CanvasSize(width: 64, height: 36),
      layers: [conte, ?over],
    );

    const crossing = (
      from: CutId('a'),
      fromRow: LayerId('a-conte'),
      to: CutId('b'),
      toRow: LayerId('b-conte'),
      cel: FrameId('a-p0'),
    );

    test('🎯a synced row\'s cel goes with its panel, to the row at its seat '
        'in the cut the panel joins', () {
      final carried = conteRidersCarried({
        const CutId('a'): cut('a', a.row, rider('a', {'a-p0': 'a-o0'})),
        const CutId('b'): cut('b', b.row, rider('b', {'b-p0': 'b-o0'})),
      }, [crossing])!;
      expect(carried.crossings, [
        (
          from: const CutId('a'),
          fromRow: const LayerId('a-over'),
          to: const CutId('b'),
          toRow: const LayerId('b-over'),
          cel: const FrameId('a-o0'),
        ),
      ]);
      final source = carried.rows[const LayerId('a-over')]!;
      final target = carried.rows[const LayerId('b-over')]!;
      expect(source.baseFrameLinks, isEmpty);
      expect(source.frames, isEmpty);
      expect(target.baseFrameLinks, {
        const FrameId('b-p0'): const FrameId('b-o0'),
        const FrameId('a-p0'): const FrameId('a-o0'),
      });
      expect(target.frames.map((frame) => frame.id.value), ['b-o0', 'a-o0']);
    });

    test('🗣️Q2: a cut with no such row takes no panel that has one', () {
      expect(
        conteRidersCarried({
          const CutId('a'): cut('a', a.row, rider('a', {'a-p0': 'a-o0'})),
          const CutId('b'): cut('b', b.row),
        }, [crossing]),
        isNull,
      );
    });

    test('a panel with nothing on the row takes nothing over', () {
      final carried = conteRidersCarried({
        const CutId('a'): cut('a', a.row, rider('a', {'a-p1': 'a-o1'})),
        const CutId('b'): cut('b', b.row),
      }, [crossing])!;
      expect(carried.crossings, isEmpty);
      expect(carried.rows, isEmpty);
    });
  });
}
