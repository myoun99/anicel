import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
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
import 'package:anicel/src/services/playback/frame_demand.dart' show FrameGhosts;
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart' show StackRun;
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/cels_parked_cold.dart';

/// 🔬Card stroke-tiles-show-another-frames-picture (12-16, the main PC's
/// recording read again on the Surface): after a block of a hand moved to
/// a frame, the frame was shown without the hand — but where a stroke's
/// step was composed, with it. The picture a screen shows is keyed and
/// drawn by the cels it is made of (`FramePictures._drawn`); the body a
/// step is composed into it by stood on every cel in hand; and a cel read
/// as nothing once was noted as drawn of nothing, so the picture of the
/// frame without the hand stood for the frame with it.
///
/// 🗣️관제 12-16: 「① · ② 둘 다 원인 확인을 기다리지 말고 착지로」 — the body
/// stacks the cels its picture is made of, and a cel held at the frame's
/// size that read as nothing once is read again.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);
  const world = Rect.fromLTWH(0, 0, 2.0 * tileSize, 2.0 * tileSize);

  BrushFrameKey celOf(String layer) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: const PictureId.first(FrameId('f')),
  );
  // The cel a block moved to the frame brings, and the row a pen is on.
  final hand = celOf('hand');
  final drawnOn = celOf('drawn-on');
  final cut = Cut(
    id: hand.cutId,
    name: 'Cut',
    duration: 1,
    canvasSize: canvasSize,
    layers: [
      for (final cel in [hand, drawnOn])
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

  /// A cel inked whole, recorded on a canvas of [at].
  BitmapSurface inked({CanvasSize at = canvasSize}) => BitmapSurface(
    canvasSize: at,
    tileSize: tileSize,
    tiles: {
      for (var ty = 0; ty < at.height ~/ tileSize; ty += 1)
        for (var tx = 0; tx < at.width ~/ tileSize; tx += 1)
          TileCoord(x: tx, y: ty): BitmapTile(
            size: tileSize,
            pixels: Uint8List.fromList([
              for (var at = 0; at < tileSize * tileSize; at += 1)
                ...const [0x30, 0x60, 0x90, 0xFF],
            ]),
          ),
    },
  );

  /// The frame's rows: the hand's, where its block stands at the frame,
  /// under the row a pen is on.
  List<CompositeNode<CanvasStackRow>> treeOf({required bool withTheHand}) => [
    if (withTheHand)
      CompositeLeaf<CanvasStackRow>(
        CanvasLayerImageRequest(frameKey: hand, opacity: 1),
      ),
    CompositeLeaf<CanvasStackRow>(
      CanvasActiveLayerRow(opacity: 1, frameKey: drawnOn),
    ),
  ];

  /// A run over the hand parked in the run's room, recorded on a canvas of
  /// [recordedAt], the frame stacked as [tree] says now.
  ({StackRun run, BrushFrameStore cels, LayerFrameImageCache images}) aRun(
    List<CompositeNode<CanvasStackRow>> Function() tree, {
    CanvasSize recordedAt = canvasSize,
  }) {
    final cels = BrushFrameStore();
    parkCold(cels, {hand: inked(at: recordedAt)});
    final images = LayerFrameImageCache(frameStore: cels);
    addTearDown(images.dispose);
    final store = aStoreOfPictures();
    addTearDown(store.dispose);
    final run = runOver(
      images,
      store,
      canvasSize: canvasSize,
      stackOf: (_) => tree(),
    );
    return (run: run, cels: cels, images: images);
  }

  testWidgets('🚨a cel in hand that the picture is made without is no part '
      'of the body a step is composed into the picture by', (tester) async {
    final tree = treeOf(withTheHand: true);
    final (:run, :images, cels: _) = aRun(() => tree);
    await itsToolsOpen(tester, run.pictures.store);
    await tester.runAsync(() => run.pictures.readInStack(tree, frame));
    expect(
      run.pictures.inHand(hand, frame),
      isTrue,
      reason: '⛔premise: in hand',
    );
    final withTheCel = pixelsOfFrame(
      run.pictures.frameAsItStands(tree, frame),
      world,
    );

    // The picture is made without it now.
    images.unreadable.note(hand);

    final body = pixelsOfFrame(
      run.pictures.frameAsItStands(tree, frame),
      world,
    );
    expect(
      body,
      pixelsOfFrame(run.pictures.drawingNow(tree, frame).frame, world),
      reason: 'a step\'s tiles are composed of what the rest is',
    );
    expect(body, isNot(withTheCel), reason: '⛔CONTROL: the cel shows ink');
  });

  // ↩️The key named the cel still, and the making laid nothing, till
  // 2026-12-27 (card one-unread-cel-of-the-runs-room-keeps-its-whole-frame-
  // from-being-made).
  testWidgets('🚨a cel held at the frame\'s size that read as nothing once: '
      'the frame is there without it, under a key that says so — and read '
      'since, the cel is named and drawn', (tester) async {
    final tree = treeOf(withTheHand: true);
    final (:run, :cels, images: _) = aRun(() => tree);
    await itsToolsOpen(tester, run.pictures.store);
    // Its file in the room away a moment — a volume that blinked
    // (`BrushFrameStore._keptBlobOrNull`).
    final park = File(cels.bakedSnapshotForSave().cold[hand]!.filePath);
    final away = park.renameSync('${park.path}.away');
    Object? missed;
    await tester.runAsync(() async {
      try {
        await run.pictures.make(frame, shouldAbort: () => false);
      } on CelUnreadableNow catch (error) {
        missed = error;
      }
    });
    away.renameSync(park.path);

    expect(
      missed,
      isA<CelUnreadableNow>()
          .having((miss) => miss.cel, 'cel', hand)
          .having((miss) => miss.keptIn, 'kept in', CelKeptIn.runsRoom),
      reason: 'the miss is told, and where it was kept',
    );
    final without = run.pictures.keyOfStack(treeOf(withTheHand: false), frame);
    expect(
      run.pictures.keyOfStack(tree, frame),
      without,
      reason: 'the key names no cel its picture is made without',
    );
    expect(run.pictures.has(frame), isTrue, reason: 'and it is there');

    // Whoever reads it: no making is asked, and no one takes a note back.
    expect(cels.bakedSurfaceOrNull(hand), isNotNull);
    await tester.pump();
    final key = run.pictures.keyOfStack(tree, frame);
    expect(key, isNot(without), reason: 'read, the cel is named again');
    expect(
      run.pictures.store.holds(key),
      isFalse,
      reason: 'kept, the picture under that key is made without its cel',
    );

    expect(
      await tester.runAsync(
        () => run.pictures.make(frame, shouldAbort: () => false),
      ),
      isTrue,
      reason: 'LIVENESS: made',
    );
    expect(
      pixelsOfPicture(run.pictures.store.peek(key)!, world),
      isNot(
        pixelsOfFrame(
          run.pictures.drawingNow(treeOf(withTheHand: false), frame).frame,
          world,
        ),
      ),
      reason: 'the cel is drawn',
    );
  });

  testWidgets('a cel held at another canvas size is drawn of nothing, and no '
      'miss: its frame is laid without it', (tester) async {
    final tree = treeOf(withTheHand: true);
    final (:run, cels: _, images: _) = aRun(
      () => tree,
      recordedAt: const CanvasSize(width: tileSize, height: tileSize),
    );
    await itsToolsOpen(tester, run.pictures.store);

    expect(
      await tester.runAsync(
        () => run.pictures.make(frame, shouldAbort: () => false),
      ),
      isTrue,
      reason: 'laid, nothing thrown',
    );
    expect(
      run.pictures.keyOfStack(tree, frame),
      run.pictures.keyOfStack(treeOf(withTheHand: false), frame),
      reason: 'the picture is made without it till a resize reseeds it',
    );
  });
}
