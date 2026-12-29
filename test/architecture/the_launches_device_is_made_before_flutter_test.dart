import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️관제 2026-12-02 23:42 (card a-warm-launch-takes-a-second-longer-than-
/// build-1105): 「엔진의 장치는 첫 프레임 뒤 · 드라이버만 시작 직후 미리」 —
/// the Windows runner has the GPU engine's plugin make a D3D12 device on
/// the adapter Flutter will take, as the process starts, so the driver is
/// up by the time the engine opens its own; 「등록 때 플러터 어댑터와 LUID 가
/// 다르면 곧바로 놓음」. The app lets it go once its engine opened
/// (test/native/the_launches_device_is_let_go_once_test.dart).
///
/// ⚠️A SOURCE PIN, because this suite runs no runner and builds no plugin:
/// how soon a launch stands is the Surface's to measure (the card).
void main() {
  final runner = File('windows/runner/main.cpp').readAsStringSync();
  final plugin = File(
    'packages/gpu_engine/windows/gpu_engine_plugin_c_api.cpp',
  ).readAsStringSync();

  test('the runner starts it with the preference it gives Flutter, once '
      'the files are not handed on, before Flutter\'s engine is made', () {
    final main = sourceBodyOf(runner, 'int APIENTRY wWinMain(');
    final warm = main.indexOf('GpuEnginePluginCApiWarmTheDriver(');
    expect(warm, greaterThan(0), reason: 'the runner starts it');
    expect(
      main.substring(warm, main.indexOf(';', warm)),
      contains(
        'static_cast<FlutterDesktopGpuPreference>(project.gpu_preference())',
      ),
    );
    expect(warm, greaterThan(main.indexOf('project.set_gpu_preference(')));
    expect(warm, greaterThan(main.indexOf('HandToTheRunningWindow(')));
    expect(main.indexOf('FlutterWindow window(project);'), greaterThan(warm));
  });

  test('a device made on an adapter Flutter did not name is let go as the '
      'plugin registers — and one made after that, at once', () {
    final ofUse = sourceBodyOf(plugin, 'bool StillOfUse(uint64_t luid)');
    expect(ofUse, contains('g_launches_device.flutters_luid == luid'));
    expect(ofUse, contains('!g_launches_device.let_go'));

    final registers = sourceBodyOf(
      plugin,
      'void GpuEnginePluginCApiRegisterWithRegistrar(',
    );
    final named = registers.indexOf(
      'g_launches_device.flutters_luid = LuidOf(FluttersAdapter().Get());',
    );
    expect(named, greaterThan(registers.indexOf('AskFluttersAdapter();')));
    expect(
      registers.indexOf('going = TakeTheDeviceOfNoUse();'),
      greaterThan(named),
    );

    final made = sourceBodyOf(
      plugin,
      'void MakeTheLaunchesDevice(FlutterDesktopGpuPreference preference)',
    );
    expect(
      made.indexOf('going = TakeTheDeviceOfNoUse();'),
      greaterThan(made.indexOf('g_launches_device.luid = LuidOf(')),
    );
  });

  test('🚨on NVIDIA it is made once Flutter\'s own device stands: the two '
      'made beside each other end the app', () {
    final beside = sourceBodyOf(
      plugin,
      'bool ComesUpBesideFlutters(IDXGIAdapter1* adapter)',
    );
    expect(beside, contains('kNvidia = 0x10DE;'));
    expect(
      beside,
      contains(
        'return SUCCEEDED(adapter->GetDesc1(&desc)) && '
        'desc.VendorId != kNvidia;',
      ),
    );

    final stands = sourceBodyOf(
      plugin,
      'bool FluttersStands(IDXGIAdapter1* adapter)',
    );
    expect(
      stands,
      contains(
        'return g_launches_device.flutters_luid != 0 || '
        'g_launches_device.let_go;',
      ),
    );
    expect(stands, contains('return StillOfUse(LuidOf(adapter));'));

    final made = sourceBodyOf(
      plugin,
      'void MakeTheLaunchesDevice(FlutterDesktopGpuPreference preference)',
    );
    final waits = made.replaceAll(RegExp(r'\s+'), ' ');
    expect(
      waits,
      contains(
        'if (!adapter || (!ComesUpBesideFlutters(adapter.Get()) && '
        '!FluttersStands(adapter.Get()))) { return; }',
      ),
    );
    expect(
      made.indexOf('D3D12CreateDevice('),
      greaterThan(made.indexOf('!FluttersStands(')),
    );

    // Both that end the wait say so.
    for (final (said, by) in const [
      (
        'g_launches_device.flutters_luid = LuidOf(',
        'void GpuEnginePluginCApiRegisterWithRegistrar(',
      ),
      (
        'g_launches_device.let_go = true;',
        'void gpu_engine_let_the_launches_device_go(void)',
      ),
    ]) {
      final body = sourceBodyOf(plugin, by);
      expect(
        body.indexOf('g_launches_device.said.notify_all();'),
        greaterThan(body.indexOf(said)),
        reason: by,
      );
    }
  });

  test('Dart\'s let-go holds nothing from then, made or still being made', () {
    final letGo = sourceBodyOf(
      plugin,
      'void gpu_engine_let_the_launches_device_go(void)',
    );
    final said = letGo.indexOf('g_launches_device.let_go = true;');
    expect(said, greaterThan(0));
    expect(letGo.indexOf('going = TakeTheDeviceOfNoUse();'), greaterThan(said));
  });
}
