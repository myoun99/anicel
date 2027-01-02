import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// Ends the process [pid] and every process under it — [treeIn]'s walk of
/// the machine's table, the one the watches below and the stuck stacks
/// take — and returns them: `flutter test` runs its testers two and three
/// processes down, and ending the shell alone leaves them holding the
/// machine. All of one look, [pid] and those above first: a process ended
/// before its children is not walked again, so none of them leaves the cut
/// for init's care. [stillStanding] says what of them did not go.
///
/// ↩️Till 2026-11-24 each OS walked its own way — Windows `taskkill /T`, and
/// off it `pkill -P`, the shell's own children alone. 🔬PR 1503 and 1504's
/// Linux shards (card release-2026-11-24): every batch cut for its silence
/// left its two testers running — the runner's 「Terminate orphan process」
/// lines at the job's end were two a cut, 1504 shard 5 four of two cuts,
/// shard 0 six of three, 1503 shard 4 two of one — and the files run again
/// alone, to tell whose the stop was, ran beside them.
/// ⚠️What a process starts between the look and its end is not in the look,
/// as it was not in `taskkill /T`'s, which looked once too: a batch cut for
/// its silence starts none.
List<ProcessRow> cutTree(
  int pid, {
  List<ProcessRow> Function() read = readProcessTable,
  void Function(int pid) end = _end,
}) {
  final tree = treeIn(read(), pid);
  end(pid);
  for (final row in tree) {
    if (row.pid != pid) end(row.pid);
  }
  return tree;
}

void _end(int pid) => Process.killPid(pid, ProcessSignal.sigkill);

/// What of [cut] still runs after [looks] looks [every] apart at most —
/// none where the cut took ([cutTree]); three seconds for each to go, as
/// it stands. A row is the one cut where its number, its start and its name
/// all are: a number given again is another process.
Future<List<ProcessRow>> stillStanding(
  List<ProcessRow> cut, {
  List<ProcessRow> Function() read = readProcessTable,
  int looks = 30,
  Duration every = const Duration(milliseconds: 100),
}) async {
  bool same(ProcessRow a, ProcessRow b) =>
      a.pid == b.pid && a.born == b.born && a.name == b.name;
  var left = cut;
  for (var look = 0; look < looks && left.isNotEmpty; look += 1) {
    if (look > 0) await Future<void>.delayed(every);
    final table = read();
    left = [
      for (final row in left)
        if (table.any((now) => same(now, row))) row,
    ];
  }
  return left;
}

/// What a cut says of itself: how many it ended, by name, and what of
/// them still runs ([cutTree], [stillStanding]).
String cutSaid(List<ProcessRow> cut, List<ProcessRow> left) {
  final named = <String, int>{};
  for (final row in cut) {
    named[row.name] = (named[row.name] ?? 0) + 1;
  }
  final ended = [
    for (final MapEntry(:key, :value) in named.entries) '$key ×$value',
  ].join(' · ');
  final standing = [for (final row in left) '${row.name} ${row.pid}'];
  return standing.isEmpty
      ? 'the cut ended ${cut.length} process(es) ($ended) — none still runs'
      : '🚨 the cut ended ${cut.length} process(es) ($ended) — still '
            'running: ${standing.join(' · ')}';
}

/// Makes every process this one starts from here on — and every process
/// those start — end when this one ends, however it ends. The job that
/// holds them, or null where none was made; the run goes on either way.
///
/// 🚨A RUN NOBODY WAITS FOR (card
/// a-wide-check-cut-by-an-outer-timeout-leaves-its-runner-running): on
/// 2026-11-13 an outer `timeout` ended `master_check` at 23:57 and it said
/// 「stopped」, while the `affected_tests` it had started at 19:57 was still
/// launching batch 27 at 00:30 — holding the machine's line and the engine
/// hook's turn for a verdict nobody would read, beside a second check in
/// the same worktree. ⇒ Not a [cutTree] on the way out: a process that is
/// killed says no last words. The operating system ends them — a job that
/// kills its processes when its last handle closes, and this process holds
/// its only handle (not one a child inherits).
///
/// ⛔NO WAY OUT OF IT, not even for a process that asks to break away —
/// measured 2026-11-14 on the main PC: with breakaway allowed, the program
/// a bash `exec`ed (as `run.sh` does) left the job and outlived a starter
/// that was killed, the bash itself going with the job. A detached start
/// (`ProcessStartMode.detached`) is still made inside it, and ends with it.
/// ⚠️Off Windows nothing is made — there a tool takes its shell's place
/// (`run.sh` execs it), and a shell's or a `timeout`'s signal reaches the
/// process group the run is in.
int? endWhatThisStartsWithIt() {
  if (!Platform.isWindows) return null;
  final job = _createJob(nullptr, nullptr);
  if (job == 0) return null;
  final limits = calloc<_JobLimits>();
  try {
    limits.ref.basic.flags = _killOnJobClose;
    final made =
        _setJobInformation(
              job,
              _extendedLimitInformation,
              limits,
              sizeOf<_JobLimits>(),
            ) !=
            0 &&
        _assignToJob(job, _thisProcess) != 0;
    if (made) return job;
    _closeHandle(job);
    return null;
  } finally {
    calloc.free(limits);
  }
}

/// Lowers this process to Idle, and with it everything it starts from here
/// on: Windows gives an Idle parent's class to its children. Off Windows it
/// lowers nothing. Whether it runs at Idle now — or, where a land that holds
/// its turn started it ([kLandsTurn]), one class up: 🗣️유저 2027-01-01
/// (bundles-leave-by-the-clock-Q1 「착지만 한 단계 올리고」), and
/// tool/at_idle.sh has what was measured. ⚠️Those are the two places.
///
/// 🗣️유저 2026-09-24 「PC 굳히지 말 것」: every suite a tool of ours starts
/// runs at Idle, whoever started the tool. ↩️Each asked for itself, and
/// test_queue did not: what a session gave the line by hand ran at the
/// session's Normal, and beside a Normal suite an Idle one waits past 30 s
/// for the graphics driver (card an-engine-test-waits-30-s-for-the-
/// adapters-under-load). ↩️Asked of PowerShell till 2026-12-25, a program
/// started for one call.
bool runAtIdle() {
  if (!Platform.isWindows) return false;
  final wanted = classFor(Platform.environment);
  _setPriorityClass(_thisProcess, wanted);
  return _priorityClass(_thisProcess) == wanted;
}

/// The variable a land hands what it runs while it holds its turn
/// (`land_turn`, tool/lane.sh).
const kLandsTurn = 'LANE_LAND_TURN';

/// The priority class a tool of ours takes in [environment] ([runAtIdle]).
int classFor(Map<String, String> environment) =>
    (environment[kLandsTurn] ?? '').isEmpty ? _idleClass : _belowNormalClass;

/// The GB free on the drive that holds [folder], to this user — or null
/// where it cannot be told, off Windows among them.
double? freeDiskGb(String folder) {
  if (!Platform.isWindows) return null;
  final path = folder.toNativeUtf16();
  final free = calloc<Uint64>();
  try {
    return _freeOnDrive(path, free, nullptr, nullptr) == 0
        ? null
        : free.value / (1 << 30);
  } finally {
    calloc.free(path);
    calloc.free(free);
  }
}

/// The real memory free now, in MB — or null where it cannot be told, off
/// Windows among them.
int? freeMemoryMb() {
  if (!Platform.isWindows) return null;
  final now = calloc<_MemoryNow>()..ref.size = sizeOf<_MemoryNow>();
  try {
    return _memoryNow(now) == 0 ? null : now.ref.free ~/ (1 << 20);
  } finally {
    calloc.free(now);
  }
}

/// One process of the machine, as [readProcessTable] found it: what it has
/// committed in [bytes] (the figure the machine runs out of), when it began
/// in [born], which only ever orders two rows of one table, the CPU it has
/// spent in [cpu], in 100-nanosecond ticks, and the [priority] its threads
/// begin at, as Windows lists it — each 0 where it cannot be read.
typedef ProcessRow = ({
  int pid,
  int parent,
  int born,
  String name,
  int bytes,
  int cpu,
  int priority,
});

/// What a process at [priority] is called beside its name: nothing at Idle,
/// where every run of the machine's line stands ([runAtIdle]), and nothing
/// where it is not known.
///
/// 🔍WHO STOOD ABOVE US (card an-engine-test-waits-30-s-for-the-adapters-
/// under-load): a suite at Idle waits past 30 s for the graphics driver
/// beside a process at Normal, and not beside another at Idle. On 2026-12-25
/// it came back on the Surface with 8:47 of `rustc` beside the batch, and
/// which of the two that was nobody could say after.
String standingOf(int priority) => switch (priority) {
  <= _idleBase => '',
  < _normalBase => ' below Normal',
  _normalBase => ' at Normal',
  _ => ' above Normal',
};

const _idleBase = 4;
const _normalBase = 8;

const _gib = 1 << 30;

/// The most one process of a test run may commit.
///
/// ⚖️MEASURED 2026-11-09 on the main PC, each process's peak commit as
/// Windows keeps it, through a green `affected_tests --all --no-cache` and
/// what the machine's other sessions ran beside it: of 5,672 testers the
/// largest reached 3.79 GB, the next 3.29 and 2.18, and the compiler under
/// them 1.60. Twice the largest, rounded up, against the 22 GB of the night
/// this was written for. A test that truly needs more is named when it is
/// cut, and raises this with a measurement of its own.
const kMostOneProcessCommits = 8 * _gib;

/// How often a run's memory is read.
const kLookAtMemory = Duration(seconds: 2);

/// Ends the test run at [_pid] the moment one of its processes commits more
/// than [_cap], and says so in [outgrew].
///
/// 🚨WHILE IT RUNS (card a-tester-grew-to-23-gb-and-took-the-desktop-down):
/// `flutter_room` measures before a launch, and on 2026-11-09 three testers
/// launched into plenty grew to 22 GB each until `dwm.exe` died of
/// STATUS_FATAL_MEMORY_EXHAUSTION and the desktop went black, with no time
/// limit having cut them by then.
///
/// ⚖️ONE PROCESS, NOT THE RUN'S SUM: a tester is one test file, so what one
/// may take does not change with how many suites the run was given.
class MemoryWatch {
  MemoryWatch(
    this._pid, {
    int cap = kMostOneProcessCommits,
    List<ProcessRow> Function() read = processTableOfLate,
    void Function(int pid) cut = cutTree,
    Duration every = kLookAtMemory,
  }) : _cap = cap,
       _read = read,
       _cut = cut {
    _clock = Timer.periodic(every, (_) => look());
  }

  final int _pid;
  final int _cap;
  final List<ProcessRow> Function() _read;
  final void Function(int pid) _cut;
  late final Timer _clock;

  /// What outgrew the cap, in words — null while nothing has.
  String? outgrew;

  /// Reads the run once, and cuts it if it is past the cap.
  ///
  /// ⚠️NO LATCH: a cut that could not take (`taskkill` is a process to
  /// start, on a machine short of memory) is asked again at the next look.
  /// (↩️[cutTree] starts none since 2026-11-24; a kill can still be refused.)
  void look() {
    final largest = largestInTree(_read(), _pid);
    if (largest == null || largest.bytes <= _cap) return;
    outgrew =
        '${largest.name} (pid ${largest.pid}) reached '
        '${_inGb(largest.bytes)} GB, past the ${_inGb(_cap)} GB one process '
        'of a test run may commit';
    _cut(_pid);
  }

  void stop() => _clock.cancel();
}

String _inGb(int bytes) => (bytes / _gib).toStringAsFixed(1);

/// The largest process under [root] in [table], [root] among them — null
/// when [root] is not in it.
///
/// ⚠️A parent's number outlives the parent and comes round again, so a
/// process older than the one its number now names is not that one's child
/// (the law `flutter_room`'s `_launchersOf` keeps for the walk upwards).
ProcessRow? largestInTree(Iterable<ProcessRow> table, int root) {
  ProcessRow? largest;
  for (final process in treeIn(table, root)) {
    if (largest == null || process.bytes > largest.bytes) largest = process;
  }
  return largest;
}

/// [root] and every process under it in [table] — none when [root] is not
/// in it ([largestInTree] has the law of the walk).
List<ProcessRow> treeIn(Iterable<ProcessRow> table, int root) {
  final children = <int, List<ProcessRow>>{};
  ProcessRow? top;
  for (final row in table) {
    children.putIfAbsent(row.parent, () => []).add(row);
    if (row.pid == root) top = row;
  }
  if (top == null) return const [];
  final tree = [top];
  final seen = {top.pid};
  final ahead = [top];
  while (ahead.isNotEmpty) {
    final process = ahead.removeLast();
    for (final child in children[process.pid] ?? const <ProcessRow>[]) {
      if (child.born >= process.born && seen.add(child.pid)) {
        ahead.add(child);
        tree.add(child);
      }
    }
  }
  return tree;
}

/// What [CpuWatch] saw spent: the watched tree's own and the rest's, each
/// by name, most first.
///
/// 🔍ITS OWN BY NAME TOO (the-wide-check-takes-five-hours, 2026-11-20): the
/// wide check of 11-20 spent ten CPU-seconds a file in its heavy batches
/// and its light ones alike — a cost of the file, not of its tests — and
/// one sum could not say whether the compiler, the tool or the testers
/// spent it, which is what decides the next cut.
///
/// [busy] is what the whole machine spent, naught where that is not known.
/// 🔍The names never come to it: a process the table may not open is none of
/// them, nor one that began and ended between two looks. Whether the machine
/// was full is what a suite that waited is read by, and a batch whose names
/// came to 36:33 of the machine's 1:05:33 could not say it (12-25, card
/// an-engine-test-waits-30-s-for-the-adapters-under-load).
typedef CpuSpent = ({
  List<(String, Duration)> ours,
  List<(String, Duration)> others,
  Duration busy,
});

/// All of [named] together.
Duration cpuOf(List<(String, Duration)> named) =>
    named.fold(Duration.zero, (sum, one) => sum + one.$2);

/// What the machine's processes spend of the CPU while a test batch runs,
/// by name, the batch's own tree ([treeIn] of its root) apart.
///
/// 🔍WHAT ELSE RAN (the-wide-check-takes-five-hours, 2026-11-20): at the
/// same nine suites the wide check's batches of 11-15 and 11-16 took two to
/// three times those of 11-18, and what else the machine was doing then
/// could not be named — the line's record counts its own suites only.
///
/// ⚠️IT LOOKS AS OFTEN AS [MemoryWatch], because a tester lives as long as
/// its one test file: a look at the batch's start and end alone would miss
/// every one another run started and ended in between. A process first
/// seen after the first look is counted from naught; one that lived and
/// ended between two looks is missed.
class CpuWatch {
  CpuWatch(
    this._root, {
    List<ProcessRow> Function() read = processTableOfLate,
    int Function() busy = readMachineBusy,
    Duration every = kLookAtMemory,
  }) : _read = read,
       _busy = busy,
       _busyFrom = busy() {
    look();
    _clock = Timer.periodic(every, (_) => look());
  }

  final int _root;
  final List<ProcessRow> Function() _read;
  final int Function() _busy;
  final int _busyFrom;
  late final Timer _clock;
  var _looked = false;
  final _from = <(int, int), int>{};
  final _seen =
      <(int, int), ({String name, int priority, int cpu, bool ours})>{};

  /// Reads the machine once.
  void look() {
    final table = _read();
    final ours = {for (final row in treeIn(table, _root)) row.pid};
    for (final row in table) {
      final key = (row.pid, row.born);
      _from.putIfAbsent(key, () => _looked ? 0 : row.cpu);
      _seen[key] = (
        name: row.name,
        priority: row.priority,
        cpu: row.cpu,
        ours: ours.contains(row.pid) || (_seen[key]?.ours ?? false),
      );
    }
    _looked = true;
  }

  /// Stops looking, and says what was spent: the batch's own and the
  /// rest's, each by name — and by where it stood last ([standingOf]) — most
  /// first.
  CpuSpent stop() {
    _clock.cancel();
    look();
    final ours = <String, int>{};
    final others = <String, int>{};
    for (final MapEntry(:key, value: seen) in _seen.entries) {
      final spent = seen.cpu - _from[key]!;
      if (spent <= 0) continue;
      final side = seen.ours ? ours : others;
      final name = '${seen.name}${standingOf(seen.priority)}';
      side[name] = (side[name] ?? 0) + spent;
    }
    List<(String, Duration)> named(Map<String, int> side) => [
      for (final MapEntry(:key, :value) in side.entries)
        (key, Duration(microseconds: value ~/ 10)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return (
      ours: named(ours),
      others: named(others),
      busy: Duration(microseconds: (_busy() - _busyFrom) ~/ 10),
    );
  }
}

/// How the testers of a batch ended ([EndWatch]): how many were seen to, and
/// those that ended by themselves — each its number, what it left as its exit
/// code and when that was seen.
typedef TesterEnds = ({
  int seen,
  List<({int pid, int code, DateTime at})> byThemselves,
});

/// What `flutter test` leaves as the code of a tester it ends, which is how
/// each of them ends that is well: `dart:io` kills with it on Windows
/// (🔬2026-12-27, all 3,000 of an hour's testers).
const kEndedByTheRunner = -1;

/// The testers a run at [_root] starts, each held from the first look that
/// finds it until it has ended, for its exit code.
///
/// 🔍WHAT ENDED IT (card a-tester-that-vanishes-leaves-its-exit-code): twice
/// — the Surface 2026-12-26 03:54, the main PC 12-27 12:32 — a tester was
/// gone in the middle of a test, and its file's tests all said 「did not
/// complete」. Nothing else said anything: `flutter test` drops the code on
/// Windows whatever it is, and Windows wrote no event and no dump. The code
/// tells a crash (0xc0000005) from an end of its own accord (0) and from a
/// kill from outside.
///
/// ⛔NOT `flutter test -v`, which prints the code: every line of the tool's
/// is then headed `[ +12 ms]`, what a person has to read with what nobody
/// does, and the batch's readers take `+12` for a count of tests.
///
/// ⚠️It judges nothing. A tester that began and ended between two looks is
/// not seen, which [TesterEnds.seen] beside the batch's files tells. And only
/// on Windows: elsewhere `flutter test` says itself how its tester ended.
class EndWatch {
  EndWatch(
    this._root, {
    List<ProcessRow> Function() read = processTableOfLate,
    HeldProcess? Function(int pid) hold = holdProcess,
    Duration every = kLookAtMemory,
  }) : _read = read,
       _hold = hold {
    _clock = Timer.periodic(every, (_) => look());
  }

  static const _tester = 'flutter_tester.exe';

  final int _root;
  final List<ProcessRow> Function() _read;
  final HeldProcess? Function(int pid) _hold;
  late final Timer _clock;
  final _held = <(int, int), HeldProcess>{};
  final _ended = <({int pid, int code, DateTime at})>[];

  /// Holds the testers come since the last look, and lets go of those that
  /// have ended.
  void look() {
    for (final row in treeIn(_read(), _root)) {
      final key = (row.pid, row.born);
      if (row.name != _tester || _held.containsKey(key)) continue;
      if (_hold(row.pid) case final held?) _held[key] = held;
    }
    _held.removeWhere((key, held) {
      final code = held.exitCode();
      if (code == null) return false;
      _ended.add((pid: key.$1, code: code, at: DateTime.now()));
      held.letGo();
      return true;
    });
  }

  /// Stops looking, lets go of every tester, and says how they ended.
  TesterEnds stop() {
    _clock.cancel();
    look();
    for (final held in _held.values) {
      held.letGo();
    }
    _held.clear();
    return (
      seen: _ended.length,
      byThemselves: [
        for (final end in _ended)
          if (end.code != kEndedByTheRunner) end,
      ],
    );
  }
}

/// A process kept hold of: its exit code can be asked after it has ended,
/// null while it runs, until it is let go of.
typedef HeldProcess = ({int? Function() exitCode, void Function() letGo});

/// Takes hold of the process [pid]; null where it cannot be, and off Windows.
///
/// 🔬2026-12-27, Windows 11, `cmd` started and ended: exits of 0, 5 and 259
/// were told as they were left, none before the end, and one `dart:io`
/// killed was told as [kEndedByTheRunner].
HeldProcess? holdProcess(int pid) {
  if (!Platform.isWindows) return null;
  final process = _openProcess(_queryLimited | _synchronize, 0, pid);
  if (process == 0) return null;
  return (
    exitCode: () {
      // ⛔Not told by the code alone: that of a running process, 259, is one
      // a process may leave.
      if (_waitForOne(process, 0) != 0) return null;
      final code = calloc<Int32>();
      try {
        return _exitCode(process, code) == 0 ? null : code.value;
      } finally {
        calloc.free(code);
      }
    },
    letGo: () => _closeHandle(process),
  );
}

/// The machine's processes as one of a run's watches read them last, where
/// that was within half of [kLookAtMemory] — read now, where it was not.
///
/// ↩️Till 2027-01-02 the three watches of a batch ([MemoryWatch], [CpuWatch],
/// [EndWatch]) each read the machine for themselves every two seconds: a
/// fifth of a core for each run on a machine of six hundred processes, a
/// whole one for the runs of an afternoon.
List<ProcessRow> processTableOfLate({
  List<ProcessRow> Function() read = readProcessTable,
}) {
  final last = _lastRead;
  if (last != null && last.since.elapsed < kLookAtMemory ~/ 2) {
    return last.table;
  }
  final table = read();
  _lastRead = (table: table, since: Stopwatch()..start());
  return table;
}

({List<ProcessRow> table, Stopwatch since})? _lastRead;

/// The machine's processes; empty when they cannot be read, for a watch
/// that cannot see must not be what fails a run.
///
/// ⛔NOT POWERSHELL, as `flutter_room` asks once before a launch: that is one
/// to two seconds of CPU and a process to start, every look of every run
/// (the polling `test_queue.dart`'s head records taking down), where this
/// is a few milliseconds and starts nothing on a machine that may be out
/// of memory.
List<ProcessRow> readProcessTable() {
  try {
    if (Platform.isWindows) return _readWindowsTable();
    final asked = Process.runSync('ps', [
      '-A',
      '-o',
      'pid=,ppid=,rss=,time=,stat=,comm=',
    ]);
    return asked.exitCode == 0 ? rowsFromPs(asked.stdout as String) : const [];
  } on Exception {
    return const [];
  }
}

/// The CPU the machine has spent on anything since it started, all its
/// processors together, in [ProcessRow.cpu]'s ticks — 0 where it cannot be
/// read, and off Windows, where nothing has asked for it yet.
int readMachineBusy() {
  if (!Platform.isWindows) return 0;
  final times = calloc<Uint64>(3);
  try {
    if (_systemTimes(times, times + 1, times + 2) == 0) return 0;
    // The idle time, the kernel's — which counts the idle time in — and the
    // user's.
    return times[1] + times[2] - times[0];
  } finally {
    calloc.free(times);
  }
}

final _psRow = RegExp(r'^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)\s+(.+)$');

/// The table out of what `ps` printed. RSS in KB is what it has for
/// [ProcessRow.bytes], and its CPU time for [ProcessRow.cpu]. Off Windows
/// an orphan goes to init, so no number needs [ProcessRow.born] to tell who
/// it means.
///
/// ⛔NO ZOMBIE (state `Z`): it has ended and holds nothing, and waits only
/// for its parent to read how — a cut's [stillStanding] would count it.
/// ↩️Till 2026-11-24 no CPU time was asked of `ps`, and every row's was 0:
/// a Linux CI batch said 「its own 0:00, beside it 0:00」 with four cores
/// busy, and could not name who held them (card release-2026-11-24).
List<ProcessRow> rowsFromPs(String text) => [
  for (final line in const LineSplitter().convert(text))
    if (_psRow.firstMatch(line) case final found?)
      if (!found[5]!.startsWith('Z'))
        (
          pid: int.parse(found[1]!),
          parent: int.parse(found[2]!),
          born: 0,
          name: found[6]!,
          bytes: int.parse(found[3]!) * 1024,
          cpu: cpuTicksOf(found[4]!),
          priority: 0,
        ),
];

/// The CPU time `ps` prints — `[DD-]HH:MM:SS` (procps) or `M:SS.ss` (the
/// BSDs') — in [ProcessRow.cpu]'s ticks of a hundred nanoseconds; 0 where
/// it reads as neither.
int cpuTicksOf(String time) {
  final (days, clock) = switch (time.split('-')) {
    [final clock] => (0, clock),
    [final days, final clock] => (int.tryParse(days), clock),
    _ => (null, ''),
  };
  double? seconds = 0;
  for (final part in clock.split(':')) {
    final read = double.tryParse(part);
    seconds = seconds == null || read == null ? null : seconds * 60 + read;
  }
  if (days == null || seconds == null) return 0;
  return ((days * 86400 + seconds) * 1e7).round();
}

List<ProcessRow> _readWindowsTable() {
  final rows = <ProcessRow>[];
  final snapshot = _snapshot(_snapProcesses, 0);
  if (snapshot == _invalidHandle) return rows;
  final entry = calloc<_ProcessEntry>();
  final counters = calloc<_MemoryCounters>();
  final times = calloc<Uint64>(4);
  try {
    entry.ref.size = sizeOf<_ProcessEntry>();
    counters.ref.size = sizeOf<_MemoryCounters>();
    for (
      var more = _firstProcess(snapshot, entry);
      more != 0;
      more = _nextProcess(snapshot, entry)
    ) {
      final process = _openProcess(_queryLimited, 0, entry.ref.pid);
      if (process == 0) continue;
      final read =
          _memoryInfo(process, counters, sizeOf<_MemoryCounters>()) != 0 &&
          _processTimes(process, times, times + 1, times + 2, times + 3) != 0;
      _closeHandle(process);
      if (!read) continue;
      rows.add((
        pid: entry.ref.pid,
        parent: entry.ref.parent,
        born: times[0],
        name: _exeName(entry.ref),
        bytes: counters.ref.committed,
        cpu: times[2] + times[3],
        priority: entry.ref.priority,
      ));
    }
  } finally {
    calloc.free(entry);
    calloc.free(counters);
    calloc.free(times);
    _closeHandle(snapshot);
  }
  return rows;
}

String _exeName(_ProcessEntry entry) {
  final name = StringBuffer();
  for (var i = 0; i < _maxPath && entry.exe[i] != 0; i++) {
    name.writeCharCode(entry.exe[i]);
  }
  return name.toString();
}

const _maxPath = 260;
const _snapProcesses = 2;
const _invalidHandle = -1;
const _queryLimited = 0x1000;
const _thisProcess = -1;
const _idleClass = 0x40;
const _belowNormalClass = 0x4000;
const _extendedLimitInformation = 9;
const _killOnJobClose = 0x2000;
const _synchronize = 0x100000;

/// `JOBOBJECT_EXTENDED_LIMIT_INFORMATION`, whose basic `LimitFlags` is all
/// [endWhatThisStartsWithIt] sets.
final class _JobLimits extends Struct {
  external _BasicJobLimits basic;
  @Array(6)
  external Array<Uint64> ioCounters;
  @Array(4)
  external Array<IntPtr> memoryLimitsAndPeaks;
}

/// `JOBOBJECT_BASIC_LIMIT_INFORMATION`.
final class _BasicJobLimits extends Struct {
  @Int64()
  external int perProcessUserTimeLimit;
  @Int64()
  external int perJobUserTimeLimit;
  @Uint32()
  external int flags;
  @IntPtr()
  external int minimumWorkingSetSize;
  @IntPtr()
  external int maximumWorkingSetSize;
  @Uint32()
  external int activeProcessLimit;
  @IntPtr()
  external int affinity;
  @Uint32()
  external int priorityClass;
  @Uint32()
  external int schedulingClass;
}

/// `PROCESSENTRY32W`.
final class _ProcessEntry extends Struct {
  @Uint32()
  external int size;
  @Uint32()
  external int usage;
  @Uint32()
  external int pid;
  @IntPtr()
  external int heap;
  @Uint32()
  external int module;
  @Uint32()
  external int threads;
  @Uint32()
  external int parent;
  @Int32()
  external int priority;
  @Uint32()
  external int flags;
  @Array(_maxPath)
  external Array<Uint16> exe;
}

/// `PROCESS_MEMORY_COUNTERS`, whose `PagefileUsage` is the process's commit
/// charge — the figure Windows' own exhaustion report names a process by.
final class _MemoryCounters extends Struct {
  @Uint32()
  external int size;
  @Uint32()
  external int faults;
  @Array(6)
  external Array<IntPtr> workingSetAndPools;
  @IntPtr()
  external int committed;
  @IntPtr()
  external int peakCommitted;
}

/// `MEMORYSTATUSEX`.
final class _MemoryNow extends Struct {
  @Uint32()
  external int size;
  @Uint32()
  external int load;
  @Uint64()
  external int whole;
  @Uint64()
  external int free;
  @Array(5)
  external Array<Uint64> pagesAndAddresses;
}

typedef _WalkNative = Int32 Function(IntPtr, Pointer<_ProcessEntry>);
typedef _WalkDart = int Function(int, Pointer<_ProcessEntry>);
typedef _TimesNative =
    Int32 Function(
      IntPtr,
      Pointer<Uint64>,
      Pointer<Uint64>,
      Pointer<Uint64>,
      Pointer<Uint64>,
    );
typedef _TimesDart =
    int Function(
      int,
      Pointer<Uint64>,
      Pointer<Uint64>,
      Pointer<Uint64>,
      Pointer<Uint64>,
    );

final _kernel32 = DynamicLibrary.open('kernel32.dll');
final _snapshot = _kernel32
    .lookupFunction<IntPtr Function(Uint32, Uint32), int Function(int, int)>(
      'CreateToolhelp32Snapshot',
    );
final _firstProcess = _kernel32.lookupFunction<_WalkNative, _WalkDart>(
  'Process32FirstW',
);
final _nextProcess = _kernel32.lookupFunction<_WalkNative, _WalkDart>(
  'Process32NextW',
);
final _openProcess = _kernel32
    .lookupFunction<
      IntPtr Function(Uint32, Int32, Uint32),
      int Function(int, int, int)
    >('OpenProcess');
final _freeOnDrive = _kernel32
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetDiskFreeSpaceExW');
final _closeHandle = _kernel32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _memoryInfo = _kernel32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_MemoryCounters>, Uint32),
      int Function(int, Pointer<_MemoryCounters>, int)
    >('K32GetProcessMemoryInfo');
final _memoryNow = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<_MemoryNow>),
      int Function(Pointer<_MemoryNow>)
    >('GlobalMemoryStatusEx');
final _systemTimes = _kernel32
    .lookupFunction<
      Int32 Function(Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
      int Function(Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)
    >('GetSystemTimes');
final _processTimes = _kernel32.lookupFunction<_TimesNative, _TimesDart>(
  'GetProcessTimes',
);
final _waitForOne = _kernel32
    .lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
      'WaitForSingleObject',
    );
final _exitCode = _kernel32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Int32>),
      int Function(int, Pointer<Int32>)
    >('GetExitCodeProcess');
final _setPriorityClass = _kernel32
    .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>(
      'SetPriorityClass',
    );
final _priorityClass = _kernel32
    .lookupFunction<Uint32 Function(IntPtr), int Function(int)>(
      'GetPriorityClass',
    );
final _createJob = _kernel32
    .lookupFunction<
      IntPtr Function(Pointer<Void>, Pointer<Utf16>),
      int Function(Pointer<Void>, Pointer<Utf16>)
    >('CreateJobObjectW');
final _setJobInformation = _kernel32
    .lookupFunction<
      Int32 Function(IntPtr, Int32, Pointer<_JobLimits>, Uint32),
      int Function(int, int, Pointer<_JobLimits>, int)
    >('SetInformationJobObject');
final _assignToJob = _kernel32
    .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
      'AssignProcessToJobObject',
    );
