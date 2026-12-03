import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/tiles_on_the_engine.dart';

/// 🗣️conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file-Q1
/// (유저 2026-12-03): 「붙잡되, 예산을 넘는 몫은 재생 그림 줄에서
/// 빌린다」 — what the tiles a call holds take past the tile pictures' line
/// is counted ([EngineTileLedger.bytesPastTheBudget]), and each move of it
/// told ([EngineTileLedger.pastTheBudgetMoved]): the playback lines lend it.
/// Their side is `session_enforces_the_playback_cache_budget_test`.
void main() {
  const cel = (1, 1);

  test('🎯the pages past the tile line are counted, and each move is told', () {
    var told = 0;
    void tell() => told += 1;
    EngineTileLedger.pastTheBudgetMoved.addListener(tell);
    addTearDown(() => EngineTileLedger.pastTheBudgetMoved.removeListener(tell));
    final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
    addTearDown(ledger.free);
    expect(ledger.bytesPastTheBudget, 0, reason: '⛔premise: no page yet');

    // A line no page fits: the tile a call holds is stored past it.
    final tile = aTileOfItsOwn();
    ledger.held((hold) => hold.slotsOf(cel, [tile]));
    final page = ledger.pool.bytes;
    expect(page, isPositive, reason: '⛔premise: a page made');
    expect(ledger.bytesPastTheBudget, page);
    expect(told, 1, reason: 'the page made past the line');

    ledger.byteBudget = page;
    expect(ledger.bytesPastTheBudget, 0, reason: 'the line over the page');
    expect(told, 2, reason: 'the line moved');

    ledger.byteBudget = page;
    expect(told, 2, reason: 'nothing moved, nothing told');

    // The tile keeps its slot, so its page stays past a line lowered.
    ledger.byteBudget = 0;
    expect(ledger.bytesPastTheBudget, page);
    expect(told, 3);
    expect(ledger.slotOf(tile), isNotNull, reason: '⛔premise: kept');

    // Its slot let go, the page holds nothing: a memory warning gives it
    // back.
    ledger
      ..retire(tile)
      ..respondToMemoryPressure();
    expect(ledger.pool.bytes, 0, reason: '⛔premise: the page given back');
    expect(ledger.bytesPastTheBudget, 0);
    expect(told, 4, reason: 'the page given back');
  });

  test('no line, nothing past: the OS\'s budget alone is no tile line', () {
    final ledger = EngineTileLedger(appGpuEngine);
    addTearDown(ledger.free);
    ledger.held((hold) => hold.slotsOf(cel, [aTileOfItsOwn()]));
    expect(ledger.pool.bytes, isPositive, reason: '⛔premise: a page made');
    expect(ledger.bytesPastTheBudget, 0);
  });

  test('a freed pool counts nothing past', () {
    final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
    ledger.held((hold) => hold.slotsOf(cel, [aTileOfItsOwn()]));
    expect(ledger.bytesPastTheBudget, isPositive, reason: '⛔premise');
    ledger.free();
    expect(ledger.bytesPastTheBudget, 0);
  });
}
