import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// 🧺THE LINE IS A BUNDLE (card the-land-turn-takes-every-waiting-lane-as-
/// one-bundle, 관제 2026-12-16 for 유저 06:2x 「메인pc 레인도 묶어서
/// 착지하면 안되나? 프로들어떻게하지」): the land that takes the turn takes
/// the lanes of every land waiting in the line into its bundle, and each
/// land whose lanes were taken is told what became of them. What it DOES is
/// run by hand in scratch repositories (tool/lane_test.sh, 「3 THE LINE IS A
/// BUNDLE」); this holds each step in its place.
void main() {
  final script = LaneScript(File('tool/lane.sh').readAsStringSync());
  int at(List<String> code, String text) =>
      code.indexWhere((line) => line.contains(text));

  test('🚨a ticket names the lanes its land waits for — and none when it '
      'lands alone', () {
    expect(at(script.codeOf('land_turn'), r'ticket_names "$line/$ticket"'),
        isNot(-1));
    final names = script.codeOf('ticket_names');
    final alone = at(names, r'if [ -n "$ALONE" ]; then : >"$1"');
    expect(alone, isNot(-1));
    expect(
      names[alone],
      contains(r'''else printf '%s\n' "${NAMES[@]}" >"$1"'''),
    );
  });

  test('🚨a land whose lanes were taken reads what became of them, and '
      'never tries the turn while they are another land\'s', () {
    final turn = script.codeOf('land_turn');
    final taken = at(turn, r'if [ -e "$turn.taken/$ticket" ]; then');
    final told = at(turn, r'told_what_was_taken "$turn.taken/$ticket"');
    final tries = at(turn, r'[ "$FIRST" = "$ticket" ]');
    expect([taken, told, tries], everyElement(isNot(-1)));
    expect(told, greaterThan(taken));
    expect(tries, greaterThan(told), reason: 'asked first, every time round');
    expect(
      turn[told + 1].trim(),
      'continue',
      reason: 'read or not, it asks again before it tries the turn',
    );
  });

  // 12-25: a killed land's two lanes landed alone, one after the other — the
  // first back in the line took the turn before the second had read its note.
  test('🚨the turn is not taken while a land that waits has a note of the last '
      'one to read', () {
    expect(
      script.codeOf('land_turn').where((l) => l.contains(r'mkdir "$turn"')),
      [
        r'    [ "$FIRST" = "$ticket" ] && [ ! -d "$turn" ] && '
            r'! notes_unread "$turn.taken" && '
            r'mkdir "$turn" 2>/dev/null && break',
      ],
    );
    expect(
      script.codeOf('notes_unread').map((l) => l.trim()),
      contains(
        r'[ -e "$note" ] && kill -0 "${note##*-}" 2>/dev/null && return 0',
      ),
      reason: "a land that is gone reads nothing: its note is nobody's",
    );
  });

  test('the lands it took are told before the turn is given back, however '
      'the taker ends', () {
    final turn = script.codeOf('land_turn');
    final trap = turn.lastWhere((line) => line.contains('trap '));
    expect(trap, contains('EXIT'));
    final tell = trap.indexOf('tell_the_taken');
    expect(tell, isNot(-1));
    expect(trap.indexOf('give_turn_back'), greaterThan(tell));
  });

  // 관제 12-28 (card the-landing-turn-is-held-while-landed-lanes-are-
  // cleared): 34 landed worktrees were deleted under the turn while the next
  // land waited a quarter of an hour.
  test('🚨the turn is given back before what landed is cleared, however the '
      'land ends — and nothing under the turn clears it', () {
    final turn = script.codeOf('land_turn');
    final traps = [for (final line in turn) if (line.contains('trap ')) line];
    expect(traps, hasLength(2));
    final cleared = traps.last.indexOf('clear_the_landed');
    expect(cleared, greaterThan(traps.last.indexOf('give_turn_back')));
    for (final trap in traps) {
      expect(
        trap.indexOf('cleared_by_the_taker'),
        greaterThan(trap.indexOf(trap == traps.last ? 'give_turn' : 'rm -f')),
        reason: 'a land that waits for the clearing holds nobody back',
      );
    }
    expect(
      [
        for (final function in script.functions)
          if (script
              .codeOf(function)
              .skip(1)
              .any((line) => line.trim() == 'clear_the_landed'))
            function,
      ],
      isEmpty,
      reason: 'the trap alone calls it',
    );
    final landed = script.codeOf('lanes_landed').join('\n');
    for (final slow in ['rm -rf', 'branch -d', 'mirror_lets_go']) {
      expect(landed, isNot(contains(slow)));
    }
  });

  test('🚨a lane written in since it landed is not cleared', () {
    final clears = script.codeOf('clear_the_landed');
    final asked = at(clears, r'if ! as_it_landed "$p"; then');
    final gone = at(clears, r'rm -rf "$p"');
    expect([asked, gone], everyElement(isNot(-1)));
    expect(
      clears.sublist(asked, gone).map((line) => line.trim()),
      contains('continue'),
    );
  });

  test('🚨the waiting lanes are taken after the taker\'s own are clean, '
      'before anything is rebased — and the bundle holds them after its '
      'own', () {
    final land = script.codeOf('cmd_land');
    final takes = land.indexWhere((line) => line.trim() == 'take_the_waiting');
    final bundled = at(
      land,
      r'land_bundle "${NAMES[@]}" ${TAKEN[@]+"${TAKEN[@]}"}',
    );
    expect([takes, bundled], everyElement(isNot(-1)));
    expect(takes, greaterThan(at(land, r'lane_is_clean "$p" || die')));
    expect(bundled, greaterThan(takes));
    expect(bundled, lessThan(at(land, r'rebase "$TRUNK"')));
    expect(land[bundled + 1].trim(), 'land_said');
  });

  test('🚨only a ticket that names its lanes is taken, of a land that '
      'lives, not told yet, whose every lane is a clean worktree — and none '
      'by a land that lands alone', () {
    final take = script.codeOf('take_the_waiting');
    final alone = at(take, r'[ -z "$ALONE" ] || return 0');
    final lives = at(take, r'kill -0 "${ticket##*-}" 2>/dev/null || continue');
    final once = at(take, r'[ -e "$taken/$ticket" ] && continue');
    final names = at(take, r'[ "${#names[@]}" -gt 0 ] || continue');
    final worktree = at(take, r'[ -f "$(lane_path "$name")/.git" ]');
    final clean = at(take, r'lane_is_clean "$(lane_path "$name")"');
    final whole = at(take, r'[ -n "$ok" ] || continue');
    final told = at(take, r'echo "taken by $$" >"$taken/$ticket"');
    expect(
      [alone, lives, once, names, worktree, clean, whole, told],
      everyElement(isNot(-1)),
    );
    final header = take.indexWhere((l) => l.startsWith('take_the_waiting'));
    expect(alone, header + 1, reason: 'before any ticket is read');
    for (final check in [lives, once, names, worktree, clean, whole]) {
      expect(told, greaterThan(check));
    }
    expect(at(take, r'named_in "$name" "${NAMES[@]}"'), isNot(-1),
        reason: 'a lane already in the bundle is not taken twice');
  });

  test('🚨a land told it is back in the line writes its ticket before the '
      'note is gone — and lands alone what was left out, or what was taken '
      'by a land whose gates could not run', () {
    final told = script.codeOf('told_what_was_taken');
    final waits = at(
      told,
      r'if [ -z "$ended" ] && kill -0 "$by" 2>/dev/null; then return 1; fi',
    );
    expect(at(told, 'end) ended=1 ;;'), isNot(-1));
    final unmeasured = at(told, 'unmeasured) ALONE=1 ;;');
    final leftOut = at(told, r'if grep -qxF "left out $name" "$told"; then');
    final names = at(told, r'ticket_names "$ticket"');
    final gone = at(told, r'rm -f "$told"');
    expect([waits, unmeasured, leftOut, names, gone],
        everyElement(isNot(-1)));
    expect(told[leftOut + 1].trim(), 'ALONE=1');
    expect(
      [for (final line in told) if (line.contains('ALONE=1')) line].length,
      2,
      reason: 'not reached by a land that ended, it goes back by name',
    );
    expect(names, greaterThan(leftOut));
    expect(gone, greaterThan(names),
        reason: 'a taker in between finds a note, or the ticket as it is');
    final landed = at(told, r'if grep -qxF "landed $name" "$told"; then');
    expect(
      told[landed + 2].trim(),
      r'TAKER_CLEARS+=("$name") TAKER="$by"',
      reason: 'it ends once its lanes are cleared, as its own land would',
    );
    final ends = at(told, 'land_said');
    expect(ends, isNot(-1));
    expect(told[ends + 1].trim(), 'exit 0');
    expect(ends, lessThan(names), reason: 'nothing left, it ends there');
    // What the told reads, the taker wrote.
    expect(
      at(script.codeOf('tell_the_taken'),
          r'[ -z "$UNMEASURED" ] || told+=(unmeasured)'),
      isNot(-1),
    );
    final green = script.codeOf('stack_is_green');
    final marked = green.indexWhere((line) => line.trim() == 'UNMEASURED=1');
    expect(marked, isNot(-1));
    expect(at(green, 'die "the gates could not run'), marked + 1);
  });

  test('a land ends 0 only when every lane it was asked for landed', () {
    final said = script.codeOf('land_said');
    final asked = at(said, r'for name in "${ASKED[@]}"; do');
    expect(asked, isNot(-1));
    expect(
      said[asked + 1].trim(),
      r'named_in "$name" ${LANDED[@]+"${LANDED[@]}"} || exit 1',
    );
  });

  test('the trunk\'s log names every lane of a stack that merges', () {
    final landing = script.codeOf('land_stack');
    final merged = at(landing, r'merge --ff-only "work/${BUNDLE[$1]}"');
    expect(merged, isNot(-1));
    expect(
      landing[merged],
      contains(r'GIT_REFLOG_ACTION="merge ${merging[*]}" git -C "$ROOT"'),
    );
    expect(at(landing, r'merging+=("work/${BUNDLE[$i]}")'), isNot(-1));
  });
}
