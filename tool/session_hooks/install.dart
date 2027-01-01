// Sets up THIS MACHINE'S clone for its sessions: the hooks, the memory
// folder, the board's address and, on Windows, the Rust homes its own
// settings hold ([kMachineVariables]), written into `.claude/settings.local.json`
// — the one settings file that is this machine's alone (git ignores it).
// And two things in the clone's own git settings: where its git hooks are,
// and — only where the clone has none — the author it commits as, the
// trunk's ([authorGiven]).
//
//   dart tool/session_hooks/install.dart --board <folder> --memory <folder>
//       [--home <http://host:4321>] [--dry]
//
// ⛔Not `dart run`, which builds the GPU engine's hook once more in the
// checkout (guard_commands.sh says why, and refuses it).
//
//   --board       this machine's BOARD FOLDER: a local folder for the flags
//                 and the two exes — and, on the machine that holds the
//                 board, the records. Never a synced folder.
//   --memory      the memory folder, as this machine names it: the one
//                 folder every machine sees (a sync client keeps it).
//   --home        (a machine that does NOT hold the board) the address of
//                 the machine that does.
//   --dry         print the settings instead of writing them.
//
// ↩️`--old-memory` (2026-10-07) kept the folder the memory moved out of the
// same as the new one, for the sessions that had started before the move.
// The last of them was gone on 2026-10-09 and it went, with the hook it
// installed (card the-old-memory-folder-is-retired).
//
// 유저 2026-10-07: 「작업을 노트북이 해줫으면 한단거지」 — a second machine
// runs sessions, so everything a session is given has to be givable twice.
// Until that day the hooks sat in one machine's memory folder with that
// machine's paths written into them, and the settings file that named them
// was written by hand (「훅 보관위치 알아서 권장대로해줘」 = the repository;
// card work-runs-on-the-surface-too).
//
// WHICH MACHINE THIS IS is asked of git, the same question `tool/lane.sh`
// asks: a clone that named itself (`git config anicel.machine <name>`) does
// not hold the board. It is given the board's address and its sessions
// write through that server; the machine that holds the board is given its
// own.
//
// ⛔THE HOOKS BLOCK IS WRITTEN WHOLE, never patched: a hook that is not in
// [hooksFor] is not installed. Everything else in the file — the
// permissions, whatever a person added — is kept as it was.
import 'dart:convert';
import 'dart:io';

import '../machine_variables.dart';

/// What one machine's settings are made from. Every path with forward
/// slashes: they go into commands a POSIX shell reads.
typedef MachineSetup = ({
  String repo,
  String board,
  String memory,

  /// The server of the machine that holds the board — null ON that machine.
  String? home,
});

/// The settings file this writes — this machine's alone, so the repository
/// ignores it by name (`.gitignore`). ⚠️On the first machine a global
/// ignore of its own hid the file; the second clone had none, and showed it
/// as work to commit (2026-10-07, the Surface).
String settingsPathOf(MachineSetup setup) =>
    '${setup.repo}/.claude/settings.local.json';

/// Where an install leaves what it was made from, in the board folder:
/// session_letters.sh holds it against this file, and says of a machine
/// whose settings are older than the repository.
const kInstalledRecord = '.hooks-installed';

/// The record of an install for [setup] by the file at [source]: the command
/// that does it again, then the file's own text.
String installedRecord(MachineSetup setup, String source) => [
  [
    'dart "${setup.repo}/tool/session_hooks/install.dart"',
    '--board "${setup.board}"',
    '--memory "${setup.memory}"',
    if (setup.home case final home?) '--home "$home"',
  ].join(' '),
  File(source).readAsStringSync(),
].join('\n');

/// The address every tool is handed as 「the board」 on this machine.
///
/// ⚠️On the machine that holds it too: a session's record goes through the
/// server there as well, so one process writes the records file whichever
/// machine spoke (유저 2026-10-07, card
/// the-board-is-one-server-for-both-machines).
String boardAddressOf(MachineSetup setup) =>
    setup.home ?? 'http://localhost:4321';

/// The variables a session's commands read the board by.
///
/// 🆕`ANICEL_BOARD_FOLDER` (2026-10-07, the letters): the tools a session
/// runs find, in this machine's board folder, which 담당 the session
/// answers to (`tool/board_me.dart`). ⚠️Its own variable, not the folder of
/// the secret's file: where the secret is kept and where the machine's
/// flags are kept are two questions that happen to have one answer today.
Map<String, String> environmentFor(MachineSetup setup) => {
  'ANICEL_BOARD': boardAddressOf(setup),
  'ANICEL_BOARD_TOKEN_FILE': '${setup.board}/.board-token',
  'ANICEL_BOARD_FOLDER': setup.board,
};

/// The hooks of a session on this machine — all of them.
Map<String, dynamic> hooksFor(MachineSetup setup) {
  String run(String script, [List<String> handed = const []]) => [
    'bash',
    '"${setup.repo}/tool/session_hooks/$script"',
    for (final value in handed) '"$value"',
  ].join(' ');
  final index = '${setup.memory}/MEMORY.md';
  // ⚠️The gate reads the records FILE on the machine that holds it — it
  // runs at the end of every turn, and must answer while the server is
  // being rebuilt — and asks the server anywhere else.
  final gateReads = setup.home ?? '${setup.board}/board.jsonl';
  // The app-launch guard is the machine's a person sits at — the one that
  // holds the board. 🗣️관제 2026-12-17 (card the-app-launch-guard-belongs-
  // to-the-machine-a-person-sits-at): its reason is that person's focus
  // (유저 「컴퓨터 건들거니까 마우스나 키보드 뺏지말아줘」, card
  // a-measured-app-on-the-main-pc-takes-the-users-focus), and the Surface's
  // QA kit (검증/서피스's, outside the repository) starts the app in front
  // on purpose: its keys and pen go to the window in front.
  final appLaunch = [
    if (setup.home == null)
      {
        'type': 'command',
        'command': run('guard_app_launch.sh'),
        'timeout': 10,
      },
  ];
  // The table of what never runs as a command, in front of both shells and
  // of the one tool it refuses whole. No filter: a filter of Claude Code's
  // is one program's name, and this is a dozen — the script says yes with
  // what the shell has of its own.
  final commands = {
    'type': 'command',
    'command': run('guard_commands.sh'),
    'timeout': 10,
  };
  return {
    'PreToolUse': [
      {
        'matcher': 'AskUserQuestion',
        'hooks': [commands],
      },
      {
        'matcher': 'Bash',
        'hooks': [
          commands,
          // A `*` on both sides: cargo behind its full path, or a
          // `NAME=value` in front, is still in the subcommand. And upper
          // case: a cargo run through "$CARGO" names it no other way
          // (card the-target-guard-reads-the-target-dir-flag).
          for (final name in const ['cargo', 'CARGO'])
            {
              'type': 'command',
              'command': run('guard_shared_target.sh'),
              'if': 'Bash(*$name*)',
              'timeout': 10,
            },
          // No filter: the app is started by a path, a variable or
          // `flutter run`, and most calls name this checkout's path anyway.
          // The script ends at once on a call that names none of them.
          ...appLaunch,
        ],
      },
      // The PowerShell tool starts programs too: Start-Process, `&`. And
      // runs cargo (card the-target-guard-reads-the-target-dir-flag): with
      // no filter, as PowerShell takes `Cargo` and `CARGO` for it too — the
      // script ends at once on a call with none.
      {
        'matcher': 'PowerShell',
        'hooks': [
          commands,
          ...appLaunch,
          {
            'type': 'command',
            'command': run('guard_shared_target.sh'),
            'timeout': 10,
          },
        ],
      },
    ],
    'PostToolUse': [
      {
        'matcher': 'Edit|Write',
        'hooks': [
          for (final tool in const ['Edit', 'Write'])
            {
              'type': 'command',
              'command': run('guard_memory_size.sh', [index]),
              'if': '$tool($index)',
              'timeout': 10,
            },
        ],
      },
    ],
    'UserPromptSubmit': [
      {
        'hooks': [
          // What other sessions left for this one — at the start of a turn
          // here, and at its end below. Asked of the SERVER on every
          // machine: taking a letter marks it read, and the server is the
          // one hand that writes the board.
          {
            'type': 'command',
            'command': run('session_letters.sh', [
              setup.board,
              boardAddressOf(setup),
              'start',
            ]),
            'timeout': 10,
          },
        ],
      },
    ],
    'SessionStart': [
      {
        'hooks': [
          {
            'type': 'command',
            'command': run('board_up.sh', [setup.board]),
            'timeout': 60,
            'async': true,
            'statusMessage': '보드 서버 확인',
          },
        ],
      },
      // A summary keeps what was done and loses how it is done here.
      {
        'matcher': 'compact',
        'hooks': [
          {
            'type': 'command',
            'command': run('after_compact.sh', [setup.board]),
            'timeout': 10,
          },
        ],
      },
    ],
    'Stop': [
      {
        'hooks': [
          {
            'type': 'command',
            'command': run('board_gate.sh', [setup.board, gateReads]),
            'timeout': 40,
            'statusMessage': '보드 최신인지 확인',
          },
          {
            'type': 'command',
            'command': run('next_card.sh', [
              setup.board,
              boardAddressOf(setup),
            ]),
            'timeout': 10,
            'statusMessage': '다음 카드 확인',
          },
          {
            'type': 'command',
            'command': run('korean_last.sh'),
            'timeout': 10,
          },
          // The control tower's own watch is watched from here, on the
          // machine it runs on.
          if (setup.home == null)
            {
              'type': 'command',
              'command': run('promises_watched.sh', [
                setup.board,
                setup.memory,
              ]),
              'timeout': 10,
            },
          {
            'type': 'command',
            'command': run('guard_memory_conflicts.sh', [setup.memory]),
            'timeout': 10,
            'statusMessage': '메모리 충돌 사본 확인',
          },
          {
            'type': 'command',
            'command': run('session_letters.sh', [
              setup.board,
              boardAddressOf(setup),
              'stop',
            ]),
            'timeout': 10,
            'statusMessage': '다른 세션의 전달 확인',
          },
        ],
      },
    ],
  };
}

/// [existing] as this machine's settings: the hooks written whole, the
/// memory folder, the board's variables and the [machine]'s own
/// ([machineVariables]) set, and everything else kept.
Map<String, dynamic> settingsWith(
  Map<String, dynamic> existing,
  MachineSetup setup, {
  Map<String, String> machine = const {},
}) => {
  ...existing,
  'hooks': hooksFor(setup),
  'autoMemoryDirectory': setup.memory,
  'env': {
    ...?(existing['env'] as Map?)?.cast<String, dynamic>(),
    ...environmentFor(setup),
    ...machine,
  },
};

/// What was asked for on the command line, or why it cannot be done.
({MachineSetup? setup, String? refusal}) setupAsked(
  List<String> args, {
  required String repo,
  required bool away,
}) {
  String? flag(String name) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? slashed(args[i + 1]) : null;
  }

  ({MachineSetup? setup, String? refusal}) refuse(String why) =>
      (setup: null, refusal: 'install: $why');

  final board = flag('--board');
  final memory = flag('--memory');
  final home = flag('--home');
  if (board == null || memory == null) {
    return refuse('--board <폴더> 와 --memory <폴더> 가 있어야 합니다.');
  }
  if (board == memory || board.startsWith('$memory/')) {
    return refuse('보드 폴더는 메모리 폴더와 달라야 합니다 — 보드 폴더는 이 '
        '기계의 것이고(표식 · exe · 비밀값), 메모리 폴더는 다른 기계와 같이 '
        '보는 폴더입니다.');
  }
  if (away && home == null) {
    return refuse('이 클론은 이름이 붙은 기계입니다(anicel.machine) — 보드를 '
        '가진 기계의 주소가 있어야 합니다: --home http://<그 기계>:4321');
  }
  if (!away && home != null) {
    return refuse('이 클론이 보드를 가진 기계입니다(anicel.machine 이 없음) — '
        '--home 은 다른 기계에서만 씁니다.');
  }
  if (home != null && !home.startsWith('http://')) {
    return refuse('--home 은 http://<기계>:4321 꼴의 주소입니다 — 받은 것: '
        '$home');
  }
  return (
    setup: (
      repo: slashed(repo),
      board: board,
      memory: memory,
      home: home,
    ),
    refusal: null,
  );
}

/// The git settings this clone is GIVEN so it can commit: for each of the
/// author's name and address it does not have, the one the trunk's commits
/// carry.
///
/// 2026-10-07, the Surface: a machine nobody has committed from has no
/// author, and git refused the first commit of its first lane (「Author
/// identity unknown」). ⚠️Only what is MISSING, never what is there: a name
/// or an address a person set — in this clone or for the whole machine — is
/// theirs. And the trunk's own, not one written here: every commit this
/// machine sends is rebased onto that trunk, and a second address in its
/// history is one more thing published.
Map<String, String> authorGiven({
  required String name,
  required String email,
  required String trunkName,
  required String trunkEmail,
}) => {
  if (name.trim().isEmpty && trunkName.trim().isNotEmpty)
    'user.name': trunkName.trim(),
  if (email.trim().isEmpty && trunkEmail.trim().isNotEmpty)
    'user.email': trunkEmail.trim(),
};

/// Where a clone may hold the trunk, the first it has being asked for the
/// author. ↩️`master` alone until 2026-12-29: the Mac was cloned with
/// `--branch`, which makes that branch and no other, so the trunk stood only
/// where its remote keeps it, and the clone was given no author.
const kTrunkRefs = ['master', 'origin/master'];

/// The name and address the trunk's newest commit carries, where [newestOf]
/// answers a ref with those two, a line each, and with nothing for a ref the
/// clone does not hold — both empty where it holds no trunk.
({String name, String email}) trunkAuthor(
  String Function(String ref) newestOf,
) {
  for (final ref in kTrunkRefs) {
    final said = const LineSplitter().convert(newestOf(ref));
    if (said.length > 1) return (name: said[0], email: said[1]);
  }
  return (name: '', email: '');
}

void main(List<String> args) {
  final repo = File.fromUri(Platform.script).parent.parent.parent.path;
  final machine = Process.runSync('git', [
    '-C',
    repo,
    'config',
    '--get',
    'anicel.machine',
  ]);
  final name = '${machine.stdout}'.trim();
  final asked = setupAsked(args, repo: repo, away: name.isNotEmpty);
  final setup = asked.setup;
  if (setup == null) {
    stderr.writeln(asked.refusal);
    exit(2);
  }
  if (!File('${setup.memory}/MEMORY.md').existsSync()) {
    stderr.writeln('install: ${setup.memory} 에 MEMORY.md 가 없습니다 — 메모리 '
        '폴더가 아니거나, 동기화가 아직 다 받지 못했습니다.');
    exit(2);
  }

  final file = File(settingsPathOf(setup));
  final before = file.existsSync() ? file.readAsStringSync() : '{}';
  final variables = thisMachinesVariables();
  final settings = settingsWith(
    jsonDecode(before) as Map<String, dynamic>,
    setup,
    machine: variables,
  );
  final after = '${const JsonEncoder.withIndent('  ').convert(settings)}\n';
  if (args.contains('--dry')) {
    stdout.write(after);
    return;
  }

  Directory(setup.board).createSync(recursive: true);
  file.parent.createSync(recursive: true);
  // The file as it was, once: what a person wrote by hand is not thrown away
  // by the first run of a tool.
  final kept = File('${setup.board}/.settings.local.json.before-install');
  if (file.existsSync() && !kept.existsSync()) kept.writeAsStringSync(before);
  file.writeAsStringSync(after);
  String git(List<String> asked) =>
      '${Process.runSync('git', ['-C', setup.repo, ...asked]).stdout}'.trim();
  git(['config', 'core.hooksPath', '.githooks']);
  final trunk = trunkAuthor(
    (ref) => git(['log', '-1', '--format=%an%n%ae', ref, '--']),
  );
  final given = authorGiven(
    name: git(['config', '--get', 'user.name']),
    email: git(['config', '--get', 'user.email']),
    trunkName: trunk.name,
    trunkEmail: trunk.email,
  );
  for (final entry in given.entries) {
    git(['config', '--local', entry.key, entry.value]);
  }

  File(
    '${setup.board}/$kInstalledRecord',
  ).writeAsStringSync(
    installedRecord(setup, Platform.script.toFilePath()),
  );

  stdout.writeln('install: ${file.path}');
  stdout.writeln('  이 기계      ${name.isEmpty ? '보드를 가진 기계' : name}');
  stdout.writeln('  보드 폴더    ${setup.board}');
  stdout.writeln('  메모리 폴더  ${setup.memory}');
  stdout.writeln('  보드 주소    ${boardAddressOf(setup)}');
  for (final variable in variables.entries) {
    stdout.writeln('  ${variable.key.padRight(11)} ${variable.value}');
  }
  if (given.isNotEmpty) {
    stdout.writeln('  커밋 작성자  ${given.values.join(' · ')} — 이 클론에 '
        '없어서, 본진의 커밋과 같은 것을 이 클론에만 넣었습니다.');
  }
  if (setup.home != null &&
      !File('${setup.board}/.board-token').existsSync()) {
    stdout.writeln('⚠️비밀값 파일이 아직 없습니다 — 보드를 가진 기계의 보드 '
        '폴더에 있는 `.board-token` 을 이 자리에 복사하세요: '
        '${setup.board}/.board-token');
  }
  stdout.writeln('새로 여는 세션부터 적용됩니다.');
}
