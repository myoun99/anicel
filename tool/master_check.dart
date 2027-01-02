// What landed on master since the last check, run wide once — and, when it
// is red, which landing made it so.
//
// 🗣️유저 2026-10-20, tests-crowd-the-machine-Q8 「나눈다 — 착지 전엔 가까운
// 테스트, 착지 뒤엔 관제가 묶어 넓게 + 범인 찾기」: a lane runs the tests
// near its change before it lands (`affected_tests`); after, the 관제 runs
// this — every landing since the last check together, with the wide
// selection, once. A red is walked back over those landings to the one
// that made it, for the 관제 to put on that lane's card. 「우리 병렬작업하는데
// 문제없나?」 — `lane.sh` lands one lane at a time, so the landings since a
// check are one stretch of master, and halving the stretch finds the
// landing.
//
// It runs in a lane of its own ([kCheckLane]), moved from commit to commit
// and given each one's packages — never in the main checkout,
// whose files `lane.sh land` moves while a run would be reading them.
//
// What it keeps, in [machineCacheFolder]:
//   master_check.tsv  `checked` — the master the last check ran on, and
//                     `green` — the last master it found no red on: a
//                     bundle PR goes up to it and no further (Q8)
//   master_reds.tsv   each red file → the landing that made it red, until
//                     a check finds it green; a lane's own run does not
//                     hold its verdict back on one its master carries
//                     (`affected_tests`)
//   near_misses.tsv   each red the near run let through → how many
//                     imports from the landing's change it stood — what
//                     [kNearImports] is set by
//
// Usage:
//   bash tool/run.sh master_check          # check what landed since
//   bash tool/run.sh master_check --list   # say what it keeps, run nothing
//   bash tool/run.sh master_check --when-free
//
// 🆕`--when-free` IS THE ONE A LANDING LEAVES BEHIND IT (관제 2027-01-01,
// card bundles-leave-by-the-clock): nobody asks for it and nobody waits, so
// it stands at the line's end and takes what the others leave
// (`Standing.last` in test_queue.dart) — by day a little, by night all.
// ⛔It is not begun again for a landing that comes meanwhile: it ends what it
// began, and goes on with the master it then finds — or no day would see
// one end. ↩️It was asked by hand till then, at the line's head: that
// evening it held six suites for four and a half thousand files while every
// session's tests stood behind it, and was called off.
// A check asked by hand beside it calls it to the head, and waits for it
// ([kHurryFile]): a build goes out up to what it finds.

import 'dart:convert';
import 'dart:io';

import 'bash_executable.dart';
import 'import_graph.dart';
import 'process_tree.dart';
import 'say_on_board.dart';
import 'test_queue.dart';
import 'test_seconds.dart';
import 'whole_run.dart';

/// The lane the check runs in.
const kCheckLane = 'master-check';

/// The lane the wide run's second compiler runs in — moved to the same
/// commit, and handed half of each crowd batch's suites (`affected_tests
/// --twin`; its `runInBatches` has why). The walk back runs one compiler: its
/// runs are a few files each.
const kTwinLane = 'master-check-twin';

/// What every `affected_tests` the check makes — the wide run and each one
/// that walks a red back — says, to stand at the head of the machine's line.
///
/// 🗣️유저 2026-10-22, tests-crowd-the-machine-Q18 「맨 앞에 세우고, 칸 몫은
/// 지금 법대로」 (「빌드는 애초에 대기열 끝에 안 서고 제일 앞으로 끼워넣게」):
/// the build waits on this check, and that morning it waited four hours
/// behind the lanes' runs (`waitingInTurn` in `test_queue.dart`).
/// ↩️Its share is no longer anyone's: two thirds beside another run (유저
/// 2026-11-20, the-wide-check-takes-five-hours-Q1 — `wideCheckShare`).
const kWideCheckStandsFirst = '--first-in-line';

/// What they say in its place where nobody asked for the check.
const kWideCheckStandsLast = '--when-free';

/// A red the check found by itself is a card of its own, named by this and
/// the master it was found on.
const kWideRedCard = 'the-wide-check-is-red-at';

/// A landing on master: the commit it left master at, and the lane's name.
typedef Landing = ({String sha, String name});

/// The landings in [stretch] — master's commits since the last check,
/// oldest first — as [reflog] (`git reflog show --format=%H%x09%gs master`)
/// names them. The last commit is always one: whatever moved master there.
List<Landing> landingsIn(List<String> stretch, String reflog) {
  final names = <String, String>{};
  for (final line in const LineSplitter().convert(reflog)) {
    if (line.split('\t') case [final sha, final subject]) {
      names.putIfAbsent(sha, () => laneOf(subject));
    }
  }
  return [
    for (final (i, sha) in stretch.indexed)
      if (names.containsKey(sha) || i == stretch.length - 1)
        (sha: sha, name: names[sha] ?? 'master'),
  ];
}

/// The lane a reflog [subject] names (`merge work/<lane>: Fast-forward`),
/// or the subject itself when it names none.
String laneOf(String subject) =>
    RegExp(r'^merge work/([^:\s]+):').firstMatch(subject)?.group(1) ??
    subject;

/// Which of [count] landings turned each of [reds] red: the first whose
/// tip it is red at. Each is red at the last landing and is taken as green
/// before the first; [redsAt] runs files at a landing's tip and says which
/// were red. Halving keeps each file's own stretch, so reds that different
/// landings made part on the way.
Future<Map<String, int>> culprits(
  Set<String> reds,
  int count,
  Future<Set<String>> Function(int landing, Set<String> files) redsAt,
) async {
  final found = <String, int>{};
  // Green at [lo] (-1: before the first landing), red at [hi].
  Future<void> walk(Set<String> files, int lo, int hi) async {
    if (hi - lo == 1) {
      for (final file in files) {
        found[file] = hi;
      }
      return;
    }
    final mid = (lo + hi) ~/ 2;
    final red = await redsAt(mid, files);
    final already = files.intersection(red);
    if (already.isNotEmpty) await walk(already, lo, mid);
    final notYet = files.difference(red);
    if (notYet.isNotEmpty) await walk(notYet, mid, hi);
  }

  if (reds.isNotEmpty) await walk(reds, -1, count - 1);
  return found;
}

/// What the check keeps on this machine, in [folder].
class MasterRecords {
  MasterRecords(String folder)
    : _check = File('$folder/master_check.tsv'),
      _reds = File('$folder/master_reds.tsv'),
      _words = File('$folder/master_red_words.tsv'),
      _misses = File('$folder/near_misses.tsv');

  /// The records of this machine, or null when it names no folder.
  static MasterRecords? of(Map<String, String> environment) {
    final folder = machineCacheFolder(environment);
    return folder == null ? null : MasterRecords(folder);
  }

  final File _check;
  final File _reds;
  final File _words;
  final File _misses;

  Map<String, String> _read(File file) {
    try {
      return file.existsSync() ? readPairs(file.readAsStringSync()) : {};
    } on FileSystemException {
      return {};
    }
  }

  /// The master the last check ran on.
  String? get checked => _read(_check)['checked'];

  /// The last master the check found no red on.
  String? get green => _read(_check)['green'];

  /// Each file red on master → the landing that made it red.
  Map<String, Landing> get reds => {
    for (final MapEntry(:key, :value) in _read(_reds).entries)
      if (value.split(' ') case [final sha, final name])
        key: (sha: sha, name: name),
  };

  /// What each file red on master is red with there ([redWords]).
  Map<String, Set<String>> get words => {
    for (final MapEntry(:key, :value) in _read(_words).entries)
      key: {...(jsonDecode(value) as List).cast<String>()},
  };

  /// Each red the near run let through (`<landing sha> <file>`) → how far
  /// it stood, or `-` when no import reached it.
  Map<String, String> get misses => _read(_misses);

  /// Keeps a check of [checked]: its [reds], the [words] each is red with,
  /// and [checked] as green when there are none and [android] is not red.
  void keep({
    required String checked,
    required Map<String, Landing> reds,
    Map<String, Set<String>> words = const {},
    bool android = true,
  }) {
    updatePairs(_reds, (_) => {
      for (final MapEntry(:key, :value) in reds.entries)
        key: '${value.sha} ${value.name}',
    });
    updatePairs(_words, (_) => {
      for (final MapEntry(:key, :value) in words.entries)
        if (reds.containsKey(key)) key: jsonEncode([...value]),
    });
    updatePairs(_check, (known) => {
      ...known,
      'checked': checked,
      if (reds.isEmpty && android) 'green': checked,
    });
  }

  /// Adds [found] — each missed red (`<landing sha> <file>`) → its distance.
  void noteMisses(Map<String, String> found) =>
      updatePairs(_misses, (known) => {...known, ...found});
}

/// The landing [file] is red on master since, when [carries] says this
/// checkout holds that landing and the file is red here with nothing it is
/// not red with there: each of [words] — its red tests, by name and reason
/// ([redWords]) — is among master's. Then it is a red the checkout's own
/// change did not make (🗣️Q8: 「master 에 이미 있는 빨강은 목록으로 표시해 다른 레인의 착지
/// 전 검사가 남의 빨강으로 막히지 않게」, 관제's answer the user took).
///
/// ↩️The file alone was asked (관제 2027-01-02: 「파일이 아니라 시험의 이름과
/// 실패의 말로 견주어야」): that morning one file held a red of master's, 318
/// pixels off, and two of the lane that stood at the gate, 404 and 948.
Landing? redOnMaster(
  String file,
  Iterable<String> words,
  MasterReds master,
  bool Function(String sha) carries,
) {
  final landing = master.reds[file];
  if (landing == null || !carries(landing.sha) || words.isEmpty) return null;
  final there = master.words[file] ?? const <String>{};
  return words.every(there.contains) ? landing : null;
}

/// What is red on master: each file's landing, and what it is red with.
typedef MasterReds = ({
  Map<String, Landing> reds,
  Map<String, Set<String>> words,
});

/// How many imports from [test] the first of [changed] stands — by its
/// own reach within that many ([Reaches]) — or null when none is reached.
int? importsAway(
  String test,
  Set<String> changed,
  Map<String, Set<String>> imports,
  String Function(String path) read,
) {
  var reached = -1;
  for (var within = 0; ; within++) {
    final reach = Reaches(imports, read, within: within).of(test);
    if (reachesAny(reach, changed)) return within;
    if (reach.files.length == reached) return null;
    reached = reach.files.length;
  }
}

Future<void> main(List<String> args) async {
  endWhatThisStartsWithIt();
  final records = MasterRecords.of(Platform.environment);
  if (records == null) {
    stderr.writeln('master_check: this machine names no folder to keep in.');
    exit(2);
  }
  if (args.contains('--list')) {
    _describe(records).forEach(stdout.writeln);
    return;
  }
  final root = _mainCheckout();
  final whenFree = args.contains(kWideCheckStandsLast);
  var lock = _lockFor(root);
  if (lock == null && whenFree) {
    _say('a check runs already — it goes on to what landed since.');
    return;
  }
  final hurry = switch (queueFolder(Platform.environment)) {
    final folder? => File('${folder.path}/$kHurryFile'),
    null => null,
  };
  if (lock == null) {
    _say('a check runs already — called to the head of the line.');
    hurry?.writeAsStringSync('$pid');
    while ((lock = _lockFor(root)) == null) {
      await Future<void>.delayed(const Duration(seconds: 5));
    }
  }
  var code = 1;
  try {
    if (hurry != null && hurry.existsSync()) hurry.deleteSync();
    code = whenFree
        ? await _whileItMoves(root, records)
        : await _check(root, records);
  } on _Unfinished catch (e) {
    _say('⚠️the check did not finish — ${e.why}. Nothing was kept.');
  }
  lock!.closeSync();
  exit(code);
}

/// Checks until master stands where the last check left it: what lands while
/// one runs is the next one's.
Future<int> _whileItMoves(String root, MasterRecords records) async {
  var code = 0;
  while (_git(root, ['rev-parse', 'master']) != records.checked) {
    code = await _check(root, records, stands: kWideCheckStandsLast);
    if (code == 2) return code;
  }
  return code;
}

Future<int> _check(
  String root,
  MasterRecords records, {
  String stands = kWideCheckStandsFirst,
}) async {
  final head = _git(root, ['rev-parse', 'master']);
  final checked = records.checked ?? _git(root, ['rev-parse', 'origin/master']);
  if (head == checked) {
    _say('master is where the last check left it (${_short(head)}).');
    return 0;
  }
  final stretch = _lines(
    _git(root, ['rev-list', '--reverse', '$checked..$head']),
  );
  if (stretch.isEmpty) {
    _say('master (${_short(head)}) is behind the last check '
        '(${_short(checked)}) — nothing landed to check.');
    return 2;
  }
  // The check before goes first: a red no landing made — red before the
  // stretch, where the last check did not run it — is found there, and no
  // lane is named for it.
  final landings = [
    (sha: checked, name: 'before ${_short(checked)}'),
    ...landingsIn(
      stretch,
      _git(root, ['reflog', 'show', '--format=%H%x09%gs', 'master']),
    ),
  ];
  _say('${landings.length - 1} landing(s) since ${_short(checked)}: '
      '${landings.skip(1).map((l) => l.name).join(', ')}.');

  final lane = await _laneAt(root, head);
  final twin = await _laneAt(root, head, name: kTwinLane);
  final known = records.reds;
  final android = _androidAt(root, head);
  final said = File('${Directory.systemTemp.path}/master-check-$pid.words');
  final red = await _redsAt(root, lane, stands, [
    '--red-words',
    said.path,
    '--wide',
    '--base',
    checked,
    '--twin',
    twin,
    ...known.keys.where((file) => File('$lane/$file').existsSync()),
  ]);
  final words = wordsRead(said.readAsStringSync());
  said.deleteSync();
  final fresh = red.difference(known.keys.toSet());
  final away = _distances(lane, fresh);
  final found = await culprits(fresh, landings.length, (i, files) async {
    final at = await _laneAt(root, landings[i].sha);
    return _redsAt(root, at, stands, [
      for (final file in files)
        if (File('$at/$file').existsSync()) file,
    ]);
  });

  final reds = {
    for (final file in red) file: known[file] ?? landings[found[file]!],
  };
  final misses = {
    for (final MapEntry(key: file, value: i) in found.entries)
      if (i > 0)
        '${landings[i].sha} $file':
            '${away(file, _changedBy(root, landings[i - 1].sha, landings[i].sha)) ?? '-'}',
  };
  final compiles = await android;
  records
    ..keep(checked: head, reds: reds, words: words, android: compiles)
    ..noteMisses(misses);
  for (final file in known.keys) {
    if (!red.contains(file)) _say('✅green again: $file');
  }
  for (final file in fresh) {
    final landing = reds[file]!;
    final far = misses['${landing.sha} $file'];
    _say('🔴$file — red since ${landing.name} (${_short(landing.sha)})'
        '${far == null ? '' : ', $far import(s) from its change'}');
  }
  if (stands == kWideCheckStandsLast && (fresh.isNotEmpty || !compiles)) {
    sayOnBoard(
      wideRedLine(head, {
        for (final file in fresh) file: reds[file]!,
      }, compiles),
      _say,
      root: root,
    );
  }
  if (!compiles) {
    _say("🔴the engine's tests do not compile for Android at "
        '${_short(head)} — asked again by: '
        'bash tool/lane.sh engine android');
  }
  _say(reds.isEmpty && compiles
      ? 'GREEN through ${_short(head)} — a bundle PR may go up to it.'
      : 'RED — ${reds.length} file(s)${compiles ? '' : ' and Android'}; the last green master is '
          '${_short(records.green ?? '(none)')}.');
  return reds.isEmpty && compiles ? 0 : 1;
}

/// What the board is told of a check nobody waited for that went red at
/// [head]: each file of [reds] under the landing that made it so, to the
/// control tower. ⛔A green says nothing there: `--list` has it.
Map<String, Object> wideRedLine(
  String head,
  Map<String, Landing> reds,
  bool compiles,
) {
  final byLanding = <String, List<String>>{};
  for (final MapEntry(key: file, value: landing) in reds.entries) {
    byLanding
        .putIfAbsent('${landing.name} (${_short(landing.sha)})', () => [])
        .add('`$file`');
  }
  return {
    'kind': 'item',
    'id': '$kWideRedCard-${_short(head)}',
    'title': '착지 뒤의 넓은 검사가 빨강을 찾았다',
    'at': '할 일',
    'owner': '관제',
    'from': '보드/인프라',
    'to': '관제',
    'note': '🔴넓은 검사가 ${_short(head)} 에서 빨강을 찾았다. '
        '${[
          for (final MapEntry(:key, :value) in byLanding.entries)
            '**$key** 의 착지부터: ${value.join(' · ')}',
          if (!compiles) '안드로이드로 엔진 시험이 지어지지 않는다',
        ].join('. ')}. 그 착지의 주인이 고친다.',
  };
}

/// Whether the engine's tests compile for Android at [sha] — what a landing
/// asks itself only of a lane that touched Android's own
/// (tool/landing_steps.tsv, `android-after`). It runs beside the tests: one
/// compile, in the landing's own place. True on a machine that names none.
Future<bool> _androidAt(String root, String sha) async {
  final folder = machineCacheFolder(Platform.environment);
  if (folder == null || !File('$folder/landing_place').existsSync()) {
    _say('⚠️no landing_place here: Android was not asked.');
    return true;
  }
  final run = await Process.start(
    bashExecutable,
    ['tool/lane.sh', 'engine', 'android', sha],
    workingDirectory: root,
    mode: ProcessStartMode.inheritStdio,
  );
  return await run.exitCode == 0;
}

/// How far each of [reds] stands from a change ([importsAway]), asked of
/// the graph of [lane] as it is now — before the walk moves it.
int? Function(String file, Set<String> changed) _distances(
  String lane,
  Set<String> reds,
) {
  if (reds.isEmpty) return (_, _) => null;
  final was = Directory.current;
  Directory.current = lane;
  try {
    final imports = buildImportGraph(roots: kGraphRoots);
    final texts = {
      for (final file in imports.keys)
        if (!file.startsWith('lib/')) file: File(file).readAsStringSync(),
    };
    return (file, changed) =>
        importsAway(file, changed, imports, (path) => texts[path] ?? '');
  } finally {
    Directory.current = was;
  }
}

/// The files changed from [from] to [to].
Set<String> _changedBy(String root, String from, String to) =>
    _lines(_git(root, ['diff', '--name-only', from, to])).toSet();

/// The files `affected_tests` found red in [lane] with [args] — run once
/// more and still red, and not quarantined.
Future<Set<String>> _redsAt(
  String root,
  String lane,
  String stands,
  List<String> args,
) async {
  final out = File('${Directory.systemTemp.path}/master-check-$pid.reds');
  if (out.existsSync()) out.deleteSync();
  final run = await Process.start(
    bashExecutable,
    [
      '$root/tool/run.sh', 'affected_tests', stands, //
      '--reds-to', out.path, ...args,
    ],
    workingDirectory: lane,
    // It is the wide run the lanes leave to it (whole_run.dart).
    environment: const {kWholeReason: 'master_check — 착지 뒤의 넓은 검사'},
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await run.exitCode;
  if (!out.existsSync()) {
    throw _Unfinished('affected_tests stopped (exit $code) before its verdict');
  }
  final reds = _lines(out.readAsStringSync()).toSet();
  out.deleteSync();
  return reds;
}

/// The check's lane, moved to [sha] with that commit's packages. ↩️And
/// its C engine, built there from that commit's C, till the C went
/// (2026-11-13): a commit from before it runs its C pins against no
/// engine, and they skip.
Future<String> _laneAt(
  String root,
  String sha, {
  String name = kCheckLane,
}) async {
  final lane = _lanePath(root, name);
  if (!File('$lane/.git').existsSync()) {
    await _bash(root, ['tool/lane.sh', 'open', name]);
  }
  if (_git(lane, ['status', '--porcelain']).isNotEmpty) {
    throw _Unfinished('$lane holds changes nobody committed');
  }
  final was = _git(lane, ['rev-parse', 'HEAD']);
  if (was != sha) _git(lane, ['checkout', '--quiet', '--detach', sha]);
  final packages = Process.runSync('git', [
    '-C', lane, 'diff', '--quiet', was, sha, '--', 'pubspec.yaml',
    'pubspec.lock', //
  ]);
  if (packages.exitCode != 0) {
    await _run('flutter', ['pub', 'get'], lane, shell: true);
  }
  return lane;
}

String _lanePath(String root, String name) =>
    '$root/.claude/worktrees/lane-$name';

Future<void> _bash(String root, List<String> args) =>
    _run(bashExecutable, args, root);

Future<void> _run(
  String exe,
  List<String> args,
  String where, {
  bool shell = false,
}) async {
  final run = await Process.start(
    exe,
    args,
    workingDirectory: where,
    // `flutter` is a .bat on Windows, which only a shell runs.
    runInShell: shell && Platform.isWindows,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await run.exitCode;
  if (code != 0) throw _Unfinished('$exe ${args.join(' ')} exit $code');
}

/// The main checkout: where master is, whichever checkout this runs from.
String _mainCheckout() {
  final common = _git('.', [
    'rev-parse', '--path-format=absolute', '--git-common-dir', //
  ]).replaceAll('\\', '/');
  return common.endsWith('/.git')
      ? common.substring(0, common.length - '/.git'.length)
      : common;
}

/// This machine's one check at a time: a lock the running check holds
/// until it ends, however it ends.
///
/// 🚨WHOEVER TAKES IT CLOSES IT WHEN ALL IT AWAITS IS OVER. What nobody
/// reads again the collector takes, and the file's finalizer closes it, its
/// lock with it. ↩️2027-01-02: the check never read it again, and nine
/// minutes in a second one stood in the line for the same checkout
/// (🔬compiled as the tools are, one collection lets the second in at once).
RandomAccessFile? _lockFor(String root) {
  final file = File('$root/.claude/worktrees/.master-check.lock')
    ..parent.createSync(recursive: true);
  final lock = file.openSync(mode: FileMode.append);
  try {
    lock.lockSync(FileLock.exclusive);
    return lock;
  } on FileSystemException {
    lock.closeSync();
    return null;
  }
}

List<String> _describe(MasterRecords records) => [
  'checked: ${records.checked ?? '(never — the next check starts from origin/master)'}',
  'green:   ${records.green ?? '(none yet)'}',
  for (final MapEntry(:key, :value) in records.reds.entries)
    '🔴$key — red since ${value.name} (${_short(value.sha)})',
  for (final MapEntry(:key, :value) in records.misses.entries)
    'missed: $key — $value import(s) away',
];

String _git(String where, List<String> args) {
  final result = Process.runSync('git', ['-C', where, ...args]);
  if (result.exitCode != 0) {
    throw _Unfinished('git ${args.join(' ')}: ${result.stderr}'.trim());
  }
  return (result.stdout as String).trim();
}

List<String> _lines(String text) => [
  for (final line in const LineSplitter().convert(text))
    if (line.trim().isNotEmpty) line.trim(),
];

String _short(String sha) => sha.length > 9 ? sha.substring(0, 9) : sha;

void _say(String message) => stdout.writeln('[master_check] $message');

class _Unfinished implements Exception {
  _Unfinished(this.why);
  final String why;
}
