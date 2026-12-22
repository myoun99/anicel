import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';

/// How a wait on the GPU went is told where every wait comes back
/// ([GpuEngine.heardDone]), besides to who asked it: what a reset's first
/// sign is read off (`ScreenCanary.askAfterAnAnswer`, board
/// a-real-gpu-reset-ends-the-app-before-its-save-window).
void main() {
  tearDown(() => GpuEngine.heardDone = null);

  test('each wait is told as it went, once, whoever asked it', () async {
    final heard = <GpuWaited>[];
    GpuEngine.heardDone = heard.add;
    final asked = [
      await appGpuEngine.done(),
      await appGpuEngine.done(),
    ];
    expect(asked, everyElement(isNotNull), reason: '⛔premise: it kept them');
    expect(heard, asked);
  });

  test('and with no one to tell, who asked is told all the same', () async {
    expect(await appGpuEngine.done(), isNotNull);
  });
}
