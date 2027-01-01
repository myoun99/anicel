import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/byte_needle.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/project_media_sources.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/media_pool.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★**A CARRIED FILE IS READ AS IT WAS CARRIED, OR NOT AT ALL.**
///
/// 유저 2026-11-04: 「품은거는 항상 뭘하든 품은 데이터를 읽는것임」. Where the
/// kept bytes are gone — a staged copy lost before the first save — the file
/// they were taken from is read for them; and it was read whatever it had
/// become, and saved as what had been carried (card
/// a-lost-kept-copy-is-read-from-an-original-that-has-changed).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late EditorSessionManager session;
  late MediaPool pool;

  setUp(() {
    root = Directory.systemTemp.createTempSync('anicel-lost-carry');
    session = EditorSessionManager(
      initialProject: createDefaultProject(),
      mediaStagingStore: MediaStagingStore(
        directoryPath: '${root.path}/Staged',
      ),
    );
    pool = session.mediaPool;
  });

  tearDown(() {
    session.dispose();
    deleteTempQuietly(root);
  });

  final then = DateTime(2026, 3, 4, 5, 6, 8);

  /// A file called [name] of [length] bytes of [fill], last changed at [at].
  String aFile(String name, {int length = 4096, int fill = 7, DateTime? at}) {
    final path = '${root.path}/$name'.replaceAll(r'\', '/');
    File(path)
      ..writeAsBytesSync(Uint8List(length)..fillRange(0, length, fill))
      ..setLastModifiedSync(at ?? then);
    return path;
  }

  void lose(String path) =>
      File(stagedCopyIn(session, path)!.path).deleteSync();

  /// What every reader of [path] is handed, one for each door.
  Future<List<MediaByteSource>> read(String path) async {
    final held = await session.projectFile.holdMediaBytes(path);
    held.release();
    return [
      held.source,
      await session.projectFile.mediaByteSourceFor(path),
      (await session.projectFile.soundBytesFor(path)).source,
    ];
  }

  /// The archive [file] without its [entry]: under a name no reader looks
  /// for, wherever the archive spells it.
  void loseTheEntry(String file, String entry) {
    final bytes = File(file).readAsBytesSync();
    final name = entry.codeUnits;
    var spelled = 0;
    for (var at = 0; at + name.length <= bytes.length; at += 1) {
      if (bytesAreAt(bytes, name, at)) {
        bytes[at] = 'x'.codeUnitAt(0);
        spelled += 1;
      }
    }
    expect(spelled, 2, reason: '⛔전제: its own header, and the directory');
    File(file).writeAsBytesSync(bytes);
  }

  Future<bool> savedWith(String path) async {
    final file = '${root.path}/scene.anicel';
    await session.projectDoor.saveProjectToFile(
      file,
      asked: SaveAsked.byAPerson,
    );
    final layout = projectFileAsRead(file)!.layout;
    return anicelMediaEntryNames(
      carryIn(session, path)!,
    ).any((name) => layout.entryNamed(name) != null);
  }

  for (final (what, become, stands) in [
    ('as it was', (String name) {}, true),
    (
      'longer',
      (String name) => aFile(name, length: 5000),
      false,
    ),
    (
      'as long, written later',
      (String name) =>
          aFile(name, fill: 9, at: then.add(const Duration(minutes: 1))),
      false,
    ),
  ]) {
    test('🎯its copy lost, the original $what: '
        '${stands ? 'read and saved for it' : 'neither read nor saved, and '
              'the file is missing'}', () async {
      final path = aFile('board.png');
      await pool.importMediaFiles([path], copyIntoProject: true);
      become('board.png');
      lose(path);

      for (final source in await read(path)) {
        if (stands) {
          expect(source.readSync(), Uint8List(4096)..fillRange(0, 4096, 7));
        } else {
          expect(source.existsSync(), isFalse);
          expect(source.readSync, throwsA(isA<FileSystemException>()));
          await expectLater(source.read(), throwsA(isA<FileSystemException>()));
        }
      }
      await pool.refreshMediaExistence();
      expect(pool.missingMediaPaths, stands ? isEmpty : {path});
      expect(await savedWith(path), stands);
    });
  }

  // The verifier's file (12-31): the pool said the project held it, for so
  // the document says, and the save, which reads the file, refused — every
  // one, under any name, and nothing drawn since could be kept.
  for (final (what, become, stands) in [
    ('as it was', (String path) {}, true),
    ('longer', (String path) => aFile('board.png', length: 5000), false),
    ('gone', (String path) => File(path).deleteSync(), false),
  ]) {
    test('🎯a project whose file lost the copy it says it holds, the original '
        '$what: ${stands ? 'read and saved for it' : 'the file is missing'}, '
        'and every save is made', () async {
      final path = aFile('board.png');
      await pool.importMediaFiles([path], copyIntoProject: true);
      expect(await savedWith(path), isTrue, reason: '⛔전제');
      final file = '${root.path}/scene.anicel';
      final entry = session.projectFile.mediaInFile.single;
      session.dispose();
      loseTheEntry(file, entry);
      become(path);

      session = await openedSession(file);
      pool = session.mediaPool;
      await pool.refreshMediaExistence();
      expect(pool.missingMediaPaths, stands ? isEmpty : {path});
      expect(session.projectFile.projectHoldsMediaBytes(path), isFalse);

      drawOnCurrentFrame(session);
      expect(await savedWith(path), stands);
      final elsewhere = '${root.path}/elsewhere.anicel';
      await session.projectDoor.saveProjectToFile(
        elsewhere,
        asked: SaveAsked.byAPerson,
      );
      for (final saved in [file, elsewhere]) {
        final again = await openedSession(saved);
        addTearDown(again.dispose);
        expect(
          again.renderCaches.brushFrameStore.fileCelKeys,
          hasLength(1),
          reason: 'what was drawn since is in $saved',
        );
        expect(again.projectFile.projectHoldsMediaBytes(path), stands);
      }
    });
  }

  test('its copy there, the original may be anything, and is not asked '
      'what it is', () async {
    final path = aFile('board.png');
    final linked = aFile('linked.png');
    await pool.importMediaFiles([path], copyIntoProject: true);
    await pool.importMediaFiles([linked], copyIntoProject: false);
    aFile('board.png', length: 5000);
    aFile('linked.png', at: then.add(const Duration(days: 1)));

    // Asked no worker, a sweep has answered as it was asked for.
    await pool.refreshMediaExistence();
    aFile('linked.png', at: then);
    pool.debugMediaFileExists = (path) => File(path).existsSync();
    unawaited(pool.refreshMediaExistence());
    expect(pool.mediaModifiedTimes[linked], then);
    pool.debugMediaFileExists = null;

    await pool.refreshMediaExistence();
    expect(pool.missingMediaPaths, isEmpty);
    expect(await savedWith(path), isTrue);
    for (final source in await read(path)) {
      expect(source.readSync(), Uint8List(4096)..fillRange(0, 4096, 7));
    }
  });

  test('a file pointed at is read as it is', () async {
    final path = aFile('board.png');
    await pool.importMediaFiles([path], copyIntoProject: false);
    aFile('board.png', length: 5000);

    await pool.refreshMediaExistence();
    expect(pool.missingMediaPaths, isEmpty);
    for (final source in await read(path)) {
      expect(source.lengthSync(), 5000);
    }
  });

  test('one carried after it changed is the file it was then', () async {
    final path = aFile('board.png');
    await pool.importMediaFiles([path], copyIntoProject: false);
    aFile('board.png', length: 5000, at: then.add(const Duration(hours: 1)));
    await pool.promoteMediaAssetsIntoProject({path});
    lose(path);

    for (final source in await read(path)) {
      expect(source.lengthSync(), 5000);
    }
  });

  test('one found again elsewhere, by what it holds, is read there', () async {
    final path = aFile('board.png');
    await pool.importMediaFiles([path], copyIntoProject: true);
    lose(path);
    File(path).deleteSync();
    final moved = aFile('moved.png', at: then.add(const Duration(days: 1)));

    pool.relinkMediaAssets({path: moved});
    for (final source in await read(moved)) {
      expect(source.lengthSync(), 4096);
    }
    session.historyManager.undo();
    expect(
      session.repository.requireProject().mediaAssetByPath(path)!.keptFrom,
      (length: 4096, modified: then),
    );
  });

  group('what was written down of it', () {
    final now = (bytes: 10, written: then);

    for (final (what, kept, same) in <(String, KeptFrom?, bool)>[
      ('both', (length: 10, modified: then), true),
      ('nothing', (length: null, modified: null), true),
      ('nowhere', null, true),
      ('another length', (length: 11, modified: then), false),
      (
        'a date a cloud kept to two seconds',
        (length: 10, modified: then.add(const Duration(seconds: 2))),
        true,
      ),
      (
        'a date after that',
        (length: 10, modified: then.add(const Duration(seconds: 3))),
        false,
      ),
      (
        'a date before it',
        (length: 10, modified: then.subtract(const Duration(seconds: 3))),
        false,
      ),
    ]) {
      test('$what: ${same ? 'the same file' : 'another'}', () {
        expect(stillTheFileKept(now, kept), same);
      });
    }

    test('a piece\'s date is its source\'s, and says nothing of it', () {
      final piece = MediaAsset(
        path: 'staged/piece.mp4',
        name: 'piece',
        kind: MediaAssetKind.video,
        sourcePath: 'movie.mp4',
        carriedAs: (
          token: mediaCarryNamed('staged/piece.mp4', 'c1'),
          modified: then,
        ),
      );
      expect(piece.keptFrom, (length: null, modified: null));
    });
  });
}
