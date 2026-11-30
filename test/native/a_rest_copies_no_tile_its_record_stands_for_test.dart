import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/a_landing_made_again.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 — a tile whose
/// landing said how it is made (`LandsAgain`) has no copy taken at rest:
/// its record is its copy (`EngineTileLedger.copyHereABatch`). Lost with its
/// device, it is made again with every lost tile of its landing at once; one
/// in every `EngineTileLedger.copyEvery` laid one over another is copied
/// all the same, and the chain is cut there; a full pool still moves its
/// bytes here before it gives its slot back.
///
/// On engines and ledgers of the test's own — the one that goes, and the
/// one a landing is made again on.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;
  late GpuEngine nextEngine;
  late EngineTileLedger next;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
    nextEngine = GpuEngine.onFirstAdapter();
    next = EngineTileLedger(nextEngine);
  });
  // ⚠️The ledgers' pools are not freed with their test: a tile collected
  // after it lets its slot go there (the ledger's finalizer), in a later
  // test.
  tearDown(() {
    engine.close();
    nextEngine.close();
  });

  test('🚨a rest copies no tile whose landing said how it is made: its '
      'record is its copy, and it is made again', () async {
    final adds = LandingThatAdds(2, () => next);
    final tile = landedOn(ledger, [null], 2, again: adds).single;

    expect(await ledger.copyHereABatch(), isFalse, reason: 'none asked');
    expect(tile.isOnlyOnEngine, isTrue);
    expect(ledger.madeBy(tile), same(adds));
    engine.debugLose();

    expect(tile.pixels, everyElement(2));
    expect(adds.asked, hasLength(1));
  });

  // Q4's 「획 하나를 한 번에 다시 그리도록 되살리기를 고칩니다」.
  test('🚨read, a lost tile is made again with every lost tile of its '
      'landing at once — each keeping its bytes here, made no more', () {
    final adds = LandingThatAdds(2, () => next);
    final [first, second, third] = landedOn(
      ledger,
      [null, null, null],
      2,
      again: adds,
    );

    engine.debugLose();
    expect(second.pixels, everyElement(2));

    final [read, ...along] = adds.asked.single;
    expect(read.column, 1);
    expect([for (final one in along) one.column], [0, 2]);
    expect(
      [for (final tile in [first, third]) tile.isOnlyOnEngine],
      [false, false],
      reason: 'their bytes are here',
    );
    expect([ledger.madeBy(first), ledger.madeBy(third)], [null, null]);
    expect(first.pixels, everyElement(2));
    expect(third.pixels, everyElement(2));
    expect(adds.asked, hasLength(1), reason: 'made once, all three');
  });

  // Q4's 「같은 자리에 여러 번 겹쳐 그리면 몇 번째마다 한 번만 사본을 떠 사슬을
  // 끊습니다」.
  test('🚨but one in every ${EngineTileLedger.copyEvery} laid one over '
      'another a rest copies — and what is laid over it after stands on '
      'its bytes here', () async {
    const every = EngineTileLedger.copyEvery;
    final adds = [
      for (var at = 0; at <= every; at += 1) LandingThatAdds(1, () => next),
    ];
    final chain = <BitmapTile>[];
    for (final (at, one) in adds.indexed) {
      chain.add(
        landedOn(ledger, [chain.lastOrNull], at + 1, again: one).single,
      );
    }
    expect(
      [for (final tile in chain) ledger.recordsDeep(tile)],
      [for (var deep = 1; deep <= every + 1; deep += 1) deep],
    );

    await ledger.copyHereABatch();

    expect(
      [for (final tile in chain) tile.isOnlyOnEngine],
      [for (var deep = 1; deep <= every + 1; deep += 1) deep != every],
      reason: 'the one at $every copied, alone',
    );
    expect(ledger.madeBy(chain[every - 1]), isNull);
    final over = landedOn(ledger, [
      chain[every - 1],
    ], every + 1, again: LandingThatAdds(1, () => next)).single;
    expect(ledger.recordsDeep(over), 1);
    engine.debugLose();

    expect(over.pixels, everyElement(every + 1));
    expect(chain.last.pixels, everyElement(every + 1));
    expect(adds[every - 1].asked, isEmpty, reason: 'its copy came');
    expect(chain[every - 2].pixels, everyElement(every - 1));
    expect(
      [for (final one in adds.take(every - 1)) one.asked.length],
      everyElement(1),
      reason: 'each under the copy made again once, as it was read',
    );
  });

  // ⛔Not a rest's (Q4): a slot given back has its bytes here first.
  test('🚨a full pool moves here the bytes of a tile whose landing said how '
      'it is made all the same — not made again — and its slot goes', () {
    // Over none: no tile whose bytes are here has a slot to let go first;
    // made again it would read 2.
    final adds = LandingThatAdds(2, () => next);
    final first = landedOn(ledger, [null], 9, again: adds).single;
    final page = ledger.pool.bytes;
    ledger.debugKeepToOsBudget(0);
    final source = aTileOfItsOwn();
    final theirs = [
      for (var tile = 1; tile < page ~/ gpuTileBytes; tile++)
        ledger.debugOnEngine(source),
    ];

    ledger.held(
      (hold) => hold.slotsOf(EngineTileLedger.landedCel, [aTileOfItsOwn()]),
    );

    expect(ledger.pool.bytes, page, reason: '⛔premise: no page past it');
    expect(ledger.slotOf(first), isNull, reason: 'the oldest went');
    expect(ledger.slotOf(theirs.last), isNotNull);
    expect(first.isOnlyOnEngine, isFalse);
    expect(first.pixels, everyElement(9));
    expect(adds.asked, isEmpty);
  });
}
