import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// Refusal 9 (card a-landing-can-begin-while-master-stands-still, 관제
/// 2026-12-29): while the trunk stands still for a round, nothing merges into
/// it but the lanes the hold names. What it DOES is run by hand in scratch
/// repositories (tool/lane_test.sh, 「6 THE HOLD」); this holds each step in
/// its place.
void main() {
  final script = LaneScript(File('tool/lane.sh').readAsStringSync());
  int at(List<String> code, String text) =>
      code.indexWhere((line) => line.contains(text));

  test('🚨every merge into the trunk asks the hold on the line before it, of '
      'the very lanes it merges', () {
    final before = <String, String>{};
    for (final function in script.functions) {
      final code = [
        for (final line in script.codeOf(function))
          if (line.trim().isNotEmpty) line.trim(),
      ];
      for (var i = 0; i < code.length; i++) {
        if (code[i].contains(r'git -C "$ROOT" merge --ff-only "work/')) {
          before[function] = code[i - 1];
        }
      }
    }
    expect(before, {
      'cmd_land': r'refuse_the_held "$name"',
      'land_stack': r'refuse_the_held "${BUNDLE[@]:0:$(( $1 + 1 ))}"',
    });
  });

  test('a land asks before it stands in the line and again once it has the '
      'turn', () {
    final land = script.codeOf('cmd_land');
    final turn = land.indexWhere((line) => line.trim() == 'land_turn');
    expect(turn, isNot(-1));
    expect(land[turn - 1].trim(), r'refuse_the_held "${NAMES[@]}"');
    expect(land[turn + 1].trim(), r'refuse_the_held "${NAMES[@]}"');
  });

  test('no lane that is held is taken from the line', () {
    final take = script.codeOf('take_the_waiting');
    final asked = at(take, r'&& let_through "$name"');
    expect(asked, isNot(-1));
    expect(asked, lessThan(at(take, r'[ -n "$ok" ] || continue')));
  });
}
