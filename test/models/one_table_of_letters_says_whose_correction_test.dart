import 'package:anicel/src/models/export_cel_naming.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportCelKind;
import 'package:anicel/src/models/import/cut_folder_parse.dart';
import 'package:anicel/src/models/import/picture_run.dart';
import 'package:anicel/src/models/label_words.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart'
    show celGroupFileBase;
import 'package:flutter_test/flutter_test.dart';

/// ONE TABLE OF LETTERS, READ BOTH WAYS ([ReviseLetters]): a cel that goes
/// out under a correction's letters comes in again wearing its label
/// (the-suffix-can-be-the-process-label, 관제 2026-12-20: 「들일 때 읽는
/// 글자표와 내보낼 때 붙이는 표는 같은 하나여야 합니다」).
void main() {
  const letters = ReviseLetters.standard;

  test('🎯every correction has letters of its own, and a cel named by any '
      'of them comes in wearing its label — after an underscore too', () {
    final every = [
      for (final revise in LayerRevise.values) ...letters.allOf(revise),
    ];
    expect({...every}, hasLength(every.length), reason: 'no two alike');
    for (final revise in LayerRevise.values) {
      expect(letters.allOf(revise), isNotEmpty, reason: revise.jsonValue);
      for (final name in [
        for (final own in letters.allOf(revise)) ...[
          'A1$own.png',
          'A1_$own.png',
          'a12$own.png',
        ],
      ]) {
        expect(
          labelOfPickedPicture(
            name,
            folders: (folder: 'csm_13_074_gen', above: null),
            letters: letters,
          ),
          LayerMark(process: LayerProcess.key, revise: revise),
          reason: name,
        );
      }
    }
  });

  // 🗣️a-correction-is-known-by-more-than-one-suffix (유저 2026-12-22): 「s가
  // 작감으로 고정되서 들어오는데 … sk일때도있으니까」 — read by both, filed
  // under the one it always was.
  test('🎯작감 is known by s and sk, and goes out under s', () {
    expect(letters.read('s'), LayerRevise.animationDirector);
    expect(letters.read('sk'), LayerRevise.animationDirector);
    expect(letters.of(LayerRevise.animationDirector), 's');
    expect(
      pictureNamesOf(
        (name: 'A1sk', folder: null),
        mark: const LayerMark(
          process: LayerProcess.key,
          revise: LayerRevise.animationDirector,
        ),
        letters: letters,
      ),
      (row: 'A', frame: '1'),
    );
  });

  test('the letters of a name that stand where a correction\'s do, and '
      'whose they are', () {
    const known = LayerRevise.animationDirector;
    for (final (name, said) in [
      ('A1zz.png', (letters: 'zz', correction: null)),
      ('A1ZZ.png', (letters: 'zz', correction: null)),
      ('A1_zz.png', (letters: 'zz', correction: null)),
      ('G3a_zz.png', (letters: 'zz', correction: null)),
      ('A1zz_.png', (letters: 'zz', correction: null)),
      ('A3a.png', (letters: 'a', correction: null)),
      ('A1s.png', (letters: 's', correction: known)),
      ('A1_sk.png', (letters: 'sk', correction: known)),
      ('A1s_zz.png', (letters: 's', correction: known)),
      ('A1.png', null),
      ('A1__.png', null),
      // In either width, as the rest of a name is read.
      ('Ａ１ｚｚ.png', (letters: 'zz', correction: null)),
      ('_BG1zz.png', null),
      ('storyboard1zz.png', null),
      ('zz.png', null),
    ]) {
      expect(correctionLettersIn(name, letters), said, reason: name);
    }
  });

  test('a material has none, and letters of nobody\'s say nobody', () {
    expect(letters.of(null), isEmpty);
    for (final none in ['', 'a', 'b', 'c', 'd', 'es', 'x']) {
      expect(letters.read(none), isNull, reason: '「$none」');
    }
  });

  test('a work\'s own letters are read whichever case they are kept in, and '
      'two tables that say the same are one', () {
    // Made twice over, as a file read twice is: not one constant.
    ReviseLetters read() => ReviseLetters({
      for (final revise in [LayerRevise.direction]) revise: ['EN', 'Dir'],
    });
    final own = read();
    expect(own.of(LayerRevise.direction), 'EN');
    expect(own.read('en'), LayerRevise.direction);
    expect(own.read('dir'), LayerRevise.direction);
    expect(own.of(LayerRevise.director), isEmpty);
    expect(own, read());
    expect(own.hashCode, read().hashCode);
    expect(own, isNot(letters));
  });

  test('🎯letters a work sets its own (each-labels-short-form-and-suffix-'
      'are-set-from-its-list) are what its pictures go out under, and what '
      'they come in by — wearing the label, and the row\'s name without '
      'them', () {
    final work = LabelWords.none
        .withSuffixes(LayerRevise.direction, const ['en', 'dir'])
        .letters;
    final name = celGroupFileBase(
      projectName: 'p',
      cutName: 'c',
      filed: (
        kind: ExportCelKind.cel,
        label: 'A',
        correctedBy: LayerRevise.direction,
      ),
      celName: '1',
      naming: const ExportCelNaming(suffixFrom: ExportCelSuffix.label),
      letters: work,
    );
    expect(name, 'A1en');
    expect(
      labelOfPickedPicture(
        '$name.png',
        folders: (folder: 'csm_13_074_gen', above: null),
        letters: work,
      ),
      const LayerMark(process: LayerProcess.key, revise: LayerRevise.direction),
    );
    expect(
      pictureNamesOf(
        (name: name, folder: null),
        mark: const LayerMark(
          process: LayerProcess.key,
          revise: LayerRevise.direction,
        ),
        letters: work,
      ).row,
      'A',
    );
    expect(
      labelOfPickedPicture(
        '$name.png',
        folders: (folder: 'csm_13_074_gen', above: null),
        letters: letters,
      ),
      isNot(
        const LayerMark(
          process: LayerProcess.key,
          revise: LayerRevise.direction,
        ),
      ),
      reason: '⛔premise: the trade does not read en as 연출',
    );
  });
}
