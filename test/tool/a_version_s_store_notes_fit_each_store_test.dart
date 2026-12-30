import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/whats_new_text.dart'
    show isPictureLine, kChangedByFeedbackHeadings;

import '../../tool/store_notes.dart';
import '../helpers/project_scratch_folder.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit):
/// the round hands each store a version's notes in the app's languages, read
/// off its what's new. Card play-shows-no-whats-new (🗣️유저 12-25 「큰 것만
/// 적고 나머지는 링크로」): five to seven items chosen by hand, and the way to
/// the rest (tool/store_notes.dart says how).
void main() {
  /// A what's new of nine items in Korean, and in English item for item.
  const korean = '''
## 이번 버전에서 바뀐 것

## 새 기능

- **화면 속 자판** — 자판 그림이 섭니다.
- **미디어의 폴더** — 파일을 폴더에 넣습니다.
- **셋째** — 셋.

## 버그 수정

- 컷을 지운 뒤 저장하면 바뀐 것만 씁니다. 더 많이 쓰던 것을 고쳤습니다.
- **다섯째** — 다섯.
- Windows 에서 단축키가 듣습니다. 듣지 않던 것을 고쳤습니다.
- iPad 에서 곡선이 둥급니다. 곧던 것을 고쳤습니다.
- 일부 Galaxy 에서 앱이 열립니다. 꺼지던 것을 고쳤습니다.
- **아홉째** — 아홉.
''';
  const english = '''
## What's new in this version

## New

- **A keyboard in the window** — A drawing of a keyboard now stands.
- **Folders in the media pool** — The files can be put in folders.
- **Third** — Three.

## Fixed

- Saving after deleting a cut now writes only what changed. It wrote more.
- **Fifth** — Five.
- On Windows, shortcuts answer. They did not.
- On iPad, a curve is round. It was straight.
- On some Galaxy tablets, the app opens. It closed.
- **Ninth** — Nine.
''';
  const everywhere = [
    '화면 속 자판',
    '미디어의 폴더',
    '셋째',
    '컷을 지운 뒤 저장하면 바뀐 것만 씁니다.',
    '다섯째',
  ];
  StoreNotes made(
    List<String> chosen, {
    String ko = korean,
    String en = english,
  }) => notesOf(chosen, whatsNews: {'ko': ko, 'en': en}, number: '1120');
  Matcher refusedFor(Object why) =>
      throwsA(isA<NotesRefused>().having((it) => it.why, 'why', why));

  test("the sections are what's new's heads after its title, each item its "
      'bold head or its first sentence', () {
    final sections = notesSections('''
## What's new in this version

## New

- **A keyboard in the window** — A drawing of a keyboard now stands.

## Fixed

- Saving after deleting a cut now writes only what changed. It wrote more.
- `Undo` on a **band** no longer moves it。Second sentence.
''');
    expect([for (final s in sections) s.head], ['New', 'Fixed']);
    expect(sections.first.items, ['A keyboard in the window']);
    expect(sections.last.items, [
      'Saving after deleting a cut now writes only what changed.',
      'Undo on a band no longer moves it。',
    ]);
  });

  test('⛔a number still to come stops the notes, chosen or not, in whichever '
      'language it is', () {
    const toCome = "en's what's new has 2 numbers still to come";
    expect(
      () => made(
        everywhere,
        en: english.replaceFirst('— Nine.', '— ○ → ○ms.'),
      ),
      refusedFor(toCome),
    );
    expect(() => made(everywhere), returnsNormally);
  });

  test('what is chosen is a head a line, under words that open on #', () {
    expect(
      chosenHeads('# how to\r\n\r\n셋째\r\n  # indented\r\n아홉째 \r\n'),
      ['셋째', '아홉째'],
    );
    expect(chosenHeads('# none yet\n\n'), isEmpty);
  });

  test('the notes are the chosen heads in the order they were chosen, and '
      'the way to that build on the updates page', () {
    final notes = made([everywhere[3], ...everywhere.take(3), everywhere[4]]);
    expect(
      notes['ko']![WhatsNewPlatform.apple],
      '• 컷을 지운 뒤 저장하면 바뀐 것만 씁니다.\n'
      '• 화면 속 자판\n'
      '• 미디어의 폴더\n'
      '• 셋째\n'
      '• 다섯째\n'
      '\n'
      '바뀐 점 전체: https://myoun99.github.io/anicel-site/updates.html'
      '?lang=ko#build-1120',
    );
    expect(
      notes['en']![WhatsNewPlatform.apple],
      '• Saving after deleting a cut now writes only what changed.\n'
      '• A keyboard in the window\n'
      '• Folders in the media pool\n'
      '• Third\n'
      '• Fifth\n'
      '\n'
      'All changes: https://myoun99.github.io/anicel-site/updates.html'
      '?lang=en#build-1120',
    );
  });

  test("a platform's own big thing is told on it alone, beside the ones all "
      'are told', () {
    final notes = made([
      ...everywhere,
      'Windows 에서 단축키가 듣습니다.',
      'iPad 에서 곡선이 둥급니다.',
      '일부 Galaxy 에서 앱이 열립니다.',
    ])['en']!;
    List<String> last(WhatsNewPlatform platform) => [
      for (final line in notes[platform]!.split('\n').skip(5))
        if (line.startsWith('• ')) line,
    ];
    expect(last(WhatsNewPlatform.windows), ['• On Windows, shortcuts answer.']);
    expect(last(WhatsNewPlatform.apple), ['• On iPad, a curve is round.']);
    expect(last(WhatsNewPlatform.android), [
      '• On some Galaxy tablets, the app opens.',
    ]);
  });

  test('five to seven are told on every platform, or none are made', () {
    expect(
      () => made(everywhere.take(4).toList()),
      refusedFor(
        allOf(
          contains('4 of the chosen are told on apple'),
          contains('4 of the chosen are told on windows'),
          contains('4 of the chosen are told on android'),
        ),
      ),
    );
    // Enough where the fifth is of that platform, short on the others.
    expect(
      () => made([...everywhere.take(4), 'iPad 에서 곡선이 둥급니다.']),
      refusedFor(
        allOf(
          isNot(contains('apple')),
          contains('4 of the chosen are told on windows'),
          contains('4 of the chosen are told on android'),
        ),
      ),
    );
    const more = '$korean- **열째** — 열.\n- **열한째** — 열하나.\n';
    const moreToo = '$english- **Tenth** — Ten.\n- **Eleventh** — Eleven.\n';
    expect(
      made([...everywhere, '아홉째', '열째'], ko: more, en: moreToo),
      hasLength(2),
    );
    expect(
      () => made([...everywhere, '아홉째', '열째', '열한째'], ko: more, en: moreToo),
      refusedFor(contains('8 of the chosen are told on apple')),
    );
  });

  test("a head the what's new does not say, says of two items or was given "
      'twice is refused by its words', () {
    expect(
      () => made([...everywhere, '스물째']),
      refusedFor(contains("0 items of the what's new have the head: 스물째")),
    );
    expect(
      () => made([...everywhere, '아홉째'], ko: '$korean- **아홉째** — 또.\n'),
      refusedFor(contains("2 items of the what's new have the head: 아홉째")),
    );
    expect(
      () => made([...everywhere, everywhere.first]),
      refusedFor('chosen twice: 화면 속 자판'),
    );
  });

  test('a language that does not stand item for item with the one the items '
      'are named in is refused', () {
    expect(
      () => made(everywhere, en: english.replaceFirst('- **Third**', '**Third**')),
      refusedFor("en's what's new holds 2 · 6 items, ko's 3 · 6"),
    );
  });

  test("a store's notes past Google Play's 500 characters are refused, "
      'language by language, and never cut', () {
    // Five heads and the last line, at the limit and one past it.
    String longer(int by) => english.replaceFirst('**Third**', '**${'x' * by}**');
    final room =
        500 - made(everywhere)['en']![WhatsNewPlatform.android]!.length;
    final full = 'Third'.length + room;
    expect(
      made(everywhere, en: longer(full))['en']![WhatsNewPlatform.android],
      hasLength(500),
    );
    expect(
      () => made(everywhere, en: longer(full + 1)),
      refusedFor(
        allOf(
          contains('en on android takes 501 characters of the 500'),
          contains('en on apple takes 501 characters of the 500'),
          isNot(contains('ko on')),
        ),
      ),
    );
  });

  test("a listing's code is asked for the app's language: Partner Center's "
      "and Google Play's", () {
    const codes = {
      'en-us': 'en',
      'en-GB': 'en',
      'ja-jp': 'ja',
      'ja-JP': 'ja',
      'ko-KR': 'ko',
      'fr-FR': 'fr',
      'fr-CA': 'fr',
      'zh-hans-cn': 'zhHans',
      'zh-CN': 'zhHans',
      'zh-hant-tw': 'zhHant',
      'zh-TW': 'zhHant',
      'zh-HK': 'zhHant',
      'de-DE': null,
      'fil': null,
      'jam': null,
    };
    for (final MapEntry(key: code, value: language) in codes.entries) {
      expect(languageOfListing(code), language, reason: code);
    }
  });

  test('they run where no package has been got: the submitting workflow '
      'has none', () {
    List<String?> importsOf(String path) => [
      for (final line in RegExp(
        "^(?:import|export) '(.+?)'",
        multiLine: true,
      ).allMatches(File(path).readAsStringSync()))
        line[1],
    ];
    const rule = '../lib/src/services/whats_new_text.dart';
    expect(importsOf('tool/store_notes.dart'), ['dart:io', rule, rule]);
    for (final path in [
      'tool/ms_store_submission.dart',
      'tool/play_release.dart',
    ]) {
      expect(importsOf(path), [
        'dart:convert',
        'dart:io',
        'store_notes.dart',
      ], reason: path);
    }
    expect(importsOf('lib/src/services/whats_new_text.dart'), isEmpty);
  });

  test('every language leaves the same items out for a platform: a head '
      'that says one by chance parts from the others', () {
    const languages = {
      'ja': 'assets/launch/ja/whats_new.md',
      'ko': 'assets/launch/ko/whats_new.md',
      'en': 'assets/launch/en/whats_new.md',
      'fr': 'assets/launch/fr/whats_new.md',
      'zhHans': 'assets/launch/zhHans/whats_new.md',
      'zhHant': 'assets/launch/zhHant/whats_new.md',
    };
    for (final platform in WhatsNewPlatform.values) {
      final told = {
        for (final MapEntry(key: language, value: path) in languages.entries)
          language: [
            for (final section in notesSections(File(path).readAsStringSync()))
              [for (final item in section.items) platform.tells(item)],
          ],
      };
      for (final language in languages.keys) {
        expect(
          told[language],
          told['ja'],
          reason: '$language, ${platform.name}',
        );
      }
    }
  });

  // 🗣️유저 2026-12-19 (whats-new-opens-on-what-feedback-changed): 「맨 위에
  // 유저 피드백 항목만들어서」.
  test("what people's feedback changed is the first thing told, in every "
      'language or in none', () {
    const feedback = {
      'assets/launch/ja/whats_new.md': 'お寄せいただいたご意見で変わったこと',
      'assets/launch/ko/whats_new.md': '보내 주신 의견으로 바뀐 것',
      'assets/launch/en/whats_new.md': 'Changed thanks to your feedback',
      'assets/launch/fr/whats_new.md': 'Changé grâce à vos retours',
      'assets/launch/zhHans/whats_new.md': '根据大家的反馈作出的改变',
      'assets/launch/zhHant/whats_new.md': '根據大家的意見作出的改變',
    };
    expect(
      kChangedByFeedbackHeadings,
      feedback.values.toSet(),
      reason: 'the launch window finds the section by these',
    );
    final places = {
      for (final MapEntry(key: path, value: head) in feedback.entries)
        path: [
          for (final section in notesSections(File(path).readAsStringSync()))
            section.head,
        ].indexOf(head),
    };
    expect(places.values.toSet(), anyOf({0}, {-1}), reason: '$places');
  });

  // 🗣️유저 2026-12-20 (the-news-shows-pictures-and-a-draft-the-user-
  // publishes): 「최대한 그림자료로도 보여주고싶거든?」.
  test('every language shows the same pictures under the same items', () {
    Map<int, List<String>> picturesOf(String language) {
      final pictures = <int, List<String>>{};
      var item = 0;
      for (final line in File(
        'assets/launch/$language/whats_new.md',
      ).readAsLinesSync()) {
        if (line.startsWith('- ')) {
          item += 1;
        } else if (isPictureLine(line)) {
          (pictures[item] ??= []).add(line.split('](').last);
        }
      }
      return pictures;
    }

    final languages = kStoreLanguages.keys.toList();
    for (final language in languages.skip(1)) {
      expect(
        picturesOf(language),
        picturesOf(languages.first),
        reason: language,
      );
    }
  });

  test("this version's own: chosen from its what's new, they fit every "
      'store and name no other platform — or none is chosen yet', () {
    final launch = Directory('assets/launch').listSync();
    expect(
      kStoreLanguages.keys.toSet(),
      {
        for (final dir in launch.whereType<Directory>())
          dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      },
      reason: 'a language of the app no store is told, or the reverse',
    );
    // Read here by its own path: what a news lane changes picks this file.
    final chosen = chosenHeads(
      File('assets/launch/store_highlights.txt').readAsStringSync(),
    );
    final notes = notesOfThisVersion('1120');
    if (chosen.isEmpty) {
      expect(notes, isNull);
      return;
    }
    expect(notes!.keys, kStoreLanguages.keys);
    // ⚖️The stores' number, written out rather than read off the tool's
    // constant (검증/메인PC 12-16: 1500 → 15000 stayed green): Google Play's
    // release notes take 500 characters, the App Store and Partner Center
    // more.
    // App Review Guidelines 2.3.10 bars another mobile platform or store
    // from the App Store's; a store's own readers have no use for either.
    // ↩️Till the mutants of 2026-12-19 the App Store's alone was read, and
    // Microsoft's drawn as Apple's stayed green.
    const apple = ['iPhone', 'iPad', 'iOS', 'Mac', 'macOS', 'App Store'];
    const android = ['Android', 'Galaxy', 'Google Play'];
    const windows = ['Windows', 'Microsoft'];
    const others = {
      WhatsNewPlatform.apple: [...android, ...windows, 'Linux'],
      WhatsNewPlatform.windows: [...android, ...apple, 'Linux'],
      WhatsNewPlatform.android: [...apple, ...windows, 'Linux'],
    };
    for (final MapEntry(key: language, value: told) in notes.entries) {
      expect(told.keys.toSet(), others.keys.toSet());
      for (final MapEntry(key: platform, value: text) in told.entries) {
        final reason = '$language, ${platform.name}: $text';
        expect(text.length, lessThanOrEqualTo(500), reason: reason);
        expect(text, isNot(contains('**')), reason: reason);
        expect(
          '• '.allMatches(text).length,
          allOf(greaterThanOrEqualTo(5), lessThanOrEqualTo(7)),
          reason: reason,
        );
        for (final other in others[platform]!) {
          expect(
            text,
            isNot(matches(RegExp('(?<![A-Za-z])$other(?![A-Za-z])'))),
            reason: reason,
          );
        }
      }
    }
  });

  /// Notes that are only told apart, in every language and on every platform.
  final sample = {
    for (final language in kStoreLanguages.keys)
      language: {
        for (final platform in [
          WhatsNewPlatform.apple,
          WhatsNewPlatform.windows,
          WhatsNewPlatform.android,
        ])
          platform: '$language on ${platform.name}',
      },
  };

  // fastlane's deliver reads every folder of the one it is handed as a
  // language: it stops at one that is none ("Unsupported directory name(s)")
  // and adds to the version one the listing lacks, with no description
  // (deliver/loader.rb · upload_metadata.rb, read 2026-12-23).
  test("each store's folder holds its own, and the App Store's the languages "
      'its listing has and nothing else', () {
    final out = Directory.systemTemp.createTempSync('store-notes');
    deleteAfterSessionEnds(out);
    writeStoreNotes(out.path, sample);
    List<String> inside(String folder) => [
      for (final entry in Directory('${out.path}/$folder').listSync())
        entry.uri.pathSegments.where((s) => s.isNotEmpty).last,
    ]..sort();
    String said(String path) => File('${out.path}/$path').readAsStringSync();
    expect(inside('.'), ['app-store', 'google-play', 'microsoft']);
    for (final (store, platform) in [
      ('microsoft', 'windows'),
      ('google-play', 'android'),
    ]) {
      expect(notesIn('${out.path}/$store'), {
        for (final language in ['ja', 'ko', 'en', 'fr', 'zhHans', 'zhHant'])
          language: '$language on $platform',
      });
      expect(inside(store), hasLength(6));
    }
    // The listing as it was submitted for 1.0.0 (rel/app-store/listing).
    const listed = {
      'en-US': 'en',
      'fr-FR': 'fr',
      'ja': 'ja',
      'ko': 'ko',
      'zh-Hans': 'zhHans',
    };
    expect(inside('app-store'), ['ios', 'mac']);
    for (final platform in kAppStorePlatforms) {
      expect(inside('app-store/$platform'), listed.keys);
      for (final MapEntry(key: locale, value: language) in listed.entries) {
        // ⚖️The Korean one of the iPhone and iPad app alone is put right
        // (유저 2026-12-24; the Mac's was clean): a field sent goes over what
        // the user wrote in App Store Connect.
        expect(inside('app-store/$platform/$locale'), [
          if (platform == 'ios' && locale == 'ko') ...[
            'description.txt',
            'keywords.txt',
          ],
          'release_notes.txt',
        ]);
        expect(
          said('app-store/$platform/$locale/release_notes.txt'),
          '$language on apple',
        );
      }
    }
  });

  // 유저 2026-12-24, of the Korean listing in the store: 「앱 설명 맨 끝에
  // 등록용 메모인 [키워드] (100자 이내…)와 키워드 목록, [지원 URL]이 그대로
  // 노출돼 있어」.
  test('a listing field sent holds that field and none of the notes it is '
      'pasted from', () {
    final out = Directory.systemTemp.createTempSync('store-notes');
    deleteAfterSessionEnds(out);
    writeStoreNotes(out.path, sample);
    String sent(String field) =>
        File('${out.path}/app-store/ios/ko/$field.txt').readAsStringSync();
    final description = sent('description');
    expect(
      description,
      startsWith('2D 애니메이션 제작, 콘티부터 작화·촬영까지 파일 하나로.\n'),
    );
    expect(description, endsWith('처음에는 꺼져 있습니다.'));
    expect(
      description,
      contains('「파일」 앱의 Anicel 폴더나 iCloud Drive'),
      reason: "the iPhone and iPad app's own, not the Mac's",
    );
    expect(description, isNot(contains('[')));
    expect(description, isNot(contains('http')));
    expect(description.length, lessThanOrEqualTo(4000));
    final keywords = sent('keywords');
    expect(keywords, isNot(contains(RegExp(r'[\s\[(]'))));
    expect(keywords.split(','), hasLength(greaterThan(5)));
    expect(keywords.length, lessThanOrEqualTo(100));
  });
}
