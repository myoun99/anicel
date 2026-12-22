import 'package:flutter/foundation.dart' show mapEquals;

import '../core/collection_equality.dart' show listsByKeyEqual;
import 'app_language.dart';
import 'layer_process.dart';
import 'revise_letters.dart';

/// What a work calls its colour labels where it does not go by the app's
/// own words: a stage's or a correction's short form in a language — what
/// the chip writes — and the letters a correction's pictures are filed
/// under ([letters]).
///
/// 🗣️each-labels-short-form-and-suffix-are-set-from-its-list (유저
/// 2026-12-20: 「라벨마다 축약어,접미사 설정가능」, -Q1 ⓐ: a language at a
/// time). ★ONLY WHAT DIFFERS: a word left as the app has it is not held
/// here, so a work follows the app's tables where it changed nothing.
class LabelWords {
  const LabelWords({
    this.shortForms = const {},
    this.suffixes = const {},
  });

  /// The app's own words throughout.
  static const none = LabelWords();

  /// By language, a step's short form where the work writes its own.
  final Map<AppLanguage, Map<LabelStep, String>> shortForms;

  /// A correction's letters where the work files it under its own — every
  /// one its pictures are known by, the one they go out under first.
  final Map<LayerRevise, List<String>> suffixes;

  bool get isNone => shortForms.isEmpty && suffixes.isEmpty;

  /// The work's own short form of [step] in [language], or null where it
  /// goes by the app's.
  String? shortFormOf(LabelStep step, AppLanguage language) =>
      shortForms[language]?[step];

  /// The ONE table a picture's name is read and written by
  /// ([ReviseLetters]), the work's letters over the trade's.
  ReviseLetters get letters => ReviseLetters.standard.over(suffixes);

  /// These words with [step]'s short form in [language] set to [text] —
  /// or back to the app's where [text] is null.
  LabelWords withShortForm(
    AppLanguage language,
    LabelStep step,
    String? text,
  ) {
    final own = {...?shortForms[language]};
    if (text == null) {
      own.remove(step);
    } else {
      own[step] = text;
    }
    return LabelWords(
      shortForms: {
        for (final MapEntry(:key, :value) in shortForms.entries)
          if (key != language) key: value,
        if (own.isNotEmpty) language: own,
      },
      suffixes: suffixes,
    );
  }

  /// These words with [correction]'s letters set to [letters] — or back to
  /// the trade's where there are none.
  LabelWords withSuffixes(LayerRevise correction, List<String> letters) {
    final own = {...suffixes}..remove(correction);
    if (letters.isNotEmpty) {
      own[correction] = letters;
    }
    return LabelWords(shortForms: shortForms, suffixes: own);
  }

  /// These words with [correction] known by [letters] too, after those it
  /// is known by already.
  LabelWords knownAlsoBy(LayerRevise correction, String letters) =>
      withSuffixes(correction, [...this.letters.allOf(correction), letters]);

  Map<String, dynamic> toJson() => {
    if (shortForms.isNotEmpty)
      'shortForms': {
        for (final MapEntry(key: language, value: own) in shortForms.entries)
          language.name: {
            for (final MapEntry(key: step, value: text) in own.entries)
              _stepKey(step): text,
          },
      },
    if (suffixes.isNotEmpty)
      'suffixes': {
        for (final MapEntry(key: correction, value: letters)
            in suffixes.entries)
          correction.jsonValue: letters,
      },
  };

  /// Read back from [toJson] — a language, a step or a value this build
  /// does not know is left out, so a newer file still opens.
  static LabelWords fromJson(Object? json) {
    if (json is! Map) {
      return none;
    }
    final shortForms = <AppLanguage, Map<LabelStep, String>>{};
    if (json['shortForms'] case final Map byLanguage) {
      for (final MapEntry(:key, :value) in byLanguage.entries) {
        final language = AppLanguage.values.asNameMap()[key];
        if (language == null || value is! Map) {
          continue;
        }
        final own = <LabelStep, String>{
          for (final MapEntry(key: step, value: text) in value.entries)
            if (_stepOf(step) case final known? when text is String)
              known: text,
        };
        if (own.isNotEmpty) {
          shortForms[language] = own;
        }
      }
    }
    final suffixes = <LayerRevise, List<String>>{};
    if (json['suffixes'] case final Map byCorrection) {
      for (final MapEntry(:key, :value) in byCorrection.entries) {
        final letters = switch (value) {
          // As it was written while a correction had one.
          final String one => [one],
          final List<Object?> several => several.whereType<String>().toList(),
          _ => const <String>[],
        };
        if (LayerRevise.fromJson(key) case final correction?
            when letters.isNotEmpty) {
          suffixes[correction] = letters;
        }
      }
    }
    return LabelWords(shortForms: shortForms, suffixes: suffixes);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LabelWords &&
          listsByKeyEqual(other.suffixes, suffixes) &&
          other.shortForms.length == shortForms.length &&
          shortForms.entries.every(
            (entry) => mapEquals(other.shortForms[entry.key], entry.value),
          );

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered([
      for (final MapEntry(key: language, value: own) in shortForms.entries)
        for (final MapEntry(key: step, value: text) in own.entries)
          Object.hash(language, step, text),
    ]),
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in suffixes.entries)
        Object.hash(key, Object.hashAll(value)),
    ]),
  );
}

/// A step's key in the file: a stage's and a correction's apart, so the two
/// tables can never name one of the other's.
String _stepKey(LabelStep step) => switch (step) {
  final LayerProcess stage => 'stage:${stage.jsonValue}',
  final LayerRevise correction => 'correction:${correction.jsonValue}',
};

LabelStep? _stepOf(Object? key) => switch (key) {
  final String text when text.startsWith('stage:') => LayerProcess.fromJson(
    text.substring('stage:'.length),
  ),
  final String text when text.startsWith('correction:') =>
    LayerRevise.fromJson(text.substring('correction:'.length)),
  _ => null,
};
