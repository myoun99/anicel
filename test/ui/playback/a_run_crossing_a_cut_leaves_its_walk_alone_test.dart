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
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';


/// 🔬F-657 (유저 「컷 경계 넘어가는건 여전히 무겁다」): a run lands the
/// session on each cut it crosses into (`followPlaybackCut`, I-57), and the
/// landing did what a cut switched by hand does — stood the warmer down as
/// for an edit and woke its walk to start over from the playhead, as for
/// pictures changed under it. The run's walk already follows what it
/// plays: it started over in the crossing's own frame, 13 of its 28 ms on
/// the test VM (two cuts of twelve rows, 12-12).
void main() {
  /// A cut of two rows, a cel every two frames.
  Cut cutOf(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 64, height: 36),
    layers: [
      for (final row in ['a', 'b'])
        Layer(
          id: LayerId('$id-$row'),
          name: row,
          frames: [
            for (var i = 0; i < 12; i += 1)
              Frame(id: FrameId('$id-$row-$i'), duration: 2),
          ],
          timeline: {
            for (var i = 0; i < 12; i += 1)
              i * 2: TimelineExposure.drawing(
                FrameId('$id-$row-$i'),
                length: 2,
              ),
          },
        ),
    ],
  );

  Future<EditorSessionManager> pumpTwoCuts(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          initialProject: Project(
            id: const ProjectId('p'),
            name: 'P',
            createdAt: DateTime.utc(2026, 12, 12),
            tracks: [
              Track(
                id: const TrackId('t'),
                name: 'T',
                cuts: [cutOf('c1'), cutOf('c2')],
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
    session.selectCut(const CutId('c1'));
    session.selectFrameIndex(18);
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('🚨a run landing on the cut it crossed into stands the '
      'warmer down as for no edit — and the stop lands as a hand does', (
    tester,
  ) async {
    final session = await pumpTwoCuts(tester);
    final scheduler = session.playbackRig.prerenderScheduler;
    session.playbackRig.playback.play(
      scope: PlaybackScope.allCuts,
      startGlobalFrame: 18,
    );
    await tester.pump();
    final before = scheduler.lastEditActivity;

    for (var tick = 0; tick < 20; tick += 1) {
      await tester.pump(const Duration(milliseconds: 42));
      if (session.activeCutOrNull?.id == const CutId('c2')) {
        break;
      }
    }
    expect(
      session.activeCutOrNull?.id,
      const CutId('c2'),
      reason: 'premise: the run crossed, and the session landed there',
    );
    await tester.pump(const Duration(milliseconds: 42));

    expect(scheduler.lastEditActivity, before);

    session.playbackRig.transports.stopAll();
    await tester.pumpAndSettle();

    expect(
      scheduler.lastEditActivity,
      isNot(before),
      reason: 'where a run stops is a stand of the hand\'s: it warms there',
    );
  });
}
