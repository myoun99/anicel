import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨A RESTORED ENGINE FOLDER IS BUILT AGAIN ONLY WHERE THE FILES CHANGED
/// (card ci-shards-build-the-engine-cold, 2026-12-05). A checkout writes
/// every engine file at its own time, so cargo built every crate of the
/// engine again over a restored target folder — the vendored wgpu-hal taking
/// wgpu-core and wgpu with it, 43-71 s of every Linux shard.
/// tool/engine_target_times.sh gives each file that reads as the folder's
/// build read it that build's one fixed time, and leaves the rest new.
/// Why, and the measurement, are at the script's head.
///
/// ⚠️These pin WHERE and BY WHAT — the suite spawns no process. What the
/// step DOES was run by hand on the main PC, two kept folders and three
/// shards on a copy of the engine (the script's head).
void main() {
  final action = File(
    '.github/actions/rust-engine/action.yml',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final script = File(
    'tool/engine_target_times.sh',
  ).readAsStringSync().replaceAll('\r\n', '\n');
  final code = [
    for (final line in script.split('\n'))
      if (!line.trimLeft().startsWith('#')) line,
  ].join('\n');

  test('🚨every job that restores the folder runs it, after the restore and '
      'before anything builds', () {
    const step =
        "    - if: inputs.target != ''\n"
        '      shell: bash\n'
        '      run: bash tool/engine_target_times.sh\n';
    final at = action.indexOf(step);
    expect(at, isNot(-1));
    expect(at, greaterThan(action.indexOf("- if: inputs.target == 'keep'")));
    expect(at, greaterThan(action.indexOf("- if: inputs.target == 'restore'")));
    expect(
      action.substring(at + step.length).trim(),
      isEmpty,
      reason: 'the last step — the hook builds in the job after the action',
    );
  });

  test('by what a file reads — never by a time or a commit', () {
    expect(code, contains(r'sha256sum --check "$list"'));
    expect(code, contains(r"sed -n 's/: OK$//p'"));
    expect(code, contains(r'''xargs -d '\n' touch -d "$kept_at"'''));
    expect(code, isNot(contains('git ')));
    expect(code, isNot(contains('-newer')));
  });

  test('the list is the files the cache key hashes, in the kept folder, '
      'written after the times are given', () {
    expect(code, contains('folder=packages/gpu_engine/rust/target-hook'));
    expect(code, contains(r'list="$folder/engine-sources.sha256"'));
    expect(
      code,
      contains(
        'find packages/gpu_engine/hook packages/gpu_engine/rust \\\n'
        "  -path 'packages/gpu_engine/rust/target*' -prune",
      ),
    );
    expect(
      action,
      contains(
        "hashFiles('packages/gpu_engine/hook/**', "
        "'packages/gpu_engine/rust/**', "
        "'!packages/gpu_engine/rust/target*/**')",
      ),
      reason: 'the key and the list read the same files',
    );
    expect(
      code.indexOf(r'> "$list.new"'),
      greaterThan(code.indexOf('touch -d')),
      reason: 'a list written first would make every file read the same',
    );
  });
}
