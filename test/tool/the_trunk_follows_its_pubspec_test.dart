import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/lane_script.dart';

/// card a-landing-that-changes-the-lock-leaves-the-main-checkout-unresolved
/// (관제 2026-12-04, for 유저 「마스터 빨간건 아직 안고쳐졋나?
/// 안드스튜디오에서 빨간데」): a land moved the trunk's pubspec and nothing
/// resolved it — a lane resolves in its own worktree, and its gates run
/// with --no-pub — so the Android Studio the user runs on the trunk read the
/// old package list and showed every import of image_picker red. Whatever
/// moves the trunk now asks after the move, in one function, whether a
/// pubspec is newer than its resolution, and resolves offline.
///
/// ⚠️These pin WHERE the script asks — the suite spawns no process
/// (tests_do_not_race_the_code_test). What it DOES is `bash
/// tool/lane_test.sh`, section 2, by hand.
void main() {
  final lane = LaneScript(File('tool/lane.sh').readAsStringSync());
  int at(List<String> code, String text) =>
      code.indexWhere((line) => line.contains(text));
  const merge = r'git -C "$ROOT" merge --ff-only';

  test('🚨whatever moves the trunk resolves it after the move — a land, a '
      'bundle, a sync', () {
    final movers = [
      for (final function in lane.functions)
        if (lane.codeOf(function).any((line) => line.contains(merge)))
          function,
    ];
    expect(
      movers,
      containsAll(['cmd_land', 'land_stack', 'cmd_sync']),
      reason: 'LIVENESS',
    );
    for (final mover in movers) {
      final code = lane.codeOf(mover);
      final after = [
        for (final line in code.skip(at(code, merge) + 1))
          if (line.trim() == 'trunk_resolved' ||
              line.trimLeft().startsWith('lanes_landed '))
            line,
      ];
      expect(
        after,
        isNotEmpty,
        reason: '$mover moves the trunk and does not resolve it after',
      );
    }
    expect(
      lane.codeOf('lanes_landed').map((line) => line.trim()),
      contains('trunk_resolved'),
    );
  });

  test('when a pubspec is newer than its resolution — the rule flutter asks '
      'before it resolves for itself — offline, and a miss keeps the land',
      () {
    final code = lane.codeOf('trunk_resolved');
    final text = code.join('\n');
    expect(
      text,
      contains(r'local config="$ROOT/.dart_tool/package_config.json"'),
    );
    expect(
      text,
      contains(
        r'if [ "$ROOT/pubspec.yaml" -nt "$config" ] || '
        r'[ "$ROOT/pubspec.lock" -nt "$config" ]; then',
      ),
    );
    expect(text, contains(r'(cd "$ROOT" && flutter pub get --offline)'));
    expect(
      text,
      isNot(contains('die ')),
      reason: 'the merge has happened — a list that does not resolve takes '
          'nothing back, it says so',
    );
    expect(
      at(code, r'resolve_packages "$ROOT"'),
      greaterThan(at(code, 'flutter pub get --offline')),
    );
  });
}
