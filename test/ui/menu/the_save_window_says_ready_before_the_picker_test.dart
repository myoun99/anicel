import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart'
    show LostWithItsFile;
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';

/// 🚨★★★**「READY」 BEFORE THE PICKER, 「SAVED」 ONLY AFTER IT** (F-57).
///
/// 유저 2026-08-31, on an iPad: 「로딩창뜨고 **저장이 완료됬습니다** 뜨고
/// 픽커 뜨는데, 그게아니라 로딩창뜨고, **준비가 완료됐습니다** 띄우고 …
/// 픽커 완료되고 나서 로딩/저장완료 안내창 띄우는게 직관적」.
///
/// It was a lie, not a wording preference: a scoped platform has no save
/// panel, so the archive is written into the app container FIRST and the
/// picker then places it — and cancelling there DELETES the file the window
/// just called saved.
///
/// 🗣️↩️Neither 「Ready」 nor 「Saved」 is said any more (유저 11-05,
/// bundle-red-paste-behind-the-wait-window-Q1 · Q2: no wait window says its
/// work is over). What F-57 leaves standing is the running line: the window
/// before the picker says it is getting ready, never that it saves — and no
/// window comes after the picker to say anything.
///
/// 🚨**WHY THIS TEST DID NOT EXIST WHEN THE FIX SHIPPED.** The only seam
/// into [promptSaveProjectAs] was `savePicker`, and it was worse than
/// useless: **nothing supplied it** anywhere in `lib/` or `test/`, and its
/// `Future<String?>` could not say `placed`, so injecting one took the
/// DESKTOP branch and skipped the very ordering above. The seam is gone;
/// what replaced it is [ProjectArchiveWriter], because the real writer goes
/// through `Isolate.run` four times and a fake clock can never complete one.
/// The picker keeps the seam the platform code already shares
/// ([FolderPicker.debugFileExporter]).
void main() {
  late EditorSessionManager session;
  late Directory placedFolder;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    placedFolder = Directory.systemTemp.createTempSync('qa_f57_');
    // A scoped platform is the only one that stages-then-places, which is
    // the whole shape under test.
    FolderPicker.debugOperatingSystem = 'ios';
  });

  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugFileExporter = null;
    session.dispose();
    deleteTempQuietly(placedFolder);
  });

  /// The labels the progress windows can show. Read through the getters so
  /// this follows the app's language rather than restating English.
  List<String> labels() => [
    AppText.strings.savePrepareRunning,
    AppText.strings.saveProgressRunning,
  ];

  testWidgets('🚨the window before the picker says it is getting READY, '
      'never that it saves — and no window follows the picker', (tester) async {
    final pickerOpened = Completer<void>();
    final letPickerAnswer = Completer<FolderGrant>();
    late String stagedPath;
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) {
          stagedPath = sourcePath;
          pickerOpened.complete();
          return letPickerAnswer.future;
        };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => promptSaveProjectAs(
                context,
                session,
                // ⛔The real writer cannot run here — see
                // [ProjectArchiveWriter]. Marker bytes so the assertion
                // below can tell the staged archive from an empty husk.
                writeArchive: (path, report, _) async {
                  File(path).writeAsBytesSync(const [7, 7, 7, 7]);
                  report(1);
                  return (
                    mediaInFile: const <String>{},
                    fontsInFile: const <String>{},
                    cleanAsOf: session.projectFile.editCount,
                  );
                },
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));

    /// Every progress label that reached the screen while [until] was still
    /// false — and whether a wait window stood at all. ⚠️A single
    /// `pumpAndSettle` cannot answer this: the staging window opens and
    /// closes before the picker is reached, so by the time the tree is
    /// settled there is nothing left to look at. What the user reads is a
    /// sequence, so the test watches one.
    Future<({Set<String> labels, bool windowStood})> seenUntil(
      bool Function() until, {
      int framesAfter = 0,
    }) async {
      final seen = <String>{};
      var windowStood = false;
      var after = 0;
      for (var frame = 0; frame < 400; frame += 1) {
        if (until()) {
          if (after == framesAfter) {
            break;
          }
          after += 1;
        }
        await tester.pump(const Duration(milliseconds: 16));
        windowStood =
            windowStood ||
            find.byType(AppProgressDialog).evaluate().isNotEmpty;
        for (final label in labels()) {
          if (find.text(label).evaluate().isNotEmpty) {
            seen.add(label);
          }
        }
      }
      return (labels: seen, windowStood: windowStood);
    }

    final beforePicker = await seenUntil(() => pickerOpened.isCompleted);
    expect(
      pickerOpened.isCompleted,
      isTrue,
      reason: 'fixture: staging ran and the picker was reached',
    );
    expect(
      File(stagedPath).readAsBytesSync(),
      const [7, 7, 7, 7],
      reason: 'fixture: what the picker was offered IS the staged archive',
    );
    expect(
      beforePicker.labels,
      contains(AppText.strings.savePrepareRunning),
      reason: 'the staging window says it is getting READY on its way past',
    );
    expect(
      beforePicker.labels,
      isNot(contains(AppText.strings.saveProgressRunning)),
      reason:
          '🚨F-57: nothing is saved yet — cancelling the picker still '
          'deletes this file. Announcing the WRITE as the SAVE is the lie '
          'the user reported.',
    );

    final placed = '${placedFolder.path}/scene.anicel';
    letPickerAnswer.complete(
      FolderGrant.granted(path: placed, kind: GrantKind.file),
    );
    final afterPicker = await seenUntil(
      () => session.projectFile.path == placed,
      framesAfter: 30,
    );
    expect(
      session.projectFile.path,
      placed,
      reason:
          'the session adopted what the picker placed, without a second write',
    );
    expect(
      afterPicker.windowStood,
      isFalse,
      reason: '🗣️no window comes after the picker to say 「Saved」: no wait '
          'window says its work is over (11-05)',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️F-494: the window before the picker names the stretch the '
      'write is in, as a save\'s window does', (tester) async {
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) async =>
            FolderGrant.granted(
              path: '${placedFolder.path}/scene.anicel',
              kind: GrantKind.file,
            );
    final named = Completer<void>();
    final letWriteEnd = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => promptSaveProjectAs(
                context,
                session,
                writeArchive: (path, report, say) async {
                  say(SaveStretch.media);
                  named.complete();
                  await letWriteEnd.future;
                  File(path).writeAsBytesSync(const [7, 7, 7, 7]);
                  report(1);
                  return (
                    mediaInFile: const <String>{},
                    fontsInFile: const <String>{},
                    cleanAsOf: session.projectFile.editCount,
                  );
                },
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    for (var frame = 0; frame < 400 && !named.isCompleted; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump();

    expect(named.isCompleted, isTrue, reason: 'fixture: the write began');
    expect(
      find.text(AppText.strings.saveStepMedia),
      findsOneWidget,
      reason: 'the staging write is a whole save: its line says what it is '
          'writing, not 「준비 중」 for its whole length',
    );

    letWriteEnd.complete();
    for (var frame = 0; frame < 400; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byType(AppProgressDialog).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️F-494: the app\'s own writer tells the window before the '
      'picker the stretches it writes', (tester) async {
    drawOnCurrentFrame(session);
    final placed = '${placedFolder.path}/scene.anicel';
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) async =>
            FolderGrant.granted(path: placed, kind: GrantKind.file);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => promptSaveProjectAs(context, session),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('go'));
    final lines = watchTheLine(tester);
    await settleBehindTheWaitWindow(
      tester,
      () => session.projectFile.path == placed,
    );
    await tester.pumpAndSettle();

    expect(session.projectFile.path, placed, reason: 'fixture: it saved');
    expect(lines, contains(AppText.strings.saveStepCels));
  });

  testWidgets('🚨a Save As the picker PLACED says what the staged copy could '
      'not carry (F-72)', (tester) async {
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) async =>
            FolderGrant.granted(
              path: '${placedFolder.path}/scene.anicel',
              kind: GrantKind.file,
            );
    const lostKey = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('l'),
      frameId: FrameId('f'),
    );
    const notice = ValueKey<String>('save-cels-lost-notice');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => promptSaveProjectAs(
                context,
                session,
                writeArchive: (path, report, _) async {
                  File(path).writeAsBytesSync(const [7, 7, 7, 7]);
                  // What the real writer reports when a cel's only copy
                  // was in a file that has gone.
                  session.projectDoor.celsLostToAMissingFile = {
                    lostKey: LostWithItsFile.projectFile,
                  };
                  report(1);
                  return (
                    mediaInFile: const <String>{},
                    fontsInFile: const <String>{},
                    cleanAsOf: session.projectFile.editCount,
                  );
                },
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    for (var frame = 0; frame < 400; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      if (find.byKey(notice).evaluate().isNotEmpty) {
        break;
      }
    }

    expect(
      session.projectFile.path,
      '${placedFolder.path}/scene.anicel',
      reason: 'fixture: the picker placed it and the session adopted it',
    );
    expect(
      find.byKey(notice),
      findsOneWidget,
      reason: 'the placed end of a Save As tells, like every other end',
    );
    await tester.pumpAndSettle();
  });
}
