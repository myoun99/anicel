@Tags(['gc'])
library;

import 'dart:io' show ProcessInfo;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/collect_garbage.dart';
import '../helpers/the_apps_engine_let_go.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🚨AN ENGINE THE APP LET GO IS CLOSED ONCE ITS LEDGER IS THROUGH (card
/// a-test-file-of-two-engines-a-test-grows-past-the-8-gb-cut, 관제
/// 2026-11-25): the ledger frees its pool once each tile the engine alone
/// held is read once more or collected, and the app closes the engine then
/// (`letTheGoneAppGpuEngineGo`). ↩️Neither ever was: 🔬a lost device let go
/// twelve times took the app 639 → 4256 MB (보드/인프라, 11-25).
void main() {
  test('the ledger the app let go lets go at once of what has its bytes '
      'elsewhere, and is freed — its engine closed — once the last tile the '
      'engine alone held is read', () async {
    final ledger = EngineTileLedger.instance;
    final alone = landedOn(ledger, [null], 9).single;
    final here = landedOn(ledger, [null], 3).single;
    expect(here.pixels, everyElement(3), reason: '⛔premise: its bytes here');
    expect(ledger.slotCount, 2, reason: '⛔premise: both hold a slot');

    final gone = theAppsEngineLostAndLetGo();
    await pumpEventQueue();

    expect(ledger.slotCount, 1, reason: 'what has its bytes here held on');
    expect(gone.isClosed, isFalse, reason: 'closed with a tile to read');

    alone.pixels;
    await pumpEventQueue();

    expect(ledger.slotCount, 0, reason: 'the tile read held on');
    expect(() => ledger.pool.bytes, throwsA(isA<GpuRefused>()));
    expect(gone.isClosed, isTrue, reason: 'its engine was not closed');
    expect(here, isNotNull);
  });

  test('a tile collected after its ledger was freed lets go of nothing — '
      'its slot\'s finalizer comes, late, to a pool that is gone', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final ledger = EngineTileLedger(engine);
    WeakReference<BitmapTile> landed() =>
        WeakReference(landedOn(ledger, [null], 9).single);
    final tile = landed();
    expect(ledger.slotCount, 1, reason: '⛔premise');

    ledger.free();
    await collectGarbageUntil(() => tile.target == null);
    await collectGarbageUntil(() => ledger.slotCount == 0);

    expect(tile.target, isNull, reason: '⛔premise: collected');
    expect(ledger.slotCount, 0, reason: 'its finalizer came to nothing');
  });

  test('let go again and again, the app holds no more each time', () async {
    final rss = <int>[];
    for (var loss = 0; loss < 10; loss++) {
      final ledger = EngineTileLedger.instance;
      final tile = landedOn(ledger, [null], 9).single;
      theAppsEngineLostAndLetGo();
      tile.pixels;
      await pumpEventQueue();
      rss.add(ProcessInfo.currentRss);
    }
    // 🔬A loss held some 320 MB more each time (보드/인프라, 11-25, the
    // process's commit) — 88 MB more of its RSS here, nine losses past the
    // first 0.8 GB: what holds no more grows by none of a loss.
    // 🔬Held no more: 392 → 418 MB over the nine (main PC, 11-25).
    expect(rss.last - rss[1], lessThan(256 << 20), reason: '$rss');
  });
}
