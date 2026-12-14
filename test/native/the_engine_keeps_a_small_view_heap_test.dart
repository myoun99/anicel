// 🔬an-empty-project-already-holds-1-8-gb (관제 2026-12-12 13:40 ①, the
// rest the census names no row of): D3D12's device makes its shaders' heap
// of views whole at its open, as many as the limits it was asked with say
// — wgpu's default 1,000,000, 28.5 MB of the RTX 4080's VRAM for an engine
// whose work had 100 given out at most through 1,978 tests (12-12). The
// engine asks for 65,536 (rust/src/device.rs `VIEWS`), and says the most
// its work has had given out at once: what a heavy file is read by.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("the engine's shaders' heap holds 65,536 views, and says the most "
      'its work has had given out at once', () async {
    final engine = await openAppGpuEngine();
    // A selection folded on the engine: a dispatch, its bind group's views
    // given out till the GPU is done with them.
    CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 0, top: 0, right: 40, bottom: 10),
    ).pixelRunsFor(left: 0, top: 0, width: 40, height: 10);
    // Read on the engine's thread: an ask says what the ask before it read.
    engine.allocatorBlocks;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final views = engine.allocatorBlocks?.views;

    if (!Platform.isWindows) {
      expect(views, isNull, reason: "D3D12's device alone makes the heap");
      return;
    }
    expect(views, isNotNull, reason: '⛔premise: the engine said');
    expect(views!.held, 1 << 16);
    expect(views.most, greaterThan(0), reason: 'the fold took views');
    expect(views.most, lessThan(views.held));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
