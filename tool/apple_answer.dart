// What a Mac of ours answered for a commit's files — read off the board, where
// tool/apple_tests.sh told it (card the-rounds-apple-tests-run-on-the-users-
// mac, 2026-12-29).
//
//   bash tool/run.sh apple_answer <http://host:4321> <commit> [<since>]
//
// The round asks it of its head: a green is of the files, so what is compared
// is the tree, and the number of test files the Mac ran with the number this
// commit has. ⛔It only reads. What the round makes of the answer — a mark on
// GitHub for the builds, a stop, GitHub's own Mac — is the round's.
//
// Exit codes: 0 green · 1 red · 2 could not ask · 3 nothing told ·
// 4 begun, no answer yet · 5 unmeasured.
import 'dart:convert';
import 'dart:io';

import 'board_door.dart';

/// What became of the steps on a commit's files.
enum AppleAnswer {
  green(0),
  red(1),
  nothing(3),
  begun(4),
  unmeasured(5);

  const AppleAnswer(this.code);

  final int code;
}

/// The last thing told of [tree] in [records] — the board's lines, oldest
/// first — and the words it was told in. A green whose steps were not all
/// passed, or that ran another number of test files than [files], is no
/// green.
({AppleAnswer answer, String said}) appleAnswerOf(
  Iterable<Map<String, dynamic>> records, {
  required String tree,
  required int files,
}) {
  final told = RegExp(
    '^apple-tests (begun|green|red|unmeasured) tree=${RegExp.escape(tree)} ',
  );
  var last = (answer: AppleAnswer.nothing, said: 'nothing told of this tree');
  for (final record in records) {
    final note = record['note'];
    final word = note is String ? told.firstMatch(note)?.group(1) : null;
    if (word == null) continue;
    last = (answer: AppleAnswer.values.byName(word), said: note as String);
  }
  if (last.answer != AppleAnswer.green) return last;
  final steps = RegExp(r' steps=(\d+)/(\d+) ').firstMatch(last.said);
  if (steps == null || steps[1] != steps[2] || steps[2] == '0') {
    return (
      answer: AppleAnswer.unmeasured,
      said: 'green, and not every step passed: ${last.said}',
    );
  }
  final ran = RegExp(r' files=(\d+) ').firstMatch(last.said)?[1];
  if (ran != '$files') {
    return (
      answer: AppleAnswer.unmeasured,
      said: 'green over $ran test files, where the commit has $files: '
          '${last.said}',
    );
  }
  return last;
}

/// The board's answer to `/api/records`: a line of JSON for each record.
Iterable<Map<String, dynamic>> recordsIn(String body) sync* {
  for (final line in const LineSplitter().convert(body)) {
    if (line.trim().isEmpty) continue;
    if (jsonDecode(line) case final Map<String, dynamic> record) yield record;
  }
}

String _git(List<String> args) {
  final result = Process.runSync('git', args, stdoutEncoding: utf8);
  if (result.exitCode != 0) {
    stderr.writeln('apple_answer: git ${args.join(' ')} — ${result.stderr}');
    exit(2);
  }
  return (result.stdout as String).trim();
}

Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    stderr.writeln('apple_answer <http://host:4321> <commit> [<since>]');
    exit(2);
  }
  final place = boardPlaceOf(args.first);
  if (place is! BoardServer) {
    stderr.writeln('apple_answer: ${args.first} is not a board server');
    exit(2);
  }
  final commit = _git(['rev-parse', '--verify', '${args[1]}^{commit}']);
  final tree = _git(['rev-parse', '$commit^{tree}']);
  // tool/native_parity_tests.sh's own question, asked of the commit rather
  // than of whatever this checkout holds.
  final files = const LineSplitter().convert(
    _git([
      'grep', '-l', 'src/native/', commit, //
      '--', ':(glob)test/**/*_test.dart',
    ]),
  );
  final since = args.length == 3 ? args[2] : _daysAgo(3);
  final answer = await askBoard(
    place,
    'GET',
    '/api/records?since=${Uri.encodeQueryComponent(since)}',
  );
  if (answer.status != HttpStatus.ok) {
    stderr.writeln('apple_answer: the board said ${answer.status}');
    exit(2);
  }
  final read = appleAnswerOf(
    recordsIn(answer.body),
    tree: tree,
    files: files.length,
  );
  stdout.writeln('${read.answer.name} — ${read.said}');
  exit(read.answer.code);
}

String _daysAgo(int days) => DateTime.now()
    .subtract(Duration(days: days))
    .toIso8601String()
    .substring(0, 19);
