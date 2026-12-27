import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_check.dart';
import '../../tool/board_model.dart';
import '../../tool/board_say.dart';
import '../helpers/temp_dir.dart';

/// One line took the board from everybody.
///
/// 🧪2026-12-25, looking at a worded `under` that died as 「String is not a
/// subtype of num」 (관제 12-22, card the-board-tool-refuses-a-worded-under-
/// in-plain-words): `"pr":"#1259"` did not die — it was WRITTEN, and the next
/// reading of the file threw on it, and every reading after that.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('board-shape'));
  tearDown(() => deleteTempQuietly(dir));

  const good = '{"kind":"item","id":"W","at":"할 일","title":"작업",'
      '"ts":"2026-08-31T01:00:00Z"}\n';
  File board([String more = '']) =>
      File('${dir.path}/board.jsonl')..writeAsStringSync('$good$more');
  final now = DateTime.parse('2026-09-01T01:00:00');

  // Every shape JSON has.
  const values = <Object?>[
    null,
    '가',
    12,
    true,
    <Object?>[],
    ['가'],
    [
      {'key': '가', 'label': '나'},
    ],
    {'key': '가'},
  ];

  test('🚨★★★whatever is told, the board still reads', () {
    for (final field in kReadFields.difference({'id', 'ts'})) {
      for (final value in values) {
        final file = board();
        final line = jsonEncode({'id': 'W', field: value});
        final said = sayToRecords(file, [line], now);
        expect(readBoard(file), hasLength(1), reason: line);
        expect(badLines, isEmpty, reason: line);
        expect(
          file.readAsLinesSync(),
          hasLength(said.refusal == null ? 2 : 1),
          reason: '$line — refused whole or written whole',
        );
      }
    }
  });

  test('…and a line that got in another way costs itself alone', () {
    for (final field in kReadFields) {
      for (final value in values) {
        final line = jsonEncode({'id': 'W', 'kind': 'item', field: value});
        final cards = readBoard(board('$line\n'));
        expect(cards.map((c) => c.id), contains('W'), reason: line);
      }
    }
    final file = board('{"id":"W","pr":"#1259"}\n{"id":"W","rest":"둘"}\n');
    expect(readBoard(file).single.rest, '둘', reason: 'the lines after it');
    expect(badLines, [2]);
    expect(boardCheckComplaints(file, now: now), contains('줄 2'));
  });

  test('the refusal names the field, what it takes and what was given', () {
    final wrong = <String, (Object, String)>{
      'under': ('X-1', '수'),
      'pr': ('#1259', '수'),
      'tags': ('보드', '목록'),
      'options': (['가', '나'], '목록'),
      'title': (7, '글자'),
      'id': (7, '글자'),
    };
    for (final MapEntry(key: field, value: (value, wanted)) in wrong.entries) {
      expect(
        recordRefusal({'id': 'W', field: value}, 3),
        allOf(
          startsWith('3번째 줄: `$field` '),
          contains(wanted),
          contains(jsonEncode(value)),
        ),
        reason: field,
      );
    }
  });

  test('⛔what the board reads in any shape is not refused', () {
    // Two old cards have a number for a priority, and read well.
    for (final line in [
      {'id': 'W', 'priority': 2},
      {'id': 'W', 'note': 5},
      {'id': 'W', 'under': 12, 'pr': 1259, 'tags': ['보드']},
      {'id': 'W', 'answer': null, 'recommend': null},
      {
        'id': 'W',
        'options': [
          {'label': '가'},
        ],
      },
    ]) {
      expect(recordRefusal(line, 1), isNull, reason: '$line');
    }
  });

  test('⛔a meta line carries what its note needs, in any shape', () {
    const meta = '{"kind":"meta","landedSince":7,"title":7,"id":7}';
    expect(recordRefusal(jsonDecode(meta) as Map<String, dynamic>, 1), isNull);
    expect(readBoard(board('$meta\n')), hasLength(1));
    expect(badLines, isEmpty);
  });
}
