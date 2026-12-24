import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show placedCorners;
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/se_name_tag_paint.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId, seNameTagSizeLaneId;

import '../../helpers/camera_path_drawn.dart';

/// 🗣️I-234-Q1 (유저 2026-12-22, 「오른쪽 위 한 덩이」 — carried whole, as an
/// S row's name tag is): standing on the V row's burn-in, the canvas wears
/// the box an S row's tag wears — over the picture of whatever row is the
/// active one, the camera's too.
void main() {
  /// The default project stood in its second cut, its burn-in on.
  EditorSessionManager burning() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.cutVerbs.createCut();
    s.selectFrameIndex(2);
    s.laneVerbs.toggleLaneGroupEnabled(
      trackTransformLaneCarrierId(s.activeTrack.id),
      seNameTagGroupLaneId,
      description: 'Toggle effect',
    );
    return s;
  }

  void standOn(EditorSessionManager s, String laneId) => s.standOnRow(
    LaneRowAddress(trackTransformLaneCarrierId(s.activeTrack.id), laneId),
    panel: WorkingPanel.storyboard,
  );

  Future<void> pumpArea(WidgetTester tester, EditorSessionManager s) async {
    // The canvas's top right corner, where the letters stand, in view.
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

  /// The warmer's debounced timers cannot be cancelled by a dispose.
  Future<void> drain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  }

  List<CanvasPoint> cornersOfTheTag(EditorSessionManager s) {
    final cut = s.requireActiveCut;
    final tag = s.seEntries.seNameTagsForCutFrame(cut, 2).last;
    return placedCorners(
      tag.placement,
      seNameTagBoxBounds(tag, canvasSize: cut.canvasSize),
    );
  }

  void expectFramed(WidgetTester tester, EditorSessionManager s, String why) {
    final corners = tester
        .widget<RowTransformBox>(find.byType(RowTransformBox))
        .corners;
    final framed = cornersOfTheTag(s);
    for (var i = 0; i < 4; i += 1) {
      expect(corners[i].x, closeTo(framed[i].x, 1e-6), reason: '$why ($i)');
      expect(corners[i].y, closeTo(framed[i].y, 1e-6), reason: '$why ($i)');
    }
  }

  testWidgets('🎯the box frames the letters, and a drag inside it carries '
      'them — a key on the track\'s frame', (tester) async {
    final s = burning();
    await pumpArea(tester, s);
    standOn(s, seNameTagGroupLaneId);
    await tester.pump();
    expectFramed(tester, s, 'at rest');

    final before = cornersOfTheTag(s);
    final box = tester.widget<RowTransformBox>(find.byType(RowTransformBox));
    final origin = tester.getTopLeft(find.byType(RowTransformBox));
    final middle = Offset.lerp(
      box.viewport.canvasToViewportOffset(before[0]),
      box.viewport.canvasToViewportOffset(before[2]),
      0.5,
    )!;
    final gesture = await tester.startGesture(
      origin + middle,
      kind: PointerDeviceKind.mouse,
    );
    for (var step = 1; step <= 4; step += 1) {
      await gesture.moveTo(origin + middle + Offset(-20.0 * step, 10.0 * step));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final global = s.activeCutGlobalStartFrame + 2;
    expect(global, greaterThan(2), reason: '⛔premise: the second cut');
    final pose = s.activeTrack.burnIn.pose;
    expect(pose.position.keys.keys, [global]);
    final after = cornersOfTheTag(s);
    expect(after[0].x, lessThan(before[0].x));
    expect(after[0].y, greaterThan(before[0].y));
    expectFramed(tester, s, 'where it was let go');
    await drain(tester);
  });

  // 🐛card a-burn-ins-path-counts-its-keys-from-the-cut (검증 2026-12-24): a
  // key on the film's ninth frame was called 「-256f」 in a cut further on.
  testWidgets('its path\'s keys are called by the film\'s frames, as the '
      'ruler over its row counts them', (tester) async {
    final s = burning();
    final start = s.activeCutGlobalStartFrame;
    expect(start, greaterThan(8), reason: '⛔premise');
    s.effectsAndFx.updateTrackBurnIn(
      s.activeTrack.id,
      (burnIn) => burnIn.copyWith(
        pose: burnIn.pose.copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(8, CanvasPoint(x: 0, y: 0))
              .withKey(start + 4, CanvasPoint(x: -90, y: 40)),
        ),
      ),
      description: 'Key',
    );
    await pumpArea(tester, s);
    standOn(s, 'position');
    await tester.pump();
    expect(
      [
        for (final mark in cameraPathDrawn(tester).marks)
          if (mark is SheetWords) mark.text,
      ],
      containsAll(['9f', '${start + 5}f']),
    );
    await drain(tester);
  });

  testWidgets('it stands while the camera row is the active one, on a lane '
      'that says a place alone, and not while the burn-in is off', (
    tester,
  ) async {
    final s = burning();
    s.selectLayer(
      s.requireActiveCut.layers
          .firstWhere((layer) => layer.kind == LayerKind.camera)
          .id,
    );
    await pumpArea(tester, s);
    standOn(s, 'position');
    await tester.pump();
    expect(find.byType(RowTransformBox), findsOneWidget);
    expectFramed(tester, s, 'over the camera');

    standOn(s, seNameTagSizeLaneId);
    await tester.pump();
    expect(find.byType(RowTransformBox), findsNothing);

    standOn(s, 'position');
    s.laneVerbs.toggleLaneGroupEnabled(
      trackTransformLaneCarrierId(s.activeTrack.id),
      seNameTagGroupLaneId,
      description: 'Toggle effect',
    );
    await tester.pumpAndSettle();
    expect(find.byType(RowTransformBox), findsNothing);
    await drain(tester);
  });
}
