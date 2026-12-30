import 'dart:async';
import 'dart:ui' as ui;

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
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/tab_rail_wiring.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../storyboard_cut_block_probe.dart';

/// Card a-panel-behind-a-dragged-edge-shows-no-picture-till-let-go
/// (2026-12-28): the end of a panel dragged on the storyboard, the panels
/// behind it on the same cut stood empty till the hand was up — no picture is
/// made while it is down (`PanelPictures.giveWay`), and each step put them on
/// another frame.
void main() {
  const cutId = CutId('cut');

  Project film() => Project(
    id: const ProjectId('film'),
    name: 'Film',
    createdAt: DateTime.utc(2026, 12, 28),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'V1',
        cuts: [
          Cut(
            id: cutId,
            name: '1',
            duration: 36,
            canvasSize: const CanvasSize(width: 640, height: 360),
            layers: [
              Layer(
                id: const LayerId('conte'),
                name: 'Conte',
                kind: LayerKind.storyboard,
                frames: [
                  for (final id in ['a', 'b', 'c'])
                    Frame(id: FrameId(id), duration: 12),
                ],
                timeline: {
                  for (final (nth, id) in ['a', 'b', 'c'].indexed)
                    12 * nth: TimelineExposure.drawing(FrameId(id), length: 12),
                },
              ),
            ],
          ),
        ],
      ),
    ],
  );

  testWidgets('every panel keeps its picture at every step of the drag, and '
      'takes its new one once the hand is up', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = EditorSessionManager(initialProject: film());
    addTearDown(session.dispose);

    // A picture of each frame, and none while the hand is down.
    Completer<void>? hand;
    final store = StoryboardCutThumbnailStore(
      originalSize: () => const ui.Size(640, 360),
      render: (_, _, _, _) async {
        await hand?.future;
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawPaint(Paint());
        final picture = recorder.endRecording();
        final image = picture.toImageSync(16, 9);
        picture.dispose();
        return image;
      },
    );
    addTearDown(store.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: session,
            builder: (context, _) => StoryboardTabHost(
              session: session,
              rail: TabRailWiring.of(session),
              pixelsPerFrame: 12,
              onPixelsPerFrameChanged: (_) {},
              rulerView: FrameRulerView.frames,
              onRulerViewChanged: (_) {},
              thumbnails: store.thumbnails,
            ),
          ),
        ),
      ),
    );
    // A landing repaints, and the repaint asks for the next: at rest once a
    // few frames in a row ask for none.
    Future<void> settle() async {
      for (var still = 0; still < 4; still += 1) {
        await tester.pump(const Duration(milliseconds: 50));
        if (store.pending) {
          still = 0;
        }
      }
    }

    List<ui.Image?> shown() => requireCutBlock(tester, cutId.value).thumbnails;
    await settle();
    final before = shown();
    expect(before, hasLength(3));
    expect(before, everyElement(isNotNull), reason: '⛔premise');
    expect(before.toSet(), hasLength(3), reason: '⛔premise');

    hand = Completer<void>();
    expect(
      session.edgeDrag.beginStoryboardCommaDrag(
        cutId: cutId,
        blockStartIndex: 0,
      ),
      isTrue,
    );
    // Twelve steps on, the second panel stands where the third did.
    for (var step = 1; step <= 14; step += 1) {
      session.edgeDrag.updateCutEdgeDrag(step);
      await tester.pump();
      final block = requireCutBlock(tester, cutId.value);
      expect(block.cells[1].startIndex, 12 + step, reason: '⛔premise');
      for (var panel = 0; panel < 3; panel += 1) {
        expect(
          block.thumbnails[panel],
          same(before[panel]),
          reason: 'panel $panel at step $step',
        );
      }
    }
    session.edgeDrag.endCutEdgeDrag();
    hand.complete();
    await settle();

    final after = shown();
    expect(after, everyElement(isNotNull));
    expect(after[1], isNot(same(before[1])));
    expect(after[2], isNot(same(before[2])));
  });
}
