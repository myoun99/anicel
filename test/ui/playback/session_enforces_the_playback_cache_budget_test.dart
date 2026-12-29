import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts, PlayingDemand;
import 'package:anicel/src/services/playback/playback_lap.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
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
import 'package:anicel/src/native/app_gpu_engine.dart'
    show EnginePictures, appGpuEngine;
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../../helpers/poll_until.dart';
import '../../helpers/tiles_on_the_engine.dart';

/// THE SESSION'S ENFORCEMENT OF THE PLAYBACK CACHE BUDGET IS MEASURED.
///
/// `PlaybackCacheBudgetEnforcer` has its own tests (playback_cache_budget);
/// the session's `enforcePlaybackCacheBudget` — the one every producer
/// calls, handing the enforcer what is wanted and what the screen has
/// pinned — had none. When the budget was carved out of the session as
/// `_PlaybackCacheBudget` (2026-09-02), the adversarial check made the
/// session's call a no-op and every test stayed green. The product budget
/// is 600 MB, which no unit test can fill, so the session grew a test seam
/// for the number; this fills a budget of one picture with two frames' 8×8
/// pictures and asks the session to enforce.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);

  Cut cut(String id, String frameId, {CanvasSize canvas = canvasSize}) => Cut(
    id: CutId(id),
    name: id,
    duration: 2,
    canvasSize: canvas,
    layers: [
      Layer(
        id: LayerId('$id-layer'),
        name: 'A',
        frames: [Frame(id: FrameId(frameId), duration: 2)],
        timeline: {0: TimelineExposure.drawing(FrameId(frameId), length: 2)},
      ),
    ],
  );

  EditorSessionManager session({
    required int budget,
    CanvasSize canvas = canvasSize,
  }) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('budget'),
        name: 'Budget',
        createdAt: DateTime.utc(2026, 9, 2),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [
              cut('cut-1', 'frame-a', canvas: canvas),
              cut('cut-2', 'frame-b', canvas: canvas),
              cut('cut-3', 'frame-c', canvas: canvas),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    // Before the first cache use — the enforcer reads it once, when built.
    s.playbackRig.playbackCache.debugSetPlaybackCacheBudgetBytes(budget);
    return s;
  }

  /// A dab across all four of [cut]'s tiles and inside its canvas, so its
  /// picture is the canvas's size (an empty cel asks for no picture at all).
  /// ⚠️A dab past the edge puts the cel on the pasteboard's tiles, and its
  /// picture is then theirs.
  void draw(
    EditorSessionManager s,
    Cut cut,
    String layerId,
    String frameId, {
    CanvasSize canvas = canvasSize,
  }) {
    BrushFrameEditingCoordinator(
      initialFrameKey: s.brushFrameKeyForCut(
        cut,
        LayerId(layerId),
        PictureId.first(FrameId(frameId)),
      ),
      frameStore: s.renderCaches.brushFrameStore,
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: canvas,
        tileSize: defaultCelTileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    ).commitSourceStroke(
      sourceDabs: [
        BrushDab(
          center: CanvasPoint(x: 4, y: 4),
          color: 0xFF000000,
          size: 6,
          opacity: 1,
          flow: 1,
          hardness: 1,
          tipShape: BrushTipShape.square,
          pressure: 1,
          sequence: 0,
        ),
      ],
    );
  }


  /// [cut]'s first frame, made as the warmer makes it.
  Future<void> make(EditorSessionManager s, Cut cut) =>
      s.playbackRig.framePictures.make((
        cut: cut,
        frameIndex: 0,
        paintPaper: true,
        ghosts: FrameGhosts.none,
      ), shouldAbort: () => false);

  /// What [cut]'s first frame's picture is kept under.
  FramePictureKey keyOf(EditorSessionManager s, Cut cut) => s
      .playbackRig
      .framePictures
      .keyOf((cut: cut, frameIndex: 0, paintPaper: true, ghosts: FrameGhosts.none));

  /// What one frame's picture weighs: a cel inked over its canvas, laid as
  /// the store lays it — measured, on a line it fits in many times.
  Future<int> onePicture() async {
    final s = session(budget: 1 << 30);
    final cut = s.cutById(const CutId('cut-2'))!;
    draw(s, cut, 'cut-2-layer', 'frame-b');
    await make(s, cut);
    return s.renderCaches.framePictureStore.bytesOf(keyOf(s, cut))!;
  }

  /// Draws cut-2's and cut-3's cels and makes their frames: two cuts, two
  /// cels, two pictures — two frames of one exposure would share one.
  Future<void> twoPictures(
    EditorSessionManager s, {
    CanvasSize canvas = canvasSize,
  }) async {
    for (final (id, frameId) in [('cut-2', 'frame-b'), ('cut-3', 'frame-c')]) {
      final cut = s.cutById(CutId(id))!;
      draw(s, cut, '$id-layer', frameId, canvas: canvas);
      await make(s, cut);
    }
  }

  testWidgets('the session trims the pictures past its budget', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final one = await onePicture();
      final s = session(budget: one);
      expect(s.activeCutOrNull!.id, const CutId('cut-1'), reason: 'premise');
      expect(
        s.playbackRig.playbackCache.playbackCacheByteBudget,
        one,
        reason: 'the seam',
      );
      await twoPictures(s);
      final pictures = s.renderCaches.framePictureStore;
      expect(
        pictures.estimatedBytes,
        2 * one,
        reason: 'two pictures of inactive cuts — twice the budget',
      );

      s.playbackRig.playbackCache.enforcePlaybackCacheBudget();

      expect(
        pictures.estimatedBytes,
        lessThanOrEqualTo(one),
        reason: 'the session handed the enforcer its budget',
      );
    });
  });

  // The slots the pictures let go stay made on the engine for the next
  // picture (engine-pictures-keep-to-pool-pages) — within the room the
  // line has left, where the allowance moves it: ⛔before 2026-11-13 they
  // went with each picture, and a line lowered would have left them made
  // till the project closed.
  testWidgets('🚨the allowance moving the line gives back the slots its '
      'pictures let go, past the room the line has left', (tester) async {
    await tester.runAsync(() async {
      final s = session(budget: 1 << 30);
      await twoPictures(s);
      final line = s.playbackRig.playbackCache;
      final pictures = s.renderCaches.framePictureStore;
      final held = pictures.estimatedBytes;
      // The slots no picture holds on the page the pictures are on: idle,
      // and the page's for as long as a picture is on it.
      final slots = appGpuEngine.pictureBytes - held;
      final idle = EnginePictures.idlePictureBytes;
      expect(idle, greaterThanOrEqualTo(slots), reason: 'the premise');
      expect(slots, isPositive, reason: 'the premise: a page made');

      // 🚨WHAT IS IDLE PAST THE SLOTS IS NOT THIS TEST'S TO COUNT ON: the
      // work buffer the composes above kept (🔬16 bytes) is given back
      // with everything idle that can go whenever the collector finds a
      // cel of a project closed before — an earlier test's
      // (`DrawingEngines.giveBackOnceCollected`, F-505) — and where that
      // came before these lines nothing was left for a byte under to let
      // go. ↩️`lessThan(idle)` took the buffer for there: red on a Mac's
      // full run twice (2026-11-20, 11-30), and 🔬on Windows two runs of
      // three once the test stood 1.5 s before this line, the collector's
      // three give-backs told by the engine's own places. From here to the
      // end nothing waits, so none comes between the steps: each reads
      // what its move left, whichever the collector had left it.

      // The line at what is held and what is idle: all of it stays.
      line.debugSetPlaybackCacheBudgetBytes(held + idle);
      s.cacheShare = 0.5;
      expect(EnginePictures.idlePictureBytes, idle);

      // The line at the slots' room: the pictures stay, their page with
      // them, and of what is idle the rest goes — the slots alone are left.
      // ↩️A byte under all of it till 2026-12-13: past the slots there was
      // the work buffer alone, and the byte let it go. With the pictures'
      // pages grown from 2 MiB (402bb3c31) the pool has its next page made
      // ahead here, 4 MiB, idle too: a byte under, the pool keeps that page
      // within the room and the buffer goes (`gpu_engine_pictures_give_back`
      // — the pool's idle has the room first), 🔬6160384 left of 1966080
      // slots. A page still being made is called off as the pool gives
      // back (`Spare::called_off`).
      line.debugSetPlaybackCacheBudgetBytes(held + slots);
      s.cacheShare = 0.25;
      expect(pictures.estimatedBytes, held, reason: 'the premise');
      expect(EnginePictures.idlePictureBytes, slots);

      // Under the pictures: they go, and the page no picture is on now.
      line.debugSetPlaybackCacheBudgetBytes(0);
      s.cacheShare = 0.125;
      expect(pictures.estimatedBytes, 0, reason: 'the premise');
      expect(EnginePictures.idlePictureBytes, 0);
    });
  });

  // 🗣️유저 2026-11-18 (F-610-Q2 「같은 타일은 한 벌만」): two cuts of one page
  // hold the tile their paper alone lies on together, and the picture that
  // made it weighs it. That one let go, no picture does — and the line and
  // the memory tab count it all the same, once.
  testWidgets('🚨a tile whose maker is let go is the line\'s still, and the '
      'memory tab\'s once', (tester) async {
    await tester.runAsync(() async {
      // Two tiles: the dab inks the first, the paper alone lies on the
      // second.
      const page = CanvasSize(width: 256, height: 128);
      const tile = defaultCelTileSize * defaultCelTileSize * 4;
      final s = session(budget: 1 << 30, canvas: page);
      final unowned = EnginePictures.unownedPictureBytes;
      await twoPictures(s, canvas: page);
      final pictures = s.renderCaches.framePictureStore;
      final (made, holding) = (
        keyOf(s, s.cutById(const CutId('cut-2'))!),
        keyOf(s, s.cutById(const CutId('cut-3'))!),
      );
      expect(
        (pictures.bytesOf(made), pictures.bytesOf(holding)),
        (2 * tile, tile),
        reason: 'the premise: the second holds the first\'s paper',
      );

      pictures.letGo(made);
      expect(
        await pollUntil(
          () => EnginePictures.unownedPictureBytes - unowned == tile,
        ),
        isTrue,
        reason: 'the paper, its maker gone',
      );

      expect(pictures.madeBytes, tile);
      expect(pictures.estimatedBytes - unowned, 2 * tile, reason: 'the line');
      expect(s.playbackRig.framePictures.heldBytes, 0, reason: 'the premise');
      final taken = collectMemoryCensus([s]);
      final row = [
        ...taken.items,
        ...taken.videoItems,
      ].firstWhere((item) => item.id == 'framePictures').bytes;
      expect(
        row - EnginePictures.idlePictureBytes - unowned,
        2 * tile,
        reason: 'the memory tab: the second\'s own tile and the paper, once',
      );
    });
  });

  // The window the room holds weighs the tiles no picture weighs as the
  // line does: off its room before any step (`FramePictures.windowOf`).
  testWidgets('the window takes a tile whose maker is let go off its room',
      (tester) async {
    await tester.runAsync(() async {
      const page = CanvasSize(width: 256, height: 128);
      const tile = defaultCelTileSize * defaultCelTileSize * 4;
      final s = session(budget: 1 << 30, canvas: page);
      final unowned = EnginePictures.unownedPictureBytes;
      await twoPictures(s, canvas: page);
      final pictures = s.renderCaches.framePictureStore;
      final holding = s.cutById(const CutId('cut-3'))!;
      pictures.letGo(keyOf(s, s.cutById(const CutId('cut-2'))!));
      expect(
        await pollUntil(
          () => EnginePictures.unownedPictureBytes - unowned == tile,
        ),
        isTrue,
        reason: 'the premise: the paper, its maker gone',
      );
      expect(pictures.pinnedBytes, 0, reason: 'the premise: no screen');

      // One step, showing the picture that holds the paper: it weighs its
      // own tile.
      final demand = PlayingDemand(
        lap: const PlaybackLap.whole(1),
        loops: () => true,
        playhead: () => 0,
        picturesOf: (_) => [
          (
            cut: holding,
            frameIndex: 0,
            paintPaper: true,
            ghosts: FrameGhosts.none,
          ),
        ],
        playlistFrameOf: (cutId, frame) => null,
      );
      final held = pictures.bytesOf(keyOf(s, holding))!;
      ({int? Function(FramePictureKey key) wantedAt, int last})? windowIn(
        int past,
      ) =>
          s.playbackRig.framePictures.windowOf(
            demand,
            room: held + EnginePictures.unownedPictureBytes + past,
            toComeWeighs: 0,
          );
      expect(windowIn(0), isNull, reason: 'CONTROL: room for both, it fits');
      expect(
        windowIn(-1)?.last,
        -1,
        reason: 'a byte short of both: the step falls past the window',
      );
    });
  });

  // 🗣️conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file-Q1
  // (유저 2026-12-03): 「붙잡되, 예산을 넘는 몫은 재생 그림 줄에서 빌린다」 —
  // the cels of the frames made ahead are held on the GPU whatever the tile
  // line, and what they take past it comes off this line first. The
  // ledger's side is `the_pages_past_the_tile_line_are_counted_and_told_
  // test`.
  group('🗣️Q1: the tile pages past their line', () {
    testWidgets('come off the line first — the pictures made ahead keep to '
        'what is left, and the nodes too', (tester) async {
      await tester.runAsync(() async {
        final one = await onePicture();
        final s = session(budget: 2 * one);
        await twoPictures(s);
        final line = s.playbackRig.playbackCache;
        final pictures = s.renderCaches.framePictureStore;
        line.enforcePlaybackCacheBudget();
        expect(pictures.estimatedBytes, 2 * one, reason: '⛔premise: fit');
        final nodes = line.bytesForNodes;
        expect(nodes, greaterThanOrEqualTo(one), reason: '⛔premise');

        line.debugSetTilesPastTheirLine(() => one);
        expect(line.bytes, one, reason: 'the pictures\' room');
        expect(line.bytesForNodes, nodes - one, reason: 'the nodes\' room');
        line.enforcePlaybackCacheBudget();
        expect(pictures.estimatedBytes, lessThanOrEqualTo(one));
      });
    });

    testWidgets('a project lends its share of them — the lines lend them '
        'once', (tester) async {
      await tester.runAsync(() async {
        final one = await onePicture();
        final s = session(budget: 2 * one);
        await twoPictures(s);
        final line = s.playbackRig.playbackCache;
        line.debugSetTilesPastTheirLine(() => 2 * one);
        expect(line.bytes, 0, reason: '⛔premise: the whole app\'s, alone');

        s.cacheShare = 0.5;
        expect(line.bytes, one);
        expect(
          s.renderCaches.framePictureStore.estimatedBytes,
          lessThanOrEqualTo(one),
        );
      });
    });

    testWidgets('🚨the line hears them move, and keeps to what is left at '
        'once', (tester) async {
      await tester.runAsync(() async {
        final one = await onePicture();
        final s = session(budget: 2 * one);
        await twoPictures(s);
        final pictures = s.renderCaches.framePictureStore;
        s.playbackRig.playbackCache.debugSetTilesPastTheirLine(() => one);
        expect(
          pictures.estimatedBytes,
          2 * one,
          reason: '⛔premise: nothing trims till it is told',
        );

        // A ledger whose line no page fits stores a tile past it: the one
        // tell every ledger gives.
        final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
        addTearDown(ledger.free);
        ledger.held((hold) => hold.slotsOf((1, 1), [aTileOfItsOwn()]));

        expect(pictures.estimatedBytes, lessThanOrEqualTo(one));
      });
    });
  });
}
