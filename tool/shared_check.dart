// The wide check's files dealt to three machines: what the Mac and the
// Surface ran of a commit is taken here as their greens, and the check asks
// what is left.
//
//   bash tool/run.sh shared_check run <mac|surface> <http://host:4321>
//        on the other machine, in a checkout standing at the commit
//   bash tool/run.sh shared_check take <http://host:4321>
//        on the main PC, in the check's own checkout at the same commit
//   bash tool/run.sh shared_check list <mac|surface>
//   bash tool/run.sh shared_check send [<commit>]
//        on the main PC: what has landed, to where the Mac reads it
//   bash tool/run.sh shared_check look [<commit>]     whether it would be sent
//   bash tool/run.sh shared_check unsend [<commit>]
//
// 🗣️유저 2027-01-02, on the Mac: 「작업을 최대한 분산해 속도를 높이려는데 좋은
// 방법이 없나」 (card the-wide-check-is-shared-by-three-machines).
//
// NO LIST IS SENT, AND NO GREEN OF ANOTHER'S WORD ALONE. Which files are a
// machine's is a rule over the checkout ([shareOf]), so each machine deals
// them by itself. Its answer gives each file's key in their order — of the
// bytes of all it reads and Flutter's version, and of nothing of the machine
// ([ResultCache.keyFor]) — and the main PC makes the same of its own checkout:
// a file is taken where they are one, and asked here where they are not.
//
// THE MAC SEES THE PUBLIC REPOSITORY ALONE, so its share is sent there, a
// branch for a check (`check/wide-…`), taken away when it is over. 관제
// 2027-01-02 let a tool send it on three conditions, and [refusalToSend] is
// they: what has landed and nothing else; one branch a check, never written
// over; and looked over before it goes — who wrote it, no file that is not
// text, and none of the words kept out of public. ⛔Those words are on this
// machine alone ([kNeverPublic]), a pattern a line; without that file nothing
// is sent.
//
// Exit codes: 0 green, or taken · 1 red · 2 could not be asked, or not taken.
import 'dart:convert';
import 'dart:io';

import 'affected_tests.dart' show BatchKind, kindOf;
import 'apple_answer.dart' show recordsIn;
import 'board_door.dart';
import 'machine_cache.dart';
import 'import_graph.dart';
import 'say_on_board.dart';
import 'stuck_stacks.dart' show sdkDart;
import 'test_results.dart';
import 'whole_run.dart';

const kSharedCard = 'the-wide-check-is-shared-by-three-machines';

/// The words kept out of public, in the machine's own folder.
const kNeverPublic = 'never_public';

/// The one address a commit of the public repository is written from.
const _author = '289863120+myoun99@users.noreply.github.com';

enum Share { mac, surface }

/// What a file the Mac runs says nowhere. 📏검증/맥 2027-01-02: over 2,162
/// files without the first line's words the Mac and the main PC answered
/// alike but for one test, whose own fault it was; the rest leave out what
/// leans on a machine — its platform, its paths, its clock, its company.
final _notTheMacs = RegExp(
  'testWidgets|matchesGoldenFile|gpu_engine|dart:ffi|dart:ui|toImage'
  r'|Platform\.(isWindows|isMacOS|isLinux)|@TestOn'
  r'|createTemp|deleteTempQuietly|DateTime\.now|timeZone|toLocal',
);

/// What a file the Surface runs says nowhere: a picture compared, and the
/// engine — its GPU is another.
final _notTheSurfaces = RegExp('matchesGoldenFile|toImage|gpu_engine|dart:ffi');

const _apart = ['test/native/', 'test/guide_shots/', 'test/store_shots/'];

/// Of a hundred files the Surface could run, how many it does: eight suites
/// beside the main PC's twelve, and the main PC has all that is a picture's
/// or the engine's as well.
const kSurfacesPart = 60;

/// The files of [tests] — each with its source — that [share] runs, sorted.
List<String> shareOf(Share share, Map<String, String> tests) => [
  for (final MapEntry(key: file, value: source) in tests.entries)
    if (_dealtTo(file, source) == share) file,
]..sort();

Share? _dealtTo(String file, String source) {
  if (_apart.any(file.startsWith) || kindOf(source) != BatchKind.crowd) {
    return null;
  }
  if (!_notTheMacs.hasMatch(source)) return Share.mac;
  if (_notTheSurfaces.hasMatch(source)) return null;
  // By the name alone: every machine deals alike, whatever its times say.
  final part = int.parse(keyOf([file], const {}, outside: '').substring(8), radix: 16);
  return part % 100 < kSurfacesPart ? Share.surface : null;
}

/// How much of a file's key is told. What it has to tell apart is one file's
/// bytes from the same file's others: one in sixteen million.
const _toldOfAKey = 6;

/// The keys of [files] ([of]) as they are told: in their order, unbroken.
String keysOfShare(List<String> files, String Function(String file) of) =>
    [for (final file in files) of(file).substring(0, _toldOfAKey)].join();

/// The files of [files] that a machine told were green for its [share] of
/// [commit], on the bytes that give [keys] here — or null where nothing is
/// told of that commit, or of another number of files.
Set<String>? greenTold(
  Iterable<Map<String, dynamic>> records, {
  required Share share,
  required String commit,
  required List<String> files,
  required String keys,
}) {
  final told = RegExp(
    '^shared-check done share=${share.name} commit=$commit '
    r'not=(\S*) keys=([0-9a-f]+)$',
  );
  RegExpMatch? last;
  for (final record in records) {
    if (record['note'] case final String note) {
      last = told.firstMatch(note) ?? last;
    }
  }
  if (last == null || last[2]!.length != keys.length) return null;
  final not = last[1]!.split(',').toSet();
  String keyAt(String all, int i) =>
      all.substring(i * _toldOfAKey, (i + 1) * _toldOfAKey);
  return {
    for (var i = 0; i < files.length; i++)
      if (keyAt(last[2]!, i) == keyAt(keys, i) && !not.contains(files[i]))
        files[i],
  };
}

String toldOf(
  Share share,
  String commit, {
  required String keys,
  required Iterable<String> not,
}) =>
    'shared-check done share=${share.name} commit=$commit '
    'not=${(not.toList()..sort()).join(',')} keys=$keys';

/// Why commits written by [authors], adding the lines [added] and the files
/// that are not text [binaries], do not go to the public repository — or
/// null: [landed] they are, and none of the patterns [words] is in them.
String? refusalToSend({
  required bool landed,
  required Set<String> authors,
  required List<String> added,
  required List<String> binaries,
  required List<String>? words,
}) {
  if (!landed) return 'it has not landed';
  final others = authors.difference({_author});
  if (others.isNotEmpty) return '${others.length} other author(s) wrote it';
  final patterns = [
    for (final word in words ?? const <String>[])
      if (word.trim().isNotEmpty) RegExp(word.trim(), caseSensitive: false),
  ];
  if (patterns.isEmpty) return 'the words kept out of public are not here';
  for (var i = 0; i < added.length; i++) {
    // The line is not said: it is what is kept out.
    if (patterns.any((p) => p.hasMatch(added[i]))) {
      return 'a word kept out of public, in added line ${i + 1}';
    }
  }
  // Last, so that whoever looks such a file over knows the rest is clean.
  if (binaries.isNotEmpty) return 'not text: ${binaries.join(', ')}';
  return null;
}

String _branchOf(String commit) => 'check/wide-${commit.substring(0, 10)}';

int _send(String asked, {bool sends = true}) {
  final commit = _git(['rev-parse', '--verify', '$asked^{commit}']);
  final from = _git(['merge-base', 'origin/master', commit]);
  final range = '$from..$commit';
  List<String> lines(List<String> args) => const LineSplitter()
      .convert(_git(args))
      .where((line) => line.isNotEmpty)
      .toList();
  final words = switch (machineCacheFolder(Platform.environment)) {
    final folder? => File('$folder/$kNeverPublic'),
    null => null,
  };
  final why = refusalToSend(
    landed: Process.runSync('git', [
          'merge-base', '--is-ancestor', commit, 'master', //
        ]).exitCode ==
        0,
    authors: {
      ...lines(['log', '--format=%ae', range]),
      ...lines(['log', '--format=%ce', range]),
    },
    // Every commit's own lines: what one added and the next took away is
    // public as well.
    added: [
      for (final line in lines(['log', '-p', '--format=%B', range]))
        if (!line.startsWith('-')) line,
    ],
    binaries: [
      for (final line in lines(['log', '--numstat', '--format=', range]))
        if (line.startsWith('-\t')) line.split('\t').last,
    ],
    words: words != null && words.existsSync() ? words.readAsLinesSync() : null,
  );
  if (why != null) {
    stderr.writeln('shared_check: not sent — $why');
    return 2;
  }
  if (!sends) {
    stdout.writeln('shared_check: nothing stands in the way of $commit');
    return 0;
  }
  _push('$commit:refs/heads/${_branchOf(commit)}');
  stdout.writeln('shared_check: sent as ${_branchOf(commit)}');
  return 0;
}

int _unsend(String asked) {
  final commit = _git(['rev-parse', '--verify', '$asked^{commit}']);
  _push(':refs/heads/${_branchOf(commit)}');
  stdout.writeln('shared_check: ${_branchOf(commit)} is gone');
  return 0;
}

/// ⛔Never forced: a branch that stands there with another commit refuses.
void _push(String what) {
  final result = Process.runSync(
    'git',
    ['push', 'origin', what],
    environment: {'GIT_TERMINAL_PROMPT': '0', 'GCM_INTERACTIVE': 'Never'},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (result.exitCode != 0) _stop('git push — ${result.stderr}');
}

/// This checkout, as both sides read it.
class _Here {
  _Here._(this.commit, this.tests, this.cache);

  static _Here read() {
    final status = _git(['status', '--porcelain', '--untracked-files=no']);
    if (status.isNotEmpty) _stop('this checkout holds changes — $status');
    final imports = buildImportGraph(roots: kGraphRoots);
    final cache = ResultCache.open(
      Directory.current.path,
      Platform.environment,
      imports,
      unread: (what) => stderr.writeln('shared_check: $what was not read'),
    );
    if (cache == null) _stop('no key can be made here');
    return _Here._(_git(['rev-parse', 'HEAD']), {
      for (final file in imports.keys)
        if (isSuite(file)) file: File(file).readAsStringSync(),
    }, cache);
  }

  final String commit;
  final Map<String, String> tests;
  final ResultCache cache;

  List<String> filesOf(Share share) => shareOf(share, tests);
  String keysOf(List<String> files) => keysOfShare(files, cache.keyFor);
}

Future<void> main(List<String> args) async {
  final share = args.length > 1
      ? Share.values.where((s) => s.name == args[1]).firstOrNull
      : null;
  switch (args) {
    case ['list', _] when share != null:
      _Here.read().filesOf(share).forEach(stdout.writeln);
    case ['run', _, final board] when share != null:
      exit(await _run(share, board));
    case ['send', ...final rest] when rest.length < 2:
      exit(_send(rest.firstOrNull ?? 'master'));
    case ['look', ...final rest] when rest.length < 2:
      exit(_send(rest.firstOrNull ?? 'master', sends: false));
    case ['unsend', ...final rest] when rest.length < 2:
      exit(_unsend(rest.firstOrNull ?? 'master'));
    case ['take', final board]:
      exit(await _take(board));
    default:
      _stop('run <mac|surface> <board> · take <board> · list <mac|surface> · '
          'send [<commit>] · unsend [<commit>]');
  }
}

/// What asks the files of [list] of this checkout's own `affected_tests`.
///
/// 🚨NOT THROUGH `tool/run.sh`, which answers from a worktree with the main
/// checkout's (the machine's line is one version): its greens are then kept
/// under that version's keys, and the answer is made of this one's. 📏The
/// Mac 2027-01-03, its main checkout two days behind: 1,789 files green in
/// 26 minutes, and not one of them told as green.
List<String> askOfItsOwn({
  required String? dart,
  required String list,
  required String reds,
}) => [
  dart ?? 'dart', 'tool/affected_tests.dart', //
  '--files-from', list, '--reds-to', reds,
];

/// Runs this machine's [share] of the commit it stands at, and tells [board]
/// what was not green.
Future<int> _run(Share share, String board) async {
  final here = _Here.read();
  final files = here.filesOf(share);
  final keys = here.keysOf(files);
  final temp = Directory.systemTemp.createTempSync('shared_check_');
  try {
    final list = File('${temp.path}/files')..writeAsStringSync(files.join('\n'));
    final reds = File('${temp.path}/reds');
    stdout.writeln('shared_check: ${files.length} files of ${here.commit}');
    final [dart, ...asked] = askOfItsOwn(
      dart: sdkDart(Platform.environment),
      list: list.path,
      reds: reds.path,
    );
    final run = await Process.start(
      dart,
      asked,
      environment: {kWholeReason: '넓은 검사의 ${share.name} 몫'},
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await run.exitCode;
    if (!reds.existsSync()) {
      stderr.writeln('shared_check: the run came to no verdict (exit $code)');
      return 2;
    }
    final after = _Here.read();
    if (after.commit != here.commit || after.keysOf(files) != keys) {
      stderr.writeln('shared_check: the checkout moved while it ran');
      return 2;
    }
    final not = {
      for (final line in reds.readAsLinesSync())
        if (line.trim().isNotEmpty) line.trim(),
      // Ran nowhere, or flaky: no green of this machine's holds it either.
      ...files.toSet().difference(
        after.cache.stillGreenAmong(files, bundled: true),
      ),
    };
    final told = {
      'id': kSharedCard,
      'note': toldOf(
        share,
        here.commit,
        keys: keys,
        not: not,
      ),
    };
    sayOnBoard(told, stdout.writeln);
    return not.isEmpty ? 0 : 1;
  } finally {
    temp.deleteSync(recursive: true);
  }
}

/// Keeps as green here what the other machines told [board] of this commit.
Future<int> _take(String board) async {
  final place = boardPlaceOf(board);
  if (place is! BoardServer) _stop('$board is not a board server');
  final here = _Here.read();
  final since = DateTime.now().subtract(const Duration(days: 2));
  final answer = await askBoard(
    place,
    'GET',
    '/api/records?since=${Uri.encodeQueryComponent(since.toIso8601String())}',
  );
  if (answer.status != HttpStatus.ok) _stop('the board said ${answer.status}');
  final records = recordsIn(answer.body).toList();
  var missing = false;
  for (final share in Share.values) {
    final files = here.filesOf(share);
    final green = greenTold(
      records,
      share: share,
      commit: here.commit,
      files: files,
      keys: here.keysOf(files),
    );
    if (green == null) {
      missing = true;
      stdout.writeln('shared_check: ${share.name} — ${files.length} files, '
          'and no answer of them');
      continue;
    }
    final left = [for (final file in files) if (!green.contains(file)) file];
    here.cache.keep([
      for (final file in green) (path: file, ms: null, green: true),
    ], bundled: true);
    stdout.writeln('shared_check: ${share.name} — ${green.length} of '
        '${files.length} files taken as green'
        '${left.isEmpty ? '' : ', asked here: ${left.take(20).join(', ')}'}');
  }
  return missing ? 2 : 0;
}

String _git(List<String> args) {
  final result = Process.runSync('git', args, stdoutEncoding: utf8);
  if (result.exitCode != 0) _stop('git ${args.join(' ')} — ${result.stderr}');
  return (result.stdout as String).trim();
}

Never _stop(String why) {
  stderr.writeln('shared_check: $why');
  exit(2);
}
