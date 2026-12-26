import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/same_file.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/shells_with_no_bytes.dart';

/// 🚨★★★**AN OPENED PROJECT IS HELD FROM THE MOMENT IT OPENS.** The session's
/// hold on the `.anicel` is what keeps a clean cel's only copy from being
/// deleted or moved out from under it ([OpenProjectFile]) — and it used to
/// begin at the first cel READ, so a project that opened on an empty cut, or
/// one nobody had scrolled to a drawing in yet, was not held at all (F-72
/// follow-up, 2026-09-11).
///
/// …and a CLOSED one lets go of what it held — its own, and only its own,
/// since the process holds a file per open project (I-7).
void main() {
  test('opening a project holds its file before anything reads it', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-held-open');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}${Platform.pathSeparator}opened.anicel';
    final writer = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(writer.dispose);
    await writer.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    OpenProjectFile.instance.releaseFor(path);

    final reader = await openedSession(path);
    addTearDown(reader.dispose);

    expect(OpenProjectFile.instance.isHolding(path), isTrue);
  });

  /// `the_project_file_stays_open_test` used to pin 「reading another file
  /// lets the first go」; with a project per tab the first may still be open,
  /// so letting go belongs to the project closing — this.
  test('a closed project lets go of ITS file — and not another open '
      'project\'s (I-7)', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-held-close');
    deleteAfterSessionEnds(directory);
    final pathA = '${directory.path}${Platform.pathSeparator}a.anicel';
    final pathB = '${directory.path}${Platform.pathSeparator}b.anicel';
    final a = EditorSessionManager(initialProject: createDefaultProject());
    final b = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(b.dispose);
    await a.projectDoor.saveProjectToFile(pathA, asked: SaveAsked.byAPerson);
    await b.projectDoor.saveProjectToFile(pathB, asked: SaveAsked.byAPerson);
    expect(
      OpenProjectFile.instance.isHolding(pathA),
      isTrue,
      reason: 'premise: a save holds the file its project is bound to',
    );
    expect(OpenProjectFile.instance.isHolding(pathB), isTrue);

    a.dispose();

    expect(
      OpenProjectFile.instance.isHolding(pathA),
      isFalse,
      reason: 'a closed project has no reason to keep its file undeletable — '
          'and a project with no cels holds its file too, by its save',
    );
    expect(
      OpenProjectFile.instance.isHolding(pathB),
      isTrue,
      reason: 'the other tab\'s file is not the closing one\'s to let go',
    );
  });

  // 🪦「Opening a different file lets go of the one this session held」
  // lived here — a law of the open that REPLACED a project. A file opens as
  // a session of its own now (I-7), so the file a session held is let go
  // when that session closes: the test above.

  test('a SAVE AS lets go of the file it left (I-7: a handle per file, so '
      'binding elsewhere lets nothing go by itself)', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-held-as');
    deleteAfterSessionEnds(directory);
    final first = '${directory.path}${Platform.pathSeparator}first.anicel';
    final second = '${directory.path}${Platform.pathSeparator}second.anicel';
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await session.projectDoor.saveProjectToFile(
      first,
      asked: SaveAsked.byAPerson,
    );
    expect(OpenProjectFile.instance.isHolding(first), isTrue, reason: 'CONTROL');

    await session.projectDoor.saveProjectToFile(
      second,
      asked: SaveAsked.byAPerson,
    );

    expect(OpenProjectFile.instance.isHolding(second), isTrue);
    expect(
      OpenProjectFile.instance.isHolding(first),
      isFalse,
      reason: 'every cel moved onto the new file; nothing reads the old one',
    );
    File(first).deleteSync();
  });

  test('🚨at once, whatever is on its way out of it: that has a hold of its '
      'own on the very file, not on its name (저장 2026-12-25)', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-held-out');
    deleteAfterSessionEnds(directory);
    final first = '${directory.path}${Platform.pathSeparator}first.anicel';
    final second = '${directory.path}${Platform.pathSeparator}second.anicel';
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    drawOnCurrentFrame(session);
    await session.projectDoor.saveProjectToFile(
      first,
      asked: SaveAsked.byAPerson,
    );
    // Another store of the same file: its cel used as the shell a look left
    // of it, and drawn on while the file answers nothing.
    final (key, ref) = [
      ...(await const AnicelFileService().open(filePath: first)).cels.entries,
    ].map((cel) => (cel.key, cel.value)).first;
    final engine = ShellsWithNoBytes();
    final store = BrushFrameStore(shells: engine)..restoreFromFile({key: ref});
    addTearDown(store.dispose);
    final looked = await store.lookAhead(key, canvasSize: ref.canvasSize);
    store.keepShellOf(
      key,
      looked!,
      canvasSize: ref.canvasSize,
      revision: store.sourceRevisionOf(key),
    );
    final shell = store.bakedSurfaceOrNull(key)!;
    final tile = shell.tiles.values.first;
    expect(tile.hasItsBytesHere, isFalse, reason: 'CONTROL');
    final answers = Completer<void>();
    BrushFrameStore.debugComesOutAfter = answers.future;
    addTearDown(() => BrushFrameStore.debugComesOutAfter = null);
    store.storeBakedSurface(key, shell.copyWith(tiles: const {}));
    expect(
      BrushFrameStore.comingOutOf(first),
      isNotNull,
      reason: 'CONTROL: on its way out',
    );

    await session.projectDoor.saveProjectToFile(
      second,
      asked: SaveAsked.byAPerson,
    );
    expect(OpenProjectFile.instance.isHolding(first), isFalse);

    answers.complete();
    await store.drainTiering();
    engine.slots = false;
    expect(tile.pixels.any((byte) => byte != 0), isTrue);
    // And let go of once it is out: Windows deletes no file that is held.
    File(first).deleteSync();
  });

  test('a file a cel still READS from stays held when the session binds '
      'elsewhere — a placed archive leaves every ref where it was', () async {
    final directory = Directory.systemTemp.createTempSync('anicel-held-placed');
    deleteAfterSessionEnds(directory);
    final first = '${directory.path}${Platform.pathSeparator}first.anicel';
    final placed = '${directory.path}${Platform.pathSeparator}placed.anicel';
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    drawOnCurrentFrame(session);
    await session.projectDoor.saveProjectToFile(
      first,
      asked: SaveAsked.byAPerson,
    );
    expect(
      session.renderCaches.brushFrameStore.filesReadFrom.any(
        (path) => namesTheSameFile(path, first),
      ),
      isTrue,
      reason: 'CONTROL: the drawing now reads from the file it was saved to',
    );

    session.projectDoor.adoptPlacedArchive(
      placed,
      staged: (
        mediaInFile: const <String>{},
        fontsInFile: const <String>{},
        cleanAsOf: 0,
      ),
    );
    expect(
      OpenProjectFile.instance.isHolding(first),
      isTrue,
      reason: 'a cel still reads there, so it is still held',
    );
  });
}
