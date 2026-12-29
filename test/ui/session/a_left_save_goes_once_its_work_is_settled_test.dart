import 'dart:async';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/same_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/no_rooms_of_runs.dart';
import '../../helpers/shells_with_no_bytes.dart';

/// 🚨A SAVE A RUN THAT ENDED LEFT BEHIND IS ASKED ABOUT TILL ITS WORK IS
/// SETTLED, AND NOT ONCE MORE (검증/메인PC 2026-12-19, card a-recovered-save-
/// is-asked-about-again-after-it-was-saved): opened on the launch's 예 and
/// saved where the user said, it stayed in this run's room — and a run that
/// ends without a goodbye, which is how Android ends them, left it there for
/// the next launch to ask about again and open as it was before that save.
///
/// Settled = a save placed it, or the person closed it without saving. Not
/// settled = opened and neither: the next launch asks as this one did.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  eachTestStartsWithNoRoomsOfRuns();

  /// A run that ended while Save As was handing `cut12.anicel` over, with a
  /// drawing in it — taken by this launch.
  Future<String> takenLeftSave() async {
    final room = '${SessionScratch.rootFolder()}/4312-1';
    Directory('$room/Outbox/stage-1').createSync(recursive: true);
    File('$room/run.lock').writeAsStringSync('4312-1');
    final writer = EditorSessionManager(initialProject: createDefaultProject());
    drawOnCurrentFrame(writer);
    await writer.projectDoor.saveProjectToFile(
      '$room/Outbox/stage-1/cut12.anicel',
      asked: SaveAsked.byAPerson,
    );
    writer.dispose();
    return SessionScratch.takeSavesLeftByRunsThatEnded().single;
  }

  /// The session 예 opens [path] as.
  Future<EditorSessionManager> openedOnYes(String path) async {
    final read = await readProjectFile(path);
    final session = EditorSessionManager(initialProject: read.project);
    session.projectDoor.settle(read, placeless: true);
    return session;
  }

  /// What the next launch would ask about, were this run killed now: this
  /// run's room as it stands, under the name of one that ended — copied, for
  /// this run goes on.
  List<String> askedAboutAfterAKillNow() {
    final mine = Directory('${SessionScratch.thisRunsFolder()}/Outbox');
    final ended = '${SessionScratch.rootFolder()}/4313-9/Outbox';
    for (final path in filesWrittenUnder(mine)) {
      File('$ended/$path')
        ..createSync(recursive: true)
        ..writeAsBytesSync(File('${mine.path}/$path').readAsBytesSync());
    }
    return [
      for (final path in SessionScratch.takeSavesLeftByRunsThatEnded())
        File(path).uri.pathSegments.last,
    ];
  }

  String placedAt() {
    final folder = '${SessionScratch.rootFolder()}/the-persons';
    Directory(folder).createSync(recursive: true);
    // A folder of the person's, not a run's room: nothing left in it.
    return '$folder/cut12.anicel';
  }

  test('opened and neither saved nor closed: the next launch asks, as this '
      'one did', () async {
    final session = await openedOnYes(await takenLeftSave());
    addTearDown(session.dispose);

    expect(askedAboutAfterAKillNow(), ['cut12.anicel']);
  });

  test('🎯saved where the user said: gone, and asked about by no launch',
      () async {
    final left = await takenLeftSave();
    final session = await openedOnYes(left);
    addTearDown(session.dispose);

    await session.projectDoor.saveProjectToFile(
      placedAt(),
      asked: SaveAsked.byAPerson,
    );

    expect(File(left).existsSync(), isFalse);
    expect(askedAboutAfterAKillNow(), isEmpty);
  });

  test('🚨placed by a picker, its cels still read out of it: it stays for '
      'them, is asked about by no launch, and goes with the save that moves '
      'them', () async {
    final left = await takenLeftSave();
    final session = await openedOnYes(left);
    addTearDown(session.dispose);
    bool readsTheLeftSave() => session
        .renderCaches
        .brushFrameStore
        .filesReadFrom
        .any((path) => namesTheSameFile(path, left));
    expect(readsTheLeftSave(), isTrue, reason: 'premise: a cel reads there');
    final placed = placedAt();
    final staged = await session.projectDoor.writeArchiveCopy(
      placed,
      asked: SaveAsked.byAPerson,
    );

    session.projectDoor.adoptPlacedArchive(placed, staged: staged);

    expect(readsTheLeftSave(), isTrue);
    expect(File(left).existsSync(), isTrue, reason: 'a cel reads there still');
    expect(askedAboutAfterAKillNow(), isEmpty);

    drawOnCurrentFrame(session);
    await session.projectDoor.saveProjectToFile(
      '${SessionScratch.rootFolder()}/the-persons/again.anicel',
      asked: SaveAsked.byAPerson,
    );
    expect(readsTheLeftSave(), isFalse, reason: 'premise: the save moved them');
    expect(File(left).existsSync(), isFalse);
  });

  test('closed without saving: thrown away, as 아니오 throws it', () async {
    final left = await takenLeftSave();
    final session = await openedOnYes(left);

    session.projectFile.discardUnsavedWork();
    session.dispose();

    expect(File(left).existsSync(), isFalse);
    expect(askedAboutAfterAKillNow(), isEmpty);
  });

  /// The cels [session] keeps in its file, [times] over, kept and used in a
  /// store of their own that is closed at once — their pictures pasted
  /// elsewhere, the engine holding no slot of them: what a project closed
  /// leaves on its way out of that file. ⚠️All in ONE store: a store brings
  /// its own one at a time, and stores apart bring theirs at once.
  List<BitmapSurface> pastedOutOf(
    EditorSessionManager session, {
    int times = 1,
  }) {
    final engine = ShellsWithNoBytes();
    final cels = session.renderCaches.brushFrameStore
        .bakedSnapshotForSave()
        .fileRefs;
    expect(cels, isNotEmpty, reason: 'premise: a cel its file keeps');
    final kept = {
      for (var time = 0; time < times; time += 1)
        for (final MapEntry(:key, :value) in cels.entries)
          BrushFrameKey(
            projectId: key.projectId,
            trackId: key.trackId,
            cutId: key.cutId,
            layerId: key.layerId,
            pictureId: PictureId.first(
              FrameId('${key.pictureId.value}-$time'),
            ),
          ): value,
    };
    final closed = BrushFrameStore(shells: engine)..restoreFromFile(kept);
    kept.keys.forEach(closed.bakedSurfaceOrNone);
    closed.letGoOfBytesTheEngineHolds();
    final pasted = [
      for (final key in kept.keys) ?closed.pictureForACopy(key)?.surface,
    ];
    closed.dispose();
    engine
      ..whole = false
      ..slots = false;
    return pasted;
  }

  /// Every tile of [pasted] reads, and shows something.
  void readWhole(List<BitmapSurface> pasted) {
    for (final surface in pasted) {
      expect(surface.keptTileBytes, 0, reason: 'premise: no byte here');
      expect(
        surface.tiles.values.any(
          (tile) => tile.pixels.any((byte) => byte != 0),
        ),
        isTrue,
      );
    }
  }

  // Card a-cel-pasted-into-another-project-loses-its-picture-once-its-
  // source-closes (공통 2026-12-23): work looked through, a cel of it taken
  // elsewhere, and the rest thrown away.
  test('🚨thrown away with a cel of it pasted elsewhere: it goes once the '
      'picture is out of it, asked about by no launch meanwhile', () async {
    final left = await takenLeftSave();
    final session = await openedOnYes(left);
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final pasted = pastedOutOf(session);

    session.projectFile.discardUnsavedWork();
    session.dispose();

    final comingOut = BrushFrameStore.comingOutOf(left);
    expect(comingOut, isNotNull, reason: 'premise: on its way');
    expect(File(left).existsSync(), isTrue);
    expect(askedAboutAfterAKillNow(), isEmpty);
    await comingOut;
    await pumpEventQueue();
    expect(File(left).existsSync(), isFalse);
    readWhole(pasted);
  });

  test('🚨a save written over a file waits for what a project closed has on '
      'its way out of it', () async {
    final path = placedAt();
    final session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    drawOnCurrentFrame(session);
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    // Enough of them that a save which did not wait would end first.
    final pasted = pastedOutOf(session, times: 200);
    final comingOut = BrushFrameStore.comingOutOf(path);
    expect(comingOut, isNotNull, reason: 'premise');
    final before = File(path).readAsBytesSync();
    var untouched = false;
    unawaited(
      comingOut!.then(
        (_) => untouched = listEquals(File(path).readAsBytesSync(), before),
      ),
    );

    drawOnCurrentFrame(session);
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );

    expect(untouched, isTrue, reason: 'nothing written while one came out');
    readWhole(pasted);
  });

  test('⛔let go of with nothing settled — a tab that never showed, an app '
      'torn down unasked: it is still the work', () async {
    final left = await takenLeftSave();
    final session = await openedOnYes(left);

    session.dispose();

    expect(File(left).existsSync(), isTrue);
    expect(askedAboutAfterAKillNow(), ['cut12.anicel']);
  });

  test('a file of the person\'s a save leaves, and one a close leaves, stay '
      'where they are', () async {
    final first = placedAt();
    final session = EditorSessionManager(initialProject: createDefaultProject());
    await session.projectDoor.saveProjectToFile(
      first,
      asked: SaveAsked.byAPerson,
    );
    final second = '${SessionScratch.rootFolder()}/the-persons/second.anicel';
    await session.projectDoor.saveProjectToFile(
      second,
      asked: SaveAsked.byAPerson,
    );
    session.dispose();

    expect(File(first).existsSync(), isTrue);
    expect(File(second).existsSync(), isTrue);
  });
}
