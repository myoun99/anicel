import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2027-01-01 「개발용엔진을 따로 돌리는 이유가뭐야? 못합치나?」, card
/// bundles-leave-by-the-clock: a landing asks the engine's tests of one
/// build — what tool/lane.sh calls `gate`. It answers for two only while it
/// holds what each of them found: the optimizer and the shaders the app
/// ships, and the checks of a debug build.
void main() {
  test('🚨the gate\'s build is release with a debug build\'s checks', () {
    final manifest = File('packages/gpu_engine/rust/Cargo.toml')
        .readAsStringSync()
        .replaceAll('\r\n', '\n');
    final gate = RegExp(
      r'\n\[profile\.gate\]\n([^\[]*)',
    ).firstMatch(manifest)![1]!;
    for (final said in [
      'inherits = "release"',
      'debug-assertions = true',
      'overflow-checks = true',
    ]) {
      expect(gate, contains(said));
    }
  });

  test('its checks stand under the shaders as the app compiles them', () {
    final flags = File(
      'packages/gpu_engine/rust/src/platform/mod.rs',
    ).readAsStringSync();
    expect(flags, contains('wgpu::InstanceFlags::VALIDATION'));
    expect(
      flags,
      isNot(contains('InstanceFlags::DEBUG')),
      reason: 'it skips the optimizations of every shader',
    );
  });
}
