import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/build_stamp.dart' show buildNumber;
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/launch_notice.dart';
import 'package:anicel/src/services/persistence/launch_notice_store.dart';
import 'package:anicel/src/services/whats_new_text.dart';

/// A dismissal kept in memory, read back by the next launch.
class _MemoryStore extends LaunchNoticeStore {
  _MemoryStore() : super(filePath: 'unused');

  String? dismissed;

  @override
  Future<String?> load() async => dismissed;

  @override
  Future<void> save(String dismissedKey) async => dismissed = dismissedKey;
}

/// A notice whose sections say [whatsNew] in [changedIn] and the same
/// words everywhere else, in a build stamped [number].
LaunchNoticeContent _content({
  String whatsNew = '- One thing changed.',
  AppLanguage? changedIn,
  String lineEnd = '\n',
  String debugOpening = '## Debug\n\nA debug build.\n',
  String number = '1091',
}) => LaunchNoticeContent(
  (language, section) => switch (section) {
    LaunchNoticeSection.debugOpening => debugOpening,
    LaunchNoticeSection.whatsNew =>
      changedIn == null || language == changedIn
          ? whatsNew
          : '- One thing changed.',
    LaunchNoticeSection.feedback =>
      '## Feedback$lineEnd${language.name}.$lineEnd',
  },
  number: number,
);

/// 🗣️유저 2026-10-28: 「앱 실행시 앱 설명 넣고싶어. 다음부터 표시안함버튼
/// 있고. 빌드당 한번기억」 — a notice dismissed is not shown again until a
/// build says something else.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the key is the notice', () {
    test('the same words are the same key', () {
      expect(_content().key, _content().key);
    });

    test('new words in any one language are a new key', () {
      for (final language in AppLanguage.values) {
        expect(
          _content(whatsNew: '- Another thing.', changedIn: language).key,
          isNot(_content().key),
          reason: language.name,
        );
      }
    });

    test('the line endings a checkout chose are not the words', () {
      // core.autocrlf: a Windows build bundles CRLF, the CI's LF.
      expect(_content(lineEnd: '\r\n').key, _content().key);
      expect(
        _content(lineEnd: '\r\n').textOf(
          AppLanguage.en,
          LaunchNoticeSection.feedback,
        ),
        '## Feedback\nen.\n',
      );
    });
  });

  // 🗣️유저 2026-11-16 (board launch-notice-says-debug-build): a build no
  // round stamped is a debug build — no what's-new in it, and it says it is
  // a debug build. A round's build says what it said before.
  group('a build with no round\'s number', () {
    test('carries no what\'s-new — a round\'s build does', () {
      expect(_content(number: '').showsWhatsNew, isFalse);
      expect(_content(number: '1091').showsWhatsNew, isTrue);
    });

    test('the notice the app opens asks the build\'s own stamp', () async {
      // `flutter test` stamps nothing: the suite runs as a debug build.
      expect(buildNumber, isEmpty, reason: '⛔premise');
      final bundled = await LaunchNoticeContent.bundled();
      expect(bundled.number, buildNumber);
      expect(bundled.showsWhatsNew, isFalse);
    });

    test('opens with the debug words, and those alone', () {
      expect(
        _content(number: '').openingIn(AppLanguage.en),
        '## Debug\n\nA debug build.\n',
      );
    });

    // 🗣️유저 2026-12-14 (the-launch-notice-drops-the-pre-release-warning):
    // 「메시지로 이전파일 안열릴수있으니 의견보내기로 보내란거 없애는거」.
    test('a round\'s build opens with nothing — no pre-release notice', () {
      expect(_content(number: '1091').openingIn(AppLanguage.en), isNull);
    });

    test('its key is what it shows — the what\'s-new it does not show is '
        'not in it, the debug words are', () {
      String key({required String number, String? whatsNew, String? opening}) =>
          _content(
            number: number,
            whatsNew: whatsNew ?? '- One thing changed.',
            debugOpening: opening ?? '## Debug\n\nA debug build.\n',
          ).key;

      expect(
        key(number: '', whatsNew: '- Another thing.'),
        key(number: ''),
      );
      expect(
        key(number: '', opening: '## Debug\n\nAnother build.\n'),
        isNot(key(number: '')),
      );
      expect(
        key(number: '1091', opening: '## Debug\n\nAnother build.\n'),
        key(number: '1091'),
      );
      expect(
        key(number: '1091', whatsNew: '- Another thing.'),
        isNot(key(number: '1091')),
      );
      expect(
        key(number: ''),
        isNot(key(number: '1091')),
        reason: 'a notice dismissed in a debug build keeps no round\'s '
            'what\'s-new from being shown',
      );
    });

    test('every bundled debug opening is a heading and one sentence, each '
        'its own block', () async {
      final bundled = await LaunchNoticeContent.bundled();
      for (final language in AppLanguage.values) {
        final opening = bundled
            .textOf(language, LaunchNoticeSection.debugOpening)
            .trimRight()
            .split('\n\n');
        expect(opening, hasLength(2), reason: language.name);
        expect(opening.first, startsWith('## '), reason: language.name);
        expect(
          opening[1],
          isNot(contains('\n')),
          reason: '${language.name}: the sentence, alone',
        );
      }
    });

    test('the debug words the user asked for, in every language', () async {
      final bundled = await LaunchNoticeContent.bundled();
      const headings = {
        AppLanguage.ko: '## 디버그 버전입니다',
        AppLanguage.ja: '## デバッグ版です',
        AppLanguage.en: '## A debug version',
        AppLanguage.fr: '## Une version de débogage',
        AppLanguage.zhHans: '## 调试版本',
        AppLanguage.zhHant: '## 偵錯版本',
      };
      expect(headings.keys.toSet(), AppLanguage.values.toSet());
      for (final MapEntry(key: language, value: heading) in headings.entries) {
        expect(
          bundled.textOf(language, LaunchNoticeSection.debugOpening),
          startsWith('$heading\n\n'),
          reason: language.name,
        );
      }
    });
  });

  // 🗣️유저 2026-12-19 (whats-new-for-1-0-1-Q1): 「그 기기의 이야기만」.
  group('what is new is told of the device it opens on', () {
    // 🗣️유저 2026-12-20 (the-news-shows-pictures-and-a-draft-the-user-
    // publishes): the pictures are the site's.
    const news = '''
## What's new

## New

- **A window from Windows Explorer** — From the Microsoft Store.
  ![The window](the-window.png)

## Fixed

- On Android, a movie now shows. It showed blank, as on iPad.
- On iPad and Mac, the text follows the language.
- On Linux, such sounds play.
  They were silent.
- A window closes as you press outside. It did not on Android.
  ![Before](the-press-before.png)
  ![Now](the-press-now.png)
''';
    const everywhere =
        '- A window closes as you press outside. It did not on Android.\n';
    const told = {
      TargetPlatform.windows:
          '## What\'s new\n\n## New\n\n'
          '- **A window from Windows Explorer** — From the Microsoft Store.\n'
          '\n## Fixed\n\n$everywhere',
      TargetPlatform.android:
          '## What\'s new\n\n## Fixed\n\n'
          '- On Android, a movie now shows. It showed blank, as on iPad.\n'
          '$everywhere',
      TargetPlatform.iOS:
          '## What\'s new\n\n## Fixed\n\n'
          '- On iPad and Mac, the text follows the language.\n$everywhere',
      TargetPlatform.macOS:
          '## What\'s new\n\n## Fixed\n\n'
          '- On iPad and Mac, the text follows the language.\n$everywhere',
      TargetPlatform.linux:
          '## What\'s new\n\n## Fixed\n\n'
          '- On Linux, such sounds play.\n  They were silent.\n$everywhere',
    };

    test('its own platform\'s items and those of every one — and no section '
        'left empty', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      for (final MapEntry(key: platform, value: text) in told.entries) {
        debugDefaultTargetPlatformOverride = platform;
        final here = _content(whatsNew: news);
        for (final language in AppLanguage.values) {
          expect(
            here.textOf(language, LaunchNoticeSection.whatsNew),
            text,
            reason: '${platform.name} · ${language.name}',
          );
        }
      }
    });

    test('🎯a line that leads to items of another platform alone goes with '
        'them, and one that leads to any told here stays', () {
      const heard = '## What\'s new\n\n## Feedback\n\n'
          'We heard that lines come out jerky.\n\n'
          '- **Spacing** — As you set it.\n'
          '- **Android tablets** — As you set it there.\n\n'
          'We heard that the Android app\nwould not open.\n\n'
          '- **The Android app was replaced** — Download it again.\n\n'
          'More is to come.\n\n'
          '## New\n\n- **Masks** — Draw a shape.\n';
      expect(WhatsNewPlatform.android.toldOf(heard), heard);
      expect(
        WhatsNewPlatform.apple.toldOf(heard),
        '## What\'s new\n\n## Feedback\n\n'
        'We heard that lines come out jerky.\n\n'
        '- **Spacing** — As you set it.\n\n'
        'More is to come.\n\n'
        '## New\n\n- **Masks** — Draw a shape.\n',
      );
    });

    test('⛔a heading stays over what is told under it, though the items '
        'right beneath it all went', () {
      expect(
        WhatsNewPlatform.apple.toldOf(
          '## Feedback\n\n'
          '- **The Android app was replaced** — Download it again.\n\n'
          'We heard that lines come out jerky.\n\n'
          '- **Spacing** — As you set it.\n',
        ),
        '## Feedback\n\n\n'
        'We heard that lines come out jerky.\n\n'
        '- **Spacing** — As you set it.\n',
      );
    });

    // 🗣️유저 2026-12-30 (the-news-says-how-much-quicker): 「성능쪽은 되도록이면
    // 플랫폼마다 차이있잖아. 그거도 측정하고 표기하면 좋겟는데」.
    test('🎯what was measured on a device is told on its platform alone, and '
        'where none was the words around it go too', () {
      const measured = '## What\'s new\n\n## Brush response\n\n'
          'The smaller, the closer.\n\n'
          '**Surface Pro 11 (Windows · 120Hz)**\n\n'
          '- Blank paper: 9 → 5ms\n- With a blur: 40 → 8ms\n\n'
          '**Windows desktop (60Hz)**\n\n- Blank paper: 20 → 18ms\n\n'
          '**iPad (120Hz)**\n\n- Blank paper: 12 → 7ms\n\n'
          'Each drew the same line.\n\n'
          '## Improved\n\n- **Masks** — Draw a shape.\n';
      const improved = '## Improved\n\n- **Masks** — Draw a shape.\n';
      expect(
        WhatsNewPlatform.apple.toldOf(measured),
        '## What\'s new\n\n## Brush response\n\n'
        'The smaller, the closer.\n\n'
        '**iPad (120Hz)**\n\n- Blank paper: 12 → 7ms\n\n'
        'Each drew the same line.\n\n$improved',
      );
      expect(
        WhatsNewPlatform.windows.toldOf(measured),
        allOf(
          contains('**Surface Pro 11 (Windows · 120Hz)**'),
          contains('**Windows desktop (60Hz)**'),
          isNot(contains('iPad')),
        ),
      );
      for (final none in [WhatsNewPlatform.linux, WhatsNewPlatform.android]) {
        expect(
          none.toldOf(measured),
          '## What\'s new\n\n$improved',
          reason: none.name,
        );
      }
    });

    test('⛔no language\'s own text leaves a platform a line that leads to '
        'nothing', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      for (final language in AppLanguage.values) {
        final file = (await rootBundle.loadString(
          LaunchNoticeSection.whatsNew.assetIn(language),
        )).replaceAll('\r\n', '\n');
        final leading = _linesOverItems(file);
        expect(leading, isNotEmpty, reason: '⛔premise: ${language.name}');
        for (final platform in WhatsNewPlatform.values) {
          final told = platform.toldOf(file);
          expect(
            _linesOverItems(told),
            leading.where(told.split('\n').contains),
            reason: '${language.name} · ${platform.name}',
          );
        }
      }
    });

    test('the other sections say a platform\'s name to everyone', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      const opening = '## Debug\n\n- On Android, a debug build.\n';
      expect(
        _content(number: '', debugOpening: opening).openingIn(AppLanguage.en),
        opening,
      );
    });

    test('news of another platform alone brings no dismissed notice back', () {
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      String keyOn(TargetPlatform platform, String whatsNew) {
        debugDefaultTargetPlatformOverride = platform;
        return _content(whatsNew: whatsNew).key;
      }

      const more = '$news- On Galaxy Tab, blurs come out the same.\n';
      expect(
        keyOn(TargetPlatform.iOS, more),
        keyOn(TargetPlatform.iOS, news),
      );
      expect(
        keyOn(TargetPlatform.android, more),
        isNot(keyOn(TargetPlatform.android, news)),
      );
    });
  });

  group('a launch', () {
    test('shows a notice nobody dismissed', () async {
      final notice = LaunchNotice(
        store: _MemoryStore(),
        content: () async => _content(),
      );
      expect(await notice.due(), isNotNull);
    });

    test('does not show the notice that was dismissed, and shows the '
        'next build\'s once', () async {
      final store = _MemoryStore();
      LaunchNotice launch(LaunchNoticeContent content) =>
          LaunchNotice(store: store, content: () async => content);

      final first = await launch(_content()).due();
      await launch(_content()).dismiss(first!);
      expect(await launch(_content()).due(), isNull);

      final next = _content(whatsNew: '- Another thing.');
      final shown = await launch(next).due();
      expect(shown?.key, next.key);
      await launch(next).dismiss(shown!);
      expect(await launch(next).due(), isNull);
    });
  });

  test('every language bundles every section', () async {
    // The folders `pubspec.yaml` lists, one per language: a folder entry
    // takes no subfolder, so one language left out of the list fails here.
    expect(
      LaunchNoticeSection.feedback.assetIn(AppLanguage.zhHans),
      'assets/launch/zhHans/feedback.md',
    );
    final bundled = await LaunchNoticeContent.bundled();
    for (final language in AppLanguage.values) {
      for (final section in LaunchNoticeSection.values) {
        final file = (await rootBundle.loadString(
          section.assetIn(language),
        )).replaceAll('\r\n', '\n');
        expect(
          bundled.textOf(language, section),
          // A widget test stands on Android unless it says otherwise.
          section == LaunchNoticeSection.whatsNew
              ? WhatsNewPlatform.android.toldOf(file)
              : file,
          reason: section.assetIn(language),
        );
        expect(
          bundled.textOf(language, section).trim(),
          isNotEmpty,
          reason: section.assetIn(language),
        );
      }
    }
  });
}

/// The lines of [text] that stand right over an item, but for a heading and
/// another item's own.
List<String> _linesOverItems(String text) {
  final lines = [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line,
  ];
  return [
    for (final (index, line) in lines.indexed)
      if (!RegExp('^(- |## | )').hasMatch(line) &&
          (lines.elementAtOrNull(index + 1)?.startsWith('- ') ?? false))
        line,
  ];
}
