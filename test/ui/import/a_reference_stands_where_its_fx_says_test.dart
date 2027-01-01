// A REFERENCE STANDS WHERE ITS REFERENCE FX SAYS (I-68). 🗣️유저 2026-10-04:
// 「처음에 용지 세팅하고나서 오른쪽으로 캔버스 크기 늘리고나서, 용지
// 스위칭하려고 배치하면 캔버스 중앙에 배치되는데 … 구조적,근본적인 해결」;
// 10-10: 「담는값은 변형도구랑 같은거 공유 … 해상도가 달라도 같은크기로
// 겹치지않게 … 배치된 값, 원본값 유지」 · 캔버스 크기 변경 「가」(기준점대로).
//
// The pose a placement starts a file's picture at is the reference's own:
// the canvas growing afterwards moves it with the drawings, and a file
// swapped in stands at it over ITS pixels. The file itself is laid 1:1 on
// the cels — a PDF's page at its own size — and the canvas stands it where
// the fx does (F-374-Q1 · Q5: 「놓을때 100%인걸 놓기만 하면 됨」); a movie,
// decoded as it is shown, is laid there too. Rasterizing keeps the move as
// the row's own keys (Q3); where its transform cannot carry them the cels
// take the picture where the row shows it (Q7 「①은 스위치를 켜고 키로,
// ②③만 굽는다」). ↩️The file was laid at the fit, and again where the fx
// stood still — a GIF's frames and a PDF's pages too (10-10 「가」).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_mount.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/reference_swap.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart';
import 'package:anicel/src/services/commands/link_mirror.dart'
    show linkCounterpartIn, linkedCutSiblings;
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/services/import/cel_picture.dart'
    show debugPictureSideLimit;
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show picturePlacement;
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/services/project_lookup.dart'
    show layerAnywhereOrNull, requireCut, requireCutPosition, requireLayer;
import 'package:anicel/src/services/reference_move_carried.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart' show ExportFrameTask;
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart'
    show PropertyLaneRow, laneGroupKey;
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_provider.dart';

import '../../helpers/cel_text_fixture.dart' show pixelOf;
import '../../helpers/checker_sampling.dart';
import '../../helpers/fake_pdf_document.dart';
import '../../helpers/fake_video_backend.dart';
import '../../helpers/pill_row_clipboard.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/three_frame_gif.dart';

/// Cel [index] of [row] as the store holds it baked.
BitmapSurface? celOf(EditorSessionManager s, Layer row, int index) =>
    s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        row.id,
        PictureId.first(row.frames[index].id),
      ),
    );

/// The colour [surface] holds at canvas pixel ([x], [y]), as straight RGBA.
List<int>? colourAt(BitmapSurface? surface, int x, int y) {
  if (surface == null) {
    return null;
  }
  final size = surface.tileSize;
  return pixelOf(
    surface,
    TileCoord.fromPixel(pixelX: x, pixelY: y, tileSize: size),
    x % size,
    y % size,
  );
}

/// A redraw the file did not give: it lacks [picture], counted from 0.
Matcher lacks(int picture) => isA<ReferenceLacksPicture>().having(
  (answer) => answer.picture,
  'picture',
  picture,
);

/// [colour] as the straight RGBA a surface reads back.
List<int> rgbaOf(ui.Color colour) {
  final argb = colour.toARGB32();
  return [(argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF, argb >>> 24];
}


/// Where [surface]'s ink lies on the canvas, or null when it holds none.
ui.Rect? inkOf(BitmapSurface? surface) {
  if (surface == null) {
    return null;
  }
  final box = bitmapSurfaceContentBounds(surface);
  return box == null
      ? null
      : ui.Rect.fromLTRB(
          box.left.toDouble(),
          box.top.toDouble(),
          box.rightExclusive.toDouble(),
          box.bottomExclusive.toDouble(),
        );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A row's own transform at half its height: under a picture its fx turns
  /// other than by a quarter, a shear no pose of the row's makes.
  final squashed = TransformTrack.empty().copyWith(
    scale: PropertyTrack<CanvasPoint>().withKey(0, CanvasPoint(x: 1, y: 0.5)),
  );

  group('a fit is where a pose STARTS', () {
    const picture = CanvasSize(width: 200, height: 100);
    const canvas = CanvasSize(width: 400, height: 400);

    ui.Rect laid(MediaFitMode fit) {
      final placement = picturePlacement(
        fitPose(picture: picture, canvas: canvas, fit: fit),
        picture,
      );
      final topLeft = placement.apply(CanvasPoint(x: 0, y: 0));
      final bottomRight = placement.apply(CanvasPoint(x: 200, y: 100));
      return ui.Rect.fromLTRB(
        topLeft.x,
        topLeft.y,
        bottomRight.x,
        bottomRight.y,
      );
    }

    test('contain letterboxes, stretch fills, none is 1:1 — each centred',
        () {
      expect(
        laid(MediaFitMode.contain),
        const ui.Rect.fromLTRB(0, 100, 400, 300),
      );
      expect(
        laid(MediaFitMode.stretch),
        const ui.Rect.fromLTRB(0, 0, 400, 400),
      );
      expect(
        laid(MediaFitMode.none),
        const ui.Rect.fromLTRB(100, 150, 300, 250),
      );
    });

    test('1:1 stands a picture an odd number of pixels off the canvas\'s '
        'size on whole pixels — copied, never resampled half a pixel over',
        () {
      const odd = CanvasSize(width: 101, height: 61);

      expect(
        picturePlacement(
          fitPose(picture: odd, canvas: canvas, fit: MediaFitMode.none),
          odd,
        ).apply(CanvasPoint(x: 0, y: 0)),
        CanvasPoint(x: 150, y: 170),
      );
    });

    test('a picture with no pixels stands 1:1 — it has no size to fit', () {
      expect(
        fitPose(
          picture: const CanvasSize(width: 0, height: 10),
          canvas: canvas,
          fit: MediaFitMode.stretch,
        ),
        TransformPose(center: CanvasPoint(x: 200, y: 200)),
      );
    });
  });

  group('a paper', () {
    late Directory tempDir;
    late String red;
    late String blue;
    late String blueTwice;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anicel-i68-paper');
    });

    tearDown(() => deleteTempQuietly(tempDir));

    /// A session with a red [width]×[height] paper placed 1:1 as a
    /// reference on the default 2340×1654 canvas — its middle at
    /// (1170, 827). [paper] writes another picture to place instead.
    Future<(EditorSessionManager, Layer)> placed(
      WidgetTester tester, {
      int width = 100,
      int height = 60,
      Future<String> Function()? paper,
    }) async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.playbackRig.prerenderScheduler.beginInputHold();
      await tester.runAsync(() async {
        red = await writeSolidPng(
          tempDir,
          'red.png',
          width: width,
          height: height,
          rgba: 0xFF0000FF,
        );
        blue = await writeSolidPng(
          tempDir,
          'blue.png',
          width: 100,
          height: 60,
          rgba: 0x0000FFFF,
        );
        blueTwice = await writeSolidPng(
          tempDir,
          'blue2x.png',
          width: 200,
          height: 120,
          rgba: 0x0000FFFF,
        );
        expect(
          await s.importDoors.importImageFile(
            path: await paper?.call() ?? red,
            destination: ImportDestination.activeCutLayer,
            copyIntoProject: false,
            fit: MediaFitMode.none,
          ),
          isTrue,
        );
      });
      final row = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.mediaReference != null,
      );
      return (s, row);
    }

    /// Where the cel [row] shows at frame 0 holds ink, as the store holds it.
    ui.Rect? shown(EditorSessionManager s, Layer row) {
      final cut = s.requireActiveCut;
      return inkOf(
        s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
          s.brushFrameKeyForCut(
            cut,
            row.id,
            PictureId.first(exposedFrameIdAt(row.timeline, 0)!),
          ),
        ),
      );
    }

    Layer rowOf(EditorSessionManager s, Layer row) => s.layerById(row.id)!;

    testWidgets('🎯the canvas grows to the right, and a paper swapped in '
        'afterwards stands where the first one stood — not in the middle of '
        'the canvas it grew to', (tester) async {
      final (s, row) = await placed(tester);
      expect(shown(s, row), const ui.Rect.fromLTRB(1120, 797, 1220, 857));

      s.cutVerbs.resizeActiveCutCanvas(
        const CanvasSize(width: 2940, height: 1654),
        anchor: CanvasResizeAnchor.centerLeft,
      );
      expect(
        rowOf(s, row).mediaReference!.pose.center,
        CanvasPoint(x: 1170, y: 827),
        reason: 'pinned left: the paper did not move',
      );

      expect(
        await tester.runAsync(
          () => s.importDoors.swapReference(layerIds: [row.id], path: blue),
        ),
        [isA<ReferenceLaid>()],
      );
      expect(
        shown(s, row),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: 'where red stood — the canvas\'s new middle is x 1470',
      );
    });

    testWidgets('grown to the LEFT, the paper moves with the drawings — and '
        'the one swapped in afterwards stands where it moved to',
        (tester) async {
      final (s, row) = await placed(tester);

      s.cutVerbs.resizeActiveCutCanvas(
        const CanvasSize(width: 2940, height: 1654),
        anchor: CanvasResizeAnchor.centerRight,
      );
      expect(shown(s, row), const ui.Rect.fromLTRB(1720, 797, 1820, 857));
      expect(
        rowOf(s, row).mediaReference!.pose.center,
        CanvasPoint(x: 1770, y: 827),
        reason: 'the content offset (600), not the canvas middle\'s (300)',
      );

      await tester.runAsync(
        () => s.importDoors.swapReference(layerIds: [row.id], path: blue),
      );
      expect(shown(s, row), const ui.Rect.fromLTRB(1720, 797, 1820, 857));
    });

    testWidgets('a paper of another resolution stands at ITS size — the same '
        'pose over its own pixels, not fitted to the old one\'s rect',
        (tester) async {
      final (s, row) = await placed(tester);

      await tester.runAsync(
        () => s.importDoors.swapReference(layerIds: [row.id], path: blueTwice),
      );

      expect(shown(s, row), const ui.Rect.fromLTRB(1070, 767, 1270, 887));
      expect(
        rowOf(s, row).mediaReference!.pictureSize,
        const CanvasSize(width: 200, height: 120),
        reason: 'the size the row shows is the new file\'s',
      );
    });

    // 🗣️H86 (유저 2026-11-26): 「셀 출력시 용지, 지금 참조fx로 위치옮기고
    // 래스터라이즈하면 변형fx로 키 만들어서 이전위치에 두는데 그게아니라
    // 그림자체를 그곳에 두개하면 변형fx로 억지로 키 만들필요도없잖아. 키
    // 없이 되잖아.」
    testWidgets('🎯rasterizing a paper its reference fx moved and left '
        'standing bakes the picture where it stands — no key, the keyed '
        'door leaves it — and ONE undo gives the reference back (H86 — '
        '↩️F-374-Q3 keyed it where it was laid)', (tester) async {
      final (s, row) = await placed(tester);
      s.laneVerbs.setLaneValueAt(
        row.id,
        referencePositionLaneId,
        0,
        '1200, 827',
        frameIsGlobal: false,
        description: 'Edit Position',
        scaleLinked: false,
      );
      final standing = rowOf(s, row);

      s.editingCanvas.rasterizeLayerReferences([row.id]);
      expect(rowOf(s, row), standing, reason: 'not the keyed door\'s');
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isTrue,
      );

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(
        shown(s, baked),
        const ui.Rect.fromLTRB(1150, 797, 1250, 857),
        reason: 'the cel as the row showed it',
      );
      expect(baked.transformTrack.isEmpty, isTrue, reason: 'no key');

      s.undo();
      expect(rowOf(s, row).mediaReference, isNotNull);
      expect(rowOf(s, row).transformTrack.isEmpty, isTrue);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('rasterizing keeps a paper its reference fx MOVES where the fx '
        'stands it — the move the row\'s own Position keys now (F-374-Q3 · '
        'H86-Q1 「지금대로」) — and ONE undo gives the reference back', (
      tester,
    ) async {
      final (s, row) = await placed(tester);
      s.cutCommandCoordinator.updateLayerReferenceFx(
        layerId: row.id,
        fx: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 1200, y: 827))
              .withKey(12, CanvasPoint(x: 1260, y: 827)),
        ),
      );

      s.editingCanvas.rasterizeLayerReferences([row.id]);

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(
        shown(s, baked),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: 'the cel as the file was laid on it',
      );
      expect(
        baked.transformTrack.position.keys.map(
          (frame, key) => MapEntry(frame, key.value),
        ),
        {0: CanvasPoint(x: 1200, y: 827), 12: CanvasPoint(x: 1260, y: 827)},
      );
      expect(
        layerPlacementAt(
          cut: s.requireActiveCut,
          layer: baked,
          frameIndex: 0,
        )!.apply(CanvasPoint(x: 1120, y: 797)),
        CanvasPoint(x: 1150, y: 797),
      );

      s.undo();
      expect(rowOf(s, row).mediaReference, isNotNull);
      expect(rowOf(s, row).transformTrack.isEmpty, isTrue);
      await tester.pump(const Duration(minutes: 1));
    });

    /// [row]'s own transform written as [track], its reference fx as [fx].
    void posed(
      EditorSessionManager s,
      Layer row, {
      TransformTrack? track,
      TransformTrack? fx,
    }) {
      final coordinator = s.cutCommandCoordinator;
      if (track != null) {
        coordinator.updateLayerTransformTrack(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
          transformTrack: track,
        );
      }
      if (fx != null) {
        coordinator.updateLayerReferenceFx(layerId: row.id, fx: fx);
      }
    }

    ReferenceMoveCarried wayOf(EditorSessionManager s, Layer row) => s
        .cutCommandCoordinator
        .referenceLetGoOf(cutId: s.requireActiveCut.id, layerId: row.id);

    /// A way whose cels take the picture where the uses show it.
    final bakes = isA<ReferenceMoveCarried>().having(
      (way) => way.bakes,
      'bakes',
      isTrue,
    );

    final turnedOnce = TransformTrack.empty().copyWith(
      rotation: PropertyTrack<double>().withKey(0, 30),
    );
    final halved = TransformTrack.empty().copyWith(
      scale: PropertyTrack<CanvasPoint>().withKey(
        0,
        CanvasPoint(x: 0.5, y: 0.5),
      ),
    );

    /// [row] attached above the cut's drawing: an attach row, which stands
    /// where its base's transform puts it.
    void attachToTheDrawing(EditorSessionManager s, Layer row) {
      final base = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      s.cutCommandCoordinator.setLayerAttachment(
        cutId: s.requireActiveCut.id,
        attach: LayerAttachDrop(
          mounts: [
            (
              layerId: row.id,
              baseId: base.id,
              placement: AttachedPlacement.above,
            ),
          ],
        ),
      );
    }

    /// [row] riding a row the cut no longer holds, on a timing of its own:
    /// an attach row whose base is gone, which stands where its own
    /// transform and its own reference fx put it while its lanes are its
    /// base's — a move no key of its own can carry, so its cels take it.
    /// ↩️It rode the cut's drawing, until a row riding a base it has wore
    /// none of its own reference fx (🗣️attach-rows-lose-the-base-move-when-
    /// it-bakes-Q4).
    void rideAGoneRow(EditorSessionManager s, Layer row) =>
        s.cutCommandCoordinator.repository.updateLayer(
          layerId: row.id,
          update: (layer) => layer.copyWith(
            attachedToLayerId: const LayerId('gone'),
            attachedMode: AttachedMode.free,
          ),
        );

    testWidgets('a key the fx named keeps its name on the row — the row\'s '
        'own key of that name is one the move replaces', (tester) async {
      final (s, row) = await placed(tester);
      PropertyTrack<CanvasPoint> up(double x) => PropertyTrack(
        keys: {0: PropertyKey(CanvasPoint(x: x, y: 827), name: 'up')},
      );
      posed(
        s,
        row,
        track: TransformTrack.empty().copyWith(position: up(1170)),
        fx: TransformTrack.empty().copyWith(
          position: up(1200).withKey(12, CanvasPoint(x: 1260, y: 827)),
        ),
      );

      s.editingCanvas.rasterizeLayerReferences([row.id]);

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(baked.transformTrack.position.keys[0]!.name, 'up');
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯① a row whose transform is switched off: rasterizing '
        'turns it on and the move is its keys — the keys it kept while it '
        'showed nothing are gone, and ONE undo gives all of it back '
        '(F-374-Q7)', (tester) async {
      final (s, row) = await placed(tester);
      posed(
        s,
        row,
        track: TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>().withKey(0, 45),
        ),
      );
      s.effectsAndFx.setLayerTransformFx(row.id, enabled: false);
      posed(
        s,
        row,
        fx: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 1200, y: 827))
              .withKey(12, CanvasPoint(x: 1260, y: 827)),
        ),
      );

      s.editingCanvas.rasterizeLayerReferences([row.id]);

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(baked.transformEnabled, isTrue);
      expect(
        baked.transformTrack.position.keys.map(
          (frame, key) => MapEntry(frame, key.value),
        ),
        {0: CanvasPoint(x: 1200, y: 827), 12: CanvasPoint(x: 1260, y: 827)},
      );
      expect(baked.transformTrack.rotation.isEmpty, isTrue);
      expect(shown(s, baked), const ui.Rect.fromLTRB(1120, 797, 1220, 857));

      s.undo();
      final back = rowOf(s, row);
      expect(back.mediaReference, isNotNull);
      expect(back.transformEnabled, isFalse);
      expect(back.transformTrack.rotation.keys.keys, [0]);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯③ a row scaled unevenly under a paper turned 30° would '
        'shear it: the cel takes the picture where the row shows it, IN '
        'PLACE, the row\'s transform as it was — and ONE undo gives the '
        'picture and the reference back (F-374-Q7)', (tester) async {
      final (s, row) = await placed(tester);
      posed(s, row, track: squashed, fx: turnedOnce);
      expect(wayOf(s, row), bakes);
      final cel = rowOf(s, row).frames.single.id;

      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isTrue,
      );

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(baked.frames.single.id, cel, reason: 'the same cel, in place');
      expect(baked.transformTrack, squashed);
      // 100×60 turned 30° about (1170, 827): 116.6 × 102 across.
      final ink = shown(s, baked)!;
      expect(ink.left, closeTo(1111.7, 1.5));
      expect(ink.top, closeTo(776, 1.5));
      expect(ink.right, closeTo(1228.3, 1.5));
      expect(ink.bottom, closeTo(878, 1.5));
      final surface = celOf(s, baked, 0);
      expect(colourAt(surface, 1170, 827), [255, 0, 0, 255]);
      expect(
        (colourAt(surface, 1121, 798) ?? const [0, 0, 0, 0])[3],
        0,
        reason: 'where the corner was laid, nothing now',
      );

      s.undo();
      expect(rowOf(s, row).mediaReference, isNotNull);
      expect(shown(s, row), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a row changed while its cels are drawn is left as it is now '
        '— the bake takes nothing', (tester) async {
      final (s, row) = await placed(tester);
      posed(s, row, track: squashed, fx: turnedOnce);
      final turnedTwice = TransformTrack.empty().copyWith(
        rotation: PropertyTrack<double>().withKey(0, 60),
      );

      final baked = await tester.runAsync(() {
        final bake = s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        );
        // Lands while the cels are being drawn.
        posed(s, row, fx: turnedTwice);
        return bake;
      });

      expect(baked, isFalse);
      final now = rowOf(s, row);
      expect(now.mediaReference!.fx, turnedTwice);
      expect(shown(s, now), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('② an attach row wears none of its own reference fx: it '
        'stands where its file is laid, and lets go of it so — its cel as '
        'it was (🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4 「어태치줄의 '
        '참조fx는없앰」 · ↩️its cel took the picture where its fx stood it)', (
      tester,
    ) async {
      final (s, row) = await placed(tester);
      attachToTheDrawing(s, row);
      posed(s, row, fx: halved);
      expect(isAttachedLayer(rowOf(s, row)), isTrue, reason: '⛔premise');
      expect(
        shown(s, rowOf(s, row)),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: 'where the file is laid, whole',
      );
      final way = wayOf(s, row);
      expect([way.bakes, way.framed], [false, false]);

      s.editingCanvas.rasterizeLayerReferences([row.id]);

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(isAttachedLayer(baked), isTrue);
      expect(shown(s, baked), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯an attach row twirls down its reference fx\'s header '
        'alone, keyless — its transform, its fx and where its file stands '
        'its base\'s (🗣️I-120-Q25 「어태치된 참조 행도 「参照」 묶음 하나만 '
        '보인다」 · 🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4 '
        '「어태치줄의 참조fx는없앰」)', (tester) async {
      final (s, row) = await placed(tester);
      attachToTheDrawing(s, row);
      posed(s, row, fx: turnedOnce);
      final attached = rowOf(s, row);
      expect(isAttachedLayer(attached), isTrue, reason: '⛔premise');
      expect(
        attached.mediaReference!.fx.isNotEmpty,
        isTrue,
        reason: '⛔CONTROL: the row holds keys of its own',
      );

      List<PropertyLaneRow> lanesOf({required bool open}) => [
        ...timelineLanesForLayer(
          layer: attached,
          session: s,
          expandedGroupKeys: {
            if (open) laneGroupKey(attached.id, referenceGroupLaneId),
          },
        ),
      ];
      for (final open in [false, true]) {
        final lanes = lanesOf(open: open);
        expect([for (final lane in lanes) lane.laneId], [
          referenceGroupLaneId,
        ], reason: open ? 'open' : 'shut');
        expect(lanes.single.keyMarks, isEmpty);
      }
    });

    group('🗣️I-120-Q24 「참조 행의 겸용 복사본은 같은 파일 그림의 셀로 '
        '태어난다」', () {
      BitmapSurface? celIn(
        EditorSessionManager s,
        Cut cut,
        LayerId row,
        FrameId frame,
      ) => s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        s.brushFrameKeyForCut(cut, row, PictureId.first(frame)),
      );

      /// [s]'s copy of [row] in [linked], born with the picture of the file
      /// [row] shows in [source] — a cel of its own, whose pixels are its —
      /// and the row's 参照 group standing in both cuts: the panel it was
      /// born with.
      Frame expectBornWithThePicture(
        EditorSessionManager s, {
        required Cut source,
        required Layer row,
        required CutId linked,
      }) {
        final project = s.cutCommandCoordinator.repository.requireProject();
        final into = requireCut(project, linked);
        final copy = requireLayer(
          project,
          cutId: linked,
          layerId: linkCounterpartIn(
            project,
            cutId: source.id,
            layerId: row.id,
            targetCutId: linked,
          )!,
        );
        Frame shownBy(Layer layer) => layer.frames.firstWhere(
          (frame) => frame.id == exposedFrameIdAt(layer.timeline, 0),
        );
        final picture = shownBy(row);
        final panel = shownBy(copy);
        expect(panel.id, isNot(picture.id), reason: 'a cel of its own');
        expect([panel.name, panel.filePicture], [null, picture.filePicture]);
        final ink = inkOf(celIn(s, source, row.id, picture.id));
        expect(ink, isNotNull, reason: '⛔premise: the file is laid');
        expect(inkOf(celIn(s, into, copy.id, panel.id)), ink);
        expect(
          colourAt(celIn(s, into, copy.id, panel.id), 1170, 827),
          colourAt(celIn(s, source, row.id, picture.id), 1170, 827),
        );
        for (final shown in [
          requireLayer(project, cutId: source.id, layerId: row.id),
          copy,
        ]) {
          expect(referenceRedrawFor(shown), ReferenceSwap.pictures);
        }
        return panel;
      }

      /// ONE undo hands [source] back as it was, and empties [panel] — the
      /// panel [row]'s copy was born with — that linking copied the picture
      /// to.
      void expectOneUndoEmpties(
        EditorSessionManager s, {
        required Cut source,
        required Layer row,
        required Frame panel,
      }) {
        s.undo();
        expect(
          requireCut(
            s.cutCommandCoordinator.repository.requireProject(),
            source.id,
          ),
          source,
        );
        expect(inkOf(celIn(s, source, row.id, panel.id)), isNull);
      }

      testWidgets('🎯a 겸용 cut made of its cut', (tester) async {
        final (s, row) = await placed(tester);
        final source = s.requireActiveCut;

        s.cutCommandCoordinator.createLinkedCut(sourceCutId: source.id);
        final linked = s.requireActiveCut.id;
        expect(linked, isNot(source.id), reason: '⛔premise: a new cut');
        final panel = expectBornWithThePicture(
          s,
          source: source,
          row: row,
          linked: linked,
        );
        expectOneUndoEmpties(s, source: source, row: row, panel: panel);
      });

      testWidgets('🎯a cut linked to its cut as a 겸용 — the row only one '
          'side held', (tester) async {
        final (s, row) = await placed(tester);
        final source = s.requireActiveCut;
        const target = CutId('target');
        s.cutCommandCoordinator
          ..createCut(
            trackId: requireCutPosition(
              s.cutCommandCoordinator.repository.requireProject(),
              source.id,
            ).track.id,
            cutId: target,
          )
          ..convertCutToLinked(originCutId: source.id, targetCutId: target);
        final panel = expectBornWithThePicture(
          s,
          source: source,
          row: row,
          linked: target,
        );
        expectOneUndoEmpties(s, source: source, row: row, panel: panel);
      });

      // 🗣️I-120-Q29 (유저 2026-11-07 「서피스 저장 레인에 넘긴다」): a row
      // that comes into a cut with a 겸용 is born in its sibling too (F-398),
      // and its copy there is born with the picture as well — a placed file,
      // or a row pasted or duplicated there. The pictures come AFTER the
      // row is in (the import's bake, the paste's copy), and the panel takes
      // them then. ↩️It was born blank, which took the 参照 header off the
      // row in both cuts.

      /// The cut the active cut was made a 겸용 of, and that 겸용, active.
      CutId besideAPair(EditorSessionManager s) {
        final pairedWith = s.requireActiveCut.id;
        s.cutVerbs.createLinkedCutFromActiveCut();
        expect(
          linkedCutSiblings(
            s.cutCommandCoordinator.repository.requireProject(),
            cutId: s.requireActiveCut.id,
          ),
          [pairedWith],
          reason: '⛔premise: a pair',
        );
        return pairedWith;
      }

      /// ONE undo takes [row] out of [cuts], each as it was before it came.
      void expectOneUndoTakesItOut(
        EditorSessionManager s,
        List<Cut> cuts, {
        required Layer row,
      }) {
        s.undo();
        final project = s.cutCommandCoordinator.repository.requireProject();
        for (final cut in cuts) {
          expect(requireCut(project, cut.id), cut, reason: '${cut.id}');
        }
        expect(layerAnywhereOrNull(project, row.id), isNull);
      }

      testWidgets('🎯a file placed in a cut that has a 겸용 — the row its '
          'sibling takes', (tester) async {
        final s = EditorSessionManager(initialProject: createDefaultProject());
        addTearDown(s.dispose);
        s.playbackRig.prerenderScheduler.beginInputHold();
        final sibling = besideAPair(s);
        final project = s.cutCommandCoordinator.repository.requireProject();
        final before = [
          s.requireActiveCut,
          requireCut(project, sibling),
        ];
        await tester.runAsync(() async {
          expect(
            await s.importDoors.importImageFile(
              path: await writeSolidPng(
                tempDir,
                'red.png',
                width: 100,
                height: 60,
                rgba: 0xFF0000FF,
              ),
              destination: ImportDestination.activeCutLayer,
              copyIntoProject: false,
              fit: MediaFitMode.none,
            ),
            isTrue,
          );
        });
        final row = s.requireActiveCut.layers.firstWhere(
          (layer) => layer.mediaReference != null,
        );

        expectBornWithThePicture(
          s,
          source: s.requireActiveCut,
          row: row,
          linked: sibling,
        );
        // The landing seats the user on the row it made, and an edit that
        // seats the user is looked at from that seat (`HistoryPlaces.stamp`)
        // — one undo takes it out, as the paste's and the duplicate's below.
        // ↩️It pinned a walk first (11-08): the landing seated the user only
        // after its bake's first wait, so the step was made on the row before.
        expectOneUndoTakesItOut(s, before, row: row);
      });

      testWidgets('🎯a PDF placed in a cut that has a 겸용 — its page, the '
          'row its sibling takes', (tester) async {
        PdfRenderService.debugOpenerOverride = (_) async =>
            FakePdfDocument(pageSizes: const [ui.Size(100, 50)]);
        addTearDown(PdfRenderService.debugResetForTests);
        final s = EditorSessionManager(initialProject: createDefaultProject());
        addTearDown(s.dispose);
        s.playbackRig.prerenderScheduler.beginInputHold();
        final sibling = besideAPair(s);
        await tester.runAsync(() async {
          final path = '${tempDir.path}${Platform.pathSeparator}conte.pdf';
          await File(path).writeAsBytes(const [0x25, 0x50, 0x44, 0x46]);
          expect(
            await s.importDoors.importPdfFile(
              path: path,
              destination: ImportDestination.activeCutLayer,
              copyIntoProject: false,
            ),
            isTrue,
          );
        });
        final row = s.requireActiveCut.layers.firstWhere(
          (layer) => layer.mediaReference != null,
        );

        expectBornWithThePicture(
          s,
          source: s.requireActiveCut,
          row: row,
          linked: sibling,
        );
      });

      for (final (how, copied) in [
        (
          'duplicated',
          (EditorSessionManager s) => s.layerVerbs.duplicateActiveLayer(),
        ),
        (
          'pasted',
          (EditorSessionManager s) {
            copyRowsWithThePill(s);
            pasteWithThePill(s);
          },
        ),
      ]) {
        testWidgets('🎯a reference row $how in a cut that has a 겸용 — the '
            'row its sibling takes', (tester) async {
          final (s, placedRow) = await placed(tester);
          final sibling = besideAPair(s);
          final project = s.cutCommandCoordinator.repository.requireProject();
          // The placed row's own copy in the 겸용, made with it.
          final shown = requireLayer(
            project,
            cutId: s.requireActiveCut.id,
            layerId: linkCounterpartIn(
              project,
              cutId: sibling,
              layerId: placedRow.id,
              targetCutId: s.requireActiveCut.id,
            )!,
          );
          s.selectLayer(shown.id);
          final before = [
            s.requireActiveCut,
            requireCut(project, sibling),
          ];

          copied(s);
          final row = s.activeLayer!;
          expect(row.id, isNot(shown.id), reason: '⛔premise: a new row');
          expect(row.mediaReference, isNotNull, reason: '⛔premise');

          expectBornWithThePicture(
            s,
            source: s.requireActiveCut,
            row: row,
            linked: sibling,
          );
          expectOneUndoTakesItOut(s, before, row: row);
        });
      }
    });

    testWidgets('a paper bigger than the canvas bakes where it shows — the '
        'part the pasteboard holds as well', (tester) async {
      final (s, row) = await placed(tester, width: 2400, height: 1700);
      expect(
        shown(s, row)!.topLeft,
        const ui.Offset(-30, -23),
        reason: 'the premise: laid 1:1, its overflow on the pasteboard',
      );
      rideAGoneRow(s, row);
      posed(s, row, fx: halved);

      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(shown(s, baked), const ui.Rect.fromLTRB(570, 402, 1770, 1252));
      await tester.pump(const Duration(minutes: 1));
    });

    // F-374-Q8 (유저 2026-10-17: 「맞춘다 — 참조 그림은 벽 밖까지 통째로」):
    // 7200 wide on the 2340 canvas, whose pasteboard is 7020 — laid 1:1 the
    // paper reaches 90 past the wall on each side.
    testWidgets('🚨a paper wider than the pasteboard is laid whole — past the '
        'wall on both sides', (tester) async {
      final (s, row) = await placed(tester, width: 7200, height: 60);

      expect(shown(s, row), const ui.Rect.fromLTRB(-2430, 797, 4770, 857));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🚨halved by its fx and baked as it shows, a paper wider than '
        'the pasteboard is all of it — no band where the wall cut it', (
      tester,
    ) async {
      final (s, row) = await placed(tester, width: 7200, height: 60);
      rideAGoneRow(s, row);
      posed(s, row, fx: halved);

      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );

      expect(
        shown(s, rowOf(s, row)),
        const ui.Rect.fromLTRB(-630, 812, 2970, 842),
      );
      await tester.pump(const Duration(minutes: 1));
    });

    // 🗣️유저 2026-10-18 (a-picture-past-the-texture-limit-is-decoded
    // -squashed-Q1): 「원본 해상도 그대로」. A compose past the side this
    // device's engine hands a picture back at comes back smaller (20480×1024
    // asked, 16384×819 made — the tiles' compose, which left the app with
    // export-on-engine ⑶-2b); the test engine cuts nothing, so the side is
    // named, and what is pinned is where the paper lands and what it keeps.
    testWidgets('🚨past the side the engine hands a picture back at, a paper '
        'is baked as it shows from the bytes its cel holds — never composed '
        'by the engine', (tester) async {
      final side = debugPictureSideLimit;
      debugPictureSideLimit = 64;
      addTearDown(() => debugPictureSideLimit = side);
      final (s, row) = await placed(tester, width: 7200, height: 60);
      rideAGoneRow(s, row);
      posed(s, row, fx: halved);

      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );

      expect(
        shown(s, rowOf(s, row)),
        const ui.Rect.fromLTRB(-630, 812, 2970, 842),
      );
      expect(colourAt(celOf(s, rowOf(s, row), 0), 1170, 827), [
        255,
        0,
        0,
        255,
      ]);
      await tester.pump(const Duration(minutes: 1));
    });

    // No brush reaches a reference row, so its file's picture is all its
    // cel holds: a bake moves where the FILE lies, not the cel.
    testWidgets('🚨grown by its fx and baked as it shows, a small paper is '
        'laid where IT goes — not the clear canvas round it, grown with it', (
      tester,
    ) async {
      final (s, row) = await placed(tester, width: 8, height: 8);
      rideAGoneRow(s, row);
      posed(
        s,
        row,
        fx: TransformTrack.empty().copyWith(
          scale: PropertyTrack<CanvasPoint>().withKey(
            0,
            CanvasPoint(x: 100, y: 100),
          ),
        ),
      );

      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );

      // 8×8 at (1166, 823), a hundred times its size about its middle.
      const where = ui.Rect.fromLTRB(770, 427, 1570, 1227);
      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(shown(s, baked), where);
      expect(celOf(s, baked, 0)!.laidBounds!.rect, where);
      await tester.pump(const Duration(minutes: 1));
    });

    // 🗣️I-120-Q26 · Q28 (유저 2026-11-07): 「굽기를 화면에 맞춘다 — 확대된
    // 그림은 계단 그대로 굽는다」 · 「축소도 같은 법 — 화면처럼 최근접으로
    // 굽는다」. The canvas lays a row's picture where its fx stands it into
    // a picture at the canvas's resolution, so baking it where it shows is
    // that picture: the frame after the bake is the frame before it, every
    // byte of it — the picture's edge too —, however the fx grows, shrinks
    // or turns it. The bake lays it on the engine as the canvas lays the row
    // (`raster_cel_import.dart`).
    group('🎯baked as it shows, a paper is the frame it was', () {
      /// The frame the canvas shows, every byte of it.
      Future<Uint8List> frame(EditorSessionManager s) async {
        final renderer = ExportFrameRenderer(session: s);
        try {
          final image = await renderer.renderComposite(
            ExportFrameTask(cut: s.requireActiveCut, frameIndex: 0),
            ExportSizeMode.canvas,
          );
          try {
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            return data!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        } finally {
          renderer.dispose();
        }
      }

      /// [row] made the cut's conte, its transform off, whose head another
      /// cut's conte wears with keys of its own: a row the frame shows whose
      /// move no key of its own can carry (`othersKeepKeys`), so its cels
      /// take it where it shows.
      /// ↩️It rode a row the cut no longer held ([rideAGoneRow]) from 11-11
      /// — a row the frame draws none of, so both frames were the paper
      /// alone and every pose passed (🔬2026-11-11).
      void keptByAnotherConte(EditorSessionManager s, Layer row) {
        final mine = s.requireActiveCut.id;
        s.selectLayer(row.id);
        s.layerSwitches.changeLayerKind(row.id, LayerKind.storyboard);
        s.effectsAndFx.toggleLayerTransformFx(row.id);
        s.cutVerbs.createCut();
        s.layerStack.addLayerOfKind(LayerKind.storyboard);
        final other = s.requireActiveCut;
        s.cutCommandCoordinator.updateLayerTransformTrack(
          cutId: other.id,
          layerId: other.layers
              .firstWhere((layer) => layer.kind == LayerKind.storyboard)
              .id,
          transformTrack: TransformTrack.empty().copyWith(
            rotation: PropertyTrack<double>().withKey(0, 45),
          ),
        );
        s.selectCut(mine);
        expect(
          [rowOf(s, row).kind, rowOf(s, row).transformEnabled],
          [LayerKind.storyboard, false],
          reason: 'premise: the cut\'s conte, its switch off',
        );
      }

      final poses = {
        'grown 3.9 times': TransformTrack.empty().copyWith(
          scale: PropertyTrack<CanvasPoint>().withKey(
            0,
            CanvasPoint(x: 3.9, y: 3.9),
          ),
        ),
        'halved': halved,
        'turned 30°': turnedOnce,
        // ↩️Turned 30° alone from 11-10 till the bake laid its picture on
        // the engine's kernel: at 45° the checker's diagonal falls on a
        // texel's edge, where Flutter's sampler and the engine's each took
        // the other texel (13 of 169 apart, 🔬2026-11-10).
        'turned 45°': TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>().withKey(0, 45),
        ),
      };
      /// A conte of a 64-pixel checker [keptByAnotherConte], its reference
      /// fx [fx] and its chain [key] when one is given: baked in place, the
      /// frame is the frame it was. [shades] are the reds the frame shows,
      /// hard-edged.
      Future<void> bakedAsItShows(
        WidgetTester tester,
        TransformTrack fx, {
        LayerEffect? key,
        Set<int> shades = const {0, 255},
      }) async {
        final (s, row) = await placed(
          tester,
          paper: () async {
            final checker = await checkerImage(64);
            try {
              return await writeImagePng(tempDir, 'checker.png', checker);
            } finally {
              checker.dispose();
            }
          },
        );
        keptByAnotherConte(s, row);
        posed(s, row, fx: fx);
        if (key != null) {
          final bare = await tester.runAsync(() => frame(s));
          s.effectsAndFx.updateLayerEffects(row.id, [key]);
          expect(
            await tester.runAsync(() => frame(s)),
            isNot(bare),
            reason: 'premise: the key keys the frame',
          );
        }
        final before = (await tester.runAsync(() => frame(s)))!;

        final baked = await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        );

        expect(baked, isTrue, reason: 'LIVENESS: the conte bakes in place');
        expect(
          {for (var at = 0; at < before.length; at += 4) before[at]},
          shades,
          reason: 'premise: the frame shows the checker, hard-edged',
        );
        expect(await tester.runAsync(() => frame(s)), before);
        await tester.pump(const Duration(minutes: 1));
      }

      for (final MapEntry(key: how, value: fx) in poses.entries) {
        testWidgets(how, (tester) => bakedAsItShows(tester, fx));
      }

      // 🧭관제 2026-11-11 21:44: 「키 걸린 행을 제자리 굽기 = 그 프레임」. At
      // half its amount, so a key laid twice — baked into the cels and still
      // worn by the row — shows: the black halved twice.
      testWidgets(
        'turned 30° and keyed at half its amount',
        (tester) => bakedAsItShows(
          tester,
          turnedOnce,
          key: LayerEffect(
            id: const EffectId('the-checker-key'),
            kind: EffectKind.colorKey,
            colors: {
              'keyColor': PropertyTrack<int>.empty().withKey(0, 0xFF000000),
            },
            parameters: {'effectOpacity': EffectParameter(value: 50)},
          ),
          // The black halved, over the white the frame stands on.
          shades: {127, 255},
        ),
      );

      // The placement window's bake lays the file where the window stood
      // it — a file baked as it lands is the picture placed and then baked
      // (`_celLaid`): grown 25.8 times by its fit, in blocks as the canvas
      // shows the same file placed.
      testWidgets('baked as it lands, fitted to the canvas', (tester) async {
        Future<Uint8List> landed({required bool rasterize}) async {
          final s = EditorSessionManager(
            initialProject: createDefaultProject(),
          );
          addTearDown(s.dispose);
          s.playbackRig.prerenderScheduler.beginInputHold();
          final shows = await tester.runAsync(() async {
            final checker = await checkerImage(64);
            final String path;
            try {
              path = await writeImagePng(
                tempDir,
                'checker-${rasterize ? 'baked' : 'placed'}.png',
                checker,
              );
            } finally {
              checker.dispose();
            }
            expect(
              await s.importDoors.importImageFile(
                path: path,
                destination: ImportDestination.activeCutLayer,
                copyIntoProject: false,
                rasterize: rasterize,
                fit: MediaFitMode.contain,
              ),
              isTrue,
            );
            return frame(s);
          });
          await tester.pump(const Duration(minutes: 1));
          return shows!;
        }

        final asPlaced = await landed(rasterize: false);
        expect(
          {for (var at = 0; at < asPlaced.length; at += 4) asPlaced[at]},
          {0, 255},
          reason: 'premise: the frame shows the checker, hard-edged',
        );
        expect(await landed(rasterize: true), asPlaced);
      });
    });

    testWidgets('a cel that does not know where its file lies — an older '
        'build laid it, cut at the wall — is baked as the picture it is, '
        'still cut there', (tester) async {
      final (s, row) = await placed(tester, width: 7200, height: 60);
      final whole = celOf(s, row, 0)!;
      bakeCelSurface(
        s.renderCaches.brushFrameStore,
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          row.id,
          PictureId.first(row.frames[0].id),
        ),
        BitmapSurface(
          canvasSize: whole.canvasSize,
          tileSize: whole.tileSize,
          tiles: {
            for (final MapEntry(:key, :value) in whole.tiles.entries)
              if (pictureKeepsTileAt(
                key,
                wall: whole.canvasSize.pasteboardAt(PasteboardReach.whole),
                tileSize: whole.tileSize,
                laid: null,
              ))
                key: value,
          },
        ),
      );
      rideAGoneRow(s, row);
      posed(s, row, fx: halved);

      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );

      final baked = celOf(s, rowOf(s, row), 0)!;
      expect(baked.laidBounds, isNull);
      // Its tiles end at 4736, the last that touches the pasteboard (4680):
      // halved about the middle (1170), 2953 — laid whole it reaches 2970.
      expect(inkOf(baked), const ui.Rect.fromLTRB(-630, 812, 2953, 842));
      await tester.pump(const Duration(minutes: 1));
    });

    /// The fx turn a quarter over frames 0 to 2 — on [squashed], a move no
    /// key of the row's carries.
    final quarterOverTwo = TransformTrack.empty().copyWith(
      rotation: PropertyTrack<double>().withKey(0, 0).withKey(2, 90),
    );

    /// A way whose cels are made a position apiece.
    final framed = isA<ReferenceMoveCarried>().having(
      (way) => way.framed,
      'framed',
      isTrue,
    );

    Future<bool?> rasterizeFrames(
      WidgetTester tester,
      EditorSessionManager s,
      Layer row,
    ) => tester.runAsync(
      () => s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
      ),
    );

    /// [row] with its one cel named [name].
    void named(EditorSessionManager s, Layer row, String name) =>
        s.repository.replaceLayer(
          layer: rowOf(s, row).copyWith(
            frames: [rowOf(s, row).frames.single.copyWith(name: name)],
          ),
        );

    testWidgets('🎯a still that MOVES on a row whose transform cannot carry '
        'it is taken a position apiece, as a movie\'s frames are: an '
        'animation layer, a cel wherever the move changes — the first '
        'with its cel\'s name, tails after — each the paper WHOLE where '
        'the row showed it there; ONE undo gives the reference back '
        '(I-120-Q5: 「애니메이션 레이어로, 움직이는 프레임마다 한 장」)', (
      tester,
    ) async {
      final (s, row) = await placed(tester);
      named(s, row, '3');
      posed(s, row, track: squashed, fx: quarterOverTwo);
      final before = rowOf(s, row);
      final length = drawingBlocks(
        before.timeline,
      ).fold(0, (sum, block) => sum + block.length);
      expect(wayOf(s, row), framed);

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      expect(baked.mediaReference, isNull);
      expect(baked.kind, LayerKind.animation);
      expect(baked.transformTrack, squashed);
      expect([for (final cel in baked.frames) cel.name], ['3', '3-2', '3-3']);
      final [unturned, turning, turned] = [
        for (final cel in baked.frames) cel.id,
      ];
      expect(
        [
          for (var frame = 0; frame < length; frame += 1)
            exposedFrameIdAt(baked.timeline, frame),
        ],
        [unturned, turning, for (var at = 2; at < length; at += 1) turned],
        reason: 'a cel a frame while it turns, then held',
      );
      expect(
        inkOf(celOf(s, baked, 0)),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: 'unturned, where the file is laid',
      );
      expect(
        inkOf(celOf(s, baked, 2)),
        const ui.Rect.fromLTRB(1140, 777, 1200, 877),
        reason: 'a quarter turned about its middle',
      );
      final between = inkOf(celOf(s, baked, 1))!;
      expect(between.width, greaterThan(100));
      expect(between.height, greaterThan(100));

      s.undo();
      expect(rowOf(s, row), before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('each cel\'s pictures are its own — a cel showing a picture '
        'another made is a picture of its own — and a cel no use shows '
        'stays as it is (I-120-Q20, as an fx RASTERIZE banks them)', (
      tester,
    ) async {
      final (s, row) = await placed(tester);
      posed(s, row, track: squashed, fx: quarterOverTwo);
      final first = rowOf(s, row).frames.single;
      Frame another(String id, String name) => Frame(
        id: FrameId(id),
        duration: 1,
        name: name,
        filePicture: first.filePicture,
      );
      // A drawing row's: an image row holds one cel.
      s.repository.replaceLayer(
        layer: rowOf(s, row).copyWith(
          kind: LayerKind.animation,
          frames: [
            first.copyWith(name: '3'),
            another('held', '4'),
            another('unshown', '5'),
          ],
          timeline: {
            0: TimelineExposure.drawing(first.id, length: 3),
            3: const TimelineExposure.drawing(FrameId('held'), length: 3),
          },
        ),
      );
      expect(wayOf(s, row), framed);

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      expect([for (final cel in baked.frames) cel.name], [
        '3',
        '3-2',
        '3-3',
        '4',
        '5',
      ]);
      expect(baked.frames.last.id, const FrameId('unshown'));
      final ids = [for (final cel in baked.frames) cel.id];
      expect(
        [
          for (var frame = 0; frame < 6; frame += 1)
            exposedFrameIdAt(baked.timeline, frame),
        ],
        [ids[0], ids[1], ids[2], ids[3], ids[3], ids[3]],
      );
      expect(inkOf(celOf(s, baked, 3)), inkOf(celOf(s, baked, 2)));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('neither the keyed rasterize nor the bake in place takes a '
        'still a position apiece, and the frames door takes no other — '
        'each door lets go of its own rows alone', (tester) async {
      final (s, row) = await placed(tester);
      posed(s, row, track: squashed, fx: quarterOverTwo);
      final moving = rowOf(s, row);

      s.editingCanvas.rasterizeLayerReferences([row.id]);
      expect(rowOf(s, row), moving);
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isFalse,
      );
      expect(rowOf(s, row), moving);

      posed(s, row, fx: turnedOnce);
      expect(wayOf(s, row), bakes);
      final standing = rowOf(s, row);
      expect(await rasterizeFrames(tester, s, row), isFalse);
      expect(rowOf(s, row), standing);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('each door lets go of its own rows alone — the keyed '
        'rasterize leaves a row whose cel has to take the picture, and the '
        'bake leaves a row its own keys carry the move of', (tester) async {
      final (s, row) = await placed(tester);
      posed(s, row, track: squashed, fx: turnedOnce);
      expect(wayOf(s, row), bakes);
      final baking = rowOf(s, row);

      s.editingCanvas.rasterizeLayerReferences([row.id]);
      expect(rowOf(s, row), baking);

      posed(s, row, track: TransformTrack.empty(), fx: quarterOverTwo);
      expect(
        wayOf(s, row),
        isA<ReferenceMoveCarried>().having(
          (way) => way.bakes,
          'bakes',
          isFalse,
        ),
      );
      final keyed = rowOf(s, row);
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isFalse,
      );
      expect(rowOf(s, row), keyed);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 copy: rasterizing one use rasterizes every use of '
        'its cel — each keeps the picture where it showed it, the switch '
        'they share comes on and the keys the copy kept while it was off '
        'give way — and ONE undo gives both back (F-374-Q10)', (tester) async {
      final (s, row) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      s.effectsAndFx.setLayerTransformFx(row.id, enabled: false);
      expect(
        s.layerById(copy)!.transformEnabled,
        isFalse,
        reason: 'the premise: one switch for both',
      );
      posed(
        s,
        row,
        fx: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 1200, y: 827))
              .withKey(12, CanvasPoint(x: 1260, y: 827)),
        ),
      );
      posed(
        s,
        s.layerById(copy)!,
        track: TransformTrack.empty().copyWith(
          rotation: PropertyTrack<double>().withKey(0, 45),
        ),
      );
      final before = [rowOf(s, row), s.layerById(copy)!];

      s.editingCanvas.rasterizeLayerReferences([row.id]);

      final baked = rowOf(s, row);
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect([baked.transformEnabled, bakedCopy.transformEnabled], [
        true,
        true,
      ]);
      expect(
        baked.transformTrack.position.keys.map(
          (frame, key) => MapEntry(frame, key.value),
        ),
        {0: CanvasPoint(x: 1200, y: 827), 12: CanvasPoint(x: 1260, y: 827)},
      );
      expect(
        bakedCopy.transformTrack.isEmpty,
        isTrue,
        reason: 'the copy showed the picture where it is laid',
      );
      expect(
        shown(s, bakedCopy),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: 'the one cel, as the file was laid on it',
      );

      s.undo();
      expect([rowOf(s, row), s.layerById(copy)!], before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 copy its transform cannot carry the move of: the '
        'one cel takes the picture where both uses show it, and both let '
        'go (F-374-Q10)', (tester) async {
      final (s, row) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, s.layerById(copy)!, track: squashed, fx: turnedOnce);
      posed(s, row, fx: turnedOnce);
      expect(wayOf(s, row), bakes);
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isTrue,
      );

      final bakedCopy = s.layerById(copy)!;
      expect([rowOf(s, row).mediaReference, bakedCopy.mediaReference], [
        null,
        null,
      ]);
      expect(bakedCopy.transformTrack, squashed);
      // 100×60 turned 30° about (1170, 827): 116.6 × 102 across.
      final ink = shown(s, bakedCopy)!;
      expect(ink.left, closeTo(1111.7, 1.5));
      expect(ink.bottom, closeTo(878, 1.5));

      s.undo();
      expect(rowOf(s, row).mediaReference, isNotNull);
      expect(s.layerById(copy)!.mediaReference, isNotNull);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 copy that moves the paper as the row does is taken '
        'with it, a position apiece — the row whose keys could carry it '
        'too, the keys being all or none — and the two share the one bank '
        '(F-374-Q10 · I-120-Q5)', (tester) async {
      final (s, row) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, row, fx: quarterOverTwo);
      posed(s, s.layerById(copy)!, track: squashed, fx: quarterOverTwo);
      expect(wayOf(s, row), framed);
      final before = [rowOf(s, row), s.layerById(copy)!];

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect(baked.frames, hasLength(3));
      expect(bakedCopy.frames, baked.frames, reason: 'one bank');
      expect(bakedCopy.timeline, baked.timeline);
      expect(baked.transformTrack, before.first.transformTrack);
      expect(bakedCopy.transformTrack, squashed);
      expect(
        inkOf(celOf(s, baked, 2)),
        const ui.Rect.fromLTRB(1140, 777, 1200, 877),
      );

      s.undo();
      expect([rowOf(s, row), s.layerById(copy)!], before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 copy that shows the still apart from the row: each '
        'use takes the picture where IT shows it — the one bank a cel '
        'apiece, the first with the cel\'s name and a tail after, still '
        'an image layer, each use showing one — and ONE undo gives both '
        'back (🗣️I-120-Q22 「링크를 둔 채 셀을 나눠 굽는다」 · F-572-Q2 「셋 다 '
        '행마다 센다」 — ↩️I-120-Q22\'s option, more than one cel an '
        'animation, changed by F-572-Q2 (유저 11-11) · ↩️F-374-Q10 '
        'waited)', (tester) async {
      final (s, row) = await placed(tester);
      named(s, row, '3');
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, s.layerById(copy)!, track: squashed, fx: turnedOnce);
      expect(wayOf(s, row), framed);
      final before = [rowOf(s, row), s.layerById(copy)!];

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect([baked.kind, bakedCopy.kind], [
        LayerKind.image,
        LayerKind.image,
      ]);
      expect([for (final cel in baked.frames) cel.name], ['3', '3-2']);
      expect(bakedCopy.frames, baked.frames, reason: 'one bank');
      expect(baked.transformTrack, before.first.transformTrack);
      expect(bakedCopy.transformTrack, squashed);
      expect(
        {
          exposedFrameIdAt(baked.timeline, 0),
          exposedFrameIdAt(bakedCopy.timeline, 0),
        },
        {for (final cel in baked.frames) cel.id},
        reason: 'each use its own cel',
      );
      expect(shown(s, baked), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
      // 100×60 turned 30° about (1170, 827): 116.6 × 102 across.
      final turned = shown(s, bakedCopy)!;
      expect(turned.left, closeTo(1111.7, 1.5));
      expect(turned.bottom, closeTo(878, 1.5));

      s.undo();
      expect([rowOf(s, row), s.layerById(copy)!], before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 CUT whose use shows the still apart from the row '
        'its cut was made of: each cut takes the picture where IT shows it, '
        'the one bank a cel apiece — though the cut pressed in is not the '
        'one the other use stands in (card a-linked-still-reference-bake-'
        'does-nothing-when-its-cuts-show-it-apart, 2026-11-25 — ↩️the door '
        'looked each use up in the active cut, found the other cut\'s use '
        'changed, and did nothing)', (tester) async {
      final (s, row) = await placed(tester);
      named(s, row, '3');
      final home = s.requireActiveCut.id;
      s.cutVerbs.createLinkedCutFromActiveCut();
      final linked = s.requireActiveCut.id;
      expect(linked, isNot(home), reason: '⛔premise: the 겸용 cut is shown');
      final twinId = s.requireActiveCut.layers
          .firstWhere((layer) => layer.name == row.name)
          .id;
      // A 겸용 cut is made with its lanes empty (F-555): the use shows the
      // row's timing.
      s.repository.replaceLayer(
        layer: s.layerById(twinId)!.copyWith(timeline: row.timeline),
      );
      final twin = s.layerById(twinId)!;
      expect(twin.mediaReference, isNotNull, reason: '⛔premise');
      posed(s, twin, track: squashed, fx: turnedOnce);
      expect(wayOf(s, twin), framed, reason: 'the two cuts show it apart');

      expect(await rasterizeFrames(tester, s, twin), isTrue);

      Layer inCut(CutId cutId, LayerId layerId) =>
          s.cutById(cutId)!.layers.byId(layerId)!;
      final baked = inCut(home, row.id);
      final bakedTwin = inCut(linked, twinId);
      expect([baked.mediaReference, bakedTwin.mediaReference], [null, null]);
      expect(bakedTwin.frames, baked.frames, reason: 'one bank');
      expect(
        {
          exposedFrameIdAt(baked.timeline, 0),
          exposedFrameIdAt(bakedTwin.timeline, 0),
        },
        hasLength(2),
        reason: 'each cut its own cel',
      );
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a 겸용 copy riding a drawing wears none of its own '
        'reference fx: beside a use its transform cannot carry, each use '
        'takes the picture where IT shows it — the rider where its file is '
        'laid, though its own fx turns the file as the other use\'s does '
        '(🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4)', (
      tester,
    ) async {
      final (s, row) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, s.layerById(copy)!, track: squashed, fx: turnedOnce);
      attachToTheDrawing(s, row);
      posed(s, row, fx: turnedOnce);
      expect(isAttachedLayer(rowOf(s, row)), isTrue, reason: '⛔premise');
      expect(
        isAttachedLayer(s.layerById(copy)!),
        isFalse,
        reason: '⛔premise',
      );
      expect(
        shown(s, rowOf(s, row)),
        const ui.Rect.fromLTRB(1120, 797, 1220, 857),
        reason: '⛔premise: the rider stands where its file is laid',
      );
      expect(wayOf(s, row), framed, reason: 'the two show it apart');

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect(shown(s, baked), const ui.Rect.fromLTRB(1120, 797, 1220, 857));
      // 100×60 turned 30° about (1170, 827): 116.6 × 102 across.
      final turned = shown(s, bakedCopy)!;
      expect(turned.left, closeTo(1111.7, 1.5));
      expect(turned.bottom, closeTo(878, 1.5));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🗣️F-572-Q2 — a 겸용 copy whose move takes the still a '
        'position apiece, its row showing it still: both come back animation '
        'layers, as a merge makes them — the kind is the row\'s, read off '
        'every use', (tester) async {
      final (s, row) = await placed(tester);
      named(s, row, '3');
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, s.layerById(copy)!, track: squashed, fx: quarterOverTwo);
      final length = drawingBlocks(
        rowOf(s, row).timeline,
      ).fold(0, (sum, block) => sum + block.length);
      expect(wayOf(s, row), framed);

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final uses = [rowOf(s, row), s.layerById(copy)!];
      Set<FrameId?> celsShownBy(Layer use) => {
        for (var frame = 0; frame < length; frame += 1)
          exposedFrameIdAt(use.timeline, frame),
      };
      expect(
        celsShownBy(uses.first),
        hasLength(1),
        reason: '⛔전제: the row shows one picture',
      );
      expect(
        celsShownBy(uses.last),
        hasLength(greaterThan(1)),
        reason: '⛔전제: the copy shows more',
      );
      expect([for (final use in uses) use.kind], [
        LayerKind.animation,
        LayerKind.animation,
      ]);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a 겸용 copy that shows no file shows its cel as it is: the '
        'cel stays itself, and the picture a row no key carries the move '
        'of takes of it is a tail of it (🗣️I-120-Q22)', (tester) async {
      final (s, row) = await placed(tester);
      named(s, row, '3');
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      posed(s, row, track: squashed, fx: turnedOnce);
      final cel = rowOf(s, row).frames.single;
      s.repository.replaceLayer(
        layer: s.layerById(copy)!.copyWith(mediaReference: null),
      );
      expect(wayOf(s, row), framed);

      expect(await rasterizeFrames(tester, s, row), isTrue);

      final baked = rowOf(s, row);
      final bakedCopy = s.layerById(copy)!;
      expect(baked.mediaReference, isNull);
      expect([for (final each in baked.frames) each.name], ['3', '3-2']);
      expect(baked.frames.first, cel, reason: 'the cel as it was');
      expect(exposedFrameIdAt(bakedCopy.timeline, 0), cel.id);
      expect(exposedFrameIdAt(baked.timeline, 0), baked.frames.last.id);
      expect(baked.transformTrack, squashed);
      // 100×60 turned 30° about (1170, 827): 116.6 × 102 across.
      final turned = shown(s, baked)!;
      expect(turned.left, closeTo(1111.7, 1.5));
      expect(turned.bottom, closeTo(878, 1.5));
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('no door rasterizes from a row that shows no file — not '
        'even the use of its cel that does', (tester) async {
      final (s, row) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      s.repository.replaceLayer(
        layer: s.layerById(copy)!.copyWith(mediaReference: null),
      );
      final before = rowOf(s, row);

      s.editingCanvas.rasterizeLayerReferences([copy]);
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: copy,
          ),
        ),
        isFalse,
      );
      expect(await rasterizeFrames(tester, s, s.layerById(copy)!), isFalse);

      expect(rowOf(s, row), before);
      await tester.pump(const Duration(minutes: 1));
    });
  });

  group('a movie', () {
    late Directory tempDir;
    late String moviePath;
    late String otherPath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anicel-i68-movie');
      moviePath = '${tempDir.path}${Platform.pathSeparator}take3.mov';
      otherPath = '${tempDir.path}${Platform.pathSeparator}take4.mov';
      await File(moviePath).writeAsBytes(standInMovieBytes);
      await File(otherPath).writeAsBytes(standInMovieBytes);
    });

    tearDown(() async {
      debugVideoDecodeBackend = null;
      deleteTempQuietly(tempDir);
    });

    /// A [width]×36 take of [fps] placed 1:1 as a reference on the default
    /// canvas, the warmer held so what is decoded is the test's asking.
    Future<(EditorSessionManager, Layer, FakeVideoBackend)> placed(
      WidgetTester tester, {
      int fps = 24,
      int width = 64,
    }) async {
      final fake = FakeVideoBackend(
        frameCount: 24,
        fpsNumerator: fps,
        width: width,
      );
      debugVideoDecodeBackend = fake;
      final s = EditorSessionManager(
        initialProject: createDefaultProject(),
        audioConformStore: soundConformStore(),
      );
      addTearDown(s.dispose);
      s.playbackRig.prerenderScheduler.beginInputHold();
      await tester.runAsync(
        () => s.importDoors.importVideoFile(
          path: moviePath,
          settings: const ImportFileSettings(
            mode: ImportFileMode.reference,
            movieParts: MovieParts.picture,
            fit: MediaFitMode.none,
          ),
        ),
      );
      return (s, s.requireActiveCut.layers.firstWhere(isMovieReference), fake);
    }

    Future<ui.Rect?> shownAt(
      WidgetTester tester,
      EditorSessionManager s,
      Layer row,
    ) async {
      await tester.runAsync(
        () => patiently(s.movieCels.hydrate(s.requireActiveCut, 0)),
      );
      final layer = s.layerById(row.id)!;
      return inkOf(
        s.renderCaches.brushSurfaceOf(
          layer,
          PictureId.first(resolveExposedFrameAt(layer, 0)!.id),
        ),
      );
    }

    testWidgets('🎯the canvas grows, and the movie stays among the drawings '
        '— it is not fitted to the middle of the new canvas at the next '
        'decode', (tester) async {
      final (s, row, _) = await placed(tester);
      expect(
        await shownAt(tester, s, row),
        const ui.Rect.fromLTRB(1138, 809, 1202, 845),
      );

      // On the real clock: the session asks for the frame it shows as the
      // edit lands, and a decode begun on the test's clock never ends.
      await tester.runAsync(() async {
        s.cutVerbs.resizeActiveCutCanvas(
          const CanvasSize(width: 2940, height: 1654),
          anchor: CanvasResizeAnchor.centerLeft,
        );
      });

      expect(
        await shownAt(tester, s, row),
        const ui.Rect.fromLTRB(1138, 809, 1202, 845),
      );
      await tester.pumpAndSettle();
    });

    // F-374-Q8: a movie's frame is a file's picture as a still is.
    testWidgets('🚨a take wider than the pasteboard is decoded whole — past '
        'the wall on both sides', (tester) async {
      final (s, row, _) = await placed(tester, width: 7200);

      expect(
        await shownAt(tester, s, row),
        const ui.Rect.fromLTRB(-2430, 809, 4770, 845),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('a canvas that keeps its size but moves the picture moves '
        'the movie too — decoded again where it stands now', (tester) async {
      final (s, row, _) = await placed(tester);
      await shownAt(tester, s, row);

      await tester.runAsync(() async {
        s.cutVerbs.placeActiveCutCanvas(
          const CanvasSize(width: 2340, height: 1654),
          contentOffset: (dx: 100, dy: -50),
        );
      });

      expect(
        await shownAt(tester, s, row),
        const ui.Rect.fromLTRB(1238, 759, 1302, 795),
      );
      await tester.pumpAndSettle();
    });

    /// [row]'s reference fx keyed where [position] is typed into its
    /// Position lane — on the real clock, as a canvas edit is above.
    Future<void> typed(
      WidgetTester tester,
      EditorSessionManager s,
      Layer row,
      String position,
    ) => tester.runAsync(
      () async => s.laneVerbs.setLaneValueAt(
        row.id,
        referencePositionLaneId,
        0,
        position,
        frameIsGlobal: false,
        description: 'Edit Position',
        scaleLinked: false,
      ),
    );

    Future<bool?> rasterized(
      WidgetTester tester,
      EditorSessionManager s,
      Layer row,
    ) => tester.runAsync(
      () => s.importDoors.rasterizeReferenceFrames(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
      ),
    );

    /// [row] squashed on its own and turned a quarter by its fx over frames
    /// 0 to 12 of the cut — a move its transform cannot carry.
    void squashedAndTurning(EditorSessionManager s, Layer row) =>
        s.cutCommandCoordinator
          ..updateLayerTransformTrack(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
            transformTrack: squashed,
          )
          ..updateLayerReferenceFx(
            layerId: row.id,
            fx: TransformTrack.empty().copyWith(
              rotation: PropertyTrack<double>().withKey(0, 0).withKey(12, 90),
            ),
          );

    /// Where [row]'s cel at [frame] of the cut holds ink.
    ui.Rect? inkAt(EditorSessionManager s, Layer row, int frame) => inkOf(
      s.renderCaches.brushSurfaceOf(
        row,
        PictureId.first(resolveExposedFrameAt(row, frame)!.id),
      ),
    );

    /// Turned a quarter about where the 64×36 take is laid.
    const turnedAQuarter = ui.Rect.fromLTRB(1152, 795, 1188, 859);

    testWidgets('its reference fx standing somewhere else decodes nothing '
        'again — the frame stays where the movie is laid, and the canvas '
        'moves it there (F-374-Q1)', (tester) async {
      final (s, row, fake) = await placed(tester);
      await shownAt(tester, s, row);
      final asked = fake.asked.length;

      await typed(tester, s, row, '200, 100');

      expect(
        await shownAt(tester, s, row),
        const ui.Rect.fromLTRB(1138, 809, 1202, 845),
      );
      expect(fake.asked.length, asked, reason: '「굳이 다시 그릴필요도없고」');
      // Where the installed picture was laid — what the editing canvas
      // moves it from.
      final layer = s.layerById(row.id)!;
      expect(
        s.movieCels.laidAt(
          s.brushFrameKeyForCut(
            s.requireActiveCut,
            row.id,
            PictureId.first(resolveExposedFrameAt(layer, 0)!.id),
          ),
        ),
        TransformPose(center: CanvasPoint(x: 1170, y: 827)),
      );
      expect(
        layerPlacementAt(
          cut: s.requireActiveCut,
          layer: layer,
          frameIndex: 0,
        )!.apply(CanvasPoint(x: 1138, y: 809)),
        CanvasPoint(x: 168, y: 82),
      );
      await tester.pumpAndSettle();
    });

    testWidgets('a movie swapped in is the one decoded — the cel keeps its '
        'key, and a picture of the other movie is not what it shows',
        (tester) async {
      final (s, row, fake) = await placed(tester);
      await shownAt(tester, s, row);

      expect(
        await tester.runAsync(
          () => s.importDoors.swapReference(
            layerIds: [row.id],
            path: otherPath,
          ),
        ),
        [isA<ReferenceLaid>()],
      );
      final asked = fake.asked.length;
      await shownAt(tester, s, row);

      expect(
        fake.openedAt.map((opened) => opened.path),
        contains(normalizedMediaPath(otherPath)),
      );
      expect(
        fake.asked.length,
        greaterThan(asked),
        reason: 'the frame is decoded from the movie the row shows now',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('🎯rasterizing a movie its reference fx moved and left '
        'standing bakes the frames where it stands — no key (H86) — one '
        'undo for both', (tester) async {
      final (s, row, _) = await placed(tester);
      await typed(tester, s, row, '200, 100');

      await rasterized(tester, s, row);

      final baked = s.layerById(row.id)!;
      expect(baked.mediaReference, isNull);
      expect(inkAt(s, baked, 0), const ui.Rect.fromLTRB(168, 82, 232, 118));
      expect(baked.transformTrack.isEmpty, isTrue, reason: 'no key');

      s.undo();
      expect(s.layerById(row.id)!.mediaReference, isNotNull);
      expect(s.layerById(row.id)!.transformTrack.isEmpty, isTrue);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('rasterizing bakes the frames where a movie its reference fx '
        'MOVES is laid, and the move becomes the row\'s own keys — the '
        'picture where it stood (F-374-Q3 · H86-Q1), one undo for both', (
      tester,
    ) async {
      final (s, row, _) = await placed(tester);
      s.cutCommandCoordinator.updateLayerReferenceFx(
        layerId: row.id,
        fx: TransformTrack.empty().copyWith(
          position: PropertyTrack<CanvasPoint>()
              .withKey(0, CanvasPoint(x: 200, y: 100))
              .withKey(12, CanvasPoint(x: 260, y: 100)),
        ),
      );

      await rasterized(tester, s, row);

      final baked = s.layerById(row.id)!;
      expect(baked.mediaReference, isNull);
      expect(inkAt(s, baked, 0), const ui.Rect.fromLTRB(1138, 809, 1202, 845));
      expect(
        baked.transformTrack.position.keys.map(
          (frame, key) => MapEntry(frame, key.value),
        ),
        {0: CanvasPoint(x: 200, y: 100), 12: CanvasPoint(x: 260, y: 100)},
      );
      expect(
        layerPlacementAt(
          cut: s.requireActiveCut,
          layer: baked,
          frameIndex: 0,
        )!.apply(CanvasPoint(x: 1138, y: 809)),
        CanvasPoint(x: 168, y: 82),
      );

      s.undo();
      expect(s.layerById(row.id)!.mediaReference, isNotNull);
      expect(s.layerById(row.id)!.transformTrack.isEmpty, isTrue);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯③ a movie its row\'s transform cannot carry the move of '
        'bakes each frame where its reference fx stands it there — a cel '
        'apiece as it turns, the row\'s transform as it was (F-374-Q7 · '
        '「움직이는 참조는 움직이는 프레임마다 한 장」)', (tester) async {
      final (s, row, _) = await placed(tester);
      squashedAndTurning(s, row);
      expect(
        await tester.runAsync(
          () => s.importDoors.bakeReferenceAsSeen(
            cutId: s.requireActiveCut.id,
            layerId: row.id,
          ),
        ),
        isFalse,
        reason: 'a movie\'s frames are decoded, not its one cel moved',
      );

      expect(await rasterized(tester, s, row), isTrue);

      final baked = s.layerById(row.id)!;
      expect(baked.mediaReference, isNull);
      expect(baked.transformTrack, squashed);
      expect(inkAt(s, baked, 0), const ui.Rect.fromLTRB(1138, 809, 1202, 845));
      expect(inkAt(s, baked, 12), turnedAQuarter);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a movie trimmed at its head, slower than the cut: each '
        'position stands where the fx stands it on ITS frame of the cut — a '
        'cel wherever the movie or the move changes, the block where it '
        'was', (tester) async {
      final (s, row, _) = await placed(tester, fps: 8);
      s.activeCutControllers.timelineController.shiftExposureEdge(
        layerId: row.id,
        blockStartIndex: 0,
        edge: TimelineBlockEdge.start,
        delta: 6,
      );
      squashedAndTurning(s, row);

      expect(await rasterized(tester, s, row), isTrue);

      final baked = s.layerById(row.id)!;
      expect(baked.timeline.firstKey(), 6, reason: 'where the trim left it');
      FrameId celAt(int frame) => resolveExposedFrameAt(baked, frame)!.id;
      expect(
        celAt(7),
        isNot(celAt(6)),
        reason: 'one picture of the movie, turned on',
      );
      expect(
        celAt(13),
        celAt(12),
        reason: 'neither the movie nor the move changes',
      );
      expect(inkAt(s, baked, 12), turnedAQuarter);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('🎯a movie whose cel another use shows is rasterized with it '
        '— both expose ONE bank of cels, a cel for each picture of the movie '
        'they show, and one undo gives both back (F-374-Q10)', (
      tester,
    ) async {
      final (s, row, fake) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      final before = [s.layerById(row.id)!, s.layerById(copy)!];
      fake.asked.clear();

      expect(await rasterized(tester, s, row), isTrue);

      final baked = s.layerById(row.id)!;
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect(bakedCopy.frames, baked.frames);
      expect(
        baked.frames,
        hasLength(drawingBlocks(before.first.timeline).single.length),
        reason: 'a cel a position, as the row alone takes — not one more',
      );
      expect(
        fake.asked,
        hasLength(baked.frames.length),
        reason: 'a picture both show is decoded once, for its one cel',
      );
      expect(
        bakedCopy.timeline,
        baked.timeline,
        reason: 'the same pictures, the same cels',
      );

      s.undo();
      expect([s.layerById(row.id)!, s.layerById(copy)!], before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a movie\'s uses each take their own way: the copy its '
        'transform cannot carry shows its frames where its fx turns them, '
        'in cels of its own — and a picture both show is one cel '
        '(F-374-Q10)', (tester) async {
      final (s, row, _) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      squashedAndTurning(s, s.layerById(copy)!);

      expect(await rasterized(tester, s, row), isTrue);

      final baked = s.layerById(row.id)!;
      final bakedCopy = s.layerById(copy)!;
      FrameId celAt(Layer layer, int frame) =>
          resolveExposedFrameAt(layer, frame)!.id;
      expect(bakedCopy.frames, baked.frames, reason: 'one bank');
      expect(
        celAt(bakedCopy, 0),
        celAt(baked, 0),
        reason: 'not turned yet: the picture the row shows there',
      );
      expect(celAt(bakedCopy, 12), isNot(celAt(baked, 12)));
      expect(inkAt(s, bakedCopy, 12), turnedAQuarter);
      expect(inkAt(s, baked, 12), const ui.Rect.fromLTRB(1138, 809, 1202, 845));
      expect(bakedCopy.transformTrack, squashed);
      await tester.pump(const Duration(minutes: 1));
    });

    // ↩️Left as it was, and every other use with it, till 2027-01-01: no verb
    // was thought to leave a movie in two blocks, and a block duplicated does.
    testWidgets('a movie a use of which exposes it in two blocks is '
        'rasterized with every other use — each block the movie from its '
        'start, in the cels the row shows', (tester) async {
      final (s, row, _) = await placed(tester);
      final copy = s.cutCommandCoordinator.linkDuplicateLayer(
        cutId: s.requireActiveCut.id,
        layerId: row.id,
        insertionIndex: 0,
      );
      s.repository.updateLayer(
        layerId: copy,
        update: (layer) => layer.copyWith(
          timeline: {
            0: TimelineExposure.drawing(layer.frames.single.id, length: 4),
            8: TimelineExposure.drawing(layer.frames.single.id, length: 4),
          },
        ),
      );
      final before = [s.layerById(row.id)!, s.layerById(copy)!];
      expect(drawingBlocks(before.last.timeline), hasLength(2));

      expect(await rasterized(tester, s, row), isTrue);

      final baked = s.layerById(row.id)!;
      final bakedCopy = s.layerById(copy)!;
      expect([baked.mediaReference, bakedCopy.mediaReference], [null, null]);
      expect(bakedCopy.frames, baked.frames, reason: 'one bank');
      FrameId? celAt(Layer layer, int frame) =>
          resolveExposedFrameAt(layer, frame)?.id;
      final shown = [for (var at = 0; at < 4; at += 1) celAt(baked, at)];
      expect(shown, everyElement(isNotNull));
      expect(
        [for (var at = 0; at < 12; at += 1) celAt(bakedCopy, at)],
        [...shown, null, null, null, null, ...shown],
      );

      s.undo();
      expect([s.layerById(row.id)!, s.layerById(copy)!], before);
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('a movie row changed while its file is opened is left as it '
        'is now — nothing is rasterized', (tester) async {
      final (s, row, _) = await placed(tester);
      final moved = TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 200, y: 100),
        ),
      );

      final answer = await tester.runAsync(() {
        final rasterize = s.importDoors.rasterizeReferenceFrames(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        );
        // Lands while the movie is being opened.
        s.cutCommandCoordinator.updateLayerReferenceFx(
          layerId: row.id,
          fx: moved,
        );
        return rasterize;
      });

      expect(answer, isFalse);
      final now = s.layerById(row.id)!;
      expect(now.mediaReference!.fx, moved);
      expect(now.frames, row.frames);
      await tester.pump(const Duration(minutes: 1));
    });
  });

  group('a PDF\'s pages', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anicel-i68-pdf');
    });

    tearDown(() {
      PdfRenderService.debugResetForTests();
      deleteTempQuietly(tempDir);
    });

    /// [pdf]'s pages from [inFrame] to [outFrame] placed as a reference on
    /// a 200×100 canvas, contained: a 100×50 first page stands at twice its
    /// size, every page laid 1:1 in the canvas's middle.
    Future<(EditorSessionManager, Layer)> placed(
      WidgetTester tester,
      FakePdfDocument pdf, {
      int inFrame = 0,
      int? outFrame,
    }) async {
      PdfRenderService.debugOpenerOverride = (_) async => pdf;
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.playbackRig.prerenderScheduler.beginInputHold();
      await tester.runAsync(() async {
        s.cutVerbs.resizeActiveCutCanvas(
          const CanvasSize(width: 200, height: 100),
        );
        final path = '${tempDir.path}${Platform.pathSeparator}conte.pdf';
        await File(path).writeAsBytes(const [0x25, 0x50, 0x44, 0x46]);
        expect(
          await s.importDoors.importPdfFile(
            path: path,
            destination: ImportDestination.activeCutLayer,
            copyIntoProject: false,
            fit: MediaFitMode.contain,
            inFrame: inFrame,
            outFrame: outFrame,
          ),
          isTrue,
        );
      });
      final row = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.mediaReference != null,
      );
      return (s, row);
    }

    testWidgets('🎯every page of a reference stands at ITS pose over the '
        'page\'s own size — a bigger page stands bigger, not fitted again — '
        'each laid 1:1, rendered once at its own size (F-374-Q5)',
        (tester) async {
      final pdf = FakePdfDocument(
        pageSizes: const [ui.Size(100, 50), ui.Size(200, 100)],
      );
      final (s, row) = await placed(tester, pdf);

      expect(
        row.mediaReference!.pose,
        TransformPose.uniform(center: CanvasPoint(x: 100, y: 50), zoom: 2),
      );
      expect(
        row.mediaReference!.pictureSize,
        const CanvasSize(width: 100, height: 50),
      );
      expect(inkOf(celOf(s, row, 0)), const ui.Rect.fromLTRB(50, 25, 150, 75));
      expect(inkOf(celOf(s, row, 1)), const ui.Rect.fromLTRB(0, 0, 200, 100));
      expect(
        [for (final (_, width, height) in pdf.renderRequests) (width, height)],
        [(100, 50), (200, 100)],
        reason: 'the vector source rasters once, at the page\'s own size',
      );
      final placement = layerPlacementAt(
        cut: s.requireActiveCut,
        layer: s.layerById(row.id)!,
        frameIndex: 1,
      )!;
      expect(
        [
          placement.apply(CanvasPoint(x: 0, y: 0)),
          placement.apply(CanvasPoint(x: 200, y: 100)),
        ],
        [CanvasPoint(x: -100, y: -50), CanvasPoint(x: 300, y: 150)],
        reason: 'the reference\'s pose over a 200×100 page — twice its own '
            'size, not fitted to the canvas again',
      );
    });

    testWidgets('🎯placing renders EACH page from its own page of the file — '
        'counted from the span\'s IN, not from the row\'s first cel — each '
        'at its own size, and lets each render go once laid', (tester) async {
      final pdf = FakePdfDocument(
        pageSizes: const [ui.Size(100, 50), ui.Size(100, 50), ui.Size(60, 30)],
      );
      final (s, row) = await placed(tester, pdf, inFrame: 1);

      expect([for (final frame in row.frames) frame.filePicture], [1, 2]);
      expect(
        pdf.renderRequests,
        [(1, 100, 50), (2, 60, 30)],
        reason: 'each page once, at its own size',
      );
      for (final (index, ink) in [
        (0, const ui.Rect.fromLTRB(50, 25, 150, 75)),
        (1, const ui.Rect.fromLTRB(70, 35, 130, 65)),
      ]) {
        final cel = celOf(s, row, index);
        expect(inkOf(cel), ink);
        expect(
          colourAt(cel, 100, 50),
          rgbaOf(FakePdfDocument.pageColor(index + 1)),
          reason: 'cel $index is page ${index + 1}',
        );
      }
      expect(
        row.mediaReference!.pictureSize,
        const CanvasSize(width: 100, height: 50),
        reason: 'the size the row says is its first cel\'s page',
      );
      expect(
        pdf.renders.where((image) => !image.debugDisposed),
        isEmpty,
        reason: 'a page rendered for the placing is let go of once laid',
      );
    });

    testWidgets('one page kept from the middle is a still that says WHICH '
        'page it is — and that page is the one laid', (tester) async {
      final pdf = FakePdfDocument(
        pageSizes: const [ui.Size(100, 50), ui.Size(100, 50), ui.Size(100, 50)],
      );
      final (s, row) = await placed(tester, pdf, inFrame: 2, outFrame: 2);

      expect(row.frames.single.filePicture, 2);
      expect(pdf.renderRequests, [(2, 100, 50)]);
      expect(
        colourAt(celOf(s, row, 0), 100, 50),
        rgbaOf(FakePdfDocument.pageColor(2)),
      );
    });
  });

  // I-68 「가」 (유저 2026-10-10): each cel of a GIF says which picture of the
  // file it is — the picture a one-frame still takes of a file swapped in.
  // ↩️Its frames were laid again by it where the fx stood still, until
  // F-374-Q1.
  group('a GIF\'s frames', () {
    late Directory tempDir;
    const white = [255, 255, 255, 255];
    const black = [0, 0, 0, 255];

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anicel-i68-gif');
    });

    tearDown(() => deleteTempQuietly(tempDir));

    /// The black · white · black GIF from its second frame to [outFrame],
    /// contained as a reference on a 100×100 canvas: to its end, two cels
    /// — white, then black — each its 1×1 picture laid 1:1 at pixel
    /// (50, 50), the pose filling the canvas with it.
    Future<(EditorSessionManager, Layer)> placed(
      WidgetTester tester, {
      int? outFrame,
    }) async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.playbackRig.prerenderScheduler.beginInputHold();
      await tester.runAsync(() async {
        s.cutVerbs.resizeActiveCutCanvas(
          const CanvasSize(width: 100, height: 100),
        );
        expect(
          await s.importDoors.importImageFile(
            path: await writeThreeFrameGif(tempDir, 'walk.gif'),
            destination: ImportDestination.activeCutLayer,
            copyIntoProject: false,
            fit: MediaFitMode.contain,
            inFrame: 1,
            outFrame: outFrame,
          ),
          isTrue,
        );
      });
      final row = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.mediaReference != null,
      );
      return (s, row);
    }

    testWidgets('🎯each cel says which picture of the FILE it is — from the '
        'span\'s IN — so the row has the reference fx', (tester) async {
      final (s, row) = await placed(tester);

      expect([for (final frame in row.frames) frame.filePicture], [1, 2]);
      for (final (index, colour) in [(0, white), (1, black)]) {
        final cel = celOf(s, row, index);
        expect(inkOf(cel), const ui.Rect.fromLTRB(50, 50, 51, 51));
        expect(colourAt(cel, 50, 50), colour, reason: 'cel $index');
      }
      expect(
        timelineLanesForLayer(
          layer: row,
          session: s,
          expandedGroupKeys: const {},
        ).first.laneId,
        referenceGroupLaneId,
      );
    });

    testWidgets('one frame kept is a still that says WHICH frame it is — '
        'the white one', (tester) async {
      final (s, row) = await placed(tester, outFrame: 1);

      expect(row.frames.single.filePicture, 1);
      final cel = celOf(s, row, 0);
      expect(inkOf(cel), const ui.Rect.fromLTRB(50, 50, 51, 51));
      expect(colourAt(cel, 50, 50), white);
    });

    // ⓐ (유저 2026-10-10 「추천대로가자」): a swap keeps the picture's number
    // — the file is all that changes (as laying the file again did, until
    // F-374-Q1).
    testWidgets('🎯a still that is one frame takes the SAME frame of a file '
        'swapped in — another GIF\'s 2nd, not its 1st — and a file with no '
        'such frame is not taken: the answer names the one it lacks',
        (tester) async {
      final (s, row) = await placed(tester, outFrame: 1);
      final files = (await tester.runAsync(
        () async => (
          // red · blue · red
          gif: await writeThreeFrameGif(
            tempDir,
            'other.gif',
            colours: const [0xFF0000, 0x0000FF],
          ),
          png: await writeSolidPng(
            tempDir,
            'bg.png',
            width: 1,
            height: 1,
            rgba: 0x00FF00FF,
          ),
        ),
      ))!;

      expect(
        await tester.runAsync(
          () => s.importDoors.swapReference(
            layerIds: [row.id],
            path: files.png,
          ),
        ),
        [lacks(1)],
      );
      expect(s.layerById(row.id), row, reason: 'nothing changed');

      expect(
        await tester.runAsync(
          () => s.importDoors.swapReference(
            layerIds: [row.id],
            path: files.gif,
          ),
        ),
        [isA<ReferenceLaid>()],
      );
      expect(
        colourAt(celOf(s, row, 0), 50, 50),
        [0, 0, 255, 255],
        reason: 'its 2nd frame, blue — not its 1st, red',
      );
      await tester.pump(const Duration(minutes: 1));
    });

    testWidgets('rasterizing lets go of which picture each cel was, with the '
        'file — its undo gives both back, its redo takes them again',
        (tester) async {
      final (s, row) = await placed(tester);
      List<int?> pictures() => [
        for (final frame in s.layerById(row.id)!.frames) frame.filePicture,
      ];

      // Fitted to the canvas, the GIF shows at a size other than its lay:
      // it bakes where it stands, at that size (H86).
      await tester.runAsync(
        () => s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: row.id,
        ),
      );
      expect(s.layerById(row.id)!.mediaReference, isNull);
      expect(pictures(), [null, null]);

      s.undo();
      expect(s.layerById(row.id)!.mediaReference, isNotNull);
      expect(pictures(), [1, 2]);
      expect(referenceRedrawFor(s.layerById(row.id)!), ReferenceSwap.pictures);

      s.redo();
      expect(pictures(), [null, null]);
      await tester.pump(const Duration(minutes: 1));
    });
  });
}
