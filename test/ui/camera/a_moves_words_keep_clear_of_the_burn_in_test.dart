import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/convex_clip.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/camera_work_marks.dart' show cameraBetweenArgb;
import 'package:anicel/src/models/canvas_point.dart';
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

/// The burn-in is written over the picture the camera shows (I-234), at the
/// top right the user chose for it (I-234-Q1), and the words of a camera's
/// moves over its trails (I-232-Q1): the words keep clear of it wherever
/// the camera takes it, so they stand in one place while the film plays.
///
/// 🗣️검증/메인PC (2026-12-24, card I-232): 「번인을 켜면 말이 번인 덩이에
/// 가려 앞 몇 글자만 읽힙니다」.
void main() {
  void reset() =>
      CameraPathSettings.settings.value = const CameraPathSettings();
  setUp(reset);
  tearDown(reset);

  const last = 6;

  /// A cut whose camera goes [by] from frame 0 to frame [last], closing in
  /// to [scale].
  EditorSessionManager moving(Offset by, {double scale = 1}) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final camera = s.camera;
    s.selectFrameIndex(0);
    final start = camera.cameraPoseAtCurrentFrame;
    camera.setCameraKeyframeAtCurrentFrame(start);
    s.selectFrameIndex(last);
    camera.setCameraKeyframeAtCurrentFrame(
      start.copyWith(
        center: CanvasPoint(
          x: start.center.x + by.dx,
          y: start.center.y + by.dy,
        ),
        scale: scale,
      ),
    );
    s.selectFrameIndex(0);
    return s;
  }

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
    tester.view.physicalSize = const Size(2800, 1900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(true);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    // Down and to the left: the picture's top right corner draws the trail
    // the words stand over, and the burn-in in it goes along under them.
    final s = moving(const Offset(-600, 200));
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

    /// What is written of the move, on the screen.
    SheetWords words() => cameraPathDrawn(tester).marks
        .whereType<SheetWords>()
        .where((mark) => mark.text.contains('→'))
        .single;
    List<Offset> writtenBy(SheetWords words) {
      final right = Offset.fromDirection(words.turn);
      final down = Offset(-right.dy, right.dx) * words.slot.height;
      final from =
          words.slot.topLeft + right * (words.slot.width / 6);
      final to = from + right * (words.slot.width * 2 / 3);
      return [from, to, to + down, from + down];
    }

    /// The frames whose burn-in lies over the words.
    List<int> coveredAt() {
      final viewport = tester
          .widget<CameraPathOverlay>(find.byType(CameraPathOverlay))
          .viewport;
      return [
        for (var frame = 0; frame <= last; frame += 1)
          if (convexIntersection(writtenBy(words()), [
            for (final corner in burnInAt(s, frame))
              viewport.canvasToViewportOffset(
                CanvasPoint(x: corner.dx, y: corner.dy),
              ),
          ]).isNotEmpty)
            frame,
      ];
    }

    final alone = words();
    expect(alone.argb, cameraBetweenArgb);
    press(s);
    await tester.pump();
    expect(coveredAt(), isEmpty);
    expect(words(), isNot(alone), reason: '⛔premise: it was in their way');

    press(s);
    await tester.pump();
    expect(words(), alone);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });
}
