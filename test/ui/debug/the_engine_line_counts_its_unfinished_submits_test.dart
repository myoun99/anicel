import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';

/// The debug window's `unfinished N` is the submits the GPU has not said
/// it finished. An engine tells the newest it heard finished before them,
/// each with how long it was out (card a-conte-scrub-over-a-cut-ol-reset-
/// the-gpu-driver-on-the-main-pc, 2026-12-01): none of those is one.
void main() {
  test('of what an engine tells, the lines of a submit not finished are '
      'counted — not the finished told before them', () {
    const told =
        'submit #4 at 10 a.rs:1 dispatches=1 groups=64 heard=+5 done\n'
        'submit #5 at 20 a.rs:2 dispatches=0 groups=0 heard=+7 last-done\n'
        'submit #6 at 30 a.rs:3 dispatches=2 groups=8 unfinished\n'
        'submit #7 at 40 a.rs:3 dispatches=2 groups=8 unfinished\n';
    expect(unfinishedIn(told), 2);
    expect(unfinishedIn(''), 0, reason: 'nothing submitted');
  });

  test("the app's engine, all it submitted finished, shows none unfinished "
      'beside the finished it tells', () async {
    // Opened as the app opens it: the window reads the one told of
    // ([appGpuEngineOpen]).
    final engine = await openAppGpuEngine();
    final pool = GpuPool(engine, 1 << 30);
    addTearDown(pool.free);
    final tile = calloc<Uint8>(gpuTileBytes);
    addTearDown(() => calloc.free(tile));
    pool.store(pool.cel(), [tile], (tile) => tile);
    await engine.done();

    expect(
      engine.unfinishedSubmits,
      contains(' last-done'),
      reason: '⛔premise: it tells a submit it heard finished',
    );
    expect(
      engineLines().singleWhere((line) => line.startsWith(' state')),
      endsWith('left open 0 ms  unfinished 0'),
    );
  });
}
