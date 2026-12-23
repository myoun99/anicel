import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_news.dart';
import '../helpers/temp_dir.dart';

/// A DRAFT OF THE NEWS IS ONE WHOLE THING OF ONE MOMENT: the site's
/// 「출시 예정」 is filled from it by its number — tool/board_news.dart.
void main() {
  late Directory dir;
  late File records;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('board-news');
    records = File('${dir.path}/board/board.jsonl')
      ..createSync(recursive: true)
      ..writeAsStringSync('${jsonEncode({
        'kind': 'item',
        'id': 'whats-new-for-1-0-1',
        'title': 'the news',
        'at': '진행 중',
        'ts': '2026-12-20T08:00:00.000000',
      })}\n');
  });

  tearDown(() => deleteTempQuietly(dir));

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

  ({String? refusal, String folder}) put(
    List<Directory> from, {
    String version = '1.0.1',
    int second = 0,
  }) => putNewsDraft(
    records,
    version,
    from,
    DateTime(2026, 12, 20, 8, 15, second),
  );

  List<String> draftsThere() {
    final news = newsDirOf(records);
    if (!news.existsSync()) return const [];
    return [
      for (final version in news.listSync().whereType<Directory>())
        for (final draft in version.listSync())
          draft.path.replaceAll('\\', '/').split('/news/').last,
    ]..sort();
  }

  // ↩️Five were named the day the app had a sixth (2026-12-23): its news
  // would have been left out of the draft with nothing said.
  test('a draft asks for every language the app tells its news in', () {
    expect(kNewsLanguages.toSet(), {
      for (final dir in Directory('assets/launch').listSync())
        if (dir is Directory)
          dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
    });
  });

  test('each draft is a folder of its own, named by its moment — one put '
      'there before is not written over', () {
    final first = put([texts('the first words')]);
    final later = put([texts('other words')], second: 30);

    expect([first.refusal, later.refusal], [null, null]);
    expect(draftsThere(), ['1.0.1/20261220-081500', '1.0.1/20261220-081530']);
    expect(
      File('${first.folder}/ko/whats_new.md').readAsStringSync(),
      contains('the first words'),
    );

    expect(put([texts('third words')]).refusal, contains('20261220-081500'));
    expect(
      File('${first.folder}/ko/whats_new.md').readAsStringSync(),
      contains('the first words'),
    );
  });

  test("a later folder's file stands for the earlier's — the pictures of one "
      'place, the words of another', () {
    final made = put([
      texts('old words', pictures: {
        'a-tab.png': [1],
      }),
      texts('new words', pictures: {
        'a-tab.png': [2, 2],
      }),
    ]);
    expect(
      File('${made.folder}/ko/whats_new.md').readAsStringSync(),
      contains('new words'),
    );
    expect(File('${made.folder}/ko/a-tab.png').readAsBytesSync(), [2, 2]);
  });

  test('a film comes with what it shows till it is played', () {
    final from = texts('words', pictures: {
      'film.mp4': [1, 2, 3],
    });
    // No line names the still: it goes by the film's name.
    for (final language in kNewsLanguages) {
      File('${from.path}/$language/film.webp').writeAsBytesSync([9]);
    }
    final made = put([from]);
    expect(made.refusal, isNull);
    for (final language in kNewsLanguages) {
      final there = '${made.folder}/$language';
      expect(File('$there/film.mp4').readAsBytesSync(), [1, 2, 3]);
      expect(File('$there/film.webp').readAsBytesSync(), [9]);
    }
  });

  group('a draft is whole or it is not put there', () {
    tearDown(() => expect(draftsThere(), isEmpty));

    test('without a language', () {
      final from = texts('words');
      File('${from.path}/fr/whats_new.md').deleteSync();
      expect(put([from]).refusal, contains('fr/whats_new.md'));
    });

    test('without a picture one language names', () {
      final from = texts('words', pictures: {
        'a-tab.png': [1],
      });
      File('${from.path}/zhHans/a-tab.png').deleteSync();
      expect(put([from]).refusal, contains('zhHans/a-tab.png'));
    });

    test('with a film and not what it shows till it is played', () {
      final from = texts('words', pictures: {
        'film.mp4': [1],
      });
      expect(put([from]).refusal, contains('ko/film.webp'));
    });

    test('with a picture that is not a name', () {
      final from = texts('words', pictures: {
        'a-tab.png': [1],
      });
      File('${from.path}/en/whats_new.md').writeAsStringSync(
        '- words\n  ![it](../a-tab.png)\n',
      );
      expect(
        put([from]).refusal,
        contains('그림 이름이 아닙니다: ../a-tab.png'),
      );
    });

    test('for a version no card tells of, or none at all', () {
      expect(
        put([texts('words')], version: '1.0.2').refusal,
        contains('whats-new-for-1-0-2'),
      );
      expect(put([texts('words')], version: 'next').refusal, isNotNull);
    });
  });
}
