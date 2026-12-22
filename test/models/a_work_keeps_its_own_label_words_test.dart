import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/commands/update_project_label_words_command.dart';
import 'package:anicel/src/services/project_repository.dart';

/// 🗣️each-labels-short-form-and-suffix-are-set-from-its-list (유저
/// 2026-12-20: 「라벨마다 축약어,접미사 설정가능」): a work holds the words
/// it writes its own, and only those — the rest goes by the app's.
Project aProject() => Project(
  id: const ProjectId('p'),
  name: 'p',
  createdAt: DateTime.utc(2026, 12, 22),
  tracks: const [],
);

void main() {
  final words = LabelWords.none
      .withShortForm(AppLanguage.ko, LayerProcess.key, '원')
      .withShortForm(AppLanguage.ja, LayerRevise.direction, '演')
      .withSuffixes(LayerRevise.direction, const ['en', 'dir']);

  test('a word set back to the app\'s is not held', () {
    final back = words
        .withShortForm(AppLanguage.ko, LayerProcess.key, null)
        .withShortForm(AppLanguage.ja, LayerRevise.direction, null)
        .withSuffixes(LayerRevise.direction, const []);
    expect(back, LabelWords.none);
    expect(back.isNone, isTrue);
    expect(back.toJson(), isEmpty);
  });

  test('a language\'s short forms are its own', () {
    expect(words.shortFormOf(LayerProcess.key, AppLanguage.ko), '원');
    expect(words.shortFormOf(LayerProcess.key, AppLanguage.ja), isNull);
    expect(words.shortFormOf(LayerRevise.direction, AppLanguage.ja), '演');
  });

  test('the letters a picture is filed by are the work\'s over the '
      'trade\'s, read both ways', () {
    expect(words.letters.of(LayerRevise.direction), 'en');
    expect(words.letters.read('en'), LayerRevise.direction);
    expect(words.letters.read('dir'), LayerRevise.direction);
    expect(words.letters.read('e'), isNull);
    expect(
      words.letters.of(LayerRevise.animationDirector),
      ReviseLetters.standard.of(LayerRevise.animationDirector),
    );
    expect(LabelWords.none.letters, ReviseLetters.standard);
  });

  test('a stage and a correction of one name stay apart in the file, and '
      'the file comes back as it went', () {
    final back = LabelWords.fromJson(
      jsonDecode(jsonEncode(words.toJson())),
    );
    expect(back, words);
    expect(back.hashCode, words.hashCode);
  });

  // 🗣️a-correction-is-known-by-more-than-one-suffix (유저 2026-12-22): a
  // file of the days a correction had one still opens, and one that has
  // several is not the same as one that has the first of them.
  test('a suffix written alone is read as the one it was, and every one of '
      'several counts', () {
    expect(
      LabelWords.fromJson({
        'suffixes': {'direction': 'en'},
      }),
      LabelWords.none.withSuffixes(LayerRevise.direction, const ['en']),
    );
    expect(
      LabelWords.none.withSuffixes(LayerRevise.direction, const ['en']),
      isNot(
        LabelWords.none.withSuffixes(LayerRevise.direction, const [
          'en',
          'dir',
        ]),
      ),
    );
  });

  test('a correction known by one more keeps those it had, the trade\'s '
      'too, and goes out under the first as it did', () {
    final also = LabelWords.none.knownAlsoBy(
      LayerRevise.animationDirector,
      'zz',
    );
    final letters = also.letters;
    final had = ReviseLetters.standard.allOf(LayerRevise.animationDirector);
    expect(letters.allOf(LayerRevise.animationDirector), [...had, 'zz']);
    expect(letters.of(LayerRevise.animationDirector), had.first);
    expect(letters.read('zz'), LayerRevise.animationDirector);
  });

  test('a language, a step or a value this build does not know is left '
      'out', () {
    final back = LabelWords.fromJson({
      'shortForms': {
        'xx': {'stage:key': 'K'},
        'ko': {'stage:nothing': 'N', 'stage:key': 3, 'correction:director': '감'},
      },
      'suffixes': {
        'nobody': 'n',
        'direction': 3,
        'cell-check': <Object>[],
        'director': ['kd', 4, 'kt'],
      },
    });
    expect(
      back,
      LabelWords.none
          .withShortForm(AppLanguage.ko, LayerRevise.director, '감')
          .withSuffixes(LayerRevise.director, const ['kd', 'kt']),
    );
  });

  test('the project carries them through its file, and writes nothing of '
      'them where it has none', () {
    final project = aProject();
    expect(project.toJson().containsKey('labelWords'), isFalse);
    final own = project.copyWith(labelWords: words);
    final back = Project.fromJson(jsonDecode(jsonEncode(own.toJson())));
    expect(back.labelWords, words);
    expect(back, own);
  });

  test('a save is one undo step', () {
    final repository = ProjectRepository(initialProject: aProject());
    final history = HistoryManager();
    history.execute(
      UpdateProjectLabelWordsCommand(repository: repository, words: words),
    );
    expect(repository.requireProject().labelWords, words);
    history.undo();
    expect(repository.requireProject().labelWords, LabelWords.none);
  });
}
