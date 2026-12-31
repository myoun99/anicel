import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_display_cache_service.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/no_guides_laid.dart';
import '../helpers/opened_session.dart';
import '../helpers/temp_dir.dart';

/// R19 P3a regression pins: a bake-only OPEN carries no paint commands —
/// the cel's picture is its baked raster — so every composite consumer
/// whose emptiness oracle was "commands.isEmpty" treated loaded cels as
/// BLANK (playback layer images, exports, fill compose / eyedropper).
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-open-composite');
  });

  tearDown(() => deleteTempQuietly(directory));

  /// A session with one committed stroke, saved and reopened — the state
  /// every consumer below must see CONTENT in.
  Future<(EditorSessionManager, BrushFrameKey)> reopenedSession() async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    s.createDrawingAtCurrentFrame();
    final selection = s.editingCanvas.activeBrushEditorSelection!;
    final drawnKey = s.brushFrameKeyForCut(
      s.requireActiveCut,
      selection.layerId,
      selection.pictureId,
    );
    BrushFrameEditingCoordinator(
      initialFrameKey: drawnKey,
      frameStore: s.renderCaches.brushFrameStore,
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: s.requireActiveCut.canvasSize,
        tileSize: defaultCelTileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    ).commitSourceStroke(
      sourceDabs: [
        BrushDab(
          center: CanvasPoint(x: 10, y: 10),
          color: 0xFF000000,
          size: 8,
          opacity: 1,
          flow: 1,
          hardness: 1,
          tipShape: BrushTipShape.round,
          pressure: 1,
          sequence: 0,
        ),
      ],
    );
    final path = '${directory.path}/scene.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    s.dispose();
    // The session the file opens as: its cels come from the FILE, never
    // from a store that drew them in memory.
    final opened = await openedSession(path);
    // Sanity: the open restored the baked raster truth.
    expect(
      opened.renderCaches.brushFrameStore.bakedSurfaceOrNull(drawnKey)?.tiles,
      isNotEmpty,
    );
    return (opened, drawnKey);
  }

  test('fill compose / eyedropper resolver serves the baked raster after '
      'an open (brushSurfaceOf)', () async {
    final (s, drawnKey) = await reopenedSession();
    addTearDown(s.dispose);
    final layer = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.id == drawnKey.layerId,
    );
    final frame = Frame(id: drawnKey.pictureId.cel, duration: 1);

    final surface = s.renderCaches.brushSurfaceOf(
      layer,
      PictureId.first(frame.id),
    );

    expect(surface, isNotNull, reason: 'a loaded cel is NOT empty');
    expect(surface!.tiles, isNotEmpty);
    expect(
      identical(
        surface,
        s.renderCaches.brushFrameStore.bakedSurfaceOrNull(drawnKey),
      ),
      isTrue,
      reason: 'served from the baked truth, no replay and no copy',
    );
  });

  /// ↩️It asked the row image a cel made, until a frame's one picture was
  /// all playback drew (one-picture-per-frame ②-5b-1): the picture is made of
  /// the cels' stored pixels.
  testWidgets('playback reads the baked raster after an open '
      '(LayerFrameImageCache)', (tester) async {
    await tester.runAsync(() async {
      final (s, drawnKey) = await reopenedSession();
      addTearDown(s.dispose);

      final cache = LayerFrameImageCache(
        frameStore: s.renderCaches.brushFrameStore,
      );
      addTearDown(cache.dispose);
      final surface = cache.storedSurfaceOrNull(
        drawnKey,
        canvasSize: s.requireActiveCut.canvasSize,
      );

      expect(surface, isNotNull, reason: 'a loaded cel must render in playback');
      expect(surface!.tiles, isNotEmpty);
    });
  });

  testWidgets('cel export renders the baked raster after an open '
      '(ExportFrameRenderer)', (tester) async {
    await tester.runAsync(() async {
      final (s, drawnKey) = await reopenedSession();
      addTearDown(s.dispose);
      final cut = s.requireActiveCut;
      final layer = cut.layers.firstWhere(
        (layer) => layer.id == drawnKey.layerId,
      );
      final frame = Frame(id: drawnKey.pictureId.cel, duration: 1);

      final image = await ExportFrameRenderer(session: s).renderCelGroup(
        ExportCelGroupTask(
          cut: cut,
          baseLayer: layer,
          members: [layer],
          memberFrames: [frame],
          baseFrame: frame,
          celName: '1',
          fileName: 'c.png',
        ),
        ExportSizeMode.canvas,
        guideColor: noGuidesLaid,
      );

      expect(image, isNotNull, reason: 'a loaded cel must export');
      final bytes = await image!.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      var hasInk = false;
      for (var i = 3; i < bytes!.lengthInBytes; i += 4) {
        if (bytes.getUint8(i) != 0) {
          hasInk = true;
          break;
        }
      }
      expect(hasInk, isTrue, reason: 'the exported cel is not blank');
    });
  });

  test('the display-cache service reseeds from the baked truth instead of '
      'replaying a command-free cel to BLANK', () {
    final store = BrushFrameStore();
    const canvasSize = CanvasSize(width: 512, height: 512);
    const key = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('l'),
      pictureId: PictureId.first(FrameId('f')),
    );
    final baked = materializeSingleDabSurface(canvasSize);
    // R20-A1: opens land cels COLD (encoded blobs) — the rebuild path
    // must materialize and serve the same pixels.
    parkCold(store, {key: baked});
    // The cache seeds on first materialization; drop it to simulate any
    // invalidation and force the service down its rebuild path.
    store.clearDisplayCaches();

    final cache = BrushFrameDisplayCacheService(
      frameStore: store,
      canvasSize: canvasSize,
    ).prepareFramePreview(key);

    expect(
      identical(cache.previewSurface, store.bakedSurfaceOrNull(key)),
      isTrue,
      reason: 'baked served directly — a command replay would be blank',
    );
  });
}

/// One black dab materialized onto a blank surface (store-level fixture).
BitmapSurface materializeSingleDabSurface(CanvasSize canvasSize) {
  final store = BrushFrameStore();
  final sessionStore = BrushFrameEditSessionStore(
    canvasSize: canvasSize,
    tileSize: defaultCelTileSize,
  );
  const key = BrushFrameKey(
    projectId: ProjectId('fixture'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );
  BrushFrameEditingCoordinator(
    initialFrameKey: key,
    frameStore: store,
    sessionStore: sessionStore,
    historyPolicy: const BrushHistoryPolicy(),
  ).commitSourceStroke(
    sourceDabs: [
      BrushDab(
        center: CanvasPoint(x: 20, y: 20),
        color: 0xFF000000,
        size: 8,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ],
  );
  return store.bakedSurfaceOrNull(key)!;
}
