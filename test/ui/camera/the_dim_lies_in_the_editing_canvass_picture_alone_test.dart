import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show StackedAllBut;
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/session/canvas_adjust.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE CAMERA VIEW'S DIM IS THE EDITING CANVAS'S PICTURE'S, AND NO OTHER
/// PICTURE'S (card the-tablets-have-a-screen-beneath-too, 관제 2026-12-30:
/// 「내보내기 · 재생 · 썸네일 · 콘티의 그림에는 이 막이 절대 들어가지 않는 것을
/// 시험으로 못 박기」) — the last of what lies over it, past the camera's
/// frame as it is shown.
void main() {
  List<StackedAllBut> dims(WidgetTester tester) => [
    for (final view in tester.widgetList<FramePictureView>(
      find.byType(FramePictureView, skipOffstage: false),
    ))
      for (final over in view.over)
        if (over case ShownParts(:final parts))
          ...parts.whereType<StackedAllBut>(),
  ];

  testWidgets('it lies past the camera\'s frame while the camera view is on, '
      'and in none of a run\'s pictures', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(true);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: session,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Size framed() {
      final (topLeft, _, bottomRight, _) = dims(tester).single.corners;
      return Rect.fromPoints(topLeft, bottomRight).size;
    }

    final project = session.camera.cameraFrameSize;
    expect(dims(tester).single.argb, 0x80000000);
    expect(framed(), Size(project.width.toDouble(), project.height.toDouble()));
    expect(
      tester
          .widget<FramePictureView>(find.byType(FramePictureView).first)
          .over
          .last,
      isA<ShownParts>().having(
        (over) => over.parts.single,
        'the last over it',
        isA<StackedAllBut>(),
      ),
    );

    cameraDim.value = 0.2;
    await tester.pump();
    expect(dims(tester).single.argb, 0x33000000);
    cameraDim.value = 0;
    await tester.pump();
    expect(dims(tester), isEmpty);
    cameraDim.value = 0.5;
    cameraView.value = false;
    await tester.pump();
    expect(dims(tester), isEmpty);
    cameraView.value = true;
    await tester.pump();

    // The camera's frame dragged larger on the canvas (I-80).
    const grabbed = CameraSizeDraft(size: CanvasSize(width: 640, height: 360));
    session.canvasAdjust
      ..begin(grabbed)
      ..show(grabbed.scaled(2, 2));
    await tester.pump();
    expect(framed(), const Size(1280, 720));
    session.canvasAdjust.end();
    await tester.pump();

    for (final scope in PlaybackScope.values) {
      expect(dims(tester), hasLength(1), reason: '⛔premise');
      session.playbackRig.playback.play(scope: scope);
      await tester.pump();
      expect(session.playbackRig.playback.isActive, isTrue);
      expect(find.byType(FramePictureView), findsWidgets);
      expect(dims(tester), isEmpty, reason: '$scope');
      session.playbackRig.playback.stop();
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
  });

  test('and is laid nowhere else: only the editing canvas asks for it', () {
    List<String> naming(String word) => [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains(word))
          file.path.replaceAll(r'\', '/'),
    ];
    expect(
      naming('cameraDim('),
      unorderedEquals([
        'lib/src/ui/camera/camera_frame_overlay.dart',
        'lib/src/ui/editor_canvas_area.dart',
      ]),
    );
    expect(
      naming('StackedAllBut('),
      unorderedEquals([
        'lib/src/ui/camera/camera_frame_overlay.dart',
        'lib/src/ui/canvas/layer_stack/layer_stack_engine_screen.dart',
      ]),
    );
  });
}
