import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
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
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';

/// ⛔THE CANVAS AWAY WITH ITS TAB HOLDS NO SCREEN — not even the one
/// picture it showed as it went. 🗣️유저 2026-12-01 (card a-dark-grey-frame-
/// shows-for-a-moment-on-coming-back-to-a-tab): Q1 had it keep that picture
/// and stand on it as it came back; Q3 took that out the same day —
/// 「뺀다 — 떠나면 전처럼 다 놓는다」. The dark grey frame it comes back on
/// (🔬검증/서피스 12-01: 80–110 ms) is the cost the user took
/// ([PicturesLeftUp]'s ⛔).
///
/// The canvas is taken down as a tab does it: its session's content gone
/// from the tree while another tab's shows.
void main() {
  opensTheEnginesScreens();

  final cut = Cut(
    id: const CutId('a'),
    name: 'a',
    duration: 24,
    canvasSize: const CanvasSize(width: 320, height: 180),
    layers: [
      Layer(
        id: const LayerId('row'),
        name: 'A',
        frames: [
          Frame(id: const FrameId('cel'), duration: 1, strokes: const []),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('cel'), length: 24),
        },
      ),
    ],
  );

  /// The textures screens were laid with since the test began — through
  /// the one seam every screen is laid by ([debugLayerOfScreen]).
  final laid = <int>{};
  final layerOfScreen = debugLayerOfScreen;
  setUp(() {
    laid.clear();
    debugLayerOfScreen =
        ({required rect, required textureId, required filterQuality}) {
          laid.add(textureId);
          return layerOfScreen(
            rect: rect,
            textureId: textureId,
            filterQuality: filterQuality,
          );
        };
  });
  tearDown(() => debugLayerOfScreen = layerOfScreen);

  testWidgets('⛔the canvas taken down with its tab holds no screen while '
      'another tab shows — every byte of its screens let go (유저 12-01 '
      'Q3)', (tester) async {
    final before = ScreenTexture.liveBytes;
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(id: const TrackId('t'), name: 'T', cuts: [cut]),
        ],
      ),
    );
    addTearDown(session.dispose);
    final on = ValueNotifier<EditorSessionManager?>(session);
    addTearDown(on.dispose);
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<EditorSessionManager?>(
            valueListenable: on,
            builder: (context, shown, _) => shown == null
                ? const SizedBox.expand()
                : EditorCanvasArea(
                    key: GlobalObjectKey(shown),
                    session: shown,
                    brushToolState: brushTool,
                    cameraViewEnabled: cameraView,
                    cameraDimOpacity: cameraDim,
                  ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      await settleAsync(tester, () => laid.isNotEmpty),
      isTrue,
      reason: 'LIVENESS: the canvas\'s frame is up on its screen',
    );
    expect(
      ScreenTexture.liveBytes,
      greaterThan(before),
      reason: '⛔premise: its screen is open',
    );

    on.value = null;
    for (var frame = 0; frame < 3; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      find.byType(EditorCanvasArea),
      findsNothing,
      reason: '⛔premise: another tab shows',
    );
    expect(ScreenTexture.liveBytes, before);
  });
}
