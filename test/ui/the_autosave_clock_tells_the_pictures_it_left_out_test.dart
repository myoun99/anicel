import 'dart:io';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/services/persistence/app_save_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/hand_at_rest.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_cel_of_one_tile.dart';
import '../helpers/a_picture_kept_nowhere.dart';
import '../helpers/poll_until.dart';
import '../helpers/temp_dir.dart';

/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「자동 저장은 물을 수 없으니 빼고 저장한 뒤
/// 빠진 그림의 이름을 알립니다」 — in the app's own shell, on its own clock.
/// Told once of each: the project stays unsaved for it, so every tick tries
/// it again, and a notice a tick would be one every few minutes.
void main() {
  const told = ValueKey<String>('save-cels-lost-notice');
  late Directory folder;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-clock-left-out');
    FolderPicker.debugOperatingSystem = 'windows';
  });

  tearDown(() {
    AppSave.settings.value = const AppSaveSettings();
    FolderPicker.debugOperatingSystem = null;
    deleteTempQuietly(folder);
  });

  /// A tick of the clock, the save it began let run to its end, and the
  /// hand at rest: what the clock says waits for it.
  Future<void> aTickSaves(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.pump(const Duration(minutes: 1));
    bool saving() => session.projectFile.autosaveShouldStandDown;
    expect(saving(), isTrue, reason: '⛔premise: the clock saves');
    await tester.runAsync(() async {
      // Made again without each picture it met, so it stands down and up.
      var restAt = 0;
      await pollUntil(() async {
        // The clock turned too: a cel written gives the screen its turn.
        await tester.pump(const Duration(milliseconds: 1));
        restAt = saving() ? 0 : restAt + 1;
        return restAt > 20;
      }, beat: const Duration(milliseconds: 5));
    });
    await tester.pump(HandAtRest.rest);
    await tester.pump();
  }

  testWidgets('🚨a tick saves the rest and tells which picture it left out — '
      'once, however many ticks try it again', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.createDrawingAtCurrentFrame();
    final selection = session.editingCanvas.activeBrushEditorSelection!;
    final cel = session.brushFrameKeyForCut(
      session.requireActiveCut,
      selection.layerId,
      selection.pictureId,
    );
    final path = '${folder.path.replaceAll('\\', '/')}/work.anicel';
    await tester.runAsync(
      () => session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
    );
    BitmapSurface ink(int seed) =>
        aCelOfManyColours(session.requireActiveCut.canvasSize, seed);
    // The canvas stands on it: a picture that is gone is its to report.
    await nothingElseThrows(() async {
      session.renderCaches.brushFrameStore.storeBakedSurface(
        cel,
        aPictureKeptNowhere(ink(9)),
      );
      session.projectFile.markDirty();
      AppSave.settings.value = const AppSaveSettings(periodicSnapshotMinutes: 1);

      await aTickSaves(tester, session);
      expect(find.byKey(told), findsOneWidget);
      expect(
        find.text(
          AppText.strings.saveCelsUnreadTemplate.replaceAll('{count}', '1'),
        ),
        findsOneWidget,
      );
      expect(session.projectFile.hasUnsavedChanges, isTrue);

      await tester.tap(find.byKey(const ValueKey<String>('app-notice-close')));
      await tester.pumpAndSettle();
      await aTickSaves(tester, session);
      // ⛔Mutation: told at every tick → a window every few minutes for as
      // long as the picture will not read.
      expect(find.byKey(told), findsNothing);

      // Read again, it is saved — and one left out after that is told anew.
      session.renderCaches.brushFrameStore.storeBakedSurface(cel, ink(5));
      await aTickSaves(tester, session);
      expect(session.projectFile.hasUnsavedChanges, isFalse);
      session.renderCaches.brushFrameStore.storeBakedSurface(
        cel,
        aPictureKeptNowhere(ink(9)),
      );
      session.projectFile.markDirty();
      await aTickSaves(tester, session);
      expect(find.byKey(told), findsOneWidget);
    });
  });
}
