import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-03 (the-wait-window-stands-seven-seconds-on-the-surface-Q3,
/// 「윈도 빌드에 DXIL 을 구워 넣는다」): every Windows build carries what DXC
/// makes of all the app compiles ahead, for every shader model a device may
/// compile for, and a launch reads it beside the engine.
///
/// 🗣️유저 2026-12-25 (the-first-launch-of-a-build-waits-longer-and-longer):
/// and a build made by hand carries what its machine kept before it was
/// made — the first launch of the user's own stood 48 s behind the wait
/// window, with no such folder.
///
/// ⚠️A SOURCE PIN, of files in four languages that say one thing: the
/// release script bakes, the bake lays its DXIL in a folder — or keeps this
/// machine's in one, which windows/CMakeLists.txt lays in its place —, and
/// the engine reads the folder of that name. No test builds the app; what
/// the engine does with the folder is the engine's tests'
/// (rust/src/platform/windows.rs).
void main() {
  final release = File('tool/release_build.sh').readAsStringSync();
  final bake = File('tool/bake_dxil.sh').readAsStringSync();
  final baker = File('tool/bake_dxil_test.dart').readAsStringSync();
  final build = File('windows/CMakeLists.txt').readAsStringSync();
  final engine = File(
    'packages/gpu_engine/rust/src/platform/windows.rs',
  ).readAsStringSync();

  test('a Windows release is baked for as it is built', () {
    final windows = RegExp(
      r'if \[ "\$platform" = windows \]; then\s+bash tool/bake_dxil\.sh',
    );
    expect(release, matches(windows));
  });

  test('the bake compiles the app\'s own list, for the model it is told', () {
    expect(baker, contains('await compileAppKernelsAhead();'));
    expect(baker, contains('GpuEngine.compileShadersAs(model);'));
    expect(bake, contains('flutter test tool/bake_dxil_test.dart'));
  });

  // 관제 12-22, card the-arm64-bake-ends-before-its-test-does: on Windows
  // `flutter test` says nothing of a test process that crashed.
  test('a model that fails says how its test process ended', () {
    expect(bake, contains('flutter test tool/bake_dxil_test.dart -v'));
    expect(bake, contains(r'code=${PIPESTATUS[0]}'));
    expect(bake, contains('exited with code='));
    expect(bake, contains(r'exit "$code"'));
  });

  test('for every model from 6.0 to 6.8', () {
    final models = RegExp(r"^models='([^']*)'\r?$", multiLine: true)
        .firstMatch(bake)
        ?.group(1)
        ?.split(' ');
    expect(models, ['60', '61', '62', '63', '64', '65', '66', '67', '68']);
  });

  test('laid in the folder the engine reads beside itself', () {
    expect(bake, contains(r'"$release/dxil/"'));
    expect(engine, contains('media::beside::named("dxil")'));
  });

  // 관제 12-31, card a-windows-release-says-its-bake-holds-all-the-app-asks:
  // a bake that lacked one shader was green.
  test('what was laid is asked for the whole list again, model by model', () {
    final lays = bake.indexOf(r'cp "$bake/$model"/*.dxil "$release/dxil/"');
    final asks = bake.indexOf(
      r'bake_for "$model" "$into" "$bake/$model.again.log" "$laid"',
    );
    expect(lays, isNonNegative);
    expect(asks, greaterThan(lays), reason: 'asked of what lies there');
    expect(bake, contains(r'laid=$(cd "$release/dxil"'));
    expect(bake, contains(r'ANICEL_BAKE_LAID="$laid"'));
    expect(baker, contains("Platform.environment['ANICEL_BAKE_LAID']"));
  });

  test('a build made by hand is laid what this machine kept for it', () {
    // Kept in the checkout such a build is made in, for the device's own
    // model…
    expect(bake, contains(r'kept="$checkout/build/shaders_here"'));
    expect(bake, contains(r'bake_for own "$(cd "$kept"'));
    // …and laid from there where the engine reads, by the build itself.
    expect(build, contains(r'"${PROJECT_BUILD_DIR}shaders_here"'));
    expect(
      build,
      matches(
        RegExp(
          r'copy_directory\s+\\"\$\{SHADERS_HERE\}\\" '
          r'\\"\$\{INSTALL_BUNDLE_LIB_DIR\}/dxil\\"\s+RESULT_VARIABLE',
        ),
      ),
      reason: 'laid beside the engine, and no build fails for want of it',
    );
  });
}
