import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_model.dart';
import '../../tool/board_server.dart';
import '../helpers/temp_dir.dart';

/// 관제 2026-12-22 (a-second-word-on-a-card-never-covers-the-first): the user
/// wrote a long request, then one line more on the same card. The line became
/// the title and the card was sorted by it alone.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('board-word'));
  tearDown(() => deleteTempQuietly(dir));

  const asked = '{"kind":"item","id":"I-9","title":"폴더를 통째로 들이고 싶다",'
      '"said":"폴더를 통째로 들이고 싶다\\n컷마다 하나로","at":"유저",'
      '"ts":"2026-12-21T15:16:43"}';
  const shotAlone = '{"kind":"item","id":"I-9","title":"(스크린샷만)",'
      '"said":"","at":"유저","ts":"2026-12-21T15:16:43"}';

  BoardCard cardOf(List<String> lines) => readBoard(
        File('${dir.path}/board.jsonl')
          ..writeAsStringSync(lines.map((l) => '$l\n').join()),
      ).singleWhere((card) => card.id == 'I-9');

  /// [lines] and the line that adds [word] to the card they make.
  List<String> added(List<String> lines, String word) {
    final line = addedWordRecord(
      card: cardOf(lines),
      id: 'I-9',
      text: word,
      now: () => '2026-12-21T15:17:09',
    );
    return [...lines, if (line != null) jsonEncode(line)];
  }

  List<String> wordsOf(BoardCard card) => [
        for (final entry in card.log)
          if (entry.byUser) entry.text,
      ];

  test('🚨a second word leaves the first one naming the card, and both are '
      'read in the order they were said', () {
    final card = cardOf(added([asked], '그리고 기본값은 켬으로'));
    expect(card.title, '폴더를 통째로 들이고 싶다');
    expect(wordsOf(card), [
      '폴더를 통째로 들이고 싶다\n컷마다 하나로',
      '그리고 기본값은 켬으로',
    ]);
    expect(card.state, 'inbox', reason: 'still to be sorted');
  });

  test('a filing of a picture alone is named by the first word it is given, '
      'and by no later one', () {
    final once = added([shotAlone], '여기 글자가 잘려요\n일본어에서만');
    expect(cardOf(once).title, '여기 글자가 잘려요');
    expect(cardOf(added(once, '영어도요')).title, '여기 글자가 잘려요');
  });

  test('an empty box writes nothing', () {
    expect(added([asked], ' \n '), [asked]);
  });
}
