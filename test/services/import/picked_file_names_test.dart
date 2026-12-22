import 'dart:collection';
import 'dart:io';

import 'package:anicel/src/models/import/picture_run.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:anicel/src/services/import/picked_file_names.dart';
import 'package:flutter_test/flutter_test.dart';

/// WHAT A PICKED FILE'S NAMES SAY IS WORKED OUT ONCE (card
/// the-import-window-reads-every-name-again-for-every-row): the readers of a
/// name have tests of their own, so these are of what this puts together.
void main() {
  PickedFileNames names(
    String path, {
    List<String> beside = const [],
    ReviseLetters work = ReviseLetters.standard,
  }) => PickedFileNames(
    path,
    beside: {for (final name in beside) name: 'C:/cut/02_原画/$name'},
    work: work,
  );

  const key = LayerMark(process: LayerProcess.key);
  const keyCorrected = LayerMark(
    process: LayerProcess.key,
    revise: LayerRevise.animationDirector,
  );

  test('🎯asked over and over, the names beside a picture are read as often '
      'as asked once', () {
    int readsOf(int times) {
      final beside = _CountedNames({
        for (final name in ['A1s.png', 'A2s.png', 'A3.png'])
          name: 'C:/cut/02_原画/$name',
      });
      final names = PickedFileNames(
        'C:/cut/02_原画/A1s.png',
        beside: beside,
        work: ReviseLetters.standard,
      );
      for (var i = 0; i < times; i += 1) {
        expect(names.run!.pictures, hasLength(2));
        expect(names.alone!.pictures.single.number, '1');
        expect(names.label, keyCorrected);
        expect(names.labelInARun, keyCorrected);
        expect(names.rowOf(names.run!), 'As');
        expect(names.rowOf(names.alone!), 'As');
        expect(
          names.inWork(names.work, mark: keyCorrected, run: names.run).row,
          'A',
        );
      }
      return beside.reads;
    }

    expect(readsOf(50), readsOf(1));

    final each = names('C:/cut/A1.png', beside: ['A1.png', 'A2.png']);
    expect(each.rowOf(each.run!), same(each.rowOf(each.run!)));
  });

  test('a row called by letters every picture of its run has keeps them, and '
      'the picture alone has them in its frame', () {
    final each = names(
      'C:/cut/02_原画/A1a.png',
      beside: ['A1.png', 'A2.png', 'A1a.png', 'A2a.png'],
    );
    expect(each.run!.letters, 'a');
    expect(each.rowOf(each.run!), 'Aa');
    expect(each.rowOf(each.alone!), 'A');
    expect(each.alone!.pictures.single.number, '1a');
  });

  test('in a work of other letters a correction is read by those', () {
    final work = ReviseLetters.standard.over(const {
      LayerRevise.animationDirector: 'x',
    });
    PictureNames corrected(PickedFileNames names, ReviseLetters table) =>
        names.inWork(table, mark: keyCorrected);

    final x = names('C:/cut/02_原画/A1x.png', work: work);
    expect(x.label, keyCorrected);
    expect(corrected(x, work), (row: 'A', frame: '1'));
    expect(
      corrected(x, ReviseLetters.standard),
      (row: 'A', frame: '1x'),
      reason: 'a cel slipped in, where x is nobody\'s',
    );
    expect(x.lettersOf(ReviseLetters.standard), ReviseLetters.standard);
  });

  test('a file that is no picture runs with none, and is none alone', () {
    final movie = names(
      'C:/cut/02_原画/A1.mp4',
      beside: ['A1.mp4', 'A2.mp4'],
    );
    expect(movie.run, isNull);
    expect(movie.alone, isNull);
  });

  test('where the names say no label, a run is born with one', () {
    final plain = names('C:/cut/A1.png', beside: ['A1.png', 'A2.png']);
    expect(plain.label, LayerMark.none);
    expect(plain.labelInARun, isNot(LayerMark.none));
    expect(names('C:/cut/02_原画/A1.png').labelInARun, key);
  });

  test('⛔the import window reads no name by itself: every answer about one is '
      'asked of what was read once', () {
    const readers = [
      'labelOfPickedPicture(',
      'lettersAmong(',
      'pictureRunOf(',
      'pictureRunAlone(',
      'pictureNamesOf(',
    ];
    final window = Directory('lib/src/ui/import')
        .listSync()
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(window, isNotEmpty);
    expect([
      for (final file in window)
        for (final line in file.readAsLinesSync())
          if (!line.trimLeft().startsWith('//'))
            for (final reader in readers)
              if (line.contains(reader)) '${file.path}: $line',
    ], isEmpty);
    expect(
      readers.where(
        File(
          'lib/src/services/import/picked_file_names.dart',
        ).readAsStringSync().contains,
      ),
      readers,
      reason: 'the readers are called so',
    );
  });
}

/// The names beside a picture, counted as they are read.
final class _CountedNames extends MapView<String, String> {
  _CountedNames(super.names);

  int reads = 0;

  @override
  Iterable<String> get keys {
    reads += 1;
    return super.keys;
  }
}
