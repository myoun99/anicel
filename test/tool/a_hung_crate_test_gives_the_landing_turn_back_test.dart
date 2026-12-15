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
/// What they DO is run by hand (tool/cargo_turn_test.sh 13 · 14,
/// tool/lane_test.sh section T); the suite spawns no process, so the
/// wiring is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('every cargo the turn runs has the ceiling — 45 minutes unless its '
      'caller says otherwise — after the turn is its, and lets the turn go',
      () {
    final turn = read('tool/cargo_turn.sh');
    final limit = turn.indexOf(
      '\nLIMIT="\${CARGO_TURN_LIMIT:-\$((45 * 60))}"\n',
    );
    final held = turn.indexOf(r'echo "$$" >"$TURN/pid"');
    expect(limit, greaterThan(held), reason: 'the wait is not counted');
    final runs = RegExp(
      r'^[^#\n]*\bcargo "\$@"',
      multiLine: true,
    ).allMatches(turn).map((m) => m.group(0)).toList();
    expect(
      runs,
      [r'CARGO_TARGET_DIR="$SHARED_TARGET" CARGO_INCREMENTAL=0 cargo "$@"'],
      reason: 'one cargo, whoever calls: no run outside the ceiling',
    );
    expect(
      turn.indexOf('cargo "\$@" <&0 &\nrun=\$!\n'),
      greaterThan(limit),
    );
    expect(turn, contains(r'if [ $((SECONDS - started)) -ge "$LIMIT" ]; then'));
    expect(turn, contains('    end_tree "\$run"\n'));
    expect(turn, contains('    exit 124\n'));
    expect(turn, contains(r'''trap 'end_tree "$run"; exit 130' INT'''));
    expect(turn, contains(r'''trap 'end_tree "$run"; exit 143' TERM'''));
    expect(turn, contains(r'grep -lx "$pid" /proc/[0-9]*/ppid'));
    expect(turn, contains(r'taskkill //F //T //PID "$win"'));
    expect(
      turn,
      contains(r'''trap "floor_shared_target; rm -rf '$TURN'" EXIT'''),
      reason: 'the turn goes back on the way out, 124 included',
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
