// 🔬an-empty-project-already-holds-1-8-gb (관제 2026-12-12 13:40 ②): what
// the engine's allocator holds of the GPU's memory in blocks, the engine
// opened and the kernels an empty project compiles ahead made — the floor
// every project starts on. Under the default hint each kind of memory the
// allocator hands out of took a 128 or 64 MiB block from the first, and
// kept the last of a kind for good: 3 blocks, 256 MiB, for 1.8 MiB handed
// out (RTX 4080, 12-12), 256 for 9 on the Surface (검증/서피스 13:4x).
//
// 🔬ON APPLE THERE IS NO BLOCK TO HOLD (1110's Apple engine tests, run
// 49198329917, 관제 2026-12-14 12:15): wgpu-hal 30's Metal makes each
// buffer on its own (`newBufferWithLength_options`, vendor/wgpu-hal
// src/metal/device.rs) and keeps no account of blocks — its
// `generate_allocator_report` is the trait's `None`; D3D12's and Vulkan's
// alone are written. So there the engine says no blocks, and none of a
// kind is kept for good: the law holds by the allocator having none, and
// the pin says so rather than passing over it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty engine holds small blocks: what its kernels take, not a '
      'block of 128 MiB a kind — on Apple, none at all', () async {
    final engine = await openAppGpuEngine();
    await compileAppKernelsAhead();
    // The blocks are read on the engine's thread: an ask says what the ask
    // before it read.
    engine.allocatorBlocks;
    await engine.done();
    final blocks = engine.allocatorBlocks;

    if (Platform.isMacOS || Platform.isIOS) {
      expect(blocks, isNull, reason: "Metal's allocator keeps no blocks");
      return;
    }
    expect(blocks, isNotNull, reason: '⛔premise: the allocator said');
    expect(blocks!.allocated, greaterThan(0), reason: '⛔premise: handed out');
    expect(
      blocks.reserved,
      lessThanOrEqualTo(32 << 20),
      reason: '${blocks.blocks} blocks hold ${blocks.reserved >> 20} MiB '
          'for ${(blocks.allocated / (1 << 20)).toStringAsFixed(1)} MiB '
          'handed out',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
