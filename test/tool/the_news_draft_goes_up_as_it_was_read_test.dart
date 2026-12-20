import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_door.dart';
import '../../tool/board_news.dart';
import '../../tool/board_server.dart';
import '../helpers/real_sockets.dart';
import '../helpers/temp_dir.dart';

/// WHAT GOES UP IS WHAT THE USER READ (유저 2026-12-20, card
/// the-news-shows-pictures-and-a-draft-the-user-publishes: 「그상태에서
/// 게시만 누르면 그대로 올라가는느낌」) — tool/board_news.dart.
void main() {
  talkOverRealSockets();

  late Directory dir;
  late HttpServer server;
  late File records;
  late Directory site;
  final client = HttpClient();

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('board-news');
    records = File('${dir.path}/board/board.jsonl')
      ..createSync(recursive: true);
    site = Directory('${dir.path}/site')..createSync();
    for (final name in kNewsSiteFiles) {
      File('${site.path}/$name').writeAsStringSync('/* the site: $name */');
    }
    File('${site.path}/secret.js').writeAsStringSync('not the board\'s');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(answerAll(server));
  });

  tearDownAll(() async {
    client.close(force: true);
    await server.close(force: true);
    deleteTempQuietly(dir);
  });

  setUp(() {
    deleteTempQuietly(newsDirOf(records));
    records.writeAsStringSync('${jsonEncode({
      'kind': 'item',
      'id': 'whats-new-for-1-0-1',
      'title': 'the news',
      'at': '진행 중',
      'ts': '2026-12-20T08:00:00.000000',
    })}\n');
    boardIs(
      records: records.path,
      gh: '${dir.path}/no-gh-here',
      gitRoot: dir.path,
      door: const LoopbackDoor(),
    );
  });

  /// A folder as a lane's `assets/launch` is: every language's text, and
  /// under [pictures] the bytes each language's own picture has.
  Directory texts(String says, {Map<String, List<int>> pictures = const {}}) {
    final from = dir.createTempSync('news-from');
    for (final language in kNewsLanguages) {
      final lines = [
        '## $language',
        '',
        '- $says',
        for (final name in pictures.keys) '  ![it]($name)',
      ];
      File('${from.path}/$language/whats_new.md')
        ..createSync(recursive: true)
        ..writeAsStringSync('${lines.join('\n')}\n');
      for (final MapEntry(key: name, value: bytes) in pictures.entries) {
        File('${from.path}/$language/$name').writeAsBytesSync(bytes);
      }
    }
    return from;
  }

  String put(String says, {int second = 0, Map<String, List<int>>? pictures}) {
    final made = putNewsDraft(
      records,
      '1.0.1',
      [texts(says, pictures: pictures ?? const {})],
      DateTime(2026, 12, 20, 8, 15, second),
    );
    expect(made.refusal, isNull);
    return made.folder.split('/').last;
  }

  Future<({int status, String body})> get(String path) async {
    final asked = await client.openUrl(
      'GET',
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    final answer = await asked.close();
    return (
      status: answer.statusCode,
      body: await answer.transform(utf8.decoder).join(),
    );
  }

  Future<int> post(String path, Map<String, Object?> body) async {
    final asked = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    asked
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    final answer = await asked.close();
    await answer.drain<void>();
    return answer.statusCode;
  }

  Map<String, dynamic> lastLine() =>
      jsonDecode(records.readAsLinesSync().last) as Map<String, dynamic>;

  test('🎯the press publishes the draft that was on the screen, not the one '
      'put there since', () async {
    final read = put('the first words');
    final later = put('other words', second: 30);

    expect(
      await post('/news/publish', {'version': '1.0.1', 'draft': read}),
      HttpStatus.ok,
    );

    expect(newsVersions(newsDirOf(records)), [
      (version: '1.0.1', draft: later, published: read),
    ]);
    final text = await get('/news/draft/1.0.1/$read/ko/whats_new.md');
    expect(text.body, contains('the first words'));
    expect(lastLine(), containsPair('id', 'whats-new-for-1-0-1'));
    expect(lastLine(), containsPair('at', '유저'));
    expect(lastLine()['note'], contains(read));
  });

  test('a press for a draft that is not there publishes nothing and writes '
      'nothing', () async {
    put('words');
    final before = records.readAsStringSync();
    for (final body in [
      {'version': '1.0.1', 'draft': '20200101-000000'},
      {'version': '1.0.1', 'draft': '../../board'},
      {'version': '../news', 'draft': '20261220-081500'},
      {'version': '9.9.9', 'draft': '20261220-081500'},
    ]) {
      expect(await post('/news/publish', body), HttpStatus.badRequest);
      expect(
        await post('/news/words', {...body, 'words': 'x', 'language': 'ko'}),
        HttpStatus.badRequest,
      );
    }
    expect(records.readAsStringSync(), before);
    expect(newsVersions(newsDirOf(records)).single.published, isNull);
  });

  test("the user's words land on the version's card as they were typed, with "
      'what they were reading', () async {
    final draft = put('words');
    expect(
      await post('/news/words', {
        'version': '1.0.1',
        'draft': draft,
        'words': '  「개선」을 위로  ',
        'language': 'ja',
      }),
      HttpStatus.ok,
    );
    expect(lastLine()['said'], '「개선」을 위로');
    expect(lastLine()['at'], '유저');
    expect(lastLine()['note'], allOf(contains(draft), contains('ja')));

    final before = records.readAsStringSync();
    expect(
      await post('/news/words', {
        'version': '1.0.1',
        'draft': draft,
        'words': '   ',
        'language': 'ja',
      }),
      HttpStatus.badRequest,
    );
    expect(records.readAsStringSync(), before);
  });

  test("the page is drawn with the site's own files, read where the site is, "
      'and nothing else of it is handed out', () async {
    final draft = put('words', pictures: {
      'a-tab.png': [1, 2, 3],
    });
    expect((await get('/news/site/launch.js')).status, HttpStatus.notFound);

    File('${newsDirOf(records).path}/.site').writeAsStringSync(
      '${site.path}\n',
    );
    final page = await get('/news');
    for (final name in kNewsSiteFiles) {
      expect(page.body, contains('/news/site/$name'));
      expect(
        (await get('/news/site/$name')).body,
        '/* the site: $name */',
      );
    }
    for (final out in [
      '/news/site/secret.js',
      '/news/site/..%2Fsecret.js',
      '/news/.site',
      '/news/draft/1.0.1/$draft/ko/..%2F..%2F..%2F.site',
      '/news/draft/1.0.1/$draft/de/whats_new.md',
      '/news/draft/1.0.1/published/ko/whats_new.md',
    ]) {
      expect((await get(out)).status, HttpStatus.notFound, reason: out);
    }
    expect(
      (await get('/news/draft/1.0.1/$draft/fr/a-tab.png')).status,
      HttpStatus.ok,
    );

    // A client folds `..` away before it asks; one that does not is asked
    // here, with a file standing where it would climb to.
    final news = newsDirOf(records);
    File('${news.path}/1.0.1/whats_new.md').writeAsStringSync('beside');
    expect(
      newsFileOf(news, '/news/draft/1.0.1/$draft/../whats_new.md'),
      isNull,
    );
  });

  test('a board with no draft has the page all the same', () async {
    final page = await get('/news');
    expect(page.status, HttpStatus.ok);
    expect(page.body, contains('초안이 없습니다'));
  });

  group('a draft is whole or it is not put there', () {
    ({String? refusal, String folder}) tryPut(
      List<Directory> from, {
      String version = '1.0.1',
    }) => putNewsDraft(records, version, from, DateTime(2026, 12, 20, 9));

    tearDown(() => expect(newsVersions(newsDirOf(records)), isEmpty));

    test('without a language', () {
      final from = texts('words');
      File('${from.path}/fr/whats_new.md').deleteSync();
      expect(tryPut([from]).refusal, contains('fr/whats_new.md'));
    });

    test('without a picture one language names', () {
      final from = texts('words', pictures: {
        'a-tab.png': [1],
      });
      File('${from.path}/zhHans/a-tab.png').deleteSync();
      expect(tryPut([from]).refusal, contains('zhHans/a-tab.png'));
    });

    test('with a picture that is not a name', () {
      final from = texts('words', pictures: {
        'a-tab.png': [1],
      });
      File('${from.path}/en/whats_new.md').writeAsStringSync(
        '- words\n  ![it](../a-tab.png)\n',
      );
      expect(tryPut([from]).refusal, contains('../a-tab.png'));
    });

    test('for a version no card tells of, or none at all', () {
      expect(
        tryPut([texts('words')], version: '1.0.2').refusal,
        contains('whats-new-for-1-0-2'),
      );
      expect(tryPut([texts('words')], version: 'next').refusal, isNotNull);
    });
  });

  test("a later folder's file stands for the earlier's — the pictures of one "
      'place, the words of another', () {
    final made = putNewsDraft(
      records,
      '1.0.1',
      [
        texts('old words', pictures: {
          'a-tab.png': [1],
        }),
        texts('new words', pictures: {
          'a-tab.png': [2, 2],
        }),
      ],
      DateTime(2026, 12, 20, 10),
    );
    expect(
      File('${made.folder}/ko/whats_new.md').readAsStringSync(),
      contains('new words'),
    );
    expect(File('${made.folder}/ko/a-tab.png').readAsBytesSync(), [2, 2]);
  });

  test('versions stand newest first, by number and not by letter', () {
    for (final version in ['1.0.9', '1.0.10', '1.0.2']) {
      Directory('${newsDirOf(records).path}/$version/20261220-081500')
          .createSync(recursive: true);
    }
    expect(
      [for (final v in newsVersions(newsDirOf(records))) v.version],
      ['1.0.10', '1.0.9', '1.0.2'],
    );
  });
}
