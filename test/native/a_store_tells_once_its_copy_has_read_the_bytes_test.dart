import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

/// Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
/// (관제 2026-12-03, D′): a look's thaw stores its blocks on the engine and
/// frees them by hand — once the copy on the engine's thread has read them
/// ([GpuPool.store]'s `read`), and never before: the caller waits for
/// none of that copy.
void main() {
  test('🚨told once the copy has read the bytes — not while the engine\'s '
      'thread stands still, and once only', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final pool = GpuPool(engine, 1 << 30);
    addTearDown(pool.free);
    final cel = pool.cel();
    final bytes = calloc<Uint8>(gpuTileBytes)
      ..asTypedList(gpuTileBytes).fillRange(0, gpuTileBytes, 7);
    addTearDown(() => calloc.free(bytes));
    // ⛔premise: a page with room, so the store below makes none — a page
    // is made on the engine's thread, which stands still there.
    pool.store(cel, [bytes], (at) => at);
    await engine.done();

    final stand = engine.debugStandHold();
    var told = 0;
    final [slot] = pool.store(cel, [bytes], (at) => at, read: () => told += 1);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(told, 0, reason: 'the engine\'s thread stands still');
    expect(stand.letGo(), isTrue, reason: '⛔premise: it stood till let go');

    await engine.done();
    await pumpEventQueue();
    expect(told, 1);

    final into = calloc<Uint8>(gpuTileBytes);
    addTearDown(() => calloc.free(into));
    pool.read([slot], into);
    expect(into.asTypedList(gpuTileBytes), everyElement(7));
  });

  test('told at once where none is stored: nothing reads those bytes', () {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final pool = GpuPool(engine, 1 << 30);
    addTearDown(pool.free);
    var told = 0;

    final stored = pool.store(
      pool.cel(),
      const <Pointer<Uint8>>[],
      (at) => at,
      read: () => told += 1,
    );

    expect(stored, isEmpty, reason: '⛔premise');
    expect(told, 1);
  });
}
