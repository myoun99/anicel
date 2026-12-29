import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show DemandedPicture, FrameGhosts;
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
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
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/playback_cache_budget.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/poll_until.dart';

/// 🗣️What lies past the window the room holds is let go as it falls past
/// it, the room left or not (card cut-346-plays-with-frames-missing-on-the-
/// galaxy-tab, Q4 = drop, 유저 2026-11-26: 「초록띠 앞에 남는건
/// 사용자입장에서도 의문일거야」). Each frame here shows a cel of its own,
/// inked into both corners, so each frame's picture is the whole canvas and
/// all weigh the same.
void main() {
  opensTheEnginesScreens();
  const canvasSize = CanvasSize(width: 8, height: 8);

  Cut aCut(String id, int frames) => Cut(
    id: CutId(id),
    name: id,
    duration: frames,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: LayerId('$id-layer'),
        name: 'A',
        frames: [
          for (var i = 0; i < frames; i += 1)
            Frame(id: FrameId('$id-$i'), duration: 1),
        ],
        timeline: {
          for (var i = 0; i < frames; i += 1)
            i: TimelineExposure.drawing(FrameId('$id-$i'), length: 1),
        },
      ),
    ],
  );

  EditorSessionManager session(List<Cut> cuts) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [Track(id: const TrackId('track'), name: 'T', cuts: cuts)],
      ),
    );
    for (final cut in cuts) {
      for (var i = 0; i < cut.duration; i += 1) {
        for (final corner in [
          CanvasPoint(x: 1, y: 1),
          CanvasPoint(x: 6, y: 6),
        ]) {
          inkCelIn(
            s.renderCaches.brushFrameStore,
            s.brushFrameKeyForCut(
              cut,
              LayerId('${cut.id.value}-layer'),
              PictureId.first(FrameId('${cut.id.value}-$i')),
            ),
            canvasSize: canvasSize,
            at: corner,
            size: 2,
            tipShape: BrushTipShape.square,
            tileSize: defaultCelTileSize,
          );
        }
      }
    }
    return s;
  }

  /// The budget under test, held by its own type: the mutation campaign
  /// picks a file's witnesses by which tests import it.
  PlaybackCacheBudget budgetOf(EditorSessionManager s) =>
      s.playbackRig.playbackCache;

  bool held(EditorSessionManager s, Cut cut, int frameIndex) =>
      s.playbackRig.framePictures.has((
        cut: s.repository
            .requireProject()
            .tracks
            .expand((track) => track.cuts)
            .firstWhere((each) => each.id == cut.id),
        frameIndex: frameIndex,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      ));

  /// What one frame's picture weighs, made in a session of its own.
  Future<int> onePicture() async {
    final s = session([aCut('one', 1)]);
    addTearDown(s.dispose);
    final frame = (
      cut: s.activeCutOrNull!,
      frameIndex: 0,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    await s.playbackRig.framePictures.make(frame, shouldAbort: () => false);
    return s.renderCaches.framePictureStore.bytesOf(
      s.playbackRig.framePictures.keyOf(frame),
    )!;
  }

  testWidgets('🚨the room holding five of ten, a seek to the last frame '
      'lets go of every picture past the new window before the first '
      'picture of it lands — not one by one as room is wanted', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final picture = await onePicture();
      final cut = aCut('c', 10);
      final s = session([cut]);
      addTearDown(s.dispose);
      budgetOf(s).debugSetPlaybackCacheBudgetBytes(5 * picture);
      final scheduler = s.playbackRig.prerenderScheduler;

      s.warmActiveCut();
      await patiently(scheduler.idle);
      expect(
        [for (var f = 0; f < 10; f += 1) held(s, cut, f)],
        [true, true, true, true, true, false, false, false, false, false],
        reason: 'standing on frame 0, the room holds its five nearest',
      );

      // Standing on frame 9 the window is 9, 8, 7, 6, 5: frames 0..4 are
      // past it. ↩️Let go only as room was wanted, the first picture's
      // landing found two of them still held — one let go for each picture
      // asked for, the walk's own and the two it asks for ahead.
      List<bool>? atTheFirstLanding;
      void landed() {
        atTheFirstLanding ??= [
          for (var f = 0; f < 5; f += 1) held(s, cut, f),
        ];
      }

      scheduler.landings.addListener(landed);
      addTearDown(() => scheduler.landings.removeListener(landed));
      s.selectFrameIndex(9);
      await patiently(scheduler.idle);
      expect(
        atTheFirstLanding,
        [false, false, false, false, false],
        reason: 'what lies past the window is not there as its first lands',
      );
      expect(
        [for (var f = 0; f < 10; f += 1) held(s, cut, f)],
        [false, false, false, false, false, true, true, true, true, true],
        reason: 'and the window is whole once the walk rests',
      );
    });
  });

  testWidgets('a cut the room holds whole lets go of no more than room is '
      'wanted for: the cut stood on before, wanted by no step now, gives '
      'one picture for the one made', (tester) async {
    await tester.runAsync(() async {
      final picture = await onePicture();
      final a = aCut('a', 3);
      final b = aCut('b', 4);
      final s = session([a, b]);
      addTearDown(s.dispose);
      budgetOf(s).debugSetPlaybackCacheBudgetBytes(6 * picture);
      final scheduler = s.playbackRig.prerenderScheduler;

      // On a: its three, then the next cut from its first frame — b's
      // first three fit, its last does not.
      s.warmActiveCut();
      await patiently(scheduler.idle);
      expect(
        [
          for (var f = 0; f < 3; f += 1) held(s, a, f),
          for (var f = 0; f < 4; f += 1) held(s, b, f),
        ],
        [true, true, true, true, true, true, false],
      );

      // On b: all four of it fit, so nothing is past a window — a's
      // pictures give way only as b's last wants its room.
      s.selectCut(b.id);
      await patiently(scheduler.idle);
      expect(
        [for (var f = 0; f < 4; f += 1) held(s, b, f)],
        [true, true, true, true],
      );
      expect(
        [for (var f = 0; f < 3; f += 1) held(s, a, f)].where((h) => h).length,
        2,
        reason: 'one of a\'s let go for b\'s last, the other two kept',
      );
    });
  });

  testWidgets('a picture past the window goes once a shot is done with it, '
      'though what is held would fit: the budget weighs what is to come as '
      'the walk last did (card conte-view-playback-costs-three-times-the-'
      'cpu-on-a-1500-cut-file)', (tester) async {
    await tester.runAsync(() async {
      final picture = await onePicture();
      final cut = aCut('c', 10);
      final s = session([cut]);
      addTearDown(s.dispose);
      budgetOf(s).debugSetPlaybackCacheBudgetBytes(5 * picture);
      final scheduler = s.playbackRig.prerenderScheduler;
      s.warmActiveCut();
      await patiently(scheduler.idle);
      final pictures = s.playbackRig.framePictures;
      DemandedPicture frame(int index) => (
        cut: s.activeCutOrNull!,
        frameIndex: index,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      );

      // A shot of the last frame; frames 3 and 4 let go beside it.
      await pictures.make(frame(9), shouldAbort: () => false);
      for (final index in [3, 4]) {
        s.renderCaches.framePictureStore.letGo(pictures.keyOf(frame(index)));
      }
      expect(
        [for (var f = 0; f < 10; f += 1) held(s, cut, f)],
        [true, true, true, false, false, false, false, false, false, true],
        reason: '⛔premise: four held, room for five',
      );

      await budgetOf(s).letGoUnwanted(pictures.keyOf(frame(9)));
      expect(
        held(s, cut, 9),
        isFalse,
        reason: 'frames 3 to 7, still to come, fill the room before it',
      );
      expect([for (var f = 0; f < 3; f += 1) held(s, cut, f)], [
        true,
        true,
        true,
      ]);
    });
  });
}
