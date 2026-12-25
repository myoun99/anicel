import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/persistence/app_save_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/hand_at_rest.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/text/app_strings.dart';

import '../helpers/settle_async.dart';
import '../helpers/temp_dir.dart';

/// 🗣️a-restart-save-with-strokes-lost-keeps-the-project-file-Q1 (유저
/// 2026-12-02): 「화면이 간 뒤에는 자동 저장을 멈춘다」 — once the screen's
/// device went ([LostScreen]), the autosave clock writes no project file and
/// asks nothing: the work goes the loss's question's ways alone. Every way
/// a tick comes due — on time, or held for a stroke and let go at the
/// pen's lift — and every project it would save — one with a file, one
/// never saved.
///
/// Each test that says the clock stops first watches it write with the
/// screen standing, in the same shell: what stops is a clock that runs.
void main() {
  late Directory folder;
  late List<MethodCall> said;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-clock-gone');
    said = [];
    FolderPicker.debugOperatingSystem = 'windows';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(LostScreen.channel, (call) async {
          said.add(call);
          // The window closed with no button pressed: taken down.
          return -1;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(LostScreen.channel, null);
    LostScreen.debugForget();
    AppSave.settings.value = const AppSaveSettings();
    FolderPicker.debugOperatingSystem = null;
    deleteTempQuietly(folder);
  });

  /// The titles of the windows Windows was asked to draw.
  List<Object?> askedOf() => [
    for (final call in said) (call.arguments as List).first,
  ];

  /// The shell, and the project it opened on screen.
  Future<EditorSessionManager> theShell(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  /// [session] saved by a person into a file of its own — the file.
  Future<File> savedInItsFile(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final file = File('${folder.path.replaceAll('\\', '/')}/work.anicel');
    await tester.runAsync(
      () => session.projectDoor.saveProjectToFile(
        file.path,
        asked: SaveAsked.byAPerson,
      ),
    );
    expect(file.existsSync(), isTrue, reason: '⛔premise: saved by a person');
    return file;
  }

  /// Work the clock would write: [session] changed since its save.
  void changed(EditorSessionManager session) {
    session.projectFile.markDirty();
    expect(
      session.projectFile.hasUnsavedChanges,
      isTrue,
      reason: '⛔premise: work to write',
    );
  }

  /// Whether a save of [session] is running — raised, in the tick that
  /// begins one, before its first wait.
  bool saving(EditorSessionManager session) =>
      session.projectFile.autosaveShouldStandDown;

  /// The save the clock began, let run to its end.
  Future<void> itsSaveEnds(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    expect(saving(session), isTrue, reason: '⛔premise: the clock saves');
    // A real save crosses into an isolate, which needs real time; and it
    // takes the screen's turns between, which are the pumped clock's.
    await settleAsync(tester, () => !saving(session));
    expect(
      session.projectFile.hasUnsavedChanges,
      isFalse,
      reason: '⛔premise: the clock wrote the work into its file',
    );
  }

  /// The screen's device gone, as the runner says it — and the loss's own
  /// question asked, and taken down.
  Future<void> theScreenGoes(WidgetTester tester) async {
    LostScreen.debugGo();
    await tester.pump();
    expect(
      askedOf(),
      [AppText.strings.screenWentTitle],
      reason: '⛔premise: the loss asked its question',
    );
  }

  /// Whatever a tick began, given the time to begin it.
  Future<void> settled(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
  }

  testWidgets('🎯once the screen went, a tick on time writes nothing into '
      'the project file', (tester) async {
    final session = await theShell(tester);
    final file = await savedInItsFile(tester, session);
    AppSave.settings.value = const AppSaveSettings(periodicSnapshotMinutes: 1);
    changed(session);
    await tester.pump(const Duration(minutes: 1));
    await itsSaveEnds(tester, session);

    changed(session);
    final before = file.readAsBytesSync();
    await theScreenGoes(tester);
    await tester.pump(const Duration(minutes: 1));
    expect(saving(session), isFalse, reason: 'no save begun');
    await settled(tester);

    expect(session.projectFile.hasUnsavedChanges, isTrue);
    expect(file.readAsBytesSync(), before);
    expect(askedOf(), [AppText.strings.screenWentTitle]);
  });

  testWidgets('🎯nor the tick it held for a stroke, the pen lifted after the '
      'screen went', (tester) async {
    final session = await theShell(tester);
    final file = await savedInItsFile(tester, session);
    AppSave.settings.value = const AppSaveSettings(periodicSnapshotMinutes: 1);
    // A pen down where no control is: the shell hears every pointer, hit or
    // not, and a tick that comes due under it waits for the lift.
    Future<TestGesture> aPenDown() => tester.startGesture(
      const Offset(-40, -40),
      kind: PointerDeviceKind.stylus,
    );

    changed(session);
    var pen = await aPenDown();
    await tester.pump(const Duration(minutes: 1));
    expect(saving(session), isFalse, reason: '⛔premise: held for the pen');
    await pen.up();
    await itsSaveEnds(tester, session);

    changed(session);
    final before = file.readAsBytesSync();
    pen = await aPenDown();
    await tester.pump(const Duration(minutes: 1));
    expect(saving(session), isFalse, reason: '⛔premise: held for the pen');
    await theScreenGoes(tester);
    await pen.up();
    expect(saving(session), isFalse, reason: 'no save begun');
    await settled(tester);

    expect(session.projectFile.hasUnsavedChanges, isTrue);
    expect(file.readAsBytesSync(), before);
  });

  for (final (moment, gone) in [
    ('the screen gone before the tick', true),
    ('nor one waiting for the hand as the screen goes', false),
  ]) {
    testWidgets('🎯nor asks a never-saved project where to go — the question '
        'a tick asks of one: $moment', (tester) async {
      final session = await theShell(tester);
      expect(
        session.projectFile.placeToSave,
        isNull,
        reason: '⛔premise: never saved',
      );
      changed(session);
      if (gone) {
        await theScreenGoes(tester);
      }
      AppSave.settings.value = const AppSaveSettings(
        periodicSnapshotMinutes: 1,
      );
      await tester.pump(const Duration(minutes: 1));
      if (!gone) {
        await theScreenGoes(tester);
      }
      await tester.pump(HandAtRest.rest);
      await settled(tester);

      expect(askedOf(), [AppText.strings.screenWentTitle]);
      expect(session.projectFile.hasUnsavedChanges, isTrue);
    });
  }
}
