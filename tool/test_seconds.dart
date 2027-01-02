// How long each test file took on this machine — so a run hands its longest
// files out first.
//
// 🆕2026-10-18 (card tests-crowd-the-machine). A batch ends when its slowest
// file ends, and `flutter test` starts files in the order it is given them.
// Measured on the main PC: 60 timeline files at four at a time took 205s
// while their run times summed to 697s — 174s of work per slot — because
// the 75s file started near the end and ran alone. Handed out longest
// first, the long ones run beside the many short ones and the tail goes.
// That is the classic longest-processing-time-first rule; what it needs is
// the time, and a run leaves it in a JSON report beside its console
// (`--file-reporter`), so the console a session reads is unchanged.
//
// WHERE: the machine's own cache (machine_cache.dart, which says where
// that is and why it is a file of its own). Per machine on purpose: a
// file's time is this machine's, and every worktree on it shares the one
// record.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'machine_cache.dart';

export 'machine_cache.dart';

/// `<path>\t<value>` per line — every record the tools keep in
/// [machineCacheFolder]. A line that is not one is skipped: two runs that
/// wrote at once leave, at worst, a file to measure or run again.
Map<String, String> readPairs(String text) => {
  for (final line in const LineSplitter().convert(text))
    if (line.split('\t') case [final path, final value]
        when path.isNotEmpty && value.isNotEmpty)
      path: value,
};

String writePairs(Map<String, Object> pairs) => [
  for (final path in (pairs.keys.toList()..sort())) '$path\t${pairs[path]}\n',
].join();

/// Rewrites the record [file] with what [update] makes of what it holds.
/// Read again just before the write, and written whole and renamed into
/// place, so two runs that finish together lose at most a line, never the
/// file.
void updatePairs(
  File file,
  Map<String, Object> Function(Map<String, String> known) update,
) {
  file.parent.createSync(recursive: true);
  final known = file.existsSync()
      ? readPairs(file.readAsStringSync())
      : const <String, String>{};
  final part = File('${file.path}.$pid.part')
    ..writeAsStringSync(writePairs(update(known)));
  part.renameSync(file.path);
}

/// The times record: `<path>\t<milliseconds>`.
Map<String, int> readTimes(String text) => timesIn(readPairs(text));

/// The times in a record's [pairs]; a value that is no number is skipped.
Map<String, int> timesIn(Map<String, String> pairs) => {
  for (final MapEntry(key: path, value: ms) in pairs.entries)
    path: ?int.tryParse(ms),
};

/// The file this machine keeps its test times in, in [machineCacheFolder] —
/// or null when [environment] names no such folder.
File? timesRecord(Map<String, String> environment) {
  final folder = machineCacheFolder(environment);
  return folder == null ? null : File('$folder/test_times.tsv');
}

/// This machine's test times ([readTimes]), or none when it keeps none.
Map<String, int> timesOnThisMachine() {
  final file = timesRecord(Platform.environment);
  try {
    return file != null && file.existsSync()
        ? readTimes(file.readAsStringSync())
        : const {};
  } on FileSystemException {
    return const {};
  }
}

/// What a `json` report says of one test file, by its path from the
/// repository's root with `/`: how long it took from its loading to its
/// last test, and whether it was green — null for either when the report
/// cannot say.
typedef SuiteRun = ({String path, int? ms, bool? green});

/// Every test file in a `json` report ([SuiteRun]), keyed by its path
/// from [root].
///
/// ⛔GREEN ONLY FROM A RUN THAT ENDED. A file is green when every test it
/// finished passed and none was left open — and only when the report
/// reached its `done`: a run killed by a time limit leaves files whose
/// finished tests all passed, and those are not green. A test skipped
/// counts as passed; a file that failed to load is a hidden test that
/// ends in `error`, and red.
///
/// A bundle's entry ([isBundleEntry]) is no test file: each file it ran is
/// read from its group ([Report.filesOf]), and given an even share of the
/// entry's load — the one compile all of them were part of. The entry's own
/// run stays, red when it failed to load or its own tests did: what its
/// files did is then the caller's to tell (test_bundles.dart's
/// `runsOfFiles`).
List<SuiteRun> suiteRuns(String report, {required String root}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  final testsOf = <int, List<ReportedTest>>{};
  for (final test in read.tests) {
    (testsOf[test.suite] ??= []).add(test);
  }
  SuiteRun runOf(int suite, String path) {
    final tests = testsOf[suite] ?? const <ReportedTest>[];
    final ends = [for (final test in tests) ?test.end];
    final first = tests.isEmpty ? null : tests.first.start;
    final last = ends.isEmpty ? null : ends.reduce(math.max);
    final open = tests.any((test) => test.end == null);
    return (
      path: _fromRoot(path, prefix),
      ms: first != null && last != null ? last - first : null,
      green: !read.ended || last == null || open
          ? null
          : !tests.any((test) => test.red),
    );
  }

  final runs = {
    for (final MapEntry(key: suite, value: path) in read.paths.entries)
      suite: runOf(suite, path),
  };
  for (final MapEntry(key: entry, value: files) in read.filesOf.entries) {
    final loading = (testsOf[entry] ?? const <ReportedTest>[])
        .where((test) => test.isLoading && test.end != null);
    final load = loading.isEmpty
        ? 0
        : loading.first.end! - loading.first.start;
    for (final file in files) {
      final run = runs[file]!;
      if (run.ms case final ms?) {
        runs[file] = (
          path: run.path,
          ms: ms + load ~/ files.length,
          green: run.green,
        );
      }
    }
  }
  return runs.values.toList();
}

/// One test as a `json` file report tells it ([readReport]).
final class ReportedTest {
  ReportedTest(this.suite, this.name, this.start);

  /// The file it is in, by the id [Report.paths] names it by.
  final int suite;
  final String name;

  /// When it started and when it ended, in milliseconds from the run's
  /// start; an [end] of null is a test that never finished.
  final int start;
  int? end;

  /// Whether it ended in anything but success — a failure, an error.
  bool red = false;

  /// Whether it did not run, and what it says of why: a word declared with
  /// it, or given as it ran (`markTestSkipped`).
  bool skipped = false;
  String? skippedFor;

  /// The first thing it was red for, as the report tells it.
  String? error;

  /// The exception flutter wrote out beside a widget test's red, whose own
  /// error says only 「See exception logs above」.
  String? thrown;

  /// A file's load, which the report tells as a test of its own: the
  /// compile, not a test of the file.
  bool get isLoading => name.startsWith('loading ');
}

/// What a `json` file report says ([readReport]).
final class Report {
  /// Each test file by its id, as the report spells it, with `/`.
  final paths = <int, String>{};

  /// Every test, in the order it started.
  final tests = <ReportedTest>[];

  /// Each bundle entry's files, by the ids [paths] names them by: a file's
  /// group, under the entry's root group, named by its path.
  final filesOf = <int, List<int>>{};

  /// Whether the run reached its `done`.
  bool ended = false;
}

/// 🚨THE ONE READING OF A `json` FILE REPORT (2026-11-17, card
/// a-slow-test-cannot-creep). What a file took and whether it was green
/// ([suiteRuns]), what a silent batch is still running ([unfinished] —
/// affected_tests' `stillRunning`, and [stoodFiles]) and which tests took a
/// minute ([slowTests]) are three
/// views of the same events. ↩️Till then the first two read the report
/// each for itself, and the minute would have been a third — so they are
/// one reader now (the_test_report_is_read_in_one_place_test scans for a
/// fourth). An event with no time is not one: the reporter stamps every
/// event, and only a broken line lacks it.
Report readReport(String text) {
  final report = Report();
  final byId = <int, ReportedTest>{};
  final rootOf = <int, int>{};
  final fileOfGroup = <int, int>{};
  for (final line in const LineSplitter().convert(text)) {
    final Object? event;
    try {
      event = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (event is! Map<String, dynamic>) continue;
    final time = event['time'];
    if (time is! int) continue;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'] as Map<String, dynamic>;
        final path = (suite['path'] as String?)?.replaceAll('\\', '/');
        if (path != null) report.paths[suite['id'] as int] = path;
      case 'group':
        final group = event['group'] as Map<String, dynamic>;
        final suite = group['suiteID'] as int;
        final id = group['id'] as int;
        if (group['parentID'] == null) {
          rootOf[suite] = id;
        } else if (group['parentID'] == rootOf[suite] &&
            isBundleEntry(report.paths[suite] ?? '')) {
          final file = -1 - id;
          report.paths[file] = group['name'] as String? ?? '';
          (report.filesOf[suite] ??= []).add(file);
          fileOfGroup[id] = file;
        }
      case 'testStart':
        final test = event['test'] as Map<String, dynamic>;
        final groups = test['groupIDs'] as List<dynamic>? ?? const [];
        final started = ReportedTest(
          groups.map((id) => fileOfGroup[id]).nonNulls.firstOrNull ??
              test['suiteID'] as int,
          test['name'] as String? ?? '',
          time,
        )..skippedFor = (test['metadata'] as Map?)?['skipReason'] as String?;
        byId[test['id'] as int] = started;
        report.tests.add(started);
      case 'testDone':
        final test = byId[event['testID']];
        if (test == null) continue;
        test
          ..end = time
          ..skipped = event['skipped'] == true
          ..red = event['result'] != 'success';
      // 🚨AN ERROR IS A RED, WHENEVER IT COMES (card
      // affected-tests-retries-only-one-of-two-load-reds, 보드/인프라
      // 2026-12-08). A test can fail after it has completed — package:test's
      // 「This test failed after it had already completed」 — and the report
      // then says `testDone` with `success` first and the `error` after it.
      // flutter lists the file under 「Failing tests:」 and exits 1; read by
      // the result alone the file was green, so a batch whose one other red
      // was flaky was forgiven and the file never run again (the Surface,
      // 12-05: two reds in flutter's list, 「1 red file(s)」 run again,
      // PASSED). 🧪A timer that throws 50 ms after its test passed wrote
      // exactly that order (main PC, 12-08).
      case 'error':
        final test = byId[event['testID']];
        test?.red = true;
        test?.error ??= event['error'] as String?;
      case 'print':
        final said = event['message'];
        if (said is String && said.contains('EXCEPTION CAUGHT BY')) {
          byId[event['testID']]?.thrown ??= said;
        }
        if (said is String && event['messageType'] == 'skip') {
          byId[event['testID']]?.skippedFor ??=
              said.replaceFirst(RegExp('^Skip: '), '');
        }
      case 'done':
        report.ended = true;
    }
  }
  return report;
}

/// Where a batch writes its bundle entries, from the checkout's root
/// (test_bundles.dart).
///
/// ⛔NOT UNDER `test/`: twenty scans walk that folder from disk
/// (`dartFilesUnder('test')`), and one running in a batch would read the
/// entries another batch had written there.
const kBundleFolder = '.dart_tool/test_bundles';

/// Whether [path] — from the root or whole, with either slash — is an entry
/// a batch wrote ([kBundleFolder]).
bool isBundleEntry(String path) {
  final forward = path.replaceAll(r'\', '/');
  return forward.startsWith('$kBundleFolder/') ||
      forward.contains('/$kBundleFolder/');
}

/// The tests [report] says ended red, each by its file's path from [root]
/// and its name — a bundle's file by its own path ([Report.filesOf]), a
/// file's load by `loading <path>`.
List<({String path, String name})> redTests(
  String report, {
  required String root,
}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  return [
    for (final test in read.tests)
      if (test.red)
        (path: _fromRoot(read.paths[test.suite] ?? '?', prefix), name: test.name),
  ];
}

/// Each test [report] says did not run, on a line of its own: its file's path
/// from [root], its name and why — or that it gives no reason.
List<String> skipsSaid(String report, {required String root}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  return [
    for (final test in read.tests)
      if (test.skipped)
        '${_fromRoot(read.paths[test.suite] ?? '?', prefix)}: ${test.name} — '
            '${test.skippedFor ?? '⚠️it gives no reason'}',
  ];
}

/// Each file [report] has a red test of, by its path from [root]: each of
/// its red tests in turn, by name and the first of its reason, on one line.
Map<String, List<String>> redWords(String report, {required String root}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  final words = <String, List<String>>{};
  for (final test in read.tests) {
    if (!test.red) continue;
    final path = _fromRoot(read.paths[test.suite] ?? '?', prefix);
    // A bundle's file is a group of its name over its tests.
    final name = test.name.startsWith('$path ')
        ? test.name.substring(path.length + 1)
        : test.name;
    (words[path] ??= []).add('$name — ${_reasonOf(test)}');
  }
  return words;
}

/// [words] — each red file's ([redWords]) — as `--red-words` keeps them: a
/// line for each red test, its file before a tab. A file red with no test
/// to name stands with no words, which no other red's are.
String wordsSaid(Map<String, List<String>> words) => [
  for (final MapEntry(key: file, value: said) in words.entries)
    for (final line in said.isEmpty ? const [''] : said) '$file\t$line\n',
].join();

/// What [wordsSaid] wrote, each file's.
Map<String, Set<String>> wordsRead(String text) {
  final words = <String, Set<String>>{};
  for (final line in const LineSplitter().convert(text)) {
    if (line.split('\t') case [final file, ...final said]) {
      (words[file] ??= {}).add(said.join('\t'));
    }
  }
  return words;
}

/// The first of each file's [words] ([redWords]), in [width] letters at most.
Map<String, String> whyRed(
  Map<String, List<String>> words, {
  int width = 300,
}) => {
  for (final MapEntry(key: path, value: [line, ...]) in words.entries)
    path: line.length <= width ? line : '${line.substring(0, width)}…',
};

/// What [test] was red for, its lines laid in one: what was thrown, where
/// flutter wrote it out, past the frame and the sentence before it.
String _reasonOf(ReportedTest test) {
  final thrown = test.thrown?.split(RegExp(r'was thrown[^\n]*:\n')).last;
  final said = (thrown ?? test.error ?? 'it gave no reason')
      .split('\n\n')
      .first
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return said.isEmpty ? 'it gave no reason' : said;
}

/// The tests [read] says started and never finished; a suite still loading
/// is not one.
Iterable<ReportedTest> unfinished(Report read) =>
    read.tests.where((test) => test.end == null && !test.isLoading);

/// Whether all [report] says began — a file's load among it — has ended:
/// nothing runs and nothing compiles. False of a report that says nothing
/// yet, whose run is still building.
///
/// ⚠️Not 「the run is done」, which only its `done` says ([Report.ended]): a
/// run may stand so between two tests, and one whose tester will not go
/// stands so for good.
bool allOver(String report) {
  final read = readReport(report);
  return read.tests.isNotEmpty && read.tests.every((test) => test.end != null);
}

/// The files [report] says were in a test that never finished
/// ([unfinished]) — those that stood when their batch was cut — each by
/// its path from [root], a bundle's file by its own path ([Report.filesOf]).
Set<String> stoodFiles(String report, {required String root}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  return {
    for (final test in unfinished(read))
      _fromRoot(read.paths[test.suite] ?? '?', prefix),
  };
}

/// How [root] begins a path the report spells, compared with no regard to
/// case: Windows' drive letter comes either way.
String _prefixOf(String root) => '${root.replaceAll('\\', '/')}/'.toLowerCase();

/// [path] from the repository's root, when it is under [prefix].
String _fromRoot(String path, String prefix) =>
    path.toLowerCase().startsWith(prefix)
        ? path.substring(prefix.length)
        : path;

/// 🆕A TEST THAT TAKES A MINUTE IS SAID (2026-11-17, card
/// a-slow-test-cannot-creep; 🗣️유저 11-17 「시험 시간 긴거 줄인다던가?
/// 넓은검사 너무 기니까」 — 관제 chose the knob). Google gives each size
/// of test a time and fails the one past it; here it is a WARNING, never a
/// red (관제, as CLAUDE.md keeps the complexity line: a gate makes the
/// work a game of the number). A minute because that is what a wait for
/// what cannot come costs since 10-16 (`waitPatience`, test/helpers/
/// poll_until.dart): on 10-19 the large share of the heaviest files was
/// such waits, each one test of 60 s and more — and one that comes back
/// says nothing unless the run says it. Per TEST, from the report's own
/// testStart → testDone, not per file from a machine's record: a file's
/// time is many tests. ⚠️BUT A CROWDED MACHINE STRETCHES A TEST TOO, so
/// one named is one to run alone, not yet a wait. 🔬The reports this
/// machine still held that day (134 batches, 126,700 tests): 30 tests of a
/// minute or more, most of them 61–79 s — and the one of them run alone
/// (layer_delete_test's cancel, 67 s in a batch) took 5 s, its file whole.
const kSlowTest = Duration(seconds: 60);

/// A test that took [kSlowTest] or more ([slowTests]).
typedef SlowTest = ({String path, String name, int ms});

/// The tests [report] says took [kSlowTest] or more, slowest first, each by
/// its file's path from [root]. ⛔Not a file's load (the compile, which a
/// crowded machine stretches) nor a test that never finished — the batch
/// cut by its silence says those ([readReport]).
List<SlowTest> slowTests(String report, {required String root}) {
  final read = readReport(report);
  final prefix = _prefixOf(root);
  return [
    for (final test in read.tests)
      if (test.end case final end?
          when !test.isLoading &&
              end - test.start >= kSlowTest.inMilliseconds)
        (
          path: _fromRoot(read.paths[test.suite] ?? '?', prefix),
          name: test.name,
          ms: end - test.start,
        ),
  ]..sort((a, b) => b.ms.compareTo(a.ms));
}

/// Each test file's time among [runs] ([suiteRuns]).
Map<String, int> timesOf(List<SuiteRun> runs) => {
  for (final run in runs) run.path: ?run.ms,
};

/// [known] with [measured] laid over it: a file measured again keeps the
/// mean of the two, so one slow run on a crowded machine moves it halfway.
Map<String, int> merged(Map<String, int> known, Map<String, int> measured) => {
  ...known,
  for (final MapEntry(key: path, value: ms) in measured.entries)
    path: known[path] == null ? ms : (known[path]! + ms) ~/ 2,
};

/// [files] with the longest first by [known]. A file never timed goes ahead
/// of all of them: it may be the longest, and running it early times it.
/// Equal times keep their order, so the same record gives the same run.
List<String> longestFirst(List<String> files, Map<String, int> known) {
  final order = [for (var i = 0; i < files.length; i++) i];
  int rank(String file) => known[file] ?? 1 << 30;
  order.sort((a, b) {
    final byTime = rank(files[b]).compareTo(rank(files[a]));
    return byTime != 0 ? byTime : a.compareTo(b);
  });
  return [for (final i in order) files[i]];
}

/// A file never timed, counted at this — about the mean of the files this
/// machine has timed (9.3s over 2,583 files, 10-20) — so a run of untimed
/// files is neither free nor the whole machine.
const kUntimedFileMs = 10000;

/// The machine-seconds [files] should take by [known]: what each took last
/// time, [kUntimedFileMs] for one never timed.
int workOf(Iterable<String> files, Map<String, int> known) =>
    files.fold(0, (sum, file) => sum + (known[file] ?? kUntimedFileMs)) ~/
    1000;

/// The seconds the longest of [files] should take by [known], counted as
/// [workOf] counts it — what no number of suites makes a run of them
/// shorter than.
int longestOf(Iterable<String> files, Map<String, int> known) =>
    files.fold(0, (most, file) {
      final ms = known[file] ?? kUntimedFileMs;
      return ms > most ? ms : most;
    }) ~/
    1000;

/// How many of a batch's test files are over, as its report grows: one is
/// when as many of its tests have ended as it said it holds.
///
/// 🚨A BATCH HOLDS NO MORE SUITES THAN IT HAS FILES LEFT (관제 2027-01-02):
/// `flutter test` is told its suites once, and its last file runs alone on
/// one of them. That morning a land's gate held ten for the twelve minutes
/// its longest file took, and the line stood without them; the wide check's
/// batches the same.
/// ⚠️A file whose count never comes — it did not load — is not over: what
/// cannot be told holds on.
class FilesOver {
  final _holds = <int, int>{};
  final _ended = <int, int>{};
  final _fileOf = <int, int>{};
  var _rest = '';

  /// The files that are over, with [text] — what the report grew by.
  int heard(String text) {
    final lines = (_rest + text).split('\n');
    _rest = lines.removeLast();
    for (final line in lines) {
      // The three it reads, among every print of every test.
      if (!line.contains('"type":"group"') &&
          !line.contains('"type":"testStart"') &&
          !line.contains('"type":"testDone"')) {
        continue;
      }
      final Object? event;
      try {
        event = jsonDecode(line);
      } on FormatException {
        continue;
      }
      switch (event) {
        case {
          'type': 'group',
          'group': {
            'suiteID': final int file,
            'parentID': null,
            'testCount': final int count,
          },
        }:
          _holds[file] = count;
        case {
          'type': 'testStart',
          'test': {'id': final int test, 'suiteID': final int file},
        }:
          _fileOf[test] = file;
        case {
          'type': 'testDone',
          'testID': final int test,
          'hidden': false,
        }:
          if (_fileOf.remove(test) case final file?) {
            _ended[file] = (_ended[file] ?? 0) + 1;
          }
      }
    }
    return _holds.entries
        .where((held) => (_ended[held.key] ?? 0) >= held.value)
        .length;
  }
}

/// [files] cut into batches of about [work] machine-seconds each — the
/// nearest whole number of them, so a batch holds two thirds of it to one
/// and a half — every batch longest first, and none past [fits] (the
/// command line's budget). ↩️Till 2026-12-27 as many as kept every batch
/// under [work]: work for one batch and a tenth went as two, each half
/// full (card a-batchs-last-long-file-holds-its-places-idle).
///
/// 🗣️유저 10-20, tests-crowd-the-machine-Q6 「전부」: a run's suites are
/// fixed for a whole `flutter test`, so a batch is how long the line goes
/// without deciding again. 🧪That day one batch held five suites for 26
/// minutes (the 110 heaviest timeline files, cut only by the command
/// line's length) while eleven runs of three to thirteen files waited
/// behind it — the longest an hour and three quarters.
///
/// The files are dealt longest first to whichever batch holds the least so
/// far — the longest-processing-time rule [longestFirst] already runs a
/// batch by, applied to the batches themselves — so every batch starts on
/// its heavy files and ends on light ones, and no batch is left with only
/// the tail. ⚖️A batch costs its `flutter test`'s start, 5~15s measured
/// that day, which is why a batch is minutes and not one file.
List<List<String>> timedBatches(
  List<String> files,
  Map<String, int> known, {
  required int work,
  bool Function(List<String> batch) fits = _anyLength,
}) {
  if (files.isEmpty) return const [];
  final ordered = longestFirst(files, known);
  for (var count = (workOf(files, known) / work).round().clamp(1, files.length);
      ;
      count++) {
    final batches = dealt(
      ordered,
      count,
      (file) => known[file] ?? kUntimedFileMs,
    );
    if (count == files.length || batches.every(fits)) return batches;
  }
}

/// [ordered] dealt to [count] piles, each file to the pile that holds the
/// least of [weightOf] so far — the first such pile when two hold the same.
/// Given longest first ([longestFirst]), this is the longest-processing-time
/// rule: the heavy files spread first and the light ones even the piles out.
///
/// The same deal cuts this machine's batches ([timedBatches]) and CI's
/// shards (tool/test_shard.dart) — and nothing in it is left to chance, so
/// every shard that deals the same files by the same weights holds the
/// same piles.
///
/// [loadedWith]: what each pile holds before the first file — the work a
/// shard does before its tests that the others do not
/// (tool/test_shard.dart `--behind-ms`). None by default.
List<List<String>> dealt(
  List<String> ordered,
  int count,
  int Function(String file) weightOf, {
  List<int>? loadedWith,
}) {
  final piles = [for (var i = 0; i < count; i++) <String>[]];
  final load = [for (var i = 0; i < count; i++) loadedWith?[i] ?? 0];
  for (final file in ordered) {
    var least = 0;
    for (var i = 1; i < count; i++) {
      if (load[i] < load[least]) least = i;
    }
    piles[least].add(file);
    load[least] += weightOf(file);
  }
  return piles;
}

bool _anyLength(List<String> batch) => true;
