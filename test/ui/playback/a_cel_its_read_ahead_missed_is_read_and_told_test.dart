import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/playback/frame_demand.dart' show FrameGhosts;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/settle_async.dart';

/// 🚨관제's reading of card stroke-tiles-show-another-frames-picture (12-16,
/// carried to the base lane of an-edit-can-start-from-an-empty-cel-when-its-
/// room-file-misses-a-read): the frame a canvas stands — the body its
/// strokes' steps are composed in — leaves out a cel not in hand till a
/// read ahead brings it. One whose read ahead would not read stayed out,
/// told nowhere, till its row changed. It is read here, as the picture
/// reads it: the miss told; and once it reads, the frame stands on it.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);
  const viewSize = Size(3.0 * tileSize, 2.5 * tileSize);
  const fill = [0x30, 0x60, 0x90, 0xFF];
  const under = Color(0xFF203040);
  final view = CanvasViewport(panX: tileSize / 2, panY: tileSize / 4);

  BrushFrameKey celOf(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: const PictureId.first(FrameId('f')),
  );
  final inked = celOf('inked');
  final empty = celOf('empty');
  final cut = Cut(
    id: inked.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      for (final cel in [inked, empty])
        Layer(
          id: cel.layerId,
          name: 'Layer',
          frames: [Frame(id: cel.pictureId.cel, duration: 1)],
          timeline: {0: TimelineExposure.drawing(cel.pictureId.cel, length: 1)},
        ),
    ],
  );
  final frame = (
    cut: cut,
    frameIndex: 0,
    paintPaper: false,
    ghosts: FrameGhosts.none,
  );
  final screen = GlobalKey();

  final filled = BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      for (var ty = 0; ty < 2; ty += 1)
        for (var tx = 0; tx < 2; tx += 1)
          TileCoord(x: tx, y: ty): BitmapTile(
            size: tileSize,
            pixels: Uint8List.fromList([
              for (var at = 0; at < tileSize * tileSize; at += 1) ...fill,
            ]),
          ),
    },
  );

  /// The tree a canvas stands at a stroke's step: [inked] as stored, and
  /// the row the pen is on over [empty] at [opacity].
  List<CompositeNode<CanvasStackRow>> treeOf({double opacity = 1}) => [
    CompositeLeaf<CanvasStackRow>(
      CanvasLayerImageRequest(frameKey: inked, opacity: 1),
    ),
    CompositeLeaf<CanvasStackRow>(
      CanvasActiveLayerRow(opacity: opacity, frameKey: empty),
    ),
  ];

  final LiveRows live = (
    activeSurfacePainter: BitmapSurfacePainter(
      surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
      showTransparentBackground: false,
      lineage: 'a-cel-its-read-ahead-missed',
    ),
    floatOverlay: null,
    liftedRows: const {},
  );

  /// What [shot] shows inside the page, where the cel is ink.
  List<int> onThePage(Shot shot) {
    const x = tileSize * 5 ~/ 4;
    const y = tileSize * 3 ~/ 4;
    final at = (y * shot.width + x) * 4;
    return shot.rgba.sublist(at, at + 4);
  }

  /// [inked] kept by [family] in [cels] — parked in the run's room, or a
  /// stretch of the project file — its file away a moment, and how to
  /// bring it back.
  void Function() awayIn(String family, BrushFrameStore cels) {
    final String path;
    if (family == 'room') {
      parkCold(cels, {inked: filled});
      path = cels.bakedSnapshotForSave().cold[inked]!.filePath;
    } else {
      path = keepInAFile(cels, {inked: filled})[inked]!.filePath;
    }
    final away = File(path).renameSync('$path.away');
    return () => away.renameSync(path);
  }

  // ↩️Told as two kinds till 2026-12-17, the room's as one read as nothing
  // that said no why: one now, which says where it was kept and why.
  for (final (family, keptIn) in [
    ('room', CelKeptIn.runsRoom),
    ('file', CelKeptIn.projectFile),
  ]) {
    final missed = isA<CelUnreadableNow>()
        .having((miss) => miss.cel, 'cel', inked)
        .having((miss) => miss.keptIn, 'kept in', keptIn)
        .having((miss) => miss.why, 'why', CelReadMiss.gone);
    testWidgets('🚨a cel kept in the $family whose read ahead would not read '
        'is read here — the miss told — and the frame stands on it once it '
        'reads', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      final cels = BrushFrameStore();
      final back = awayIn(family, cels);
      final images = LayerFrameImageCache(frameStore: cels);
      addTearDown(images.dispose);
      // Its picture held: what shows is the frame as it stands.
      final store = StoreLayingNothing();
      addTearDown(store.dispose);
      final run = runOver(
        images,
        store,
        canvasSize: canvasSize,
        stackOf: (_) => treeOf(),
      );
      run.pictures.putOnScreen();
      await itsToolsOpen(tester, store);
      Widget shown(double opacity) => onAScreen(
        screen,
        size: viewSize,
        under: under,
        view: standingOn(
          run,
          picture: frame,
          nodes: treeOf(opacity: opacity),
          viewport: view,
          live: live,
        ),
      );

      final told = <(Object, String)>[];
      bool missTold() => told.any((it) => it.$2.contains('read ahead missed'));
      final reported = FlutterError.onError;
      FlutterError.onError = (details) =>
          told.add((details.exception, '${details.context}'));
      try {
        await tester.pumpWidget(shown(1));
        await settleAsync(tester, missTold);
      } finally {
        FlutterError.onError = reported;
      }
      expect(
        [
          for (final (error, doing) in told)
            if (doing.contains('read ahead missed')) error,
        ],
        [missed],
        reason: 'the miss is told, once',
      );

      back();
      // 🗣️A cel that would not read is noted till its content changes (유저
      // 2026-10-16, `UnreadableCels`) — or till it is read again. ↩️One of
      // the room was read at every step till 2026-12-27.
      await tester.pumpWidget(shown(0.75));
      await lendBothClocks(tester, rounds: 2);
      expect(
        onThePage(await shotOf(tester, screen)),
        isNot(fill),
        reason: '⛔premise: noted, it is not read at every step',
      );
      expect(await tester.runAsync(() => cels.readAgain(inked)), isTrue);
      // The stroke's next step: the pen's row at another opacity.
      await tester.pumpWidget(shown(0.5));
      expect(
        await settleAsync(
          tester,
          () => run.pictures.allInHand(treeOf(), frame),
        ),
        isTrue,
        reason: 'LIVENESS: the cel is read',
      );
      await tester.pump();
      expect(
        onThePage(await shotOf(tester, screen)),
        fill,
        reason: 'the frame stands on the cel once it reads',
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
}
