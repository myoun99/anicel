import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 관제 2026-12-15, card a-hung-crate-test-holds-the-landing-turn-for-
/// everyone: a land's crate tests hung at CPU 0 for 37 minutes, holding the
/// landing turn and the shared target's while eight lanes waited — and at
/// 20:48 that day a session's own run of the composite tests hung the same
/// way, holding the shared target while a land waited behind it. Every
/// cargo the turn runs now has a ceiling, counted from the moment it holds
/// the shared target; past it, cargo and what it started end and the turn
/// goes back, and the crate gate is red naming the test that waited first.
/// What they DO is run by hand (tool/cargo_turn_test.sh 13–16,
/// tool/lane_test.sh section T); the suite spawns no process, so the
/// wiring is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('every cargo the turn runs has the ceiling — 45 minutes unless its '
      'caller says otherwise — after the turn is its, and lets the turn go',
      () {
    final turn = read('tool/cargo_turn.sh');
    expect(turn, contains('\nLIMIT="\${CARGO_TURN_LIMIT:-\$((45 * 60))}"\n'));
    final held = turn.indexOf(r'echo "$$" >"$TURN/pid"');
    final seen = RegExp(r'^ *see_it_out \$!', multiLine: true);
    expect(
      turn.indexOf(seen),
      greaterThan(held),
      reason: 'the wait is not counted',
    );
    expect(turn, contains(r'local run=$1 started=$SECONDS'));
    expect(
      turn,
      contains(r'echo "$(pwd) · cargo $* · at most $LIMIT s" >"$TURN/what"'),
      reason: 'the ceiling a waiter reads is the one the run holds',
    );
    // A test's build, then what was asked (2027-01-01, card the-engine-tests-
    // limit-counts-their-build-too), each under a ceiling of its own.
    final runs = RegExp(
      r'^ *cargo .*\n.*',
      multiLine: true,
    ).allMatches(turn).map((m) => m.group(0)!.trim()).toList();
    expect(
      runs,
      [
        'cargo test --no-run "\${@:2}" <&0 &\n  see_it_out \$! || exit',
        'cargo "\$@" <&0 &\nsee_it_out \$!',
      ],
      reason: 'whoever calls: no cargo outside the ceiling',
    );
    // Between the two, the cargo is lowered to Idle first
    // (a_cargo_in_the_turn_runs_at_idle_test.dart pins that).
    expect(
      turn,
      contains('  cat <&0 >/dev/null &\n  see_it_out \$!\n  exit\n'),
      reason: 'a hold waits for its caller under the same ceiling',
    );
    expect(turn, contains(r'if [ $((SECONDS - started)) -ge "$LIMIT" ]; then'));
    expect(
      turn,
      contains('      [ -z "\$HOLD" ] || end_the_build_of "\$CALLER"\n'
          '      end_tree "\$run"\n'),
      reason: "past it, a hold ends its caller's build",
    );
    expect(turn, contains('      exit 124\n'));
    // Stopped, the round ends it, not the trap (tool/nap.sh says why).
    expect(turn, contains("trap 'stopped=130' INT\n"));
    expect(turn, contains("trap 'stopped=143' TERM\n"));
    expect(
      turn,
      contains('    if [ -n "\$stopped" ]; then\n'
          '      end_tree "\$run"\n'
          '      exit "\$stopped"\n'
          '    fi\n'),
    );
    // One `end_tree` for this script and the landing's.
    for (final path in ['tool/cargo_turn.sh', 'tool/lane.sh']) {
      expect(read(path), contains('/end_tree.sh"\n'), reason: path);
      expect(read(path), isNot(contains('end_tree() {')), reason: path);
    }
    final ends = read('tool/end_tree.sh');
    expect(ends, contains(r'grep -lx "$pid" /proc/[0-9]*/ppid'));
    expect(ends, contains(r'taskkill //F //T //PID "$win"'));
    expect(
      turn,
      contains(r'''trap "floor_shared_target; rm -rf '$TURN'" EXIT'''),
      reason: 'the turn goes back on the way out, 124 included',
    );
  });

  test("a hold's ceiling ends the hook's own build, and nothing older than "
      'the hook', () {
    final turn = read('tool/cargo_turn.sh');
    expect(
      turn,
      contains('if (parent[p] == caller && !(p in mine) && '
          'born[p] >= born[caller])'),
      reason: "🚨a gone parent's pid names no older tree: never Explorer's",
    );
    expect(
      turn,
      contains(r'taskkill //F //T //PID "$kid"'),
    );
    final hook = read('packages/gpu_engine/hook/build.dart');
    expect(
      hook,
      matches(RegExp(r"'--hold',\n(\s*//[^\n]*\n)*\s*'\$pid',")),
      reason: 'the hook names itself as the caller whose build it is',
    );
  });

  test('the crate gate sets no ceiling of its own, and names the hung test '
      'when the turn\'s is passed', () {
    final lane = read('tool/lane.sh');
    expect(lane, isNot(contains('CARGO_TURN_LIMIT=')));
    expect(lane, isNot(contains('CRATE_LIMIT')), reason: 'one home');
    expect(lane, contains('      if [ "\$code" -eq 124 ]; then\n'));
    expect(
      lane,
      contains("grep -ao 'cargo ran past [0-9]* s' "),
      reason: 'the number said is the one the turn ended it at',
    );
    expect(lane, contains(r'echo "lane: crate tests $past — '));
    expect(lane, contains(" has been running for over 60 seconds\$'"));
  });
}
