import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import '../../helpers/frame_census.dart';

/// 🔬A STEP IS NOT A PASS (card a-scrub-step-builds-the-whole-canvas, the
/// law F-657 set for the frame panels): a step of the frame moves the frame
/// and nothing else, so the canvas host is handed back as it was wherever
/// what it stands on at the new frame is what it stood on — and the
/// picture of the frame follows the step all the same. ↩️Every step built
/// the host and the panel under it again (81 widgets a step, 12-12).
void main() {
  const cutId = CutId('cut');
  const held = LayerId('held');
  const moving = LayerId('moving');

  /// A row of [cels] cels, each held for [hold] frames.
  Layer row(LayerId id, {required int cels, required int hold}) => Layer(
    id: id,
    name: id.value,
    frames: [
      for (var i = 0; i < cels; i += 1)
        Frame(id: FrameId('${id.value}$i'), duration: hold),
    ],
    timeline: {
      for (var i = 0; i < cels; i += 1)
        i * hold: TimelineExposure.drawing(
          FrameId('${id.value}$i'),
          length: hold,
        ),
    },
  );

  /// The app on a cut of a row held on fours, the one stood on, over a row
  /// that moves at every frame — the held row [walking] from one place at
  /// its first frame to another at its ninth.
  Future<EditorSessionManager> pumpApp(
    WidgetTester tester, {
    bool walking = false,
  }) async {
    final heldRow = row(held, cels: 3, hold: 4);
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: Project(
            id: const ProjectId('project'),
            name: 'P',
            createdAt: DateTime.utc(2026, 12, 12),
            tracks: [
              Track(
                id: const TrackId('track'),
                name: 'T',
                cuts: [
                  Cut(
                    id: cutId,
                    name: '1',
                    duration: 12,
                    canvasSize: const CanvasSize(width: 64, height: 36),
                    layers: [
                      createCameraLayer(cutId: cutId),
                      row(moving, cels: 12, hold: 1),
                      if (walking)
                        heldRow.copyWith(
                          transformTrack: TransformTrack(
                            keyframes: {
                              0: TransformPose(
                                center: CanvasPoint(x: 10, y: 10),
                              ),
                              8: TransformPose(
                                center: CanvasPoint(x: 50, y: 30),
                              ),
                            },
                          ),
                        )
                      else
                        heldRow,
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectLayer(held);
    await tester.pumpAndSettle();
    return session;
  }

  /// [session] stood on frame [from], then the frame [to] a scrub steps
  /// onto: what that step built.
  Future<List<Type>> step(
    WidgetTester tester,
    EditorSessionManager session, {
    required int from,
    required int to,
  }) async {
    session.frameScrub.scrubGlobalFrame(from);
    await tester.pumpAndSettle();
    expect(session.currentFrameIndex, from, reason: 'the premise');
    final frame = await frameCensus(
      tester,
      () => session.frameScrub.scrubGlobalFrame(to),
    );
    await tester.pumpAndSettle();
    return frame.rebuilt;
  }

  /// The frame the canvas's picture is of.
  int pictured(WidgetTester tester) =>
      tester.widget<FramePictureView>(find.byType(FramePictureView).first)
          .picture
          .frameIndex;

  testWidgets('🚨a step inside the hold of the row stood on builds neither '
      'the host nor its panel — and the picture is of the frame stepped '
      'onto', (tester) async {
    final session = await pumpApp(tester);

    final rebuilt = await step(tester, session, from: 1, to: 2);

    expect(rebuilt, isNot(contains(MainCanvasBrushHost)));
    expect(rebuilt, isNot(contains(BrushCanvasPanel)));
    expect(
      rebuilt,
      contains(FramePictureView),
      reason: 'the row that moves shows another cel: the picture follows',
    );
    expect(pictured(tester), 2);
  });

  // 🔬The main canvas, 2026-12-22: the frame the canvas was last TURNED to
  // was kept as a value, which a run does not write — stopped on the frame
  // it began on (a range played, its first), a step back to the frame stood
  // on before it was no news, and the picture the run ended on stayed under
  // the playhead.
  testWidgets('🚨after a run, a step back to the frame stood on before it '
      'shows that frame', (tester) async {
    final session = await pumpApp(tester);
    session.frameScrub.scrubGlobalFrame(1);
    await tester.pumpAndSettle();
    expect(pictured(tester), 1, reason: '⛔premise');

    final playback = session.playbackRig.playback;
    playback.play(scope: PlaybackScope.activeCut, startGlobalFrame: 2);
    await tester.pump();
    playback.stop();
    await tester.pumpAndSettle();
    expect(session.currentFrameIndex, 2, reason: '⛔premise');
    expect(pictured(tester), 2, reason: 'what the run ended on');

    session.frameScrub.scrubGlobalFrame(1);
    await tester.pumpAndSettle();

    expect(session.currentFrameIndex, 1);
    expect(pictured(tester), 1);
  });

  testWidgets('⛔a step onto another cel of the row stood on builds the host '
      'anew, standing on that cel', (tester) async {
    final session = await pumpApp(tester);

    final rebuilt = await step(tester, session, from: 3, to: 4);

    expect(rebuilt, contains(MainCanvasBrushHost));
    expect(
      tester
          .widget<MainCanvasBrushHost>(find.byType(MainCanvasBrushHost))
          .selection
          ?.pictureId.cel,
      const FrameId('held1'),
    );
    expect(pictured(tester), 4);
  });

  testWidgets('⛔a step that moves the row stood on, on the same cel, builds '
      'the host anew, standing where the row stands', (tester) async {
    final session = await pumpApp(tester, walking: true);
    MainCanvasBrushHost host() =>
        tester.widget<MainCanvasBrushHost>(find.byType(MainCanvasBrushHost));

    session.frameScrub.scrubGlobalFrame(1);
    await tester.pumpAndSettle();
    final before = host().interactiveContentPose!.tx;
    final rebuilt = await step(tester, session, from: 1, to: 2);

    expect(rebuilt, contains(MainCanvasBrushHost));
    expect(host().interactiveContentPose!.tx, isNot(before));
  });

  testWidgets('⛔a build handed down from above builds the host anew, the '
      'frame where it was', (tester) async {
    final session = await pumpApp(tester);
    MainCanvasBrushHost host() =>
        tester.widget<MainCanvasBrushHost>(find.byType(MainCanvasBrushHost));
    const blue = 0xFF336699;
    expect(host().paperColor, isNot(blue), reason: 'the premise');

    session.projectSettings.showPaper(const ProjectBackground.color(blue));
    await tester.pumpAndSettle();

    expect(host().paperColor, blue);
  });
}
