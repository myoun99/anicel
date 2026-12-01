import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️Card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-on-the-main-pc Ⓑ
/// (검증/서피스 12-01 04:52, ba15aaf29 · OP_v38's copy): twenty frame steps
/// through an O.L made six of the engine's surfaces and freed six — two
/// screens of three — with the project timeline laid out.
///
/// THE PROJECT TIMELINE'S SCREEN STANDS AS ITS HEAD WALKS: through an O.L
/// and across the cut it hands the head to, it opens no screen and lets
/// none go. 🔬The two the steps opened were the editing canvas's O.L
/// partner's (공통 12-01, the app walked the same way: two screens at the
/// canvas's size, at the step into the O.L and the one into the next cut;
/// the timeline's grid opened none) — the canvas's to keep, not this.
void main() {
  opensTheEnginesScreens();

  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      Layer(
        id: LayerId('cel-$id'),
        name: 'A',
        frames: [Frame(id: FrameId('f-$id'), duration: 1, strokes: const [])],
        timeline: {0: TimelineExposure.drawing(FrameId('f-$id'), length: 24)},
      ),
      Layer(
        id: LayerId('sb-$id'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: [
          for (final panel in ['p1', 'p2'])
            Frame(id: FrameId('$panel-$id'), duration: 1, strokes: const []),
        ],
        timeline: {
          0: TimelineExposure.drawing(FrameId('p1-$id'), length: 12),
          12: TimelineExposure.drawing(FrameId('p2-$id'), length: 12),
        },
      ),
    ],
  );

  testWidgets('its head walked through an O.L a frame at a time, into the '
      'next cut, the project timeline opens no screen and lets none go', (
    tester,
  ) async {
    final opened = <(int, int)>[];
    final open = debugOpenEngineScreen;
    debugOpenEngineScreen = (engine, width, height) {
      opened.add((width, height));
      return open(engine, width, height);
    };
    addTearDown(() => debugOpenEngineScreen = open);
    // Cuts a [0, 24) and b [24, 48), joined by an O.L over [18, 30).
    final session = await pumpStoryboardHost(
      tester,
      Project(
        id: const ProjectId('ol-project'),
        name: 'O.L',
        createdAt: DateTime.utc(2026, 12, 1),
        tracks: [
          Track(
            id: const TrackId('ol-track'),
            name: 'Video',
            cuts: [cut('a'), cut('b')],
          ),
        ],
      ),
    );
    session.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    session.selectGlobalFrame(14);
    await lendBothClocks(tester, rounds: 20);
    await tester.pumpAndSettle();
    expect(opened, hasLength(1), reason: '⛔premise: the grid\'s screen');
    expect(session.activeCutId, const CutId('a'), reason: '⛔premise');
    final held = ScreenTexture.liveBytes;

    for (var frame = 15; frame <= 34; frame += 1) {
      session.selectGlobalFrame(frame);
      await tester.pump();
      await tester.pump();
    }
    await lendBothClocks(tester, rounds: 5);

    expect(
      session.activeCutId,
      const CutId('b'),
      reason: 'LIVENESS: the head stands in the next cut',
    );
    expect(opened, hasLength(1), reason: 'no screen opened');
    expect(ScreenTexture.liveBytes, held, reason: 'none let go');
  });
}
