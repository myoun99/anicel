import 'package:flutter/foundation.dart';

/// The languages the app speaks (UI-R10 #7) — used TWICE, independently:
/// the PROGRAM language (menus, panels, labels) and the NOTATION language
/// (what prints on submission artifacts like the timesheet). An American
/// studio working on Japanese anime runs the program in English and
/// prints the sheet in Japanese — hence two settings, not one.
enum AppLanguage {
  en,
  ja,
  ko,
  fr,
  zhHans,
  zhHant;

  String toJson() => name;

  static AppLanguage fromJson(Object? value) => switch (value) {
    'en' => AppLanguage.en,
    'ja' => AppLanguage.ja,
    'ko' => AppLanguage.ko,
    'fr' => AppLanguage.fr,
    'zhHans' => AppLanguage.zhHans,
    'zhHant' => AppLanguage.zhHant,
    _ => throw FormatException('Unknown app language: $value'),
  };

  /// The language's own name (settings dropdowns show every language in
  /// itself, the universal convention).
  String get displayName => switch (this) {
    AppLanguage.en => 'English',
    AppLanguage.ja => '日本語',
    AppLanguage.ko => '한국어',
    AppLanguage.fr => 'Français',
    AppLanguage.zhHans => '简体中文',
    AppLanguage.zhHant => '繁體中文',
  };

  /// What the usage statistics call this language.
  ///
  /// ⚠️简体 stays the plain `zh` it was counted under while it was the one
  /// Chinese the app spoke.
  String get languageCode => switch (this) {
    AppLanguage.en => 'en',
    AppLanguage.ja => 'ja',
    AppLanguage.ko => 'ko',
    AppLanguage.fr => 'fr',
    AppLanguage.zhHans => 'zh',
    AppLanguage.zhHant => 'zh-Hant',
  };

  /// The language a device that prefers [languageTags] — in its own order,
  /// as the platform writes them (`ko-KR`, `zh-Hant-TW`) — reads the app in:
  /// the first of them the app speaks, or the program default when it speaks
  /// none of them.
  ///
  /// 🚨F-157 (유저 2026-09-17): 「앱 기본 언어 설정값, 디바이스? 의 언어 설정
  /// 기준으로」.
  static AppLanguage forDevice(Iterable<String> languageTags) {
    for (final tag in languageTags) {
      if (_spokenTo(tag) case final language?) {
        return language;
      }
    }
    return const AppLanguageSettings().programLanguage;
  }

  static AppLanguage? _spokenTo(String tag) {
    final [code, ...rest] = tag.split(RegExp('[-_]'));
    if (code == 'zh') {
      return _readsTraditional(rest) ? AppLanguage.zhHant : AppLanguage.zhHans;
    }
    return values.where((it) => it.languageCode == code).firstOrNull;
  }

  /// Whether a Chinese whose tag goes on with [subtags] is the traditional
  /// one: its script says so, or — where it names none — its place does.
  ///
  /// 🗣️I-230 (유저 2026-12-20: 「대만 유저를 위해 중국어 번체? … 추가하고싶음」).
  /// ↩️F-157 gave every Chinese 简体, the one the app spoke then.
  static bool _readsTraditional(List<String> subtags) =>
      !subtags.contains('Hans') &&
      subtags.any(const {'Hant', 'TW', 'HK', 'MO'}.contains);
}

/// The two language settings together (UI-R10 #7). Defaults follow the
/// user's rule: program = English, notation = Japanese.
///
/// ↩️F-157 (유저 2026-09-17): 「앱 기본 언어 설정값, 디바이스? 의 언어 설정
/// 기준으로. 즉 앱컨테이너 설정에 language_settings.json 파일이 없을때 …
/// 표기언어 기본값은 지금처럼 일본어 그대로」. With no settings file the
/// PROGRAM reads the device's language ([AppLanguage.forDevice]); English
/// stays the answer for a device the app does not speak, and for a host
/// with no settings store at all.
class AppLanguageSettings {
  const AppLanguageSettings({
    this.programLanguage = AppLanguage.en,
    this.notationLanguage = AppLanguage.ja,
  });

  /// What an app whose user has saved no language speaks on a device that
  /// prefers [languageTags] (F-157): the program in the device's
  /// ([AppLanguage.forDevice]), the notation at its default. One answer
  /// for the launch, before its first frame, and for the session's restore
  /// after it.
  factory AppLanguageSettings.ofDevice(Iterable<String> languageTags) =>
      AppLanguageSettings(
        programLanguage: AppLanguage.forDevice(languageTags),
      );

  /// What the APP UI reads in (coverage rolls out incrementally — strings
  /// not yet tabled stay English).
  final AppLanguage programLanguage;

  /// What SUBMISSION artifacts print in (the timesheet header labels, the
  /// repeat word, …).
  final AppLanguage notationLanguage;

  AppLanguageSettings copyWith({
    AppLanguage? programLanguage,
    AppLanguage? notationLanguage,
  }) => AppLanguageSettings(
    programLanguage: programLanguage ?? this.programLanguage,
    notationLanguage: notationLanguage ?? this.notationLanguage,
  );

  Map<String, dynamic> toJson() => {
    'program': programLanguage.toJson(),
    'notation': notationLanguage.toJson(),
  };

  factory AppLanguageSettings.fromJson(Map<String, dynamic> json) =>
      AppLanguageSettings(
        programLanguage: AppLanguage.fromJson(json['program']),
        notationLanguage: AppLanguage.fromJson(json['notation']),
      );

  @override
  bool operator ==(Object other) =>
      other is AppLanguageSettings &&
      other.programLanguage == programLanguage &&
      other.notationLanguage == notationLanguage;

  @override
  int get hashCode => Object.hash(programLanguage, notationLanguage);

  @override
  String toString() =>
      'AppLanguageSettings(program: ${programLanguage.name}, '
      'notation: ${notationLanguage.name})';

  /// The LIVE app-wide choice (the frame grid's idiom,
  /// `AppFrameGridSettings.settings`): `AppText.settings` is this same
  /// object. Here with the models because a model writes in the notation
  /// as it writes — a cel number's hold word (F-735) —, as a drawing's head
  /// reads the unnamed mark (`unnamedDrawingMark`). The session restores
  /// and persists it.
  static final ValueNotifier<AppLanguageSettings> settings =
      ValueNotifier<AppLanguageSettings>(const AppLanguageSettings());
}
