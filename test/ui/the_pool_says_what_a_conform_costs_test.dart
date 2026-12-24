import 'dart:async';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/services/media/project_media_sources.dart'
    show debugLayoutReadsOnThisIsolate;
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';
import '../helpers/staged_carry.dart';
import '../helpers/temp_dir.dart';

/// What the media pool's conform column reads, and the two laws under it:
/// the CACHE file answers first, and the map the panel draws is MEMOISED,
/// so a conform built after the panel last asked stays invisible until
/// something says the answer moved.
///
/// 🚨Neither had an observer before this file. The panel takes both
/// numbers as widget arguments, so the session-side query was reachable
/// only through a running app — deleting its body left every suite green,
/// which is exactly the shape [[adversarial-verify-is-not-optional]]
/// calls evidence of nothing.
void main() {
  late Directory directory;
  late EditorSessionManager session;
  late String sourcePath;
  final planted = <String>[];

  setUp(() {
    directory = Directory.systemTemp.createTempSync('qa_conform_size_');
    sourcePath = '${directory.path.replaceAll('\\', '/')}/take.wav';
    File(sourcePath).writeAsBytesSync(List<int>.filled(2048, 7));
    session = EditorSessionManager(initialProject: createDefaultProject());
  });

  tearDown(() {
    session.dispose();
    for (final path in planted) {
      try {
        File(path).deleteSync();
      } on Object {
        // Already gone: one case deletes it on purpose.
      }
    }
    planted.clear();
    deleteTempQuietly(directory);
  });

  /// A conform of [bytes] bytes where the cache would put one, under the
  /// PLAIN spelling — a build with no engine writes that one.
  String plantConform(int bytes) {
    final base = session.projectFile.conformPathFor(sourcePath)!;
    final onDisk = mediaFramedOrPlainPaths(base).last;
    final file = File(onDisk)..parent.createSync(recursive: true);
    file.writeAsBytesSync(List<int>.filled(bytes, 3));
    planted.add(onDisk);
    return onDisk;
  }

  test('a conform on disk answers with what it takes, and no conform '
      'answers nothing', () {
    expect(
      session.projectFile.conformStoredBytesFor(sourcePath),
      isNull,
      reason: 'a sound nobody has conformed costs no disk yet',
    );
    final onDisk = plantConform(1234);
    expect(session.projectFile.conformStoredBytesFor(sourcePath), 1234);
    File(onDisk).deleteSync();
    expect(session.projectFile.conformStoredBytesFor(sourcePath), isNull);
  });

  test('a carried asset reports what its STAGED copy takes, which is the '
      'size the disk actually lost', () async {
    await session.mediaPool.addMediaAssets([sourcePath], carried: true);
    final staged = stagedCopyIn(session, sourcePath)!;
    expect(
      session.projectFile.mediaStoredBytesFor(sourcePath),
      staged.storedLength,
      reason:
          '유저 2026-08-30: 「아무튼 실제크기」 — not the length the file had '
          'when it was registered',
    );
    expect(session.projectFile.mediaStoredBytes, {
      sourcePath: staged.storedLength,
    });
  });

  test('the map the panel draws is memoised, and only an invalidation '
      'lets a freshly built conform into it', () async {
    await session.mediaPool.addMediaAssets([sourcePath]);
    expect(session.projectFile.conformStoredBytes, isEmpty);
    plantConform(4096);
    expect(
      session.projectFile.conformStoredBytes,
      isEmpty,
      reason:
          'a row must not stat the disk to draw itself — the map is held '
          'until something says it moved',
    );
    session.projectFile.invalidateConformStoredBytes();
    expect(session.projectFile.conformStoredBytes, {sourcePath: 4096});
  });

  group('what only the project file holds', () {
    /// The sound and its conform saved, and both gone from everywhere else
    /// — and what the sound took, as it was carried.
    Future<int> saved() async {
      await session.mediaPool.addMediaAssets([sourcePath], carried: true);
      final took = stagedCopyIn(session, sourcePath)!.storedLength;
      final conform = plantConform(4096);
      await session.projectDoor.saveProjectToFile(
        '${directory.path}/project.anicel',
        asked: SaveAsked.byAPerson,
      );
      File(conform).deleteSync();
      expect(
        stagedCopyIn(session, sourcePath),
        isNull,
        reason: 'premise: the save took it',
      );
      return took;
    }

    test('🚨 its sizes are read on a worker, and told as they come — the '
        'first panel drawn after a save is drawn under the next '
        'stroke', () async {
      final took = await saved();
      debugWorkersRunHere = false;
      addTearDown(() => debugWorkersRunHere = true);
      final file = session.projectFile;
      final reads = debugLayoutReadsOnThisIsolate;
      final told = Completer<void>();
      file.storedBytesRead.addListener(told.complete);

      expect(file.mediaStoredBytes, isEmpty);
      expect(file.conformStoredBytes, isEmpty);
      await told.future;

      expect(file.mediaStoredBytes, {sourcePath: took});
      expect(file.conformStoredBytes, {sourcePath: 4096});
      expect(debugLayoutReadsOnThisIsolate, reads);
    });

    test('a read the file has moved on from is dropped — it may come after '
        'the one that follows it', () async {
      final took = await saved();
      final file = session.projectFile;
      var told = 0;
      file.storedBytesRead.addListener(() => told += 1);
      file
        ..mediaStoredBytes
        ..bindToOpenedFile(
          file.path!,
          mediaInFile: file.mediaInFile,
          fontsInFile: const {},
          unsaved: false,
        );
      await pumpEventQueue();
      expect(told, 0);

      file.mediaStoredBytes;
      await pumpEventQueue();
      expect(told, 1);
      expect(file.mediaStoredBytes, {sourcePath: took});
    });

    test('they stand while a later save\'s are read, and are read once a '
        'save', () async {
      final took = await saved();
      final file = session.projectFile;
      var told = 0;
      file.storedBytesRead.addListener(() => told += 1);
      file.mediaStoredBytes;
      await pumpEventQueue();
      expect(file.mediaStoredBytes, {sourcePath: took}, reason: 'premise');

      await session.projectDoor.saveProjectToFile(
        file.path!,
        asked: SaveAsked.byAPerson,
      );
      expect(file.mediaStoredBytes, {sourcePath: took});
      file
        ..mediaStoredBytes
        ..conformStoredBytes;
      await pumpEventQueue();
      expect(told, 2);
      expect(file.mediaStoredBytes, {sourcePath: took});
      expect(file.conformStoredBytes, {sourcePath: 4096});
    });
  });
}
