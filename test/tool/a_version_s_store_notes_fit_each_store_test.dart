import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/services/whats_new_text.dart'
    show isPictureLine, kChangedByFeedbackHeadings;

import '../../tool/store_notes.dart';
import '../helpers/project_scratch_folder.dart';

/// Card the-round-submits-to-the-stores-itself (🗣️유저 12-14 Q7 = submit):
/// the round hands each store a version's notes in five languages, read off
/// the app's what's new and fitted to each store's limit
/// (tool/store_notes.dart says how).
void main() {
  const sample = '''
## What's new in this version

## New

- **A keyboard in the window** — A drawing of a keyboard now stands.
- **Folders in the media pool** — The files can be put in folders.

## Fixed

- Saving after deleting a cut now writes only what changed. It used to write more.
- `Undo` on a **band** no longer moves it。Second sentence.
''';

  test("the sections are what's new's heads after its title, each item its "
      'bold head or its first sentence', () {
    final sections = notesSections(sample);
    expect([for (final s in sections) s.head], ['New', 'Fixed']);
    expect(sections.first.items, [
      'A keyboard in the window',
      'Folders in the media pool',
    ]);
    expect(sections.last.items, [
      'Saving after deleting a cut now writes only what changed.',
      'Undo on a band no longer moves it。',
    ]);
  });

  test('an item head past its limit is cut with an ellipsis', () {
    final long = 'x' * (kItemHeadLimit + 20);
    final head = itemHead('**$long**');
    expect(head.length, kItemHeadLimit);
    expect(head, endsWith('…'));
  });

  test('notes that fit are every head and item, with no pointer to the '
      'updates page', () {
    final notes = storeNotes(
      sample,
      platform: WhatsNewPlatform.apple,
      limit: 4000,
      more: 'All changes',
    );
    expect(
      notes,
      'New\n'
      '• A keyboard in the window\n'
      '• Folders in the media pool\n'
      '\n'
      'Fixed\n'
      '• Saving after deleting a cut now writes only what changed.\n'
      '• Undo on a band no longer moves it。',
    );
  });

  test('notes that do not fit stop at the last item that does, and send '
      'the reader to the updates page — within the limit', () {
    final notes = storeNotes(
      sample,
      platform: WhatsNewPlatform.apple,
      limit: 120,
      more: 'All changes',
    );
    expect(notes.length, lessThanOrEqualTo(120));
    expect(notes, startsWith('New\n• A keyboard in the window\n'));
    expect(notes, endsWith('\n\nAll changes: $kUpdatesPage'));
    expect(notes, isNot(contains('Fixed')));
  });

  test("an item whose head names another platform is left out of a store's "
      'notes, and a section left with none has no head', () {
    const platforms = '''
## What's new in this version

## New

- **Open a .anicel from Windows Explorer** — From the Microsoft Store.

## Fixed

- On Android, a movie now shows. It used to show blank, as on iPad.
- On Galaxy Tab, blurs come out the same.
- On Linux, such sounds play.
- The permission text on iPhone, iPad and Mac follows the language.
- A window closes as you press outside. It did not on Android.
- Machines are no platform.
''';
    expect(
      storeNotes(
        platforms,
        platform: WhatsNewPlatform.apple,
        limit: 4000,
        more: 'All changes',
      ),
      'Fixed\n'
      '• The permission text on iPhone, iPad and Mac follows the language.\n'
      '• A window closes as you press outside.\n'
      '• Machines are no platform.',
    );
    expect(
      storeNotes(
        platforms,
        platform: WhatsNewPlatform.windows,
        limit: 4000,
        more: 'All changes',
      ),
      'New\n'
      '• Open a .anicel from Windows Explorer\n'
      '\n'
      'Fixed\n'
      '• A window closes as you press outside.\n'
      '• Machines are no platform.',
    );
  });

  test('it runs where no package has been got: the submitting workflow '
      'has none', () {
    final tool = File('tool/store_notes.dart').readAsStringSync();
    final rule = File(
      'lib/src/services/whats_new_text.dart',
    ).readAsStringSync();
    expect(
      RegExp("^(?:import|export) '(.+?)'", multiLine: true)
          .allMatches(tool)
          .map((line) => line[1]),
      [
        'dart:io',
        '../lib/src/services/whats_new_text.dart',
        '../lib/src/services/whats_new_text.dart',
      ],
    );
    expect(rule, isNot(matches(RegExp('^import ', multiLine: true))));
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

  test("what the round writes from every language's own what's new fits "
      "each store — by the stores' own numbers", () {
    final launch = Directory('assets/launch').listSync();
    expect(
      kStoreLanguages.keys.toSet(),
      {
        for (final dir in launch.whereType<Directory>())
          dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      },
      reason: 'a language of the app with no store locale, or the reverse',
    );
    // ⚖️The stores' numbers, written out rather than read off the tool's
    // constants (검증/메인PC 12-16: 1500 → 15000 stayed green, and every
    // language's notes at the App Store's limit run past Partner Center's):
    // App Store Connect's What's New takes 4000 characters, Partner
    // Center's What's new in this version 1500.
    const appStore = 4000;
    const partnerCenter = 1500;
    const paths = {
      'ja': 'assets/launch/ja/whats_new.md',
      'ko': 'assets/launch/ko/whats_new.md',
      'en': 'assets/launch/en/whats_new.md',
      'fr': 'assets/launch/fr/whats_new.md',
      'zhHans': 'assets/launch/zhHans/whats_new.md',
      'zhHant': 'assets/launch/zhHant/whats_new.md',
    };
    final out = Directory.systemTemp.createTempSync('store-notes');
    deleteAfterSessionEnds(out);
    writeStoreNotes(out.path);
    for (final MapEntry(key: language, value: path) in paths.entries) {
      final whatsNew = File(path).readAsStringSync();
      final store = kStoreLanguages[language]!.appStore;
      final appStoreNotes = [
        if (store != null)
          for (final platform in kAppStorePlatforms)
            '${out.path}/app-store/$platform/$store/release_notes.txt',
      ];
      for (final (file, limit, platform) in [
        for (final notes in appStoreNotes)
          (notes, appStore, WhatsNewPlatform.apple),
        (
          '${out.path}/microsoft/$language.txt',
          partnerCenter,
          WhatsNewPlatform.windows,
        ),
      ]) {
        final notes = File(file).readAsStringSync();
        expect(notes.length, lessThanOrEqualTo(limit), reason: file);
        expect(notes, isNot(contains('**')), reason: file);
        expect(
          notes.split('\n').first,
          notesSections(platform.toldOf(whatsNew)).first.head,
          reason: file,
        );
      }
      // App Review Guidelines 2.3.10 bars another mobile platform or store
      // from the App Store's; a store's own readers have no use for either.
      // ↩️Till the mutants of 2026-12-19 the App Store's alone was read, and
      // Microsoft's drawn as Apple's stayed green.
      for (final (file, others) in [
        for (final notes in appStoreNotes)
          (
            notes,
            [
              'Android',
              'Galaxy',
              'Google Play',
              'Microsoft',
              'Windows',
              'Linux',
            ],
          ),
        (
          '${out.path}/microsoft/$language.txt',
          ['Android', 'Galaxy', 'Google Play', 'iPhone', 'iPad', 'Mac', 'Linux'],
        ),
      ]) {
        final notes = File(file).readAsStringSync();
        for (final other in others) {
          expect(
            notes,
            isNot(matches(RegExp('(?<![A-Za-z])$other(?![A-Za-z])'))),
            reason: file,
          );
        }
      }
    }
  });

  // fastlane's deliver reads every folder of the one it is handed as a
  // language: it stops at one that is none ("Unsupported directory name(s)")
  // and adds to the version one the listing lacks, with no description
  // (deliver/loader.rb · upload_metadata.rb, read 2026-12-23).
  test("the App Store's folder holds the languages its listing has, and "
      'nothing else', () {
    final out = Directory.systemTemp.createTempSync('store-notes');
    deleteAfterSessionEnds(out);
    writeStoreNotes(out.path);
    List<String> inside(String folder) => [
      for (final entry in Directory('${out.path}/$folder').listSync())
        entry.uri.pathSegments.where((s) => s.isNotEmpty).last,
    ]..sort();
    expect(inside('.'), ['app-store', 'microsoft']);
    // The listing as it was submitted for 1.0.0 (rel/app-store/listing).
    const listed = ['en-US', 'fr-FR', 'ja', 'ko', 'zh-Hans'];
    expect(inside('app-store'), ['ios', 'mac']);
    for (final platform in kAppStorePlatforms) {
      expect(inside('app-store/$platform'), listed);
      for (final locale in listed) {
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
    writeStoreNotes(out.path);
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
