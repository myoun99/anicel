import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/font_face_facts.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_font_file.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/audio/wav16_header.dart' show wav16Bytes;
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/media/media_byte_source.dart'
    show MediaFileBytes;
import 'package:anicel/src/services/media/save_carries.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart'
    show FolderPicker;
import 'package:anicel/src/services/persistence/media_blob_codec.dart'
    show mediaFramedOrPlainPaths;
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/services/persistence/save_failure.dart';
import 'package:anicel/src/services/persistence/worker_file_reads.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/temp_dir.dart';

/// A room that says when a save's question has been put — the turn the
/// answer is being looked for in.
class _RoomThatSays extends MediaStagingStore {
  _RoomThatSays({super.directoryPath});

  void Function()? whenAsked;

  @override
  MediaStagingStore asItStands() {
    whenAsked?.call();
    return super.asItStands();
  }
}

/// 🚨★★★A SAVE WAITS FOR NO DISK ON THE THREAD THAT DRAWS.
///
/// card a-save-asks-the-drive-on-the-screens-thread-as-it-begins (유저
/// 2026-12-24 「앱이 자주 멈칫해서 2초뒤쯤 돌아오는데」): the app of a
/// cloud drive holds every read of a file it is taking up, seconds at a
/// time, and a save read its file's directory, the heads of its sounds and
/// what stood in its document on the screen's own thread — the brush's
/// cursor stood with it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-no-disk');
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    FolderPicker.debugOperatingSystem = null;
    ProviderDocuments.debugReset();
    OpenProjectFile.instance.releaseAll();
    deleteTempQuietly(directory);
  });

  String at(String name) => normalizedMediaPath('${directory.path}/$name');

  Future<void> save(EditorSessionManager session, String path) => session
      .projectDoor
      .saveProjectToFile(path, asked: SaveAsked.byAPerson);

  /// Every file this thread waited for while [saving] ran — and for what it
  /// tells the readers after it, which come in turns of their own.
  Future<List<String>> waitsOf(Future<void> Function() saving) async {
    final waits = <String>[];
    AppFile.debugWaitsHere = waits.add;
    await saving();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    AppFile.debugWaitsHere = null;
    return waits;
  }

  void writeWav(String path, {int samples = 4000}) => File(
    path,
  ).writeAsBytesSync(
    wav16Bytes(Int16List(samples), sampleRate: 48000, channels: 1),
  );

  /// A WAV brought in to be carried, its conform where this machine keeps
  /// one: a save reads the head of the first to know whether it carries the
  /// second.
  Future<String> aSoundIn(EditorSessionManager session, String name) async {
    final path = at(name);
    writeWav(path);
    await session.mediaPool.addMediaAssets([path], carried: true);
    final conform = File(
      mediaFramedOrPlainPaths(session.projectFile.conformPathFor(path)!).last,
    );
    conform.parent.createSync(recursive: true);
    conform.writeAsBytesSync(List.filled(4000, 3));
    addTearDown(() => conform.existsSync() ? conform.deleteSync() : null);
    return path;
  }

  /// A session of one painted row with room for more.
  (EditorSessionManager, LayerId) painted() {
    late final LayerId row;
    final session = sessionOf((s) => row = drawingRow(s, [6]));
    return (session, row);
  }

  test('🎯its first save, the ones after, one that lets a sound go, one '
      'under a reader and one to another file — none', () async {
    final (session, row) = painted();
    await aSoundIn(session, 'one.wav');
    final two = await aSoundIn(session, 'two.wav');
    final reader = await session.projectFile.holdMediaBytes(two);
    var told = 0;
    reader.moved.listen((_) => told += 1);
    void draw(int red) => paint(
      session,
      row,
      shownRow(session, row).frames.first.id,
      red,
    );

    expect(await waitsOf(() => save(session, at('p.anicel'))), isEmpty);
    expect(told, 1, reason: 'the file has what the reader read of the room');

    draw(90);
    expect(await waitsOf(() => save(session, at('p.anicel'))), isEmpty);

    session.mediaPool.removeMediaAsset(at('one.wav'));
    draw(95);
    expect(await waitsOf(() => save(session, at('p.anicel'))), isEmpty);

    draw(100);
    expect(await waitsOf(() => save(session, at('q.anicel'))), isEmpty);
    expect(told, 2, reason: 'and then the other file has it');
    reader.release();

    expect(OpenProjectFile.instance.isHolding(at('q.anicel')), isTrue);
    final reopened = await openedSession(at('q.anicel'));
    addTearDown(reopened.dispose);
    expect(reopened.mediaPool.mediaAssets.map((asset) => asset.path), [two]);
    expect(
      (await reopened.projectFile.mediaByteSourceFor(two)).readSync(),
      File(two).readAsBytesSync(),
    );
  });

  test('where the platform swaps the file in — none', () async {
    FolderPicker.debugOperatingSystem = 'macos';
    FolderPicker.debugCoordinatedToucher = (_) async => true;
    FolderPicker.debugCoordinatedReplacer = ({
      required String sourcePath,
      required String destinationPath,
    }) async {
      File(sourcePath).copySync(destinationPath);
      return true;
    };
    final (session, row) = painted();

    expect(await waitsOf(() => save(session, at('p.anicel'))), isEmpty);
    paint(session, row, shownRow(session, row).frames.first.id, 90);
    expect(await waitsOf(() => save(session, at('p.anicel'))), isEmpty);
    expect(OpenProjectFile.instance.isHolding(at('p.anicel')), isTrue);
  });

  test('from and back to a document of a provider\'s — none', () async {
    final asked = <String>[];
    ProviderDocuments.debugChannel = (method, _) async {
      asked.add(method);
      return {'status': 'granted'};
    };
    final (first, _) = painted();
    await save(first, at('staged.anicel'));
    OpenProjectFile.instance.releaseAll();
    final copy = ProviderDocuments.adoptAsWorkingCopy(
      const ProviderDocument(uri: 'content://drive/doc/1', name: 'p.anicel'),
      at('staged.anicel'),
    );
    final session = await openedSession(copy);
    addTearDown(session.dispose);
    session.cutVerbs.createCut();

    expect(await waitsOf(() => save(session, copy)), isEmpty);
    expect(asked, contains('writeDocumentSpans'));
  });

  test('🚨holds the file by the time it is over: what reads from it is kept '
      'from being taken away', () async {
    await const AnicelFileService().save(
      project: painted().$1.repository.requireProject(),
      brushFrameStore: BrushFrameStore(),
      filePath: at('p.anicel'),
    );
    expect(OpenProjectFile.instance.isHolding(at('p.anicel')), isTrue);
  });

  test('a reader is told of the file its bytes are in now, and of none they '
      'were in on the way', () async {
    final (session, _) = painted();
    final sound = await aSoundIn(session, 'one.wav');
    await save(session, at('p.anicel'));
    final inFile = session.projectFile.mediaInFile;
    File(at('p.anicel')).copySync(at('q.anicel'));
    File(at('p.anicel')).copySync(at('r.anicel'));
    final reader = await session.projectFile.holdMediaBytes(sound);
    addTearDown(reader.release);
    var told = 0;
    reader.moved.listen((_) => told += 1);

    for (final name in ['q.anicel', 'r.anicel']) {
      session.projectFile.bindToSavedFile(
        at(name),
        mediaInFile: inFile,
        fontsInFile: const {},
        cleanAsOf: session.projectFile.editCount,
      );
    }
    expect(
      WorkerFileReads.inFlight,
      2,
      reason: 'whoever puts another file in its place waits for the look',
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(told, 1);
  });

  test('🚨what a worker reads of the file for this thread is a read its next '
      'whole write waits for', () async {
    final (session, _) = painted();
    await aSoundIn(session, 'one.wav');
    final file = session.projectFile;
    await save(session, at('p.anicel'));
    // The sizes a pool that was up asked for as the save was over.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(WorkerFileReads.inFlight, 0);

    final carries = ProjectFile.carriesToStore(
      file.asksToCarry(session.repository.requireProject()),
    );
    expect(WorkerFileReads.inFlight, 1);
    await carries;

    final sizes = Completer<void>();
    file.storedBytesRead.addListener(sizes.complete);
    expect(file.mediaStoredBytes, isEmpty);
    expect(WorkerFileReads.inFlight, 1);
    await sizes.future;
    expect(WorkerFileReads.inFlight, 0);
  });

  test('⛔a save into the failed copy takes nothing out of the file for the '
      'room: the session is bound to it still', () async {
    final (session, _) = painted();
    final sound = await aSoundIn(session, 'one.wav');
    await save(session, at('p.anicel'));
    Directory(at('refuses.anicel')).createSync();
    await expectLater(
      save(session, at('refuses.anicel')),
      throwsA(isA<SaveFailure>()),
    );

    session.mediaPool.removeMediaAsset(sound);
    await session.projectDoor.saveProjectToFile(
      at('refuses.anicel'),
      asked: SaveAsked.byTheClock,
    );

    expect(session.projectFile.failedCopyIsCurrent, isTrue, reason: 'premise');
    expect(session.mediaStagingStore.holdsAnyCopyOf(sound), isFalse);
  });

  test('what was found is asked for again where the project carries other '
      'things, or its sounds are to be conformed otherwise', () async {
    final (session, _) = painted();
    await aSoundIn(session, 'one.wav');
    final project = session.repository.requireProject();
    bool same(Project now) => asksForTheSame(
      session.projectFile.asksToCarry(project),
      session.projectFile.asksToCarry(now),
    );
    const font = ProjectFontFile(
      carriedAs: 'ab12-cd34-font-1.ttf',
      facts: FontFaceFacts(
        family: 'Probe',
        weight: 400,
        italic: false,
        fsType: 0,
      ),
    );

    expect(same(project.copyWith(name: 'another')), isTrue);
    expect(same(project.copyWith(mediaAssets: const [])), isFalse);
    expect(same(project.copyWith(fonts: const [font])), isFalse);
    expect(same(project.copyWith(audioSampleRate: 44100)), isFalse);
  });

  test('a worker finds in the room what this thread finds — no copy that is '
      'only waiting on its reader', () async {
    final (session, _) = painted();
    final sound = await aSoundIn(session, 'one.wav');
    final room = session.mediaStagingStore;
    final carry = carryIn(session, sound)!;
    expect(room.asItStands().find(carry)?.path, room.find(carry)!.path);

    final letGo = room.hold(carry);
    addTearDown(letGo);
    room.retire(carry);
    expect(room.find(carry), isNull, reason: 'premise');
    expect(room.asItStands().find(carry), isNull);
  });

  group('🚨what is changed while a worker looks', () {
    /// A session with a sound to look for, whose [_RoomThatSays] is asked
    /// once a save: [edit] is made in a turn of its own while the worker
    /// looks. [before] is done ahead of the save.
    Future<EditorSessionManager> savedWith(
      void Function(EditorSessionManager session) edit, {
      Future<void> Function(EditorSessionManager session)? before,
    }) async {
      final room = _RoomThatSays(directoryPath: at('room'));
      final session = EditorSessionManager(
        initialProject: painted().$1.repository.requireProject(),
        mediaStagingStore: room,
      );
      addTearDown(session.dispose);
      await aSoundIn(session, 'one.wav');
      await before?.call(session);
      var edited = false;
      room.whenAsked = () {
        if (!edited) {
          edited = true;
          Timer.run(() => edit(session));
        }
      };
      await save(session, at('p.anicel'));
      expect(edited, isTrue, reason: 'premise: the save asked the room');
      return session;
    }

    test('is in the file with the pictures it was written with — the '
        'project is read as they are taken', () async {
      late final LayerId row;
      await savedWith((session) {
        row = drawingRow(session, [3]);
        standUpTheCanvasOn(
          session,
          session.brushFrameKeyForCut(
            session.requireActiveCut,
            row,
            PictureId.first(shownRow(session, row).frames.last.id),
          ),
        );
        paint(session, row, shownRow(session, row).frames.last.id, 77);
      });

      final reopened = await openedSession(at('p.anicel'));
      addTearDown(reopened.dispose);
      final cel = shownRow(reopened, row).frames.last.id;
      standUpTheCanvasOn(
        reopened,
        reopened.brushFrameKeyForCut(
          reopened.requireActiveCut,
          row,
          PictureId.first(cel),
        ),
      );
      expect(redOfCel(reopened, row, cel), 77);
    });

    test('is carried too, where it is one more thing to carry', () async {
      final two = at('two.wav');
      await savedWith(
        (session) => session.undo(),
        before: (session) async {
          writeWav(two, samples: 5000);
          await session.mediaPool.addMediaAssets([two], carried: true);
          session.mediaPool.removeMediaAsset(two);
          expect(session.mediaPool.mediaAssets, hasLength(1));
        },
      );

      final reopened = await openedSession(at('p.anicel'));
      addTearDown(reopened.dispose);
      expect(reopened.mediaPool.mediaAssets, hasLength(2));
      expect(
        await reopened.projectFile.mediaByteSourceFor(two),
        isNot(isA<MediaFileBytes>()),
        reason: 'the file has it, not only its name',
      );
    });
  });

  group('a file a worker opens for this thread to hold', () {
    final held = OpenProjectFile.instance;
    late String path;

    setUp(() {
      path = at('held.anicel');
      File(path).writeAsBytesSync([7, 8, 9]);
    });

    test('is held, and read here as any other', () async {
      final waits = await waitsOf(() => held.holdApart(path));

      expect(waits, isEmpty);
      expect(held.isHolding(path), isTrue);
      expect(held.readAt(path, 1, 2), [8, 9]);
    });

    test('⛔is not, once let go of before it is open: what let go was about '
        'to have it replaced', () async {
      final opening = held.holdApart(path);
      held.releaseFor(path);
      await opening;

      expect(held.isHolding(path), isFalse);
      File(path).deleteSync();
    });

    test('is the one a read opened meanwhile, where one did', () async {
      final opening = held.holdApart(path);
      expect(held.readAt(path, 0, 1), [7]);
      await opening;

      held.releaseFor(path);
      // Windows deletes no file somebody holds open: neither is left.
      File(path).deleteSync();
      expect(File(path).existsSync(), isFalse);
    });

    test('is nothing, where there is no such file', () async {
      await held.holdApart(at('nowhere.anicel'));
      expect(held.isHolding(at('nowhere.anicel')), isFalse);
    });
  });
}
