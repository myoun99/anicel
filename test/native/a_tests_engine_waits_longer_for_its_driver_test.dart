import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/the_apps_engine_let_go.dart';

/// A test run stands at Idle, and on a full machine its driver has answered
/// past the app's thirty seconds: the run's engines wait longer (card
/// an-engine-test-waits-30-s-for-the-adapters-under-load).
void main() {
  final said = debugAppGpuEngineOpensWithin;

  tearDown(() {
    debugAppGpuEngineOpensWithin = said;
    GpuEngine.debugOpensWithin(null);
  });

  test('longer than the app, and less than a test has', () {
    expect(said, greaterThan(const Duration(seconds: 30)));
    expect(said, lessThan(const Duration(seconds: 90)));
  });

  test('the app\'s engine opens by the wait that was said', () {
    theAppHasNoEngineYet();
    debugAppGpuEngineOpensWithin = const Duration(seconds: 80);
    expect(appGpuEngine, isNotNull);
    expect(GpuEngine.debugOpenLimit, const Duration(seconds: 80));
  });
}
