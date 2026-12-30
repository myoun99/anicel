import 'package:flutter/cupertino.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart'
    show DefaultMaterialLocalizations, MaterialLocalizations;
import 'package:flutter/widgets.dart'
    show
        DefaultWidgetsLocalizations,
        Locale,
        LocalizationsDelegate,
        WidgetsLocalizations;

import '../../models/app_language.dart';
import 'app_strings.dart';

/// The words Flutter's own windows and menus show — the about window and the
/// licences behind it, a text field's cut and paste, a window's close — in
/// [language], for the app's root (`localizationsDelegates`). English is
/// Flutter's own.
///
/// 검증/맥 2026-12-29: 「View licenses / Close」 in a Japanese app.
///
/// ⛔Not `flutter_localizations`: it holds some eighty languages for the
/// app's six, and reads every one's calendar in before the first frame. And
/// the app's LOCALE stays as it was: a text is shaped by it, and the faces
/// are the theme's to pick by the language (`AppTypography.familyFor`).
List<LocalizationsDelegate<Object>> frameworkWordsIn(AppLanguage language) =>
    language == AppLanguage.en
    ? const []
    : [
        _In<MaterialLocalizations>(language, _MaterialWords.new),
        _In<CupertinoLocalizations>(language, _CupertinoWords.new),
        _In<WidgetsLocalizations>(language, _WidgetsWords.new),
      ];

class _In<T extends Object> extends LocalizationsDelegate<T> {
  const _In(this.language, this.words);

  final AppLanguage language;
  final T Function(AppStrings strings) words;

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<T> load(Locale locale) =>
      SynchronousFuture(words(AppStrings.of(language)));

  @override
  bool shouldReload(_In<T> old) => old.language != language;
}

/// What the list over a text field offers: each platform's reads it from a
/// class of its own.
mixin _TextFieldWords {
  AppStrings get strings;

  String get cutButtonLabel => strings.frameworkWord('cut');
  String get copyButtonLabel => strings.frameworkWord('copy');
  String get pasteButtonLabel => strings.frameworkWord('paste');
  String get selectAllButtonLabel => strings.frameworkWord('selectAll');
  String get lookUpButtonLabel => strings.frameworkWord('lookUp');
  String get searchWebButtonLabel => strings.frameworkWord('searchWeb');
  String get shareButtonLabel => strings.frameworkWord('share');
}

class _MaterialWords extends DefaultMaterialLocalizations
    with _TextFieldWords {
  const _MaterialWords(this.strings);

  @override
  final AppStrings strings;

  @override
  String get closeButtonLabel => strings.commonClose;

  @override
  String get viewLicensesButtonLabel => strings.frameworkWord('viewLicenses');

  @override
  String get licensesPageTitle => strings.frameworkWord('licenses');

  @override
  String licensesPackageDetailText(int licenseCount) => strings
      .frameworkWord('licenseCount')
      .replaceAll('{n}', '$licenseCount');

  @override
  String get backButtonTooltip => strings.frameworkWord('back');

  @override
  String get scanTextButtonLabel => strings.frameworkWord('scanText');
}

class _CupertinoWords extends DefaultCupertinoLocalizations
    with _TextFieldWords {
  const _CupertinoWords(this.strings);

  @override
  final AppStrings strings;
}

class _WidgetsWords extends DefaultWidgetsLocalizations with _TextFieldWords {
  const _WidgetsWords(this.strings);

  @override
  final AppStrings strings;
}
