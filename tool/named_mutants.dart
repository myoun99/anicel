// Does the test a change came with go red when the change is taken out?
//
//   bash tool/run.sh named_mutants <set.json>              every mutant
//   bash tool/run.sh named_mutants <set.json> <name…>      these alone
//   bash tool/run.sh named_mutants <set.json> --check      runs nothing:
//                                                  says what does not lie
//
// `tool/mutation_run.dart` swaps the tokens of a file and asks whoever names
// it. This asks what a person wrote: each mutant is a name, the words of a
// file it takes and the words it puts there, and the tests that are to go
// red. The set, in JSON — words of several lines are a list of the lines:
//
//   {"tests": ["test/a_test.dart"],
//    "mutants": [
//     {"name": "the-door-stays-open", "file": "lib/src/door.dart",
//      "from": ["    door.close();", ""], "to": ""},
//     {"name": "…", "file": "…", "from": "…", "to": "…",
//      "tests": ["test/of_its_own_test.dart"]}]}
//
// ⛔RUN IT AS IT IS, NOT THROUGH `test_queue`: every mutant stands in the
// machine's line by itself, as the `flutter test` it is, so the line knows
// its size. 2027-01-01: five of the twelve runs waiting were sessions' own
// scripts over their mutants, each counted at an hour because nothing said
// otherwise (kUnknownWork), and two-minute checks stood last for hours —
// card a-wrapped-run-in-the-line-is-counted-an-hour.
//
// The laws are mutation_run's: a file with changes not committed is refused,
// one mutant lies at a time, the file is put back whatever happens and then
// read again, and a mutant that does not compile is no kill. Two more: a set
// one of whose mutants does not lie — its words not there once — runs none,
// and the tests are run once with nothing taken out first, as a test red of
// itself kills everything.
//
// Exit: 0 every mutant killed · 1 one was not · 2 asked wrongly, or a mutant
// does not lie · 3 a file is not clean · 4 a file could not be put back ·
// 5 the tests are red with nothing taken out.
import 'dart:convert';
import 'dart:io';

import 'bash_executable.dart';
import 'mutation_run.dart' show Verdict, classifyRun;
import 'process_tree.dart';
import 'test_queue.dart' show kAsTyped, kOutgrewMemory, kTimedOut;

/// One mutant: its [name], the [file] it lies in, the words it takes
/// ([from]) and puts there ([to]), and the [tests] that are to notice.
typedef NamedMutant = ({
  String name,
  String file,
  String from,
  String to,
  List<String> tests,
});

/// The mutants of the set [json], in its order. Throws a [FormatException]
/// naming what is wrong with it.
List<NamedMutant> mutantsOf(String json) {
  final set = jsonDecode(json);
  if (set is! Map || set['mutants'] is! List) {
    throw const FormatException('the set holds no list of "mutants"');
  }
  final names = <String>{};
  return [
    for (final one in set['mutants'] as List) _mutantOf(one, set, names),
  ];
}

NamedMutant _mutantOf(Object? one, Map<dynamic, dynamic> set, Set<String> had) {
  final name = one is Map ? one['name'] : null;
  if (one is! Map || name is! String) {
    throw FormatException('a mutant has no name: ${jsonEncode(one)}');
  }
  if (!had.add(name)) throw FormatException('two mutants are named $name');
  final file = one['file'];
  final from = _words(one['from']);
  final to = _words(one['to']);
  final tests = one['tests'] ?? set['tests'];
  if (file is! String || from == null || from.isEmpty || to == null) {
    throw FormatException('$name: it needs a file, and words "from" and "to"');
  }
  if (from == to) throw FormatException('$name: it changes nothing');
  if (_removes.allMatches(to).length > _removes.allMatches(from).length ||
      _makes.allMatches(to).length < _makes.allMatches(from).length) {
    throw FormatException('$name: it removes a folder whole, or takes '
        'away the one made to be removed, and it lies in the real file — pin that on a piece of text the test holds');
  }
  if (tests is! List || tests.isEmpty) {
    throw FormatException('$name: no tests are to notice it');
  }
  return (
    name: name,
    file: file,
    from: from,
    to: to,
    tests: tests.cast<String>(),
  );
}

/// What removes a folder whole, in a script or in Dart.
///
/// 🚨NO MUTANT BRINGS ONE (2027-01-01, card a-hook-test-began-removing-the-
/// users-appdata): an hour after a test had begun on the user's AppData, the
/// mutant for the law against it was to put `rm -rf "$LOCALAPPDATA"` in
/// tool/run.sh — which this very tool runs, for real, to ask its tests.
final _removes = RegExp(
  r'\brm\s+-\w*[rR]|--recursive\b|recursive: true|Remove-Item|rmSync|-delete\b',
);

/// What makes the folder a script removes at its end.
final _makes = RegExp(r'\bmktemp\b|createTemp(Sync)?\(');

String? _words(Object? said) => switch (said) {
  String() => said,
  List() => said.join('\n'),
  _ => null,
};

/// [source] with [mutant] in it, in the line ends [source] has — or null
/// where its words are not there, or more than once.
String? laidIn(String source, NamedMutant mutant) {
  final crlf = source.contains('\r\n');
  final lines = source.replaceAll('\r\n', '\n');
  final at = lines.indexOf(mutant.from);
  if (at < 0 || lines.indexOf(mutant.from, at + 1) >= 0) return null;
  final laid = lines.replaceRange(at, at + mutant.from.length, mutant.to);
  return crlf ? laid.replaceAll('\n', '\r\n') : laid;
}

/// What the run that ended with [exitCode] says of the mutant under it: a
/// run cut for its time or its memory is told apart from a red one.
Verdict verdictOf({required int exitCode, required String output}) =>
    exitCode == kTimedOut || exitCode == kOutgrewMemory
    ? Verdict.timeout
    : classifyRun(exitCode: exitCode, output: output);

/// The names of the tests that went red in [output], each once.
List<String> redTestsIn(String output) => {
  for (final line in const LineSplitter().convert(
    output.replaceAll('\r', '\n'),
  ))
    if (_red.firstMatch(line) case final red?) red[1]!,
}.toList();

/// `00:03 +12 -1: C:/…/a_test.dart: the test's own name [E]`.
final _red = RegExp(r' -\d+: (?:\S*_test\.dart: )?(.*) \[E\]\s*$');

/// How long one mutant's run may take once its turn has come.
const _seconds = 900;

Future<void> main(List<String> args) async {
  endWhatThisStartsWithIt();
  final words = args.where((arg) => !arg.startsWith('--')).toList();
  final odd = args.where((arg) => arg.startsWith('--') && arg != '--check');
  if (words.isEmpty || odd.isNotEmpty) {
    _refuse('usage: named_mutants <set.json> [name…] [--check]');
  }
  final mutants = _asked(words);
  final sources = _sourcesOf(mutants);
  if (args.contains('--check')) {
    stdout.writeln('all ${mutants.length} lie');
    return;
  }
  _refuseUnclean(sources.keys);

  final all = {for (final mutant in mutants) ...mutant.tests}.toList();
  final whole = await _run(all);
  if (whole.verdict != Verdict.survived) {
    stdout.writeln('${whole.verdict.name.toUpperCase()} with nothing taken out');
    whole.red.forEach(_sayRed);
    exit(5);
  }
  stdout.writeln('green with nothing taken out (${all.length} file(s))');

  var left = 0;
  for (final mutant in mutants) {
    final (:verdict, :red) = await _under(mutant, sources[mutant.file]!);
    if (verdict != Verdict.killed) left++;
    stdout.writeln('${verdict.name.toUpperCase().padRight(9)} ${mutant.name}');
    red.forEach(_sayRed);
  }
  stdout.writeln('killed ${mutants.length - left} of ${mutants.length}');
  exitCode = left == 0 ? 0 : 1;
}

void _sayRed(String name) => stdout.writeln('          · $name');

Never _refuse(String why, [int code = 2]) {
  stderr.writeln('named_mutants: $why');
  exit(code);
}

/// The mutants [words] ask for: the set, and the names in it.
List<NamedMutant> _asked(List<String> words) {
  final List<NamedMutant> set;
  try {
    set = mutantsOf(File(words.first).readAsStringSync());
  } on FileSystemException catch (error) {
    _refuse('$error');
  } on FormatException catch (error) {
    _refuse('${words.first}: ${error.message}');
  }
  final names = words.skip(1).toSet();
  final unknown = names.difference({for (final one in set) one.name});
  if (unknown.isNotEmpty) _refuse('no mutant is named ${unknown.join(', ')}');
  return [
    for (final one in set)
      if (names.isEmpty || names.contains(one.name)) one,
  ];
}

/// The files [mutants] lie in, as they are read now — every mutant asked of
/// its own first, so that a set runs whole or not at all.
Map<String, String> _sourcesOf(List<NamedMutant> mutants) {
  final sources = <String, String>{};
  final lost = <String>[];
  for (final mutant in mutants) {
    final file = File(mutant.file);
    if (!file.existsSync()) {
      lost.add('${mutant.name}: no file ${mutant.file}');
      continue;
    }
    final source = sources[mutant.file] ??= file.readAsStringSync();
    if (laidIn(source, mutant) == null) {
      lost.add('${mutant.name}: its words are not in ${mutant.file} once');
    }
  }
  if (lost.isNotEmpty) _refuse(lost.join('\n  '));
  return sources;
}

void _refuseUnclean(Iterable<String> files) {
  final status = Process.runSync('git', [
    'status',
    '--porcelain',
    '--',
    ...files,
  ]);
  final said = '${status.stdout}'.trim();
  if (status.exitCode != 0 || said.isNotEmpty) {
    _refuse(
      'commit or put back first — a run that is ended leaves its mutant '
      'where it lay:\n  $said${status.stderr}',
      3,
    );
  }
}

typedef _Answer = ({Verdict verdict, List<String> red});

/// What [mutant]'s tests say while it lies in its file, which is [source]
/// again after.
Future<_Answer> _under(NamedMutant mutant, String source) async {
  final file = File(mutant.file);
  file.writeAsStringSync(laidIn(source, mutant)!);
  try {
    return await _run(mutant.tests);
  } finally {
    file.writeAsStringSync(source);
    if (file.readAsStringSync() != source) {
      _refuse('🚨COULD NOT PUT BACK ${mutant.file}', 4);
    }
  }
}

/// One `flutter test` of [tests], in its own turn in the machine's line.
Future<_Answer> _run(List<String> tests) async {
  final run = await Process.start(bashExecutable, [
    'tool/run.sh',
    'test_queue',
    'timeout',
    '$_seconds',
    'flutter',
    'test',
    '--no-pub',
    '-r',
    'expanded',
    ...tests,
  ], environment: {kAsTyped: '1'});
  const text = Utf8Decoder(allowMalformed: true);
  final said = await Future.wait([
    run.stdout.transform(text).join(),
    run.stderr.transform(text).join(),
  ]);
  final output = said.join('\n');
  return (
    verdict: verdictOf(exitCode: await run.exitCode, output: output),
    red: redTestsIn(output),
  );
}
