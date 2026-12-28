import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/framework_words.dart';

/// 검증/맥 2026-12-29: the about window of a Japanese app said 「View licenses /
/// Close」 — words that are Flutter's, and English where an app hands it none.
void main() {
  /// Every word of Flutter's the app can show, in what [context] is given.
  Map<String, String> wordsAt(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    final cupertino = CupertinoLocalizations.of(context);
    final widgets = WidgetsLocalizations.of(context);
    return {
      'close': material.closeButtonLabel,
      'view licences': material.viewLicensesButtonLabel,
      'licences': material.licensesPageTitle,
      'count of licences': material.licensesPackageDetailText(3),
      'back': material.backButtonTooltip,
      'scan': material.scanTextButtonLabel,
      for (final (at, words) in [
        ('material', material),
        ('cupertino', cupertino),
        ('widgets', widgets),
      ]) ...{
        '$at cut': (words as dynamic).cutButtonLabel as String,
        '$at copy': (words as dynamic).copyButtonLabel as String,
        '$at paste': (words as dynamic).pasteButtonLabel as String,
        '$at select all': (words as dynamic).selectAllButtonLabel as String,
        '$at look up': (words as dynamic).lookUpButtonLabel as String,
        '$at search web': (words as dynamic).searchWebButtonLabel as String,
        '$at share': (words as dynamic).shareButtonLabel as String,
      },
    };
  }

  Future<Map<String, String>> wordsIn(
    WidgetTester tester,
    AppLanguage language,
  ) async {
    late Map<String, String> words;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: frameworkWordsIn(language),
        home: Builder(
          builder: (context) {
            words = wordsAt(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return words;
  }

  testWidgets('each is another word than English in every other language, '
      'and follows a switch', (tester) async {
    final english = await wordsIn(tester, AppLanguage.en);
    expect(english['close'], 'Close', reason: '⛔premise: Flutter\'s own');
    for (final language in AppLanguage.values) {
      if (language == AppLanguage.en) continue;
      final words = await wordsIn(tester, language);
      expect(words.keys, english.keys);
      for (final MapEntry(key: name, value: word) in words.entries) {
        expect(word, isNotEmpty, reason: '$name in ${language.name}');
        expect(
          word,
          isNot(english[name]),
          reason: '$name in ${language.name}',
        );
        expect(word, isNot(contains('{')), reason: '$name, ${language.name}');
      }
      expect(words['count of licences'], contains('3'));
    }
    expect(await wordsIn(tester, AppLanguage.en), english);
  });

  testWidgets('the app hands them to its windows', (tester) async {
    final before = AppText.settings.value;
    addTearDown(() => AppText.settings.value = before);
    await tester.pumpWidget(const AnicelApp());
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ja,
      notationLanguage: AppLanguage.ja,
    );
    await tester.pump();
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    showAboutDialog(context: navigator.context, applicationName: 'Anicel');
    await tester.pumpAndSettle();
    expect(find.text('ライセンスを表示'), findsOneWidget);
    expect(find.text('閉じる'), findsOneWidget);
    expect(find.text('Close'), findsNothing);
  });
}
