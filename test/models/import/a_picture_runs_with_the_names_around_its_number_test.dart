import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/import/cut_folder_parse.dart'
    show lettersAmong;
import 'package:anicel/src/models/import/picture_run.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';

/// F-392 (유저 2026-10-17): a picked picture's NUMBERED RUN is the pictures
/// named the same but for their last number — 「그냥 A면 이라는거 없이
/// 숫자면 연속되도록 … 숫자뒤 s가 붙은거끼리 이어져야함」 — and it holds one
/// size: 「중간에 해상도 다른거만나면 항목으로서 독립시키도록」.
void main() {
  PictureRun? runOf(
    String picked,
    Iterable<String> names, {
    ReviseLetters letters = ReviseLetters.standard,
  }) => PictureRunsAmong(names, letters: letters).of(picked);

  List<String> filesOf(PictureRun? run) => [
    for (final picture in run!.pictures) picture.file,
  ];

  test('numbers alone run — in their numbers\' order, 2 before 10', () {
    final run = runOf('2.jpg', [
      '10.jpg',
      '1.jpg',
      '2.jpg',
      'notes.txt',
    ]);

    expect(filesOf(run), ['1.jpg', '2.jpg', '10.jpg']);
    expect([for (final picture in run!.pictures) picture.number], [
      '1',
      '2',
      '10',
    ]);
  });

  test('A1 · A2 run, and A1s · A2s · A3s apart from them — what follows the '
      'number is the name\'s', () {
    const names = ['A1.jpg', 'A2.jpg', 'A1s.jpg', 'A2s.jpg', 'A3s.jpg'];

    final plain = runOf('A1.jpg', names);
    expect(filesOf(plain), ['A1.jpg', 'A2.jpg']);

    final suffixed = runOf('A2s.jpg', names);
    expect(filesOf(suffixed), ['A1s.jpg', 'A2s.jpg', 'A3s.jpg']);
    expect(suffixed!.pictures.first.shown, 'A1s');
  });

  // 🗣️a-number-anywhere-in-a-name-makes-a-run (H94, 유저 2026-11-26):
  // 「a1 a1_ a2 a3_ 이렇게있으면 a1 a2 묶이고 a1_ a3_ 묶이는 느낌? a1s a2s면
  // s끼리」 — what stands before the number and after it, the same, is one
  // run: the user's own names, as they wrote them.
  test('H94: a1 · a2 run, a1_ · a3_ run apart from them, a1s · a2s apart '
      'again — a gap in the numbers is no stop', () {
    const names = [
      'a1.png',
      'a1_.png',
      'a2.png',
      'a3_.png',
      'a1s.png',
      'a2s.png',
    ];

    for (final (picked, run) in [
      ('a2.png', ['a1.png', 'a2.png']),
      ('a1_.png', ['a1_.png', 'a3_.png']),
      ('a3_.png', ['a1_.png', 'a3_.png']),
      ('a1s.png', ['a1s.png', 'a2s.png']),
    ]) {
      expect(
        filesOf(runOf(picked, names)),
        run,
        reason: picked,
      );
    }
  });

  // 🗣️유저 2026-12-22 (-Q3): 「A 레이어의 셀 3a 로」.
  group('🎯a cel slipped in between two runs with them', () {
    List<(String, String)> framesOf(PictureRun? run) => [
      for (final picture in run!.pictures) (picture.file, picture.frame),
    ];

    test('in its place, whichever of them is picked — a correction\'s letters '
        'are none', () {
      const names = [
        'A4.png',
        'A3b.png',
        'A1.png',
        'A3.png',
        'A3a.png',
        'A3s.png',
        'A1s.png',
        'A1_.png',
        'B3a.png',
      ];
      for (final picked in ['A1.png', 'A3a.png', 'A4.png']) {
        final run = runOf(picked, names);
        expect(framesOf(run), [
          ('A1.png', '1'),
          ('A3.png', '3'),
          ('A3a.png', '3a'),
          ('A3b.png', '3b'),
          ('A4.png', '4'),
        ], reason: picked);
        expect(run!.letters, isEmpty, reason: picked);
      }
      expect(framesOf(runOf('A3s.png', names)), [
        ('A1s.png', '1'),
        ('A3s.png', '3'),
      ]);
      expect(runOf('B3a.png', names), isNull);
      expect(framesOf(pictureRunAlone('B3a.png', letters: ReviseLetters.standard)), [('B3a.png', '3a')]);
    });

    test('but letters EVERY number has are another set\'s, which runs apart — '
        'and one slipped in there is still the others\'', () {
      const names = [
        'A1.png',
        'A2.png',
        'A3.png',
        'A1a.png',
        'A02a.png',
        'A3a.png',
        'A2b.png',
      ];
      final plain = runOf('A2b.png', names);
      expect(framesOf(plain), [
        ('A1.png', '1'),
        ('A2.png', '2'),
        ('A2b.png', '2b'),
        ('A3.png', '3'),
      ]);
      expect(plain!.letters, isEmpty);
      final apart = runOf('A02a.png', names);
      expect(framesOf(apart), [
        ('A1a.png', '1'),
        ('A02a.png', '2'),
        ('A3a.png', '3'),
      ]);
      expect(apart!.letters, 'a');
      const size = CanvasSize(width: 8, height: 8);
      expect(
        sameSizeRunOf(
          apart,
          'A1a.png',
          (file) => file == 'A3a.png' ? null : size,
        )!.letters,
        'a',
      );
      expect(plain, isNot(apart));
    });

    test('and a correction\'s letters are the work\'s own: read as none, they '
        'would be a cel\'s', () {
      const names = ['A1.png', 'A2.png', 'A3.png', 'A2z.png'];
      final own = ReviseLetters.standard.over(const {
        LayerRevise.animationDirector: ['s', 'z'],
      });
      expect(framesOf(runOf('A1.png', names, letters: own)), [
        ('A1.png', '1'),
        ('A2.png', '2'),
        ('A3.png', '3'),
      ]);
      expect(framesOf(runOf('A1.png', names)), [
        ('A1.png', '1'),
        ('A2.png', '2'),
        ('A2z.png', '2z'),
        ('A3.png', '3'),
      ]);
    });

    // ↩️`A2sk` was A's 2sk (판단 = 관제 2026-12-22: 「모르는 글자가 두 자
    // 이상이면 낀 셀이 아니라 제 줄로 선다」 — a suffix on the few numbers a
    // correction has must have a row to say in whose it is).
    test('🎯two letters or more nobody has are no cel\'s, on however few of the '
        'numbers: a set of their own, called by them', () {
      const names = ['A1.png', 'A2.png', 'A3.png', 'A1zz.png', 'A2zz.png'];
      expect(framesOf(runOf('A2.png', names)), [
        ('A1.png', '1'),
        ('A2.png', '2'),
        ('A3.png', '3'),
      ]);
      final set = runOf('A2zz.png', names);
      expect(framesOf(set), [('A1zz.png', '1'), ('A2zz.png', '2')]);
      expect(set!.letters, 'zz');

      final alone = pictureRunAlone(
        'A2zz.png',
        letters: ReviseLetters.standard,
      );
      expect(framesOf(alone), [('A2zz.png', '2')]);
      expect(alone!.letters, 'zz');
    });

    test('one number has nothing to say of the others: A1 and A1a are A\'s 1 '
        'and its 1a', () {
      expect(framesOf(runOf('A1.png', ['A1.png', 'A1a.png'])), [
        ('A1.png', '1'),
        ('A1a.png', '1a'),
      ]);
    });
  });

  // 🗣️(판단 = 관제 2026-12-22): 6 and 6a to 6i on a studio's column, of which
  // 6e came in as 6's 연출 correction (검증/서피스).
  test('🎯a corrector\'s letter that comes next of its number is a cel\'s — '
      'and beside the number alone a correction', () {
    final names = [
      'C5.png',
      for (final cel in ['', 'a', 'b', 'c', 'd', 'e', 'f']) 'C6$cel.png',
      'C7e.png',
      'C8r.png',
      'C8s.png',
      'C9d_.png',
      'C9e_s.png',
    ];
    final cels = [
      'C5.png',
      for (final cel in ['', 'a', 'b', 'c', 'd', 'e', 'f']) 'C6$cel.png',
      'C8r.png',
      'C8s.png',
    ];
    expect(filesOf(runOf('C5.png', names)), cels);
    expect(filesOf(runOf('C6e.png', names)), cels, reason: 'picked itself');
    expect(runOf('C7e.png', names), isNull);

    final read = lettersAmong(names, ReviseLetters.standard);
    expect(read('c6E.png').read('e'), isNull, reason: 'in either case');
    expect(read('Ｃ6ｅ.png').read('e'), isNull, reason: 'and width');
    expect(read('C9e_s.png').read('e'), isNull);
    expect(read('C9e_s.png').read('s'), LayerRevise.animationDirector);
    expect(read('C7e.png'), ReviseLetters.standard);
    expect(read('C6d.png'), ReviseLetters.standard);
  });

  test('a letter that comes next is a cel\'s whichever of its correction\'s '
      'it is, and the others stay its', () {
    const table = ReviseLetters({
      LayerRevise.animationDirector: ['s', 'x', 'sk'],
    });
    final read = lettersAmong(['A1.png', 'A1w.png', 'A1x.png'], table);

    expect(read('A1x.png').read('x'), isNull);
    expect(read('A1x.png').read('sk'), LayerRevise.animationDirector);
    expect(read('A2x.png').read('x'), LayerRevise.animationDirector);
  });

  test('the LAST number is the run\'s', () {
    final run = runOf('shot_012_0002.png', [
      'shot_012_0001.png',
      'shot_012_0002.png',
      'shot_013_0001.png',
    ]);

    expect(filesOf(run), ['shot_012_0001.png', 'shot_012_0002.png']);
  });

  test('a picture alone in its name runs with nothing — another extension '
      'is another name, a `_` name is no picture of a run (rule E), and a '
      'name with no number has none', () {
    const names = [
      'A1.png',
      'A2.jpg',
      '_BOOK2.png',
      '_BOOK3.png',
      'BG.png',
      'BG2.png',
    ];

    for (final picked in ['A1.png', '_BOOK2.png', 'BG.png']) {
      expect(runOf(picked, names), isNull, reason: picked);
    }
  });

  group('a run holds one size', () {
    final run = runOf('1.png', [
      '1.png',
      '2.png',
      '3.png',
      '4.png',
      '5.png',
    ])!;
    const small = CanvasSize(width: 8, height: 8);
    const large = CanvasSize(width: 16, height: 8);

    test('a picture of another size stops it — on the picked one\'s side, '
        'and stood alone it is no run', () {
      CanvasSize sizeOf(String file) => file == '3.png' ? large : small;

      expect(filesOf(sameSizeRunOf(run, '1.png', sizeOf)), ['1.png', '2.png']);
      expect(filesOf(sameSizeRunOf(run, '5.png', sizeOf)), ['4.png', '5.png']);
      expect(sameSizeRunOf(run, '3.png', sizeOf), isNull);
    });

    test('a picture whose size cannot be read holds none — it stops the run '
        'as another size does, and two of them are no run', () {
      CanvasSize? sizeOf(String file) =>
          file == '4.png' || file == '5.png' ? null : small;

      expect(filesOf(sameSizeRunOf(run, '2.png', sizeOf)), [
        '1.png',
        '2.png',
        '3.png',
      ]);
      expect(sameSizeRunOf(run, '5.png', sizeOf), isNull);
      expect(sameSizeRunOf(run, '4.png', sizeOf), isNull);
    });

    test('the two sides of a stop are two runs — what the window tells one '
        'picked run\'s layer from another by', () {
      CanvasSize sizeOf(String file) => file == '3.png' ? large : small;

      final before = sameSizeRunOf(run, '1.png', sizeOf)!;
      final after = sameSizeRunOf(run, '5.png', sizeOf)!;
      expect(after, isNot(before));
    });
  });
}
