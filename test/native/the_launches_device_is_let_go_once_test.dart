import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';

import '../helpers/the_apps_engine_let_go.dart';

/// 🗣️관제 2026-12-02 23:42 (card a-warm-launch-takes-a-second-longer-than-
/// build-1105): the device the Windows runner makes on Flutter's adapter as
/// the process starts, for the driver to be up by the time the engine
/// opens its own, is let go by the app — 「GpuEngine.opening 이 돌아온 뒤 ·
/// 실패해도 finally · 놓기는 한 번만」. Where Flutter names another adapter
/// as the plugin registers, the plugin lets it go there and then
/// (test/architecture/the_launches_device_is_made_before_flutter_test.dart).
///
/// A test's own count stands in for the runner's device
/// ([debugTheLaunchesDeviceIs]): a `flutter test` process has none.
void main() {
  var letGo = 0;

  setUp(() {
    theAppHasNoEngineYet();
    letGo = 0;
    debugTheLaunchesDeviceIs(() => letGo += 1);
    addTearDown(() {
      debugTheLaunchesDeviceIs(null);
      debugAppGpuEngineOpener = null;
      forgetTheAppsEngineWouldNotOpen();
      theAppHasNoEngineYet();
    });
  });

  test('an engine that opens has its device before the launch\'s is let '
      'go — and an ask after it, the engine lost and opened again, lets '
      'nothing go', () async {
    final letGoAtOpening = <int>[];
    debugAppGpuEngineOpener = () {
      letGoAtOpening.add(letGo);
      return GpuEngine.onFirstAdapter();
    };

    await openAppGpuEngine();
    expect(letGoAtOpening, [0], reason: 'held while the engine opened');
    expect(letGo, 1);

    theAppsEngineLostAndLetGo();
    await openAppGpuEngine();
    expect(letGoAtOpening, [0, 1]);
    expect(letGo, 1, reason: 'once');
  });

  test('an engine that would not open lets the launch\'s device go all the '
      'same — and the ask after it, refused again, lets nothing go', () async {
    debugAppGpuEngineOpener = () => throw GpuRefused('no device today');

    await expectLater(openAppGpuEngine(), throwsA(isA<GpuRefused>()));
    expect(letGo, 1);

    forgetTheAppsEngineWouldNotOpen();
    await expectLater(openAppGpuEngine(), throwsA(isA<GpuRefused>()));
    expect(letGo, 1, reason: 'once');
  });

  test('an engine opened without a word before the app asked for it '
      '(appGpuEngine) has the launch\'s device let go as the app asks — no '
      'opening of the ask\'s own runs', () async {
    debugAppGpuEngineOpener = GpuEngine.onFirstAdapter;

    final opened = appGpuEngine;
    expect(letGo, 0, reason: 'nothing but the app\'s ask lets it go');

    expect(await openAppGpuEngine(), same(opened));
    expect(letGo, 1);
  });
}
