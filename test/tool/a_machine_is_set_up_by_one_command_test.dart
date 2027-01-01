import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/machine_variables.dart';
import '../../tool/session_hooks/install.dart';

/// 유저 2026-10-07: 「작업을 노트북이 해줫으면 한단거지」 — a second machine
/// runs sessions, and on where the hooks live: 「훅 보관위치 알아서
/// 권장대로해줘」 (= the repository; card work-runs-on-the-surface-too).
/// Until then the hooks sat in one machine's memory folder with that
/// machine's paths written into them, and the settings that named them were
/// written by hand. Now one command writes a machine's settings from three
/// facts — its board folder, its memory folder, and (where the board is
/// not) the address of the machine that holds it — and the scripts are
/// handed everything else.
///
/// ⚠️The scripts themselves are bash and the suite spawns no process
/// (tests_do_not_race_the_code_test): what they DO was run by hand from
/// their new place that day, and each has its `_test.sh` beside it
/// (`guard_commands_test.sh`, 235/235 on 2027-01-01). What is pinned here is
/// what a machine is GIVEN, and that
/// the scripts can be given it.
void main() {
  const MachineSetup holder = (
    repo: 'C:/code/anicel',
    board: 'C:/local/board',
    memory: 'E:/Sync/memory',
    home: null,
  );
  const MachineSetup away = (
    repo: 'D:/work/anicel',
    board: 'D:/local/board',
    memory: 'D:/Sync/memory',
    home: 'http://MYOUN_HOME.local:4321',
  );
  const MachineSetup spaced = (
    repo: 'C:/my code/anicel',
    board: 'C:/local/my board',
    memory: 'E:/My Sync/memory',
    home: null,
  );

  /// Every `command` of a hooks block, under the event that runs it.
  Map<String, List<String>> commandsOf(Map<String, dynamic> hooks) => {
    for (final event in hooks.entries)
      event.key: [
        for (final group in event.value as List)
          for (final hook in (group as Map)['hooks'] as List)
            '${(hook as Map)['command']}',
      ],
  };
  List<String> every(MachineSetup setup) => [
    for (final commands in commandsOf(hooksFor(setup)).values) ...commands,
  ];
  String theOne(MachineSetup setup, String script) =>
      every(setup).singleWhere((command) => command.contains('/$script"'));

  final scripts = {
    for (final entity in Directory('tool/session_hooks').listSync())
      if (entity.path.endsWith('.sh'))
        entity.uri.pathSegments.last: File(
          entity.path,
        ).readAsStringSync(),
  };

  const oldNames = {
    'autorun_arm.sh',
    'autorun_gate.sh',
    'guard_bare_cd.sh',
    'guard_dart_run.sh',
    'guard_git_add.sh',
  };

  group('the hooks a machine is given', () {
    // 관제 2027-01-01: a machine pulls before it is installed anew, and a
    // session keeps the hooks it began with.
    test('🚨a name that older settings call still guards: the three are the '
        'table of laws, the two do nothing', () {
      for (final name in oldNames) {
        final code = [
          for (final line in const LineSplitter().convert(scripts[name]!))
            if (!line.startsWith('#')) line,
        ];
        expect(
          code.single,
          name.startsWith('guard')
              ? r'. "${BASH_SOURCE[0]%/*}/guard_commands.sh"'
              : 'exit 0',
          reason: name,
        );
      }
    });

    test('🚨an install leaves what it was made from, and how it is done '
        'again', () {
      const source = 'tool/session_hooks/install.dart';
      final record = installedRecord(away, source);
      final split = record.indexOf('\n');
      expect(
        record.substring(0, split),
        'dart "D:/work/anicel/tool/session_hooks/install.dart" '
        '--board "D:/local/board" --memory "${away.memory}" '
        '--home "http://MYOUN_HOME.local:4321"',
      );
      expect(
        record.substring(split + 1),
        File(source).readAsStringSync(),
        reason: 'what the turn holds it against',
      );
      expect(
        scripts['session_letters.sh'],
        contains('whole "\$MEM/$kInstalledRecord"'),
      );
    });

    test('🚨every script the settings name IS in tool/session_hooks, and '
        'every hook there is named — a script nobody installs guards '
        'nothing', () {
      final named = {
        for (final command in every(holder))
          RegExp(
            r'/tool/session_hooks/([a-z_]+\.sh)"',
          ).firstMatch(command)?.group(1),
      };
      expect(named, isNot(contains(null)), reason: 'each names a script');
      expect(named, hasLength(greaterThan(5)), reason: '⛔premise');
      expect(named.difference(scripts.keys.toSet()), isEmpty);
      expect(
        scripts.keys.toSet().difference(named),
        {
          'board_gate_test.sh',
          'board_up_test.sh',
          'guard_app_launch_test.sh',
          'guard_commands_test.sh',
          'guard_shared_target_test.sh',
          'hook_says_test.sh',
          'next_card_test.sh',
          'session_letters_test.sh',
          'session_words_test.sh',
          // The names older settings still call, a line each.
          ...oldNames,
          // Read in by every hook that speaks, never run by itself
          // (a_hook_speaks_through_one_mouth_test).
          'hook_says.sh',
          // Read in by the guards that read a call's commands.
          'hook_reads.sh',
          // Read in by the hooks that ask the board's server.
          'hook_asks.sh',
        },
        reason: 'what is there and not installed is a test run by hand, or '
            'a file the hooks read in',
      );
    });

    test('🚨every path a command holds is quoted: a folder with a space in '
        'its name is still one argument', () {
      for (final command in every(spaced)) {
        expect(
          command,
          matches(RegExp(r'^bash( "[^"]+")+$')),
          reason: command,
        );
      }
      expect(
        theOne(spaced, 'board_gate.sh'),
        'bash "C:/my code/anicel/tool/session_hooks/board_gate.sh" '
        '"C:/local/my board" "C:/local/my board/board.jsonl"',
      );
    });

    test('they run from the repository this machine installed from', () {
      for (final command in every(away)) {
        expect(command, startsWith('bash "D:/work/anicel/tool/session_hooks/'));
      }
    });
  });

  group('the scripts can be handed to any machine', () {
    test('🚨none of them names a path of one machine — the one drive letter '
        'left is where the GitHub installer puts gh, and PATH is asked when '
        'it is not there', () {
      expect(scripts, isNotEmpty, reason: '⛔premise: the scan found them');
      for (final script in scripts.entries) {
        for (final line in const LineSplitter().convert(script.value)) {
          // What a comment tells of a path that once was written here is
          // history, not a path this script reads.
          if (line.trimLeft().startsWith('#')) continue;
          expect(line, isNot(contains('/Users/')), reason: script.key);
          if (!line.contains(RegExp('[A-Z]:/'))) continue;
          expect(
            line,
            'GH="C:/Program Files/GitHub CLI/gh.exe"',
            reason: script.key,
          );
        }
      }
      for (final name in const ['board_up.sh', 'board_gate.sh']) {
        expect(
          scripts[name],
          contains(r'[ -x "$GH" ] || GH="$(cygpath -m "$(command -v gh'),
          reason: name,
        );
      }
    });

    test('🚨none of them finds its folder by sitting in it: the board folder '
        'is an argument, and a script with none does nothing', () {
      for (final name in const [
        'board_up.sh',
        'board_gate.sh',
        'next_card.sh',
        'session_letters.sh',
      ]) {
        final text = scripts[name]!;
        final handed = text.indexOf('MEM="\${1:-}"\n[ -d "\$MEM" ] || exit 0');
        expect(handed, isNot(-1), reason: name);
        expect(
          text,
          isNot(contains(RegExp(r'^MEM="\$\(cd ', multiLine: true))),
          reason: name,
        );
      }
      expect(scripts['guard_memory_size.sh'], contains('INDEX="\${1:-}"'));
      expect(
        scripts['guard_memory_conflicts.sh'],
        contains('DIR="\${1:-}"\n[ -d "\$DIR" ] || exit 0'),
      );
    });

    test('🚨the board\'s gate asks whatever it is handed as the board — a '
        'file here, a server there — and starts the script beside it', () {
      final gate = scripts['board_gate.sh']!;
      expect(gate, contains(r'PLACE="${2:-$MEM/board.jsonl}"'));
      expect(gate, contains(r'raw=$("$MEM/board_check.exe" "$PLACE" 2>'));
      expect(gate, contains(r'("$HERE/board_up.sh" "$MEM" >/dev/null 2>&1 &)'));
      expect(
        gate,
        contains(r'ANICEL_BOARD_TOKEN_FILE:-$MEM/.board-token}'),
        reason: 'a server is asked with the secret beside the flags',
      );
    });

    test('🚨a machine that does not hold the board builds and starts no '
        'server — only the gate\'s exe', () {
      final up = const LineSplitter().convert(scripts['board_up.sh']!);
      int at(String text) => up.indexWhere((line) => line.contains(text));
      final server = at(r'if [ -z "$AWAY" ] && [ -f "$SRC" ]');
      final gate = at(r'if [ -f "$CHECK_SRC" ]');
      final leaves = at(r'[ -z "$AWAY" ] || exit 0');
      final secret = at(r'TOKEN="$MEM/.board-token"');
      final starts = up.indexWhere((line) => line.trim() == 'launch');
      expect([server, gate, leaves, secret, starts], everyElement(isNot(-1)));
      expect(up[gate], isNot(contains('AWAY')), reason: 'the gate is built');
      expect(leaves, greaterThan(gate), reason: 'after the gate\'s exe');
      expect(leaves, lessThan(secret), reason: 'before a secret is made');
      expect(leaves, lessThan(starts), reason: 'and before any launch');
      expect(
        at(r'AWAY="$(git -C "$REPO" config --get anicel.machine'),
        isNot(-1),
        reason: 'the one question tool/lane.sh asks too',
      );
    });

    test('🚨the start-up hook ends only the server of the folder it was '
        'handed — never whatever holds the port (what it does with the '
        'answer is board_up_test.sh, by hand)', () {
      // ⛔It took the pid that LISTENED and ended it. Pointed at any other
      // folder on the machine that holds the board, that was the live board
      // (board `board-up-stops-whatever-listens-on-the-port`).
      final up = const LineSplitter().convert(scripts['board_up.sh']!);
      final asked = [
        for (final line in up)
          if (!line.trimLeft().startsWith('#') &&
              (line.contains('Stop-Process') ||
                  line.contains('Get-NetTCPConnection')))
            line,
      ];
      expect(asked, hasLength(2), reason: 'one question, one ending');
      for (final line in asked) {
        expect(
          line,
          contains(r"[IO.Path]::GetFullPath('$EXE')"),
          reason: 'each is about this folder\'s exe',
        );
      }
      expect(
        asked.where((line) => line.contains('Stop-Process')).single,
        isNot(contains('OwningProcess')),
        reason: 'the port\'s owner is asked about, never ended',
      );
    });

    test('🚨the server starts its own rebuild through the repository\'s '
        'script, handed the folder its records are in', () {
      final server = File('tool/board_server.dart').readAsStringSync();
      expect(
        server,
        contains(r"File('$_gitRoot/tool/session_hooks/board_up.sh')"),
      );
      expect(server, contains('  File(_recordsPath).parent.path,'));
      expect(server, contains('await start([up.path, folder]);'));
    });
  });

  group('on the machine that holds the board', () {
    test('🚨the gate reads the records FILE — it runs at the end of every '
        'turn and must answer while the server is being rebuilt', () {
      expect(
        theOne(holder, 'board_gate.sh'),
        endsWith('"C:/local/board" "C:/local/board/board.jsonl"'),
      );
    });

    test('🚨a session\'s commands are given the SERVER as the board there '
        'too, so one process writes the records whichever machine spoke',
        () {
      expect(environmentFor(holder), {
        'ANICEL_BOARD': 'http://localhost:4321',
        'ANICEL_BOARD_TOKEN_FILE': 'C:/local/board/.board-token',
        'ANICEL_BOARD_FOLDER': 'C:/local/board',
      });
    });

    // 유저 2026-10-07 (the-board-is-one-server-for-both-machines-Q2):
    // 「세션은 턴이 시작하고 끝날 때 자기 앞의 안 읽은 줄을 훅이 보여
    // 준다」. Taking a letter marks it read, so it is asked of the server
    // on the machine that holds the records too — the one hand that writes
    // them.
    test('🚨what other sessions left is asked for at both ends of a turn — '
        'of the SERVER on either machine, in this machine\'s board '
        'folder', () {
      for (final (setup, address) in [
        (holder, 'http://localhost:4321'),
        (away, 'http://MYOUN_HOME.local:4321'),
      ]) {
        final asked = commandsOf(hooksFor(setup));
        final handed = '/session_letters.sh" "${setup.board}" "$address"';
        expect(
          asked['UserPromptSubmit'],
          contains(endsWith('$handed "start"')),
          reason: address,
        );
        expect(
          asked['Stop'],
          contains(endsWith('$handed "stop"')),
          reason: address,
        );
      }
    });

    // 유저 2027-01-01 (card rules-kept-by-tools-and-old-hooks-put-away): what
    // had only been written down is held by a tool. Which calls it refuses
    // is pinned by guard_commands_test.sh, run by hand. ↩️Three guards, each
    // behind a filter of its own, and none in front of PowerShell.
    test('🚨every Bash and PowerShell call, and the one tool it refuses whole, '
        'goes past the table of laws first', () {
      for (final setup in [holder, away]) {
        final first = {
          for (final group in hooksFor(setup)['PreToolUse'] as List)
            '${(group as Map)['matcher']}': (group['hooks'] as List).first,
        };
        expect(first.keys, {'AskUserQuestion', 'Bash', 'PowerShell'});
        for (final MapEntry(key: tool, value: hook) in first.entries) {
          expect(
            '${(hook as Map)['command']}',
            endsWith('/tool/session_hooks/guard_commands.sh"'),
            reason: tool,
          );
          expect(hook, isNot(contains('if')), reason: tool);
        }
      }
    });

    test('🚨a session is told after a summary alone how work is done here',
        () {
      final told = [
        for (final group in hooksFor(holder)['SessionStart'] as List)
          if ('${(group as Map)['hooks']}'.contains('after_compact.sh')) group,
      ];
      expect(told.single, containsPair('matcher', 'compact'));
    });

    test('🚨the tower\'s watch is watched on the machine it runs on alone',
        () {
      String stops(MachineSetup setup) =>
          commandsOf(hooksFor(setup))['Stop']!.join('\n');
      expect(
        stops(holder),
        contains('/promises_watched.sh" "C:/local/board" "E:/Sync/memory"'),
      );
      expect(stops(away), isNot(contains('promises_watched.sh')));
    });

    // 관제 2026-11-06 (native-memory-safety): two cargos in the trunk's
    // shared target replace each other's builds — a cargo that builds there
    // takes its turn (tool/cargo_turn.sh), and a call that would not is
    // refused before it runs. What the guard refuses is pinned by
    // guard_shared_target_test.sh, run by hand.
    // 🆕And "$CARGO", and the PowerShell tool, on every call (card the-
    // target-guard-reads-the-target-dir-flag).
    test('🚨a Bash call with cargo in it goes past the shared-target guard '
        'first', () {
      final guards = {
        for (final group in hooksFor(holder)['PreToolUse'] as List)
          if ((group as Map)['matcher'] == 'Bash')
            for (final hook in group['hooks'] as List)
              '${(hook as Map)['if']}': '${hook['command']}',
      };
      for (final name in ['cargo', 'CARGO']) {
        expect(
          guards['Bash(*$name*)'],
          endsWith('/tool/session_hooks/guard_shared_target.sh"'),
          reason: name,
        );
      }
    });

    test('🚨every PowerShell call goes past the shared-target guard first',
        () {
      final guards = [
        for (final group in hooksFor(holder)['PreToolUse'] as List)
          if ((group as Map)['matcher'] == 'PowerShell')
            for (final hook in group['hooks'] as List)
              if ('${(hook as Map)['command']}'.endsWith(
                '/tool/session_hooks/guard_shared_target.sh"',
              ))
                hook,
      ];
      expect(guards, hasLength(1));
      expect(guards.single, isNot(contains('if')));
    });

    // 관제 2026-12-02 (card a-measured-app-on-the-main-pc-takes-the-users-
    // focus): the app is started only through drive.ps1 launch, which keeps
    // it behind the person at the machine. Both tools that start programs
    // go past the guard, on every call; what it refuses is pinned by
    // guard_app_launch_test.sh, run by hand. (On this machine alone — the
    // other machine's group says why.)
    test('🚨every Bash and PowerShell call goes past the app-launch guard '
        'first', () {
      for (final tool in ['Bash', 'PowerShell']) {
        final guards = [
          for (final group in hooksFor(holder)['PreToolUse'] as List)
            if ((group as Map)['matcher'] == tool)
              for (final hook in group['hooks'] as List)
                if ('${(hook as Map)['command']}'.endsWith(
                  '/tool/session_hooks/guard_app_launch.sh"',
                ))
                  hook,
        ];
        expect(guards, hasLength(1), reason: tool);
        expect(guards.single, isNot(contains('if')), reason: tool);
      }
    });

    test('🚨the size guard is handed the very index its `if` watches', () {
      final watched = {
        for (final group in hooksFor(holder)['PostToolUse'] as List)
          for (final hook in (group as Map)['hooks'] as List)
            '${(hook as Map)['if']}',
      };
      expect(watched, {
        'Edit(E:/Sync/memory/MEMORY.md)',
        'Write(E:/Sync/memory/MEMORY.md)',
      });
      for (final group in hooksFor(holder)['PostToolUse'] as List) {
        for (final hook in (group as Map)['hooks'] as List) {
          final watched = RegExp(
            r'\((.+)\)$',
          ).firstMatch('${(hook as Map)['if']}')!.group(1);
          expect(
            '${hook['command']}',
            endsWith('guard_memory_size.sh" "$watched"'),
          );
        }
      }
    });
  });

  group('on a machine that does not hold the board', () {
    test('🚨the gate and the session\'s commands both ask the machine that '
        'does', () {
      expect(
        theOne(away, 'board_gate.sh'),
        endsWith('"D:/local/board" "http://MYOUN_HOME.local:4321"'),
      );
      expect(environmentFor(away), {
        'ANICEL_BOARD': 'http://MYOUN_HOME.local:4321',
        'ANICEL_BOARD_TOKEN_FILE': 'D:/local/board/.board-token',
        'ANICEL_BOARD_FOLDER': 'D:/local/board',
      });
    });

    // 관제 2026-12-17 (card the-app-launch-guard-belongs-to-the-machine-a-
    // person-sits-at): the guard keeps the focus of the person at the
    // machine that holds the board; the Surface's QA kit starts the app in
    // front on purpose. Its other guards stand as they do there.
    test('⛔no call goes past the app-launch guard, and PowerShell still past '
        'the two that are not about a screen', () {
      expect(
        every(away).where((command) => command.contains('guard_app_launch')),
        isEmpty,
      );
      final powerShell = [
        for (final group in hooksFor(away)['PreToolUse'] as List)
          if ((group as Map)['matcher'] == 'PowerShell')
            for (final hook in group['hooks'] as List)
              '${(hook as Map)['command']}',
      ];
      expect(powerShell, [
        'bash "D:/work/anicel/tool/session_hooks/guard_commands.sh"',
        'bash "D:/work/anicel/tool/session_hooks/guard_shared_target.sh"',
      ]);
    });
  });

  group('the settings file', () {
    const written = {
      'permissions': {
        'allow': ['Bash(git rm *)'],
      },
      'somethingAPersonAdded': true,
      'env': {'THEIRS': 'kept', 'ANICEL_BOARD': 'an old address'},
      'hooks': {
        'Stop': [
          {
            'hooks': [
              {'type': 'command', 'command': 'bash "C:/old/board_gate.sh"'},
            ],
          },
        ],
      },
    };

    test('🚨the hooks are written WHOLE — one from before is gone — and '
        'everything else a person had is kept', () {
      final settings = settingsWith(written, away);
      expect(jsonEncode(settings['hooks']), isNot(contains('C:/old/')));
      expect(settings['hooks'], hooksFor(away));
      expect(settings['permissions'], written['permissions']);
      expect(settings['somethingAPersonAdded'], isTrue);
      expect(settings['autoMemoryDirectory'], 'D:/Sync/memory');
      expect(settings['env'], {
        'THEIRS': 'kept',
        'ANICEL_BOARD': 'http://MYOUN_HOME.local:4321',
        'ANICEL_BOARD_TOKEN_FILE': 'D:/local/board/.board-token',
        'ANICEL_BOARD_FOLDER': 'D:/local/board',
      });
    });

    test('running it twice writes the same file', () {
      final once = settingsWith(written, holder);
      expect(jsonEncode(settingsWith(once, holder)), jsonEncode(once));
    });

    // 유저 2026-11-07 (gpu-engine-skeleton-Q7): a session started before
    // Rust was installed kept a second cargo home on C:.
    test('🚨the Rust homes the machine\'s own settings hold are handed to '
        'every session, beside what was there', () {
      final settings = settingsWith(
        written,
        holder,
        machine: machineVariables(
          (name) => {
            'CARGO_HOME': r'D:\rust\cargo',
            'RUSTUP_HOME': ' ',
          }[name],
        ),
      );
      expect(settings['env'], {
        'THEIRS': 'kept',
        'ANICEL_BOARD': 'http://localhost:4321',
        'ANICEL_BOARD_TOKEN_FILE': 'C:/local/board/.board-token',
        'ANICEL_BOARD_FOLDER': 'C:/local/board',
        'CARGO_HOME': 'D:/rust/cargo',
      });
    });
  });

  group('what Windows keeps for the user', () {
    const printed = '\r\nHKEY_CURRENT_USER\\Environment\r\n'
        '    CARGO_HOME    REG_SZ    D:\\rust\\cargo\r\n'
        '    Path    REG_EXPAND_SZ    %USERPROFILE%\\bin;D:\\rust\\cargo\\bin\r\n'
        '\r\n';
    String expand(String variable) =>
        {'USERPROFILE': r'C:\Users\me'}[variable] ?? '?';

    test('a plain value is read as it is', () {
      expect(registryValue(printed, 'CARGO_HOME', expand), r'D:\rust\cargo');
    });

    test('an expandable one has its variables expanded', () {
      expect(
        registryValue(printed, 'Path', expand),
        r'C:\Users\me\bin;D:\rust\cargo\bin',
      );
    });

    test('and one it does not hold is none', () {
      expect(registryValue(printed, 'RUSTUP_HOME', expand), isNull);
      expect(registryValue(printed, 'CARGO', expand), isNull);
    });
  });

  group('what is asked for', () {
    ({MachineSetup? setup, String? refusal}) ask(
      List<String> args, {
      bool away = false,
    }) => setupAsked(args, repo: r'C:\code\anicel', away: away);

    test('paths are taken the way a shell reads them', () {
      final asked = ask([
        '--board',
        r'C:\local\board\',
        '--memory',
        'E:/Sync/memory/',
      ]);
      expect(asked.refusal, isNull);
      expect(asked.setup, holder);
    });

    test('🚨the board folder is never the memory folder, nor inside it — '
        'one is this machine\'s, the other every machine\'s', () {
      for (final board in ['E:/Sync/memory', 'E:/Sync/memory/board']) {
        final asked = ask(['--board', board, '--memory', 'E:/Sync/memory']);
        expect(asked.setup, isNull, reason: board);
        expect(asked.refusal, contains('메모리 폴더'), reason: board);
      }
    });

    test('🚨a clone that named itself needs the address of the machine that '
        'holds the board, and the one that holds it takes none', () {
      const folders = ['--board', 'D:/local/board', '--memory', 'D:/Sync/m'];
      expect(ask(folders, away: true).refusal, contains('--home'));
      expect(
        ask([...folders, '--home', 'http://x:4321'], away: true).setup?.home,
        'http://x:4321',
      );
      expect(
        ask([...folders, '--home', 'http://x:4321']).refusal,
        contains('보드를 가진 기계'),
      );
      expect(
        ask([...folders, '--home', 'MYOUN_HOME'], away: true).refusal,
        contains('http://'),
      );
    });

    test('both folders are asked for by name', () {
      expect(ask(['--board', 'C:/local/board']).refusal, isNotNull);
      expect(ask(['--memory', 'E:/Sync/memory']).refusal, isNotNull);
      expect(ask(const []).refusal, isNotNull);
    });
  });

  // 2026-10-07, the Surface: the first commit of the first lane was refused
  // — 「Author identity unknown」. A machine nobody has committed from has
  // no author, and setting one by hand was a step no list named.
  group('a clone with no commit author is given the trunk\'s', () {
    Map<String, String> given({String name = '', String email = ''}) =>
        authorGiven(
          name: name,
          email: email,
          trunkName: 'Trunk Person\n',
          trunkEmail: ' trunk@users.noreply.example ',
        );

    test('both, where it has neither — as the trunk writes them', () {
      expect(given(), {
        'user.name': 'Trunk Person',
        'user.email': 'trunk@users.noreply.example',
      });
    });

    test('⛔what a person set is theirs: only the missing one is given, and '
        'a clone that has both is given nothing', () {
      expect(given(name: 'Someone'), {
        'user.email': 'trunk@users.noreply.example',
      });
      expect(given(email: 'someone@example.com'), {
        'user.name': 'Trunk Person',
      });
      expect(given(name: 'Someone', email: 'someone@example.com'), isEmpty);
    });

    test('⛔a trunk that names no author gives nothing — an empty name is '
        'not a name', () {
      expect(
        authorGiven(name: '', email: '', trunkName: '', trunkEmail: ' '),
        isEmpty,
      );
    });

    // 2026-12-29, the Mac: `git clone --branch <a lane>` makes no local
    // `master`, and the clone was given no author.
    test('read off the trunk where the clone holds it: its own, or only its '
        'remote\'s', () {
      ({String name, String email}) read(Map<String, String> clone) =>
          trunkAuthor((ref) => clone[ref] ?? '');
      const own = 'Own\nown@example.com';
      const remote = 'Remote\nremote@example.com';

      expect(read({'master': own, 'origin/master': remote}).name, 'Own');
      expect(
        read({'work/a-lane': own, 'origin/master': remote}),
        (name: 'Remote', email: 'remote@example.com'),
      );
      expect(read({'work/a-lane': own}), (name: '', email: ''));
    });
  });

  // 2026-10-07, the Surface: the second clone showed `.claude/` as work to
  // commit. The first machine had hidden it with files only it has — its
  // global ignore and its clone's info/exclude — and a commit on a machine
  // that borrows the trunk is refused by its next `lane.sh sync`.
  group('what the tools make on a machine, the repository ignores', () {
    final ignored = {
      for (final line in File('.gitignore').readAsLinesSync()) line.trim(),
    };

    test('the settings file the installer writes', () {
      final path = settingsPathOf(holder);
      expect(path, startsWith('${holder.repo}/'));
      expect(ignored, contains(path.substring(holder.repo.length + 1)));
    });

    test('the folder the lane script keeps its worktrees in', () {
      const head = r'LANES="$ROOT/';
      final line = File('tool/lane.sh')
          .readAsLinesSync()
          .map((line) => line.trim())
          .singleWhere((line) => line.startsWith(head));
      final folder = line.substring(head.length, line.length - 1);
      expect(folder, isNotEmpty);
      expect(ignored, contains('$folder/'));
    });
  });
}
