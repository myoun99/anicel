import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/persistence/worker_file_reads.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/temp_dir.dart';

/// `AppFile` stands where `dart:io` stood in every reader and writer of the
/// app (card the-app-halts-for-two-seconds-just-after-the-pen-is-down,
/// 2026-12-25): the same file at the same path, the same places in it, and
/// a refusal of the same kind and number — a save tells a full disk, a file
/// another program holds and one that went by them.
void main() {
  late Directory folder;
  late String path;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-app-file-');
    path = '${folder.path}${Platform.pathSeparator}a.bin';
  });
  tearDown(() => deleteTempQuietly(folder));

  test('a file is found by any name dart:io finds it by', () {
    final deep = [folder.path, for (var n = 0; n < 8; n += 1) 'b' * 40];
    final names = [
      '컷 12 그림',
      '原画・動画',
      'a 🎬 b',
      'e\u0301',
      [...deep, 'past the old limit'].join(Platform.pathSeparator),
    ];
    Directory(deep.join(Platform.pathSeparator)).createSync(recursive: true);
    for (final name in names) {
      final at = File(name).isAbsolute
          ? name
          : '${folder.path}${Platform.pathSeparator}$name';
      AppFile.writeAsStringSync(at, name);
      expect(File(at).readAsStringSync(), name);
      expect(AppFile.readAsStringSync(at), name);
    }
    expect(names.last.length, greaterThan(300));
  });

  test('it is read and written by the places dart:io has', () {
    final mine = AppFile.openSync(path, mode: FileMode.write);
    final theirs = File('$path.io').openSync(mode: FileMode.write);
    // Longer than what passes through at once, and no two of its thousands
    // alike.
    final long = Uint8List.sublistView(
      Uint32List.fromList([for (var n = 0; n < 200000; n += 1) n * 2654435]),
    );
    void same(Object? Function() here, Object? Function() there) {
      expect(here(), there());
      expect(mine.positionSync(), theirs.positionSync());
      expect(mine.lengthSync(), theirs.lengthSync());
    }

    void asked(void Function() here, void Function() there) {
      here();
      there();
      same(() => null, () => null);
    }

    asked(() => mine.writeFromSync(long), () => theirs.writeFromSync(long));
    asked(
      () => mine.writeFromSync([1, 2, 3, 4], 1, 3),
      () => theirs.writeFromSync([1, 2, 3, 4], 1, 3),
    );
    asked(() => mine.setPositionSync(5), () => theirs.setPositionSync(5));
    same(() => mine.readSync(700000), () => theirs.readSync(700000));
    same(() => mine.readSync(700000), () => theirs.readSync(700000));
    same(() => mine.readSync(1), () => theirs.readSync(1));
    asked(() => mine.setPositionSync(9), () => theirs.setPositionSync(9));
    final into = List.filled(8, 0);
    final intoTheirs = List.filled(8, 0);
    same(
      () => mine.readIntoSync(into, 2, 6),
      () => theirs.readIntoSync(intoTheirs, 2, 6),
    );
    expect(into, intoTheirs);
    asked(() => mine.truncateSync(64), () {
      theirs
        ..truncateSync(64)
        ..setPositionSync(64);
    });
    asked(() => mine.writeFromSync([9]), () => theirs.writeFromSync([9]));
    mine
      ..flushSync()
      ..closeSync();
    theirs.closeSync();
    expect(File(path).readAsBytesSync(), File('$path.io').readAsBytesSync());

    AppFile.openSync(path, mode: FileMode.append)
      ..writeFromSync([7])
      ..closeSync();
    expect(AppFile.readAsBytesSync(path).last, 7);
    expect(AppFile.readAsBytesSync(path), hasLength(66));
  });

  // A whole save reads a cel of this size for each it keeps, and took half
  // as long again while the list was filled a room at a time.
  test('a list as long as a cel is read in one go', () {
    AppFile.writeAsBytesSync(path, Uint8List(440 * 1024)..last = 7);
    final file = AppFile.openSync(path);
    addTearDown(file.closeSync);
    var reads = 0;
    AppFile.debugWaitsHere = (_) => reads += 1;
    addTearDown(() => AppFile.debugWaitsHere = null);
    expect(file.readSync(440 * 1024).last, 7);
    expect(reads, 1);
    expect(file.readAtSync(1024, 440 * 1024), hasLength(439 * 1024));
    expect(reads, 2);
  });

  // A file the OS writes as it is read says it has none.
  test('a file longer than it says is read whole', () {
    const says = '/proc/version';
    expect(AppFile.readAsStringSync(says), File(says).readAsStringSync());
    expect(AppFile.readAsStringSync(says), isNotEmpty);
  }, skip: !Platform.isLinux);

  test('a stretch read into a block is as long as the file goes', () {
    AppFile.writeAsBytesSync(path, [for (var n = 0; n < 9; n += 1) n]);
    for (final (length, read) in [(4, [5, 6, 7, 8]), (99, [5, 6, 7, 8])]) {
      final block = ReadBlock.readHere(path, 5, length);
      expect(block.bytes, read);
      block.giveBack();
    }
    final past = ReadBlock.readHere(path, 40, 4);
    expect(past.length, 0);
    past.giveBack();
  });

  test('what it refuses, it refuses as dart:io does', () {
    void refusedAlike(void Function() here, void Function() there) {
      FileSystemException by(void Function() asked) {
        try {
          asked();
        } on FileSystemException catch (refused) {
          return refused;
        }
        fail('nothing was refused');
      }

      final mine = by(here);
      final theirs = by(there);
      expect(mine.runtimeType, theirs.runtimeType);
      expect(mine.osError?.errorCode, theirs.osError?.errorCode);
      expect(mine.path, theirs.path);
      expect(mine.osError?.message == '', theirs.osError?.message == '');
    }

    final gone = '${folder.path}${Platform.pathSeparator}gone';
    refusedAlike(
      () => AppFile.openSync(gone),
      () => File(gone).openSync(),
    );
    final under = '$gone${Platform.pathSeparator}under';
    refusedAlike(
      () => AppFile.writeAsStringSync(under, ''),
      () => File(under).writeAsStringSync(''),
    );
    refusedAlike(
      () => AppFile.openSync(folder.path, mode: FileMode.write),
      () => File(folder.path).openSync(mode: FileMode.write),
    );

    File(path).writeAsBytesSync([0xff, 0xfe]);
    expect(
      () => AppFile.readAsStringSync(path),
      throwsA(isA<FileSystemException>()),
    );
    final closed = AppFile.openSync(path)..closeSync();
    expect(() => closed.readSync(1), throwsA(isA<FileSystemException>()));
    expect(closed.closeSync, throwsA(isA<FileSystemException>()));

    final readOnly = AppFile.openSync(path);
    expect(
      () => readOnly.writeFromSync([1]),
      throwsA(isA<FileSystemException>()),
    );
    readOnly.closeSync();
  });

  test('a file open here is one another opens, and on Windows none takes '
      'away', () {
    File(path).writeAsBytesSync([1, 2, 3]);
    final mine = AppFile.openSync(path);
    final written = File(path).openSync(mode: FileMode.append)
      ..writeFromSync([4])
      ..closeSync();
    expect(written.path, path);
    expect(mine.readSync(9), [1, 2, 3, 4]);
    if (Platform.isWindows) {
      expect(
        () => File(path).renameSync('$path.away'),
        throwsA(isA<FileSystemException>()),
      );
    }
    mine.closeSync();
    File(path).renameSync('$path.away');
  });
}
