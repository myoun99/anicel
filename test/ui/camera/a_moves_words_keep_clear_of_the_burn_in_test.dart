import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/convex_clip.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_work_marks.dart' show cameraBetweenArgb;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/services/camera_path.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show placedCorners;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/camera/camera_path_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/se_name_tag_paint.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;

import '../../helpers/camera_path_drawn.dart';
import '../../helpers/words_written.dart';

/// The burn-in is written over the picture the camera shows (I-234), at the
/// top right the user chose for it (I-234-Q1), and the words of a camera's
/// moves over the top left corner's trail (I-232, 유저 2026-12-25): the words
/// keep clear of it wherever the camera takes it, so they stand in one place
/// while the film plays.
///
/// 🗣️검증/메인PC (2026-12-24, card I-232): 「번인을 켜면 말이 번인 덩이에
/// 가려 앞 몇 글자만 읽힙니다」.
void main() {
  void reset() =>
      CameraPathSettings.settings.value = const CameraPathSettings();
  setUp(reset);
  tearDown(reset);

  const last = 6;

  /// A cut whose camera starts from where it stands at frame 0, and is at
  /// each of [keys] by its frame: so far [by] from there, closed in to
  /// `scale`.
  EditorSessionManager keyed(Map<int, ({Offset by, double scale})> keys) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final camera = s.camera;
    s.selectFrameIndex(0);
    final start = camera.cameraPoseAtCurrentFrame;
    camera.setCameraKeyframeAtCurrentFrame(start);
    for (final MapEntry(key: frame, value: (:by, :scale)) in keys.entries) {
      s.selectFrameIndex(frame);
      camera.setCameraKeyframeAtCurrentFrame(
        start.copyWith(
          center: CanvasPoint(
            x: start.center.x + by.dx,
            y: start.center.y + by.dy,
          ),
          scale: scale,
        ),
      );
    }
    s.selectFrameIndex(0);
    return s;
  }

  /// A cut whose camera goes [by] from frame 0 to frame [last], closing in
  /// to [scale].
  EditorSessionManager moving(Offset by, {double scale = 1}) =>
      keyed({last: (by: by, scale: scale)});

  void press(EditorSessionManager s) => s.laneVerbs.toggleLaneGroupEnabled(
    trackTransformLaneCarrierId(s.activeTrack.id),
    seNameTagGroupLaneId,
    description: 'Toggle effect',
  );

  /// The corners of the burn-in the picture of frame [frame] has, on the
  /// canvas.
  List<Offset> burnInAt(EditorSessionManager s, int frame) {
    final cut = s.requireActiveCut;
    final tag = s.seEntries.seNameTagsForCutFrame(cut, frame).single;
    return [
      for (final corner in placedCorners(
        tag.placement,
        seNameTagBoxBounds(tag, canvasSize: cut.canvasSize),
      ))
        Offset(corner.x, corner.y),
    ];
  }

  Future<void> show(WidgetTester tester, EditorSessionManager s) async {
    tester.view.physicalSize = const Size(2800, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
            session: s,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// What is written [text] over the canvas, on the screen.
  List<SheetWords> written(WidgetTester tester, String text) => [
    for (final mark in cameraPathDrawn(tester).marks)
      if (mark is SheetWords && mark.text == text) mark,
  ];

  /// [corners] of the canvas, on the screen.
  List<Offset> onTheScreen(WidgetTester tester, Iterable<Offset> corners) {
    final viewport = tester
        .widget<CameraPathOverlay>(find.byType(CameraPathOverlay))
        .viewport;
    return [
      for (final corner in corners)
        viewport.canvasToViewportOffset(CanvasPoint(x: corner.dx, y: corner.dy)),
    ];
  }

  /// Whether the burn-in of the picture of frame [frame] lies over [words].
  bool isHiddenAt(
    WidgetTester tester,
    EditorSessionManager s,
    SheetWords words,
    int frame,
  ) => convexIntersection(
    moveWordsWritten(words),
    onTheScreen(tester, burnInAt(s, frame)),
  ).isNotEmpty;

  test('where the burn-in stands in the shot, the camera carries it through '
      'every frame of the cut', () {
    final s = moving(const Offset(300, 120), scale: 0.5);
    expect(s.seEntries.burnInOnTheShotOf(s.requireActiveCut), isEmpty);
    press(s);
    final shares = s.seEntries.burnInOnTheShotOf(s.requireActiveCut);
    expect(shares, hasLength(4));
    final path = CameraPath.of(
      s.requireActiveCut,
      s.camera.cameraFrameSize,
    )!;
    for (var frame = 0; frame <= last; frame += 1) {
      final [topLeft, topRight, _, bottomLeft] = path.frameAt(frame);
      final burnt = burnInAt(s, frame);
      for (final (index, share) in shares.indexed) {
        final carried =
            topLeft +
            (topRight - topLeft) * share.dx +
            (bottomLeft - topLeft) * share.dy;
        expect(
          (carried - burnt[index]).distance,
          lessThan(1),
          reason: 'corner $index at frame $frame',
        );
      }
    }
  });

  testWidgets('🎯the words of a move stand clear of the burn-in at every '
      'frame, and go back where they stood once it is off', (tester) async {
    // Far to the right: the middle of the top left corner's trail is where
    // the burn-in was as the camera set out.
    final s = moving(const Offset(3200, 120));
    await show(tester, s);
    SheetWords words() => written(tester, 'PAN').single;

    final alone = words();
    expect(alone.argb, cameraBetweenArgb);
    press(s);
    await tester.pump();
    expect(
      [
        for (var frame = 0; frame <= last; frame += 1)
          if (isHiddenAt(tester, s, words(), frame)) frame,
      ],
      isEmpty,
    );
    expect(words(), isNot(alone), reason: '⛔premise: it was in their way');

    press(s);
    await tester.pump();
    expect(words(), alone);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('the words stand where they are however near the canvas is '
      'looked at', (tester) async {
    final s = keyed({
      last: (by: const Offset(-960, -540) * 0.5, scale: 0.5),
    });
    press(s);
    await show(tester, s);
    final shown = tester.widget<CameraPathOverlay>(
      find.byType(CameraPathOverlay),
    );

    /// The middle of the words at [zoom], on the canvas.
    Offset at(double zoom) {
      final viewport = CanvasViewport(zoom: zoom);
      final words = [
        for (final mark in CameraPathOverlay(
          path: shown.path,
          playhead: shown.playhead,
          settings: shown.settings,
          viewport: viewport,
          standing: shown.standing,
          glossary: shown.glossary,
          printedAt: shown.printedAt,
          worn: shown.worn,
        ).marks)
          if (mark is SheetWords && mark.text == 'T.U') mark,
      ].single;
      final box = moveWordsWritten(words);
      return (box[0] + box[2]) / 2 / zoom;
    }

    for (final zoom in [0.05, 0.2, 0.5, 2.0, 8.0]) {
      expect((at(zoom) - at(1)).distance, lessThan(1e-6), reason: '$zoom');
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  // 🔬검증/서피스 (2026-12-26): the second T.U stood over the picture's top
  // edge, in no picture exported.
  testWidgets('🎯where the burn-in sweeps the whole of a move\'s trail — a zoom '
      'into the top left corner — some frame has its words to be read '
      'still', (tester) async {
    const far = 20;
    final s = keyed({
      9: (by: const Offset(-960, -540) * 0.24, scale: 0.76),
      far: (by: const Offset(-960, -540) * 0.465, scale: 0.535),
    });
    await show(tester, s);
    press(s);
    await tester.pump();
    final words = written(tester, 'T.U');
    expect(words, hasLength(2));
    final path = CameraPath.of(
      s.requireActiveCut,
      s.camera.cameraFrameSize,
    )!;
    for (final (index, written) in words.indexed) {
      expect(
        [
          for (var frame = 0; frame <= far; frame += 1)
            if (!isHiddenAt(tester, s, written, frame) &&
                moveWordsWritten(written).every(
                  (corner) => convexContains(
                    onTheScreen(tester, path.frameAt(frame)),
                    corner,
                  ),
                ))
              frame,
        ],
        isNotEmpty,
        reason: 'move $index',
      );
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });
}
