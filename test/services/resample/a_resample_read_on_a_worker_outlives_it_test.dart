// Compiles the stamp landing's kernels: tens of seconds on a busy machine.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/resample/resample_kernel.dart';
import 'package:anicel/src/services/resample/selection_resample.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨WHAT A WORKER READS OUTLIVES THE WORKER (card a-fresh-launch-crashed-
/// right-after-its-shaders-were-saved, 2026-12-04): a resample is read on
/// a worker that hands the bytes back as it ends ([resampleOnTheEngine]),
/// and a read whose list a native finalizer frees is freed as the isolate
/// that attached it ends — a tip's coverage scanned for ink on the UI
/// isolate after its worker had freed it took the app down (Surface,
/// 880c9c149 profile). Big enough that a freed block goes back to the OS:
/// read after its worker ends, a freed one faults.
void main() {
  test('🚨a resample read on a worker reads whole here after the worker '
      'has ended', () async {
    final workersRanHere = debugWorkersRunHere;
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = workersRanHere);
    await openAppGpuEngine();
    await appGpuStampLandingKernels.ready;
    const side = 1024;
    final source = Uint8List(side * side * 4);
    for (var at = 0; at < source.length; at += 4) {
      final pixel = at ~/ 4;
      source
        ..[at] = pixel & 255
        ..[at + 1] = (pixel >> 8) & 255
        ..[at + 2] = (3 * pixel) & 255
        ..[at + 3] = 255;
    }

    final carried = await resampleOnTheEngine(
      src: source,
      srcWidth: side,
      srcHeight: side,
      dstWidth: side,
      dstHeight: side,
      transform: ResampleTransform.identity(),
      mode: ResampleMode.blend,
    );
    // The worker ends as it hands the bytes back; its shutdown runs on.
    await Future<void>.delayed(const Duration(seconds: 1));

    expect(carried, source, reason: 'carried as it lies, read whole here');
  });
}
