import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/session_hooks/install.dart';

/// 🚨WHAT RUNS IN FRONT OF EVERY COMMAND, AND WHAT GOES ROUND WHILE IT
/// WAITS, START NO PROGRAM TO DO IT (관제 2026-12-24, card
/// fewer-programs-start-while-a-game-is-up): the main PC froze in a game at
/// 21:25 that day, on a lock its anti-cheat driver takes as each program of
/// the machine starts, inside four new bash.exe (card
/// the-main-pc-froze-in-a-game-at-21-25-while-our-tests-ran). Measured that
/// night, 450 programs started in thirty seconds, 227 of them for the five
/// guards in front of a session's command.
///
/// ⚠️Read, not run: the suite starts no process. What the guards DO is
/// `guard_*_test.sh`, run by hand, and how many programs one starts was
/// counted from outside.
void main() {
  /// [script]'s code, a line at a time — one that goes on past its end
  /// (`\`) is one: no comment, no blank, and no line of a heredoc's body.
  List<String> codeOf(String script) {
    final code = <String>[];
    String? until;
    var goesOn = '';
    for (final line in File(
      script,
    ).readAsStringSync().replaceAll('\r\n', '\n').split('\n')) {
      if (until != null) {
        if (line == until) until = null;
        continue;
      }
      final trimmed = goesOn + line.trim();
      goesOn = '';
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      if (trimmed.endsWith(r'\')) {
        goesOn = trimmed.substring(0, trimmed.length - 1);
        continue;
      }
      code.add(trimmed);
      until = RegExp(r"<<'(\w+)'$").firstMatch(trimmed)?[1];
    }
    return code;
  }

  /// What of [line] starts a program or a shell of its own: a `$( )`, a
  /// backtick, a pipe — and each program the guards once asked with.
  bool startsSomething(String line) =>
      // `$(( ))` is the shell's own sum.
      RegExp(r'\$\((?!\()|`').hasMatch(line) ||
      RegExp(r'(^|[^|])\|([^|]|$)').hasMatch(
        // A pattern's own bars, in a `[[ =~ ]]`, in a `case` and in a
        // variable it is put in, are none.
        line
            .replaceFirst(RegExp(r'^\w+\+?=["' "'" r'].*$'), '')
            .replaceAll(RegExp(r'\[\[ .* \]\]'), '')
            .replaceFirst(RegExp(r'^(case .* in )?[^()]*\)'), ''),
      ) ||
      RegExp(
        r'(^|[;&|{(]\s*|\b(if|while|until|elif|then|do)\s+)(!\s+)?'
        r'(cat|dirname|sed|grep|awk|tr|sleep|date|find|ls|touch)\s',
      ).hasMatch(line);

  /// The guards a session's settings put in front of a command.
  final guards = {
    for (final entry
        in hooksFor((
              repo: '',
              board: 'b',
              memory: 'm',
              home: null,
            ))['PreToolUse']
            as List)
      for (final hook in (entry as Map)['hooks'] as List)
        RegExp(r'\w+\.sh').firstMatch((hook as Map)['command'] as String)![0]!,
  };

  test('the guards in front of a command are three: the table of laws, and '
      'the two that read more than a law', () {
    expect(guards, {
      'guard_commands.sh',
      'guard_shared_target.sh',
      'guard_app_launch.sh',
    });
  });

  test('🚨a guard reads the call and says yes with what the shell has of its '
      'own: nothing is started before its last yes', () {
    for (final guard in guards) {
      final code = codeOf('tool/session_hooks/$guard');
      final yes = code.indexWhere((l) => l.contains('exit 0'));
      expect(yes, isNot(-1), reason: guard);
      expect(code.indexOf('read_payload'), inInclusiveRange(0, yes - 1));
      expect(
        [
          for (final line in code.take(yes + 1))
            // A guard started from a folder that is not its own finds its
            // root by going there; the settings start it by its whole path.
            if (startsSomething(line) &&
                line != r'then root="$(cd "$here/../.." && pwd)"')
              line,
        ],
        isEmpty,
        reason: guard,
      );
      // And what goes on asks one awk, handed the payload with no pipe.
      expect(
        code.skip(yes + 1).where((l) => l.contains(r'$(cat')),
        isEmpty,
        reason: guard,
      );
    }
  });

  test('and so does what only says a word as a turn ends', () {
    for (final hook in const ['korean_last.sh', 'promises_watched.sh']) {
      final code = codeOf('tool/session_hooks/$hook');
      final speaks = code.indexWhere((l) => l.startsWith('say_block'));
      expect(speaks, greaterThan(0), reason: hook);
      expect(code.take(speaks).where(startsSomething), isEmpty, reason: hook);
    }
  });

  test('what the guards share starts nothing as it is read in', () {
    expect(
      codeOf('tool/session_hooks/hook_reads.sh').where(startsSomething),
      isEmpty,
    );
  });

  test('a turn begins with one program at most: the letters, asked of the '
      'board', () {
    for (final asks in const ['session_letters.sh', 'hook_asks.sh']) {
      expect(
        codeOf('tool/session_hooks/$asks').where(
          (l) => l.contains('curl') && l.contains(' | '),
        ),
        isEmpty,
        reason: asks,
      );
    }
  });

  test('🚨a turn that ends with no test to wait for starts nothing to find it '
      'out: the next card is asked for only after every reason not to', () {
    final code = codeOf('tool/session_hooks/next_card.sh');
    final asks = code.indexWhere((l) => l.contains('ask_board '));
    expect(asks, greaterThan(0), reason: '⛔premise');
    expect(code.take(asks).where(startsSomething), isEmpty);
  });

  // 🔬2026-12-25: a turn's end started about 380 programs in the gate, and
  // took 32 s of the 40 it is given — asked for each of forty landings, the
  // clock, a date read and the whole board twice.
  test("🚨a turn's end asks about its PRs once for all of them: no loop of the "
      'gate starts anything', () {
    final code = codeOf('tool/session_hooks/board_gate.sh');
    final inLoops = <String>[];
    var depth = 0;
    var loops = 0;
    for (final line in code) {
      // The shell's, whose line ends in `do` — awk's `while (…) {` is none.
      if (RegExp(r'^(while|for|until)\s.*\bdo$').hasMatch(line)) {
        depth += 1;
        loops += 1;
      }
      if (depth > 0) inLoops.add(line);
      if (line.startsWith('done')) depth -= 1;
    }
    expect(depth, 0);
    expect(loops, greaterThan(4), reason: 'the open, the acks, the landings');
    expect(inLoops.where(startsSomething), isEmpty);
    // What the loops call is no way around it.
    expect(
      code.where((l) => l.startsWith('acked() {')).single,
      isNot(contains('grep')),
    );
    expect(
      code.where((l) => l.contains(r'"$GH" pr list')),
      hasLength(2),
      reason: 'the open ones, and what this account merged',
    );
  });

  // 🔬2026-12-25: a call of a tool started 17 programs beside the tool, and
  // the look at the board at every turn's end 28 — nearly all of them to ask
  // 「is this exe of this source」, twice for the board's two.
  test('🚨a tool that is built is run, and a board that is up is left, with '
      'none', () {
    /// [script]'s code down to the line that holds [yes].
    List<String> upTo(String script, String yes) {
      final code = codeOf(script);
      final at = code.indexWhere((l) => l.contains(yes));
      expect(at, isNot(-1), reason: '$script: $yes');
      return code.sublist(0, at + 1);
    }

    expect(
      upTo(
        'tool/run.sh',
        r'exec "${RECORD%.srcs}" "$@"',
      ).where(startsSomething),
      [r'DART="$(command -v dart)"'],
      reason: 'only where no SDK stands beside `flutter`',
    );
    expect(
      upTo(
        'tool/session_hooks/board_up.sh',
        'quiet && exit 0',
      ).where(startsSomething),
      isEmpty,
    );
    // What both of them ask.
    expect(
      codeOf('tool/exe_stamp.sh').where(startsSomething),
      [r'msys*) FOLDER="$(pwd -W)" ;;'],
      reason: 'only for a folder that is on no drive, such as /tmp',
    );
    expect(codeOf('tool/machine_folder.sh').where(startsSomething), isEmpty);
  });

  group('⏳ a wait', () {
    /// The lines of the first loop in [script] past the line [past] that
    /// starts with [head], down to the `done` of its own depth.
    List<String> loopOf(String script, String head, {String? past}) {
      final code = codeOf(script);
      final from = code.indexOf(head, past == null ? 0 : code.indexOf(past));
      expect(from, isNot(-1), reason: '$script: $head');
      var depth = 0;
      for (var at = from; at < code.length; at++) {
        if (RegExp(r'(^|;\s*)do$').hasMatch(code[at])) depth++;
        if (code[at] == 'done' && --depth == 0) {
          return code.sublist(from, at + 1);
        }
      }
      fail('$script: the loop $head has no end');
    }

    /// The body of [name] in [script].
    List<String> functionOf(String script, String name) {
      final code = codeOf(script);
      final from = code.indexOf('$name() {');
      expect(from, isNot(-1), reason: '$script: $name');
      return code.sublist(from + 1, code.indexOf('}', from));
    }

    /// Whether what [line] starts, it starts once a minute.
    bool onceAMinute(String line) {
      final minute = line.indexOf(r'[ -n "$minute" ] && ');
      return minute != -1 && minute < line.indexOf(r'$(') ||
          line.contains(r'[ -z "$minute" ] || touch -c');
    }

    test('🚨goes round with no program: what only one can tell is asked once '
        'a minute, or as it starts to wait', () {
      final loops = {
        'the cargo turn': loopOf(
          'tool/cargo_turn.sh',
          'until takes_the_turn; do',
        ),
        'beside a cargo': loopOf(
          'tool/cargo_turn.sh',
          r'while kill -0 "$run" 2>/dev/null; do',
        ),
        "a land's turn": loopOf(
          'tool/lane.sh',
          'while :; do',
          past: 'land_turn() {',
        ),
      };
      for (final MapEntry(key: name, value: loop) in loops.entries) {
        expect(loop.where((l) => l.startsWith('nap ')), hasLength(1));
        expect(
          [
            for (final line in loop)
              if (startsSomething(line) &&
                  !onceAMinute(line) &&
                  !line.contains(r'[ -n "$waited" ] ||') &&
                  !line.startsWith('echo '))
                line,
          ],
          isEmpty,
          reason: name,
        );
      }
      // And what a round calls.
      for (final (script, name) in [
        ('tool/cargo_turn.sh', 'takes_the_turn'),
        ('tool/cargo_turn.sh', 'first_in_line'),
        ('tool/lane.sh', 'first_in_line'),
      ]) {
        expect(
          functionOf(script, name).where(
            (l) => startsSomething(l) && !l.contains('mkdir "\$TURN"'),
          ),
          isEmpty,
          reason: '$script: $name',
        );
      }
      final taken = functionOf('tool/lane.sh', 'told_what_was_taken');
      final waits = taken.indexWhere((l) => l.contains('return 1'));
      expect(waits, isNot(-1));
      expect(taken.take(waits + 1).where(startsSomething), isEmpty);
      final room = functionOf('tool/lane.sh', 'room_first');
      expect(
        room[room.indexOf('still_landing') - 1],
        'if a_minute_round 20; then',
        reason: 'a sign of life is a `touch`',
      );
      expect(
        room.indexOf('if window_holds_lands; then'),
        lessThan(room.indexWhere((l) => l.contains('flutter_room'))),
        reason: 'the room is not measured while the window is open',
      );
      for (final script in ['tool/cargo_turn.sh', 'tool/lane.sh']) {
        expect(
          codeOf(script).where((l) => RegExp(r'\bsleep \d').hasMatch(l)),
          isEmpty,
          reason: '$script waits with nap (tool/nap.sh)',
        );
      }
    });

    test('🚨a signal only leaves its word: a trap that ends the run inside '
        'the wait takes the shell down, and cargo runs on', () {
      final code = codeOf('tool/cargo_turn.sh');
      expect(
        code.where((l) => RegExp(r'^trap .*\b(INT|TERM)$').hasMatch(l)),
        ["trap 'stopped=130' INT", "trap 'stopped=143' TERM"],
      );
      final loop = loopOf(
        'tool/cargo_turn.sh',
        r'while kill -0 "$run" 2>/dev/null; do',
      );
      expect(loop[1], r'if [ -n "$stopped" ]; then');
      expect(loop[2], r'end_tree "$run"');
      expect(loop[3], r'exit "$stopped"');
      expect(
        codeOf('tool/lane.sh').where(
          (l) => RegExp(r'^trap .*\b(INT|TERM)$').hasMatch(l),
        ),
        isEmpty,
        reason: 'and a land has none that ends a process',
      );
    });

    test('and asks whether the measurement window is open with none', () {
      final code = codeOf('tool/measure_window.sh');
      final asks = code.indexOf('window_is_open() {');
      final words = code.indexOf('window_words() {');
      expect(asks, isNot(-1));
      expect(words, greaterThan(asks));
      expect(code.sublist(asks, words).where(startsSomething), isEmpty);
    });
  });
}
