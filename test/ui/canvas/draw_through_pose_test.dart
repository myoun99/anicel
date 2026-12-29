import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/ui/canvas/draw_through_transform.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/services/layer_pose_paint.dart';
import '../../helpers/blank_cel.dart';
import '../../helpers/placement_reading.dart';

/// The draw-through wrap (R3 ⑩): wrapping the interactive view in
/// `DrawThroughTransform(placementViewportWrapMatrix(...))` shows the active
/// layer POSED while pointer input inverse-maps through the same matrix, so
/// strokes land in ORIGINAL artwork coordinates.
///
/// ⚠️The wrap alone, held by this file: that the canvas and the sheets wrap
/// their views in it is asked of them
/// (`a_row_moved_far_takes_the_pen_at_every_zoom_test`,
/// `a_picture_takes_the_pen_into_its_blocks_cel_test`). ↩️Asked here alone,
/// it was green on 2026-12-22 with no view of the app's wrapped.
const _anchorKey = ValueKey<String>('draw-through-anchor');
const _canvasSize = CanvasSize(width: 8, height: 8);

/// The view over [canvas] (the 8 × 8 one unless said), in a box of the
/// canvas's own size unless [box] says how much of it the screen shows.
Future<void> _pumpPosedView(
  WidgetTester tester, {
  required TransformPose pose,
  required ValueChanged<List<BrushDab>> onResult,
  CanvasSize canvas = _canvasSize,
  Size? box,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          // The UNTRANSFORMED anchor box marks the artwork origin on
          // screen; the Transform inside poses the interactive view the
          // same way BrushCanvasPanel wraps it.
          child: SizedBox(
            key: _anchorKey,
            width: box?.width ?? canvas.width.toDouble(),
            height: box?.height ?? canvas.height.toDouble(),
            child: DrawThroughTransform(
              transform: placementViewportWrapMatrix(
                placedBy(pose, canvas),
                CanvasViewport(),
              ),
              child: InteractiveBrushEditCanvasView(
                celNow: blankCel(canvas, tileSize: 128),
                layerId: const LayerId('layer-a'),
                pictureId: const PictureId.first(FrameId('frame-a')),
                inputSettings: BrushEditCanvasInputSettings.new,
                onSourceStrokeCommitted: (strokeData) =>
                    onResult(strokeData.sourceDabs),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _tapAtScreen(WidgetTester tester, Offset screenPoint) async {
  final origin = tester.getTopLeft(find.byKey(_anchorKey));
  final gesture = await tester.startGesture(origin + screenPoint, pointer: 1);
  await tester.pump();
  await gesture.up();
  await tester.pump();
}

void main() {
  group('draw-through through a posed interactive view', () {
    testWidgets('a translated pose inverse-maps taps to original artwork '
        'coordinates', (tester) async {
      final results = <List<BrushDab>>[];
      // Canvas center (4,4) moves to (6,5): everything shifts +2,+1.
      await _pumpPosedView(
        tester,
        pose: TransformPose(center: CanvasPoint(x: 6, y: 5)),
        onResult: results.add,
      );

      await _tapAtScreen(tester, const Offset(5, 4));

      expect(results, hasLength(1));
      final dab = results.single.single;
      expect(dab.center.x, closeTo(3, 0.01));
      expect(dab.center.y, closeTo(3, 0.01));
    });

    testWidgets('a zoomed + rotated pose still round-trips exactly '
        '(drawing on what you see lands where the composite shows it)', (
      tester,
    ) async {
      final results = <List<BrushDab>>[];
      // 90° clockwise about the canvas center at zoom 1: artwork (2,2)
      // shows at (6,2).
      await _pumpPosedView(
        tester,
        pose: TransformPose(
          center: CanvasPoint(x: 4, y: 4),
          rotationDegrees: 90,
        ),
        onResult: results.add,
      );

      await _tapAtScreen(tester, const Offset(6, 2));

      expect(results, hasLength(1));
      final dab = results.single.single;
      expect(dab.center.x, closeTo(2, 0.01));
      expect(dab.center.y, closeTo(2, 0.01));
    });

    // 🗣️F-737 (유저 2026-12-20): 「변형fx로 이동함 … 25%에서는 선
    // 그려지는데 50%에서는 안그려짐」. The screen shows the left half of a
    // 16 × 16 canvas, and the row is moved 8 to the left: what shows at
    // (4, 4) is its pixel (12, 4), whose own place is off the screen. A
    // `Transform` asked the view there, outside its box, and the pen drew
    // nothing — further out the closer the zoom.
    testWidgets('🚨a row moved so that its own place is off the screen takes '
        'the pen where its picture shows', (tester) async {
      final results = <List<BrushDab>>[];
      await _pumpPosedView(
        tester,
        canvas: const CanvasSize(width: 16, height: 16),
        box: const Size(8, 8),
        pose: TransformPose(center: CanvasPoint(x: 0, y: 8)),
        onResult: results.add,
      );

      await _tapAtScreen(tester, const Offset(4, 4));

      expect(results, hasLength(1));
      final dab = results.single.single;
      expect(dab.center.x, closeTo(12, 0.01));
      expect(dab.center.y, closeTo(4, 0.01));
    });

    testWidgets('a press past the box that holds the wrap is not the row\'s, '
        'wherever the row lies', (tester) async {
      final results = <List<BrushDab>>[];
      await _pumpPosedView(
        tester,
        pose: TransformPose(center: CanvasPoint(x: 9, y: 4)),
        onResult: results.add,
      );

      // Its picture's own pixel (4, 4) would show there.
      await _tapAtScreen(tester, const Offset(9, 4));

      expect(results, isEmpty);
    });

    // 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y(마이너스 =
    // 반전)」. A flip is the minus of one scale, and keyed from 100 to −100
    // the frame halfway is a scale of zero.
    testWidgets('a row FLIPPED across and stretched takes the pen where the '
        'picture shows it', (tester) async {
      final results = <List<BrushDab>>[];
      // Mirrored across and twice as wide about the centre (4,4): artwork
      // x shows at 4 − 2·(x − 4), so artwork (3.5, 2) shows at (5, 2).
      await _pumpPosedView(
        tester,
        pose: TransformPose(center: CanvasPoint(x: 4, y: 4), scaleX: -2),
        onResult: results.add,
      );

      await _tapAtScreen(tester, const Offset(5, 2));

      expect(results, hasLength(1));
      final dab = results.single.single;
      expect(dab.center.x, closeTo(3.5, 0.01));
      expect(dab.center.y, closeTo(2, 0.01));
    });

    testWidgets('a row scaled to NOTHING on an axis takes no pen: there is no '
        'artwork under a tap, wherever it lands', (tester) async {
      final results = <List<BrushDab>>[];
      await _pumpPosedView(
        tester,
        pose: TransformPose(center: CanvasPoint(x: 4, y: 4), scaleX: 0),
        onResult: results.add,
      );

      for (final at in const [Offset(4, 4), Offset(1, 6), Offset(7, 2)]) {
        await _tapAtScreen(tester, at);
      }

      expect(results, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
