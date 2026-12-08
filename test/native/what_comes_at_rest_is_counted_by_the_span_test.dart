@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/poll_until.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🔬F-642 (검증/서피스 2026-12-04 04:2x): a rectangle dragged and held went
/// from the screen at its press +1.26–1.33 s, whatever the drag's length —
/// a time the hand gives no word at. What the ledger does once the hand
/// rests comes at such a time, and is counted by the span of the stroke
/// pressed before it ([StrokeDid.copied] · [StrokeDid.folded]).
void main() {
  /// The tiles a page holds here, so that a few fill one (the folds'
  /// test's).
  const aPage = 3;
  const pressedAt = 5000000;

  /// Every tile a test landed, held till it ends: a tile collected lets
  /// its slot go, and a page with a slot free is no fold's.
  final kept = <BitmapTile>[];

  late GpuEngine engine;
  late GpuFold kernels;
  late EngineTileLedger ledger;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    kernels = GpuFold(engine);
    ledger = EngineTileLedger(
      engine,
      foldKernels: () => kernels,
      debugTilesAPage: aPage,
    );
    StrokeByTheSpan.debugMicros = () => pressedAt;
    StrokeByTheSpan.forget();
    StrokeByTheSpan.pressed();
  });
  tearDown(() {
    StrokeByTheSpan.debugMicros = null;
    StrokeByTheSpan.forget();
    EngineTileLedger.copiesAtRest = false;
    EngineTileLedger.foldsAtRest = false;
    kept.clear();
    kernels.free();
    ledger.free();
    engine.close();
  });

  int counted(StrokeDid what) => StrokeByTheSpan.counted(what).first;

  test('a batch a rest copies here is counted in the span it came in',
      () async {
    EngineTileLedger.copiesAtRest = true;
    final tile = landedOn(ledger, [null], 3).single;
    kept.add(tile);
    expect(tile.isOnlyOnEngine, isTrue, reason: '⛔premise: not copied yet');

    expect(await pollUntil(() => !tile.isOnlyOnEngine), isTrue);

    expect(await pollUntil(() => counted(StrokeDid.copied) == 1), isTrue);
    expect(counted(StrokeDid.folded), 0, reason: 'a row counts its own');
  });

  test('a batch a rest folds is counted in the span it came in', () async {
    EngineTileLedger.foldsAtRest = true;
    // Two pages of them: folded, they lie on one, and theirs go back.
    for (var page = 0; page < 2; page += 1) {
      kept.addAll(landedOn(ledger, List<BitmapTile?>.filled(aPage, null), 7));
    }
    final bytes = ledger.pool.bytes;

    expect(await pollUntil(() => ledger.pool.bytes < bytes), isTrue);

    expect(await pollUntil(() => counted(StrokeDid.folded) >= 1), isTrue);
    expect(counted(StrokeDid.copied), 0, reason: 'a row counts its own');
  });
}
