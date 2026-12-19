import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';

/// A readout's free waits for none of the bodies handed over ahead of it
/// (rust/src/kernels/export/abi.rs, `gpu_engine_readout_free`): on the
/// Galaxy Tab it stood the UI 13.9 s behind a lens blur's compose
/// (the-ui-isolate-still-waits-for-the-gpu-in-places, 12-18). Its bytes
/// are off [GpuReadout.liveBytes] as the free returns all the same — the
/// engine's thread still held, the readout not yet dropped there.
void main() {
  test('a readout is off the count as its free returns, the engine held',
      () {
    final export = GpuExport(appGpuEngine);
    addTearDown(export.free);
    final frame = export.blank(3, 2);
    addTearDown(frame.free);
    final before = GpuReadout.liveBytes;
    final readout = export.read(frame);
    expect(
      GpuReadout.liveBytes - before,
      isPositive,
      reason: '⛔premise: a readout made is counted',
    );

    // The engine stands still: whatever the free hands over has not run.
    final stand = appGpuEngine.debugStandHold();
    readout.free();

    expect(GpuReadout.liveBytes, before);
    expect(stand.letGo(), isTrue, reason: '⛔premise: the engine stood');
  });
}
