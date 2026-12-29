import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_model.dart';
import '../../tool/board_say.dart';
import '../helpers/project_scratch_folder.dart';

/// 🚨AN ANSWER IS NOT BUILT BECAUSE ITS CARD ENDED (card a-card-ends-with-
/// each-answer-accounted-for, 2026-12-29). I-156-Q5 was answered on 12-15,
/// its card ended by another fix, and the user found it unbuilt on 12-29.
///
/// ⚠️Asked through [sayToRecords]: `board_say` and the server's `/say` both
/// run it, so what one refuses the other cannot let through.
void main() {
  // The day's first seconds: a stamp still to come orders nothing
  // ([sortByTime]), so a later hour is red till that hour of the first day.
  const counted = '${kAnswersCountedFrom}T00:00:01';
  final now = DateTime.parse('${kAnswersCountedFrom}T00:00:03');

  String line(Map<String, Object?> json) => jsonEncode(json);

  /// A card in [at] whose Q1 and Q2 the user answered at [answered].
  File board({String at = '진행 중', String answered = counted}) {
    final d = Directory.systemTemp.createTempSync('counted');
    deleteAfterSessionEnds(d);
    return File('${d.path}/board.jsonl')..writeAsStringSync([
      line({'kind': 'item', 'id': 'W', 'at': at, 'title': '일',
          'ts': '2026-12-01T00:00:00'}),
      line({'kind': 'item', 'id': 'next', 'at': '할 일', 'title': '다음',
          'ts': '2026-12-01T00:00:00'}),
      for (final n in [1, 2]) ...[
        line({'kind': 'decision', 'id': 'W-Q$n', 'of': 'W', 'at': '질문',
            'title': '물음 $n', 'options': [
              {'key': 'a', 'label': '가'}, {'key': 'b', 'label': '나'},
            ], 'ts': '2026-12-02T00:00:0$n'}),
        line({'kind': 'decision', 'id': 'W-Q$n', 'answer': '가',
            'answerNote': n == 2 ? '아는 단어로' : '', 'state': 'archived',
            'ts': answered}),
      ],
      // The answer sent the card to 분류 전; its owner took it back up.
      line({'id': 'W', 'at': at, 'note': '짓는다',
          'ts': '${kAnswersCountedFrom}T00:00:02'}),
    ].map((l) => '$l\n').join());
  }

  String? refusal(File records, List<Map<String, Object?>> lines) =>
      sayToRecords(records, [for (final l in lines) line(l)], now).refusal;

  const done = {'id': 'W', 'at': '완료', 'note': '착지했다'};

  test('🚨a card does not end while an answer says nothing of what became of '
      'it — and the refusal reads the answers out', () {
    final records = board();
    final before = records.readAsStringSync();
    final why = refusal(records, [done]);
    expect(why, contains('Q1 「물음 1」 → 「가」'));
    expect(why, contains('Q2 「물음 2」 → 「가」 — 아는 단어로'));
    expect(records.readAsStringSync(), before);

    final half = refusal(records, [
      {...done, 'built': {'Q1': 'b6cf1ed83d'}},
    ]);
    expect(half, isNot(contains('물음 1')));
    expect(half, contains('물음 2'));

    expect(
      refusal(records, [
        {...done, 'built': {'Q1': 'b6cf1ed83d', 'Q2': '그대로'}},
      ]),
      isNull,
    );
  });

  test('an AI 검증완료 ends a card in 검증 as 완료 does — and moves nothing '
      'on one in work, or as a letter', () {
    const verdict = {'id': 'W', 'note': '🤖AI 검증완료 — 봤다'};
    expect(refusal(board(at: '검증'), [verdict]), contains('물음 1'));
    expect(refusal(board(), [verdict]), isNull);
    expect(
      refusal(board(at: '검증'), [
        {...verdict, 'from': '공통', 'to': '관제'},
      ]),
      isNull,
    );
    expect(
      refusal(board(at: '검증'), [
        {'id': 'W', 'note': '🤖AI 검증 실패 — 안 된다'},
      ]),
      isNull,
    );
  });

  test('what was said on an earlier line counts, in the file or in the batch',
      () {
    final records = board();
    expect(refusal(records, [
      {'id': 'W', 'note': '하나 지었다', 'built': {'Q1': 'b6cf1ed83d'}},
    ]), isNull);
    expect(refusal(records, [
      {'id': 'W', 'note': '둘도', 'built': {'Q2': '밖: 사이트'}},
      done,
    ]), isNull);
    final card = readBoard(records).firstWhere((c) => c.id == 'W');
    expect(card.built, {'Q1': 'b6cf1ed83d', 'Q2': '밖: 사이트'});
    expect(statusOf(card), BoardStatus.done);
  });

  test('sent to 검증, the card says which answers it owes', () {
    BoardSaid told(Map<String, Object?> more) => sayToRecords(board(), [
      line({'id': 'W', 'at': '검증', 'note': '착지', ...more}),
    ], now);
    expect(told(const {}).refusal, isNull);
    expect(told(const {}).warnings.single, contains('물음 2'));
    expect(
      told(const {'built': {'Q1': '그대로', 'Q2': '그대로'}}).warnings,
      isEmpty,
    );
  });

  test('a card taken over is one the board has, in the file or the batch', () {
    Map<String, Object?> by(String word) => {
      ...done,
      'built': {'Q1': '그대로', 'Q2': word},
    };
    expect(refusal(board(), [by('[[next]]')]), isNull);
    expect(refusal(board(), [by('b6cf1ed83d [[next]]')]), isNull);
    expect(refusal(board(), [by('[[nowhere]]')]), contains('nowhere'));
    expect(
      refusal(board(), [
        by('[[made-now]]'),
        {'kind': 'item', 'id': 'made-now', 'at': '할 일', 'title': '새 일'},
      ]),
      isNull,
    );
  });

  test('⛔a word that says nothing is refused, and so is an answer to a '
      'question the card never asked', () {
    for (final word in ['', '했음', '밖:', 'b6cf']) {
      expect(
        refusal(board(), [
          {...done, 'built': {'Q1': '그대로', 'Q2': word}},
        ]),
        contains('`built` 의 Q2'),
        reason: word,
      );
    }
    expect(
      refusal(board(), [
        {'id': 'W', 'note': '·', 'built': {'Q3': '그대로'}},
      ]),
      contains('물은 것: Q1 · Q2'),
    );
  });

  test('an answer from before they are counted is asked of nobody', () {
    expect(refusal(board(answered: '2026-12-29T23:59:59'), [done]), isNull);
  });
}
