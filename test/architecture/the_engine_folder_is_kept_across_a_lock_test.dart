@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨Card ci-shards-build-the-engine-cold, 보드/인프라 2026-12-18 for 관제:
/// the hook folder a master push keeps was found by its lock first, so a
/// bundle that changed the engine's Cargo.lock — 1512, 1513 and 1515, three
/// of six — found no folder at all, and its six Linux shards and its keep
/// built the engine cold. The key is now its toolchain, its lock, its
/// engine files, and a lock of its own falls back to the same toolchain's
/// newest folder — never another toolchain's. What a lock leaves in the
/// folder, the keep job takes out with the floor the machines lay
/// (tool/build_floor.sh), one floor for both.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');
  const toolchain =
      r"${{ hashFiles('packages/gpu_engine/rust/rust-toolchain.toml') }}";
  const lock = r"${{ hashFiles('packages/gpu_engine/rust/Cargo.lock') }}";
  const os = r'engine-target-${{ runner.os }}-';

  test('🚨the key is the toolchain, the lock, the files — and falls back to '
      "the same toolchain's folder, whatever its lock", () {
    final action = read('.github/actions/rust-engine/action.yml');
    final keys = RegExp(r'^\s+key: (engine-target-.*)$', multiLine: true)
        .allMatches(action)
        .map((m) => m[1]!)
        .toList();
    expect(keys, hasLength(2), reason: 'LIVENESS — restore and keep');
    for (final key in keys) {
      expect(key, startsWith('$os$toolchain-$lock-'));
    }
    final fallbacks = RegExp(r'^\s+(engine-target-.*)$', multiLine: true)
        .allMatches(action)
        .map((m) => m[1]!)
        .toList();
    expect(fallbacks, [
      '$os$toolchain-$lock-',
      '$os$toolchain-',
      '$os$toolchain-$lock-',
      '$os$toolchain-',
    ]);
    expect(
      fallbacks.where((key) => !key.contains(toolchain)),
      isEmpty,
      reason: "another rustc's builds would be kept for nothing",
    );
  });

  test('the keep job lays the floor on the folder it keeps, after the build',
      () {
    final ci = read('.github/workflows/ci.yml');
    final job = ci.substring(
      ci.indexOf('\n  engine-target:\n'),
      ci.indexOf('\n  android:\n'),
    );
    final built = job.indexOf('dart tool/affected_tests.dart');
    final floor = job.indexOf(
      'run: bash tool/build_floor.sh packages/gpu_engine/rust/target-hook',
    );
    expect(built, isNonNegative);
    expect(floor, greaterThan(built));
    expect(
      job.substring(job.lastIndexOf('- if:', floor), floor),
      contains("matrix.target == 'keep'"),
    );
  });

  test('one floor — cargo_turn.sh lays the one tool/build_floor.sh holds', () {
    final turn = read('tool/cargo_turn.sh');
    expect(turn, contains(r'. "$TOOL_DIR/build_floor.sh"'));
    expect(turn, contains(r'floor_target "$SHARED_TARGET"'));
    for (final name in [
      'builds_past_the_floor() {',
      'floor_folders() {',
      'KEPT_BUILDS=',
    ]) {
      expect(turn, isNot(contains(name)), reason: 'no copy of $name');
    }
    expect(read('tool/build_floor.sh'), contains('builds_past_the_floor() {'));
  });

  test('the times step tells no kept folder from a kept folder with no list',
      () {
    final times = read('tool/engine_target_times.sh');
    expect(times, contains(r'elif [ -d "$folder" ]; then'));
    expect(times, contains('no folder was kept for this toolchain'));
  });
}
