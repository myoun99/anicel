import '../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

import '../helpers/wait_window.dart';

/// 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q1 · Q2 (유저
/// 2026-11-25 · 26): 「앱죽으면 권고대로. 열겟습니까? 예 아니오. 아니오하면
/// 버리게?」 · 「저장 안 된 새 프로젝트처럼 연다」 — the launch asks about a
/// save a run that ended was still handing over: 예 opens it in a tab of its
/// own with no place, 아니오 throws it away.
void main() {
  opensTheEnginesScreens();
  Directory root() => Directory(SessionScratch.rootFolder());
  final keys = confirmDialogKeys('left-save');

  setUp(() {
    if (root().existsSync()) {
      root().deleteSync(recursive: true);
    }
  });

  tearDown(() {
    SessionScratch.deleteThisRunsFolder();
    try {
      root().deleteSync(recursive: true);
    } on Object {
      // A handle the test failed to release keeps Windows from deleting
      // the folder; the test that failed is the report.
    }
  });

  /// A run that ended while Save As was handing `cut12.anicel` over —
  /// its room, no lock holding it, the whole file in its outbox.
  Future<void> aRunEndedSaving(WidgetTester tester) async {
    final run = '${SessionScratch.rootFolder()}/4312-1';
    final path = '$run/Outbox/stage-1/cut12.anicel';
    Directory('$run/Outbox/stage-1').createSync(recursive: true);
    File('$run/run.lock').writeAsStringSync('4312-1');
    final seed = EditorSessionManager(initialProject: createDefaultProject());
    await tester.runAsync(
      () => seed.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
    );
    seed.dispose();
  }

  /// The app's projects, once the launch's question is on screen.
  Future<OpenProjects> launchedAsking(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pump();
    await settleBehindTheWaitWindow(
      tester,
      () => find.byKey(keys.window).evaluate().isNotEmpty,
    );
    expect(find.byKey(keys.window), findsOneWidget, reason: 'it asked');
    return tester.widget<EditorTopStrip>(find.byType(EditorTopStrip)).projects;
  }

  testWidgets('🎯예: it opens in a tab of its own, named as it was being '
      'saved, with no place', (tester) async {
    await aRunEndedSaving(tester);
    final projects = await launchedAsking(tester);

    await tester.tap(find.byKey(keys.accept));
    await settleBehindTheWaitWindow(
      tester,
      () => projects.sessions.length == 2,
    );
    await tester.pumpAndSettle();

    expect(projects.sessions, hasLength(2));
    final opened = projects.sessions.last;
    expect(opened.repository.requireProject().name, 'cut12');
    expect(opened.projectFile.placeToSave, isNull);
    expect(opened.projectFile.path, endsWith('cut12.anicel'));
    expect(opened.projectFile.hasUnsavedChanges, isTrue);
  });

  testWidgets('아니오: nothing opens, and the save is thrown away', (
    tester,
  ) async {
    await aRunEndedSaving(tester);
    final projects = await launchedAsking(tester);

    await tester.tap(find.byKey(keys.decline));
    await tester.pumpAndSettle();

    expect(projects.sessions, hasLength(1));
    final left = Directory(SessionScratch.outboxFolder())
        .listSync(recursive: true)
        .where((entry) => entry.path.endsWith('.anicel'));
    expect(left, isEmpty);
  });
}
