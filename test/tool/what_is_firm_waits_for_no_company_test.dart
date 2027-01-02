@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨WHAT IS FIRM LANDS AT ONCE, ONE ALONE OR MANY (유저 2027-01-01 「그냥
/// 되는대로 착지하면서 쌓이면 묶음하고」, and that evening 「착지는 일부러
/// 묶음으로 안기다리고 바로바로 하고있는거맞지? 밀린거만 묶음으로 …
/// 도구로 강제되고있나」): a bundle is what piled up behind a land, never
/// something waited for. So a lane waits for two things alone — a test not
/// yet green, and the land before it — and no hour, age or number of lanes
/// stands in the line's way. tool/lane_test.sh (T5) lands one alone; this
/// holds the reasons to their list.
void main() {
  final script = File('tool/lane.sh')
      .readAsStringSync()
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'\\\n\s*'), '');

  List<String> bodyOf(String name) {
    final start = script.indexOf('\n$name() {\n');
    expect(start, isNot(-1), reason: '⛔premise: $name is in lane.sh');
    return [
      for (final line
          in script.substring(start, script.indexOf('\n}\n', start)).split('\n'))
        if (!line.trimLeft().startsWith('#')) line.trim(),
    ];
  }

  test('🚨a firm lane is passed by for these reasons, and no other', () {
    final body = bodyOf('firm_together');
    final reasons = [
      for (final (i, line) in body.indexed)
        if (line.contains('continue'))
          if (line == 'continue')
            body.sublist(0, i).lastWhere((line) => line.startsWith('if '))
          else
            line,
    ];
    expect(reasons, [
      // It lands now, or is being measured with what does.
      r'named_in "$name" "$@" && continue',
      // The trunk stands still, by somebody's word (`hold`).
      r'let_through "$name" || continue',
      // Its test on the Mac is not green yet.
      r'if waits_for_the_mac "$name"; then',
      // The engine's and the app's go apart: the land after this one.
      r'[ "$its" = "$kind" ] || continue',
      // A bundle is full: the land after this one.
      r'[ "$all" -eq 0 ] || [ $(( all + count )) -le "$LUMP_OVER" ] '
          '|| continue',
    ]);
    expect(
      bodyOf('waits_for_the_mac').last,
      r'[ -z "${LANE_APPLE_LATER:-}" ] '
          r'&& apple_touched "$(own_base "work/$1")" "work/$1" '
          r'&& ! apple_green "work/$1"',
    );
    // 관제 2027-01-03: a land takes no such lane out of the line either — it
    // was refused with all that came with it.
    expect(
      bodyOf('take_the_waiting').join('\n'),
      contains(r'&& ! waits_for_the_mac "$name" '),
    );
    // Of those, the engine's wait till its tests are green as they would land
    // — or came to no answer, or are asked by nobody here — while the app's
    // go on past them.
    expect(
      [
        for (final line in bodyOf('firm_batch'))
          if (line.contains('mapfile')) line,
      ],
      [
        r'mapfile -t batch < <(firm_of any "$@")',
        r'mapfile -t batch < <(engine_may_go "${batch[@]}")',
        r'mapfile -t batch < <(firm_of app "$@" 2>/dev/null)',
      ],
    );
    expect(
      [
        for (final line in bodyOf('engine_may_go'))
          if (line.contains('return')) line,
      ],
      [
        endsWith(r'''|| { printf '%s\n' "$@"; return; }'''),
        r'''green|unsaid) printf '%s\n' "$@"; return ;;''',
        r'red) [ $# -eq 1 ] || { engine_may_go "$1"; return; } ;;',
      ],
    );
  });

  test('🚨no hour, no age and no least number is asked on the way', () {
    final waits = RegExp(
      r'\b(sleep|nap|date|SECONDS|EPOCHSECONDS|mmin|newermt|at_idle)\b'
      r'|-(lt|ge)\b|(FIRM|batch)\S* -(gt|ne|eq) [1-9]',
    );
    for (final name in [
      'firm_lanes',
      'firm_together',
      'firm_batch',
      'engine_may_go',
      'land_the_firm',
    ]) {
      expect(bodyOf(name).where(waits.hasMatch), isEmpty, reason: name);
    }
    // 40 is the most a bundle holds, and no least.
    expect(
      [
        for (final line in script.split('\n'))
          if (!line.trimLeft().startsWith('#'))
            for (final use in RegExp(r'-\w\w "\$LUMP_OVER"').allMatches(line))
              use[0],
      ],
      [r'-gt "$LUMP_OVER"', r'-le "$LUMP_OVER"'],
    );
  });

  test('🆕the small go before the large — and where any is firm, some go', () {
    // 관제 2027-01-02: 「작은 레인을 먼저」. A size and an age are asked which
    // of them goes first, never whether one goes.
    final body = bodyOf('firm_of');
    expect(
      [
        for (final line in body)
          if (line.contains('printf') || line.contains('return')) line,
      ],
      [
        r'if [ "${#small[@]}" -gt 0 ] && [ -z "$waited" ]; '
            r'''then printf '%s\n' "${small[@]}"''',
        r'elif [ "${#large[@]}" -gt 0 ]; '
            r'''then printf '%s\n' "${large[@]}"; fi''',
      ],
    );
    expect(
      [
        for (final line in body)
          if (line.contains('waited')) line,
      ],
      [
        'local name small=() large=() waited=',
        // Only a large lane firm for an hour says it, and then it goes.
        r'[ "$(firm_for "$name")" -lt "$FIRM_LARGE_WAITS" ] || waited=1',
        contains(r'[ -z "$waited" ]'),
      ],
    );
  });

  test('🚨to say firm is to land it: nothing stands between', () {
    expect(bodyOf('cmd_firm').last, 'land_the_firm');
  });
}
