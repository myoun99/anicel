import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/viewport_point.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';

import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/surface_rgba_in_place.dart';

/// 🚨A ROW ITS TRANSFORM MOVED FAR TAKES THE PEN WHERE ITS PICTURE SHOWS, AT
/// EVERY ZOOM — asked of the APP, not of the wrap (F-737, 유저 2026-12-20:
/// 「변형fx로 이동함 … 25%에서는 선 그려지는데 50%에서는 안그려짐」).
///
/// ↩️The wrap that takes it so (`DrawThroughTransform`) landed on 2026-12-22
/// with a test that mounted the wrap and nothing that mounted the canvas:
/// the canvas went on wrapping its view in a `Transform`, the test was
/// green, and the release drew as it had (검증/서피스, the same day).
void main() {
  const layerId = LayerId('mf-row');
  const frameId = FrameId('mf-cel');
  const key = BrushFrameKey(
    projectId: ProjectId('mf-project'),
    trackId: TrackId('mf-track'),
    cutId: CutId('mf-cut'),
    layerId: layerId,
    pictureId: PictureId.first(frameId),
  );

  /// How far the row lies from where it is drawn: what shows in the middle
  /// of the canvas is a pixel of its picture 1000 to the right, whose own
  /// place leaves a window 1600 wide past some 80%.
  const moved = Offset(-1000, 0);

  final project = Project(
    id: key.projectId,
    name: 'Moved far',
    createdAt: DateTime.utc(2026),
    tracks: [
      Track(
        id: key.trackId,
        name: 'Video Track',
        cuts: [
          Cut(
            id: key.cutId,
            name: 'mf-cut',
            duration: defaultCutDuration,
            canvasSize: defaultCutCanvasSize,
            layers: [
              Layer(
                id: layerId,
                name: 'A',
                frames: [Frame(id: frameId, name: 'A', duration: 1)],
                timeline: const {
                  0: TimelineExposure.drawing(frameId, length: 1),
                },
                transformTrack: TransformTrack(
                  keyframes: {
                    0: TransformPose(
                      center: CanvasPoint(
                        x: defaultCutCanvasSize.width / 2 + moved.dx,
                        y: defaultCutCanvasSize.height / 2 + moved.dy,
                      ),
                    ),
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  Future<void> pumpFrames(WidgetTester tester) async {
    for (var frame = 0; frame < 6; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// The app on [project], seen at [percent].
  Future<void> openAt(WidgetTester tester, int percent) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: project)),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      inMainCanvas(
        find.byKey(const ValueKey<String>('canvas-viewport-zoom-label-edit')),
      ),
    );
    await tester.pumpAndSettle();
    await openThePadsKeyboard(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('canvas-viewport-zoom-label-input')),
      '$percent',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// The pixel of the canvas the window shows at [global], by the view's own
  /// viewport and the box that holds the wrapped view.
  CanvasPoint canvasAt(WidgetTester tester, Offset global) {
    final view = tester.widget<InteractiveBrushEditCanvasView>(
      mainCanvasView(),
    );
    final holds = find
        .ancestor(of: mainCanvasView(), matching: find.byType(Opacity))
        .first;
    final at = global - tester.getTopLeft(holds);
    return view.viewport.viewportToCanvas(ViewportPoint(x: at.dx, y: at.dy));
  }

  Future<void> stroke(WidgetTester tester, Offset from) async {
    final pen = await tester.startGesture(from, kind: PointerDeviceKind.stylus);
    await tester.pump();
    await pen.moveBy(const Offset(24, 0));
    await tester.pump();
    await pen.up();
    await pumpFrames(tester);
  }

  for (final percent in [25, 50, 100, 200]) {
    testWidgets('🎯at $percent% a stroke lands on the pixel its picture '
        'shows under the pen', (tester) async {
      await openAt(tester, percent);
      final session = sessionOf(tester);
      final undoes = session.historyManager.undoCount;
      final pen = visibleCanvasPoint(tester);
      final seen = canvasAt(tester, pen);
      final ofItsPicture = (
        x: (seen.x - moved.dx).floor(),
        y: (seen.y - moved.dy).floor(),
      );
      expect(
        ofItsPicture.x,
        inExclusiveRange(0, defaultCutCanvasSize.width),
        reason: '⛔premise: on its canvas',
      );

      await stroke(tester, pen);

      expect(session.historyManager.undoCount, undoes + 1);
      final cel = session.pixelEditing.coordinator!.currentSurfaceOf(key);
      expect(
        surfaceRgbaInPlace(cel, ofItsPicture.x, ofItsPicture.y) ?? 0,
        isNot(0),
        reason: 'ink where the picture showed under the pen',
      );
    });
  }

  testWidgets('a press on a panel lying over the canvas is the panel\'s, '
      'wherever the row lies', (tester) async {
    await openAt(tester, 200);
    final session = sessionOf(tester);
    final undoes = session.historyManager.undoCount;
    final canvas = tester.renderObject(mainCanvasView());
    final timeline = tester.getCenter(find.byType(TimelinePanel));

    expect(
      tester
          .hitTestOnBinding(timeline)
          .path
          .any((entry) => entry.target == canvas),
      isFalse,
    );
    expect(
      tester
          .hitTestOnBinding(visibleCanvasPoint(tester))
          .path
          .any((entry) => entry.target == canvas),
      isTrue,
      reason: '⛔control: on the canvas it is the view\'s',
    );
    expect(session.historyManager.undoCount, undoes);
  });
}
