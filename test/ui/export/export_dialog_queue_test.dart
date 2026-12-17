import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/the_tree_goes_first.dart';

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  late Directory temp;

  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-export-queue');
  });

  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  Frame frame(String id) =>
      Frame(id: FrameId(id), duration: 1);

  EditorSessionManager session() => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            Cut(
              id: const CutId('cut'),
              name: 'Cut',
              duration: 2,
              canvasSize: const CanvasSize(width: 8, height: 8),
              layers: [
                Layer(
                  id: const LayerId('layer'),
                  name: 'A',
                  frames: [frame('f1'), frame('f2')],
                ),
                createCameraLayer(cutId: const CutId('cut')),
              ],
            ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    ),
  );

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager manager, {
    String? Function()? askedWhere,
  }) async {
    // A screen whose half (F-337) is room for the render queue beside the
    // least the preview takes (the Cels list with its attach column), so
    // the drawer stays open. ↩️1960, until 「이미지」 stood the rules wider
    // than 「Art」 did (F-578-Q4); the pill reads 「Art」 again since H103,
    // and the wider screen is room for it as well.
    await tester.binding.setSurfaceSize(const Size(2040, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: manager,
            // Where a job goes is asked as it is queued, and a run as it
            // is pressed: the folder this answers then.
            exportDirectoryPicker: () async =>
                askedWhere == null ? temp.path : askedWhere(),
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    return state;
  }

  testWidgets('Add to Queue freezes specs; Render All runs them in order '
      'and restores the setup', (tester) async {
    final state = await pumpDialog(tester, session());
    await pickExportStill(tester, ExportStillFormat.png);

    // Job 1: no base typed — the cut's name. Then type one and queue job 2.
    await tester.tap(
      find.byKey(const ValueKey<String>('export-queue-add-button')),
    );
    await tester.pump();

    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('export-naming-base-field')),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('export-naming-base-field')),
      'shot',
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('export-queue-add-button')),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('export-queue-job-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('export-queue-job-2')),
      findsOneWidget,
    );

    await tester.runAsync(state.runQueue);
    await tester.pump();

    expect(filesWrittenUnder(temp), [
      'Cut_0001.png',
      'Cut_0002.png',
      'shot_0001.png',
      'shot_0002.png',
    ]);
    expect(find.textContaining('Done'), findsNWidgets(2));
    // The user's own setup (base 'shot') survives the batch.
    final baseField = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('export-naming-base-field')),
    );
    expect(baseField.controller?.text, 'shot');
    expect(
      find.textContaining('Queue: 2 jobs done'),
      findsOneWidget,
    );
  });

  testWidgets('a failing job marks itself and the rest still run',
      (tester) async {
    // The temp is the home here, so a fold would change the line below on
    // every machine — not only where the temp stands under the user's home.
    debugHomesInstead = [temp.path];
    addTearDown(() => debugHomesInstead = null);
    // Job 1 aims INSIDE A FILE — the write must fail.
    final blocker = File('${temp.path}/blocker')..createSync();
    final asked = ['${blocker.path}/nested', temp.path];
    final state = await pumpDialog(
      tester,
      session(),
      askedWhere: () => asked.removeAt(0),
    );
    await pickExportStill(tester, ExportStillFormat.png);

    for (var job = 0; job < 2; job += 1) {
      await tester.tap(
        find.byKey(const ValueKey<String>('export-queue-add-button')),
      );
      await tester.pump();
      await tester.pump();
    }
    expect(asked, isEmpty, reason: 'each job was asked its folder');

    await tester.runAsync(state.runQueue);
    await tester.pump();

    expect(find.textContaining('Failed'), findsOneWidget);
    expect(find.textContaining('Done'), findsOneWidget);
    expect(
      find.textContaining('1 job done, 1 failed'),
      findsOneWidget,
    );
    expect(filesWrittenUnder(temp), [
      'Cut_0001.png',
      'Cut_0002.png',
      'blocker',
    ]);
    // 🗣️Card the-failed-copy-picker-and-file-errors-show-the-users-folder
    // (유저 2026-12-16: 「사용자가 보고 판단하는 그런 창들은 투명하게 경로
    // 보여야되」): the failed job's line says the error's own words, a path
    // in them the real one whole, the home and all. ↩️The home in them was
    // written ~ (2026-12-15); the fold is the debug window's alone now.
    final failure = [
      for (final text in tester.widgetList<Text>(find.anyText()))
        if ((text.data ?? '').contains('blocker')) text.data!,
    ];
    expect(failure, hasLength(1), reason: 'the failed job\'s line');
    expect(failure.single, contains(blocker.path));
    expect(failure.single, isNot(contains('~')));
    expect(
      homeFolded(failure.single),
      isNot(failure.single),
      reason: 'the home stands in it whole, for a fold to change',
    );
  });

  testWidgets('clicking a queued job restores its setup and removes it',
      (tester) async {
    final state = await pumpDialog(tester, session());
    await pickExportStill(tester, ExportStillFormat.png);
    await tester.tap(
      find.byKey(const ValueKey<String>('export-queue-add-button')),
    );
    await tester.pump();

    // Drift back to video, then restore the queued PNG job.
    await pickExportContainer(tester, ExportVideoContainer.mp4);
    await tester.tap(find.byKey(const ValueKey<String>('export-queue-job-1')));
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('export-queue-job-1')),
      findsNothing,
    );
    expect(tester.exportPreviewName, 'Cut_0001.png');
    expect(state.debugImageFrame, isNotNull);
  });
}
