import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-11-05, gpu-engine-feasibility-Q2 (「요새 32비트인게 있나? …
/// 옛날껀 끊어도되」): the Android app ships for 64-bit devices only. 1.0.0
/// went out with 61 MB of armeabi-v7a all the same — the app's abiFilters
/// added to the three the Flutter plugin had put there, and `flutter build`
/// compiles for three unless told — so what ships is one line, android/abis,
/// and each place that decides it or reads it is held to that line here.
/// What came out is read in the built bundle by
/// tool/flutter_engine/check_android_release.sh (driven by hand, case 8).
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const platforms = {'arm64-v8a': 'android-arm64', 'x86_64': 'android-x64'};
  final abis = read('android/abis').trim().split(' ');
  final targets = abis.map((abi) => platforms[abi]).join(',');

  test('the app ships for 64-bit ARM and 64-bit x86', () {
    expect(abis, ['arm64-v8a', 'x86_64']);
  });

  test('the packaging filter is cleared of the plugin\'s own before it takes '
      'the line', () {
    expect(
      read('android/app/build.gradle.kts'),
      contains(
        '        ndk {\n'
        '            abiFilters.clear()\n'
        '            abiFilters += '
        'file("../abis").readText().trim().split(" ")\n'
        '        }\n',
      ),
    );
  });

  test('a release compiles for the line, under Flutter\'s names', () {
    final build = read('tool/release_build.sh');
    expect(
      build,
      contains(
        'if [ "\$platform" = appbundle ] || [ "\$platform" = apk ]; then\n'
        '  set -- --target-platform "\$(tr -d \'\\r\\n\' < android/abis |\n',
      ),
    );
    for (final MapEntry(key: abi, value: platform) in platforms.entries) {
      expect(build, contains('s/$abi/$platform/'));
    }
    expect(
      build.indexOf('set -- --target-platform'),
      lessThan(build.indexOf('flutter build "\$platform" --release')),
    );
  });

  test('so does CI\'s build of the app', () {
    final asked = RegExp(r'^ *- run: (flutter build apk .*)$', multiLine: true)
        .allMatches(read('.github/workflows/ci.yml'))
        .map((line) => line.group(1));
    expect(asked, ['flutter build apk --debug --target-platform $targets']);
  });

  test('the engine is built for those alone', () {
    // rustup fetches every target listed there on every machine.
    const engines = {
      'arm64-v8a': 'aarch64-linux-android',
      'x86_64': 'x86_64-linux-android',
    };
    final listed = RegExp(r'"([^"]*-linux-android[^"]*)"')
        .allMatches(read('packages/gpu_engine/rust/rust-toolchain.toml'))
        .map((target) => target.group(1));
    expect(listed, unorderedEquals(abis.map((abi) => engines[abi])));
  });

  test('the check of a built release reads the same line', () {
    expect(
      read('tool/flutter_engine/check_android_release.sh'),
      contains(r'< "$here/../../android/abis")'),
    );
  });
}
