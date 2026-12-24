import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/session_hooks/install.dart';

/// 🚨WHAT RUNS IN FRONT OF EVERY COMMAND STARTS NO PROGRAM TO SAY YES
/// (관제 2026-12-24, card fewer-programs-start-while-a-game-is-up): the main
/// PC froze in a game at 21:25 that day, on a lock its anti-cheat driver
/// takes as each program of the machine starts, inside four new bash.exe (card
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
        // A pattern's own bars, in a `[[ =~ ]]` and in a `case`, are none.
        line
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

  test('the guards in front of a command are the five that were counted', () {
    expect(guards, {
      'guard_git_add.sh',
      'guard_bare_cd.sh',
      'guard_shared_target.sh',
      'guard_dart_run.sh',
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

  test('what the guards share starts nothing as it is read in', () {
    expect(
      codeOf('tool/session_hooks/hook_reads.sh').where(startsSomething),
      isEmpty,
    );
  });

  test('a turn begins with one program at most: the letters, asked of the '
      'board', () {
    final arm = codeOf('tool/session_hooks/autorun_arm.sh');
    final yes = arm.indexWhere((l) => l.contains('exit 0'));
    expect(arm.take(yes + 1).where(startsSomething), isEmpty);
    final letters = codeOf('tool/session_hooks/session_letters.sh');
    expect(letters.where((l) => l.contains('curl') && l.contains(' | ')), [
      // `command -v` asks the shell.
    ]);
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
}
