import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/bash_executable.dart';

/// 관제 12-14 (card a-build-round-spends-hours-waiting-not-building ②) ·
/// 유저 12-15 「ci사용수는 문제없나?」: the Mac build, the Mac App Store
/// build and TestFlight each ran the Apple engine tests a green run of
/// `apple-engine-tests.yml` had already passed on the same files — 40 and 49
/// of round 1111's minutes. The action now asks GitHub first and compares
/// trees; these drive its own script over a stub `gh` and a scratch
/// repository, and pin which workflows ask it so.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  /// The action's `run: |` block, as the runner runs it.
  String actionScript() {
    final lines = read('.github/actions/engine-tests/action.yml').split('\n');
    final start = lines.indexWhere((l) => l.trim() == 'run: |') + 1;
    expect(start, greaterThan(0), reason: 'the action runs one script');
    final body = <String>[];
    for (final line in lines.skip(start)) {
      if (line.trim().isNotEmpty && !line.startsWith('        ')) break;
      body.add(line.length >= 8 ? line.substring(8) : '');
    }
    return body.join('\n');
  }

  late Directory scratch;
  late Directory repo;
  late Directory stub;
  late String tree;

  String posix(String path) => path.replaceAll(r'\', '/');

  ProcessResult git(List<String> args) {
    final result = Process.runSync('git', [
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      ...args,
    ], workingDirectory: repo.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return result;
  }

  setUp(() {
    scratch = Directory.systemTemp.createTempSync('engine_tests_answered');
    repo = Directory('${scratch.path}/repo')..createSync();
    stub = Directory('${scratch.path}/stub')..createSync();
    Directory('${repo.path}/tool').createSync();
    // The selector stands for the tests: it says it ran, and fails, so a
    // run that goes on to the tests cannot pass by accident.
    File('${repo.path}/tool/native_parity_tests.sh')
        .writeAsStringSync('echo "the selector ran" >&2\nexit 3\n');
    git(['init', '-q']);
    git(['add', '.']);
    git(['commit', '-q', '-m', 'the files']);
    tree = (git(['rev-parse', 'HEAD^{tree}']).stdout as String).trim();
    File('${stub.path}/gh').writeAsStringSync(r'''
#!/bin/bash
echo "$*" >> "$STUB/calls"
[ -f "$STUB/fail" ] && exit 1
case "$1 $2" in
  "run list") cat "$STUB/runs" ;;
  "api "*) sha="${2##*/}"; sed -n "s/^$sha //p" "$STUB/trees" ;;
esac
''');
  });

  tearDown(() => scratch.deleteSync(recursive: true));

  ProcessResult run({required String answeredBy}) {
    final script = File('${scratch.path}/script.sh')
      ..writeAsStringSync(actionScript());
    final separator = Platform.isWindows ? ';' : ':';
    return Process.runSync(
      bashExecutable,
      [posix(script.path)],
      workingDirectory: repo.path,
      environment: {
        'ANSWERED_BY': answeredBy,
        'GITHUB_REPOSITORY': 'o/r',
        'RUNNER_TEMP': posix(scratch.path),
        'RUNNER_OS': 'Test',
        'STUB': posix(stub.path),
        'PATH': '${stub.path}$separator${Platform.environment['PATH']}',
      },
    );
  }

  void runsOn(Map<String, String> treeOf) {
    File('${stub.path}/runs').writeAsStringSync(treeOf.keys.join('\n'));
    File('${stub.path}/trees').writeAsStringSync(
      [for (final e in treeOf.entries) '${e.key} ${e.value}'].join('\n'),
    );
  }

  test('a green run on these very files answers — the tests are not run '
      'again, and the run says which run answered', () {
    runsOn({'aaa1': 'other-tree', 'bbb2': tree});
    final result = run(answeredBy: 'apple-engine-tests.yml');
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('went green at bbb2'));
    expect(result.stdout, contains('not run again'));
    expect(result.stderr, isNot(contains('the selector ran')));
  });

  test('green runs on other files answer nothing — the tests run', () {
    runsOn({'aaa1': 'other-tree', 'bbb2': 'another-tree'});
    final result = run(answeredBy: 'apple-engine-tests.yml');
    expect(result.exitCode, 3);
    expect(result.stdout, contains('they run here'));
    expect(result.stderr, contains('the selector ran'));
  });

  test('GitHub not answering is no answer — the tests run', () {
    runsOn({'bbb2': tree});
    File('${stub.path}/fail').writeAsStringSync('');
    final result = run(answeredBy: 'apple-engine-tests.yml');
    expect(result.exitCode, 3);
    expect(result.stderr, contains('the selector ran'));
  });

  test('a job that names no answering workflow asks GitHub nothing and runs '
      'the tests', () {
    runsOn({'bbb2': tree});
    final result = run(answeredBy: '');
    expect(result.exitCode, 3);
    expect(result.stderr, contains('the selector ran'));
    expect(File('${stub.path}/calls').existsSync(), isFalse);
  });

  test('the three Apple builds take the Apple engine tests\' answer, with '
      'the scope that reads it — and the Apple engine tests take none, '
      'being the answer', () {
    const builds = [
      '.github/workflows/testflight.yml',
      '.github/workflows/macos-developer-id.yml',
      '.github/workflows/mac-app-store.yml',
    ];
    for (final path in builds) {
      final text = read(path);
      expect(
        text,
        contains('uses: ./.github/actions/engine-tests\n'
            '        with:\n'
            '          answered-by: apple-engine-tests.yml\n'),
        reason: path,
      );
      expect(
        text,
        contains('    permissions:\n      contents: read\n      actions: read\n'),
        reason: path,
      );
    }
    for (final path in [
      '.github/workflows/apple-engine-tests.yml',
      '.github/workflows/linux-release.yml',
    ]) {
      expect(read(path), isNot(contains('answered-by:')), reason: path);
    }
  });
}
