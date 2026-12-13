import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/temp_dir.dart';

/// A save reads each cel it takes from RAM off the engine a batch at a
/// time, and a picture playback's warming hands the GPU between two
/// batches is one the next waits behind — the UI thread with it (card
/// keep-every-save-light-and-every-file-small, 2026-12-13: a stroke on one
/// cel of CSM 14 saved in 0.45–1.25 s, 119–224 ms with warming held). So
/// warming stands down while a save presses: every save, the clock's that
/// no one watches too.
void main() {
  // A session warms playback's rows in the quiet a test leaves it, and a
  // row asks the binding for the quiet it takes its turn in.
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-save-warming');
  });

  tearDown(() {
    AnicelFileService.debugAfterScreenTurn = null;
    return deleteTempQuietly(directory);
  });

  String inTemp(String name) =>
      '${directory.path.replaceAll('\\', '/')}/$name';

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  test('🎯the clock\'s save, which no one watches, holds warming while it '
      'presses a cel, and lets it go after', () async {
    final s = session();
    final warming = s.playbackRig.prerenderScheduler;
    drawOnCurrentFrame(s);
    final whilePressing = <int>[];
    AnicelFileService.debugAfterScreenTurn = () =>
        whilePressing.add(warming.engineReadsOpen);

    await s.projectDoor.saveProjectToFile(
      inTemp('scene.anicel'),
      asked: SaveAsked.byTheClock,
    );

    expect(whilePressing, [1], reason: 'the one cel drawn, pressed');
    expect(warming.engineReadsOpen, 0);
  });

  test('a watched save lets warming go as the writer starts, and its '
      'watcher hears every stretch as it did', () async {
    final s = session();
    final warming = s.playbackRig.prerenderScheduler;
    drawOnCurrentFrame(s);
    final told = <(SaveStretch, int)>[];

    await s.projectDoor.saveProjectToFile(
      inTemp('scene.anicel'),
      asked: SaveAsked.byAPerson,
      onStretch: (stretch) => told.add((stretch, warming.engineReadsOpen)),
    );

    expect(told, [
      (SaveStretch.pressing, 1),
      (SaveStretch.project, 0),
      (SaveStretch.cels, 0),
    ]);
    expect(warming.engineReadsOpen, 0);
  });

  test('a save that fails as it presses lets warming go all the same: no '
      'walk waits on a read nobody ends', () async {
    final s = session();
    final warming = s.playbackRig.prerenderScheduler;
    drawOnCurrentFrame(s);
    var thrown = false;
    AnicelFileService.debugAfterScreenTurn = () {
      if (!thrown) {
        thrown = true;
        throw StateError('the engine went as the cel was read');
      }
    };

    try {
      await s.projectDoor.saveProjectToFile(
        inTemp('scene.anicel'),
        asked: SaveAsked.byAPerson,
      );
    } on Object {
      // Whether the save says it failed is not what this asks.
    }

    expect(thrown, isTrue, reason: '⛔premise: it failed as it pressed');
    expect(warming.engineReadsOpen, 0);
  });
}
