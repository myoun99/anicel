import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/import/picture_run.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';

/// 🗣️유저 2026-12-20: 「B1.png라는 이름이면 B1이라는 레이어가 되는거같은데,
/// 숫자면 우리 규칙대로 프레임이름을 변경해야지. 레이어이름 B 프레임이름 1
/// 이런식으로 … 다른 연번소재 들어올때 프레임이름 지정하는것이랑 같이 법 통일」.
void main() {
  (String, String?) namesOf(
    String name, {
    String? folder = 'walk',
    LayerMark mark = LayerMark.none,
    String runLetters = '',
  }) {
    final names = pictureNamesOf(
      (name: name, folder: folder),
      mark: mark,
      letters: ReviseLetters.standard,
      runLetters: runLetters,
    );
    return (names.row, names.frame);
  }

  test('🎯the last number is the frame\'s, and what stands around it the '
      'row\'s — what only stood between them falls away', () {
    expect(namesOf('B1'), ('B', '1'));
    expect(namesOf('shot_012_2'), ('shot_012', '2'));
    expect(namesOf('A2_'), ('A', '2'));
  });

  test('🎯the frame is the number a sheet writes: the zeros a file pads it '
      'with fall away, and a number that is zero stays 0', () {
    // 🗣️F-741 (유저 2026-12-21): 「셀 이름이 A0001 일 경우도 프레임이름 1로서
    // 인식하고 그거대로 배치되는지」. The shapes are the ones Clip Studio's and
    // TVPaint's exports write (the reference folder's pictures, counted).
    for (final (name, row, frame) in [
      ('A0001', 'A', '1'),
      ('A_0001', 'A', '1'),
      ('A_0010', 'A', '10'),
      ('shot_012_0002', 'shot_012', '2'),
      ('A0000', 'A', '0'),
      ('A0001e', 'Ae', '1'),
    ]) {
      expect(namesOf(name), (row, frame), reason: name);
    }
  });

  test('🎯a name in full width says the same frame, its row as spelled', () {
    for (final (name, row, frame) in [
      ('Ａ1', 'Ａ', '1'),
      ('Ａ０００１', 'Ａ', '1'),
      ('A１ａ', 'A', '1a'),
      ('Ａ＿１', 'Ａ', '1'),
      ('Ａ1（修）', 'Ａ（修）', '1'),
      ('＿BOOK２', '＿BOOK２', null),
    ]) {
      expect(namesOf(name), (row, frame), reason: name);
    }
    expect(
      namesOf('Ａ1ｓ', mark: const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      )),
      ('Ａ', '1'),
    );
  });

  test('a name that is a number alone is the frame\'s, and the row is its '
      'folder\'s — or, in none, the picture\'s own', () {
    expect(namesOf('12'), ('walk', '12'));
    expect(namesOf('0001', folder: null), ('0001', '1'));
  });

  test('a name with no number, and a `_` name (rule E), is the row\'s whole',
      () {
    expect(namesOf('BG'), ('BG', null));
    expect(namesOf('_BOOK2'), ('_BOOK2', null));
  });

  test('🎯the letters of a cel slipped in between two are the frame\'s — but '
      'the row\'s where every picture it runs with has them', () {
    // 🗣️유저 2026-12-22: 「A 레이어의 셀 3a 로」.
    for (final (name, row, frame) in [
      ('A3a', 'A', '3a'),
      ('A0003a', 'A', '3a'),
      ('A_3B', 'A', '3B'),
      ('3a', 'walk', '3a'),
      ('A3a_', 'A', '3a'),
      ('A3a_s', 'A_s', '3a'),
      ('A3 rough', 'A rough', '3'),
    ]) {
      expect(namesOf(name), (row, frame), reason: name);
    }
    expect(namesOf('A3a', runLetters: 'a'), ('Aa', '3'));
    expect(namesOf('A3b', runLetters: 'a'), ('A', '3b'));
  });

  test('🎯a cel on a sheet\'s column is the frame a picture of its name would '
      'be there: the column\'s own name before the number is no part of it, '
      'and another\'s is', () {
    // 🗣️F-741 (유저 2026-12-21): 「셀 이름이 A0001 일 경우도 프레임이름 1로서
    // 인식하고 그거대로 배치되는지」 — a cel called A0001 in Clip Studio is
    // A0001 in the XDTS it writes.
    for (final (cel, column, frame) in [
      ('1', 'A', '1'),
      ('0001', 'A', '1'),
      ('A1', 'A', '1'),
      ('A0001', 'A', '1'),
      ('A_0010', 'A', '10'),
      (' A0001 ', ' A ', '1'),
      ('B1', 'A', 'B1'),
      ('B0001', 'A', 'B1'),
      (' B1 ', 'A', 'B1'),
      // Whichever case and width the column is called in.
      ('a1', 'A', '1'),
      ('A0001', 'a', '1'),
      ('Ａ1', 'a', '1'),
      // As spelled: who asks compares it in one width.
      ('Ａ１', 'a', '１'),
      ('A1s', 'A', '1s'),
      ('1a', 'A', '1a'),
      // 🐛What stands after the number is the cel's own, the column's name or
      // not: 6a is a drawing between 6 and 7.
      ('6a', 'a', '6a'),
      ('006a', 'a', '6a'),
      ('6A', 'A', '6A'),
      ('a6a', 'a', '6a'),
      ('A0006a', 'a', '6a'),
      ('b6a', 'a', 'b6a'),
      ('1_', 'A', '1_'),
      ("1'", 'A', "1'"),
      // A column's own number is no frame's.
      ('BG2', 'BG2', 'BG2'),
      ('BG2_0003', 'BG2', '3'),
      // The Toei's: the column's name whole, and four digits.
      ('A_10001', 'A_1', '1'),
      ('a_10001', 'A_1', '1'),
      ('セル10012', ' セル1 ', '12'),
      ('12', '1', '12'),
      ('112', '1', '112'),
      ('100012', '1', '100012'),
      ('x', 'A', 'x'),
      ('A', 'A', 'A'),
    ]) {
      expect(
        frameNameOnColumn(cel, column: column),
        frame,
        reason: '$cel on $column',
      );
    }
  });

  group('letters that say whose correction it is', () {
    // 🗣️유저 2026-12-20: 「우리 앱은 수정할때 Ae라는 이름을 붙이는게 아니야 …
    // 그런건 라벨로 표시하는게 우리 컨셉이니 심플하게 A만 두는거야」.
    test('🎯are the label\'s where the row wears a correction\'s', () {
      for (final (name, revise, row) in [
        ('A3e', LayerRevise.direction, 'A'),
        ('A3s', LayerRevise.animationDirector, 'A'),
        ('A3_ss', LayerRevise.chiefAnimationDirector, 'A'),
        ('A3_s__', LayerRevise.animationDirector, 'A'),
        ('a3S', LayerRevise.animationDirector, 'a'),
      ]) {
        expect(
          namesOf(
            name,
            mark: LayerMark(process: LayerProcess.layout, revise: revise),
          ),
          (row, '3'),
          reason: name,
        );
      }
    });

    test('and the letter of a cel slipped in is none of theirs: it is the '
        'frame\'s, as written', () {
      expect(
        namesOf(
          'G3A_s',
          mark: const LayerMark(
            process: LayerProcess.layout,
            revise: LayerRevise.animationDirector,
          ),
        ),
        ('G', '3A'),
      );
    });

    test('are the row\'s where it wears none — they are all that tells it '
        'from the picture it corrects', () {
      expect(namesOf('A3e'), ('Ae', '3'));
      expect(
        namesOf('A3e', mark: const LayerMark(process: LayerProcess.layout)),
        ('Ae', '3'),
      );
    });

    test('which a label does not make of letters that say none', () {
      const mark = LayerMark(
        process: LayerProcess.layout,
        revise: LayerRevise.animationDirector,
      );
      expect(namesOf('A3x', mark: mark), ('A', '3x'));
      // Two in one run of letters name none (rule N) — and are no cel's
      // either, which has one letter (판단 = 관제 2026-12-22).
      expect(namesOf('A3es', mark: mark), ('Aes', '3'));
      expect(namesOf('A3 rough', mark: mark), ('A rough', '3'));
    });
  });
}
