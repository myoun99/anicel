import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 관제 2026-12-15, card a-hung-crate-test-holds-the-landing-turn-for-
/// everyone: a land's crate tests hung at CPU 0 for 37 minutes, holding the
/// landing turn and the shared target's while eight lanes waited. The crate
/// gate now gives cargo a ceiling, counted from the moment it holds the
/// shared target; past it, cargo and what it started end, the gate is red
/// naming the test that waited first, and both turns go back. What they DO
/// is run by hand (tool/cargo_turn_test.sh 13, tool/lane_test.sh section
/// T); the suite spawns no process, so the wiring is pinned here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('the crate gate runs cargo under its ceiling, measured in minutes, '
      'and names the hung test when it is passed', () {
    final lane = read('tool/lane.sh');
    expect(lane, contains('\nCRATE_LIMIT_MINUTES=45\n'));
    expect(
      lane,
      contains(
        r'&& export CARGO_TURN_LIMIT="${LANE_CRATE_LIMIT:-'
        r'$((CRATE_LIMIT_MINUTES * 60))}" \'
        '\n      && bash "\$ROOT/tool/cargo_turn.sh" \\\n'
        '        test --locked --offline --no-fail-fast --workspace',
      ),
    );
    expect(lane, contains('      if [ "\$code" -eq 124 ]; then\n'));
    expect(
      lane,
      contains(r'lane: crate tests ran past $CRATE_LIMIT_MINUTES min — '),
    );
    expect(lane, contains(" has been running for over 60 seconds\$'"));
  });

  test('cargo_turn ends cargo and what it started at the ceiling, after '
      'the turn is its, and lets the turn go', () {
    final turn = read('tool/cargo_turn.sh');
    final limited = turn.indexOf(r'if [ -n "${CARGO_TURN_LIMIT:-}" ]; then');
    final held = turn.indexOf(r'echo "$$" >"$TURN/pid"');
    expect(limited, greaterThan(held), reason: 'the wait is not counted');
    expect(turn, contains(r'end_tree "$run"'));
    expect(turn, contains('      exit 124\n'));
    expect(turn, contains(r'grep -lx "$pid" /proc/[0-9]*/ppid'));
    expect(turn, contains(r'taskkill //F //T //PID "$win"'));
    expect(
      turn,
      contains(r'''trap "floor_shared_target; rm -rf '$TURN'" EXIT'''),
      reason: 'the turn goes back on the way out, 124 included',
    );
  });
}
