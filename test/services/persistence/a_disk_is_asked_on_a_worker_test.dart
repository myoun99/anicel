import 'dart:io';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/services/persistence/asked_of_the_disk.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// Card a-file-on-a-machine-that-does-not-answer-stands-the-app: Windows
/// waits 21 s for a machine that does not answer, and what the app asked of
/// a file there it asked on the thread that draws.
///
/// `IOOverrides` reach this isolate alone: an answer that is the disk's,
/// with every ask of this isolate's refused, is a worker's.
void main() {
  late Directory dir;
  late bool corpus;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-asked');
    corpus = debugWorkersRunHere;
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = corpus;
    deleteTempQuietly(dir);
  });

  String at(String name) => '${dir.path}/$name';

  Future<T> offThisIsolate<T>(Future<T> Function() ask) => IOOverrides.runZoned(
    ask,
    createFile: (path) => fail('$path was asked for here'),
    createDirectory: (path) => fail('$path was asked for here'),
    statSync: (path) => fail('$path was asked for here'),
    fseGetTypeSync: (path, _) => fail('$path was asked for here'),
    fseGetType: (path, _) => fail('$path was asked for here'),
  );

  test('whether files are there, and when they were written', () async {
    File(at('here.png')).writeAsBytesSync([1]);
    Directory(at('folder')).createSync();
    final written = File(at('here.png')).lastModifiedSync();

    final (:there, :one, :none) = await offThisIsolate(
      () async => (
        there: await filesThere([
          for (final name in ['here.png', 'gone.png', 'folder']) at(name),
        ]),
        one: await fileIsThere(at('here.png')),
        none: await fileIsThere(at('gone.png')),
      ),
    );

    expect(there, {at('here.png'): written});
    expect((one, none), (true, false));
  });

  test('how long each file is, and when it was written — of a file that is '
      'there, and of no folder', () async {
    File(at('here.png')).writeAsBytesSync(List.filled(1234, 7));
    File(at('here.png')).setLastModifiedSync(DateTime(2026, 3, 7, 12));
    Directory(at('folder')).createSync();

    final weighed = await offThisIsolate(
      () => filesWeighed([
        for (final name in ['here.png', 'gone.png', 'folder']) at(name),
      ]),
    );

    expect(weighed, {
      at('here.png'): (bytes: 1234, written: DateTime(2026, 3, 7, 12)),
    });
  });

  test('the files of a folder, and none of the folders in it — or nothing '
      'said of one that cannot be listed', () async {
    File(at('A1.png')).writeAsBytesSync([1]);
    Directory(at('inner')).createSync();
    File(at('inner/A2.png')).writeAsBytesSync([1]);

    final (:listed, :unlisted) = await offThisIsolate(
      () async => (
        listed: await filesListedIn(dir.path),
        unlisted: await filesListedIn(at('gone')),
      ),
    );

    expect(
      [for (final path in listed!) path.replaceAll(r'\', '/')],
      [at('A1.png').replaceAll(r'\', '/')],
    );
    expect(unlisted, isNull);
  });

  test('what was handed over: each a folder or a file, in the order it came, '
      'spelled as a pick is', () async {
    Directory(at('cut')).createSync();
    File(at('A1.png')).writeAsBytesSync([1]);

    final handed = await offThisIsolate(
      () => handedPaths([at('A1.png'), at('cut'), at('gone.png')]),
    );

    expect(
      [for (final grant in handed) (grant.path, grant.kind)],
      [
        for (final (name, kind) in [
          ('A1.png', GrantKind.file),
          ('cut', GrantKind.folder),
          ('gone.png', GrantKind.file),
        ])
          (at(name).replaceAll(r'\', '/'), kind),
      ],
    );
  });
}
