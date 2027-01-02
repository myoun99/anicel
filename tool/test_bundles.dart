// A crowd batch's files run as bundles: entries that each import up to
// [kFilesPerBundle] test files and run each one's `main` as a group named by
// its path — one compile and one tester start for ten files.
//
// 🗣️유저 2026-11-20, card the-wide-check-takes-five-hours-Q3 「a 묶는다 —
// 혼자 서야 하는 파일만 따로」. `flutter test` compiles every file into a
// program of its own (92–108 MB of kernel, copied), starts a tester for it,
// loads and warms it. 🧪200 light files at eight suites (11-20): the
// compile 153 · 149 s → 27 · 29 s, each test 0.83–0.90 s → 0.46–0.52 s.
//
// ⚠️WHAT IT COSTS IS ISOLATION. The files of an entry share one isolate and
// one binding, and every file's `main` runs — declares its tests — before
// any test of any of them. A file that starts a binding of its own cannot
// stand beside another ([whyAlone]); a file that leans on what one before
// it left, or leaves what one after it trips on, goes red there and green
// alone — `affected_tests` runs every bundled red again alone, and names
// those ([kRunsAlone] is where the census puts them).

import 'dart:io' show FileSystemException;

import 'source_brackets.dart';
import 'test_seconds.dart' show SuiteRun, isBundleEntry;

/// A file that takes this long fills an entry by itself ([bundlesOf]), and is
/// named at the end of the run that had it (affected_tests' `longFiles`), for
/// whose it is to divide.
///
/// 🔬2027-01-02: a gate of 486 files stood ten minutes on its last one,
/// seventeen minutes long, which had waited behind what was bundled with it.
/// 97 of 5,003 files took as long that day.
const kLongFileMs = 180000;

/// The most files one entry runs.
const kFilesPerBundle = 10;

/// The test config beside a batch's entries ([kBundleFolder]), from
/// [toRoot] — the way from their folder up to the checkout's root.
/// `flutter test` finds a file's config by walking up from it, so an entry
/// is wrapped as a test file is: the same `testExecutable`, once an entry.
String bundleConfigSource(String toRoot) =>
    "export '$toRoot/test/flutter_test_config.dart';\n";

/// The files that lose what they read in company — red in a bundle, green
/// alone — each with what it leans on. They run as files of their own.
/// ⚖️Where the census measured that one file, green itself, leaves what
/// every file after it trips on, that file is the line and the ones it
/// trips are not: run alone, it leaves nothing to anyone. ↩️The one so far
/// (11-23, the_shell_says_the_device_started_again) left the opening of
/// the app's engine made on its own test's clock, and left the line once
/// that was kept as itself (`MadeOnce`, card
/// an-engine-setup-hangs-in-a-batch).
/// 🧭The census fills it (전 파일을 묶어 정순 · 역순 두 번 + 파일별 대조,
/// 관제 11-20); a file leaves it when its test stops leaning.
/// Where what a file leans on is not read yet, its line says what the
/// census saw — its place in the bundle, the file before it, the first
/// error — and card the-wide-check-takes-five-hours lists those by area,
/// to be read and mended there.
const Map<String, String> kRunsAlone = {
  'test/services/media/a_closed_movie_leaves_nothing_behind_test.dart':
      'it weighs the whole process\'s heap across two hundred opens, and a '
      'file ahead of it that compiles a kernel or makes a surface on the '
      'GPU engine moves that heap 17–39 KB, the bar 16,384 B — an engine '
      'merely opened does not, closed, left open or let go (보드/인프라 '
      '11-25, card bundled-files-run-the-gpu-device-out, the two files '
      'bundled alone: a grid lay compiled and freed 26 · 29 KB, a shown '
      'surface filled and freed 32 · 39 KB, '
      'a_draw_names_what_it_writes_till_its_frame_settles 19 · 33 KB; an '
      'engine opened with a tile, closed or not, or the app\'s let go, '
      'green 6/6; census 11-21 reversed: red 10/10 in a bundle; read by '
      '저장 11-22, card bundled-files-find-stores-left-behind); '
      'green alone.',
  // The three below: 관제 2027-01-01, card bundles-leave-by-the-clock. Their
  // census is the near run of c895bf15f1 on the main PC: red in their bundle
  // and green in the run after it — the last of them again at 5d4be45726.
  'test/native/what_a_free_counts_is_off_as_it_returns_test.dart':
      'it waits until the live pictures\' bytes are what they were before '
      'its own, and a picture the file ahead left goes meanwhile: 4 bytes '
      'asked for, 0 found (census 01-01).',
  'test/native/the_engine_keeps_a_slot_of_each_tile_asked_for_test.dart':
      'it counts the pages of the app\'s one engine to the byte, and the '
      'file ahead (a_stroke_under_a_lens_comes_in_whole) had that engine '
      'hold 64,172 more (census 01-01).',
  'test/native/the_grid_screen_shows_what_its_rows_lay_test.dart':
      'it counts what the engine\'s census holds to the byte, and a '
      'sheet\'s screens of the file ahead (a_sheets_ink_is_seen_beneath_'
      'the_window) were let go of 1 MB late (census 01-01).',
};

/// The test bindings flutter_test starts itself; any other is a file's own.
const _sharedBindings = {
  'TestWidgetsFlutterBinding',
  'AutomatedTestWidgetsFlutterBinding',
  'WidgetsFlutterBinding',
};

/// Why the test file [source] cannot share an isolate with others — or
/// null when it can.
String? whyAlone(String source) {
  final code = codeOnly(source);
  if (RegExp(r'\bclass\s+\w+\s+extends\s+\w*Binding\b').hasMatch(code)) {
    return 'it declares a test binding of its own, and an isolate holds one';
  }
  for (final start in RegExp(
    r'\b(\w+Binding)\.ensureInitialized\(',
  ).allMatches(code)) {
    if (!_sharedBindings.contains(start[1])) {
      return 'it starts ${start[1]}, and an isolate holds one binding';
    }
  }
  if (RegExp(r'\bmain\s*\([^)]*\)\s*async\b').hasMatch(code) ||
      RegExp(r'\bFuture<\w+>\s+main\s*\(').hasMatch(code)) {
    return 'its main is async, and a group is declared at once';
  }
  if (!RegExp(r'(^|\s)(void\s+)?main\s*\(\s*\)', multiLine: true)
      .hasMatch(code)) {
    return 'it has no main a group can call';
  }
  // 5d4be45726, 2027-01-01: a project another file of the entry still held
  // kept its room from being deleted, and the test never began.
  if (RegExp(r'\beachTestStartsWithNoRoomsOfRuns\(').hasMatch(code)) {
    return 'it deletes the rooms of every run first, and a file beside it '
        'may hold one';
  }
  return null;
}

/// [source]'s library annotations, as written — what stands before its
/// `library;` — each on one line.
List<String> libraryAnnotations(String source) {
  final code = withoutComments(source);
  final found = <String>[];
  var at = 0;
  while (true) {
    while (at < code.length && code[at].trim().isEmpty) {
      at++;
    }
    if (at >= code.length || code[at] != '@') return found;
    final name = RegExp(r'[\w.]+').matchAsPrefix(code, at + 1);
    if (name == null) return found;
    final start = at;
    at = name.end;
    if (code.startsWith('(', at)) {
      final close = matchingClose(code, at);
      if (close == null) return found;
      at = close + 1;
    }
    found.add(code.substring(start, at).replaceAll(RegExp(r'\s+'), ' '));
  }
}

/// Whether [file] — or a test file it imports, at any depth — loads a font
/// into its isolate (a `FontLoader`, `loadFontFromList`). [read] gives a
/// file's source by its path from the checkout's root.
///
/// 🎯A FONT ONCE LOADED IS THE ISOLATE'S (card
/// bundled-files-measure-text-differently, 보드/인프라 2026-11-22).
/// flutter_test measures every glyph in its test font until a file loads
/// the app's faces (test/helpers/app_faces.dart), and nothing unloads them.
/// Bundled with two files that load them, each of three that measure in the
/// test font went red behind one and stayed green ahead of both, in either
/// order — and green alone.
bool loadsFonts(String file, {required String Function(String path) read}) =>
    _reaches(file, _loadsAFont, read);

final _loadsAFont = RegExp(r'\b(FontLoader|loadFontFromList)\(');

/// Whether [file] — or a test file it imports, at any depth — starts a
/// test binding (a `testWidgets`, an `ensureInitialized`). [read] gives a
/// file's source by its path from the checkout's root.
///
/// 🎯A BINDING ONCE STARTED IS THE ISOLATE'S, as a font is (card
/// bundled-files-read-timeline-values-left-behind, 타임라인/콘티 →
/// 보드/인프라 2026-11-23). A `testWidgets` starts it as it is declared, and
/// in a bundle every file declares before any test runs. A file that never
/// starts one takes the ways lib goes where there is no binding — a frame's
/// wait at once, an image let go at once, a shadow painted — and three such
/// files went red behind widget tests and green alone.
bool startsABinding(
  String file, {
  required String Function(String path) read,
}) =>
    _reaches(file, _startsABinding, read);

final _startsABinding = RegExp(r'\b(testWidgets|ensureInitialized)\(');

/// Whether code [pattern] matches is in [file] or in a test file it
/// imports, at any depth.
bool _reaches(
  String file,
  RegExp pattern,
  String Function(String path) read,
) {
  final seen = {file};
  final next = [file];
  while (next.isNotEmpty) {
    final path = next.removeLast();
    final String source;
    try {
      source = read(path);
    } on FileSystemException {
      // ⚠️A file a test uses that is not there is passed over: the test
      // fails to compile alone and says so there — it is no reason to fail
      // the whole batch's bundling.
      continue;
    }
    if (pattern.hasMatch(codeOnly(source))) return true;
    for (final imported in _testFilesUsed(path, source)) {
      if (seen.add(imported)) next.add(imported);
    }
  }
  return false;
}

/// The test files [source] — the file at [path] — imports or exports by a
/// relative path, as paths from the checkout's root. Only its directives
/// are read, before its first declaration: a scan test plants an `import`
/// line in a string of its own (a_gone_device_is_asked_of_the_engine_begun_
/// on_test), and that names no file.
Iterable<String> _testFilesUsed(String path, String source) sync* {
  final code = withoutComments(source);
  final declared = RegExp(
    r'^(?!(?:import|export|library|part)\b)[A-Za-z_]',
    multiLine: true,
  ).firstMatch(code);
  final directives = code.substring(0, declared?.start ?? code.length);
  final uses = RegExp(r'''\b(?:import|export)\s+['"]([^'"]+)['"]''');
  for (final use in uses.allMatches(directives)) {
    final target = use[1]!;
    if (target.contains(':')) continue;
    final parts = path.split('/')..removeLast();
    for (final part in target.split('/')) {
      if (part == '..') {
        if (parts.isEmpty) break;
        parts.removeLast();
      } else if (part != '.') {
        parts.add(part);
      }
    }
    final used = parts.join('/');
    if (used.startsWith('test/')) yield used;
  }
}

/// A batch's [files] — longest first — as entries of at most
/// [kFilesPerBundle], each starting on a heavy file and all weighing about
/// alike by what [timeOf] says each takes ([_dealt]), a file only with files of its own library
/// annotations ([entrySource] makes them the entry's), with files that
/// load fonts as it does or does not ([loadsFonts]) and that start a
/// binding as it does or does not ([startsABinding]); and the files that
/// cannot share ([whyAlone], [kRunsAlone]) or are long ([kLongFileMs]) as
/// they are. [reversed] runs
/// each entry's files the other way round — the census's second order.
({List<List<String>> bundles, List<String> alone}) bundlesOf(
  List<String> files, {
  required String Function(String path) read,
  int Function(String path) timeOf = _alike,
  bool reversed = false,
}) {
  final sources = <String, String>{};
  String readOnce(String path) => sources[path] ??= read(path);
  final alone = <String>[];
  final alike = <String, List<String>>{};
  for (final file in files) {
    final source = readOnce(file);
    if (kRunsAlone.containsKey(file) ||
        timeOf(file) >= kLongFileMs ||
        whyAlone(source) != null) {
      alone.add(file);
    } else {
      final kind = [
        ...libraryAnnotations(source),
        if (loadsFonts(file, read: readOnce)) 'loads fonts',
        if (startsABinding(file, read: readOnce)) 'starts a binding',
      ];
      (alike[kind.join('\n')] ??= []).add(file);
    }
  }
  return (
    bundles: [
      for (final shared in alike.values)
        for (final bundle in _dealt(shared, timeOf))
          [if (reversed) ...bundle.reversed else ...bundle],
    ],
    alone: alone,
  );
}

int _alike(String path) => 1;

/// [files] dealt into as few entries of [kFilesPerBundle] as hold them: each
/// to the lightest that has room — in turn, where all take as long.
///
/// ↩️In turn whatever they took until 2027-01-02: the first entry was given
/// the longest of every round, and was the last to end in six of the wide
/// check's six batches that morning — 17.4 minutes beside 8.3, the other
/// suites standing free.
List<List<String>> _dealt(
  List<String> files,
  int Function(String path) timeOf,
) {
  final count = (files.length / kFilesPerBundle).ceil();
  final bundles = [for (var i = 0; i < count; i++) <String>[]];
  final weighs = List.filled(count, 0);
  for (final file in files) {
    var to = -1;
    for (var i = 0; i < count; i++) {
      if (bundles[i].length == kFilesPerBundle) continue;
      if (to < 0 || weighs[i] < weighs[to]) to = i;
    }
    bundles[to].add(file);
    weighs[to] += timeOf(file);
  }
  return bundles;
}

/// The source of an entry that runs [files] — paths from the checkout's
/// root, of one set of library annotations ([bundlesOf]) — each as a group
/// named by its path, from a folder [toRoot] below the root. [read] gives
/// each file's source; its annotations are the entry's.
///
/// 🪦THE ENTRY'S, NOT THE GROUP'S (census 11-20): under flutter_test a
/// group takes a skip and a retry and nothing else (`test_compat.dart`).
/// Each group was handed its file's time limit and platform, and 74
/// entries did not compile — their files ran alone, and were read as
/// having lost their isolation.
///
/// 🎯EACH FILE STARTS FROM WHAT A FILE ALONE STARTS FROM (card
/// bundled-files-read-timeline-values-left-behind, 2026-11-23): its group
/// sets it again — `startATestFile` in test/flutter_test_config.dart, the
/// code `testExecutable` sets it with — before its first test. The config
/// wraps an entry once, and each file after the first had started from
/// what the one before it left.
String entrySource(
  List<String> files,
  String Function(String path) read, {
  required String toRoot,
}) {
  final source = StringBuffer()
    ..writeln('// Written by tool/affected_tests.dart for one batch, and '
        'gone when it ends.');
  final annotations = files.isEmpty
      ? const <String>[]
      : libraryAnnotations(read(files.first));
  if (annotations.isNotEmpty) {
    source
      ..writeAll(annotations, '\n')
      ..writeln()
      ..writeln('library;');
  }
  source
    ..writeln("import 'package:flutter_test/flutter_test.dart';")
    ..writeln("import '$toRoot/test/flutter_test_config.dart' "
        'show startATestFile;');
  for (var i = 0; i < files.length; i++) {
    source.writeln("import '$toRoot/${files[i]}' as f$i;");
  }
  source.writeln('void main() {');
  for (var i = 0; i < files.length; i++) {
    source
      ..writeln("  group('${files[i]}', () {")
      ..writeln('    setUpAll(startATestFile);')
      ..writeln('    f$i.main();')
      ..writeln('  });');
  }
  source.writeln('}');
  return source.toString();
}

/// Where [file] ran in [bundle] — the files of its entry, in the order they
/// ran ([entrySource]): its place, and the file that ran just before it.
///
/// 🔬WHAT THE CENSUS READS, SAID WHERE IT IS READ (2026-11-23, ⑮): a
/// ledger line names a file's place and the one before it, and the wide
/// run's log could not give either — a passed test prints no line, and the
/// batch's entries are gone as it ends — so the 12 files red there were
/// only named. Said beside each one that lost its isolation, one log is
/// the census.
String placeInBundle(String file, List<String> bundle) {
  final at = bundle.indexOf(file);
  if (at < 0) return 'not in its bundle';
  final place = '${at + 1}/${bundle.length} in its bundle';
  return at == 0 ? '$place, first' : '$place, after ${bundle[at - 1]}';
}

/// What each file of a bundled batch did, out of its report's [runs]
/// (`suiteRuns`) and the files each entry ran ([entries], by the entry's
/// path from the root). An entry's own run says what its files' groups
/// cannot: a red one — it failed to load, or its own tests failed — makes
/// every file of it red, to be run again alone; one that never ended leaves
/// what its files did unknown, but a red; a green one stands for a file
/// that declared no test, as a file of its own would.
List<SuiteRun> runsOfFiles(
  List<SuiteRun> runs,
  Map<String, List<String>> entries,
) {
  final byPath = {
    for (final run in runs)
      if (!isBundleEntry(run.path)) run.path: run,
  };
  for (final entry in runs.where((run) => isBundleEntry(run.path))) {
    for (final file in entries[entry.path] ?? const <String>[]) {
      final own = byPath[file];
      byPath[file] = switch (entry.green) {
        false => (path: file, ms: own?.ms, green: false),
        null => (
          path: file,
          ms: own?.ms,
          green: own?.green == false ? false : null,
        ),
        true => own ?? (path: file, ms: null, green: true),
      };
    }
  }
  return byPath.values.toList();
}
