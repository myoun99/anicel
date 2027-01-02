import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// 🧺A BUNDLE (card queued-lanes-land-under-one-gate, 관제 2026-11-17 for
/// 유저 「할수있는거 최대한하자」): `lane.sh land <a> <b> …` stacks the lanes
/// queued together and runs the gates once, on the top; red, it halves the
/// stack down to the first red lane, lands each green half where it is
/// found and bundles the rest again without the red one. What it DOES is run by hand in scratch
/// repositories (tool/lane_test.sh, 「1 A BUNDLE」); this holds each step in
/// its place, as the single land's are held.
void main() {
  final script = LaneScript(File('tool/lane.sh').readAsStringSync());
  int at(List<String> code, String text) =>
      code.indexWhere((line) => line.contains(text));

  test('more than one name goes to the bundle — after the turn and every '
      'lane\'s clean tree, before anything is rebased', () {
    final land = script.codeOf('cmd_land');
    final bundled = at(land, r'land_bundle "${NAMES[@]}"');
    expect(bundled, isNot(-1));
    expect(bundled, greaterThan(at(land, 'land_turn')));
    expect(bundled, greaterThan(at(land, r'lane_is_clean "$p" || die')));
    expect(bundled, lessThan(at(land, r'rebase "$TRUNK"')));
  });

  test('🚨a lane is stacked by its own commits alone — and one that does '
      'not rebase is put back as it was before it leaves the bundle', () {
    // Its own: a lane after a refused one sits on that one's commits, and a
    // plain rebase would carry them along into master.
    final stack = script.codeOf('stack_bundle');
    final rebased = at(stack, r'rebase --onto "$base" "${BELOW[$i]}"');
    final aborted = at(stack, 'rebase --abort');
    final putBack = at(stack, r'reset -q --hard "${ORIG[$i]}"');
    final out = at(stack, r'LEFT_OUT+=("$name")');
    expect([rebased, aborted, putBack, out], everyElement(isNot(-1)));
    expect(aborted, greaterThan(rebased));
    expect(putBack, greaterThan(aborted));
    expect(out, greaterThan(putBack));
    expect(at(stack, r'require_worktree "$p"'), lessThan(rebased));
  });

  // 🐞관제 2026-11-18 03:35: the pan keys were sent stacked on the name tag
  // fold, and measured from the fork they laid the fold's commits again on
  // its copies — left out of the bundle, and in conflict alone after it.
  test('🚨a lone land and a bundle ask one place where a lane\'s own commits '
      'start — past a lane it was sent stacked on', () {
    final land = script.codeOf('cmd_land');
    final asked = at(land, r'below="$(own_base "work/$name")"');
    expect(asked, isNot(-1));
    expect(asked, lessThan(at(land, r'rebase --onto "$TRUNK" "$below"')));
    final bundle = script.codeOf('land_bundle');
    expect(at(bundle, r'own_base "work/$name" ${ORIG[@]+"${ORIG[@]}"}'),
        isNot(-1),
        reason: 'the lanes before it in the bundle, as they were sent');
    expect(at(bundle, r'merge-base "$TRUNK"'), -1,
        reason: 'the fork is own_base\'s first answer, not a second copy');
    final base = script.codeOf('own_base');
    final stacked = at(base, r'merge-base --is-ancestor "$c" "$lane"');
    final copies = at(base, "--format='%at %ae %s'");
    expect([stacked, copies], everyElement(isNot(-1)));
    expect(copies, greaterThan(stacked),
        reason: 'copies are looked for past the nearest lane it holds');
  });

  // 12-20, card a-green-half-waits-for-the-whole-search: a land killed
  // under its gates left every lane it had stacked holding the ones before
  // it, and the land of one of them alone took those into the trunk.
  test('🚨what a bundle laid a lane on is written as it is laid, asked where '
      'its own commits start, and goes with the lane', () {
    final stack = script.codeOf('stack_bundle');
    final written = at(stack, r'update-ref "$(below_ref "$name")" "$base"');
    final rebased = at(stack, r'rebase --onto "$base" "${BELOW[$i]}"');
    final moved = at(stack, r'base="$(git -C "$p" rev-parse HEAD)"');
    expect([written, rebased, moved], everyElement(isNot(-1)));
    // ↩️After it until 2027-01-01: a land killed between the two left the
    // lane on the one before it with no word of it.
    expect(written, lessThan(rebased), reason: 'before it is laid there');
    expect(written, lessThan(moved), reason: 'what is under it, not itself');
    expect(
      at(script.codeOf('own_base'), r'"$(below_ref "${lane#work/}")"'),
      isNot(-1),
    );
    for (final leaves in ['clear_the_landed', 'cmd_drop']) {
      expect(
        at(script.codeOf(leaves), r'update-ref -d "$(below_ref "$name")"'),
        isNot(-1),
        reason: leaves,
      );
    }
  });

  test('🚨a stamp does not stand for a lane that sits on others the trunk '
      'does not hold', () {
    final land = script.codeOf('cmd_land');
    final below = at(land, r'below="$(own_base "work/$name")"');
    final asked = at(land, r'merge-base --is-ancestor "$below" "$TRUNK"; then');
    expect([below, asked], everyElement(isNot(-1)));
    expect(below, lessThan(asked));
    expect(asked, lessThan(at(land, 'not measured again')));
  });

  test('a stack is measured by the land\'s own gates, and only a gate\'s own '
      'refusal reads as red — one that could not run stops the land', () {
    final green = script.codeOf('stack_is_green');
    final gated = at(green, r'( gates "$name" "$p" land )');
    final alive = green.indexWhere((line) => line.trim() == 'still_landing');
    final stops = at(green, 'die "the gates could not run');
    expect([gated, alive, stops], everyElement(isNot(-1)));
    expect(alive, greaterThan(gated), reason: 'a turn taken over stops it');
    expect(stops, greaterThan(alive));
  });

  test('🚨the first red lane is found by halving, and a green half lands '
      'before the next run of the gates', () {
    final halving = script.codeOf('land_up_to_the_red');
    final asked = at(halving, r'if stack_is_green "$mid"; then');
    final lands = at(halving, r'land_stack "$mid"');
    final on = at(halving, r'bundle_goes_on_past "$mid"');
    final past = at(halving, r'red=$(( red - mid - 1 ))');
    final back = halving.indexWhere((line) => line.trim() == r'red=$mid');
    expect([asked, lands, on, past, back], everyElement(isNot(-1)));
    expect(lands, asked + 1, reason: 'measured, it waits for nothing');
    expect(on, greaterThan(lands));
    expect(past, greaterThan(on));
    expect(back, greaterThan(past));
    final bundle = script.codeOf('land_bundle');
    final searched =
        bundle.indexWhere((line) => line.trim() == 'land_up_to_the_red');
    final refused = at(bundle, r'REFUSED+=("${BUNDLE[0]}")');
    expect([searched, refused], everyElement(isNot(-1)));
    expect(refused, greaterThan(searched));
    final goesOn = script.codeOf('bundle_goes_on_past');
    for (final list in ['BUNDLE', 'BELOW', 'ORIG', 'HEADS']) {
      expect(at(goesOn, '$list=("\${$list[@]:\$from}")'), isNot(-1),
          reason: 'the four say the same lanes');
    }
  });

  test('🚨what lands was measured: refusal 7 for every lane of the stack, '
      'then master, then each leaves as a land\'s lane does', () {
    final landing = script.codeOf('land_stack');
    final asked = at(landing, r'unmoved_since "$(lane_path "${BUNDLE[$i]}")"');
    final merged = at(landing, r'merge --ff-only "work/${BUNDLE[$1]}"');
    final left = at(landing, 'lanes_landed "\${BUNDLE[@]:0:');
    expect([asked, merged, left], everyElement(isNot(-1)));
    expect(merged, greaterThan(asked));
    expect(left, greaterThan(merged));
  });
}
