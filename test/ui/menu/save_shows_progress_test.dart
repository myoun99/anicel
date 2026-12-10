import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/carried_media_fixture.dart' show noise;
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// 🔑 THE WIRING — the part the user actually presses.
///
/// The window and the percentage are each tested where they live. What was
/// missing is the thing between them: that a manual save GOES THROUGH the
/// window at all, and that the contract the exit gate depends on — a bool
/// saying whether the file was written — tells the truth.
///
/// Every manual save in the app funnels through [saveProjectShowingProgress]
/// so this cannot be true of one button and false of another. That funnel
/// is why the exit path stopped throwing past its own return, so its
/// failure branch is a tested branch here rather than a hopeful one.
void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('qa-save-progress-ui-');
  });

  tearDown(() => deleteTempQuietly(directory));

  /// Runs [action] inside a real Navigator + ScaffoldMessenger, which the
  /// window and the error notice both need, and answers whether the window
  /// was ever on screen.
  ///
  /// ⚠️ Both clocks lent ([settleBehindTheWaitWindow]), NOT `pumpAndSettle`.
  /// A real save crosses into an isolate, which needs real time that the
  /// fake clock never grants — and the window holds a turning spinner, which
  /// is an animation that never settles, so `pumpAndSettle` would time out
  /// even if the save could finish. Both halves of that are why this harness
  /// looks the way it does. ↩️It tapped inside `runAsync` and pumped by hand
  /// until 10-20, where the window's linger is 900ms of real time a save.
  Future<({bool? result, bool sawWindow})> runSave(
    WidgetTester tester,
    Future<bool> Function(BuildContext context) action,
  ) async {
    bool? result;
    var done = false;
    var sawWindow = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await action(context);
                done = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    await tester.pump();
    // Polled rather than sampled once: a small project saves fast, and a
    // single look after a fixed number of pumps would be a race about
    // machine speed rather than about the window.
    await settleBehindTheWaitWindow(tester, () {
      if (find
          .byKey(const ValueKey<String>('save-progress-dialog'))
          .evaluate()
          .isNotEmpty) {
        sawWindow = true;
      }
      return done;
    });
    await tester.pump();
    await tester.pump();
    expect(done, isTrue, reason: 'the save never came back');
    return (result: result, sawWindow: sawWindow);
  }

  EditorSessionManager session() =>
      EditorSessionManager(initialProject: createDefaultProject());

  testWidgets('a manual save is seen happening, and says so when it lands', (
    tester,
  ) async {
    final s = session();
    final path = '${directory.path.replaceAll('\\', '/')}/scene.anicel';

    final run = await runSave(
      tester,
      (context) => saveProjectShowingProgress(context, s, path),
    );

    expect(
      run.sawWindow,
      isTrue,
      reason: 'the save ran with nothing in front of it',
    );
    expect(run.result, isTrue);
    expect(File(path).existsSync(), isTrue, reason: 'and it really wrote');
    expect(
      find.byKey(const ValueKey<String>('save-progress-dialog')),
      findsNothing,
      reason: 'the window does not outstay the save',
    );
  });

  testWidgets('🗣️F-304 · F-680: the save\'s window says it is PREPARING '
      'until the save names what it does — the changed cels pressed first, '
      'and every count inside a named stretch (「저장준비중 이라는 창을 '
      '띄우는게 좋을듯」 · 「준비중이 오래걸리는데 이 항목 뭔지?」)', (
    tester,
  ) async {
    final s = session();
    // Cels for the save to write, so it has something to count.
    for (var i = 0; i < 3; i += 1) {
      s.cutVerbs.createCut();
      drawOnCurrentFrame(s);
    }
    final path = '${directory.path.replaceAll('\\', '/')}/scene.anicel';
    final labels = <String>[];
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await saveProjectShowingProgress(context, s, path);
                done = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    final lines = watchTheLine(tester);
    await tester.pump();
    await settleBehindTheWaitWindow(tester, () {
      final window = find.byType(AppProgressDialog);
      if (window.evaluate().isNotEmpty) {
        final label = tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('app-progress-label')),
            )
            .data!;
        if (labels.isEmpty || labels.last != label) {
          labels.add(label);
        }
      }
      return done;
    });
    await tester.pump();
    await tester.pump();

    expect(done, isTrue, reason: 'the save never came back');
    expect(
      labels.first,
      AppText.strings.savePrepareRunning,
      reason: 'what the window says the moment it is up',
    );
    expect(
      lines.firstWhere((line) => line != AppText.strings.savePrepareRunning),
      AppText.strings.saveStepPressing,
      reason: 'the cels drawn are pressed before the writer starts: $lines',
    );
    expect(
      lines,
      isNot(contains('')),
      reason: 'no count hands the line back to the running label: $lines',
    );
    s.dispose();
    await tester.pump();
  });

  /// Every line the save window showed while a save ran from it, in order.
  Future<List<String>> linesOfASave(
    WidgetTester tester,
    EditorSessionManager s,
    String path,
  ) async {
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await saveProjectShowingProgress(context, s, path);
                done = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    final lines = watchTheLine(tester);
    await tester.pump();
    await settleBehindTheWaitWindow(tester, () => done);
    await tester.pump();
    await tester.pump();
    expect(done, isTrue, reason: 'the save never came back');
    return lines;
  }

  /// [lines] from where [first] was named on: a count does not take a
  /// stretch's name back — the line says it until the next is named.
  void expectEachNameHeld(List<String> lines, String first) {
    expect(lines, contains(first));
    expect(
      lines.skipWhile((line) => line != first),
      isNot(contains('')),
      reason: 'a count took a stretch\'s name back: $lines',
    );
  }

  testWidgets('🗣️F-494: past its first count the window names what the save '
      'is writing — the cels, then the media (「저장중 말고 … 하고있는 과정을 '
      '보여주는식으로」)', (tester) async {
    final s = session();
    drawOnCurrentFrame(s);
    final sound = '${directory.path.replaceAll('\\', '/')}/대사.wav';
    await tester.runAsync(() async {
      File(sound).writeAsBytesSync(noise(300 * 1024));
      await s.mediaPool.importMediaFiles([sound], copyIntoProject: true);
    });
    final path = '${directory.path.replaceAll('\\', '/')}/scene.anicel';

    final lines = await linesOfASave(tester, s, path);

    expect(
      lines.where((line) => line.isNotEmpty),
      [
        AppText.strings.savePrepareRunning,
        AppText.strings.saveStepPressing,
        AppText.strings.saveStepProject,
        AppText.strings.saveStepCels,
        AppText.strings.saveStepMedia,
      ],
      reason: 'each stretch of the write, as it moved on: $lines',
    );
    expectEachNameHeld(lines, AppText.strings.saveStepCels);
    s.dispose();
    await tester.pump();
  });

  testWidgets('🗣️F-494: a save that takes a carried file out names setting '
      'it aside before it counts a byte, and holds the name through the '
      'copy', (tester) async {
    final s = session();
    drawOnCurrentFrame(s);
    final sound = '${directory.path.replaceAll('\\', '/')}/대사.wav';
    final path = '${directory.path.replaceAll('\\', '/')}/scene.anicel';
    await tester.runAsync(() async {
      File(sound).writeAsBytesSync(noise(300 * 1024));
      await s.mediaPool.importMediaFiles([sound], copyIntoProject: true);
      await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    });
    s.mediaPool.removeMediaAsset(sound);

    final lines = await linesOfASave(tester, s, path);

    expect(
      lines.where((line) => line.isNotEmpty),
      [
        AppText.strings.savePrepareRunning,
        AppText.strings.saveStepKeepingLeftBehind,
        AppText.strings.saveStepProject,
        AppText.strings.saveStepCompacting,
      ],
      reason: 'the copy into the room, then the push-down: $lines',
    );
    expectEachNameHeld(lines, AppText.strings.saveStepKeepingLeftBehind);
    s.dispose();
    await tester.pump();
  });

  testWidgets('🗣️I-19: THE Save — File menu, Ctrl+S and the exit prompt ask '
      'one function — goes back to the bound file through the same window', (
    tester,
  ) async {
    // 「법 나뉘어진거있으면 겸사겸사 통일」: the menu's Save and the exit
    // prompt's Save each asked 「is there a file yet?」 on their own.
    final s = session();
    final path = '${directory.path.replaceAll('\\', '/')}/scene.anicel';
    await runSave(
      tester,
      (context) => saveProjectShowingProgress(context, s, path),
    );
    expect(s.projectFile.path, isNotNull, reason: 'a save binds the session');

    s.cutVerbs.createCut();
    expect(s.projectFile.hasUnsavedChanges, isTrue);

    final run = await runSave(tester, (context) async {
      await saveProject(context, s);
      return true;
    });

    expect(run.sawWindow, isTrue, reason: 'the same window as every save');
    expect(
      s.projectFile.hasUnsavedChanges,
      isFalse,
      reason: 'it wrote to the file it is bound to — no picker was asked',
    );
    // An edited session schedules work of its own; the binding checks for
    // stray timers before teardown runs, so it has to go down in the body.
    s.dispose();
    await tester.pump();
  });

  testWidgets('🚨 a save that FAILS reports false and leaves no window up', (
    tester,
  ) async {
    // The contract the exit gate leans on. Before the funnel this path threw
    // straight over `return !hasUnsavedChanges`, so "save and quit" on a
    // failing disk neither saved nor said anything — and a modal that
    // outlived the failure would have hidden the notice as well.
    final blocker = File('${directory.path}/blocker')..createSync();
    final impossible = '${blocker.path.replaceAll('\\', '/')}/scene.anicel';
    final s = session();

    final run = await runSave(
      tester,
      (context) => saveProjectShowingProgress(context, s, impossible),
    );

    expect(run.result, isFalse);
    expect(
      find.byKey(const ValueKey<String>('save-progress-dialog')),
      findsNothing,
      reason: 'a failure that leaves the modal up is a spinner for ever',
    );
    // F-10: the bottom-of-window strip is gone; a refusal is told in the
    // shared notice window now.
    expect(
      find.byType(AppConfirmDialog),
      findsOneWidget,
      reason: 'and the user is told, from a screen that can be seen again',
    );
  });

  testWidgets('🚨a save the FILE refuses is told as one — why, and that the '
      'work is in the failed copy — not as a bare error', (tester) async {
    // 유저 2026-09-23 (whole-write-temp-beside-the-file Q2): 「저장에
    // 실패하여 앱컨테이너에 있다는걸 그 상황에 알려주기 … 왜 실패했는지 …
    // 명시」.
    FolderPicker.debugOperatingSystem = 'windows';
    addTearDown(() => FolderPicker.debugOperatingSystem = null);
    final refusing = '${directory.path.replaceAll('\\', '/')}/held.anicel';
    Directory(refusing).createSync();
    final s = session();

    final run = await runSave(
      tester,
      (context) => saveProjectShowingProgress(context, s, refusing),
    );

    expect(run.result, isFalse);
    expect(
      find.byKey(const ValueKey<String>('save-failure-notice')),
      findsOneWidget,
    );
    expect(s.projectFile.failedCopy, isNotNull);
    s.dispose();
    await tester.pump();
  });

  testWidgets('the project is still dirty after a failed save', (tester) async {
    // What the exit gate actually reads. If a failed save left the session
    // looking clean, "save and quit" would quit.
    final blocker = File('${directory.path}/blocker2')..createSync();
    final s = session();
    s.cutVerbs.createCut();
    expect(s.projectFile.hasUnsavedChanges, isTrue);

    await runSave(
      tester,
      (context) => saveProjectShowingProgress(
        context,
        s,
        '${blocker.path.replaceAll('\\', '/')}/scene.anicel',
      ),
    );

    expect(
      s.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'the work is not in a file, so the close must be called off',
    );
    // An edited session schedules work of its own; the binding checks for
    // stray timers before teardown runs, so it has to go down in the body.
    s.dispose();
    await tester.pump();
  });
}
