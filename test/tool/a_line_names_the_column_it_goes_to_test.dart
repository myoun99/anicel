import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_say.dart';
import '../helpers/temp_dir.dart';

/// 🗣️유저 2027-01-01 (card rules-kept-by-tools-and-old-hooks-put-away): what
/// had only been written down is held by a tool. A column the board does not
/// know moves a card nowhere, in silence, and `board_check` named it once it
/// stood in a file no line can be taken back from.
void main() {
  final now = DateTime(2027, 1, 1, 12);
  late Directory dir;
  late File records;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qa_column');
    records = File('${dir.path}/board.jsonl')
      ..writeAsStringSync(
        '${jsonEncode({
          'kind': 'item',
          'id': 'there',
          'at': '할 일',
          'owner': '공통',
          'title': '있는 카드',
          'note': '적음',
          'ts': '2027-01-01T10:00:00.000000',
        })}\n',
      );
  });
  tearDown(() => deleteTempQuietly(dir));

  BoardSaid say(Map<String, Object?> line) =>
      sayToRecords(records, [jsonEncode(line)], now);

  test('🚨a column the board does not know is refused, and the ones there '
      'are named', () {
    for (final at in ['진행', '다음', '대기', '할일']) {
      final said = say({'id': 'there', 'at': at, 'note': '적음'});
      expect(said.refusal, contains('「$at」 라는 칸은 없습니다'), reason: at);
      expect(said.refusal, contains('진행 중 · 검증'), reason: at);
    }
    expect(records.readAsLinesSync(), hasLength(1), reason: 'none is written');
  });

  test('every word the board reads goes through', () {
    for (final at in ['진행 중', '순서 대기', '나중에', '검증', '정정', '완료']) {
      expect(
        say({'id': 'there', 'at': at, 'note': '적음'}).refusal,
        isNull,
        reason: at,
      );
    }
  });

  test('🚨a new card says where it stands; a line on one that is there, a '
      'law and a letter need not', () {
    final bare = {'kind': 'item', 'title': '새 카드', 'note': '적음'};
    expect(
      say({...bare, 'id': 'new-one'}).refusal,
      contains('칸(`at`)이 없습니다'),
    );
    expect(say({...bare, 'id': 'new-one', 'at': '할 일'}).refusal, isNull);
    expect(
      sayToRecords(records, [
        jsonEncode({...bare, 'id': 'another'}),
        jsonEncode({'id': 'another', 'at': '할 일', 'note': '적음'}),
      ], now).refusal,
      isNull,
      reason: 'a later line of the batch says it',
    );
    expect(say({...bare, 'id': 'there'}).refusal, isNull);
    expect(say({'id': 'there', 'note': '적음'}).refusal, isNull);
    expect(
      say({'kind': 'law', 'id': 'a-law', 'tag': '보드', 'care': '법'}).refusal,
      isNull,
    );
  });

  test('a guessed time is warned of, and the line goes through', () {
    final said = say({'id': 'there', 'note': '공통(01-01 13:1x) 적음'});
    expect(said.refusal, isNull);
    expect(said.warnings.join(), contains('「13:1x」 는 어림한 시각'));
    expect(
      say({'id': 'there', 'note': '공통(01-01 13:14) 적음'}).warnings,
      isEmpty,
    );
  });

  test('🚨a line for another session says it wakes nobody', () {
    final said = say({
      'id': 'there',
      'to': '공통',
      'from': '관제',
      'note': '봐 주세요',
    });
    expect(said.refusal, isNull);
    expect(said.warnings.join(), contains('「공통」 이 쉬고 있으면'));
    expect(said.warnings.join(), contains('SendMessage'));
  });
}
