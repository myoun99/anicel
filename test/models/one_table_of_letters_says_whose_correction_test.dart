import 'package:anicel/src/models/import/cut_folder_parse.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:flutter_test/flutter_test.dart';

/// ONE TABLE OF LETTERS, READ BOTH WAYS ([ReviseLetters]): a cel that goes
/// out under a correction's letters comes in again wearing its label
/// (the-suffix-can-be-the-process-label, 관제 2026-12-20: 「들일 때 읽는
/// 글자표와 내보낼 때 붙이는 표는 같은 하나여야 합니다」).
void main() {
  const letters = ReviseLetters.standard;

  test('🎯every correction has letters of its own, and a cel named by them '
      'comes in wearing its label — after an underscore too', () {
    expect(
      {for (final revise in LayerRevise.values) letters.of(revise)},
      hasLength(LayerRevise.values.length),
      reason: 'no two alike',
    );
    for (final revise in LayerRevise.values) {
      final own = letters.of(revise);
      expect(own, isNotEmpty, reason: revise.jsonValue);
      for (final name in ['A1$own.png', 'A1_$own.png', 'a12$own.png']) {
        expect(
          labelOfPickedPicture(name, folderName: 'csm_13_074_gen'),
          LayerMark(process: LayerProcess.key, revise: revise),
          reason: name,
        );
      }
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
      for (final revise in [LayerRevise.direction]) revise: 'EN',
    });
    final own = read();
    expect(own.of(LayerRevise.direction), 'EN');
    expect(own.read('en'), LayerRevise.direction);
    expect(own.of(LayerRevise.director), isEmpty);
    expect(own, read());
    expect(own.hashCode, read().hashCode);
    expect(own, isNot(letters));
  });
}
