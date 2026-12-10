import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/app_camera_look_settings.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/camera_shot.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart'
    show PlaybackScope;
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// 🗣️F-652-Q1 · Q2 (유저 2026-12-05): 「둘 다 — 설정으로 고른다」 ·
/// 「기본값은 프로방식으로」 · 「환경설정 → 화면」 — a run seen through the
/// camera view lands its shot as Preferences ▸ Display says, changed as it
/// is changed; and 🗣️Q3 「따로로 하자」: a film and a panel do not follow
/// the screen's row. A canvas that stands is seen through no camera — the
/// camera's frame is drawn OVER it — and lands on its pixels.
void main() {
  testWidgets('a run seen through the camera lands as the preference says, '
      'changed as it is changed — a film and a panel by their own doors', (
    tester,
  ) async {
    final was = AppCameraLookSettings.settings.value;
    addTearDown(() => AppCameraLookSettings.settings.value = was);
    AppCameraLookSettings.settings.value = const AppCameraLookSettings();
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    session.createDrawingAtCurrentFrame();
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final camera = ValueNotifier<bool>(true);
    final dim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(camera.dispose);
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: session,
            brushToolState: brushTool,
            cameraViewEnabled: camera,
            cameraDimOpacity: dim,
          ),
        ),
      ),
    );
    await tester.pump();
    CameraShotAt? shot() =>
        tester.widget<CameraShot>(find.byType(CameraShot)).shot;
    PictureLanding lands() =>
        tester.widget<FramePictureView>(theFramesPicture()).landing;

    expect(shot(), isNull, reason: '⛔premise: standing, seen through none');
    expect(lands(), PictureLanding.fitted);

    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    expect(shot(), isNotNull, reason: '⛔premise: run through the camera');
    expect(shot()!.landing, PictureLanding.smooth, reason: 'the default');
    expect(lands(), PictureLanding.smooth);

    AppCameraLookSettings.settings.value = const AppCameraLookSettings(
      landing: PictureLanding.fitted,
    );
    await tester.pump();
    expect(shot()!.landing, PictureLanding.fitted);
    expect(lands(), PictureLanding.fitted);

    AppCameraLookSettings.settings.value = const AppCameraLookSettings();
    await tester.pump();
    expect(shot()!.landing, PictureLanding.smooth);
    expect(lands(), PictureLanding.smooth);

    playback.stop();
    await tester.pump();
    await tester.pump();
    expect(shot(), isNull);
    expect(lands(), PictureLanding.fitted);
    // The warmer's debounced timers cannot be cancelled by a dispose.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // The same law where every cut plays: the run is the track stack's then
  // (editor_canvas_area's `_buildTrackStackView`, ofTheRun), and its cut's
  // picture through the camera lands as the preference says too.
  // 🔬관제 12-09 09:5x (타임라인/콘티 O.L 뮤턴트 O9): that mount's landing
  // put as fitted turned no test red.
  testWidgets('a run of every cut seen through the camera lands as the '
      'preference says, changed as it is changed', (tester) async {
    final was = AppCameraLookSettings.settings.value;
    addTearDown(() => AppCameraLookSettings.settings.value = was);
    AppCameraLookSettings.settings.value = const AppCameraLookSettings();
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    session.createDrawingAtCurrentFrame();
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final camera = ValueNotifier<bool>(true);
    final dim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(camera.dispose);
    addTearDown(dim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: session,
            brushToolState: brushTool,
            cameraViewEnabled: camera,
            cameraDimOpacity: dim,
          ),
        ),
      ),
    );
    await tester.pump();
    final ofTheRun = find.descendant(
      of: find.byKey(const ValueKey<String>('canvas-track-stack-view')),
      matching: find.byType(FramePictureView),
    );
    List<PictureLanding> lands() => [
      for (final view in tester.widgetList<FramePictureView>(ofTheRun))
        view.landing,
    ];

    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.allCuts);
    await tester.pump();
    expect(lands(), isNotEmpty, reason: '⛔premise: the track stack runs');
    expect(lands(), everyElement(PictureLanding.smooth), reason: 'default');

    AppCameraLookSettings.settings.value = const AppCameraLookSettings(
      landing: PictureLanding.fitted,
    );
    await tester.pump();
    expect(lands(), everyElement(PictureLanding.fitted));

    AppCameraLookSettings.settings.value = const AppCameraLookSettings();
    await tester.pump();
    expect(lands(), everyElement(PictureLanding.smooth));

    playback.stop();
    await tester.pump();
    await tester.pump();
    // The warmer's debounced timers cannot be cancelled by a dispose.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });
}
