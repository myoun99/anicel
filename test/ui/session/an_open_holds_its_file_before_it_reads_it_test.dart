import 'dart:io';

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart'
    show MaterializeCancelled;
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★A PROJECT'S FILE IS OPENED ONCE, BY A WORKER, AND HELD FROM BEFORE
/// IT IS READ.
///
/// card opening-a-project-opens-its-file-on-the-screens-thread (2026-12-27):
/// the thread that draws opened the file a worker had just opened, read and
/// let go of, and nothing kept it from being taken away between the two.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final files = OpenProjectFile.instance;
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-open-holds');
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    files.releaseAll();
    deleteTempQuietly(directory);
  });

  String at(String name) => normalizedMediaPath('${directory.path}/$name');

  /// A project of one painted row saved as [name], and no more held.
  Future<String> aFile(String name) async {
    final session = sessionOf((s) => drawingRow(s, [6]));
    await session.projectDoor.saveProjectToFile(
      at(name),
      asked: SaveAsked.byAPerson,
    );
    files.releaseAll();
    return at(name);
  }

  test('🎯it opens, stands in its session and is held with the thread that '
      'draws waiting for no disk', () async {
    final path = await aFile('p.anicel');
    final waits = <String>[];
    AppFile.debugWaitsHere = waits.add;

    final opened = await openedSession(path);
    addTearDown(opened.dispose);

    expect(waits, isEmpty);
    expect(files.heldPaths, [path]);
    expect(
      opened.renderCaches.brushFrameStore.filesReadFrom,
      {path},
      reason: 'LIVENESS: its cels are in the file',
    );
  });

  test('it is held while it is read', () async {
    final path = await aFile('p.anicel');
    final held = <bool>[];

    await readProjectFile(path, onRead: (_) => held.add(files.isHolding(path)));

    expect(held, isNotEmpty, reason: '⛔premise: it says how far it is');
    expect(held, everyElement(isTrue));
  });

  test('🚨it is read through what is held, whatever has its name by then — '
      'opened no second time', () async {
    final moved = await aFile('p.anicel');
    final gone = at('gone.anicel');
    // No file has the name: a reader that opened it by that would be
    // refused.
    files.debugHoldAs(moved, gone);

    final read = await readProjectFile(gone);

    expect(read.project.tracks, isNotEmpty);
    expect(files.isHolding(gone), isTrue);
  });

  test('one that is cancelled lets go of it', () async {
    final path = await aFile('p.anicel');

    await expectLater(
      readProjectFile(path, isCancelled: () => true),
      throwsA(isA<MaterializeCancelled>()),
    );

    expect(files.heldPaths, isEmpty);
    File(path).deleteSync();
  });

  test('⛔but not of one that was held before it', () async {
    final path = await aFile('p.anicel');
    files.hold(path);

    await expectLater(
      readProjectFile(path, isCancelled: () => true),
      throwsA(isA<MaterializeCancelled>()),
    );

    expect(files.heldPaths, [path]);
  });

  test('a file that is no project, or is not there, is refused and not '
      'held', () async {
    final other = at('other.anicel');
    File(other).writeAsStringSync('not a project');

    await expectLater(readProjectFile(other), throwsFormatException);
    await expectLater(
      readProjectFile(at('nowhere.anicel')),
      throwsA(isA<FileSystemException>()),
    );

    expect(files.heldPaths, isEmpty);
    File(other).deleteSync();
  });
}
