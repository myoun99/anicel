@Tags(['gc'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/drawing_engines.dart';
import 'package:anicel/src/native/vm_low_memory.dart';
import 'package:anicel/src/services/playback/frame_demand.dart' show FrameGhosts;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';

import '../helpers/collect_garbage.dart';
import '../helpers/draw_on_current_frame.dart';
import '../helpers/settle_async.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️F-505 (유저 2026-10-29): 「프로젝트 2개연상태서 하나 무거운거, 하나
/// 초기프로젝트면 무거운거 닫으면 언두기록도 안되니 초기프로젝트분만큼만 메모리
/// 존재해야하는데 무거운 프로젝트의 메모리가 아직 남아있는듯함. 닫았는데도
/// 1700메가사용중.그중 엔진폰트항목이 1300, 묘화엔진 타일풀이 413임」.
///
/// 🔬Measured here before the fix (a tab of thirty full cels closed beside an
/// empty one, two collections after): the closed session disposed and still
/// reached — its store holding 3,262MB the panel read as 「엔진·폰트·
/// 프레임워크」, and the engine's parking filled to its cap with blocks no
/// tab would ask for. After: 557MB for the process, nothing parked.
/// ↩️The parking itself went on 2026-11-21 (`TileBlocks`): a freed block
/// is the allocator's at once, and no test is left to say it is not kept.
///
/// 🔬And the session itself (2026-10-30, the same measure): still reached
/// once all that was given back, through the kept pictures of its rows'
/// numbers, whose answers held its cels' resolvers. ⚠️The VM's retaining
/// path named an Expando of the timeline's scrollers instead — a weak key
/// the path walks and the collector does not; letting the pictures go is
/// what made it collectable.
void main() {
  setUpAll(openAppGpuEngine);

  testWidgets('a closed project lets go of its pictures and its history, the '
      'app\'s timeline tiles and its rows\' kept pictures go with them, and '
      'the session itself is collected', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final projects = tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip))
        .projects;

    Future<void> tapKey(String key) async {
      final target = find.byKey(ValueKey<String>(key));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tapKey('top-strip-project-button');
    await tapKey('menu-file-new');

    // In a frame of its own, so the test holds the session no longer once
    // it is closed: whatever still reaches it then is the app's.
    Future<WeakReference<EditorSessionManager>> closeAHeavyOne() async {
      final heavy = projects.active;
      drawCels(heavy, 4);
      await tester.runAsync(() => makeTheShownFrame(heavy));
      expect(
        appGpuEngine.pictureBytes,
        isPositive,
        reason: 'CONTROL: its frame was made on the engine',
      );
      heavy.cutVerbs.createCut();
      heavy.cutVerbs.createCut();
      heavy.historyManager.undo();
      await tester.pumpAndSettle();
      // The timeline's tiles are baked on the engine, off the test's clock.
      await settleAsync(
        tester,
        () =>
            !TimelineGridTileStore.instance.debugBusy &&
            TimelineGridTileStore.instance.tileImageBytes > 0,
      );
      final store = heavy.renderCaches.brushFrameStore;
      // The copies of what was drawn are here, as once the hand rests:
      // the memory a closed tab left behind was these bytes (F-505),
      // and a cel the engine alone holds weighs nothing here
      // (`BitmapTile.ownBytes`).
      theCopiesComeOfTheHotCelsOf(store);
      expect(store.hotBakedBytes, greaterThan(0), reason: 'CONTROL');
      expect(heavy.historyManager.canUndo, isTrue, reason: 'CONTROL');
      expect(heavy.historyManager.canRedo, isTrue, reason: 'CONTROL');
      expect(
        TimelineGridTileStore.instance.tileImageBytes,
        greaterThan(0),
        reason: 'CONTROL: the timeline baked its rows',
      );

      final toldBefore = VmLowMemory.debugTold;
      await tapKey('project-tab-close-1');
      await tester.tap(
        find.byKey(const ValueKey<String>('system-exit-dont-save')),
      );
      // It goes after the frame that stops showing it (`_letGo`) — and the
      // wait leaves on that frame, before real time could land the tab on
      // screen's tiles again.
      await settleAsync(tester, () => heavy.disposed);
      expect(heavy.disposed, isTrue);
      // 🗣️F-627-Q4 (유저 2026-12-03): and the VM is told memory is low, for
      // its cels' tiles to go with the collection that answers.
      expect(
        VmLowMemory.debugTold - toldBefore,
        1,
        reason: 'the close told the VM, once',
      );
      // 🔬F-627 (검증/메인PC 2026-12-03, the emulator): a minute after a
      // heavy tab closed, the engine still kept 320 MB for pictures
      // nobody held — given back by a warning or the closed project's
      // collection, and neither had come. 🔬Here, before the close went
      // there too: a page of 32 MB no picture was on, and the 16 bytes of
      // the composes' work buffer. ⚠️The rest a warning gives back held
      // nothing here at the close — the scratch, the strokes kept, the
      // masks, the grids' batch — and the cels' 128 MB of pages wait for
      // the collection either way: this pins the pictures' share alone.
      final atTheClose = (
        appGpuEngine.pictureBytes,
        EnginePictures.idlePictureBytes,
      );
      DrawingEngines.respondToMemoryPressure();
      expect(
        (appGpuEngine.pictureBytes, EnginePictures.idlePictureBytes),
        atTheClose,
        reason: 'what the engine kept for pictures went at the close — a '
            'warning after it finds nothing more to give back',
      );
      expect(
        TimelineGridTileStore.instance.tileImageBytes,
        0,
        reason: 'the app\'s timeline tiles went with it — the tab on screen '
            'bakes its own again',
      );
      await tester.pumpAndSettle();
      expect(store.hotBakedBytes, 0, reason: 'its pictures');
      expect(heavy.historyManager.canUndo, isFalse, reason: 'its history');
      expect(heavy.historyManager.canRedo, isFalse, reason: 'its history');
      return WeakReference(heavy);
    }

    final closed = await closeAHeavyOne();
    await tester.runAsync(
      () => collectGarbageUntil(() => closed.target == null),
    );
    expect(
      closed.target,
      isNull,
      reason: 'and nothing holds the session itself — the rows\' kept '
          'pictures held it by what each was drawn from, as the tiles did',
    );
  });
}

/// The frame [s] stands on, inked over its whole canvas and made as the
/// playback makes its frames ahead.
Future<void> makeTheShownFrame(EditorSessionManager s) {
  final cut = s.requireActiveCut;
  final shown = s.editingCanvas.activeBrushEditorSelection!;
  inkEachTileOf(
    s,
    s.brushFrameKeyForCut(cut, shown.layerId, shown.pictureId),
    canvasSize: cut.canvasSize,
    columns: (cut.canvasSize.width / defaultCelTileSize).ceil(),
    rows: (cut.canvasSize.height / defaultCelTileSize).ceil(),
  );
  return s.playbackRig.framePictures.make((
    cut: cut,
    frameIndex: 0,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  ), shouldAbort: () => false);
}

/// [count] cels of ink on [s]'s first layer, each a dab across some tiles.
void drawCels(EditorSessionManager s, int count) {
  s.createDrawingAtCurrentFrame();
  final selection = s.editingCanvas.activeBrushEditorSelection!;
  final cut = s.requireActiveCut;
  final first = s.brushFrameKeyForCut(
    cut,
    selection.layerId,
    selection.pictureId,
  );
  for (var index = 0; index < count; index += 1) {
    inkCel(
      s,
      BrushFrameKey(
        projectId: first.projectId,
        trackId: first.trackId,
        cutId: first.cutId,
        layerId: first.layerId,
        pictureId: PictureId.first(FrameId('cel-$index')),
      ),
      canvasSize: cut.canvasSize,
      at: CanvasPoint(x: 300, y: 300),
      size: 400,
    );
  }
}
