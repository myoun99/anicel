import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/launch_notice.dart';
import 'package:anicel/src/services/persistence/launch_notice_store.dart';
import 'package:anicel/src/services/whats_new_text.dart';
import 'package:anicel/src/ui/dialogs/launch_notice_window.dart';
import 'package:anicel/src/ui/dialogs/open_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/markdown_subset.dart';
import 'package:anicel/src/ui/widgets/settings_rows.dart';

import '../../helpers/dart_sources.dart';
import '../../helpers/text_finders.dart';

/// A dismissal kept in memory: one store, read by every launch of a test
/// as the settings file is read by every launch of the app.
class _MemoryStore extends LaunchNoticeStore {
  _MemoryStore() : super(filePath: 'unused');

  String? dismissed;

  @override
  Future<String?> load() async => dismissed;

  @override
  Future<void> save(String dismissedKey) async => dismissed = dismissedKey;
}

/// A notice whose 「what's new」 says [whatsNew], in every language but
/// for a word that says which — in a build stamped [number].
LaunchNoticeContent _content({
  String whatsNew = '- One thing changed.',
  String number = '1091',
}) => LaunchNoticeContent(
  (language, section) => switch (section) {
    LaunchNoticeSection.debugOpening =>
      '## Debug ${language.name}\n\nA debug build.',
    LaunchNoticeSection.whatsNew => whatsNew,
    LaunchNoticeSection.feedback => 'Tell us ${language.name}.',
  },
  number: number,
);

final _window = find.byKey(const ValueKey<String>('launch-notice'));
final _dontShowAgain = find.byKey(
  const ValueKey<String>('launch-notice-dont-show-again'),
);
final _close = find.byKey(const ValueKey<String>('launch-notice-close'));
final _sendFeedback = find.byKey(
  const ValueKey<String>('launch-notice-send-feedback'),
);
final _feedbackWindow = find.byKey(const ValueKey<String>('feedback-window'));
final _whatsNewFold = find.byKey(
  const ValueKey<String>('launch-notice-whats-new'),
);
final _seePictures = find.byKey(
  const ValueKey<String>('launch-notice-see-pictures'),
);

/// What the window says, inside its own scrolling lane.
final _body = find.descendant(
  of: _window,
  matching: find.byType(ContentScrollbar),
);

/// 🗣️유저 2026-10-28: 「앱 실행시 앱 설명 넣고싶어. 다음부터 표시안함버튼
/// 있고. 빌드당 한번기억」.
///
/// A LAUNCH is what the app's first frame does ([showLaunchNoticeIfDue] on
/// a fresh [LaunchNotice]); the next launch is another on the SAME store.
void main() {
  tearDown(() => AppText.settings.value = const AppLanguageSettings());

  /// A screen whose 'launch' is one launch of the app: a fresh notice on
  /// [store], saying what [content] says at that moment.
  Future<void> pumpHost(
    WidgetTester tester,
    _MemoryStore store, {
    LaunchNoticeContent Function()? content,
    PageOpener open = openInBrowser,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLaunchNoticeIfDue(
                context,
                LaunchNotice(
                  store: store,
                  content: () async => (content ?? _content)(),
                ),
                open: open,
              ),
              child: const Text('launch'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> launch(WidgetTester tester) async {
    await tester.tap(find.text('launch'));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯the first launch opens the notice, every section in it', (
    tester,
  ) async {
    await pumpHost(tester, _MemoryStore());
    await launch(tester);

    expect(_window, findsOneWidget);
    expect(find.text('One thing changed.'), findsOneWidget);
    expect(find.text('Tell us en.'), findsOneWidget);
    // The build beside the title (app-version-shown) — `dev`, as a build
    // nobody stamped says.
    expect(find.text('About this build · dev'), findsOneWidget);
    expect(_dontShowAgain, findsOneWidget);
    expect(_close, findsOneWidget);
    expect(_sendFeedback, findsOneWidget);
    // ↩️The usage statistics are asked in a window of their own now
    // (유저 2026-10-29 08:1x): no switch in here.
    expect(
      find.descendant(of: _window, matching: find.byType(SettingsSwitchRow)),
      findsNothing,
    );
    // The content scrolls in its own lane, there whether it overflows or
    // not (CLAUDE.md: 스크롤바를 자동으로 숨기지 않는다).
    expect(
      find.descendant(of: _window, matching: find.byType(ContentScrollbar)),
      findsOneWidget,
    );
  });

  testWidgets('「다음부터 표시 안 함」 keeps the next launch of the same notice '
      'closed', (tester) async {
    final store = _MemoryStore();
    await pumpHost(tester, store);
    await launch(tester);

    await tester.tap(_dontShowAgain);
    await tester.pumpAndSettle();
    expect(_window, findsNothing);

    await launch(tester);
    expect(_window, findsNothing);
  });

  testWidgets('a build whose notice says something else opens it again — '
      'once', (tester) async {
    final store = _MemoryStore();
    var whatsNew = '- One thing changed.';
    await pumpHost(
      tester,
      store,
      content: () => _content(whatsNew: whatsNew),
    );
    await launch(tester);
    await tester.tap(_dontShowAgain);
    await tester.pumpAndSettle();

    whatsNew = '- Another thing changed.';
    await launch(tester);
    expect(_window, findsOneWidget);
    expect(find.text('Another thing changed.'), findsOneWidget);

    await tester.tap(_dontShowAgain);
    await tester.pumpAndSettle();
    await launch(tester);
    expect(_window, findsNothing);
  });

  testWidgets('closing without it opens the notice again next launch — by '
      'the footer\'s 닫기 or the title bar\'s ✕', (tester) async {
    final store = _MemoryStore();
    await pumpHost(tester, store);
    await launch(tester);

    await tester.tap(_close);
    await tester.pumpAndSettle();
    expect(_window, findsNothing);
    expect(store.dismissed, isNull);

    await launch(tester);
    expect(_window, findsOneWidget);
    await tester.tap(
      find.descendant(
        of: _window,
        matching: find.byKey(const ValueKey<String>('app-window-close')),
      ),
    );
    await tester.pumpAndSettle();
    expect(_window, findsNothing);
    expect(store.dismissed, isNull);

    await launch(tester);
    expect(_window, findsOneWidget);
  });

  testWidgets('the notice is in the program language — its sections and '
      'its frame', (tester) async {
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ko,
    );
    await pumpHost(tester, _MemoryStore());
    await launch(tester);

    expect(find.text('Tell us ko.'), findsOneWidget);
    expect(find.text('안내 · dev'), findsOneWidget);
    expect(find.text('다음부터 표시 안 함'), findsOneWidget);
    expect(find.text('닫기'), findsOneWidget);
  });

  testWidgets('🎯the feedback stands above the what\'s-new, and the '
      'what\'s-new starts folded under its own heading (유저 2026-10-29: '
      '「업데이트내역항목 접어두고 아래의 의견보내기항목을 그 위로」)', (
    tester,
  ) async {
    await pumpHost(
      tester,
      _MemoryStore(),
      content: () =>
          _content(whatsNew: '## What changed\n\n- One thing changed.'),
    );
    await launch(tester);
    final heading = find.byWidgetPredicate(
      (widget) =>
          widget is SettingsSectionHeading && widget.label == 'What changed',
    );
    expect(heading, findsOneWidget);
    expect(find.text('One thing changed.'), findsNothing);
    final headingTop = tester.getTopLeft(heading).dy;
    expect(tester.getTopLeft(find.text('Tell us en.')).dy, lessThan(headingTop));
    expect(tester.getTopLeft(_sendFeedback).dy, lessThan(headingTop));

    await tester.tap(_whatsNewFold);
    await tester.pumpAndSettle();
    expect(find.text('One thing changed.'), findsOneWidget);
    expect(heading, findsOneWidget, reason: 'drawn once, as the fold\'s words');
  });

  // 🗣️유저 2026-12-20 (whats-new-opens-on-what-feedback-changed-Q1): 「의견
  // 묶음만 밖에 보인다」.
  for (final heading in kChangedByFeedbackHeadings) {
    testWidgets('🎯what feedback changed stands open right under the button '
        'that sends it, the rest folded, and nothing is told twice — '
        '$heading', (tester) async {
      await pumpHost(
        tester,
        _MemoryStore(),
        content: () => _content(
          whatsNew:
              '## What changed\n\n## $heading\n\nWe were told.\n\n'
              '- It was asked for.\n\n'
              '## New\n\n- One thing is new.\n',
        ),
      );
      await launch(tester);

      expect(find.text('We were told.'), findsOneWidget);
      expect(find.text('It was asked for.'), findsOneWidget);
      expect(find.text('One thing is new.'), findsNothing);
      final asked = tester.getRect(find.text('It was asked for.'));
      expect(asked.top, greaterThan(tester.getRect(_sendFeedback).bottom));
      expect(asked.bottom, lessThan(tester.getRect(_whatsNewFold).top));

      await tester.tap(_whatsNewFold);
      await tester.pumpAndSettle();
      expect(find.text('One thing is new.'), findsOneWidget);
      expect(find.text('We were told.'), findsOneWidget);
      expect(find.text('It was asked for.'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is SettingsSectionHeading && widget.label == heading,
        ),
        findsOneWidget,
      );
    });
  }

  // 🗣️유저 2026-12-20 (the-news-shows-pictures-and-a-draft-the-user-
  // publishes-Q1): 「추천대로」 — the window is told the words, and a button
  // over them opens the site, where the pictures are.
  group('the pictures', () {
    const pictured =
        '## What changed\n\n## New\n\n- One thing is new.\n'
        '  ![How it looks](how-it-looks.png)\n';

    Future<List<Uri>> pressIn(
      WidgetTester tester,
      AppLanguage language, {
      required bool opens,
    }) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      final asked = <Uri>[];
      await pumpHost(
        tester,
        _MemoryStore(),
        content: () => _content(whatsNew: pictured),
        open: (page) async {
          asked.add(page);
          return opens;
        },
      );
      await launch(tester);
      expect(_seePictures, findsNothing, reason: 'folded with the words');
      await tester.tap(_whatsNewFold);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_seePictures).bottom,
        lessThan(tester.getRect(find.text('One thing is new.')).top),
      );
      expect(find.textContaining('how-it-looks'), findsNothing);
      await tester.tap(_seePictures);
      await tester.pumpAndSettle();
      return asked;
    }

    for (final language in AppLanguage.values) {
      testWidgets('🎯open on the site at this build, in ${language.name}', (
        tester,
      ) async {
        expect(await pressIn(tester, language, opens: true), [
          Uri.parse(
            'https://myoun99.github.io/anicel-site/updates.html'
            '?lang=${language.name}#build-1091',
          ),
        ]);
        expect(_window, findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('app-notice-close')),
          findsNothing,
        );
      });
    }

    testWidgets('a page nothing opens is told where it is', (tester) async {
      await pressIn(tester, AppLanguage.en, opens: false);
      expect(
        find.byKey(const ValueKey<String>('app-notice-close')),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'https://myoun99.github.io/anicel-site/updates.html',
        ),
        findsOneWidget,
      );
    });

    testWidgets('have no button where the news has none', (tester) async {
      await pumpHost(
        tester,
        _MemoryStore(),
        content: () => _content(whatsNew: '## What changed\n\n- A thing.\n'),
      );
      await launch(tester);
      await tester.tap(_whatsNewFold);
      await tester.pumpAndSettle();
      expect(find.text('A thing.'), findsOneWidget);
      expect(_seePictures, findsNothing);
    });
  });

  testWidgets('a build no feedback changed keeps no place for it', (
    tester,
  ) async {
    Future<double> fromButtonToFold(String whatsNew) async {
      await pumpHost(
        tester,
        _MemoryStore(),
        content: () => _content(whatsNew: whatsNew),
      );
      await launch(tester);
      final gap =
          tester.getRect(_whatsNewFold).top -
          tester.getRect(_sendFeedback).bottom;
      await tester.tap(_close);
      await tester.pumpAndSettle();
      return gap;
    }

    expect(
      await fromButtonToFold('## What changed\n\n## New\n\n- A thing.\n'),
      await fromButtonToFold('## What changed\n\n- A thing.\n'),
    );
    expect(
      await fromButtonToFold('## What changed\n\n- A thing.\n'),
      lessThan(32),
      reason: "the divider's own room and nothing more",
    );
  });

  // 🗣️유저 2026-11-16 (board launch-notice-says-debug-build): 「디버그에서만
  // 앱에서 내역 내리는거고」.
  testWidgets('🎯a build no round stamped has no what\'s-new — not even its '
      'place — and opens as a debug build, with those words alone', (
    tester,
  ) async {
    await pumpHost(
      tester,
      _MemoryStore(),
      content: () => _content(number: ''),
    );
    await launch(tester);

    expect(find.text('Debug en'), findsOneWidget);
    expect(find.text('A debug build.'), findsOneWidget);
    expect(find.text('Tell us en.'), findsOneWidget);
    expect(_sendFeedback, findsOneWidget);
    expect(_whatsNewFold, findsNothing);
    expect(find.text('One thing changed.'), findsNothing);
    expect(
      find.descendant(of: _body, matching: find.byType(Divider)),
      findsOneWidget,
      reason: 'the one between the debug words and the feedback — none '
          'kept for the what\'s-new',
    );
  });

  // 🗣️유저 2026-12-14 (the-launch-notice-drops-the-pre-release-warning):
  // 「메시지로 이전파일 안열릴수있으니 의견보내기로 보내란거 없애는거」.
  testWidgets('🎯a round\'s build opens on the feedback — nothing before it, '
      'not even a divider — and the what\'s-new under its own divider', (
    tester,
  ) async {
    await pumpHost(tester, _MemoryStore());
    await launch(tester);

    expect(find.text('Debug en'), findsNothing);
    expect(find.text('One thing changed.'), findsOneWidget);
    final body = tester.getRect(_body);
    final feedback = tester.getRect(find.text('Tell us en.'));
    expect(
      feedback.top - body.top,
      lessThan(feedback.height),
      reason: 'the feedback\'s words open the window',
    );
    expect(
      find.descendant(of: _body, matching: find.byType(Divider)),
      findsOneWidget,
      reason: 'the what\'s-new\'s alone',
    );
  });

  test('every bundled what\'s-new opens with the `## ` heading its fold '
      'carries', () {
    final files = [
      for (final file in filesUnder('assets/launch'))
        if (file.path.endsWith('whats_new.md')) file,
    ];
    expect(files, hasLength(AppLanguage.values.length));
    for (final file in files) {
      expect(
        MarkdownSubset.leadingHeadingOf(file.readAsStringSync()),
        isNotNull,
        reason: file.path,
      );
    }
  });

  testWidgets('the sections are drawn in the markdown subset: headings, '
      'bullets, paragraphs and bold', (tester) async {
    await pumpHost(
      tester,
      _MemoryStore(),
      content: () => _content(
        whatsNew:
            '## What changed\n'
            '\n'
            'A paragraph with **bold words** in it\n'
            'and a second line of it.\n'
            '\n'
            '- First **item**\n'
            '- Second item\n'
            '  carried on\n'
            '\n'
            'A lone ** marker.\n'
            '## Then\n'
            'Right under it.',
      ),
    );
    await launch(tester);
    await tester.tap(_whatsNewFold);
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SettingsSectionHeading && widget.label == 'What changed',
      ),
      findsOneWidget,
    );
    expect(find.text('•'), findsNWidgets(2));
    expect(find.text('Second item carried on'), findsOneWidget);
    expect(find.text('A lone ** marker.'), findsOneWidget);
    // A heading ends the paragraph above it, blank line or not.
    expect(find.text('Then'), findsOneWidget);
    expect(find.text('Right under it.'), findsOneWidget);

    final paragraph = _richText(
      tester,
      'A paragraph with bold words in it and a second line of it.',
    );
    expect(_boldRuns(paragraph), ['bold words']);
    expect(_boldRuns(_richText(tester, 'First item')), ['item']);
  });

  testWidgets('every bundled section draws with no marker left over — the '
      'release rewrites them, and a lone ** would print as it is', (
    tester,
  ) async {
    final bundled = (await tester.runAsync(LaunchNoticeContent.bundled))!;
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // A round's build and a debug build: each draws what the other does not.
    for (final (number, language) in [
      for (final number in ['1091', ''])
        for (final language in AppLanguage.values) (number, language),
    ]) {
      final content = LaunchNoticeContent(bundled.textOf, number: number);
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: LaunchNoticeWindow(content: content, onDontShowAgain: () {}),
        ),
      );
      // The what's-new starts folded; its words are drawn once opened. What
      // feedback changed stands over it, as long as a release makes it.
      if (content.showsWhatsNew) {
        await tester.ensureVisible(_whatsNewFold);
        await tester.tap(_whatsNewFold);
        await tester.pumpAndSettle();
      }
      final drawn = [
        for (final text in tester.widgetList<RichText>(
          find.descendant(
            of: find.byType(MarkdownSubset),
            matching: find.anyRichText(),
          ),
        ))
          text.text.toPlainText(),
      ];
      final which = '${language.name} · build "$number"';
      expect(drawn, isNotEmpty, reason: which);
      expect(
        drawn.where((text) => text.contains('**')),
        isEmpty,
        reason: which,
      );
    }
  });

  testWidgets('the feedback section\'s button is the ⚙ menu\'s 「의견 보내기」 '
      '— its name and its window (I-139)', (tester) async {
    for (final language in [AppLanguage.ko, AppLanguage.en]) {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      await pumpHost(tester, _MemoryStore());
      await launch(tester);
      expect(
        find.descendant(
          of: _sendFeedback,
          matching: find.text(editorActionLabel(EditorActionIds.sendFeedback)),
        ),
        findsOneWidget,
        reason: language.name,
      );

      await tester.tap(_sendFeedback);
      await tester.pumpAndSettle();
      expect(_feedbackWindow, findsOneWidget, reason: language.name);
      // Over the notice, which is still there when it closes.
      expect(_window, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: _feedbackWindow,
          matching: find.byKey(const ValueKey<String>('app-window-close')),
        ),
      );
      await tester.pumpAndSettle();
      expect(_feedbackWindow, findsNothing);
      expect(_window, findsOneWidget);
      await tester.tap(_close);
      await tester.pumpAndSettle();
    }
  });
}

/// The span of the one rich text that reads [plain].
InlineSpan _richText(WidgetTester tester, String plain) => tester
    .widget<RichText>(
      find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == plain,
      ),
    )
    .text;

/// The words of [span] set in bold.
List<String> _boldRuns(InlineSpan span) {
  final bold = <String>[];
  span.visitChildren((child) {
    if (child is TextSpan &&
        child.text != null &&
        child.style?.fontWeight == FontWeight.bold) {
      bold.add(child.text!);
    }
    return true;
  });
  return bold;
}
