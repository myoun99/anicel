import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/save_failure.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「빠진 셀은 저장 안 된 것으로 남아 다음 저장
/// 때 다시 시도합니다」. The project stays unsaved with it — the close asks,
/// the clock tries again — and a picture that would not read is never told
/// as the file refusing the save.
void main() {
  late Directory folder;
  late EditorSessionManager s;
  late BrushFrameKey cel;

  /// What the saves of a test said they went without.
  late List<BrushFrameKey> leftOut;

  setUp(() {
    leftOut = [];
    folder = Directory.systemTemp.createTempSync('anicel-unsaved-still');
    FolderPicker.debugOperatingSystem = 'windows';
    s = EditorSessionManager(initialProject: createDefaultProject());
    drawOnCurrentFrame(s);
    final selection = s.editingCanvas.activeBrushEditorSelection!;
    cel = s.brushFrameKeyForCut(
      s.requireActiveCut,
      selection.layerId,
      selection.pictureId,
    );
  });

  tearDown(() {
    s.dispose();
    FolderPicker.debugOperatingSystem = null;
    deleteTempQuietly(folder);
  });

  String at(String name) => '${folder.path.replaceAll('\\', '/')}/$name';

  BitmapSurface ink(int seed) =>
      aCelOfManyColours(s.requireActiveCut.canvasSize, seed);

  /// The cel shows [picture] from here, as an edit leaves it.
  void shows(BitmapSurface picture) {
    s.renderCaches.brushFrameStore.storeBakedSurface(cel, picture);
    s.projectFile.markDirty();
  }

  void without(CelUnreadableNow miss) => leftOut.add(miss.cel);

  // Asked in the test: the cel is [setUp]'s.
  Matcher tellsTheCel() => throwsA(
    isA<CelUnreadableNow>().having((miss) => miss.cel, 'cel', cel),
  );

  for (final asked in SaveAsked.values) {
    test('🚨a save ${asked.name} that met one says the picture — no file '
        'refused it, so no failed copy is made', () async {
      final path = at('project.anicel');
      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
      shows(aPictureKeptNowhere(ink(9)));

      // ⛔Mutation: caught with the rest → a `SaveFailure` that blames the
      // file, and a copy in the room that met the same picture.
      var runs = 0;
      await expectLater(
        s.projectDoor.saveProjectToFile(
          path,
          asked: asked,
          onStretch: (stretch) =>
              runs += stretch == SaveStretch.pressing ? 1 : 0,
        ),
        tellsTheCel(),
      );
      expect(runs, 1, reason: 'no copy was tried');

      expect(s.projectFile.failedCopy, isNull);
      expect(s.failedSaveCopies.entries, isEmpty);
      expect(s.projectFile.hasUnsavedChanges, isTrue);
    });
  }

  test('🚨saved without it, the project is that file\'s and unsaved still — '
      'till a save that carries it', () async {
    final path = at('project.anicel');
    shows(aPictureKeptNowhere(ink(9)));

    await s.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
      onLeftOut: without,
    );

    expect(leftOut, [cel]);
    expect(s.projectFile.path, path);
    // ⛔Mutation: clean as of the save → the close asks nothing, and the
    // picture goes with the run.
    expect(s.projectFile.hasUnsavedChanges, isTrue);

    leftOut.clear();
    s.renderCaches.brushFrameStore.storeBakedSurface(cel, ink(5));
    await s.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byTheClock,
      onLeftOut: without,
    );
    expect(leftOut, isEmpty);
    // ⛔Mutation: short whenever it may go without → never saved again.
    expect(s.projectFile.hasUnsavedChanges, isFalse);
  });

  test('🚨so is one a picker placed', () async {
    final staged = at('staged.anicel');
    shows(aPictureKeptNowhere(ink(9)));

    await expectLater(
      s.projectDoor.writeArchiveCopy(staged, asked: SaveAsked.byAPerson),
      tellsTheCel(),
    );
    final written = await s.projectDoor.writeArchiveCopy(
      staged,
      asked: SaveAsked.byAPerson,
      onLeftOut: without,
    );
    s.projectDoor.adoptPlacedArchive(staged, staged: written);

    expect(s.projectFile.hasUnsavedChanges, isTrue);
  });

  test('🚨the clock\'s save into a failed copy says the picture too, and the '
      'copy made without it is not current', () async {
    // A directory where the file would go: every write's rename throws.
    final path = at('refusing.anicel');
    Directory(path).createSync();
    Future<SaveFailure> refused() async {
      try {
        await s.projectDoor.saveProjectToFile(
          path,
          asked: SaveAsked.byAPerson,
        );
      } on SaveFailure catch (failure) {
        return failure;
      }
      fail('the save was expected to be refused');
    }

    final copy = (await refused()).failedCopy;
    expect(copy, isNotNull, reason: '⛔premise: the work is in a failed copy');
    shows(aPictureKeptNowhere(ink(9)));

    await expectLater(
      s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byTheClock),
      tellsTheCel(),
    );
    await s.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byTheClock,
      onLeftOut: without,
    );

    expect(s.projectFile.failedCopy, copy);
    expect(s.projectFile.failedCopyIsCurrent, isFalse);

    // The backup brings the copy up to date the same way.
    leftOut.clear();
    final backup = at('backup.anicel');
    await expectLater(
      s.projectDoor.backUpFailedCopy(copy!, backup),
      tellsTheCel(),
    );
    expect(File(backup).existsSync(), isFalse);
    await s.projectDoor.backUpFailedCopy(copy, backup, onLeftOut: without);
    expect(leftOut, [cel]);
    expect(File(backup).existsSync(), isTrue);
  });
}
