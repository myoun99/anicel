import 'dart:collection';
import 'dart:io';

import 'package:anicel/src/models/import/picture_run.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/revise_letters.dart';
import 'package:anicel/src/services/import/picked_file_names.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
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
    among: PicturesTogether({
      for (final name in beside) name: 'C:/cut/02_原画/$name',
    }, work: work),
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
        among: PicturesTogether(beside, work: ReviseLetters.standard),
      );
      for (var i = 0; i < times; i += 1) {
        expect(names.run!.pictures, hasLength(2));
        expect(names.alone!.pictures.single.number, '1');
        expect(names.label, keyCorrected);
        expect(names.labelInARun, keyCorrected);
        expect(names.among.keysOf(names.run!), [
          'C:/cut/02_原画/A1s.png',
          'C:/cut/02_原画/A2s.png',
        ]);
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
    expect(
      each.among.keysOf(each.run!),
      same(each.among.keysOf(each.run!)),
    );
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
      LayerRevise.animationDirector: ['x'],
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

  group('the files handed in together', () {
    NamesHandedIn handed(
      List<String> paths, {
      Map<String, List<String>> folders = const {},
      List<String>? asked,
    }) => NamesHandedIn(
      paths,
      work: ReviseLetters.standard,
      listedIn: (folder) {
        asked?.add(folder);
        return folders[folder];
      },
    );

    List<String> runAt(NamesHandedIn names, String path) {
      final its = names.of(path);
      return [
        for (final picture in its.run?.pictures ?? const <RunPicture>[])
          its.among.at[picture.file]!,
      ];
    }

    test('🎯the pictures of a folder share the one run, and the folder is '
        'asked for once', () {
      final asked = <String>[];
      final files = [for (var i = 1; i <= 50; i += 1) 'C:/cut/A$i.png'];
      final names = handed(files, asked: asked);
      final run = names.of(files.first).run;
      expect(run!.pictures, hasLength(50));
      for (final file in files) {
        expect(names.of(file).run, same(run));
      }
      expect(asked, ['C:/cut']);
    });

    test('a folder\'s own come along, and those of another do not', () {
      const folders = {
        'C:/cut/A': ['1.png', '2.png', '3.png'],
      };
      const picked = ['C:/cut/A/1.png', 'C:/cut/B/1.png', 'C:/cut/B/4.png'];
      final names = handed(picked, folders: folders);
      expect(runAt(names, picked[0]), [
        for (final number in [1, 2, 3]) 'C:/cut/A/$number.png',
      ]);
      expect(runAt(names, picked[1]), [picked[1], picked[2]]);
      expect(runAt(handed(picked), picked[0]), isEmpty, reason: 'unlisted');
    });

    test('the app\'s own copies stand beside every other, whichever way it is '
        'asked — and a name twice is each one\'s own', () {
      final [two, three, again] = [
        for (final name in ['A2.png', 'A3.png', 'A3.png'])
          SessionScratch.freshOpenedCopy(name),
      ];
      const one = 'C:/cut/A1.png';
      final names = handed([one, two, three, again]);
      expect(runAt(names, one), [one, two, three]);
      expect(runAt(names, two), [one, two, three]);
      expect(names.of(two).run, same(names.of(three).run));
      final its = handed(
        [one, two, three, again],
        folders: {
          again.substring(0, again.lastIndexOf('/')): ['A3.png'],
        },
      );
      expect(runAt(its, again), [one, two, again]);
    });
  });

  test('⛔the import window reads no name by itself: every answer about one is '
      'asked of what was read once', () {
    const readers = [
      'labelOfPickedPicture(',
      'lettersAmong(',
      'PictureRunsAmong(',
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
