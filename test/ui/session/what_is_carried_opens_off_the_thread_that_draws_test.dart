import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/models/font_face_facts.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/project_font_file.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/audio/wav16_header.dart' show wav16Bytes;
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/project_media_sources.dart'
    show debugLayoutReadsOnThisIsolate;
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/worker_file_reads.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★WHAT THE PROJECT CARRIES IS FOUND WITH THE THREAD THAT DRAWS WAITING
/// FOR NO DISK.
///
/// card opening-a-carried-sound-or-movie-reads-the-files-list-on-the-screens-
/// thread (2026-12-25): where a carried medium lies is in the project file's
/// directory, and each reader read it on the screen's own thread — out of a
/// file a cloud's drive holds every read of, 3–5 s at a time, while it sends
/// it up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-carried-open');
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    OpenProjectFile.instance.releaseAll();
    deleteTempQuietly(directory);
  });

  String at(String name) => normalizedMediaPath('${directory.path}/$name');

  Future<void> save(EditorSessionManager session, String name) => session
      .projectDoor
      .saveProjectToFile(at(name), asked: SaveAsked.byAPerson);

  /// Every file this thread waited for while [asking] ran.
  Future<List<String>> waitsOf(Future<void> Function() asking) async {
    final waits = <String>[];
    AppFile.debugWaitsHere = waits.add;
    await asking();
    AppFile.debugWaitsHere = null;
    return waits;
  }

  /// A session carrying a sound no file but the project's has.
  Future<(EditorSessionManager, String)> carrying() async {
    final session = sessionOf((s) => drawingRow(s, [6]));
    final sound = at('one.wav');
    File(sound).writeAsBytesSync(
      wav16Bytes(Int16List(4000), sampleRate: 48000, channels: 1),
    );
    await session.mediaPool.addMediaAssets([sound], carried: true);
    await save(session, 'p.anicel');
    // The sizes of the pool, asked for as the save was over.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return (session, sound);
  }

  test('🎯for a reader that keeps it, one that follows it to another file, a '
      'paste, a sound to conform and a font', () async {
    final (session, sound) = await carrying();
    final file = session.projectFile;
    const font = ProjectFontFile(
      carriedAs: 'ab12-cd34-font-1.ttf',
      facts: FontFaceFacts(
        family: 'Probe',
        weight: 400,
        italic: false,
        fsType: 0,
      ),
    );

    late HeldMediaBytes held;
    expect(
      await waitsOf(() async => held = await file.holdMediaBytes(sound)),
      isEmpty,
    );
    expect(held.source.span?.path, at('p.anicel'));
    addTearDown(held.release);

    await save(session, 'q.anicel');
    late HeldMediaBytes again;
    expect(await waitsOf(() async => again = await held.again()), isEmpty);
    expect(again.source.span?.path, at('q.anicel'));
    addTearDown(again.release);

    late MediaByteSource pasted;
    expect(
      await waitsOf(
        () async => pasted = await file.mediaByteSourceFor(sound),
      ),
      isEmpty,
    );
    expect(pasted.span, again.source.span);

    late MediaByteSource heard;
    expect(
      await waitsOf(() async {
        final found = await file.soundBytesFor(sound);
        expect(found.carry, file.mediaCarryFor(sound));
        heard = found.source;
      }),
      isEmpty,
    );
    expect(heard.span, again.source.span);

    expect(
      await waitsOf(() async {
        await file.fontBytes(font);
        await file.holdFontBytes([font]);
      }),
      isEmpty,
    );
  });

  test('a carry the file does not hold asks nothing of the file', () async {
    final (session, _) = await carrying();
    final late = at('two.wav');
    File(late).writeAsBytesSync([1, 2, 3]);
    await session.mediaPool.addMediaAssets([late], carried: true);

    final asked = session.projectFile.mediaByteSourceFor(late);
    expect(WorkerFileReads.inFlight, 0);
    expect((await asked).readSync(), [1, 2, 3]);

    final held = session.projectFile.holdMediaBytes(late);
    expect(WorkerFileReads.inFlight, 0);
    (await held).release();
  });

  test('a sound is conformed from the bytes every other reader gets: a carry '
      'the file\'s own record does not list is not of the file', () async {
    final (session, sound) = await carrying();
    final file = session.projectFile;
    file.bindToOpenedFile(
      at('p.anicel'),
      mediaInFile: const {},
      fontsInFile: const {},
      unsaved: false,
    );

    expect((await file.mediaByteSourceFor(sound)).span?.path, sound);
    expect((await file.soundBytesFor(sound)).source.span?.path, sound);
  });

  test('🚨a hold whose look a save began under is taken once that save is '
      'over: what it moves is what it was told is held', () async {
    final (session, sound) = await carrying();
    final file = session.projectFile;

    HeldMediaBytes? held;
    final holding = file.holdMediaBytes(sound).then((it) => held = it);
    expect(WorkerFileReads.inFlight, 1, reason: 'the look is on its way');
    file.beginSave();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(WorkerFileReads.inFlight, 0, reason: 'and has come');
    expect(held, isNull);
    expect(file.heldArchiveEntries, isEmpty);

    file.endSave();
    await holding;
    expect(file.heldArchiveEntries, hasLength(1));
    held!.release();
    expect(file.heldArchiveEntries, isEmpty);
  });

  test('🚨what a read says that began while a save wrote is no answer to who '
      'asks once it is over', () async {
    final (session, sound) = await carrying();
    final file = session.projectFile;
    debugWorkersRunHere = true;
    debugLayoutReadsOnThisIsolate = 0;

    file.beginSave();
    final during = file.mediaByteSourceFor(sound);
    final beside = file.mediaByteSourceFor(sound);
    expect(debugLayoutReadsOnThisIsolate, 1, reason: 'one read for both');
    file.endSave();
    final after = file.mediaByteSourceFor(sound);
    expect(debugLayoutReadsOnThisIsolate, 2);

    expect((await after).span, (await during).span);
    expect((await beside).span, (await during).span);
  });
}
