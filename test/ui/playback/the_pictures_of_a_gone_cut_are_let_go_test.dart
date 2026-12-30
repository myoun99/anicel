import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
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
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../../helpers/draw_on_current_frame.dart';

/// 🔬(card the-pictures-of-an-undone-cut-stay-in-memory, 2026-12-24) A cut
/// duplicated and the copy taken back left the copy's pictures in memory,
/// some 150 MB a round, till the playback line was full: no key of a cut the
/// project holds no more is asked for, and nothing let them go.
///
/// A cut the project HOLDS keeps them, stood in or not, and in whichever of
/// its timelines it is.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);

  Cut aCut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      Layer(
        id: LayerId('$id-a'),
        name: 'A',
        frames: [Frame(id: FrameId('$id-a0'), duration: 1)],
        timeline: {0: TimelineExposure.drawing(FrameId('$id-a0'), length: 1)},
      ),
    ],
  );

  Track aTrack(String id, List<Cut> cuts) =>
      Track(id: TrackId(id), name: id, cuts: cuts);

  /// A session standing in the first of 'one' and 'two', 'elsewhere' on
  /// another timeline — each with its one cel inked.
  EditorSessionManager session() {
    final (one, two, elsewhere) = (aCut('one'), aCut('two'), aCut('elsewhere'));
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('gone'),
        name: 'Gone',
        createdAt: DateTime.utc(2026, 12, 25),
        timelines: [
          ProjectTimeline(
            id: const TimelineId('a'),
            number: 1,
            tracks: [
              aTrack('v', [one, two]),
            ],
          ),
          ProjectTimeline(
            id: const TimelineId('b'),
            number: 2,
            tracks: [
              aTrack('w', [elsewhere]),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    for (final cut in [one, two, elsewhere]) {
      inkCelIn(
        s.renderCaches.brushFrameStore,
        s.brushFrameKeyForCut(
          cut,
          LayerId('${cut.id.value}-a'),
          PictureId.first(FrameId('${cut.id.value}-a0')),
        ),
        canvasSize: canvasSize,
        at: CanvasPoint(x: 4, y: 4),
        size: 4,
        tipShape: BrushTipShape.square,
        tileSize: defaultCelTileSize,
      );
    }
    return s;
  }

  /// The picture of [id]'s one frame made as the warmer makes it, and its
  /// key.
  Future<FramePictureKey> make(EditorSessionManager s, CutId id) async {
    final pictures = s.playbackRig.framePictures;
    final frame = (
      cut: s.cutById(id)!,
      frameIndex: 0,
      paintPaper: true,
      ghosts: FrameGhosts.none,
    );
    expect(
      await pictures.make(frame, shouldAbort: () => false),
      isTrue,
      reason: 'LIVENESS: the frame of $id is made',
    );
    return pictures.keyOf(frame);
  }

  bool held(EditorSessionManager s, FramePictureKey key) =>
      s.renderCaches.framePictureStore.holds(key);

  testWidgets('a copy undone takes its pictures along, and no other cut\'s go',
      (tester) async {
    await tester.runAsync(() async {
      final s = session();
      s.cutVerbs.duplicateActiveCut();
      final copy = s.activeCutOrNull!.id;
      expect(copy, isNot(const CutId('one')), reason: '⛔premise: a cut anew');
      final (gone, stay) = (
        await make(s, copy),
        [
          for (final id in ['one', 'two', 'elsewhere'])
            await make(s, CutId(id)),
        ],
      );

      s.undo();

      expect(s.cutById(copy), isNull, reason: '⛔premise: it is gone');
      expect(held(s, gone), isFalse);
      expect([for (final key in stay) held(s, key)], everyElement(isTrue));
    });
  });

  testWidgets('a cut deleted takes its pictures along', (tester) async {
    await tester.runAsync(() async {
      final s = session();
      final (gone, stays) = (
        await make(s, const CutId('one')),
        await make(s, const CutId('two')),
      );

      s.cutVerbs.deleteActiveCut();

      expect(s.cutById(const CutId('one')), isNull, reason: '⛔premise');
      expect(held(s, gone), isFalse);
      expect(held(s, stays), isTrue);
    });
  });

  testWidgets('one a screen holds goes at the change after the screen left it',
      (tester) async {
    await tester.runAsync(() async {
      final s = session();
      final store = s.renderCaches.framePictureStore;
      final shown = await make(s, const CutId('one'));
      store.retainPin(shown);

      s.cutVerbs.deleteActiveCut();
      expect(held(s, shown), isTrue, reason: 'on a screen still');
      store.releasePin(shown);
      s.cutVerbs.duplicateActiveCut();

      expect(held(s, shown), isFalse);
    });
  });
}
