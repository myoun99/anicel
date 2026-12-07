import 'dart:collection';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/block_row_swap.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_bank_lanes.dart';
import 'package:anicel/src/models/conte_track_lines.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawing_block_move.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-73-cross-cut-sweep ② (유저 2026-12-01: 「다른컷간 블록 선택범위작동하게
/// … 진짜 일반 어태치행이랑 가까워지도록 … 싹 다」) — a track's conte group
/// read as ONE cut's: each seat's layers laid end to end are one row, and
/// what a verb does to it is laid back into the cuts.
const _track = TrackId('lines');

Layer _row(
  String cut,
  String name,
  Map<int, int> blocks, {
  AttachedPlacement? placement,
}) => Layer(
  id: LayerId('$cut-$name'),
  name: name,
  kind: LayerKind.storyboard,
  attachedToLayerId: placement == null ? null : LayerId('$cut-conte'),
  attachedPlacement: placement ?? AttachedPlacement.below,
  attachedMode: AttachedMode.free,
  frames: [
    for (final start in blocks.keys)
      Frame(id: FrameId('$cut-$name-$start'), duration: 1),
  ],
  timeline: SplayTreeMap.of({
    for (final MapEntry(key: start, value: length) in blocks.entries)
      start: TimelineExposure.drawing(
        FrameId('$cut-$name-$start'),
        length: length,
      ),
  }),
);

Cut _cut(String id, int duration, {Map<int, int>? conte, Map<int, int>? over,
    Map<int, int>? under}) => Cut(
  id: CutId(id),
  name: id,
  duration: duration,
  canvasSize: const CanvasSize(width: 64, height: 36),
  layers: [
    if (under != null) _row(id, 'under', under, placement: AttachedPlacement.below),
    _row(id, 'conte', conte ?? {0: duration}),
    if (over != null) _row(id, 'over', over, placement: AttachedPlacement.above),
  ],
);

/// The cels [row] shows, by where they start.
Map<int, String> _cels(Layer row) => {
  for (final MapEntry(:key, :value) in row.timeline.entries)
    key: value.frameId!.spelling,
};

ConteTrackLines _lines(List<Cut> cuts) => ConteTrackLines.of(_track, [
  for (final cut in cuts) (cut: cut, length: cut.duration),
]);

DrawingBlockMovePlan? _slide(Layer row, int start, int end, int delta) =>
    planDrawingRangeMove(
      source: row,
      target: row,
      rangeStartIndex: start,
      rangeEndIndexExclusive: end,
      frameDelta: delta,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingPushesThem(),
    );

void main() {
  test('one cut\'s lines are its rows, frame for frame', () {
    final cut = _cut('a', 10, conte: {0: 5, 5: 5}, over: {0: 4, 6: 2});
    final lines = _lines([cut]);

    final over = lines.rowAt(1)!;
    expect(over.id, trackConteRowId(_track, seat: 1));
    expect(_cels(over), {0: 'a-over-0', 6: 'a-over-6'});
    expect(_cels(lines.rowAt(0)!), {0: 'a-conte-0', 5: 'a-conte-5'});
    expect(lines.rowAt(-1), isNull, reason: 'no cut holds a row there');

    final slid = _slide(over, 0, 4, 1)!;
    final laid = lines.laidBack({1: slid.sourceAfter})!;
    expect(laid.crossings, isEmpty);
    expect(laid.rows.single.before.id, const LayerId('a-over'));
    expect(_cels(laid.rows.single.after), {1: 'a-over-0', 6: 'a-over-6'});
  });

  test('🎯a free row\'s block slid past its cut\'s end goes on into the next '
      'cut\'s row at that seat, its cel with it', () {
    final a = _cut('a', 10, over: {0: 4});
    final b = _cut('b', 10, over: {5: 3});
    final lines = _lines([a, b]);
    final over = lines.rowAt(1)!;
    expect(_cels(over), {0: 'a-over-0', 15: 'b-over-5'});

    final laid = lines.laidBack({1: _slide(over, 0, 4, 11)!.sourceAfter})!;

    final rows = {for (final row in laid.rows) row.after.id: row.after};
    expect(_cels(rows[const LayerId('a-over')]!), isEmpty);
    expect(_cels(rows[const LayerId('b-over')]!), {
      1: 'a-over-0',
      5: 'b-over-5',
    });
    expect(
      rows[const LayerId('b-over')]!.frames.map((frame) => frame.id.value),
      ['b-over-5', 'a-over-0'],
    );
    expect(rows[const LayerId('a-over')]!.frames, isEmpty);
    expect(laid.crossings, [
      (
        from: const CutId('a'),
        fromRow: const LayerId('a-over'),
        to: const CutId('b'),
        toRow: const LayerId('b-over'),
        cel: const FrameId('a-over-0'),
      ),
    ]);
  });

  test('a cut an O.L arrives into shows its rows from where its conte begins',
      () {
    final a = _cut('a', 10, over: {0: 4});
    final b = _cut('b', 10, conte: {3: 10}, over: {3: 2});
    final lines = _lines([a, b]);
    expect(lines.lineFrameOf(const CutId('b'), 3), 10);
    expect(lines.cutFrameAt(12), (cutId: const CutId('b'), own: 5));
    expect(_cels(lines.rowAt(1)!), {0: 'a-over-0', 10: 'b-over-3'});
  });

  test('a block a cut does not show stays where it is — the last cut\'s '
      'past its end is on the line', () {
    final a = _cut('a', 10, over: {0: 2, 12: 2});
    final b = _cut('b', 10, over: {14: 2});
    final lines = _lines([a, b]);
    expect(
      _cels(lines.rowAt(1)!),
      {0: 'a-over-0', 24: 'b-over-14'},
      reason: 'cut a\'s block past its end is under cut b',
    );

    final laid = lines.laidBack({1: _slide(lines.rowAt(1)!, 0, 2, 1)!
        .sourceAfter})!;
    expect(_cels(laid.rows.single.after), {1: 'a-over-0', 12: 'a-over-12'});
  });

  test('🎯a block carried onto another seat in another cut lands on that '
      'cut\'s row there, and what it lands on goes back', () {
    final a = _cut('a', 10, over: {0: 4}, under: {0: 10});
    final b = _cut('b', 10, over: {6: 4}, under: {2: 3});
    final lines = _lines([a, b]);
    final plan = planDrawingRangeMove(
      source: lines.rowAt(1)!,
      target: lines.rowAt(-1)!,
      rangeStartIndex: 0,
      rangeEndIndexExclusive: 4,
      frameDelta: 12,
      sourceBank: CelBankLanes.unshared,
      landing: const LandingSwapsThem(CelBankLanes.unshared),
    )!;
    final laid = lines.laidBack({
      1: plan.sourceAfter,
      -1: plan.targetAfter!,
    })!;
    final rows = {for (final row in laid.rows) row.after.id: row.after};
    expect(_cels(rows[const LayerId('b-under')]!), {2: 'a-over-0'});
    expect(_cels(rows[const LayerId('a-over')]!), isEmpty);
    expect(
      laid.crossings.map((crossing) => (crossing.toRow, crossing.cel)),
      containsAll([
        (const LayerId('b-under'), const FrameId('a-over-0')),
        (const LayerId('b-over'), const FrameId('b-under-2')),
      ]),
    );
  });

  test('a cel that would show from two cuts is no edit', () {
    final a = _cut('a', 10, over: {0: 4, 5: 2});
    final b = _cut('b', 10, over: {0: 2});
    final lines = _lines([a, b]);
    final twice = lines.rowAt(1)!.copyWith(
      timeline: {
        0: const TimelineExposure.drawing(FrameId('a-over-0'), length: 4),
        12: const TimelineExposure.drawing(FrameId('a-over-0'), length: 2),
      },
    );
    expect(lines.laidBack({1: twice}), isNull);
  });

  test('a block laid on a row that shows its conte\'s blocks is no edit', () {
    final a = _cut('a', 10, over: {0: 4});
    final b = _cut('b', 10, over: {});
    final synced = b.copyWith(
      layers: [
        for (final layer in b.layers)
          if (layer.id == const LayerId('b-over'))
            layer.copyWith(attachedMode: AttachedMode.synced)
          else
            layer,
      ],
    );
    final lines = _lines([a, synced]);
    expect(
      lines.laidBack({1: _slide(lines.rowAt(1)!, 0, 4, 11)!.sourceAfter}),
      isNull,
    );
    expect(
      lines.laidBack({1: _slide(lines.rowAt(1)!, 0, 4, 1)!.sourceAfter}),
      isNotNull,
      reason: '⛔전제: in its own cut it moves',
    );
  });

  test('two cuts naming two cels alike are no one row', () {
    final a = _cut('a', 10, over: {0: 4});
    final b = _cut('b', 10, over: {5: 2});
    final named = b.copyWith(
      layers: [
        for (final layer in b.layers)
          if (layer.id == const LayerId('b-over'))
            layer.copyWith(
              frames: [
                ...layer.frames,
                Frame(
                  id: const FrameId('a-over-0'),
                  duration: 1,
                ),
              ],
            )
          else
            layer,
      ],
    );
    expect(_lines([a, named]).rowAt(1), isNull);
  });

  test('🚨F-650-Q1: a block of the cut a run joins that stands across where '
      'the run lands is cut there, and its tail goes on with the room', () {
    final a = _cut('a', 10, conte: {0: 4, 4: 6}, over: {0: 4, 4: 6});
    final b = _cut('b', 10, conte: {0: 5, 5: 5}, over: {0: 7, 7: 3});
    final laid = _lines([a, b]).carried(
      {
        1: [
          (from: const CutId('a'), own: 0, to: const CutId('b'), ownThere: 5),
        ],
      },
      room: (cutId: const CutId('b'), at: 5, length: 4),
    );

    expect(laid, isNotNull, reason: '⛔not refused for landing on the block');
    final over = laid!.rows
        .firstWhere((row) => row.after.id == const LayerId('b-over'))
        .after;
    expect(
      {
        for (final MapEntry(:key, :value) in over.timeline.entries)
          key: '${value.frameId?.spelling}/${value.length}',
      },
      {0: 'b-over-0/5', 5: 'a-over-0/4', 9: 'b-over-0/2', 11: 'b-over-7/3'},
      reason: 'its head stays over the panel it stood on; the carried block '
          'lands where the room opens',
    );
  });
}
