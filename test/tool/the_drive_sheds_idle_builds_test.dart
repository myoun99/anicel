@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-18, card the-main-pc-c-drive-keeps-filling-up — what
/// fills C: goes by itself:
/// - Q11 「사흘 넘게 안 바뀐 워크트리의 build/ 만 지운다」:
///   tool/shed_idle_builds.sh, called at the control tower's checks;
/// - Q12 「둘 다」: the shared target's floor keeps 3 builds a crate, not 8,
///   and a cargo that takes the crate folder's turn on a drive under 15 GB
///   free empties that folder first — never the hook's.
///
/// ⛔Not pinned by launching the scripts: no test spawns a process
/// (`tests_do_not_race_the_code_test`). What they do is
/// tool/shed_idle_builds_test.sh and tool/cargo_turn_test.sh's sections 11
/// and 18, run by hand; the numbers and where each step stands are read off
/// the sources here.
void main() {
  String read(String path) =>
      File(path).readAsStringSync().replaceAll('\r\n', '\n');

  test('🚨the floor keeps three builds a crate, and the drive empties the '
      'crate folder under 15 GB', () {
    final turn = read('tool/cargo_turn.sh');
    expect(read('tool/build_floor.sh'), contains('\nKEPT_BUILDS=3\n'));
    expect(turn, contains(r'. "$TOOL_DIR/build_floor.sh"'));
    expect(
      turn,
      contains(r'CLEAN_UNDER_GB="${CARGO_TURN_CLEAN_UNDER_GB:-15}"'),
    );
  });

  test("the folder goes once the turn is this run's, before cargo — and only "
      'the crate folder', () {
    final turn = read('tool/cargo_turn.sh');
    final taken = turn.indexOf(r'echo "$$" >"$TURN/pid"');
    final emptied = turn.indexOf('\nempty_a_crowded_crate_folder\n');
    final cargo = turn.indexOf(r'CARGO_TARGET_DIR="$SHARED_TARGET" cargo "$@"');
    final hold = turn.indexOf('  say_folder\n  cat <&0 >/dev/null &\n');

    expect(taken, isNonNegative);
    expect(
      emptied,
      greaterThan(taken),
      reason: 'no other cargo may build there while it goes',
    );
    expect(emptied, lessThan(hold), reason: 'a hold builds after it says '
        'the folder');
    expect(emptied, lessThan(cargo));
    expect(
      RegExp(r'^empty_a_crowded_crate_folder$', multiLine: true)
          .allMatches(turn),
      hasLength(1),
    );
    final body = turn.substring(
      turn.indexOf('empty_a_crowded_crate_folder() {'),
      emptied,
    );
    expect(body, contains(r'[ "$FOLDER" = crate ]'),
        reason: "the hook's copies let a checkout's flutter take the engine "
            'with no cargo at all');
    expect(body, contains(r'rm -rf "$SHARED_TARGET"'));
  });

  test('🚨an idle worktree loses its build/ but the logs at its top — not '
      "the trunk's, nor one a running program uses", () {
    final shed = read('tool/shed_idle_builds.sh');
    expect(
      shed,
      contains(r'''-path "$tree/.git" -prune -o -type f -mtime -3'''),
      reason: 'three days with no file changed, build/ among them',
    );
    expect(
      RegExp(
        r'''find "\$tree/build" -mindepth 1 -maxdepth 1 ! \\\( -type f -name '\*\.log' \\\) \\\n\s+-exec rm -rf \{\} \+''',
      ).hasMatch(shed),
      isTrue,
      reason: "a land's gate writes its red logs at build/'s top",
    );
    expect(
      shed,
      contains(r'[ "$(cd "$path" 2>/dev/null && pwd)" = "$TRUNK" ] || echo'),
      reason: 'the user builds the app in the trunk — its build/ is theirs',
    );
    final used = shed.indexOf('a running program uses it, kept');
    final taken = shed.indexOf('-exec rm -rf {} +');
    expect(used, isNonNegative);
    expect(used, lessThan(taken));
  });
}
