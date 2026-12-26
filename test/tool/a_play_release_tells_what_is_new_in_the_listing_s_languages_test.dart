import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/play_release.dart' as play show main;
import '../../tool/play_release.dart' show playRelease;
import '../helpers/project_scratch_folder.dart';

/// Card play-shows-no-whats-new (🗣️유저 2026-12-25): Google Play was handed
/// a bundle and no word of what is new in it. The release tool/play_upload.sh
/// puts on the track, as tool/play_release.dart writes it; the order it is
/// sent in is pinned in the_play_upload_publishes_what_play_validated_test.
void main() {
  Map<String, Object?> listings(List<String> codes) => {
    'kind': 'androidpublisher#listingsListResponse',
    'listings': [
      for (final code in codes)
        {'language': code, 'title': 'Anicel', 'fullDescription': 'a "word"'},
    ],
  };
  const notes = {
    'ja': '日本語\nの "文"',
    'ko': '한국어',
    'en': 'English',
    'zhHans': '简体',
    'zhHant': '繁體',
  };

  Map<String, Object?> releaseOf(Map<String, Object?> body) =>
      (body['releases']! as List).single as Map<String, Object?>;

  test('the build goes to everyone on the track, under its number', () {
    final body = playRelease(
      listings(['ko-KR']),
      track: 'alpha',
      number: '1120',
      version: '1.0.2',
      notes: const {},
    );
    expect(body['track'], 'alpha');
    expect(releaseOf(body), {
      'name': '1120 (1.0.2)',
      'versionCodes': ['1120'],
      'status': 'completed',
      'releaseNotes': isEmpty,
    });
  });

  test("it is told in the listing's languages, by the listing's codes — one "
      'the app has no notes in is passed by', () {
    final told = releaseOf(
      playRelease(
        listings(['ko-KR', 'ja-JP', 'fr-FR', 'zh-TW', 'zh-CN', 'de-DE']),
        track: 'alpha',
        number: '1120',
        version: '1.0.2',
        notes: notes,
      ),
    )['releaseNotes'];
    expect(told, [
      {'language': 'ko-KR', 'text': '한국어'},
      {'language': 'ja-JP', 'text': '日本語\nの "文"'},
      {'language': 'zh-TW', 'text': '繁體'},
      {'language': 'zh-CN', 'text': '简体'},
    ]);
  });

  test('from the files the upload hands it, with notes and without', () {
    final work = Directory.systemTemp.createTempSync('play-release');
    deleteAfterSessionEnds(work);
    final said = File('${work.path}/listings.json')
      ..writeAsStringSync(jsonEncode(listings(['ja-JP', 'en-US'])));
    Directory('${work.path}/notes').createSync();
    File('${work.path}/notes/ja.txt').writeAsStringSync(notes['ja']!);
    final out = File('${work.path}/release.json');
    Object? toldOf(List<String> folder) {
      play.main([said.path, out.path, 'alpha', '1120', '1.0.2', ...folder]);
      final body = jsonDecode(out.readAsStringSync()) as Map<String, Object?>;
      expect(body['track'], 'alpha');
      expect(releaseOf(body)['name'], '1120 (1.0.2)');
      return releaseOf(body)['releaseNotes'];
    }

    expect(toldOf(['${work.path}/notes']), [
      {'language': 'ja-JP', 'text': notes['ja']},
    ]);
    expect(toldOf(const []), isEmpty);
  });
}
