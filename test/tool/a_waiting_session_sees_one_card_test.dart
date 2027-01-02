import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_door.dart';
import '../../tool/board_model.dart';
import '../../tool/board_next_card.dart';
import '../../tool/board_server.dart';
import '../helpers/real_sockets.dart';
import '../helpers/temp_dir.dart';

/// 🗣️유저 2027-01-01 (sessions-pull-their-own-next-work-Q2): 「훅 넣자」 — a
/// session that waits on nothing but tests is shown one card of its own.
///
/// ⚠️WHEN it is shown is the hook's (`next_card.sh`), which is bash and
/// pinned by `next_card_test.sh`, run by hand. Here: WHICH card.
void main() {
  talkOverRealSockets();

  const mine = '보드/통합';
  late Directory dir;
  late File records;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('qa_next_card');
    records = File('${dir.path}/board.jsonl');
  });
  tearDownAll(() => deleteTempQuietly(dir));

  /// [hour] of a day that ends as the file is read, at 20. ↩️A day written
  /// out was red from its second morning on (2027-01-02): a card in the
  /// making nobody wrote on for a day is the board's to put down
  /// (`kClaimLasts`).
  final end = DateTime.now();
  String at(int hour) =>
      end.subtract(Duration(hours: 20 - hour)).toIso8601String();

  String card(
    String id,
    String column, {
    String owner = mine,
    int hour = 10,
    String kind = 'item',
  }) => jsonEncode({
    'kind': kind,
    'id': id,
    'at': column,
    'owner': owner,
    'title': '카드 $id',
    'note': '적음',
    'ts': at(hour),
  });
  List<BoardCard> board(List<String> lines) {
    records.writeAsStringSync(lines.map((l) => '$l\n').join());
    return readBoard(records);
  }

  /// The card shown, of the ids the first line names; [shown] were a moment
  /// ago.
  String shownOf(List<String> lines, {Set<String> shown = const {}}) =>
      nextCardText(
        board(lines),
        mine,
        shown: {for (final id in shown) id: DateTime.now()},
      ).split('\n').first.split(',').first;

  test('what is in the making goes before what is yet to begin, and the one '
      'nobody wrote on for the longest before the rest', () {
    final lines = [
      card('todo', '할 일', hour: 10),
      card('late', '진행 중', hour: 19),
      card('early', '진행 중', hour: 18),
    ];
    expect(shownOf(lines), 'early');
    expect(shownOf(lines, shown: {'early'}), 'late');
    expect(shownOf(lines, shown: {'early', 'late'}), 'todo');
    expect(shownOf(lines, shown: {'early', 'late', 'todo'}), '');
  });

  test('🚨with three in the making none that is yet to begin is shown, and '
      'the words say to finish', () {
    final making = [
      for (final id in ['a', 'b', 'c']) card(id, '진행 중', hour: 19),
    ];
    final lines = [card('todo', '할 일'), ...making];
    expect(
      nextCardText(board(lines), mine),
      contains('「진행 중」 이 3장입니다. 새 카드를 시작하지 말고'),
    );
    expect(shownOf(lines, shown: {'a', 'b', 'c'}), '');
    expect(shownOf(lines.take(3).toList(), shown: {'a', 'b'}), 'todo');
    expect(
      nextCardText(board(lines.take(3).toList()), mine),
      isNot(contains('새 카드를 시작하지 말고')),
    );
  });

  test('🚨a card in 진행 중 nobody wrote on for four hours is not in the '
      'making: it keeps nothing back, and is named to be closed or moved', () {
    // 관제 2027-01-02: one session had 21 of them and was shown no new card
    // all night, though it had written on none.
    final old = [
      for (var i = 0; i < 7; i++) card('old$i', '진행 중', hour: 5 + i),
    ];
    final lines = [card('todo', '할 일'), ...old];
    final told = nextCardText(board(lines), mine).split('\n');
    expect(told.first, 'todo,old0,old1,old2,old3,old4');
    expect(told.join('\n'), isNot(contains('새 카드를 시작하지 말고')));
    expect(told.join('\n'), contains('옮기세요:\n  「카드 old0」 old0'));
    expect(shownOf(lines, shown: {'todo'}), 'old0');
    expect(
      nextCardText(board([card('todo', '할 일')]), mine),
      isNot(contains('옮기세요')),
    );
    // One written on a moment ago beside them is what is made.
    final made = [...lines, card('made', '진행 중', hour: 19)];
    expect(shownOf(made), 'made');
  });

  test('🚨what was shown is shown again after four hours, and not before — '
      'nor ever to a hook that keeps no times', () {
    final cards = board([card('a', '할 일')]);
    final now = DateTime.now();
    bool again(Duration ago) =>
        nextCardText(cards, mine, shown: {'a': now.subtract(ago)}).isNotEmpty;
    expect(again(const Duration(hours: 3, minutes: 50)), isFalse);
    expect(again(const Duration(hours: 4, minutes: 10)), isTrue);
    expect(nextCardText(cards, mine, shown: shownFrom('a,')), '');
    expect(shownFrom('a,b-1@1700000000,'), {
      'a': null,
      'b-1': DateTime.fromMillisecondsSinceEpoch(1700000000000),
    });
  });

  test('a session nothing runs for is told that, and shown the same card', () {
    final cards = board([card('a', '진행 중')]);
    final waiting = nextCardText(cards, mine).split('\n');
    final resting = nextCardText(cards, mine, atRest: true).split('\n');
    expect(waiting[1], contains('돌고 있는 것이 시험뿐입니다'));
    expect(resting[1], contains('돌고 있는 일이 없습니다'));
    expect([resting.first, ...resting.skip(2)],
        [waiting.first, ...waiting.skip(2)]);
  });

  test('a card the user spoke last on goes first, wherever it stands', () {
    final lines = [
      card('making', '진행 중'),
      card('spoken', '검증'),
      jsonEncode({
        'id': 'spoken',
        'said': '이건 아직 이상해',
        'ts': at(12),
      }),
    ];
    final spoke = board(lines).singleWhere((c) => c.id == 'spoken');
    expect(userSpokeLast(spoke), isTrue, reason: '⛔premise');
    expect(shownOf(lines), 'spoken');
    expect(nextCardText(board(lines), mine), contains('유저가 마지막에 말함'));
  });

  test('⛔never another 담당\'s, one that waits on somebody, or one that '
      'ended', () {
    expect(
      shownOf([
        card('theirs', '진행 중', owner: '공통'),
        card('verify', '검증'),
        card('queued', '순서 대기'),
        card('later', '나중에'),
        card('ended', '완료'),
        card('asked', '진행 중'),
        jsonEncode({
          'kind': 'decision',
          'id': 'asked-Q1',
          'of': 'asked',
          'at': '질문',
          'title': '어느 쪽?',
          'options': [
            {'key': 'a', 'label': '가'},
            {'key': 'b', 'label': '나'},
          ],
          'ts': at(11),
        }),
      ]),
      '',
    );
  });

  test('⛔never one that ended with the user\'s word, one put into another, or '
      'what is no work', () {
    final cards = board([
      card('into', '검증'),
      card('ended', '완료'),
      jsonEncode({
        'id': 'ended',
        'said': '됐어',
        'ts': at(12),
      }),
      // A question stands inside the card it was asked of, whatever column
      // it says: that card is the one to show.
      jsonEncode({
        'kind': 'decision',
        'id': 'into-Q1',
        'of': 'into',
        'at': '진행 중',
        'owner': mine,
        'title': '어느 쪽?',
        'ts': at(11),
      }),
      card('a-law', '진행 중', kind: 'law'),
    ]);
    BoardCard of(String id) => cards.singleWhere((c) => c.id == id);
    expect(userSpokeLast(of('ended')), isTrue, reason: '⛔premise');
    expect(hasEnded(statusOf(of('ended'))), isTrue, reason: '⛔premise');
    expect(of('into-Q1').foldedInto, 'into', reason: '⛔premise');
    expect(statusOf(of('into-Q1')), BoardStatus.doing, reason: '⛔premise');
    expect(nextCardText(cards, mine), '');
  });

  test('the control tower is shown none, nor a session with no name', () {
    final cards = board([
      card('tower', '진행 중', owner: '관제'),
      card('nobody', '진행 중', owner: ''),
    ]);
    expect(nextCardText(cards, '관제'), '');
    expect(nextCardText(cards, ' '), '');
  });

  test('the id is the first line, and the words name the card, its place and '
      'what else is work', () {
    final lines = nextCardText(board([card('one', '할 일')]), mine).split('\n');
    expect(lines.first, 'one');
    final words = lines.skip(1).join('\n');
    expect(words, contains('「카드 one」'));
    expect(words, contains('one · 할 일'));
    expect(words, contains('레인을 옮기기 · 빨강 고치기 · 재현 · 읽기도'));
    expect(words, contains('까닭을 한 줄 적고 쉬면'));
  });

  test('the server answers it, leaving out what the session was shown, and '
      'writes nothing', () async {
    board([card('first', '진행 중', hour: 19), card('second', '할 일')]);
    boardIs(
      records: records.path,
      gh: '${dir.path}/no-gh-here',
      gitRoot: dir.path,
      door: const LoopbackDoor(),
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    unawaited(answerAll(server));
    final before = records.readAsStringSync();
    Future<String> asked(String shown, {String rest = ''}) async {
      final client = HttpClient();
      addTearDown(client.close);
      final request = await client.getUrl(
        Uri.parse('http://127.0.0.1:${server.port}/next-card').replace(
          queryParameters: {'to': mine, 'shown': shown, 'rest': rest},
        ),
      );
      final answer = await request.close();
      expect(answer.statusCode, HttpStatus.ok);
      return utf8.decoder.bind(answer).join();
    }

    expect((await asked('')).split('\n').first, 'first');
    expect((await asked('zero,first,')).split('\n').first, 'second');
    expect(await asked('first,second'), '');
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    expect(await asked('first@$now,second@$now,'), '');
    expect(
      (await asked('first@${now - 5 * 3600},second@$now,')).split('\n').first,
      'first',
    );
    expect(await asked('', rest: '1'), contains('돌고 있는 일이 없습니다'));
    expect(await asked(''), isNot(contains('돌고 있는 일이 없습니다')));
    expect(records.readAsStringSync(), before);
  });
}
