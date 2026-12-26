import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/app_ui_scale.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';
import 'fake_ffmpeg_process.dart';

/// the-export-windows-result-is-one-letter-on-an-upright-phone (검증/서피스
/// 12-23): the footer's order line, laid first, left the sentence a run
/// ended on 「E…」. Once a run has ended its sentence has the footer's room
/// to itself, and stands on two lines where one does not hold it — with the
/// footer as tall as it was.
///
/// 🚨WHOLE in every language up to the largest scale, on the narrowest of
/// phones — ⚠️but Japanese, whole up to the stop before it: where the buttons leave it less than two lines of it take, the
/// footer stands it above them. ↩️Between them still till the evening of
/// 12-24: at 100% cut in four languages on a phone 360 wide, in three on
/// one of 411 (검증/메인PC).
///
/// A phone's footer has 「공유」 beside Export: the window stands as a
/// phone's here, its three buttons where they were as the sentence comes.
void main() {
  opensTheEnginesScreens();
  setUpAll(loadTheAppFaces);

  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('anicel-export-phone');
    FolderPicker.debugOperatingSystem = 'android';
  });
  tearDown(() {
    AppText.settings.value = const AppLanguageSettings();
    FolderPicker.debugOperatingSystem = null;
    deleteTempQuietly(temp);
  });

  EditorSessionManager film() => EditorSessionManager(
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
              duration: 4,
              canvasSize: const CanvasSize(width: 8, height: 8),
              layers: [
                Layer(
                  id: const LayerId('layer'),
                  name: 'A',
                  frames: [
                    for (final id in ['f1', 'f2', 'f3', 'f4'])
                      Frame(id: FrameId(id), duration: 1),
                  ],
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

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));

  /// The window on a phone's upright screen of [screen], each of its runs
  /// cancelled at the second frame.
  Future<ExportDialogState> open(WidgetTester tester, Size screen) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = screen;
    addTearDown(tester.view.reset);
    final session = film();
    addTearDown(session.dispose);
    late ExportDialogState state;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: () async => temp.path,
            videoExportService: VideoExportService(
              processStarter: (executable, arguments) async =>
                  FakeFfmpegProcess(
                    onFrame: (framesSoFar) {
                      if (framesSoFar >= 2) {
                        state.cancelExport();
                      }
                    },
                  ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.settleExportPreview();
    await tester.pumpAndSettle();
    return state = tester.state<ExportDialogState>(
      find.byType(ExportDialog),
    );
  }

  testWidgets('the next run takes the room back: its progress stands beside '
      'the order line, and no sentence of the last', (tester) async {
    final state = await open(tester, const Size(411, 923));
    await tester.runAsync(state.export);
    await tester.pump();
    expect(keyed('export-status'), findsOneWidget);
    expect(keyed('export-progress'), findsNothing);

    final held = Completer<void>();
    var holding = false;
    state.debugHoldEachRun = () {
      holding = true;
      return held.future;
    };
    late Future<void> next;
    await tester.runAsync(() async {
      next = state.export();
      expect(await pollUntil(() => holding), isTrue);
    });
    await tester.pump();
    expect(keyed('export-progress'), findsOneWidget);
    expect(keyed('export-order-line'), findsOneWidget);
    expect(keyed('export-status'), findsNothing);

    await tester.runAsync(() async {
      held.complete();
      await next;
    });
    await tester.pump();
    expect(keyed('export-status'), findsOneWidget);
    expect(keyed('export-progress'), findsNothing);
  });

  for (final (language, phone, scale) in [
    for (final language in AppLanguage.values) ...[
      (language, const Size(411, 923), 0.7),
      (language, const Size(360, 800), AppUiScale.defaultStop),
      (
        language,
        const Size(360, 800),
        language == AppLanguage.ja ? 1.4 : AppUiScale.ladder.last,
      ),
    ],
  ]) {
    testWidgets('🚨in ${language.name} at $scale of a phone '
        '${phone.width.round()} wide', (tester) async {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      final state = await open(tester, phone / (scale * AppUiScale.base));
      expect(keyed('export-order-line'), findsOneWidget);
      final button = tester.getRect(keyed('export-run-button'));
      final queue = tester.getRect(keyed('export-queue-add-button'));
      final share = tester.getRect(keyed('export-share-button'));

      await tester.runAsync(state.export);
      await tester.pump();

      final line = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: keyed('export-status'),
          matching: find.bySubtype<RichText>(),
        ),
      );
      expect(line.didExceedMaxLines, isFalse);
      final status = tester.getRect(keyed('export-status'));
      if (scale >= AppUiScale.defaultStop) {
        expect((status.left, status.right), (queue.left, button.right));
        expect(status.bottom, lessThan(queue.top));
      }
      expect(keyed('export-order-line'), findsNothing);
      expect(
        [
          for (final key in [
            'export-queue-add-button',
            'export-share-button',
            'export-run-button',
          ])
            tester.getRect(keyed(key)),
        ],
        [queue, share, button],
        reason: 'nothing of the footer moved for it',
      );
      expect(tester.takeException(), isNull);
    });
  }
}
