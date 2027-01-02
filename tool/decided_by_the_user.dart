// Whether what a lane decides by itself was the user's to decide.
//
//   dart tool/decided_by_the_user.dart <trunk> <lane's branch>
//
// 🗣️유저 2027-01-02: 「왜 멋대로 바꾸려는거고」. A session that settles by
// itself how the app behaves marks the line with ⚖️ or 「Mine, not the
// user's」, and the lane went in with it: who read the mark was the next
// session, never the user. So a lane that brings such a line to lib does not
// land till the user was asked, and one of its commits names the card the
// answer stands on:
//
//   Decided: <the card's id>
//
// ⚠️IT READS THE MARK AND NOTHING ELSE. What a session decided and did not
// mark goes by unseen: a pass says no more than that no mark is new.
//
// `lane.sh` asks it at `firm` and at `land`. Exit: 0 nothing new, or
// answered · 1 to be asked · 2 the board or git could not be read.
import 'dart:convert';
import 'dart:io';

import 'apple_answer.dart' show recordsIn;
import 'board_door.dart';

final _mark = RegExp("⚖|Mine, not the user's");

final _named = RegExp(r'^Decided:\s*(\S+)\s*$', multiLine: true);

/// The lines [diff] brings with a mark of a session's own decision, each
/// under its file — but for one the same file had and that was moved or
/// indented. The marks that stood before the law are in no diff.
List<({String file, String line})> newDecisionsIn(String diff) {
  final added = <({String file, String line})>[];
  final gone = <({String file, String line})>[];
  var before = '', after = '';
  for (final line in const LineSplitter().convert(diff)) {
    if (line.startsWith('--- ')) {
      before = _fileOf(line);
    } else if (line.startsWith('+++ ')) {
      after = _fileOf(line);
    } else if (_mark.hasMatch(line)) {
      final said = line.substring(1).trim();
      if (line.startsWith('+')) added.add((file: after, line: said));
      if (line.startsWith('-')) gone.add((file: before, line: said));
    }
  }
  return [
    for (final one in added)
      if (!gone.remove(one)) one,
  ];
}

String _fileOf(String head) => head.substring(4).replaceFirst(
  RegExp('^[ab]/'),
  '',
);

/// The cards [messages] — the lane's commits' — name as the user's answers.
Set<String> cardsNamedIn(String messages) => {
  for (final match in _named.allMatches(messages.replaceAll('\r\n', '\n')))
    match[1]!,
};

/// Whether [records] hold the user's answer to the question on [card].
bool isAnswered(Iterable<Map<String, dynamic>> records, String card) =>
    records.any(
      (record) =>
          record['id'] == card &&
          switch (record['answer']) {
            final String answer => answer.trim().isNotEmpty,
            _ => false,
          },
    );

/// What the lane [name] is told of the lines nobody was [asked] about.
String wordsFor(String name, List<({String file, String line})> asked) =>
    '''
$name decides by itself what nobody asked the user:
${[for (final one in asked) '  ${one.file}: ${one.line}'].join('\n')}
  관제 → 유저에게 지금 / 전 / 추천으로 묻고 카드의 답을 댄다: a card with
  kind:decision, and once it is answered a commit that says 「Decided: <the
  card's id>」. ⛔Taking the mark out answers nothing.''';

Future<void> main(List<String> args) async {
  if (args.length != 2) _stop('<trunk> <lane\'s branch>');
  final [trunk, lane] = args;
  final asked = newDecisionsIn(
    _git(['diff', '--unified=0', '--no-color', '$trunk...$lane', '--', 'lib']),
  );
  if (asked.isEmpty) return;
  final cards = cardsNamedIn(_git(['log', '--format=%B', '$trunk..$lane']));
  if (cards.isEmpty) {
    stderr.writeln(wordsFor(lane, asked));
    exit(1);
  }
  for (final card in cards) {
    if (isAnswered(await _recordsOf(card), card)) continue;
    stderr.writeln('${wordsFor(lane, asked)}\n  $card has no answer yet.');
    exit(1);
  }
  stdout.writeln('${asked.length} line(s) decided on ${cards.join(', ')}');
}

Future<Iterable<Map<String, dynamic>>> _recordsOf(String card) async {
  final board = Platform.environment['ANICEL_BOARD'] ?? '';
  final place = boardPlaceOf(board);
  if (place is! BoardServer) _stop('「$board」 is not a board server');
  try {
    final answer = await askBoard(
      place as BoardServer,
      'GET',
      '/api/records?id=${Uri.encodeQueryComponent(card)}',
    );
    if (answer.status == HttpStatus.ok) return recordsIn(answer.body);
    _stop('the board said ${answer.status} of $card');
  } on IOException catch (error) {
    _stop('the board did not answer: $error');
  }
}

String _git(List<String> args) {
  final ran = Process.runSync(
    'git',
    args,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (ran.exitCode != 0) _stop('git ${args.join(' ')} — ${ran.stderr}');
  return ran.stdout as String;
}

Never _stop(String why) {
  stderr.writeln('decided_by_the_user: $why');
  exit(2);
}
