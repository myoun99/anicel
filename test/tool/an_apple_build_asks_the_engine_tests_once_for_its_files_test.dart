import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 관제 12-14 (card a-build-round-spends-hours-waiting-not-building ②) ·
/// 유저 12-15 「ci사용수는 문제없나?」: the Mac build, the Mac App Store
/// build and TestFlight each ran the Apple engine tests a green run of
/// `apple-engine-tests.yml` had already passed on the same files — 40 and 49
/// of round 1111's minutes. The action now asks GitHub first and compares
/// trees. What it does is driven by hand (tool/engine_tests_answer_test.sh
/// — the suite spawns no process); which workflows ask it so is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test("both workflows that build for Apple take the Apple engine tests' answer, with "
      'the scope that reads it — and the Apple engine tests take none, '
      'being the answer', () {
    const builds = [
      '.github/workflows/app-stores.yml',
      '.github/workflows/macos-developer-id.yml',
    ];
    for (final path in builds) {
      final text = read(path);
      expect(
        text,
        contains(
          'uses: ./.github/actions/engine-tests\n'
          '        with:\n'
          '          answered-by: apple-engine-tests.yml\n'
          '          answered-at: refs/apple-tests\n',
        ),
        reason: path,
      );
      expect(
        text,
        contains(
          '    permissions:\n      contents: read\n      actions: read\n',
        ),
        reason: path,
      );
    }
    expect(
      read('.github/workflows/apple-engine-tests.yml'),
      allOf(isNot(contains('answered-by:')), isNot(contains('answered-at:'))),
    );
  });

  // 관제 12-27: no workflow in use compiled the iPad app's Swift before the
  // round's last build did.
  test('both Apple apps are compiled there, before the tests that take an '
      'hour', () {
    final run = read('.github/workflows/apple-engine-tests.yml');
    final engine = run.indexOf('uses: ./.github/actions/engine-tests\n');
    for (final build in [
      '        run: /bin/bash tool/apple_tests.sh mac\n',
      '        run: /bin/bash tool/apple_tests.sh ipad\n',
    ]) {
      expect(run.indexOf(build), isNonNegative, reason: build);
      expect(engine, greaterThan(run.indexOf(build)), reason: build);
    }
    final steps = read('tool/apple_tests.sh');
    expect(steps, contains('step_mac() { flutter build macos --debug; }\n'));
    expect(
      steps,
      contains('step_ipad() { flutter build ios --debug --no-codesign; }\n'),
    );
  });

  // 관제 12-25 (card a-mac-pens-lines-come-out-jagged): the user asked
  // whether the Mac's side of the pen was sound, and the tests that ask
  // AppKit so had stood in a workflow nobody had dispatched since.
  test("the Apple engine tests run the pen's own on the Mac they have — a "
      'step of that run alone, and red it stops the run', () {
    final run = read('.github/workflows/apple-engine-tests.yml');
    final from = run.indexOf("      - name: The pen's tests on AppKit\n");
    final engine = run.indexOf('uses: ./.github/actions/engine-tests\n');
    expect(from, isNonNegative);
    expect(engine, greaterThan(from), reason: 'minutes, before the long one');
    final pen = run.substring(from, engine);
    expect(pen, isNot(contains('continue-on-error')));
    expect(pen, contains('        timeout-minutes: '), reason: 'nor hangs it');
    expect(
      pen,
      contains('        run: /bin/bash tool/apple_tests.sh pen\n'),
    );
    // Whole on GitHub's: what presses the machine's mouse is left out on a
    // person's own.
    expect(
      read('tool/apple_tests.sh'),
      contains(
        '  local only=\n'
        r'  [ -n "$GITHUB_ACTIONS" ] || only=--lib' '\n'
        '  (cd packages/gpu_engine/rust \\\n'
        r'    && bash "$ROOT/tool/cargo_turn.sh" '
        r'test --locked --no-fail-fast -p pen $only)' '\n',
      ),
    );
    expect(
      File('packages/gpu_engine/rust/native/pen/Cargo.toml').readAsStringSync(),
      contains('name = "pen"'),
    );
    expect(
      read('.github/actions/engine-tests/action.yml'),
      isNot(contains('-p pen')),
    );
  });

  // 관제 12-25 (card linux-builds-engine-tests-outgrew-their-limit): build
  // 1116's was cut twice at 30 minutes, asking what CI's Linux shards had
  // answered for the same files before the bundle merged.
  test("the Linux build takes CI's answer, with the scope that reads it — "
      'and that scope reads the pull request CI ran for', () {
    final linux = read('.github/workflows/linux-release.yml');
    expect(
      linux,
      contains(
        'uses: ./.github/actions/engine-tests\n'
        '        with:\n'
        '          answered-by: ci.yml\n',
      ),
    );
    expect(
      linux,
      contains(
        '    permissions:\n      contents: read\n      actions: read\n'
        '      pull-requests: read\n',
      ),
    );
    // What makes CI's answer this one's: its shards run on the runner and
    // with the Vulkan this job has.
    final shards = read('.github/workflows/ci.yml');
    final from = shards.indexOf('\n  analyze-and-test:');
    final job = shards.substring(from, shards.indexOf('\n  engine-target:'));
    final engine = linux.substring(
      linux.indexOf('\n  engine:'),
      linux.indexOf('\n  bundle:'),
    );
    for (final same in [
      '    runs-on: ubuntu-latest\n',
      '      - uses: ./.github/actions/lavapipe\n',
      '      - uses: ./.github/actions/rust-engine\n',
    ]) {
      expect(engine, contains(same));
      expect(job, contains(same));
    }
  });

  test('the action compares trees, not commits — a pull request\'s by the '
      'merge that was tested —, and asks nothing when no workflow is named', () {
    final action = read('.github/actions/engine-tests/action.yml');
    expect(action, contains(r'if [ -n "$ANSWERED_BY" ]; then'));
    expect(action, contains("tree=\$(git rev-parse 'HEAD^{tree}')"));
    expect(action, contains('--jq .tree.sha'));
    expect(
      action,
      contains(
        r'[ -n "$merge" ] && has_these_files "$merge" || continue',
      ),
    );
    // 🔬검증/메인PC 12-15: with no --workflow, any workflow's green run on
    // the same files — an Android or Windows build — skipped the Apple
    // engine tests on files they never passed. Only the named workflow's
    // green runs answer (tool/engine_tests_answer_test.sh drives it).
    expect(action, contains(r'--workflow "$ANSWERED_BY" --status success'));
    expect(action, contains('ANSWERED_BY: \${{ inputs.answered-by }}'));
    expect(action, contains('ANSWERED_AT: \${{ inputs.answered-at }}'));
    expect(action, contains(r'if [ -n "$at" ] && has_these_files "$at"; then'));
  });
}
