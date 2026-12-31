@Tags(['gpu'])
library;

import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/frame_wait_mark.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/an_effect_sampled.dart';
import '../../helpers/settle_async.dart';

/// 🚨★★★WHAT LANDS WHOLE ON A CEL — a stroke redone, a paste — SHOWS ON ITS
/// OWN FRAME ALONE. Frames that stack alike are one picture, and every empty
/// one stacks alike: what goes into one of them leaves the others the picture
/// they show.
///
/// 🔬검증/서피스 2026-12-31 (card a-stroke-on-a-sheet-runs-on-into-the-next-
/// box), in the app's window: a stroke drawn in the second cell of the
/// conte's paper, undone and redone, stood in the third and the fourth too,
/// and on the canvas.
void main() {
  opensTheEnginesScreens();
  const tileSize = defaultCelTileSize;
  const canvasSize = CanvasSize(width: 2 * tileSize, height: 2 * tileSize);
  final view = CanvasViewport();
  final first = TileCoord(x: 0, y: 0);

  BrushFrameKey celOf(String layer, String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(layer),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final here = celOf('pen', 'here');
  final there = celOf('pen', 'there');
  final lit = celOf('lit', 'lit');

  final cut = Cut(
    id: here.cutId,
    name: 'Cut',
    duration: 2,
    canvasSize: canvasSize,
    layers: [],
  );
  ({Cut cut, int frameIndex, bool paintPaper, FrameGhosts ghosts}) frame(
    int at,
  ) => (
    cut: cut,
    frameIndex: at,
    paintPaper: true,
    ghosts: FrameGhosts.none,
  );

  BitmapSurface inked(int hue) => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      first: BitmapTile(
        size: tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < tileSize * tileSize; at += 1)
            ...at ~/ tileSize ~/ 8 % 2 == 0
                ? [hue, 20, 90, 255]
                : const [0, 0, 0, 0],
        ]),
      ),
    },
  );
  final blank = BitmapSurface(canvasSize: canvasSize, tileSize: tileSize);

  for (final (what, over) in <(String, List<CompositeNode<CanvasStackRow>>)>[
    ('a page of nothing', const []),
    (
      'a page under a row that wears a lens blur',
      [
        CompositeLeaf(
          CanvasLayerImageRequest(
            frameKey: lit,
            opacity: 1,
            effects: [fx(EffectKind.cameraLensBlur, const {'blurRadius': 5})],
          ),
        ),
      ],
    ),
  ]) {
    testWidgets('🎯$what, shown by two screens at two frames: a stroke redone '
        'at the one leaves the other as it was, and again undone', (
      tester,
    ) async {
      List<CompositeNode<CanvasStackRow>> nodesOf(BrushFrameKey cel) => [
        CompositeLeaf(CanvasActiveLayerRow(opacity: 1, frameKey: cel)),
        ...over,
      ];
      final cels = BrushFrameStore();
      cels.storeBakedSurface(lit, inked(200));
      final images = LayerFrameImageCache(frameStore: cels);
      addTearDown(images.dispose);
      final store = StoreTellingItsWrites();
      addTearDown(store.dispose);
      final run = runOver(
        images,
        store,
        canvasSize: canvasSize,
        stackOf: (picture) => nodesOf(picture.frameIndex == 0 ? here : there),
      );
      final overlay = ActiveStrokeOverlayModel(tileSize: tileSize);
      addTearDown(overlay.dispose);
      final (one, other) = (GlobalKey(), GlobalKey());

      Widget screen(GlobalKey key, int at, BitmapSurface surface) =>
          RepaintBoundary(
            key: key,
            child: ClipRect(
              child: Container(
                width: canvasSize.width / 2,
                height: canvasSize.height / 2,
                color: const Color(0xFF203040),
                child: standingOn(
                  run,
                  key: ValueKey(at),
                  picture: frame(at),
                  nodes: nodesOf(at == 0 ? here : there),
                  viewport: view,
                  live: (
                    activeSurfacePainter: BitmapSurfacePainter(
                      surface: surface,
                      overlayModel: at == 0
                          ? overlay
                          : ActiveStrokeOverlayModel(tileSize: tileSize),
                      showTransparentBackground: false,
                      lineage: (at == 0 ? here : there).cel,
                    ),
                    floatOverlay: null,
                    liftedRows: const {},
                  ),
                ),
              ),
            ),
          );

      Future<void> show(BitmapSurface atHere) async {
        await tester.pumpWidget(
          MaterialApp(
            home: FrameWaitPlace(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [screen(one, 0, atHere), screen(other, 1, blank)],
              ),
            ),
          ),
        );
        await lendBothClocks(tester, rounds: 6);
      }

      /// The cel at the first frame is [surface] from here on, as an undo and
      /// a redo have it: no stroke in hand.
      Future<void> lands(
        BitmapSurface surface, {
        bool toldFirst = false,
      }) async {
        cels.storeBakedSurface(here, surface);
        cels.markCelEdited(here);
        if (toldFirst) {
          (run.landings as ValueNotifier<int>).value += 1;
          await tester.pump();
        }
        await show(surface);
      }

      await show(blank);
      final shared = run.pictures.keyOfStack(nodesOf(here), frame(0));
      expect(
        run.pictures.keyOfStack(nodesOf(there), frame(1)),
        shared,
        reason: '⛔premise: the two stack alike',
      );
      expect(
        await settleAsync(tester, () => store.bytesOf(shared) != null),
        isTrue,
        reason: 'LIVENESS: their picture is made',
      );
      await lendBothClocks(tester, rounds: 4);
      final before = await shotOf(tester, other);
      expect(
        differences(await shotOf(tester, one), before),
        isEmpty,
        reason: '⛔premise: they show the same',
      );

      for (final (round, toldFirst) in [
        ('redone', false),
        ('redone, a picture landing before the cel is handed', true),
      ]) {
        await lands(inked(40), toldFirst: toldFirst);
        final drawn = run.pictures.keyOfStack(nodesOf(here), frame(0));
        expect(drawn, isNot(shared), reason: '⛔premise');
        expect(
          await settleAsync(tester, () => store.bytesOf(drawn) != null),
          isTrue,
          reason: 'LIVENESS: $round, its frame has its picture',
        );
        await lendBothClocks(tester, rounds: 4);
        expect(
          differences(await shotOf(tester, other), before),
          isEmpty,
          reason: '$round: the other frame',
        );
        expect(
          differences(await shotOf(tester, one), before),
          isNotEmpty,
          reason: '$round: its own',
        );

        await lands(blank);
        await lendBothClocks(tester, rounds: 4);
        expect(
          differences(await shotOf(tester, one), before),
          isEmpty,
          reason: '$round, and undone',
        );
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
