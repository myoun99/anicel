import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/same_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show SaveAsked, readProjectFile;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/no_rooms_of_runs.dart';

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
    final mine = SessionScratch.thisRunsFolder();
    final ended = '${SessionScratch.rootFolder()}/4313-9';
    for (final entry in Directory('$mine/Outbox').listSync(recursive: true)) {
      if (entry is File) {
        File(
            '$ended${entry.path.replaceAll(r'\', '/').substring(mine.length)}',
          )
          ..createSync(recursive: true)
          ..writeAsBytesSync(entry.readAsBytesSync());
      }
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
