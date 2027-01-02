@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-18, card an-engine-test-waits-30-s-for-the-adapters-under-
/// load-Q1 「세션이 직접 부르는 cargo(cargo_turn.sh)도 Idle 로 낮춘다」: a
/// cargo a session runs in the shared target's turn runs at Idle, as the
/// land's gates do — one `at_idle`, in tool/at_idle.sh, that both scripts
/// source.
///
/// ⛔Not pinned by launching the script: no test spawns a process
/// (`tests_do_not_race_the_code_test`). That cargo really runs at Idle is
/// tool/cargo_turn_test.sh's section 17, run by hand; where the script
/// lowers itself is read off its source here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('🚨the turn lowers itself before it starts cargo — and a hold is not '
      'lowered', () {
    final turn = read('tool/cargo_turn.sh');
    final hold = turn.indexOf('  cat <&0 >/dev/null &\n');
    final held = turn.indexOf('\n  exit\nfi\n', hold);
    final lowered = turn.indexOf('\nat_idle\n');
    final cargo = turn.indexOf(RegExp('^ *cargo ', multiLine: true));

    expect(turn, contains(r'. "$TOOL_DIR/at_idle.sh"'));
    expect([hold, held], everyElement(isNonNegative));
    expect(
      lowered,
      greaterThan(held),
      reason: "the hook's cargo is its caller's, under a flutter command "
          'this script did not start',
    );
    expect(
      cargo,
      greaterThan(lowered),
      reason: 'cargo takes the class its parent has when it starts',
    );
    expect(
      RegExp(r'^\s*at_idle\s*$', multiLine: true).allMatches(turn),
      hasLength(1),
    );
  });

  test('🚨it lowers the shell that calls it, a subshell too — not the '
      "script's: a bundle's gates run in one", () {
    final law = read('tool/at_idle.sh');
    final code = [
      for (final line in law.split('\n'))
        if (!line.trimLeft().startsWith('#')) line,
    ].join('\n');
    expect(code, contains(r'local shell=$BASHPID '));
    expect(code, contains(r'/proc/$shell/winpid'));
    expect(code, isNot(contains(r'$$')));
    expect(
      read('tool/lane.sh'),
      contains(r'( gates "$name" "$p" land ) >"$out" 2>&1'),
      reason: 'the subshell this is about',
    );
  });

  test('one at_idle for both scripts — tool/at_idle.sh, sourced by each', () {
    final law = read('tool/at_idle.sh');
    expect(law, contains('at_idle() {'));
    expect(law, contains(r"PriorityClass = '$class'"));
    expect(law, contains('local class=Idle'));
    // 유저 2027-01-01 「착지만 한 단계 올리고」: the land's own, and no more.
    // And the engine's tests its worker asks before the turn, once built.
    expect(
      law,
      contains(
        r'[ -z "${LANE_LAND_TURN:-}${1:+${LANE_ENGINE_AHEAD:-}}" ] '
        '|| class=BelowNormal',
      ),
    );
    final turn = read('tool/cargo_turn.sh');
    expect(
      turn.indexOf(r'[ -z "${LANE_ENGINE_AHEAD:-}" ] || at_idle built'),
      greaterThan(turn.indexOf('cargo test --no-run')),
      reason: 'the build stays at Idle',
    );
    expect('class='.allMatches(law), hasLength(2));
    expect(read('tool/lane.sh'), contains(r'. "$ROOT/tool/at_idle.sh"'));
    for (final path in ['tool/lane.sh', 'tool/cargo_turn.sh']) {
      expect(
        read(path),
        isNot(contains('at_idle() {')),
        reason: '$path keeps no copy of its own',
      );
    }
  });
}
