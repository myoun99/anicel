import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportLayerFx;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/no_guides_laid.dart';

/// The renderer must consume the store's VALID display cache read-only (the
/// editing coordinator donates the session surface on every commit) instead
/// of replaying the frame's whole command list — the storyboard-thumbnail
/// replay after each stroke was a main part of the post-stroke UI freeze.
void main() {
  testWidgets('renderCelGroup reads the valid display cache and only replays '
      'commands when it is dirty', (tester) async {
    await tester.runAsync(() async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      final cut = session.requireActiveCut;
      final layer = cut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      final frame = Frame(
        id: const FrameId('cel-frame'),
        duration: 1,
      );
      final frameKey = session.brushFrameKeyForCut(
        cut,
        layer.id,
        PictureId.first(frame.id),
      );

      // Real drawing content: one BLACK stroke committed into the session's
      // store (a replay of the commands can only ever produce black).
      BrushFrameEditingCoordinator(
        initialFrameKey: frameKey,
        frameStore: session.renderCaches.brushFrameStore,
        sessionStore: BrushFrameEditSessionStore(canvasSize: cut.canvasSize),
        historyPolicy: const BrushHistoryPolicy(),
      ).commitSourceStroke(
        sourceDabs: [
          BrushDab(
            center: CanvasPoint(x: 4, y: 4),
            color: 0xFF000000,
            size: 4,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: 0,
          ),
        ],
      );
      // Tamper the (valid) display cache with a RED sentinel pixel at (0,0):
      // reading the cache shows red, the baked truth cannot.
      const tile = defaultCelTileSize;
      final sentinelPixels = Uint8List(tile * tile * 4);
      sentinelPixels[0] = 255;
      sentinelPixels[3] = 255;
      session.renderCaches.brushFrameStore.storeRebuiltDisplayCache(
        key: frameKey,
        previewSurface: BitmapSurface(
          canvasSize: cut.canvasSize,
          tileSize: tile,
        ).putTiles([
          (
            coord: TileCoord(x: 0, y: 0),
            tile: BitmapTile(
              size: tile,
              pixels: sentinelPixels,
            ),
          ),
        ]),
      );

      Future<ByteData> renderedBytes() async {
        // A cel is exported as its label group — here a base with no
        // members, rendered at canvas size so pixel (0,0) stays pixel (0,0),
        // on a transparent ground so an empty pixel reads alpha 0.
        final image =
            await ExportFrameRenderer(
              session: session,
              ground: const ui.Color(0x00000000),
            ).renderCelGroup(
              ExportCelGroupTask(
                cut: cut,
                baseLayer: layer,
                members: [layer],
                memberFrames: [frame],
                baseFrame: frame,
                celName: '1',
                fileName: 'cel.png',
              ),
              ExportSizeMode.canvas,
              guideColor: noGuidesLaid,
            );
        final bytes = await image!.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!;
      }

      final fromCache = await renderedBytes();
      expect(fromCache.getUint8(0), 255, reason: 'red sentinel = cache read');
      expect(fromCache.getUint8(1), 0);
      expect(fromCache.getUint8(2), 0);

      // A store-level edit mark dirties the cache WITHOUT donating — the
      // renderer must then fall back to the BAKED truth (R19 P3b: no
      // replay exists): the black stroke reappears, the sentinel is gone.
      session.renderCaches.brushFrameStore.markCelEdited(frameKey);
      expect(
        session.renderCaches.brushFrameStore
            .displayCacheOrNull(frameKey)!
            .dirty,
        isTrue,
      );

      final baked = await renderedBytes();
      expect(baked.getUint8(3), 0, reason: 'sentinel gone — cache skipped');
      final strokeOffset = (4 * cut.canvasSize.width + 4) * 4;
      expect(
        baked.getUint8(strokeOffset + 3),
        greaterThan(0),
        reason: 'the black stroke comes back from the baked truth',
      );
    });
    await tester.pumpAndSettle();
  });

  testWidgets("renderComposite honors the dialog's Apply-layer-FX master "
      'toggle (R4 new-feature 1)', (tester) async {
    await tester.runAsync(() async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      // A real exposed frame at 0 carrying one BLACK stroke.
      session.createDrawingAtCurrentFrame();
      var cut = session.requireActiveCut;
      final layer = cut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      final frame = layer.frames.single;
      final frameKey = session.brushFrameKeyForCut(
        cut,
        layer.id,
        PictureId.first(frame.id),
      );
      BrushFrameEditingCoordinator(
        initialFrameKey: frameKey,
        frameStore: session.renderCaches.brushFrameStore,
        sessionStore: BrushFrameEditSessionStore(canvasSize: cut.canvasSize),
        historyPolicy: const BrushHistoryPolicy(),
      ).commitSourceStroke(
        sourceDabs: [
          BrushDab(
            center: CanvasPoint(x: 4, y: 4),
            color: 0xFF000000,
            size: 4,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: 0,
          ),
        ],
      );
      // Animated opacity 0 at frame 0: the layer's FX hide it entirely.
      session.laneVerbs.updateLayerTransformTrack(
        layer.id,
        TransformTrack.empty().copyWith(
          opacity: PropertyTrack<double>().withKey(0, 0),
        ),
      );
      cut = session.requireActiveCut;

      Future<int> strokeRedChannel(ExportLayerFx fx) async {
        final image =
            await ExportFrameRenderer(
              session: session,
              layerFx: fx,
            ).renderComposite(
              ExportFrameTask(cut: cut, frameIndex: 0),
              ExportSizeMode.canvas,
            );
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        final offset = (4 * cut.canvasSize.width + 4) * 4;
        return bytes!.getUint8(offset);
      }

      // FX applied (default): the animated opacity blanks the layer — the
      // white paper shows through.
      expect(await strokeRedChannel(ExportLayerFx.on), 255);
      // FX bypassed — the transform with the rest under 기본만 켬 (I-65-Q3:
      // 「트랜스폼 포함해서 나머지 끄는것」): the raw layer at its static
      // opacity, a black stroke.
      expect(await strokeRedChannel(ExportLayerFx.basic), lessThan(128));
      expect(await strokeRedChannel(ExportLayerFx.off), lessThan(128));
    });
    await tester.pumpAndSettle();
  });

  // I-127: the export window takes the editor's undo, so the film changes
  // under the renderers its preview keeps.
  testWidgets('🚨a renderer draws a cut as it is NOW — the cut changed '
      'under it is drawn changed, not as it was first drawn', (tester) async {
    await tester.runAsync(() async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      session.createDrawingAtCurrentFrame();
      final layer = session.requireActiveCut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      final frame = layer.frames.single;
      final cut = session.requireActiveCut;
      BrushFrameEditingCoordinator(
        initialFrameKey: session.brushFrameKeyForCut(
          cut,
          layer.id,
          PictureId.first(frame.id),
        ),
        frameStore: session.renderCaches.brushFrameStore,
        sessionStore: BrushFrameEditSessionStore(canvasSize: cut.canvasSize),
        historyPolicy: const BrushHistoryPolicy(),
      ).commitSourceStroke(
        sourceDabs: [
          BrushDab(
            center: CanvasPoint(x: 4, y: 4),
            color: 0xFF000000,
            size: 4,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: 0,
          ),
        ],
      );
      final renderer = ExportFrameRenderer(
        session: session,
        layerFx: ExportLayerFx.on,
      );

      Future<int> strokeRedChannel() async {
        final now = session.requireActiveCut;
        final image = await renderer.renderComposite(
          ExportFrameTask(cut: now, frameIndex: 0),
          ExportSizeMode.canvas,
        );
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.getUint8((4 * now.canvasSize.width + 4) * 4);
      }

      expect(await strokeRedChannel(), lessThan(128), reason: 'premise');
      // The layer's FX now blank it at frame 0.
      session.laneVerbs.updateLayerTransformTrack(
        layer.id,
        TransformTrack.empty().copyWith(
          opacity: PropertyTrack<double>().withKey(0, 0),
        ),
      );
      expect(await strokeRedChannel(), 255);
      renderer.dispose();
    });
    await tester.pumpAndSettle();
  });

  testWidgets('R6: a delivery CEL is raw artwork — the effect chain obeys '
      'the same fx gates the composite does', (tester) async {
    await tester.runAsync(() async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      var cut = session.requireActiveCut;
      final layer = cut.layers.firstWhere(
        (candidate) => candidate.kind == LayerKind.animation,
      );
      final frame = Frame(
        id: const FrameId('cel-frame'),
        duration: 1,
      );
      // One mid-grey pixel at (4,4), parked cold in the store as a kept cel
      // is.
      const tile = defaultCelTileSize;
      final pixels = Uint8List(tile * tile * 4);
      final offset = (4 * cut.canvasSize.width + 4) * 4;
      const tileOffset = (4 * tile + 4) * 4;
      pixels[tileOffset] = 0x80;
      pixels[tileOffset + 1] = 0x80;
      pixels[tileOffset + 2] = 0x80;
      pixels[tileOffset + 3] = 255;
      parkCold(session.renderCaches.brushFrameStore, {
        session.brushFrameKeyForCut(
          cut,
          layer.id,
          PictureId.first(frame.id),
        ): BitmapSurface(
          canvasSize: cut.canvasSize,
          tileSize: tile,
        ).putTiles([
          (
            coord: TileCoord(x: 0, y: 0),
            tile: BitmapTile(size: tile, pixels: pixels),
          ),
        ]),
      });
      session.effectsAndFx.updateLayerEffects(layer.id, [
        LayerEffect(
          id: const EffectId('fx'),
          kind: EffectKind.brightnessContrast,
          parameters: {'brightness': EffectParameter(value: 60)},
        ),
      ]);
      cut = session.requireActiveCut;
      final member = cut.layers.firstWhere(
        (candidate) => candidate.id == layer.id,
      );

      Future<int> celGrey(ExportLayerFx fx) async {
        final image =
            await ExportFrameRenderer(
              session: session,
              layerFx: fx,
            ).renderCelGroup(
              ExportCelGroupTask(
                cut: cut,
                baseLayer: member,
                members: [member],
                memberFrames: [frame],
                baseFrame: frame,
                celName: 'A1',
                fileName: 'A1.png',
              ),
              ExportSizeMode.canvas,
              guideColor: noGuidesLaid,
            );
        final bytes = await image!.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.getUint8(offset);
      }

      // With the tab's FX off — or keeping the basic links alone, which a
      // filter is not — the cel is the raw artwork.
      expect(await celGrey(ExportLayerFx.off), closeTo(0x80, 2));
      expect(await celGrey(ExportLayerFx.basic), closeTo(0x80, 2));
      // With FX on, the same call filters — so the choice is what decides,
      // not an accident of the code path.
      expect(await celGrey(ExportLayerFx.on), greaterThan(0x80 + 100));
    });
    await tester.pumpAndSettle();
  });

  testWidgets('a cel is sampled where it FIRST SHOWS on the row it is '
      'composited from — its effects at that frame, not at the cut\'s '
      'first (F-300: the row is the showing cut\'s)', (tester) async {
    await tester.runAsync(() async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      var cut = session.requireActiveCut;
      final layer = cut.layers.firstWhere(
        (candidate) => candidate.kind == LayerKind.animation,
      );
      final frame = Frame(
        id: const FrameId('cel-frame'),
        duration: 1,
      );
      // One mid-grey pixel at (4,4), parked cold in the store.
      const tile = defaultCelTileSize;
      final pixels = Uint8List(tile * tile * 4);
      final offset = (4 * cut.canvasSize.width + 4) * 4;
      const tileOffset = (4 * tile + 4) * 4;
      pixels[tileOffset] = 0x80;
      pixels[tileOffset + 1] = 0x80;
      pixels[tileOffset + 2] = 0x80;
      pixels[tileOffset + 3] = 255;
      parkCold(session.renderCaches.brushFrameStore, {
        session.brushFrameKeyForCut(
          cut,
          layer.id,
          PictureId.first(frame.id),
        ): BitmapSurface(
          canvasSize: cut.canvasSize,
          tileSize: tile,
        ).putTiles([
          (
            coord: TileCoord(x: 0, y: 0),
            tile: BitmapTile(size: tile, pixels: pixels),
          ),
        ]),
      });
      // Brightness keyed: none on the cut's first frame, +60 on its third.
      session.effectsAndFx.updateLayerEffects(layer.id, [
        LayerEffect(
          id: const EffectId('fx'),
          kind: EffectKind.brightnessContrast,
          parameters: {
            'brightness': EffectParameter(
              track: PropertyTrack<double>().withKey(0, 0).withKey(2, 60),
            ),
          },
        ),
      ]);
      cut = session.requireActiveCut;
      final row = cut.layers.firstWhere(
        (candidate) => candidate.id == layer.id,
      );

      /// The cel's grey as the row shows the cel first on [firstShown].
      Future<int> celGrey({required int firstShown}) async {
        final axis = row.copyWith(
          frames: [frame],
          timeline: {
            firstShown: TimelineExposure.drawing(frame.id, length: 1),
          },
        );
        final task = ExportCelGroupTask(
          cut: cut,
          baseLayer: axis,
          members: [axis],
          memberFrames: [frame],
          baseFrame: frame,
          celName: 'A1',
          fileName: 'A1.png',
        );
        expect(celGroupFirstExposure(task), firstShown);
        final image = await ExportFrameRenderer(
          session: session,
        ).renderCelGroup(
          task,
          ExportSizeMode.canvas,
          guideColor: noGuidesLaid,
        );
        final bytes = await image!.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        image.dispose();
        return bytes!.getUint8(offset);
      }

      expect(await celGrey(firstShown: 0), closeTo(0x80, 2));
      expect(await celGrey(firstShown: 2), greaterThan(0x80 + 100));
    });
    await tester.pumpAndSettle();
  });
}
