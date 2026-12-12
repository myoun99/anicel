// 🔬an-empty-project-already-holds-1-8-gb (관제 2026-12-12 13:40 ②): what
// the engine's allocator holds of the GPU's memory in blocks, the engine
// opened and the kernels an empty project compiles ahead made — the floor
// every project starts on. Under the default hint each kind of memory the
// allocator hands out of took a 128 or 64 MiB block from the first, and
// kept the last of a kind for good: 3 blocks, 256 MiB, for 1.8 MiB handed
// out (RTX 4080, 12-12), 256 for 9 on the Surface (검증/서피스 13:4x).
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/app_kernels_ahead.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an empty engine holds small blocks: what its kernels take, not a '
      'block of 128 MiB a kind', () async {
    final engine = await openAppGpuEngine();
    await compileAppKernelsAhead();
    // The blocks are read on the engine's thread: an ask says what the ask
    // before it read.
    engine.allocatorBlocks;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final blocks = engine.allocatorBlocks;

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
