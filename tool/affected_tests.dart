// Which tests can this change actually have broken?
//
// The full suite is 733 files and the better part of half an hour, and most
// of that is spent proving that code nobody touched still works. This walks
// the import graph backwards from the files you changed and runs only the
// tests that can reach them. Measured on this repository: a median change
// selects about a third of the suite and finishes in 1252s against 1760s,
// 1.41x — smaller than it sounds like it should be, because a handful of
// model files are imported by most of the tree.
//
// It is a LOCAL tool and deliberately not a CI one. CI keeps running
// everything: the whole point of a safety net is that it does not share the
// assumptions of the thing it is catching. What this buys is the edit-run
// loop, where waiting 29 minutes to learn about a typo is the tax.
// ↩️The one thing CI does take from it is HOW a list of files is run
// (`--files-from`, [filesListed]) — never WHICH: that list comes from
// elsewhere, so no assumption of the graph's rides along with it.
//
// Where it refuses to guess, it runs everything. That is the only safe
// direction for a tool like this to be wrong in.
//
// 🗣️유저 2026-10-20 (tests-crowd-the-machine-Q8 「나눈다」): before a lane
// lands it runs the tests NEAR its change — no more than [kNearImports]
// imports away, what reads the changed paths as text, and every suite only
// for the test config file itself (Q11 「설정 파일 자신만」). Every landing
// since the last check is then run WIDE together, once, by `master_check`,
// which walks a red back to the landing that made it; a red it put on a
// landing this checkout carries holds no verdict back here.
//
// Usage:
//   bash tool/run.sh affected_tests            # the tests near the change
//   bash tool/run.sh affected_tests --wide     # every test that reaches it
//   bash tool/run.sh affected_tests --few 30   # near, past no hub's tests
//   bash tool/run.sh affected_tests --readers-alone   # a landing's: of what
//       every test reads, the tests that read it themselves, and its name
//   bash tool/run.sh affected_tests --list     # print them, run nothing
//   bash tool/run.sh affected_tests --all      # the escape hatch
//   bash tool/run.sh affected_tests --base HEAD~3     # master when not given
//   bash tool/run.sh affected_tests test/x_test.dart  # and these files too
//   bash tool/run.sh affected_tests --concurrency 4   # fewer than its turn gives
//   bash tool/run.sh affected_tests --no-cache        # run the record's greens too
//   bash tool/run.sh affected_tests --reds-to <file>  # write the reds there
//   bash tool/run.sh affected_tests --red-words <file>  # each red test and
//                                                     # its reason, there
//   bash tool/run.sh affected_tests --first-in-line   # the wide check's own
//   bash tool/run.sh affected_tests --when-free       # its own, unasked
//   bash tool/run.sh affected_tests --twin <checkout>  # a second compiler there
//   bash tool/run.sh affected_tests --bundle          # ten files a compile,
//       as a run of more than ten files is anyway ([bundleFor])
//   bash tool/run.sh affected_tests --no-bundle       # a compile a file
//   bash tool/run.sh affected_tests --bundle-reversed # each bundle backwards
//   bash tool/run.sh affected_tests --files-from parity.txt  # a given list
//   bash tool/run.sh affected_tests --files-from parity.txt --outside-the-line
//
// A file green on this machine with byte-for-byte the inputs it has now is
// not run again, and a red file is run once more: green the second time
// with what it reads unchanged, it is flaky — quarantined until anything it
// reads changes, and on the board (`test_results.dart`, 유저
// tests-crowd-the-machine-Q4).
//
// 🆕A WHOLE RUN — --all, --wide, or every structure test — asks for a reason
// (`whole_run.dart`, 관제 2027-01-01): ANICEL_WHOLE="<why>" before it.
//
// Exit code is flutter test's own, or 0 when nothing needed running.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'held_assets.dart';
import 'import_graph.dart';
import 'master_check.dart';
import 'process_tree.dart';
import 'say_on_board.dart';
import 'stuck_stacks.dart';
import 'test_queue.dart';
import 'test_results.dart';
import 'test_bundles.dart';
import 'test_seconds.dart';
import 'whole_run.dart';

/// Changing one of these means the graph cannot answer, so we do not ask it:
/// what every suite reads without naming it — the green record's own law
/// ([everyTestReads]) — and the analysis options.
///
/// Dependencies and toolchain change what every file compiles to; the
/// faces the pubspec bundles reach every suite with no import edge to them
/// (↩️as the C engine's sources did, behind FFI, till they went —
/// 2026-11-13 — and the shaders it bundled, till the Flutter chain's went —
/// the-flutter-fx-chain-is-a-second-chain); and
/// `test/flutter_test_config.dart` is loaded by flutter_test before every
/// suite in the tree while nothing imports it — an edge the graph cannot
/// see because it does not exist in the source. ↩️Until 10-20 this was a
/// list of its own that left `assets/` and `shaders/` out, while the green
/// record already ran every suite again for them.
///
/// ↩️THE PLATFORM FOLDERS ARE NO LONGER HERE (유저 10-20,
/// tests-crowd-the-machine-Q6 「전부」). `android/ ios/ linux/ macos/
/// windows/` stood in this list from 08-13 because 「they decide what the
/// app links against」 — the app's, never a suite's: `flutter test` runs
/// `flutter_tester`, which loads none of them. 🧪That day a lane that touched
/// only `windows/runner/` ran all 2,561 files — eighty minutes of five
/// suites, with eleven runs waiting behind it. A suite that reads a
/// platform file as text is still chosen, by [selectTests], like any scan.
///
/// ↩️NOR THE REST OF `assets/` (2026-11-17, card a-words-only-asset-runs-
/// every-test): three lines of the update notice ran all 3,289 files. The
/// notice and the licences are read by the code that names their keys and
/// by the scans that spell them, and [selectTests] chooses those
/// (`Reaches`); only the faces stay ([kEveryTestReadsUnder]).
///
/// ↩️But never, in a near run, for the C engine's own sources, while there
/// were any (🗣️유저 2026-10-21, tests-crowd-the-machine-Q14 「C 레인도
/// 착지 전엔 가까운 것만」: a lane that changed the C ran all 2,500 files
/// before it landed — two such lanes were 1,256 of the line's 4,000 waiting
/// machine-minutes that evening — so near it ran the tests that exercise
/// the engine, `tool/native_parity_tests.sh`'s, and the wide check every
/// suite). The C went on 2026-11-13; what a change to the GPU engine's Rust
/// runs is the graph's answer, near and wide
/// (connection-round-checklist-Q24).
bool forcesFullRun(String path) =>
    path == 'analysis_options.yaml' || everyTestReads(path);

/// What `--readers-alone` says before the files it names, a space between
/// (`tests_of_the_land` in tool/lane.sh reads it).
const kReadByEveryTest = 'read by every test, asked of their own readers: ';

/// The tag [gcTagMarker] writes, as `dart_test.yaml` declares it.
const gcTag = 'gc';

/// The marker a file writes to say 「my assertion waits for the garbage
/// collector」 — see [partitionByTag].
const gcTagMarker = "@Tags(['$gcTag'])";

/// The tag [gpuTagMarker] writes, as `dart_test.yaml` declares it.
const gpuTag = 'gpu';

/// The marker a file writes to say 「I draw with Flutter GPU, so I need the
/// Impeller engine」 — see [partitionByTag].
const gpuTagMarker = "@Tags(['$gpuTag'])";

/// The tag [impellerTagMarker] writes, as `dart_test.yaml` declares it.
const impellerTag = 'impeller';

/// The marker a file writes to say 「I need the Impeller tester」 — see
/// [partitionByTag].
const impellerTagMarker = "@Tags(['$impellerTag'])";

/// The tag [realtimeTagMarker] writes, as `dart_test.yaml` declares it.
const realtimeTag = 'realtime';

/// The marker a file writes to say 「I read a running device, and must read
/// it on time」 — see [partitionByTag].
const realtimeTagMarker = "@Tags(['$realtimeTag'])";

/// Whether [source]'s `@Tags` lists [tag]. A file carries ONE such
/// annotation (test_core refuses a second), so a file with two of the tags
/// above lists both in it — `@Tags(['gc', 'gpu'])`, which neither marker
/// spells.
bool carriesTag(String source, String tag) =>
    RegExp("@Tags\\(\\[[^\\]]*'$tag'").hasMatch(source);

/// The batch a test file runs in, by the tag its library carries
/// ([kindOf]), and what that batch tells the engine.
///
/// ⚠️THE ORDER IS THE ANSWER for a file listing two of these tags: it goes
/// to the first. A file that needs an engine cannot run without its flags
/// at all, and Flutter GPU's flags include Impeller's; a batch of its own
/// keeps a collector pin out of the crowd as well as the pins' batch does.
enum BatchKind {
  /// [gpuTagMarker]: batches of their own, on Impeller with Flutter GPU.
  gpu(gpuTag, ['--enable-impeller', '--enable-flutter-gpu']),

  /// [impellerTagMarker]: batches of their own, on Impeller.
  impeller(impellerTag, ['--enable-impeller']),

  /// [realtimeTagMarker]: one file a batch, each alone. Before the
  /// collector's: a file alone is out of every crowd a pins' batch keeps it
  /// out of.
  realtime(realtimeTag, []),

  /// [gcTagMarker]: one batch of their own, after every other.
  collector(gcTag, []),

  /// No tag that moves it: cut into batches with the rest.
  crowd(null, []);

  const BatchKind(this.tag, this.engineFlags);

  /// The tag that puts a file here; null for the files no tag moves.
  final String? tag;

  /// What `flutter test` is told about the engine for this batch.
  final List<String> engineFlags;
}

/// The order a run goes in ([runInBatches]), and a list prints in: the
/// crowd first, the files on another engine next, the real-time pins one
/// by one, the collector's pins last and alone.
const kRunOrder = [
  BatchKind.crowd,
  BatchKind.gpu,
  BatchKind.impeller,
  BatchKind.realtime,
  BatchKind.collector,
];

/// The batch a file whose source is [source] runs in: the first kind, in
/// [BatchKind]'s order, whose tag it carries.
BatchKind kindOf(String source) => BatchKind.values.firstWhere(
  (kind) => kind.tag == null || carriesTag(source, kind.tag!),
);

/// Splits the run by the batch each file runs in ([kindOf]) — every kind
/// named, each in the order [files] gave.
///
/// 🚨★★★**A PIN THAT WAITS FOR THE COLLECTOR CANNOT RUN IN A CROWD.**
/// `flutter test` runs a batch's files in concurrent isolates, and a full
/// collection under a hundred of them is scheduled when the machine gets
/// round to it. The pins that read a [WeakReference] then give up on a
/// bounded wait and report what they see — which under that load is 「still
/// alive」 for a holder that has already let go.
///
/// 🔬Measured, twice, on two different files: `tile_images_are_counted`
/// lost one tile's 64 bytes inside a parity batch and was green alone
/// (2026-09-11), and `a_parked_transform_lets_go_of_its_picture` went red
/// in an 822-test batch, green alone AND green across its own 476-test
/// directory (2026-09-18) — the second time blocking a landing.
///
/// ⛔**NOT by raising the bound.** That is the same instrument shaken
/// harder: the wait already gives up in seconds by design, because an
/// unbounded one took this suite past ten gigabytes and the runner's
/// ten-minute cap. What is wrong is the COMPANY, not the patience.
///
/// 🖥️**A FILE THAT DRAWS WITH FLUTTER GPU CANNOT RUN ON SKIA**
/// (gpu-pins-run-in-a-batch-of-their-own, 2026-10-24). `flutter_gpu` is
/// Impeller's alone: a plain `flutter test` runs the Skia tester, which has
/// no GPU context to hand it, and the pin can only skip. With
/// [BatchKind.gpu]'s flags the tester draws through Vulkan — green on the
/// Surface Pro 11 the day the first such pin was written. The flags change
/// the engine for EVERY file in the command, so they cannot be put on the
/// crowd: its pins measure what Skia draws (CI's engine), and the canvas
/// suite under Impeller once came back 174 red (impeller-sweep-canvas-reds).
/// A pin that needs the Impeller TESTER but not Flutter GPU — a shader
/// filter Skia does not have — carries its own tag, [impellerTag], and runs
/// on `--enable-impeller` alone (브러시/렌더링, 10-24: one tag answering
/// 「does it draw with Flutter GPU」 and 「does it need Impeller」 would be
/// one flag answering two questions).
///
/// ⏱️**A PIN THAT READS A RUNNING DEVICE ON TIME CANNOT RUN IN COMPANY**
/// (transport-real-time-pins-fail-under-load ⓑ, 2026-11-05). A null device
/// is a thread that plays on whatever its reader does, and the lap pin must
/// read it inside a step of its wrap. Pacing the waits by what the device
/// handed (`test/helpers/device_paced.dart`, 10-17 — ⓐ) mended every wait;
/// it cannot make a starved reader read on time. 🔬The Mac and TestFlight
/// builds 1089 (2026-11-05) both read no wrap step in twelve laps inside a
/// parity batch of 161 files at 10 suites — 365 and 418 readings straddled
/// — and both went green alone in the same job; the lap pin had gone red so
/// four times before, in lanes' runs. So each file carrying [realtimeTag]
/// runs alone, a batch of one: another real-time pin beside it is company
/// too. ⛔Not the gc tag — 「does it wait for the collector」 and 「does it
/// read a device on time」 are two questions.
///
/// ⚠️It is a whole-FILE question because the tag is a library annotation,
/// so partitioning by file is exact — no `--exclude-tags` pass that could
/// come back 「no tests match」 and read as a failure to start.
Map<BatchKind, List<String>> partitionByTag(
  List<String> files,
  String Function(String path) read,
) {
  final split = {for (final kind in BatchKind.values) kind: <String>[]};
  for (final file in files) {
    split[kindOf(read(file))]!.add(file);
  }
  return split;
}

/// How many imports from a test a change may stand and still choose it
/// before a lane lands — the near run. 🗣️유저 2026-10-20,
/// tests-crowd-the-machine-Q8 「나눈다」: 「처음엔 두 단계 안 — 착지 뒤
/// 검사에서 놓친 빨강의 거리를 기록해 조정」. The wide run after landing
/// (`master_check`) asks every import and keeps how far each red it finds
/// stood (`near_misses.tsv`): this number is set by that record.
/// ↩️Two until 10-21 — 🗣️tests-crowd-the-machine-Q12 「1단계 — 바뀐 파일을
/// 직접 import 하는 테스트까지」, before that record had any: the 21 lanes
/// standing in the line that night chose 400 to 1,600 files each at two
/// steps, 6,126 machine-minutes together (ten hours of ten suites), and
/// 1,922 at one; the timeline's code is imported widely enough that a
/// second step reaches a thousand tests, the same thousand for every lane.
const kNearImports = 1;

/// [imports] without what [tests] import straight of the changed files more
/// than [limit] of them do — and those files, with how many import each: what
/// a run asked with `--few` selects by ([selectTests] reads the rest as ever,
/// so a scan of such a file is still chosen).
///
/// 🔬A lane that touched `editor_session_manager.dart` and `app_strings.dart`
/// was near 2,101 files, 1,245 of them for the first alone. Its owner ran 315
/// picked by hand, and the one that went red on master (12-30, card
/// a-stack-always-runs-the-pins-that-count-over-the-whole-app) was not among
/// them, though it imports a changed file that seventeen tests do. Without the
/// hubs the lane was near 170 at a limit of 30, and that one with them.
({Map<String, Set<String>> imports, Map<String, int> hubs}) withoutTheHubs({
  required Map<String, Set<String>> imports,
  required List<String> tests,
  required Set<String> changed,
  required int limit,
}) {
  final importers = <String, int>{};
  for (final test in tests) {
    for (final file in imports[test] ?? const <String>{}) {
      if (changed.contains(file)) {
        importers[file] = (importers[file] ?? 0) + 1;
      }
    }
  }
  final hubs = {
    for (final MapEntry(key: file, value: count) in importers.entries)
      if (count > limit) file: count,
  };
  return (
    imports: {
      ...imports,
      for (final test in tests)
        if (imports[test] case final straight?)
          test: straight.difference(hubs.keys.toSet()),
    },
    hubs: hubs,
  );
}

/// What of [asked] — the tests near a change — the near run asks however many
/// tests import what changed ([withoutTheHubs]): the files of the Impeller
/// tester ([impellerTagMarker]). A run by hand shows one green with its tests
/// skipped, so nobody but a gate sees it red (관제 2027-01-02: 「닿으면 언제나
/// 관문이 묻게」 — one of the ten went red on master that morning, left out
/// for a hub). [read] answers null of a file the change took away.
Iterable<String> neverSpared(
  Iterable<String> asked,
  String? Function(String path) read,
) => asked.where((test) => kindOf(read(test) ?? '') == BatchKind.impeller);

/// How many imports from [kTestConfig] a change may stand and still be
/// every suite's in the near run: none — the config file alone, which
/// [forcesFullRun] already runs everything for. 🗣️유저 2026-10-20,
/// tests-crowd-the-machine-Q11 「설정 파일 자신만」. The config imports
/// `app_strings.dart` one step away, so a string changed made every suite
/// run at two steps: 🧪over that day's 120 landings two steps saved 20% of
/// the wide run's machine-hours, the config alone 32%. What the config
/// reaches is still every suite's in the wide run (`master_check`).
const kNearConfigImports = 0;

/// The files a list run names (`--files-from <file>`: one path a line, from
/// the repository root, as `tool/native_parity_tests.sh` prints them) — or
/// why there is nothing to run.
///
/// 🚨THE PARITY RUNS GO IN BATCHES TOO ([runInBatches]; parity-runs-crowd-
/// the-collector-pins, 2026-10-17). Five places ran the native parity list —
/// `lane.sh native` (↩️gone with the C engine, 2026-11-13) and the
/// TestFlight, Mac, Linux and Windows ARM64 builds — and each ran it as ONE
/// `xargs flutter test`, its collector pins in the very crowd the plan keeps
/// them out of: `tile_images_are_counted` lost its 64 bytes inside a parity
/// batch (2026-09-11). They hand the list here instead, so how a list is run
/// is written once.
///
/// ⛔A list naming nothing is REFUSED, never run: to `flutter test` an empty
/// selection is the whole suite, and a list that came back empty would turn
/// a parity check into all of it. A path that is not there is refused too —
/// `flutter test` would stop on it after the crowd had run.
({List<String> files, String? refusal}) filesListed(
  String? text, {
  required bool Function(String path) exists,
}) {
  if (text == null) {
    return (files: const <String>[], refusal: 'the list is not there');
  }
  final files = [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];
  if (files.isEmpty) {
    return (
      files: const <String>[],
      refusal: 'the list names no file, and an empty run is the whole suite',
    );
  }
  final missing = [
    for (final file in files)
      if (!exists(file)) file,
  ];
  if (missing.isNotEmpty) {
    return (
      files: const <String>[],
      refusal: 'the list names ${missing.length} file(s) that are not there '
          '— ${missing.first}',
    );
  }
  return (files: files, refusal: null);
}

/// Whether a run asked with [args] takes its turn in the machine's line
/// (`test_queue.dart`) — or why it was asked wrongly.
///
/// ⚙️A CI SHARD TAKES NO PLACE IN IT (ci-shards-crowd-the-collector-pins,
/// 10-24): its runner holds one job, so there is no line to share — and on
/// Windows the line waits for the room `flutter_room` measures, which a
/// small runner may never show. It runs its slice as a list and says
/// `--outside-the-line` — ⛔for a list run only: any other run is a
/// session's, and stands in the line.
///
/// ↩️A land's gates said it first, for the native parity list
/// `tool/lane.sh` ran among them (유저 10-08, a-sent-lane-is-gated-once-Q1
/// 「착지 게이트는 이 넷에 세지 않는다」; 10-18, tests-crowd-the-machine-Q2:
/// a land waiting in the line would hold the land's turn all the while, and
/// every other lane's land behind it), till that gate went with the C
/// engine (2026-11-13). What a land's gates run now, they run straight from
/// `tool/lane.sh`.
///
/// A run that says `--first-in-line` stands at its head — the build's wide
/// check, which `master_check` asks for (유저 10-22, tests-crowd-the-machine-
/// Q18; `waitingInTurn` has why).
///
/// One that says `--when-free` stands at its end ([Standing.last]): the wide
/// check a landing leaves behind it, which nobody waits for.
({bool inTheLine, bool first, bool last, String? refusal}) lineFor(
  List<String> args,
) {
  final first = args.contains('--first-in-line');
  final last = !first && args.contains('--when-free');
  if (!args.contains('--outside-the-line')) {
    return (inTheLine: true, first: first, last: last, refusal: null);
  }
  if (!args.contains('--files-from')) {
    return (
      inTheLine: true,
      first: first,
      last: last,
      refusal: "--outside-the-line is a CI shard's, for a --files-from "
          'list',
    );
  }
  return (inTheLine: false, first: first, last: last, refusal: null);
}

/// How a run of [count] files asked with [args] compiles: bundled, each
/// bundle forwards or reversed — or null, a compile a file.
///
/// 🗣️유저 2026-11-20, the-wide-check-takes-five-hours-Q3 「a 묶는다 — 혼자
/// 서야 하는 파일만 따로」, both checks; on GitHub since 11-23, and here only
/// when asked till 2027-01-01 (관제, bundles-leave-by-the-clock: every lane
/// paid a compile a file while the machine stood full). A run no larger than
/// one bundle has nothing to share, and says of each file what it does
/// alone.
({bool reversed})? bundleFor(List<String> args, int count) {
  if (args.contains('--bundle-reversed')) return (reversed: true);
  if (args.contains('--no-bundle')) return null;
  return args.contains('--bundle') || count > kFilesPerBundle
      ? (reversed: false)
      : null;
}

/// What a change to [changed] — every changed file, Dart or not — can have
/// broken, out of [tests]: what reaches a changed file ([Reaches]) — by its
/// imports, however far away or no more than [within] of them, or by a path
/// it or anything it imports reads as text ([pathsReadAsText] has the
/// rounds those reads were missing from) — the green record's own question.
///
/// 🚨flutter_test loads [kTestConfig] before every suite, and all it
/// reaches with it — however far away or no more than [configWithin] of its
/// imports — so a change the config reaches is every suite's. Until 10-20
/// the selection asked each test alone: a change to the session sandbox the
/// config sets up chose only the few tests that import it — 15% of that
/// month's lib changes touched what the config reaches.
///
/// With [everyReader] false such a change is its own readers' alone
/// (`--readers-alone`).
Set<String> selectTests({
  required Set<String> changed,
  required List<String> tests,
  required Map<String, Set<String>> imports,
  required String Function(String path) read,
  int? within,
  int? configWithin,
  bool everyReader = true,
}) {
  final reaches = Reaches(imports, read, within: within);
  final everySuite =
      everyReader &&
      reachesAny(
        Reaches(imports, read, within: configWithin).of(kTestConfig),
        changed,
      );
  return {
    // A changed test runs because it changed, whatever it imports.
    ...changed.where(isSuite),
    for (final test in tests)
      if (everySuite || reachesAny(reaches.of(test), changed)) test,
  };
}

Future<void> main(List<String> args) async {
  endWhatThisStartsWithIt();
  final listOnly = args.contains('--list');
  final runAll = args.contains('--all');
  final wide = args.contains('--wide');
  final fewAsked = args.contains('--few');
  final few = int.tryParse(_flagValue(args, '--few') ?? '');
  if (fewAsked && (few == null || few < 1 || wide)) {
    stderr.writeln('--few takes how many tests may import a changed file, 1 '
        'or more, and is the near run\'s: not with --wide.');
    exit(2);
  }
  final readersAlone = args.contains('--readers-alone');
  if (readersAlone && (wide || runAll)) {
    stderr.writeln("--readers-alone is the near run's: not with --wide or "
        '--all.');
    exit(2);
  }
  final within = wide ? null : kNearImports;
  final configWithin = wide ? null : kNearConfigImports;
  // ↩️`origin/master` until 10-20. Since PRs go up in bundles (08-31) the
  // local master runs days ahead of origin — 454 commits that day — and a
  // run given no base ran every landing since the last PR as its own. A
  // lane's change is what it holds over master (🗣️Q8 「착지 전엔 가까운
  // 테스트」); what landed is the wide check's (`master_check`).
  final base = _flagValue(args, '--base') ?? 'master';
  final named = [
    for (final arg in args)
      if (arg.endsWith('_test.dart')) arg.replaceAll('\\', '/'),
  ];
  final redsTo = _flagValue(args, '--reds-to');
  final wordsTo = _flagValue(args, '--red-words');
  final listed = _flagValue(args, '--files-from');
  // Where the caller stands, before the run moves to the repository root.
  final list = listed == null ? null : File(listed).absolute;
  final asked = _flagValue(args, '--concurrency');
  final concurrency = asked == null ? null : int.tryParse(asked);
  if (asked != null && (concurrency == null || concurrency < 1)) {
    stderr.writeln('--concurrency takes a whole number of suites, 1 or more.');
    exit(2);
  }
  final noBase = baseRefusal(
    _flagValue(args, '--base'),
    isACommit: (name) =>
        _gitLines(['rev-parse', '--verify', '--quiet', '$name^{commit}'])
            .isNotEmpty,
  );
  if (noBase != null) {
    stderr.writeln('$noBase.');
    exit(2);
  }
  final useCache = !args.contains('--no-cache');
  final twinAsked = _flagValue(args, '--twin');
  final turn = lineFor(args);
  if (turn.refusal != null) {
    stderr.writeln('${turn.refusal}.');
    exit(2);
  }
  final here = sessionInTheMainCheckoutHere(runsFlutter: !listOnly);
  if (here != null) {
    stderr.writeln('$here.');
    exit(2);
  }
  runAtIdle();

  final root = _repoRoot();
  if (root == null) {
    stderr.writeln('not inside a git checkout.');
    exit(2);
  }
  Directory.current = root;
  final twin = twinAsked == null ? null : _twinAt(twinAsked);
  // Every way in runs past the same cache, so every one knows what changed.
  final changed = _changedFiles(base);
  if (_onOtherLanes(base) case final said?) _report(said);

  Future<Never> run(
    List<String> files, {
    Map<String, Set<String>>? imports,
    String? whole,
  }) async {
    final why = listOnly ? null : wholeBecause(files, asked: whole);
    final refusal = wholeRunRefusal(why, Platform.environment);
    if (refusal != null) {
      stderr.writeln('$refusal.');
      exit(2);
    }
    keepWholeReason(why, Platform.environment);
    exit(await _runTests(
      files,
      listOnly: listOnly,
      concurrency: concurrency,
      cache: _openCache(imports),
      useCache: useCache,
      changed: changed.where(isSuite).toSet(),
      redsTo: redsTo,
      wordsTo: wordsTo,
      inTheLine: turn.inTheLine,
      firstInLine: turn.first,
      lastInLine: turn.last,
      lands: !wide && !runAll && list == null && _nothingUncommitted(root.path),
      twin: twin,
      bundle: bundleFor(args, files.length),
    ));
  }

  if (list != null) {
    final given = filesListed(
      list.existsSync() ? list.readAsStringSync() : null,
      exists: (path) => File(path).existsSync(),
    );
    final refusal = given.refusal;
    if (refusal != null) {
      stderr.writeln('--files-from $listed: $refusal.');
      exit(2);
    }
    _report('${given.files.length} file(s) from $listed.');
    await run(given.files);
  }

  if (runAll) {
    _report('--all: running the whole suite.');
    await run(_wholeSuite(), whole: '--all');
  }

  if (changed.isEmpty && named.isEmpty) {
    _report('nothing has changed against $base — nothing to run.');
    _sayReds(redsTo, const []);
    exit(0);
  }

  final blanket = changed.where(forcesFullRun).toList()..sort();
  if (blanket.isNotEmpty && !readersAlone) {
    _report('running everything: ${blanket.first} changed'
        '${blanket.length > 1 ? ' (and ${blanket.length - 1} more like it)' : ''}.');
    await run(_wholeSuite(), whole: '${blanket.first} 이 바뀌어 모든 시험');
  }
  final imports = buildImportGraph(roots: kGraphRoots);
  final tests = _suitesIn(imports);
  final spared = few == null
      ? null
      : withoutTheHubs(
          imports: imports,
          tests: tests,
          changed: changed,
          limit: few,
        );

  String read(String path) => File(path).readAsStringSync();
  if (readersAlone) {
    // A landing that chose every test asked none of them: there were too many
    // (관제 2027-01-02). It asks what reads each change by itself, and says
    // whose other readers it left.
    final config = Reaches(imports, read, within: configWithin).of(kTestConfig);
    final left = {
      ...blanket,
      for (final file in changed)
        if (reachesAny(config, {file})) file,
    };
    if (left.isNotEmpty) {
      _report('$kReadByEveryTest${(left.toList()..sort()).join(' ')}');
    }
  }
  Set<String> by(Map<String, Set<String>> imports) => selectTests(
    changed: changed,
    tests: tests,
    imports: imports,
    read: read,
    within: within,
    configWithin: configWithin,
    everyReader: !readersAlone,
  );
  final selected = {
    ...by(spared?.imports ?? imports),
    if (spared != null)
      ...neverSpared(
        by(imports),
        (path) => File(path).existsSync() ? read(path) : null,
      ),
    ...named,
  };

  final present = selected.where((f) => File(f).existsSync()).toList()..sort();
  if (present.isEmpty) {
    _report('no test reaches the ${changed.length} changed file(s).');
    _sayReds(redsTo, const []);
    exit(0);
  }

  _report('${present.length} of ${tests.length} test files reach the '
      '${changed.length} changed file(s)'
      '${within == null ? '' : ' within $within import(s) — --wide asks every one'}'
      '${named.isEmpty ? '' : ', with the ${named.length} named'}.');
  if (spared != null && spared.hubs.isNotEmpty) {
    final hubs = spared.hubs.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    _report('⚠️not chosen for ${hubs.length} changed file(s) that more than '
        '$few tests import: '
        '${hubs.map((hub) => '${hub.key} (${hub.value})').join(', ')} — '
        'name what of theirs this change can break.');
  }
  final known = timesOnThisMachine();
  _report('longest first, by this machine\'s times '
      '(${present.where(known.containsKey).length} of ${present.length} '
      'files timed before).');
  await run(
    longestFirst(present, known),
    imports: imports,
    whole: wide ? '--wide' : null,
  );
}

/// What `master_check` reads a run by: the files red in [batches] but those
/// [setAside] — flaky in this run, or quarantined — or null when a batch
/// that went [red] did not say what each of its files did.
List<String>? redsOf(
  Map<int, List<SuiteRun>> batches,
  Iterable<int> red,
  bool Function(String file) setAside,
) {
  final told = red.every((i) {
    final runs = batches[i] ?? const <SuiteRun>[];
    return runs.isNotEmpty && runs.every((run) => run.green != null);
  });
  if (!told) return null;
  return [
    for (final runs in batches.values)
      for (final run in runs)
        if (run.green == false && !setAside(run.path)) run.path,
  ]..sort();
}

/// Writes [reds] to the file [to] names, one a line — what `master_check`
/// reads a run's verdict from — or nothing when none is named.
void _sayReds(String? to, Iterable<String> reds) {
  if (to == null) return;
  File(to).writeAsStringSync([for (final red in reds) '$red\n'].join());
}

/// This machine's result records for this checkout ([ResultCache]), keyed
/// through [imports] — the whole graph from [kGraphRoots] when not given.
ResultCache? _openCache([Map<String, Set<String>>? imports]) => _cacheOr(
  imports ?? buildImportGraph(roots: kGraphRoots),
  (unread) => _report('no result record this time — $unread could not be '
      'read — so every file runs.'),
);

/// [ResultCache.open] for this checkout through [imports]; when none can
/// be opened, [say] hears what could not be read.
ResultCache? _cacheOr(
  Map<String, Set<String>> imports,
  void Function(String unread) say,
) {
  final unread = <String>[];
  final cache = ResultCache.open(
    Directory.current.path,
    Platform.environment,
    imports,
    unread: unread.add,
  );
  if (cache == null) say(unread.join(', '));
  return cache;
}

/// [batch] written as bundles in the checkout at [root] ([bundlesOf]):
/// what to hand `flutter test` in its place, the files each entry runs, how
/// many files run alone, and the end that takes the batch's folder away.
({
  List<String> args,
  Map<String, List<String>> entries,
  int alone,
  void Function() end,
})
_writeBundles(
  List<String> batch,
  int i,
  String root, {
  required Map<String, int> known,
  required bool reversed,
}) {
  String read(String path) => File('$root/$path').readAsStringSync();
  final cut = bundlesOf(
    batch,
    read: read,
    timeOf: (path) => known[path] ?? kUntimedFileMs,
    reversed: reversed,
  );
  final folder = Directory('$root/$kBundleFolder/batch$i');
  if (folder.existsSync()) folder.deleteSync(recursive: true);
  folder.createSync(recursive: true);
  const toRoot = '../../..';
  File('${folder.path}/flutter_test_config.dart')
      .writeAsStringSync(bundleConfigSource(toRoot));
  final entries = <String, List<String>>{};
  for (var b = 0; b < cut.bundles.length; b++) {
    final entry =
        '$kBundleFolder/batch$i/bundle${'$b'.padLeft(3, '0')}_test.dart';
    File('$root/$entry').writeAsStringSync(
      entrySource(cut.bundles[b], read, toRoot: toRoot),
    );
    entries[entry] = cut.bundles[b];
  }
  return (
    args: longestFirst([...entries.keys, ...cut.alone], {
      ...known,
      for (final MapEntry(:key, :value) in entries.entries)
        key: workOf(value, known) * 1000,
    }),
    entries: entries,
    alone: cut.alone.length,
    end: () {
      try {
        folder.deleteSync(recursive: true);
      } on FileSystemException {
        // The next batch of this number in this checkout empties it.
      }
    },
  );
}

/// What each file of a bundled batch did ([runsOfFiles]), with its times
/// laid over the machine's record ([_keepTimes]).
///
/// Its greens go to a record of their own ([ResultCache.inCompany], which
/// has why); its times to everyone's (2026-11-23, card ci-heaviest-files-
/// draw-on-the-cpu: the CI shards deal the next run's files by them).
List<SuiteRun> _bundledRuns(
  File report,
  Map<String, List<String>> entries,
  ResultCache? cache, {
  required String root,
}) {
  if (!report.existsSync()) return const [];
  final List<SuiteRun> runs;
  try {
    runs = runsOfFiles(
      suiteRuns(report.readAsStringSync(), root: root),
      entries,
    );
  } on FileSystemException catch (e) {
    _report('the report of this batch could not be read: ${e.message}');
    return const [];
  }
  _keepTimes(runs);
  _keep(cache, runs, bundled: true);
  return runs;
}

/// The tests [report] says ended red ([redTests]), by their paths from
/// [root].
List<({String path, String name})> _redTestsIn(
  File report, {
  required String root,
}) {
  try {
    return redTests(report.readAsStringSync(), root: root);
  } on FileSystemException {
    return const [];
  }
}

/// The last lines of a red run: each file of [runs] whose red holds the
/// verdict back, and the first of its reason in [reasons].
///
/// 🆕관제 2027-01-02: a gate ended 「FAILED — batch(es) 1, 2 of 5」, four
/// files still red among thirty-three asked again; two were read and the
/// rest taken for the crowd's, and a real red cost the night an hour. Last,
/// for a run is read through `tail`, and a land reads these lines for who
/// is red (tool/lane.sh, `gates`).
List<String> redsAtTheEnd(
  Iterable<SuiteRun> runs,
  bool Function(String file) forgiven,
  Map<String, String> reasons,
) => [
  for (final file
      in {
        for (final run in runs)
          if (run.green != true && !forgiven(run.path)) run.path,
      }.toList()..sort())
    'RED $file · ${reasons[file] ?? 'the report says nothing of it: it '
        'did not end, or never began'}',
];

/// [skipsSaid] of the report in the file [report], and nothing where there is
/// none to read.
List<String> _skipsIn(File report, {required String root}) {
  try {
    return skipsSaid(report.readAsStringSync(), root: root);
  } on FileSystemException {
    return const [];
  }
}

/// [redWords] of the report in the file [report], and nothing where there is
/// none to read.
Map<String, List<String>> _redWordsIn(File report, {required String root}) {
  try {
    return redWords(report.readAsStringSync(), root: root);
  } on FileSystemException {
    return const {};
  }
}

/// The files [report] says stood when their batch was cut ([stoodFiles]),
/// by their paths from [root].
Set<String> _stoodIn(File report, {required String root}) {
  try {
    return stoodFiles(report.readAsStringSync(), root: root);
  } on FileSystemException {
    return const {};
  }
}

/// The batches a red-again pass runs [reds] in: each of [stood] — those
/// that stood when their bundled batch was cut — in a batch of its own, the
/// other reds together.
///
/// 🚨ALONE IS ONE FILE A BATCH (관제 2026-11-24 06:2x, card the-wide-check-
/// takes-five-hours): the pass is to tell whose a stop was (관제 11-23 22:3x
/// (가)), and PR 1504's Linux shard 5 ran its two stood files as one batch
/// at two suites — cut again after 15 minutes with both still running, so
/// nothing told whether each stops or one held the other. A red that ended
/// needs no such answer, so the rest still share a batch.
List<List<String>> rerunsOf(Set<String> reds, Set<String> stood) {
  final alone = reds.where(stood.contains).toList()..sort();
  final together = reds.where((file) => !stood.contains(file)).toList()
    ..sort();
  return [
    for (final file in alone) [file],
    if (together.isNotEmpty) together,
  ];
}

/// Says each file of [lost] — red in a bundle, green alone — with its place
/// in the bundle it ran in ([bundleOf], [placeInBundle]) and the tests that
/// were red there ([reds]) — or that it stood when its batch was cut
/// ([stood]) — and each bundle that went red as a whole: what the census
/// reads.
void _sayLostIsolation(
  Set<String> lost,
  List<({String path, String name})> reds,
  Map<String, List<String>> bundleOf, {
  required Set<String> stood,
}) {
  if (lost.isNotEmpty) {
    _report('⚠️${lost.length} file(s) LOST THEIR ISOLATION in a bundle — '
        'red there, green alone, so the verdict is the run alone. What went '
        'red in the bundle:');
  }
  for (final file in lost.toList()..sort()) {
    final tests = [
      for (final red in reds)
        if (red.path == file) red.name,
    ];
    final bundle = bundleOf[file];
    final place = bundle == null ? '' : ' (${placeInBundle(file, bundle)})';
    _report('  $file$place — ${stood.contains(file) ? 'it stood there '
              'till its batch was cut' : tests.isEmpty ? 'nothing of its '
              'own: its bundle went red as a whole' : tests.join(' · ')}');
  }
  for (final red in reds) {
    if (isBundleEntry(red.path)) {
      _report('⚠️a bundle went red as a whole: ${red.path} — ${red.name}');
    }
  }
}

/// What a batch's [report] says of each file ([suiteRuns]), with its times
/// and greens laid over the machine's records ([updatePairs]) — its paths
/// read from [root], the checkout it ran in (this one unless named).
List<SuiteRun> _recordBatch(File report, ResultCache? cache, {String? root}) {
  if (!report.existsSync()) return const [];
  final List<SuiteRun> runs;
  try {
    runs = suiteRuns(
      report.readAsStringSync(),
      root: root ?? Directory.current.path,
    );
  } on FileSystemException catch (e) {
    _report('the report of this batch could not be read: ${e.message}');
    return const [];
  }
  _keepTimes(runs);
  _keep(cache, runs);
  return runs;
}

/// Lays what each file of [runs] took over this machine's times record
/// ([timesRecord], [merged]).
void _keepTimes(List<SuiteRun> runs) {
  final file = timesRecord(Platform.environment);
  final measured = timesOf(runs);
  try {
    if (file != null && measured.isNotEmpty) {
      updatePairs(file, (known) => merged(timesIn(known), measured));
    }
  } on FileSystemException catch (e) {
    _report('what this batch said was not kept: ${e.message}');
  }
}

/// Lays [runs] over the green record of [cache] ([ResultCache.keep]).
void _keep(ResultCache? cache, List<SuiteRun> runs, {bool bundled = false}) {
  try {
    cache?.keep(runs, bundled: bundled);
  } on FileSystemException catch (e) {
    _report('what this batch said was not kept: ${e.message}');
  }
}

/// The key of what each test reads in this checkout as it is NOW — the
/// bytes and the imports measured again ([ResultCache.open]) — or null when
/// no key can be made.
String? Function(String file)? _keysNow() => _cacheOr(
  buildImportGraph(roots: kGraphRoots),
  (unread) => _report('what the reds read cannot be keyed now — $unread '
      'could not be read.'),
)?.keyFor;

String? _flagValue(List<String> args, String name) {
  final i = args.indexOf(name);
  return (i >= 0 && i + 1 < args.length) ? args[i + 1] : null;
}

void _report(String message) => stdout.writeln('[affected] $message');

/// Why the checkout at [there] cannot run half of this run's batches
/// beside it ([runInBatches]) — or null when it can: another checkout, at
/// the commit this one ([here]) is at, neither holding a change nobody
/// committed. What it finds green is kept as this checkout's
/// ([ResultCache]), so what it runs must be what this one holds.
String? twinRefusal({
  required String here,
  required String? there,
  required String? hereHead,
  required String? thereHead,
  required bool hereClean,
  required bool thereClean,
}) {
  if (there == null) return 'it is not a git checkout';
  if (there == here) return 'it is this checkout';
  if (hereHead == null || hereHead != thereHead) {
    return 'it is at ${thereHead ?? '(no commit)'}, this checkout at '
        '${hereHead ?? '(no commit)'}';
  }
  if (!hereClean) return 'this checkout holds changes nobody committed';
  if (!thereClean) return 'it holds changes nobody committed';
  return null;
}

/// The checkout [asked] names, as this run's twin ([twinRefusal]) — or the
/// run refused, as any flag asked wrongly is.
String _twinAt(String asked) {
  String? git(String where, List<String> args) {
    final result = Process.runSync('git', ['-C', where, ...args]);
    return result.exitCode == 0 ? (result.stdout as String).trim() : null;
  }

  final here = git('.', ['rev-parse', '--show-toplevel'])!;
  final there = git(asked, ['rev-parse', '--show-toplevel']);
  final refusal = twinRefusal(
    here: here,
    there: there,
    hereHead: git(here, ['rev-parse', 'HEAD']),
    thereHead: there == null ? null : git(there, ['rev-parse', 'HEAD']),
    hereClean: git(here, ['status', '--porcelain'])?.isEmpty ?? false,
    thereClean:
        there != null && (git(there, ['status', '--porcelain'])?.isEmpty ?? false),
  );
  if (refusal != null) {
    stderr.writeln('--twin $asked: $refusal.');
    exit(2);
  }
  return there!;
}

Directory? _repoRoot() {
  final result = Process.runSync('git', ['rev-parse', '--show-toplevel']);
  if (result.exitCode != 0) return null;
  return Directory((result.stdout as String).trim());
}

/// Committed changes against the merge base, plus whatever is still in the
/// working tree — the edit-run loop is mostly the latter.
/// Whether this checkout holds the commit [sha] — a landing that
/// `master_check` named.
bool _carries(String sha) =>
    Process.runSync('git', ['merge-base', '--is-ancestor', sha, 'HEAD'])
        .exitCode ==
    0;

/// Why nothing is compared with the base [asked] for by name, or null.
///
/// ↩️A base that had landed and was gone read as 「nothing has changed」, and
/// the run ended 0: a lane was called green with none of its tests asked
/// (2027-01-03, and its land went down on one of them).
String? baseRefusal(
  String? asked, {
  required bool Function(String name) isACommit,
}) => asked == null || isACommit(asked)
    ? null
    : '--base $asked: no such commit here, so nothing is compared with it';

Set<String> _changedFiles(String base) {
  final merged = <String>{};
  final mergeBase =
      Process.runSync('git', ['merge-base', base, 'HEAD']).stdout as String;
  final from = mergeBase.trim().isEmpty ? base : mergeBase.trim();
  merged.addAll(_gitLines(['diff', '--name-only', from, 'HEAD']));
  merged.addAll(_gitLines(['diff', '--name-only', 'HEAD']));
  merged.addAll(_gitLines(['diff', '--name-only', '--cached']));
  merged.addAll(_gitLines(['ls-files', '--others', '--exclude-standard']));
  return merged.where((f) => f.isNotEmpty).toSet();
}

/// What a run says of a tree that holds commits of other lanes [base] does
/// not — [merged], each lane's tip that [head] holds, and how many commits
/// that is — or null of one that lies on [base] alone. A lane's own, [branch],
/// is not another's, nor one that ends where this tree does.
///
/// ↩️2027-01-02: a landing laid a lane on the two before it in the bundle
/// and did not land it. Its owner measured that tree as its own, and told
/// 유저 whose the fault was from it (관제).
String? onOtherLanes({
  required Map<String, String> merged,
  required String head,
  required String branch,
  required int Function(String tip) commits,
  String base = 'master',
}) {
  final others = {
    for (final MapEntry(key: lane, value: tip) in merged.entries)
      if (lane != branch && tip != head) lane: commits(tip),
  };
  if (others.isEmpty) return null;
  final most = others.values.reduce((a, b) => a > b ? a : b);
  return '⚠️this tree lies on $most commit(s) $base does not hold, of other '
      'lanes: ${others.keys.join(', ')} — what is red or slow here may be '
      'theirs.';
}

String? _onOtherLanes(String base) {
  final merged = {
    for (final line in _gitLines([
      'for-each-ref',
      '--merged=HEAD',
      '--no-merged=$base',
      '--format=%(refname:short) %(objectname)',
      'refs/heads/work',
    ]))
      line.split(' ').first: line.split(' ').last,
  };
  if (merged.isEmpty) return null;
  return onOtherLanes(
    merged: merged,
    head: _gitLines(['rev-parse', 'HEAD']).firstOrNull ?? '',
    branch: _gitLines(['branch', '--show-current']).firstOrNull ?? '',
    commits: (tip) => _gitLines(['rev-list', '$base..$tip']).length,
    base: base,
  );
}

/// Whether the checkout [root] holds its commits and nothing else: what a
/// lane has to hold to be called firm.
bool _nothingUncommitted(String root) {
  final said = Process.runSync(
    'git',
    ['status', '--porcelain'],
    workingDirectory: root,
  );
  return said.exitCode == 0 && (said.stdout as String).trim().isEmpty;
}

List<String> _gitLines(List<String> args) {
  final result = Process.runSync('git', args);
  if (result.exitCode != 0) return const [];
  return (result.stdout as String)
      .split('\n')
      .map((l) => l.trim().replaceAll('\\', '/'))
      .where((l) => l.isNotEmpty)
      .toList();
}

/// The files `flutter test` runs as suites, out of [graph].
///
/// The graph covers everything under test/ — helpers, fixtures and
/// flutter_test_config.dart included, because tests reach their changed
/// dependencies through those. Only files flutter test will actually run
/// as a suite may be handed back, though: passing it the config would ask
/// it to run a file that defines no tests.
List<String> _suitesIn(Map<String, Set<String>> graph) =>
    graph.keys.where(isSuite).toList()..sort();

/// Every suite there is, named — what `--all` and a blanket file run.
List<String> _wholeSuite() =>
    _suitesIn(buildImportGraph(roots: const ['test']));


/// How many characters of arguments one invocation may carry.
///
/// `flutter` is a .bat, so on Windows the whole command line goes through
/// cmd.exe's ~8191-character buffer whatever launched it. A selection of
/// 214 files is about 9,800 characters, and the failure is not subtle —
/// "コマンド ラインが長すぎます", exit 1, no tests run. The CI shard action
/// carried `xargs -0 -s 6000` against this exact wall from the day it was
/// written (measured there: 182 paths, 8284 characters, died in 598ms; 91
/// paths, 4105 characters, fine) — a second copy of this rule until its
/// shards ran their slices through here (ci-shards-crowd-the-collector-
/// pins, 10-24). This tool shipped without it and was caught the first
/// time somebody changed a widely-imported file.
///
/// 6000 keeps 2k of daylight below the real ceiling. Elsewhere ARG_MAX is
/// megabytes and one batch is always enough.
/// ↩️Since 2026-11-20 that is the ceiling only when the tool is reached
/// through the .bat ([flutterLaunch]); past it the line is
/// [kDirectArgBudget].
const kBatArgBudget = 6000;

/// How many characters of arguments one invocation may carry when the tool
/// is started without the .bat ([flutterLaunch]): CreateProcess takes
/// 32,767 for the whole line, and the dart.exe and the two words before
/// the arguments are a few hundred of them.
const kDirectArgBudget = 30000;

/// Whether [batch] fits one invocation's budget ([FlutterLaunch.argBudget])
/// — off Windows any batch does. A file that is somehow longer than the
/// whole budget still goes out alone ([timedBatches] ends at one file a
/// batch) rather than being dropped — failing loudly beats running less
/// than we said we would.
bool _fitsTheCommandLine(List<String> batch) =>
    !Platform.isWindows ||
    batch.fold(0, (length, file) => length + file.length + 1) <=
        _launch.argBudget;

/// How a batch starts `flutter test` here: the program, the words before
/// the tool's own, what to add to its environment, whether it goes through
/// the shell, and how long its arguments may be.
typedef FlutterLaunch = ({
  String executable,
  List<String> leading,
  Map<String, String> environment,
  bool shell,
  int argBudget,
});

/// 🆕PAST THE .BAT (2026-11-20, card the-wide-check-takes-five-hours). On
/// Windows `flutter` is a .bat, and every call of it takes one lock for the
/// whole machine (bin/cache/flutter.bat.lock) and runs git and PowerShell
/// inside it before the tool starts — and goes through cmd.exe, whose 8191
/// characters cut the wide check of 11-20 into 39 batches of about a
/// hundred files, each paying its own start ([kBatArgBudget]). The .bat
/// ends by calling the SDK's dart on the tool's snapshot; that call is
/// made here directly when the SDK [environment] reaches
/// ([flutterRootsIn]) has the three files it needs — `tool/run.sh` reaches
/// the SDK's dart past the same lock for the same reason (10-18).
///
/// ⚖️What the .bat would have done first is not done: rebuilding the
/// snapshot after Flutter itself changed. Every lane opens with a
/// `flutter pub get` and every land runs `flutter analyze`, both through
/// the .bat, so the snapshot is rebuilt the first time either runs after
/// an upgrade — a batch started before that runs the tool it finds.
/// ⛔Copying the .bat's checks here would be a second copy of Flutter's
/// own rule.
FlutterLaunch flutterLaunch(
  Map<String, String> environment, {
  required bool windows,
  bool Function(String path) exists = _exists,
}) {
  if (windows) {
    for (final root in flutterRootsIn(environment)) {
      final dart = '$root\\bin\\cache\\dart-sdk\\bin\\dart.exe';
      final snapshot = '$root\\bin\\cache\\flutter_tools.snapshot';
      final packages =
          '$root\\packages\\flutter_tools\\.dart_tool\\package_config.json';
      if ([dart, snapshot, packages].every(exists)) {
        return (
          executable: dart,
          leading: ['--packages=$packages', snapshot],
          environment: {'FLUTTER_ROOT': root},
          shell: false,
          argBudget: kDirectArgBudget,
        );
      }
    }
  }
  return (
    executable: windows ? 'flutter.bat' : 'flutter',
    leading: const [],
    environment: const {},
    shell: true,
    argBudget: kBatArgBudget,
  );
}

bool _exists(String path) => File(path).existsSync();

/// This machine's [flutterLaunch], read once a run.
final FlutterLaunch _launch = flutterLaunch(
  Platform.environment,
  windows: Platform.isWindows,
);

/// How long a batch should run at the suites the line gave it, in seconds
/// — what [nextBatch] cuts to.
///
/// 🗣️유저 10-20: 「계속 10줄 중 아까 낮처럼 2개쓴다거나 지금처럼 6개만쓴다거나
/// 이런거 안일어나게 하고싶어」. The line now hands a run what is left of its
/// share (`suitesToRun`), which may be two suites where it wanted five; a
/// batch cut to a fixed work would then hold those two for twenty minutes.
/// Cut to the suites it was given, every batch runs about this long however
/// many it got, and the run asks again — for more, once more stand free.
/// ⚖️Five minutes against the 5~15s a `flutter test` takes to start: the
/// line decides again at least that often, for a few percent.
/// ↩️It was forty machine-minutes a batch (`kBatchWork`, 유저 10-20 Q6),
/// cut before the run began.
const kBatchWall = 300;

/// The batch to run next out of [left] at [suites] suites: as much work as
/// they do in [kBatchWall], dealt the way every batch is ([timedBatches]) —
/// so it starts on heavy files and ends on light ones — and never past
/// [fits].
///
/// 🧮A BATCH LASTS AS LONG AS ITS LONGEST FILE, SO IT IS FILLED TO THAT
/// (2026-12-27, card a-batchs-last-long-file-holds-its-places-idle): a file
/// of fourteen minutes went out with five minutes' work beside it, and its
/// run held every suite but one idle for the other nine — on 12-20 five
/// suites for twenty-one minutes on one file. The line waits for that file
/// either way. 🧪Reckoned from the main PC's own times: the canvas's 345
/// files at ten suites, 31 minutes at 54% of them → 17 at 99%; the whole
/// suite, 193 at 80% → 159 at 96%. What is left at a run's end is the
/// line's to give to another ([Standing.longest]).
///
/// ⏱️AT ONE SUITE IT LEAVES THE FILES LONGER THAN THAT WALL TO A BATCH WITH
/// MORE, while there are others (2026-12-30, card a-lone-batch-leaves-the-
/// twin-checkout-idle). One suite is what stood free at that moment, and the
/// line decides again only as the batch ends: on 12-29 the wide check began
/// at one, on a file of fourteen minutes, and the five more kept for it
/// (`wideCheckShare`) stood free for fifteen, thirteen runs waiting.
///
/// ⏱️AND SO DOES A RUN THAT STANDS LAST, AT ANY NUMBER ([last]): the line
/// gives it what nobody wants because whoever comes waits for no more than
/// one batch of five minutes (`suitesToRun`). Filled to its longest file, one
/// held its places for thirty-two (2027-01-03, card a-wide-run-holds-its-
/// places-till-its-batch-ends). Its long files go at the end, one a suite:
/// each gives its place back as it ends ([FilesOver]).
///
/// 🚨THE WHOLE SUITE IS CUT LIKE ANY SELECTION. An empty command is the
/// whole suite, so the whole suite once went out as one command with the
/// collector's pins in it ([partitionByTag]) — and the parked-transform
/// pin went red in that crowd a third time (2026-09-23, 「16 tiles, 16 still
/// alive」, green in its own batch). Since 유저 10-20 Q6 a whole suite names
/// its files ([_wholeSuite]), and ⛔no batch is ever empty.
///
/// ⚙️WHERE THE MACHINE HAS NO LINE ([inTheLine] false) a batch is all of
/// [left] that fits: the wall is how long a line goes without deciding again,
/// and there none decides. A CI shard of five hundred untimed files cut to
/// it at one suite would pay a `flutter test` start every thirty files.
List<String> nextBatch(
  List<String> left,
  Map<String, int> known, {
  required int suites,
  required bool inTheLine,
  bool last = false,
  bool Function(List<String> batch) fits = _fitsTheCommandLine,
}) {
  final soonOver = inTheLine && (suites == 1 || last)
      ? [for (final f in left) if (longestOf([f], known) <= kBatchWall) f]
      : const <String>[];
  if (inTheLine && last && soonOver.isEmpty) {
    return longestFirst(left, known).take(suites).toList();
  }
  final from = soonOver.isEmpty ? left : soonOver;
  return timedBatches(
    from,
    known,
    work: inTheLine
        ? suites * math.max(kBatchWall, longestOf(from, known))
        : workOf(from, known) + 1,
    fits: fits,
  ).first;
}

/// Runs [files] batch by batch ([partitionByTag]), kind by kind in
/// [kRunOrder]: each cut as it goes to the suites each batch is given
/// ([nextBatch]), but each real-time pin as a batch of one and the pins
/// that wait for the collector as one batch of their own. [here] stands in
/// the line for the files still to run and runs each batch on the engine its
/// [BatchKind] names.
///
/// 🆕A SECOND COMPILER (2026-11-20, card the-wide-check-takes-five-hours).
/// `flutter test` compiles one file at a time (flutter_tools'
/// TestCompiler, 「one compilation request at a time」), and the light
/// files that are most of the wide check ran at that compiler's pace —
/// eighteen suites mostly stood in its queue. Given [twin], another checkout
/// of the same commit runs batches of the crowd beside the first — its own
/// `flutter test`, its own compiler. Measured on 200 light files at eight
/// suites: 251 s as one run, 188 · 203 s as two.
/// The batches that run apart (the collector's, the real-time pins, the
/// engines' own) are never beside another: what they are apart from is
/// company.
///
/// 🚨NEITHER CHECKOUT WAITS FOR THE OTHER (관제 2027-01-02): each stands in
/// the line by itself and takes the next batch as its own ends, out of one
/// list. ↩️Till then one take was cut in two halves that ended together: that
/// morning the wide check began at three suites a half beside other runs, and
/// seven of its twelve stood free for as long as the longer half ran.
///
/// 🚨A CHECKOUT THAT STARTS NOTHING IS LEFT, AND ITS FILES RUN IN THE OTHER
/// (관제 2026-12-26, card a-dead-tester-took-half-the-wide-check). A side
/// answers whether its batch ran at all. One that did not has failed at its
/// checkout, not at its files: the files stand in the line again and nothing
/// more is handed to that checkout. That day one checkout started nothing for
/// an hour, and every second batch of the wide check went into it — 24
/// batches, 1,147 files nobody ran. Once no checkout is left the run stops
/// there, and what ran nowhere is returned.
Future<List<String>> runInBatches(
  List<String> files, {
  required Map<String, int> known,
  required bool inTheLine,
  required String Function(String path) read,
  required RunSide here,
  RunSide? twin,
  bool Function() last = _never,
}) async {
  var sides = [here, ?twin];
  final split = partitionByTag(files, read);
  for (final (at, kind) in kRunOrder.indexed) {
    var left = split[kind]!;
    var stopped = false;
    var taking = 0;
    bool wanted() => left.isNotEmpty && !stopped;

    // Takes batches till none is left: whether every one of them ran.
    Future<bool> keepOn(RunSide side, {required bool beside}) async {
      try {
        while (wanted()) {
          final suites = await side.take(
            kind == BatchKind.realtime ? [left.first] : left,
            half: taking > 1,
            wanted: wanted,
          );
          try {
            // The other took the last of them while this one stood in line.
            if (!wanted()) break;
            final batch = switch (kind) {
              BatchKind.realtime => [left.first],
              BatchKind.collector => left,
              _ => nextBatch(
                left,
                known,
                suites: suites,
                inTheLine: inTheLine,
                last: last(),
              ),
            };
            left = _without(left, batch);
            if (!await side.run(batch, suites, kind: kind)) {
              left = [...batch, ...left];
              return false;
            }
          } finally {
            side.putDown();
          }
        }
        return true;
      } catch (_) {
        stopped = true;
        rethrow;
      } finally {
        taking--;
        // It keeps no suites from anyone while the other ends.
        if (beside) side.stepOut();
      }
    }

    while (left.isNotEmpty) {
      if (sides.isEmpty) {
        return [
          ...left,
          for (final later in kRunOrder.skip(at + 1)) ...split[later]!,
        ];
      }
      final those = kind == BatchKind.crowd ? sides : [sides.first];
      taking = those.length;
      final ran = await Future.wait([
        for (final side in those) keepOn(side, beside: those.length > 1),
      ]);
      sides = [
        for (final (i, side) in sides.indexed)
          if (i >= ran.length || ran[i]) side,
      ];
    }
  }
  return const [];
}

/// One checkout a run hands batches to ([runInBatches]), and its own place in
/// the machine's line: [take] stands there for the files still to run, for no
/// longer than they are wanted, and says how many suites the next batch has —
/// no more than half of them while the other checkout takes too; [putDown]
/// hands them back once the batch has ended, [stepOut] the place as well.
typedef RunSide = ({
  RunBatch run,
  Future<int> Function(
    List<String> left, {
    required bool half,
    required bool Function() wanted,
  })
  take,
  void Function() putDown,
  void Function() stepOut,
});

/// Runs one batch in one checkout, and answers whether it ran: false when
/// not one test started there ([runInBatches]).
typedef RunBatch =
    Future<bool> Function(
      List<String> batch,
      int suites, {
      required BatchKind kind,
    });

bool _never() => false;

/// [left] but the files of [ran], in [left]'s order.
List<String> _without(List<String> left, List<String> ran) {
  final gone = ran.toSet();
  return [for (final file in left) if (!gone.contains(file)) file];
}

/// The console reporter every batch asks for, whatever machine it runs on.
///
/// 🚨★★★THE CONSOLE IS READ, SO ITS SHAPE IS NAMED. Three readers take the
/// batch's output as it passes — whether any test ran ([_testOutput]), how
/// many were skipped ([lastSkipCount]) and when one last finished
/// ([BatchSilence]) — and all three read the counter `+N ~N -N:`. Left
/// unnamed, package:test picks `expanded` here (a pipe, on Windows) but
/// `github` inside GitHub Actions, which prints `✅ <path>: <name>` and no
/// counter at all. 🧪2026-10-28, bundle PR #1485 (card
/// ci-silent-batch-cut-reads-no-counter): the first CI to run its shards
/// through this tool cut all three at exactly fifteen minutes — 25,643 log
/// lines and not one counter, so the silence watch never saw a test finish.
const kReporter = '--reporter=expanded';

/// What one batch hands `flutter test`: [files], and at most [concurrency]
/// suites at once when one is given.
///
/// --no-pub because resolving again buys nothing between two runs of the
/// same checkout, and on a loaded machine every process launch is felt.
///
/// 🗣️[concurrency] because the machine is someone's (유저 2026-09-24:
/// 「부하 좀 강도? 낮출수없나. pc가 너무느린데」): left out, `flutter test`
/// runs as many suites as there are cores, and a run of a thousand files
/// takes the whole machine for half an hour.
///
/// [report] is where the batch leaves a JSON report beside its console —
/// the times [longestFirst] orders the next run by. The console a session
/// reads is the same.
///
/// [kind] names the engine the batch runs on ([BatchKind.engineFlags]).
List<String> flutterTestArguments(
  List<String> files, {
  int? concurrency,
  String? report,
  required BatchKind kind,
}) => [
  'test',
  '--no-pub',
  kReporter,
  ...kind.engineFlags,
  if (concurrency != null) '--concurrency=$concurrency',
  if (report != null) '--file-reporter=json:$report',
  ...files,
];

Future<int> _runTests(
  List<String> files, {
  required bool listOnly,
  int? concurrency,
  ResultCache? cache,
  bool useCache = true,
  required Set<String> changed,
  String? redsTo,
  String? wordsTo,
  bool inTheLine = true,
  bool firstInLine = false,
  bool lastInLine = false,
  bool lands = false,
  String? twin,
  ({bool reversed})? bundle,
}) async {
  final selected = useCache && cache != null
      ? _withoutStillGreen(
          files,
          cache,
          changed: changed,
          bundled: bundle != null,
        )
      : files;
  if (selected == null) {
    _report(listOnly
        ? 'nothing to run — every file was green with these inputs.'
        : 'PASSED (no batch — every file was green with these inputs, '
            'exit 0)');
    if (!listOnly) _sayReds(redsTo, const []);
    return 0;
  }
  // The collector-waiting pins go last and by themselves.
  final split = partitionByTag(selected, (path) => File(path).readAsStringSync());
  if (listOnly) {
    for (final kind in kRunOrder) {
      split[kind]!.forEach(stdout.writeln);
    }
    return 0;
  }

  for (final kind in kRunOrder) {
    final those = split[kind]!;
    final apart = switch (kind) {
      BatchKind.crowd => null,
      BatchKind.collector =>
        'pin(s) wait for the garbage collector ($gcTagMarker) and run in a '
            'batch of their own — in company they report a holder that has '
            'already let go.',
      BatchKind.gpu =>
        'file(s) draw with Flutter GPU ($gpuTagMarker) and run in batches '
            'of their own, with ${kind.engineFlags.join(' ')} — on Skia '
            'they can only skip.',
      BatchKind.impeller =>
        'file(s) need the Impeller tester ($impellerTagMarker) and run in '
            'batches of their own, with ${kind.engineFlags.join(' ')} — on '
            'Skia they can only skip.',
      BatchKind.realtime =>
        'file(s) read a running device on time ($realtimeTagMarker) and run '
            'one at a time — in company their reader is starved past the '
            'moment it reads.',
    };
    if (apart != null && those.isNotEmpty) _report('${those.length} $apart');
  }

  var skipped = 0;
  final skips = <String>{};
  final exits = <int, int>{};
  final runsOf = <int, List<SuiteRun>>{};
  final flaky = <String>{};
  final moved = <String>{};
  final unkeyed = <String>{};
  // 🆕Bundled ([bundlesOf]): the files red in a bundle, the tests that were
  // red there, and those of the files that were green alone after.
  final redInBundle = <String>{};
  final bundledReds = <({String path, String name})>[];
  // What each file was red with, by the last run that says so ([redWords]).
  final words = <String, List<String>>{};
  // Each file's bundle, in the order it ran: a batch's entries are gone as
  // it ends ([placeInBundle] says why the census needs them).
  final bundleOf = <String, List<String>>{};
  final lostIsolation = <String>{};
  // 🆕The files of a bundle that stood when their batch was cut
  // ([stoodFiles]) run once more alone, as a file red in its bundle does —
  // that run says whose the stop was: red or cut again, the file's; green,
  // the bundle's, and it is named with those that lost their isolation.
  // The batch stays red all the same: the files it never reached ran
  // nowhere. 🗣️관제 2026-11-23 22:3x (card the-wide-check-takes-five-
  // hours, (가)): PR 1503's Linux shard 4 stood fifteen minutes in the first
  // file of two bundles, and nothing said whether the bundle or the file
  // stopped it — a cut file ran nowhere again.
  final stoodInCut = <String>{};
  // The files of a batch cut with none of its tests open ([_BatchResult.
  // stoodIdle]): no test of theirs stood, so they run once more, as if the
  // batch had not been.
  final idled = <String>[];
  // What ran nowhere, once no checkout was left that starts a batch
  // ([runInBatches]).
  final nowhere = <String>[];
  final unrun = <String>[];
  final slow = <SlowTest>[];
  final reports = takeReportsFolder();
  // ②THE MACHINE'S ONE LINE (`test_queue.dart`, 유저 tests-crowd-the-
  // machine-Q1 · Q3 · Q6): this run keeps one place in it, and every batch
  // takes the suites the line gives it then, by the work still to do. A
  // CI shard takes none ([lineFor], [outsideTheLine]).
  final known = timesOnThisMachine();
  var launched = 0;
  final times = RunTimes();
  final started = DateTime.now();
  // When each checkout last asked the line, by its path (null is here).
  final askedAt = <String?, DateTime>{};
  sweepHeldAssets(Directory.current.path);
  if (twin != null) sweepHeldAssets(twin);
  Future<void> runBatches(Turn turn) async {
    final twinTurn = twin == null ? null : turn.another();
    // Runs every file of [files] in batches ([runInBatches]) and hands
    // [record] each batch's number, report, result and the checkout it ran
    // in — but one that stood idle where [idleGoesBack], whose files go to
    // [idled].
    Future<void> runAll(
      List<String> files,
      void Function(
        int i,
        File report,
        _BatchResult result,
        String root,
        Map<String, List<String>>? entries,
      )
      record, {
      bool bundled = false,
      bool idleGoesBack = false,
    }) async {
      // One start of [batch]: whether any test ran.
      Future<bool> start(
        List<String> batch,
        int suites,
        BatchKind kind, {
        String? checkout,
      }) async {
        final i = launched++;
        final began = DateTime.now();
        final inLine = began.difference(askedAt[checkout] ?? started);
        final where = checkout ?? Directory.current.path;
        final made = bundle != null && bundled && kind == BatchKind.crowd
            ? _writeBundles(
                batch,
                i,
                where,
                known: known,
                reversed: bundle.reversed,
              )
            : null;
        _report('batch ${i + 1}: ${batch.length} file(s) at $suites '
            'suite(s)${switch (kind) {
              BatchKind.crowd => '',
              BatchKind.collector => ' — the pins',
              BatchKind.gpu => ' — on Impeller with Flutter GPU',
              BatchKind.impeller => ' — on Impeller',
              BatchKind.realtime => ' — a real-time pin, alone',
            }}${made == null ? '' : ' — as ${made.entries.length} '
                  'bundle(s)${made.alone == 0 ? '' : ' and ${made.alone} '
                        'file(s) alone'}'}'
            '${checkout == null ? '' : ' — in the twin checkout'}'
            ' — at ${clockAt(began)}, ${spanOf(inLine)} in line');
        final report = File('${reports.folder.path}/batch$i.json');
        _BatchResult? ran;
        try {
          final result = ran = await _flutterTest(
            made?.args ?? batch,
            concurrency: suites,
            report: report.path,
            kind: kind,
            keep: (checkout == null ? turn : twinTurn!).keep,
            checkout: checkout,
          );
          final ends = result.ranTests
              ? endsSaid(result.ends, batch, result.exitCode)
              : null;
          if (ends != null) _report('batch ${i + 1}: $ends');
          if (ranNowhere(
            kind: kind,
            exitCode: result.exitCode,
            noContext: result.noContext,
          )) {
            unrun.addAll(batch);
            _report('⚠️batch ${i + 1} DID NOT RUN — this machine\'s tester '
                'could not make the context ${kind.engineFlags.join(' ')} '
                'asks for ($kNoTesterContext). Its files are neither red '
                'nor green.');
          } else if (result.startedNothing) {
            return false;
          } else if (result.stoodIdle && idleGoesBack) {
            idled.addAll(batch);
          } else {
            record(i, report, result, where, made?.entries);
          }
          return true;
        } finally {
          made?.end();
          final wall = DateTime.now().difference(began);
          final own = ran?.ownClock;
          times.add(inLine: inLine, wall: wall, own: own);
          _report('batch ${i + 1} ran ${spanOf(wall)} — '
              '${own == null ? 'no clock of its tests heard' : 'its tests\' '
                    'own clock ${spanOf(own)}'}'
              '${ran == null ? '' : ' · '
                    '${cpuSaid(ran.spent, wall, Platform.numberOfProcessors)}'}');
        }
      }

      // 🚨A BATCH THAT RAN NOTHING IS NEITHER RED NOR GREEN (관제
      // 2026-12-26, card a-dead-tester-took-half-the-wide-check). It exits
      // non-zero with no test result at all — flutter could not start — and
      // reading that as a failing test costs an hour. It did on this tool's
      // first day in anger, when an over-long command line made cmd.exe
      // refuse to launch flutter: exit 1 and one mojibake line, at a glance
      // a red suite. So it is told by whether any result appeared, not by an
      // error string we cannot even decode. ↩️Till that day it was counted
      // among the red and said once the run was over.
      //
      // What holds the checkout's libraries steps aside ([stepAsideIn]) and
      // it starts once more, at once: a second time in a row is this
      // checkout's answer, and [runInBatches] hands it nothing more.
      Future<bool> launch(
        List<String> batch,
        int suites,
        BatchKind kind, {
        String? checkout,
      }) async {
        if (await start(batch, suites, kind, checkout: checkout)) return true;
        final where = checkout ?? Directory.current.path;
        final held = stepAsideIn(where);
        _report('⚠️not one test ran in $where — the files of that batch are '
            'neither red nor green. '
            '${held.moved.isEmpty ? '' : 'A process that will not go holds '
                  '${held.moved.join(', ')}: moved to '
                  '$kHeldAssets. '}'
            '${held.stuck.isEmpty ? '' : '${held.stuck.join(', ')} can be '
                  'neither deleted nor moved. '}'
            'It starts there once more.');
        askedAt[checkout] = DateTime.now();
        if (await start(batch, suites, kind, checkout: checkout)) return true;
        _report('🚨twice in a row not one test ran in $where — the launch '
            'error is above, and nothing more is run there.');
        return false;
      }

      RunSide side(Turn turn, String? checkout, RunBatch run) {
        var stillToRun = 0;
        return (
          run: (batch, suites, {required kind}) {
            turn.moreToCome = stillToRun > batch.length;
            return run(batch, suites, kind: kind);
          },
          take: (left, {required half, required wanted}) {
            askedAt[checkout] = DateTime.now();
            stillToRun = left.length;
            return turn.take(
              files: filesNamed(left)?.length,
              work: workOf(left, known),
              longest: longestOf(left, known),
              half: half,
              wanted: wanted,
            );
          },
          putDown: turn.putDown,
          stepOut: turn.stepOut,
        );
      }

      nowhere.addAll(await runInBatches(
        files,
        known: known,
        // A gate's batches are as short as the line's: it takes more suites
        // as what ran in the line before it ends ([suitesFreeOf]).
        inTheLine: inTheLine || queueFolder(Platform.environment) != null,
        last: () => turn.last,
        read: (path) => File(path).readAsStringSync(),
        here: side(
          turn,
          null,
          (batch, suites, {required kind}) => launch(batch, suites, kind),
        ),
        twin: twinTurn == null
            ? null
            : side(
                twinTurn,
                twin,
                (batch, suites, {required kind}) =>
                    launch(batch, suites, kind, checkout: twin),
              ),
      ));
    }

    void keep(
      int i,
      File report,
      _BatchResult result,
      String root,
      Map<String, List<String>>? entries,
    ) {
      if (entries == null) {
        runsOf[i] = _recordBatch(report, cache, root: root);
      } else {
        final runs = runsOf[i] = _bundledRuns(
          report,
          entries,
          cache,
          root: root,
        );
        redInBundle.addAll([
          for (final run in runs)
            if (run.green == false) run.path,
        ]);
        bundledReds.addAll(_redTestsIn(report, root: root));
        for (final files in entries.values) {
          for (final file in files) {
            bundleOf[file] = files;
          }
        }
        if (result.cut) {
          final stood = _stoodIn(
            report,
            root: root,
          ).where(bundleOf.containsKey);
          stoodInCut.addAll(stood);
          redInBundle.addAll(stood);
        }
      }
      words.addAll(_redWordsIn(report, root: root));
      slow.addAll(_slowIn(report, root: root));
      skipped += result.skipped;
      skips.addAll(_skipsIn(report, root: root));
      if (result.exitCode != 0) exits[i] = result.exitCode;
    }

    await runAll(selected, bundled: true, idleGoesBack: true, keep);
    if (idled.isNotEmpty) {
      _report('${idled.length} file(s) of a batch that stood with no test '
          'running — running them once more.');
      await runAll(idled, keep);
    }
    if (nowhere.isNotEmpty) return;

    // 🗣️Q4 b: a red file runs once more with the same inputs; green the
    // second time, it is flaky.
    final reds = {
      for (final runs in runsOf.values)
        for (final run in runs)
          if (run.green == false) run.path,
      ...stoodInCut,
    };
    if (reds.isEmpty) return;
    if (stoodInCut.isNotEmpty) {
      _report('${stoodInCut.length} file(s) stood in a bundle when their '
          'batch was cut — running them once more, each in a batch of its '
          'own, to tell whose the stop was: '
          '${(stoodInCut.toList()..sort()).join(', ')}');
    }
    _report('${reds.length} red file(s) — running them once more, to tell a '
        'flaky one from a real red.');
    final again = <SuiteRun>[];
    for (final files in rerunsOf(reds, stoodInCut)) {
      await runAll(files, (i, report, result, root, _) {
        again.addAll(_recordBatch(report, null, root: root));
        words.addAll(_redWordsIn(report, root: root));
      });
    }
    // ⚠️「The same inputs」 is measured after the second run, not assumed
    // from the keys taken when this run began ([splitGreenAgain]): a
    // landing into this checkout can change them in between.
    final greenAgain = [
      for (final run in again)
        if (run.green == true && reds.contains(run.path)) run.path,
    ];
    final split = splitGreenAgain(
      greenAgain,
      before: cache?.keyFor,
      after: greenAgain.isEmpty ? null : _keysNow(),
    );
    // 🆕Red in a bundle and green alone is no flake: it is what the file
    // leans on, or leaves, that the bundle shared ([bundlesOf]) — its verdict
    // is the run alone, and it is named for the census.
    flaky.addAll(split.flaky.where((file) => !redInBundle.contains(file)));
    lostIsolation.addAll(split.flaky.where(redInBundle.contains));
    moved.addAll(split.moved);
    unkeyed.addAll(split.unkeyed);
    _keep(cache, [
      for (final run in again)
        if (!split.moved.contains(run.path) &&
            !split.unkeyed.contains(run.path))
          run,
    ]);
  }

  // ⚠️No pin reaches this one line, and its mutant lives (10-21): a pin
  // would run a whole list. Each hop beside it is pinned — a CI shard
  // passes the flag (its action, scanned), [lineFor] answers it, and
  // [outsideTheLine] holds what it asked at once. `first` likewise:
  // master_check asks it ([kWideCheckStandsFirst]), [lineFor] answers it,
  // the line reads it.
  if (inTheLine) {
    await standInLine(
      'affected_tests',
      runBatches,
      say: _report,
      asked: concurrency,
      first: firstInLine,
      last: lastInLine,
      lands: lands,
    );
  } else {
    await outsideTheLine(
      'affected_tests',
      runBatches,
      beside: queueFolder(Platform.environment),
      say: _report,
      asked: concurrency,
    );
  }
  _report(times.summary(DateTime.now().difference(started)));
  reports.end();

  if (flaky.isNotEmpty) _quarantine(flaky.toList()..sort(), cache);
  if (moved.isNotEmpty) {
    _report('⚠️red, then green — but what they read changed while this run '
        'went on (a landing into this checkout?), so they are no flake and '
        'their red stands: ${(moved.toList()..sort()).join(', ')}. Run them '
        'again.');
  }
  if (unkeyed.isNotEmpty) {
    _report('⚠️red, then green — but this run has no key of what they read '
        '(the line saying what could not be read is above), so nothing says '
        'it held still: they are no flake and their red stands: '
        '${(unkeyed.toList()..sort()).join(', ')}.');
  }
  final held = <String>{};
  final records = MasterRecords.of(Platform.environment);
  final onMaster = (
    reds: records?.reds ?? const <String, Landing>{},
    words: records?.words ?? const <String, Set<String>>{},
  );
  final fromMaster = <String, Landing>{};
  bool forgiven(String file) {
    if (flaky.contains(file) || lostIsolation.contains(file)) return true;
    if (cache?.isQuarantined(file) ?? false) {
      held.add(file);
      return true;
    }
    final said = words[file] ?? const [];
    if (redOnMaster(file, said, onMaster, _carries) case final landing?) {
      fromMaster[file] = landing;
      return true;
    }
    return false;
  }

  // A batch that went red is forgiven only when the report said what every
  // file in it did, and every red one was flaky or is quarantined.
  final failed = [
    for (final MapEntry(key: i, value: _) in exits.entries)
      if (holdsVerdictBack(runsOf[i] ?? const [], forgiven)) i + 1,
  ]..sort();
  final worst = failed.isEmpty ? 0 : exits[failed.first - 1]!;
  if (held.isNotEmpty) {
    _report('⚠️quarantined, and red again — flaky before and unchanged '
        'since, so it holds no verdict back: ${(held.toList()..sort()).join(', ')}');
  }
  if (fromMaster.isNotEmpty) {
    _report('⚠️red on master — master_check put it on a landing this '
        "checkout carries, so it is not this change's and holds no verdict "
        'back: ${[
          for (final MapEntry(:key, :value) in fromMaster.entries)
            '$key (${value.name})',
        ].join(', ')}');
  }

  if (nowhere.isNotEmpty) {
    // No verdict to write: [redsTo] stays unwritten, and `master_check`
    // says the check did not finish.
  } else if (redsOf(
        runsOf,
        exits.keys,
        (file) =>
            flaky.contains(file) ||
            lostIsolation.contains(file) ||
            (cache?.isQuarantined(file) ?? false),
      )
      case final reds?) {
    _sayReds(redsTo, reds);
    if (wordsTo != null) {
      File(wordsTo).writeAsStringSync(
        wordsSaid({for (final red in reds) red: words[red] ?? const []}),
      );
    }
  }

  _warnSlow(slow, onGitHub: Platform.environment['GITHUB_ACTIONS'] == 'true');
  longFiles(runsOf.values.expand((runs) => runs)).forEach(_report);
  _sayLostIsolation(
    lostIsolation,
    bundledReds,
    bundleOf,
    stood: stoodInCut,
  );

  // The verdict goes LAST and says the word, because a run this long is
  // read through `tail` and a pipeline reports the exit code of whatever
  // ended it. A green tail under a red run has already nearly been
  // believed once.
  if (nowhere.isNotEmpty) {
    _report('STOPPED — ${nowhere.length} of ${selected.length} file(s) RAN '
        'NOWHERE: no checkout is left that starts a batch, so this is no '
        'verdict. Look at the launch error above, not at the suite.'
        '${failed.isEmpty ? '' : ' Red before it stopped: batch(es) '
              '${failed.join(', ')}.'}');
  } else if (failed.isEmpty) {
    _report('PASSED (${runsOf.length} batch(es), exit 0)');
  } else {
    _report('FAILED — batch(es) ${failed.join(', ')} of ${runsOf.length}, '
        'exit $worst');
  }
  _reportSkips(skipped, skips);
  if (unrun.isNotEmpty) {
    _report('⚠️${unrun.length} file(s) DID NOT RUN on this machine — its '
        'tester made no Impeller context for them ($kNoTesterContext). Not '
        'a pass: a machine whose tester makes one sees them. '
        '${unrun.join(', ')}');
  }
  redsAtTheEnd([
    for (final i in failed) ...?runsOf[i - 1],
  ], forgiven, whyRed(words)).forEach(_report);
  return nowhere.isNotEmpty && worst == 0 ? 1 : worst;
}

/// What of [files] runs past the cache, given the [green] among them —
/// green on this machine with the inputs they have now: every file but a
/// green one, and a [changed] test file whatever the cache holds ([kept]).
///
/// 🗣️유저 2026-11-24 13:12 (affected-tests-skipped-the-changed-test-file-
/// Q1 「바뀐 시험 파일은 늘 돌린다」): a lane's changed test went unrun
/// because an earlier run here had been green with the same inputs — and
/// that test fixed a race that only reds on a busy machine, so one earlier
/// green said nothing of the fix. A changed test runs because it changed,
/// as [selectTests] picks it whatever it imports.
({List<String> left, Set<String> letGo, List<String> kept}) pastTheCache(
  List<String> files, {
  required Set<String> green,
  required Set<String> changed,
}) {
  final letGo = green.difference(changed);
  return (
    left: [
      for (final file in files)
        if (!letGo.contains(file)) file,
    ],
    letGo: letGo,
    kept: green.intersection(changed).toList()..sort(),
  );
}

/// [files] past the cache ([pastTheCache]), or null when none is left.
List<String>? _withoutStillGreen(
  List<String> files,
  ResultCache cache, {
  required Set<String> changed,
  required bool bundled,
}) {
  final past = pastTheCache(
    files,
    green: cache.stillGreenAmong(files, bundled: bundled),
    changed: changed,
  );
  if (past.kept.isNotEmpty) {
    _report('${past.kept.length} changed test file(s) run although green '
        'here with the inputs they have now: ${past.kept.join(', ')}');
  }
  if (past.letGo.isNotEmpty) {
    _report('${past.letGo.length} of ${files.length} file(s) were green on '
        'this machine with the inputs they have now — not run again '
        '(--no-cache runs them).');
  }
  return past.left.isEmpty ? null : past.left;
}

/// Quarantines the [flaky] files on this machine and puts them on the
/// board — 🗣️Q4 b 「「불안정」으로 표시해 따로 모으고 보드에 올린다」.
void _quarantine(List<String> flaky, ResultCache? cache) {
  _report('⚠️FLAKY — red, then green with the same inputs: '
      '${flaky.join(', ')}. Quarantined on this machine until anything it '
      'reads changes: a red from it holds no verdict back.');
  try {
    cache?.quarantine(flaky);
  } on FileSystemException catch (e) {
    _report('the quarantine was not kept: ${e.message}');
  }
  sayOnBoard({
    'id': kFlakyCard,
    'note': '⚠️**불안정 — 같은 입력으로 빨강 → 초록**(affected_tests, 기계 '
        '`${Platform.localHostname}`): '
        '${flaky.map((file) => '`$file`').join(' · ')}. 그 파일이 읽는 것'
        '(시험 · import · 도우미 · 읽는 파일 · Flutter · 엔진)이 바뀔 '
        '때까지 이 기계에서 격리 — 빨강이 판정을 안 막는다.',
  }, _report);
}

/// The tests of [report] that took a minute ([slowTests]); none when it
/// cannot be read — [_recordBatch] has said so.
List<SlowTest> _slowIn(File report, {String? root}) {
  try {
    return slowTests(
      report.readAsStringSync(),
      root: root ?? Directory.current.path,
    );
  } on FileSystemException {
    return const [];
  }
}

/// 🆕Says each test of [slow] — a WARNING, never a red (card
/// a-slow-test-cannot-creep, 2026-11-17; [kSlowTest] has why a minute).
/// On CI each is a warning of the run as well ([githubWarning]): a shard's
/// log is read by no one while its job is green.
void _warnSlow(List<SlowTest> slow, {required bool onGitHub}) {
  if (slow.isEmpty) return;
  final slowest = [...slow]..sort((a, b) => b.ms.compareTo(a.ms));
  _report('⚠️${slow.length} test(s) took ${kSlowTest.inSeconds} s or more — '
      'a warning, not a red. A wait for what cannot come looks like this '
      '(`waitPatience`, test/helpers/poll_until.dart), and so does a '
      'crowded machine — run one alone to tell which:');
  for (final test in slowest) {
    _report('  ${_seconds(test.ms)} s  ${test.path}: ${test.name}');
  }
  if (onGitHub) slowest.map(githubWarning).forEach(stdout.writeln);
}

/// What a run says of the files of [runs] that took [kLongFileMs] or more,
/// the longest first: a batch ends no sooner than its longest file, whatever
/// suites it has, and only dividing the file shortens it. No red, and a
/// crowded machine stretches a file as it does a test.
List<String> longFiles(Iterable<SuiteRun> runs) {
  final long = timesOf([...runs]).entries
      .where((file) => file.value >= kLongFileMs)
      .toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return [
    if (long.isNotEmpty)
      '⏳${long.length} file(s) took ${kLongFileMs ~/ 60000} min or more — no '
          'run with one ends sooner; the lane that owns it divides it:',
    for (final file in long.take(_longFilesSaid))
      '  ${(file.value / 60000).toStringAsFixed(1)} min  ${file.key}',
    if (long.length > _longFilesSaid) '  … ${long.length - _longFilesSaid} more',
  ];
}

const _longFilesSaid = 12;

int _seconds(int ms) => (ms / 1000).round();

/// [test] as a GitHub Actions workflow command, which the run's page lists
/// as a warning on the test's file. Escaped as the runner reads it: `%`,
/// CR and LF in the message, and `:` and `,` too in a property.
String githubWarning(SlowTest test) {
  String data(String text) => text
      .replaceAll('%', '%25')
      .replaceAll('\r', '%0D')
      .replaceAll('\n', '%0A');
  String property(String text) =>
      data(text).replaceAll(':', '%3A').replaceAll(',', '%2C');
  return '::warning file=${property(test.path)},'
      'title=${property('a test of ${_seconds(test.ms)} s')}'
      '::${data(test.name)}';
}

/// Says out loud when tests were skipped, and what usually causes it here.
void _reportSkips(int skipped, Iterable<String> skips) {
  if (skipped == 0) return;
  _report('⚠️$skipped test(s) SKIPPED — a skip is not a pass.');
  // 🪦IT USED TO SAY 「every skip in this tree is a native-engine gate」 and
  // hand over two cmake lines. That was true, then it was half true, and on
  // 2026-09-08 it stopped being true at all — the last native gate that
  // could skip on a built machine was a WIRING bug, not a missing binary
  // (two resolvers for「where is the engine」; see
  // `native_engine_present_test`). A hint that names the wrong cause is
  // worse than none: it was read, followed, and the real cause sat behind
  // it for a round.
  //
  // 🧪Measured after that fix, whole suite, no environment variable: 16
  // skips, and every one of them is deliberate — 15 benchmarks tagged out
  // of the default run, and the CI-only engine pin.
  //
  // ↩️The C engine's pins, the one kind a missing binary could skip, went
  // with it (2026-11-13), and the CI-only pin with them: the GPU engine's
  // library is built by every run, and a test that needs it and gets none
  // fails.
  for (final skip in skips) {
    _report('  $skip');
  }
  _report('  The one kind that is FINE is the benchmarks (--tags benchmark). '
      'Anything else is a pin that is not running.');
}

/// ⏱️EACH BATCH SAYS WHEN IT RAN AND WHERE ITS TIME WENT (관제 2026-11-20,
/// the-wide-check-takes-five-hours: 「추측 말고 로그의 시각으로」). The
/// wide check's log carried each batch's own clock and nothing more, so its
/// five hours could be parted only against the line's record, which names
/// no run. Each batch now says when it started and how long it stood in
/// the line for its suites; as it ends, its wall time beside its tests' own
/// clock ([ownClockIn]) — the gap between the two is the process starting
/// and compiling before its clock runs; and the run ends with the sums.
class RunTimes {
  var _batches = 0;
  var _inLine = Duration.zero;
  var _wall = Duration.zero;
  var _own = Duration.zero;

  void add({
    required Duration inLine,
    required Duration wall,
    required Duration? own,
  }) {
    _batches++;
    _inLine += inLine;
    _wall += wall;
    _own += own ?? Duration.zero;
  }

  /// The line the run ends with, for a run of [total] from first to last.
  String summary(Duration total) =>
      'time: ${spanOf(total)} — $_batches batch(es) ran ${spanOf(_wall)} '
      '(their tests\' own clocks ${spanOf(_own)}, outside them '
      '${spanOf(_wall - _own)}), ${spanOf(_inLine)} in line between them';
}

/// [at] as the hour, minute and second of the day.
String clockAt(DateTime at) => [
  at.hour,
  at.minute,
  at.second,
].map((n) => n.toString().padLeft(2, '0')).join(':');

/// [span] as `m:ss`, or `h:mm:ss` from an hour.
String spanOf(Duration span) {
  final seconds = span.inSeconds;
  final s = (seconds % 60).toString().padLeft(2, '0');
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes:$s';
  return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}:$s';
}

/// The latest time the test runner's own clock shows in [text] — the
/// `mm:ss` its every line begins with, before the counter `+N ~N -N:`
/// ([flutterTestArguments]) — or null when no line in it shows one. A
/// chunk may end inside a line; the piece left reads as an earlier time,
/// never a later one, and the batch keeps the latest.
Duration? ownClockIn(String text) {
  Duration? latest;
  for (final match in _ownClock.allMatches(text)) {
    final at = Duration(
      minutes: int.parse(match.group(1)!),
      seconds: int.parse(match.group(2)!),
    );
    if (latest == null || at > latest) latest = at;
  }
  return latest;
}

final _ownClock = RegExp(r'^(\d+):(\d\d) [+~-]\d', multiLine: true);

/// What a batch of [wall] spent of the CPU, beside what the rest of the
/// machine of [processors] spent then ([CpuWatch]) — each side with the
/// five that spent most by name, and before them what of the machine's whole
/// was spent at all, where that is known.
String cpuSaid(CpuSpent spent, Duration wall, int processors) {
  String side(List<(String, Duration)> named) {
    final most = [
      for (final (name, used) in named.take(5)) '$name ${spanOf(used)}',
    ];
    return '${spanOf(cpuOf(named))}'
        '${most.isEmpty ? '' : ' (${most.join(' · ')})'}';
  }

  final busy = spent.busy == Duration.zero
      ? ''
      : ', ${spanOf(spent.busy)} spent';
  return 'CPU of the machine\'s ${spanOf(wall * processors)}$busy: its own '
      '${side(spent.ours)}, beside it ${side(spent.others)}';
}

/// How the testers of a batch ended ([EndWatch]) and which [files] it ran,
/// where something of it did not end well — it answered [exitCode], or a
/// tester ended by itself; null where all of it did.
///
/// 🔍THE FILES TOO: a file red only in company is looked for in that company,
/// and the console names just those a line of its happened to stand on — 30
/// of the 98 beside the tester that vanished on 2026-12-27.
String? endsSaid(TesterEnds ends, List<String> files, int exitCode) {
  final (:seen, :byThemselves) = ends;
  if (exitCode == 0 && byThemselves.isEmpty) return null;
  final alone = [
    for (final (:pid, :code, :at) in byThemselves)
      '🚨pid $pid ended by itself with ${codeSaid(code)}, seen '
          '${clockAt(at)}',
  ];
  return '$seen tester(s) seen to end'
      '${alone.isEmpty ? '' : ' — ${alone.join(' · ')}'}'
      ' — its ${files.length} file(s): ${files.join(' ')}';
}

/// An exit code as it is looked up: a status of Windows' own, which is
/// negative, in hexadecimal.
String codeSaid(int code) =>
    code < -1 ? '0x${code.toUnsigned(32).toRadixString(16)}' : '$code';

class _BatchResult {
  const _BatchResult(
    this.exitCode,
    this.ranTests,
    this.skipped, {
    required this.noContext,
    required this.ownClock,
    required this.spent,
    required this.cut,
    required this.stoodIdle,
    required this.ends,
  });

  /// How its testers ended.
  final TesterEnds ends;

  final int exitCode;
  final bool ranTests;

  /// Whether the batch failed with not one test run: flutter never got as
  /// far as a test.
  bool get startedNothing => exitCode != 0 && !ranTests;

  /// Whether the batch was cut for its silence with none of its tests open
  /// ([stillRunning]) — no test stood, only the run did.
  final bool stoodIdle;

  /// Whether the batch was cut — silent too long, or grown past its
  /// memory — and so ended with tests still running ([stoodFiles]).
  final bool cut;

  /// The latest the runner's own clock showed ([ownClockIn]).
  final Duration? ownClock;

  /// The CPU the batch and the rest of the machine spent as it ran
  /// ([CpuWatch]).
  final CpuSpent spent;

  /// How many tests the run SKIPPED. See [lastSkipCount].
  final int skipped;

  /// Whether the tester said [kNoTesterContext] — see [ranNowhere].
  final bool noContext;
}

/// What the tester says when it cannot make the Impeller context its batch
/// asked for (`shell/testing/tester_main.cc`, before any suite starts);
/// `flutter test` hands it on as a `Shell:` line, then every suite of the
/// batch fails to load.
const kNoTesterContext = 'Could not create tester context';

/// Hears a batch's output as it comes for [kNoTesterContext] — once said,
/// said for the batch, and a chunk may end inside the line.
class NoContextWatch {
  String _carried = '';
  bool _said = false;

  /// Whether the batch has said [kNoTesterContext] in anything heard yet.
  bool get said => _said;

  /// [text] came from the batch.
  void heard(String text) {
    final seen = _carried + text;
    _said = _said || seen.contains(kNoTesterContext);
    const keep = kNoTesterContext.length - 1;
    _carried = seen.length > keep ? seen.substring(seen.length - keep) : seen;
  }
}

/// Whether a batch that exited [exitCode] having said [kNoTesterContext]
/// ([noContext]) is one this machine could not run at all.
///
/// 🖥️gpu-pins-run-in-a-batch-of-their-own (관제, 10-24): 「a runner with
/// no context says so, with a reason」 — its files are neither red nor
/// green, and the run says so by name. The same answer on every machine:
/// CI's runners were the ones nobody had measured (the tester links
/// SwiftShader's Vulkan, so they may have one), and a desk machine that
/// has none is told the same way. ⚠️If the engine ever words it otherwise
/// the batch comes back red, never green.
///
/// 🚨ONLY A BATCH THAT ASKS FOR AN ENGINE ([BatchKind.engineFlags]) can
/// be refused one. ↩️Any batch was read so till 11-20: a pin on this
/// tool's source that failed printed the source whole — this constant in
/// it — and its crowd batch was told DID NOT RUN, its reds neither red nor
/// green, the run PASSED with exit 0. It happened twice that day (a
/// lane's first run on its own change, 57 and 37 files), and the wide
/// check would have read a red tool pin as no red at all.
bool ranNowhere({
  required BatchKind kind,
  required int exitCode,
  required bool noContext,
}) => kind.engineFlags.isNotEmpty && exitCode != 0 && noContext;

/// The skip count in `flutter test` output, or null if it says none.
///
/// 🚨★★★A SKIP IS NOT A PASS, AND THIS IS THE ONLY PLACE THAT SAYS SO.
///
/// `flutter test` prints `00:03 +42 ~2: All tests passed!` — the tilde is
/// two tests that did not run, and the sentence beside it still says passed.
/// The counter is cumulative, so the LAST tilde in a batch is that batch is
/// total.
///
/// 🧪This exists because knowing was not enough. The memory file
/// `affected-tests-not-full-suite.md` has said since 2026-08-28 that a
/// missing native engine turns every parity pin into an empty stub, and told
/// the reader to check the tilde. On 2026-09-01 I read that line, saw `~2`,
/// wrote 「a known local condition」 and carried on — and the fix was one
/// paragraph further down the same file. A note that has to be obeyed is not
/// a rule; this is the mechanism.
/// ⚠️IT IS THE COUNTER, NOT EVERY TILDE. The pattern was a bare `~(\d+)`
/// until 2026-09-08, and a test whose NAME contains one — 「a bare Row
/// overflowed at the ~100px a drop-zone preview shrinks to」 — was read as
/// a hundred skipped tests. The run it landed in reported 105 where the
/// truth was 5, which is the same failure mode this whole function exists
/// to prevent, pointing the other way: a gate that cries wolf is a gate
/// the next reader learns to wave through.
///
/// The counter is flutter's own progress line, `+<passed> ~<skipped>:`,
/// and once a test has failed `+<passed> ~<skipped> -<failed>:` — so that
/// is what this asks for.
///
/// 🚨THE SECOND SHAPE WAS MISSING until 2026-09-23. A run that failed once
/// stopped matching at that failure, and the count froze there: a
/// whole-suite gate that skipped 22 reported 「12 test(s) SKIPPED」 — every
/// skip after its one red went unsaid, which is this function's whole
/// failure mode once more.
int? lastSkipCount(String text) {
  int? found;
  for (final m in RegExp(r'\+\d+ ~(\d+)(?: -\d+)?:').allMatches(text)) {
    found = int.parse(m.group(1)!);
  }
  return found;
}

/// How many tests `flutter test` has finished by the last counter in
/// [text] — passed, skipped and failed together — or null if it shows none.
/// The same counter [lastSkipCount] reads its tilde from; this asks only
/// whether it moved.
int? finishedByCounter(String text) {
  int? found;
  for (final m in RegExp(
    r'\+(\d+)(?: ~(\d+))?(?: -(\d+))?:',
  ).allMatches(text)) {
    found = [1, 2, 3].fold<int>(
      0,
      (sum, group) => sum + int.parse(m.group(group) ?? '0'),
    );
  }
  return found;
}

/// How long a batch may finish no test before it is cut.
///
/// 🗣️유저 2026-10-21, tests-crowd-the-machine-Q17 「15분 동안 끝나는 테스트가
/// 없으면 배치를 끊는다」: that night two lanes' batches stood on one test
/// that never ended — the old `a_flip_reaches_past_the_end_test` walk, on a
/// tree whose frame key stepped nothing — and one of them held nine of the
/// line's eighteen suites for seven hours. A loop that never yields is past
/// any limit of the test's own. ⚖️Fifteen minutes, as measured over 364
/// reports and 120,679 tests: the longest test took 351 s, the longest a
/// batch went between two tests finishing was 164 s, and the slowest first
/// test of a batch finished 192 s after it began.
const kSilentBatch = Duration(minutes: 15);

/// How often a batch's silence is looked at.
const kLookForSilence = Duration(seconds: 30);

/// How long a batch may stand with every test it began over ([allOver])
/// before it is cut.
///
/// 🗣️관제 2026-12-26 (card a-dead-tester-took-half-the-wide-check): the 580
/// tests of a batch had all ended and one tester would not go, and the
/// fifteen minutes of [kSilentBatch] — the time a test may take — were
/// waited out with no test running. ⚖️What the other 60 batches of that
/// check took outside their tests' own clock — the start, the compile and
/// the end together — was 74 s at most.
const kIdleBatch = Duration(minutes: 2);

/// When one batch last finished a test, as its output says ([heard]) — so
/// one that has finished none for [kSilentBatch] can be told ([isPast]).
/// The batch's start counts as its first finish.
class BatchSilence {
  BatchSilence(this._since);

  DateTime _since;
  int _finished = -1;

  /// [text] came from the batch at [now].
  void heard(String text, DateTime now) {
    final finished = finishedByCounter(text);
    if (finished != null && finished > _finished) {
      _finished = finished;
      _since = now;
    }
  }

  /// Whether no test has finished for [silence] by [now].
  bool isPast(Duration silence, DateTime now) =>
      now.difference(_since) >= silence;
}

/// The tests [report] — a `json` file report — says started and never
/// finished ([unfinished]), each as `<test file>: <test name>`.
List<String> stillRunning(String report) {
  final read = readReport(report);
  return [
    for (final test in unfinished(read))
      '${read.paths[test.suite] ?? '?'}: ${test.name}',
  ];
}

/// `flutter test` writes its counter and its verdict in English whatever
/// the machine's locale is, because they come from Dart. Anything cmd.exe
/// says does not — which is why this looks for the shape of a test result
/// rather than for the shape of an error.
final _testOutput = RegExp(r'\+\d+|All tests passed|Some tests failed');

/// The folder a run writes its batches' reports to: a [RunTemp] of the
/// checkout, in a parent of its own ([kReportsParent]) under [temp] —
/// [runTempHome] unless a test names one.
///
/// 🗣️2026-11-20 (card the-wide-check-takes-five-hours): it was a new
/// `affected-times*` folder each run, removed when the run ended — and each
/// run cut short left its own: 174 of them, 334 MB. As a [RunTemp], what a
/// killed run left goes when its checkout's next run takes the folder, and
/// one whose checkout is gone goes with the sweep.
///
/// ⛔A PARENT OF ITS OWN: the batches' temps are [RunTemp]s of the same
/// checkout in [runTempHome], numbered from 0, and the hooks runner keeps
/// a build only while TEMP is what it was. Beside them this folder would
/// take number 0 and move every batch to 1 — every hook built again.
RunTemp takeReportsFolder({Directory? temp}) => RunTemp.take(
  parent: Directory(
    '${(temp ?? runTempHome(Platform.environment)).path}'
    '${Platform.pathSeparator}$kReportsParent',
  ),
);

const kReportsParent = 'affected_reports';

/// Passed through to this terminal as it arrives rather than buffered: a
/// suite takes tens of minutes, and a tool that says nothing until it
/// finishes is a tool nobody trusts is still alive. Copied rather than
/// inherited so the same bytes can answer one question on the way past —
/// did any test actually run?
Future<_BatchResult> _flutterTest(
  List<String> files, {
  required int? concurrency,
  required String report,
  required BatchKind kind,
  required void Function(int suites) keep,
  String? checkout,
}) async {
  final temp = RunTemp.take(where: checkout);
  try {
    return await _flutterTestIn(
      temp,
      files,
      concurrency: concurrency,
      report: report,
      kind: kind,
      keep: keep,
      checkout: checkout,
    );
  } finally {
    temp.end();
  }
}

Future<_BatchResult> _flutterTestIn(
  RunTemp temp,
  List<String> files, {
  required int? concurrency,
  required String report,
  required BatchKind kind,
  required void Function(int suites) keep,
  String? checkout,
}) async {
  final launch = _launch;
  final process = await Process.start(
    launch.executable,
    [
      ...launch.leading,
      ...flutterTestArguments(
        files,
        concurrency: concurrency,
        report: report,
        kind: kind,
      ),
    ],
    workingDirectory: checkout,
    environment: temp.environment..addAll(launch.environment),
    runInShell: launch.shell,
  );
  var ranTests = false;
  var skipped = 0;
  Duration? ownClock;
  final context = NoContextWatch();
  final silence = BatchSilence(DateTime.now());
  var silent = false;
  var idle = 0;
  final ends = EndWatch(process.pid);
  final look = Timer.periodic(kLookForSilence, (_) async {
    if (silent) return;
    final now = DateTime.now();
    idle = silence.isPast(kIdleBatch, now) && allOver(_textOf(report))
        ? idle + 1
        : 0;
    // Twice in a row: one look alone may fall between two tests.
    if (idle < 2 && !silence.isPast(kSilentBatch, now)) return;
    silent = true;
    // 🗣️관제 2026-11-24 07:3x: where it stood, said before it is cut
    // (stuck_stacks.dart says why).
    await sayWhereTestersStand(process.pid, say: _report);
    final cut = cutTree(process.pid);
    _report(cutSaid(cut, await stillStanding(cut)));
  });
  final over = FilesOver();
  var read = 0;
  var held = concurrency;
  final tail = Timer.periodic(kLookForFilesOver, (_) {
    if (held == null) return;
    final grown = _textFrom(report, read);
    read += grown.length;
    final left =
        files.length - over.heard(utf8.decode(grown, allowMalformed: true));
    if (left < held! && left > 0) keep(held = left);
  });
  final memory = MemoryWatch(process.pid);
  final cpu = CpuWatch(process.pid);
  final pumped = <Future<void>>[
    process.stdout.map((chunk) {
      // latin1 never throws on malformed bytes; a mojibake launch error
      // must not take the tool down with it.
      final text = latin1.decode(chunk);
      if (!ranTests && _testOutput.hasMatch(text)) {
        ranTests = true;
      }
      context.heard(text);
      final skips = lastSkipCount(text);
      if (skips != null) skipped = skips;
      final clock = ownClockIn(text);
      if (clock != null && (ownClock == null || clock > ownClock!)) {
        ownClock = clock;
      }
      silence.heard(text, DateTime.now());
      return chunk;
    }).forEach(stdout.add),
    process.stderr.forEach(stderr.add),
  ];
  final code = await process.exitCode;
  look.cancel();
  tail.cancel();
  memory.stop();
  final spent = cpu.stop();
  await Future.wait(pumped);
  final ended = ends.stop();
  // With no report to name them by, the cut is said all the same.
  final open = stillRunning(_textOf(report));
  final stoodIdle = silent && open.isEmpty;
  final cut = !silent
      ? memory.outgrew
      : idle >= 2
      ? 'every test was over and the run did not end for '
            '${kIdleBatch.inMinutes} min'
      : 'no test finished for ${kSilentBatch.inMinutes} min';
  if (cut != null) {
    final named = open.isEmpty ? '(none named)' : open.join(' | ');
    _report('🚨 $cut — cut the batch${stoodIdle ? '' : ', red'}. Still '
        'running: $named');
  }
  return _BatchResult(
    cut != null && code == 0 ? 1 : code,
    ranTests,
    skipped,
    noContext: context.said,
    ownClock: ownClock,
    spent: spent,
    cut: cut != null,
    stoodIdle: stoodIdle,
    ends: ended,
  );
}

/// How often a batch is asked how many of its files are over.
const kLookForFilesOver = Duration(seconds: 5);

/// What the report at [path] holds past its first [from] bytes; nothing when
/// it cannot be read.
List<int> _textFrom(String path, int from) {
  try {
    final file = File(path).openSync();
    try {
      file.setPositionSync(from);
      return file.readSync(math.max(0, file.lengthSync() - from));
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    return const [];
  }
}

/// What the batch's report at [path] says so far; nothing when it cannot
/// be read.
String _textOf(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return '';
  }
}
