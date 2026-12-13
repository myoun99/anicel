import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// 🆕card a-fix-for-a-candidate-moves-onto-its-release-branch (2026-12-14).
/// 유저 chose release branches for the release train (release-train-after-
/// launch-Q4): 「고친거 넣을때마다 다른 작업 섞여서 넓은검사 여러번
/// 해야한다는 것의 가장 근본적인 해결」. A fix a candidate needs lands on
/// master first, and `lane.sh carry` takes exactly those commits onto
/// `release/<version>` — measured there before the branch moves.
///
/// ⚠️These pin WHERE the script asks, as every lane pin does — the suite
/// spawns no process (tests_do_not_race_the_code_test). What it DOES is
/// `bash tool/lane_test.sh` by hand: its CARRY sections drive a scratch
/// trunk, a bare origin and a release branch through a carry, every
/// refusal, a conflict, a red near test, a red gate and an edit made under
/// the gates.
void main() {
  final codeOf = LaneScript(File('tool/lane.sh').readAsStringSync()).codeOf;
  int at(List<String> code, String text) {
    final i = code.indexWhere((line) => line.contains(text));
    expect(i, isNot(-1), reason: 'LIVENESS — 「$text」 is in the code');
    return i;
  }

  test('⛔a commit master does not hold is refused — upstream first', () {
    final order = codeOf('carry_order');
    final asked = at(order, r'merge-base --is-ancestor "$sha" "$TRUNK"');
    expect(
      order[asked + 1],
      contains(r'|| die "${sha:0:10} is not on $TRUNK'),
      reason: 'a fix made on the branch alone is one master forgets',
    );
    expect(
      at(order, r'rev-list --reverse --topo-order "$cut..$TRUNK"'),
      greaterThan(asked),
      reason: 'picked in master\'s order, after every commit was checked',
    );
  });

  test('🚨the branch moves only after the near tests, the land\'s gates '
      'and refusal 7 — and is pushed only after it moved', () {
    final carry = codeOf('cmd_carry');
    final pick = at(carry, 'cherry-pick -x');
    final near = at(carry, r'affected_tests --base "$head"');
    final gated = at(carry, r'gates "release-$version" "$p" carry');
    final unmoved = at(carry, r'unmoved_since "$p" "$measured" carry');
    final moved =
        at(carry, r'update-ref "refs/heads/$branch" "$measured" "$head"');
    final pushed = at(carry, r'push -q "$ORIGIN"');
    expect(
      [pick, near, gated, unmoved, moved, pushed],
      orderedEquals(
        [pick, near, gated, unmoved, moved, pushed]..sort(),
      ),
    );
  });

  test('a carry that did not finish puts the worktree back without '
      'destroying an edit', () {
    final carry = codeOf('cmd_carry');
    expect(
      at(carry, 'trap carry_undo EXIT'),
      lessThan(at(carry, 'cherry-pick -x')),
    );
    final letGo = carry.indexWhere((line) => line.trim() == 'CARRY_BACK=');
    expect(letGo, isNot(-1), reason: 'LIVENESS — the undo is let go of');
    expect(
      letGo,
      greaterThan(at(carry, r'update-ref "refs/heads/$branch"')),
      reason: 'once the branch moved, nothing is put back',
    );
    final undo = codeOf('carry_undo').join('\n');
    expect(undo, contains('cherry-pick --abort'));
    expect(undo, contains(r'checkout -q --detach "$head"'));
    expect(
      undo,
      isNot(contains('reset')),
      reason: 'an edit made under the gates is somebody\'s (refusal 7)',
    );
  });

  test('the branch is measured on a detached head of its own worktree, '
      'furnished by every carry on the tree it measures', () {
    final made = codeOf('release_worktree').join('\n');
    expect(made, contains(r'worktree add --detach "$p" "$branch"'));
    expect(
      made,
      isNot(contains('furnish')),
      reason: 'furnished once, a failed furnish left a tree the next carry '
          'took as ready',
    );
    final carry = codeOf('cmd_carry');
    expect(
      at(carry, r'furnish "$p"'),
      inExclusiveRange(
        at(carry, 'cherry-pick -x'),
        at(carry, r'affected_tests --base "$head"'),
      ),
    );
  });

  test('--wide runs the wide selection from where the branch was cut', () {
    final wide = codeOf('carry_wide').join('\n');
    expect(wide, contains(r'cut="$(git -C "$ROOT" merge-base "$TRUNK"'));
    expect(wide, contains(r'affected_tests --wide --base "$cut"'));
  });
}
