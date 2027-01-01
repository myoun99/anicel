import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/home_page.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/conte_book.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/fixed_thumbnails.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/app_camera_look_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/fx_plugins/installed_fx_plugins.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/outline_clipper.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart'
    show
        CanvasActiveLayerRow,
        CanvasStackRow,
        EngineStackScreen,
        waitsForItsSteps;
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/canvas/viewport_canvas_transform.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_live.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart'
    show exportFrameGround;
import 'package:anicel/src/ui/panel_pictures.dart' show PanelPictures;
import 'package:anicel/src/ui/media/viewer_render_tier.dart'
    show pictureRenderWidthFor;
import 'package:anicel/src/ui/sheet/sheet_image_cache.dart'
    show SheetImageLookup;
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart';
import 'package:anicel/src/ui/sheet/sheet_photos.dart' show SheetPhotosPainter;
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/sheet/unread_sheet_ink.dart';
import 'package:anicel/src/ui/sheet_painting.dart' show sheetPictureQuality;
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show offsetAlong, partAcross;
import 'package:anicel/src/ui/widgets/cursor_notice.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/the_tree_goes_first.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🚨A CONTE PICTURE TAKES THE PEN INTO ITS BLOCK'S CEL (유저 2026-09-25,
/// conte-drawing-target: 「그림 칸 안의 부분은 그 블록의 콘티 레이어
/// 그림으로」 · 「진짜 하나의 용지처럼. 데이터는 나누더라도」 · 「보이는
/// 거 = 결과」).
///
/// A stroke started on a cell's picture lands in the cel the picture shows
/// — through the camera and the layer's placement, the maps the picture is
/// printed by — and each cell it runs on into keeps its own piece, the
/// canvas beyond the camera none (유저 2026-12-30, F-756: 「옆칸에만」). While the brush is on, the picture is the cut's
/// live composite (유저 답 conte-picture-display-Q1 「실시간 합성
/// (정확)」), so the stroke shows in it while it is drawn.
void main() {
  opensTheEnginesScreens();
  const canvas = CanvasSize(width: 640, height: 360);
  const cutId = CutId('39');
  const layerId = LayerId('sb');
  const frameId = FrameId('sb-0');

  /// [rowPose]: where the conte row lies on the canvas — as it is drawn,
  /// when null. [effects]: the row's chain.
  Cut cut({
    TransformPose? rowPose,
    List<LayerEffect> effects = const [],
  }) => Cut(
    id: cutId,
    name: '39',
    duration: 10,
    canvasSize: canvas,
    layers: [
      Layer(
        id: layerId,
        name: 'SB',
        kind: LayerKind.storyboard,
        frames: [Frame(id: frameId, duration: 1)],
        timeline: const {
          0: TimelineExposure.drawing(frameId, length: 10),
        },
        transformTrack: rowPose == null
            ? null
            : TransformTrack(keyframes: {0: rowPose}),
        effects: effects,
      ),
    ],
  );

  Project project({
    TransformPose? rowPose,
    List<LayerEffect> effects = const [],
  }) => Project(
    id: const ProjectId('conte-project'),
    name: 'Conte',
    createdAt: DateTime.utc(2026, 9, 26),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [cut(rowPose: rowPose, effects: effects)],
      ),
    ],
  );

  BrushFrameKey celKeyOf(Cut cut, LayerId layer, FrameId frame) =>
      BrushFrameKey(
        projectId: const ProjectId('conte-project'),
        trackId: const TrackId('track'),
        cutId: cut.id,
        layerId: layer,
        pictureId: PictureId.first(frame),
      );

  bool inkAt(BitmapSurface? surface, Offset pixel) =>
      surface != null &&
      (surfaceRgbaInPlace(surface, pixel.dx.floor(), pixel.dy.floor()) ?? 0) !=
          0;

  Future<void> stroke(
    WidgetTester tester,
    Offset origin,
    List<Offset> path,
  ) async {
    final gesture = await tester.startGesture(origin + path.first, pointer: 7);
    await tester.pump();
    for (final point in path.skip(1)) {
      await gesture.moveTo(origin + point);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
  }

  group('the sheet\'s ink layer', () {
    late ContePageLayout page;
    late ConteInkController ink;
    late ContePictureInkController cels;
    late BrushFrameStore store;
    late BrushEditCacheInvalidationSink told;
    late HistoryManager history;
    late ContePicture picture;

    /// The layer of the cel the hand stands on, by its number.
    var stoodOn = 1;
    String? whyNot;
    setUp(() {
      stoodOn = 1;
      whyNot = null;
    });

    /// The name the band of a block not yet written on is written under.
    String bandOf(ContePlacedCell cell) => 'band-${cell.source.startFrame}';

    /// [seen]: the panel's view of the sheet, by where its picture lies —
    /// the sheet as it is, when null. [holding]: what stands in the store
    /// before the panel does.
    Future<Offset> pump(
      WidgetTester tester,
      CameraPose pose, {
      TransformPose? rowPose,
      CanvasViewport Function(Rect picture)? seen,
      void Function(BrushFrameStore store, BrushFrameKey cel)? holding,
    }) async {
      final drawn = cut(rowPose: rowPose);
      page = layoutConteSheet(
        buildConteSheetSource(project(rowPose: rowPose)),
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      ).first;
      final metrics = page.metrics;
      ink = ConteInkController()..syncGeometry(metrics);
      addTearDown(ink.dispose);
      store = BrushFrameStore();
      told = BrushEditCacheInvalidationSink();
      cels = ContePictureInkController(
        cels: store,
        cacheInvalidationSink: told,
      );
      addTearDown(cels.dispose);
      history = HistoryManager();
      final strokeActive = ValueNotifier<bool>(false);
      addTearDown(strokeActive.dispose);
      final strokes = SheetInkStrokes();
      addTearDown(strokes.dispose);
      final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brush.dispose);
      // The picture's live stroke, let go after the views drawing into it
      // (tear-downs run last-added first).
      final stroke = ActiveStrokeOverlayModel();
      addTearDown(stroke.dispose);
      theTreeGoesFirst(tester);
      picture = contePictures(page, (
        cutOf: (id) => id == cutId ? drawn : null,
        celKeyOf: (cut, layer, picture) =>
            celKeyOf(cut, layer, picture.cel).atLayer(picture.number),
        pictureStoodOn: (cel) => PictureId.at(cel.id, stoodOn),
        refusalIn: (cel) => whyNot,
        cameraViewOf: (cut, frame) => (
          pose: pose,
          frameSize: canvas,
          landing: PictureLanding.fitted,
        ),
        // The cut has its conte row.
        conteCelOf: (cut) => null,
        refusalOf: (_) => null,
      ), (id) => stroke).single;
      holding?.call(store, picture.window.key);

      await tester.binding.setSurfaceSize(
        Size(metrics.pageWidth + 40, metrics.pageHeight + 40),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: metrics.pageWidth,
                height: metrics.pageHeight,
                child: ConteInkLayer(
                  controller: ink,
                  pages: [(page: page, at: Offset.zero)],
                  brushToolState: brush,
                  historyManager: history,
                  viewport: seen?.call(picture.shown) ?? CanvasViewport(),
                  strokeActive: strokeActive,
                  strokes: strokes,
                  anEditMayBegin: null,
                  readsOn: null,
                  pictures: cels,
                  pictureWindows: [picture.window],
                  unwrittenInkIdOf: bandOf,
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getTopLeft(find.byType(ConteInkLayer));
    }

    testWidgets('the pen lands through the camera: the picture\'s middle is '
        'the pose\'s centre on the cel, and a step right on the paper is a '
        'step DOWN the canvas under a camera turned 90° — halved by its '
        'frame at half its size', (tester) async {
      final pose = CameraPose(
        center: CanvasPoint(x: 320, y: 180),
        scale: 0.5,
        rotationDegrees: 90,
      );
      final origin = await pump(tester, pose);
      final shown = picture.shown;
      const step = 24.0;
      await stroke(tester, origin, [
        shown.center,
        shown.center + const Offset(step / 2, 0),
        shown.center + const Offset(step, 0),
      ]);

      // Paper units per camera pixel, and the frame's scale on top of it.
      final along = step / (shown.width / canvas.width) * pose.scale;
      final cel = store.bakedSurfaceOrNull(picture.window.key);
      expect(inkAt(cel, const Offset(320, 180)), isTrue);
      expect(
        inkAt(cel, Offset(320, 180 + along)),
        isTrue,
        reason:
            'a camera turned clockwise shows the world turned back: right '
            'on the paper is down the canvas',
      );
      expect(
        inkAt(cel, Offset(320 + along, 180)),
        isFalse,
        reason: 'unturned, the stroke would have gone right',
      );
      expect(
        inkAt(cel, Offset(320, 180 + 2 * along)),
        isFalse,
        reason: 'at its own size, it would have gone twice as far',
      );
    });

    testWidgets('🎯the pen draws into the layer of the cel stood on', (
      tester,
    ) async {
      stoodOn = 2;
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180)),
      );
      final middle = picture.shown.center;
      await stroke(tester, origin, [middle, middle + const Offset(12, 0)]);
      final first = celKeyOf(cut(), layerId, frameId);
      expect(
        inkAt(
          store.bakedSurfaceOrNull(first.atLayer(2)),
          const Offset(320, 180),
        ),
        isTrue,
      );
      expect(store.bakedSurfaceOrNull(first), isNull);
    });

    testWidgets('🚨a layer that is shut takes no ink, and says why', (
      tester,
    ) async {
      whyNot = 'the layer is hidden';
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180)),
      );
      final middle = picture.shown.center;
      await stroke(tester, origin, [middle, middle + const Offset(12, 0)]);
      expect(store.bakedSurfaceOrNull(picture.window.key), isNull);
      expect(history.undoCount, 0);
      expect(cursorNotices.message, 'the layer is hidden');
      // The notice goes of itself.
      await tester.pump(CursorNoticeController.defaultDuration);
    });

    // 관제 2026-12-23, the canvas's question asked of a picture: its window
    // shows a cel that would not read as nothing till it is told that it
    // does, and a pen can come down first.
    testWidgets('🚨a stroke on a picture whose cel reads again, its window '
        'showing nothing still, lands on what the cel holds — and one undo '
        'is what it held', (tester) async {
      final held = BitmapSurface(
        canvasSize: canvas,
        tileSize: defaultCelTileSize,
        tiles: {
          for (var y = 0; y * defaultCelTileSize < canvas.height; y += 1)
            for (var x = 0; x * defaultCelTileSize < canvas.width; x += 1)
              TileCoord(x: x, y: y): BitmapTile(
                size: defaultCelTileSize,
                pixels: Uint8List.fromList([
                  for (
                    var at = 0;
                    at < defaultCelTileSize * defaultCelTileSize;
                    at += 1
                  ) ...const [0x30, 0x60, 0x90, 0xFF],
                ]),
              ),
        },
      );
      Map<TileCoord, Uint8List> pixelsOf(BitmapSurface? surface) => {
        for (final MapEntry(:key, :value) in surface!.tiles.entries)
          key: Uint8List.fromList(value.pixels),
      };

      /// The cel once drawn on, and once that is undone.
      Future<List<Map<TileCoord, Uint8List>>> drawnOn({
        required bool away,
      }) async {
        void Function()? back;
        final origin = await pump(
          tester,
          CameraPose(center: CanvasPoint(x: 320, y: 180)),
          holding: (store, cel) {
            final path = keepInAFile(store, {cel: held})[cel]!.filePath;
            if (away) {
              final gone = File(path).renameSync('$path.away');
              back = () => gone.renameSync(path);
            }
          },
        );
        final cel = picture.window.key;
        expect(
          cels.sessionStateFor(canvas, cel).canvasState.currentSurface
              .holdsNothing,
          away,
          reason: '⛔premise: shown as nothing where it would not read',
        );
        back?.call();
        expect(store.bakedSurfaceOrNull(cel), isNotNull);

        final middle = picture.shown.center;
        await stroke(tester, origin, [
          middle,
          middle + const Offset(12, 0),
          middle + const Offset(24, 0),
        ]);
        expect(history.undoCount, 1, reason: '⛔premise: one stroke');
        final drawn = pixelsOf(store.bakedSurfaceOrNull(cel));
        history.undo();
        await tester.pump();
        final undone = pixelsOf(store.bakedSurfaceOrNull(cel));
        await tester.pumpWidget(const SizedBox());
        return [drawn, undone];
      }

      final [expected, _] = await drawnOn(away: false);
      expect(
        expected,
        isNot(pixelsOf(held)),
        reason: '⛔premise: the stroke is seen on it',
      );
      final [drawn, undone] = await drawnOn(away: true);
      expect(drawn, expected);
      expect(undone, pixelsOf(held));
    });

    // 🗣️F-256-Q1 (유저 2026-10-06): 「가른다 — AE 처럼 Scale X · Y(마이너스 =
    // 반전)」. A row's placement is no longer a zoom, a turn and a move: the
    // pen goes to its cel through one no viewport can say.
    group('through a row\'s placement', () {
      // The camera shows the canvas as it is.
      final still = CameraPose(center: CanvasPoint(x: 320, y: 180));

      testWidgets('🚨a row STRETCHED along one axis: a step right on the '
          'paper is half as far along the cel, a step down twice as far', (
        tester,
      ) async {
        final origin = await pump(
          tester,
          still,
          rowPose: TransformPose(
            center: CanvasPoint(x: 320, y: 180),
            scaleX: 2,
            scaleY: 0.5,
          ),
        );
        final shown = picture.shown;
        const right = 24.0;
        const down = 12.0;
        await stroke(tester, origin, [
          shown.center,
          shown.center + const Offset(right / 2, 0),
          shown.center + const Offset(right, 0),
        ]);
        await stroke(tester, origin, [
          shown.center,
          shown.center + const Offset(0, down / 2),
          shown.center + const Offset(0, down),
        ]);

        // Canvas pixels per paper unit.
        final perPaper = canvas.width / shown.width;
        final cel = store.bakedSurfaceOrNull(picture.window.key);
        expect(inkAt(cel, const Offset(320, 180)), isTrue);
        expect(
          inkAt(cel, Offset(320 + right * perPaper / 2, 180)),
          isTrue,
          reason: 'twice as wide on the canvas: half as far in the cel',
        );
        expect(
          inkAt(cel, Offset(320 + right * perPaper, 180)),
          isFalse,
          reason: 'read as it is drawn, the stroke would have gone this far',
        );
        expect(
          inkAt(cel, Offset(320, 180 + down * perPaper * 2)),
          isTrue,
          reason: 'half as tall on the canvas: twice as far in the cel',
        );
      });

      testWidgets('🚨a row FLIPPED: a step right on the paper is a step left '
          'along the cel', (tester) async {
        final origin = await pump(
          tester,
          still,
          rowPose: TransformPose(
            center: CanvasPoint(x: 320, y: 180),
            scaleX: -1,
          ),
        );
        final shown = picture.shown;
        const step = 24.0;
        await stroke(tester, origin, [
          shown.center,
          shown.center + const Offset(step / 2, 0),
          shown.center + const Offset(step, 0),
        ]);

        final along = step * canvas.width / shown.width;
        final cel = store.bakedSurfaceOrNull(picture.window.key);
        expect(inkAt(cel, const Offset(320, 180)), isTrue);
        expect(inkAt(cel, Offset(320 - along, 180)), isTrue);
        expect(
          inkAt(cel, Offset(320 + along, 180)),
          isFalse,
          reason: 'unflipped, the stroke would have gone right',
        );
      });

      // 🗣️F-737 (유저 2026-12-20), on a sheet: the row lies 200 to the right
      // of where it is drawn, and the sheet is moved so that the picture's
      // middle stands 10 inside the panel's left edge — what shows there is
      // the cel's pixel 120, whose own place is off the panel. ↩️Its view
      // was asked there, outside its box, and the pen drew nothing.
      testWidgets('🎯a row moved so that its own place is off the panel takes '
          'the pen where its picture shows', (tester) async {
        late Offset panned;
        final origin = await pump(
          tester,
          still,
          rowPose: TransformPose(center: CanvasPoint(x: 520, y: 180)),
          seen: (picture) {
            panned = Offset(10 - picture.center.dx, 0);
            return CanvasViewport(panX: panned.dx, panY: panned.dy);
          },
        );
        final pen = picture.shown.center + panned;
        await stroke(tester, origin, [
          pen,
          pen + const Offset(12, 0),
          pen + const Offset(24, 0),
        ]);

        final cel = store.bakedSurfaceOrNull(picture.window.key);
        expect(inkAt(cel, const Offset(120, 180)), isTrue);
      });

      // Keyed from 100 to −100, the frame halfway is a scale of zero: the
      // picture shows nothing of the row there, and has no pixel of its cel
      // to hand the pen.
      testWidgets('a row scaled to NOTHING on an axis: its picture takes no '
          'ink, and says nothing of it', (tester) async {
        final origin = await pump(
          tester,
          still,
          rowPose: TransformPose(
            center: CanvasPoint(x: 320, y: 180),
            scaleX: 0,
          ),
        );
        final shown = picture.shown;
        await stroke(tester, origin, [
          shown.center,
          shown.center + const Offset(12, 0),
          shown.center + const Offset(24, 0),
        ]);

        expect(tester.takeException(), isNull);
        final cel = store.bakedSurfaceOrNull(picture.window.key);
        expect(cel == null || cel.tiles.isEmpty, isTrue);
      });
    });

    testWidgets('🎯a stroke from the picture goes on out over its cell\'s band, '
        'whose ink keeps it there, and nothing of it past the camera (🗣️F-756-Q2, '
        '유저 2026-12-30: 「옆칸에만」) — ONE undo', (tester) async {
      // Closed in on the canvas's middle, so the canvas runs on past the
      // camera's frame.
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180), scale: 0.5),
      );
      final slot = picture.window.slot;
      final inside = slot.center;
      final outside = Offset(slot.right + 30, slot.center.dy);
      await stroke(tester, origin, [
        inside,
        Offset(slot.right - 10, inside.dy),
        Offset(slot.right + 10, inside.dy),
        outside,
      ]);

      final row = conteInkWindows(
        page,
        unwrittenInkIdOf: bandOf,
      ).singleWhere((window) => window.key == conteInkRowKey(cutId, 'band-0'));
      // The picture's middle is the pose's centre; past its edge, the
      // canvas the camera leaves out.
      const underInside = Offset(320, 180);
      final pastTheCamera = picture.window
          .surfaceShapeOf([
            outside,
            outside + const Offset(1, 0),
            outside + const Offset(0, 1),
          ])
          .points
          .first;
      expect(
        pastTheCamera.x,
        allOf(greaterThan(480), lessThan(canvas.width.toDouble())),
        reason: 'fixture: on the canvas, right of the camera\'s frame',
      );
      BitmapSurface? cel() => store.bakedSurfaceOrNull(picture.window.key);

      expect(inkAt(cel(), underInside), isTrue);
      expect(
        inkAt(cel(), Offset(pastTheCamera.x, pastTheCamera.y)),
        isFalse,
        reason: 'what no cell shows is kept nowhere',
      );
      BitmapSurface band() => ink
          .sessionStateFor(null, row.key)
          .canvasState
          .currentSurface;
      expect(inkAt(band(), row.placement.pixelOf(outside)), isTrue);
      expect(
        inkAt(band(), row.placement.pixelOf(inside)),
        isFalse,
        reason: 'under the picture the band keeps nothing',
      );

      expect(history.undoCount, 1);
      history.undo();
      expect(inkAt(cel(), underInside), isFalse);
      expect(ink.hasInkFor(null, row.key), isFalse);
      history.redo();
      expect(inkAt(cel(), underInside), isTrue);
      expect(inkAt(band(), row.placement.pixelOf(outside)), isTrue);
    });

    // F-216: a band's stroke runs on under the picture's edge by
    // [sheetInkApron], so the line meets the picture wherever a screen's
    // pixels put that edge — and only by that much.
    testWidgets('a stroke from the cell\'s band into its picture keeps a ring '
        'of itself past the picture\'s edge and nothing deeper — the '
        'picture\'s cel has it from there', (
      tester,
    ) async {
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180)),
      );
      final slot = picture.window.slot;
      final y = slot.center.dy;
      await stroke(tester, origin, [
        Offset(slot.right + 30, y),
        Offset(slot.right + 10, y),
        Offset(slot.right - 10, y),
        slot.center,
      ]);

      final row = conteInkWindows(
        page,
        unwrittenInkIdOf: bandOf,
      ).singleWhere((window) => window.key == conteInkRowKey(cutId, 'band-0'));
      final surface = ink.sessionStateFor(null, row.key).canvasState
          .currentSurface;
      bool keeps(double inside) => inkAt(
        surface,
        row.placement.pixelOf(Offset(slot.right - inside, y)),
      );
      expect(keeps(-2), isTrue, reason: 'fixture: the paper keeps its own');
      expect(keeps(sheetInkApron / 2), isTrue);
      expect(keeps(sheetInkApron + 1.5), isFalse);
      expect(
        inkAt(
          store.bakedSurfaceOrNull(picture.window.key),
          const Offset(320, 180),
        ),
        isTrue,
      );
    });

    // 실기 (I-127, 2026-11-01): 「떼는 순간 미리보기에서 사라집니다」 — nothing
    // over this layer builds it again.
    testWidgets('🚨the band shows its ink as it is — a stroke lifted, its '
        'undo, its redo', (tester) async {
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180)),
      );
      final slot = picture.window.slot;
      final y = slot.center.dy;
      await stroke(tester, origin, [
        Offset(slot.right + 30, y),
        Offset(slot.right + 20, y),
      ]);

      final row = conteInkWindows(
        page,
        unwrittenInkIdOf: bandOf,
      ).singleWhere((window) => window.key == conteInkRowKey(cutId, 'band-0'));
      // What the band's screen shows while the brush is on — the page's
      // ink screens ask the controller this ([SheetInkScreens]).
      bool viewHoldsInk() => !ink
          .shownSurfaceFor(null, row.key, drawing: true)!
          .holdsNothing;

      expect(viewHoldsInk(), isTrue, reason: 'the pen lifted, it stays');
      history.undo();
      await tester.pump();
      expect(viewHoldsInk(), isFalse, reason: 'undone, it is gone');
      history.redo();
      await tester.pump();
      expect(viewHoldsInk(), isTrue, reason: 'redone, it is back');
    });

    testWidgets('🚨a picture\'s window shows its cel\'s photos as they are — '
        'one put, its undo', (tester) async {
      await pump(tester, CameraPose(center: CanvasPoint(x: 320, y: 180)));
      int photosShown() => [
        for (final paint in tester.widgetList<CustomPaint>(
          find.descendant(
            of: find.byType(ConteInkLayer),
            matching: find.byType(CustomPaint),
          ),
        ))
          if (paint.painter case final SheetPhotosPainter photos)
            photos.photos.length,
      ].fold(0, (sum, count) => sum + count);
      expect(photosShown(), 0, reason: 'premise');

      cels.putPhoto(
        plane: picture.window.plane! as CanvasSize,
        key: picture.window.key,
        reference: photoOf(1).reference,
        historyManager: history,
      );
      await tester.pump();
      expect(photosShown(), 1);

      history.undo();
      await tester.pump();
      expect(photosShown(), 0);
    });

    // The cel is the canvas's: what shows it elsewhere — the timeline, the
    // panels' pictures, the playback — is made again only by being told.
    testWidgets('🚨the pictures made of the cel are told of a stroke on it, '
        'of the stroke undone and of a photo put there', (tester) async {
      final origin = await pump(
        tester,
        CameraPose(center: CanvasPoint(x: 320, y: 180)),
      );
      final cel = picture.window.key;
      Set<BrushFrameKey> toldOf() {
        final keys = {for (final change in told.brushFrames) change.frameKey};
        told.brushFrames.clear();
        return keys;
      }

      expect(toldOf(), isEmpty, reason: '⛔premise: nothing drawn yet');
      final middle = picture.shown.center;
      await stroke(tester, origin, [middle, middle + const Offset(24, 0)]);
      expect(toldOf(), {cel});
      history.undo();
      expect(toldOf(), {cel}, reason: 'undone');

      cels.putPhoto(
        plane: picture.window.plane! as CanvasSize,
        key: cel,
        reference: photoOf(1).reference,
        historyManager: history,
      );
      expect(toldOf(), {cel}, reason: 'a photo');
    });

    group('where the picture\'s cel would not read,', () {
      const window = ValueKey<String>('unread-cel-window');

      /// An edit of the picture asked of over [session], and its window up:
      /// the file its cel is kept in is gone.
      Future<void> asked(
        WidgetTester tester,
        EditorSessionManager session,
      ) async {
        await pump(
          tester,
          CameraPose(center: CanvasPoint(x: 320, y: 180)),
          holding: (store, cel) => keepInAFileThatIsGone(store, {
            cel: aCelOfManyColours(canvas, 0),
          }),
        );
        expect(
          aSheetEditMayBegin(
            tester.element(find.byType(ConteInkLayer)),
            session: session,
            ink: cels,
            window: picture.window,
          ),
          isFalse,
          reason: '⛔premise: it would not read',
        );
        expect(
          await settleAsync(
            tester,
            () => find.byKey(window).evaluate().isNotEmpty,
            step: const Duration(milliseconds: 50),
          ),
          isTrue,
          reason: '⛔premise: the window is up',
        );
        await tester.pumpAndSettle();
        expect(told.brushFrames, isEmpty, reason: '⛔premise: asked, not made');
      }

      Set<BrushFrameKey> toldOf() => {
        for (final change in told.brushFrames) change.frameKey,
      };

      testWidgets('🚨초기화 tells the pictures made of it, and the project it '
          'has work to save', (tester) async {
        final session = EditorSessionManager(initialProject: project());
        addTearDown(session.dispose);
        await asked(tester, session);
        final edits = session.projectFile.editCount;

        await tester.tap(
          find.byKey(const ValueKey<String>('unread-cel-reset')),
        );
        await tester.pumpAndSettle();
        expect(toldOf(), {picture.window.key});
        expect(session.projectFile.editCount, greaterThan(edits));
      });

      testWidgets('🚨마지막 저장 판 불러오기 puts on it what the session\'s file '
          'saved of it', (tester) async {
        final session = EditorSessionManager(initialProject: project());
        addTearDown(session.dispose);
        final cel = celKeyOf(cut(), layerId, frameId);
        final saved = aCelOfManyColours(canvas, 3);
        final folder = Directory.systemTemp.createTempSync('conte_saved_');
        deleteAfterSessionEnds(folder);
        final path = '${folder.path}/saved.anicel';
        await tester.runAsync(() async {
          final saving = BrushFrameStore()..storeBakedSurface(cel, saved);
          addTearDown(saving.dispose);
          await const AnicelFileService().save(
            project: session.repository.requireProject(),
            brushFrameStore: saving,
            filePath: path,
          );
        });
        session.projectFile.bindToSavedFile(
          path,
          mediaInFile: const {},
          fontsInFile: const {},
          cleanAsOf: 0,
        );
        await asked(tester, session);
        expect(picture.window.key, cel, reason: '⛔premise: the cel saved');

        await tester.tap(
          find.byKey(const ValueKey<String>('unread-cel-last-saved')),
        );
        expect(
          await settleAsync(
            tester,
            () => find.byKey(window).evaluate().isEmpty,
            step: const Duration(milliseconds: 50),
          ),
          isTrue,
          reason: 'taken, it goes',
        );
        expect(
          store
              .bakedSurfaceOrNull(cel)!
              .tiles[TileCoord(x: 0, y: 0)]!
              .pixels,
          saved.tiles[TileCoord(x: 0, y: 0)]!.pixels,
        );
        expect(toldOf(), {cel});
      });
    });
  });

  testWidgets('🚨in the app, who hears of the conte\'s pictures is the '
      'canvas\'s own caches', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-conte-button')),
    );
    await tester.pumpAndSettle();

    final conte = tester.widget<ConteTabHost>(find.byType(ConteTabHost));
    expect(
      conte.pictures!.cacheInvalidationSink,
      same(conte.session.renderCaches.cacheInvalidationHub),
    );
    await untilThePanelPicturesLand(tester, conte.thumbnails!);
  });

  /// The conte tab over [session], rebuilt as the workspace rebuilds it —
  /// and the cells' ink it was pumped with.
  Future<ConteInkController> pumpTheTab(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final cels = ContePictureInkController(
      cels: session.renderCaches.brushFrameStore,
    );
    addTearDown(cels.dispose);
    final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brush.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          // Rebuilt as the workspace rebuilds it: on the session and on the
          // pictures' cels (`workspace_tabs.dart`, F-80 ②).
          body: ListenableBuilder(
            listenable: Listenable.merge([session, ink, cels]),
            builder: (context, _) => ConteTabHost(
              session: session,
              thumbnails: null,
              viewport: seedFromRender(
                tester,
                onConteBody(session, CanvasViewport()),
              ),
              inkController: ink,
              pictures: cels,
              brushToolState: brush,
              brushAllowed: true,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ink;
  }

  /// The pen's window over the picture of cut 39's first frame — the page's
  /// free row has the next cut's too.
  SheetPictureWindow penOverThePicture(WidgetTester tester) => tester
      .widgetList<SheetInkLayer>(find.byType(SheetInkLayer))
      .single
      .windows
      .whereType<SheetPictureWindow>()
      .singleWhere((window) => window.id == 'picture-39-0');

  testWidgets('the panel composites the picture live: the stroke shows in it '
      'while it is drawn, from the pen\'s own overlay, and stays at the '
      'pen-up', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await itsToolsOpen(tester, session.renderCaches.framePictureStore);
    final ink = await pumpTheTab(tester, session);

    final cell = layoutConteSheet(
      buildConteSheetSource(session.repository.requireProject()),
      metrics: ConteSheetMetrics(
        cameraAspect: session.camera.cameraFrameAspect,
      ),
    ).first.cells.single;
    final live = find.byKey(
      const ValueKey<String>('conte-picture-live-picture-39-0'),
    );
    expect(live, findsOneWidget);
    final pageTopLeft = conteBodyTopLeft(tester);
    final centre = pageTopLeft + cell.pictureRect.center;
    final at = tester.renderObject<RenderBox>(live).globalToLocal(centre);

    /// The live composite's own screen: is there ink at [at] — anything but
    /// the ground it lays under what it draws?
    Future<bool> showsInk() async {
      final shot = await shotOfBox(
        tester,
        tester.renderObject<RenderBox>(theFrameScreenIn(live)),
      );
      return _inkAt(
        shot.rgba,
        shot.width,
        at * tester.view.devicePixelRatio,
      );
    }

    expect(await showsInk(), isFalse, reason: 'an empty cel');

    final gesture = await tester.startGesture(centre, pointer: 7);
    await tester.pump();
    await gesture.moveTo(centre + const Offset(6, 0));
    await tester.pump();
    await gesture.moveTo(centre + const Offset(12, 0));
    await tester.pump();

    expect(
      await showsInk(),
      isTrue,
      reason: 'the composite paints the pen\'s live stroke in the cel\'s place',
    );
    final shown = tester.widget<FramePictureView>(live);
    final pen = penOverThePicture(tester);
    expect(
      identical(shown.live!.activeSurfacePainter!.overlayModel, pen.overlay),
      isTrue,
      reason: 'one live stroke, drawn by the pen and painted by the picture',
    );

    await gesture.up();
    await tester.pumpAndSettle();

    expect(await showsInk(), isTrue, reason: 'the pen-up changes nothing');
    expect(
      session.cutById(cutId)!.layers,
      hasLength(1),
      reason: 'a picture of a cut with its conte row makes no other',
    );
    expect(
      ink.hasInkFor(
        null,
        conteInkRowKey(
          cutId,
          session.storyboardCursor.conteInkIdFor(cutId, 0),
        ),
      ),
      isFalse,
      reason: 'drawn on the picture only: the cell\'s ink got nothing',
    );
  });

  // 🗣️F-673 (유저 2026-12-09): 「…콘티용지패널 … 그린 잉크가 패널 줌
  // 조작할때마다 위치가 크게 흔들림」 — a picture drawn live on the paper
  // stands where it was drawn there through a zoom, as its windows do.
  testWidgets("🚨the live picture is laid on the conte's paper and carries "
      "its clock, and its shot stands where the paper's pictures stand", (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await itsToolsOpen(tester, session.renderCaches.framePictureStore);
    await pumpTheTab(tester, session);
    final live = find.byKey(
      const ValueKey<String>('conte-picture-live-picture-39-0'),
    );
    final page = find.ancestor(of: live, matching: find.byType(ConteBookPage));
    final paper = PictureUpViewScope.paperOf(tester.element(live))!;
    final shown = tester.widget<FramePictureView>(live);

    expect(shown.panelsView, paper.view);
    expect(shown.carriesTheOverlays, isTrue);
    expect(
      shown.placedOnPanel,
      offsetMoreOrLessEquals(tester.getTopLeft(live) - tester.getTopLeft(page)),
    );

    List<Offset> shot() => (tester
            .widget<ClipPath>(
              find
                  .descendant(
                    of: find.byType(ContePictureLive),
                    matching: find.byType(ClipPath),
                  )
                  .first,
            )
            .clipper! as OutlineClipper)
        .corners;
    final asItIs = shot();
    paper.clock
      ..carriedBy(_APictureLeftBehind())
      ..moved();
    await tester.pump();

    expect(shot(), [
      for (final corner in asItIs) corner + const Offset(30, 20),
    ], reason: "cut where the paper's pictures stand");
  });

  // ↩️It told the pen's overlay the keys, while a plugin at the head of a
  // chain ran over what the overlay showed (float-warp-resamples-in-the-c-
  // engine (2), 2026-11-11): the engine keys what the pen holds with the
  // row.
  testWidgets('🚨a picture of a row that keys its colours lays its live row '
      'through them: the live stroke shows through them, as on the canvas '
      '(a-stroke-on-a-keyed-row-shows-its-tiles-unkeyed)', (tester) async {
    final session = EditorSessionManager(
      initialProject: project(
        effects: [
          LayerEffect(
            id: const EffectId('paper-key'),
            kind: EffectKind.colorKey,
            colors: {
              'keyColor': PropertyTrack<int>.empty().withKey(0, 0xFF40C060),
            },
            parameters: {
              'tolerance': EffectParameter(value: 10),
            },
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    await pumpTheTab(tester, session);

    final view = tester.widget<FramePictureView>(
      find.byKey(const ValueKey<String>('conte-picture-live-picture-39-0')),
    );
    var keys = const <ResolvedLayerEffect>[];
    mapCompositeLeaves<CanvasStackRow, CanvasStackRow>(view.nodes, (row) {
      if (row case CanvasActiveLayerRow(:final effects)) {
        keys = effects;
      }
      return row;
    });

    expect(keys.map((key) => key.kind), [EffectKind.colorKey]);
    expect(keys.single.values, [0, 0xFF40C060, 10, 100]);
  });

  // 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자」 — the live picture lands
  // as its print does: as the screen's row says, and again when it changes.
  testWidgets('the live picture lands as the screen\'s camera look says, '
      'and anew when the look changes', (tester) async {
    addTearDown(
      () => AppCameraLookSettings.settings.value =
          const AppCameraLookSettings(),
    );
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await pumpTheTab(tester, session);
    PictureLanding lands() => tester
        .widget<FramePictureView>(
          find.byKey(const ValueKey<String>('conte-picture-live-picture-39-0')),
        )
        .landing;
    expect(lands(), PictureLanding.smooth);

    AppCameraLookSettings.settings.value = const AppCameraLookSettings(
      landing: PictureLanding.fitted,
    );
    await tester.pump();
    expect(lands(), PictureLanding.fitted);
  });

  // 🚨The shown is the result: while the brush is on, the picture on screen
  // is what the page prints for it — the camera's frame on the print's
  // ground, the layers cropped at the canvas, the camera's work over it —
  // and nothing around it moves.
  group('on screen, while the brush is on', () {
    const boundary = ValueKey<String>('screen');
    const blue = Color(0xFF0000FF);
    late EditorSessionManager session;
    late ValueNotifier<bool> brushOn;

    /// Every height the panel asked the printed picture at, in order.
    final askedHeights = <double>[];

    /// The canvas region each of those asks showed — null for a still
    /// camera's frame.
    final askedRegions = <Rect?>[];

    /// The cut framed by its camera at [scale] about [center] — the canvas's
    /// middle unless given — held still over its one block — two keys at one place are no camera
    /// work — or panning on to [last]; its conte row posed by [rowPose] and
    /// wearing [effects], its
    /// block's handwriting named [inkId]; the camera's frame [cameraSize],
    /// the canvas's unless given.
    Project framed({
      required double scale,
      CanvasPoint? center,
      TransformPose? rowPose,
      CameraPose? last,
      String? inkId,
      List<LayerEffect> effects = const [],
      CanvasSize? cameraSize,
    }) {
      final pose = CameraPose(
        center: center ?? CanvasPoint(x: 320, y: 180),
        scale: scale,
      );
      final base = cut(effects: effects);
      final block = base.layers.single;
      final row = inkId == null
          ? block
          : block.copyWith(
              timeline: {
                0: TimelineExposure.drawing(
                  frameId,
                  length: 10,
                  memo: ExposureMemo(inkId: inkId),
                ),
              },
            );
      return Project(
        id: const ProjectId('conte-project'),
        name: 'Conte',
        createdAt: DateTime.utc(2026, 9, 26),
        cameraSize: cameraSize ?? canvas,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Video',
            cuts: [
              base.copyWith(
                camera: CutCamera(keyframes: {0: pose, 9: last ?? pose}),
                layers: [
                  if (rowPose == null)
                    row
                  else
                    row.copyWith(
                      transformTrack: TransformTrack(keyframes: {0: rowPose}),
                    ),
                ],
              ),
            ],
          ),
        ],
      );
    }

    /// The block's cel, inked blue on four of its 128px tiles: the two
    /// across its top-left (canvas x 0–256, y 0–128) and the two down its
    /// right at x 384–512 (y 128–360).
    BitmapSurface inked() {
      const size = defaultCelTileSize;
      final pixels = Uint8List(size * size * 4);
      for (var i = 0; i < pixels.length; i += 4) {
        pixels[i + 2] = 0xFF;
        pixels[i + 3] = 0xFF;
      }
      return BitmapSurface(
        canvasSize: canvas,
        tileSize: size,
        tiles: {
          for (final (x, y) in const [(0, 0), (1, 0), (3, 1), (3, 2)])
            TileCoord(x: x, y: y): BitmapTile(size: size, pixels: pixels),
        },
      );
    }

    /// Handwriting over the top of a band surface of [size]: a hairline in
    /// every seventh column and every fifth row, across its first three
    /// tile rows — a pattern a sub-pixel shift or a softer filter changes
    /// everywhere. A hairline is a POINT of the page wide: the surface is
    /// kept at the paper's pixels (F-294), [nib] of them to the point.
    BitmapSurface hatched(CanvasSize size) {
      const tile = defaultCelTileSize;
      final nib = const ConteSheetMetrics().paperScale.ceil();
      BitmapTile hatchedAt(int tileX, int tileY) {
        final pixels = Uint8List(tile * tile * 4);
        for (var y = 0; y < tile; y += 1) {
          for (var x = 0; x < tile; x += 1) {
            if (((tileX * tile + x) ~/ nib) % 7 == 0 ||
                ((tileY * tile + y) ~/ nib) % 5 == 0) {
              final i = (y * tile + x) * 4;
              pixels[i] = 0x10;
              pixels[i + 1] = 0x10;
              pixels[i + 2] = 0x10;
              pixels[i + 3] = 0xFF;
            }
          }
        }
        return BitmapTile(size: tile, pixels: pixels);
      }

      return BitmapSurface(
        canvasSize: size,
        tileSize: tile,
        tiles: {
          for (var y = 0; y < 3; y += 1)
            for (var x = 0; x * tile < size.width; x += 1)
              TileCoord(x: x, y: y): hatchedAt(x, y),
        },
      );
    }

    /// The block's cel black over the whole canvas — the cut filled black.
    BitmapSurface filledBlack() {
      const size = defaultCelTileSize;
      final pixels = Uint8List(size * size * 4);
      for (var i = 3; i < pixels.length; i += 4) {
        pixels[i] = 0xFF;
      }
      return BitmapSurface(
        canvasSize: canvas,
        tileSize: size,
        tiles: {
          for (var y = 0; y * size < canvas.height; y += 1)
            for (var x = 0; x * size < canvas.width; x += 1)
              TileCoord(x: x, y: y): BitmapTile(size: size, pixels: pixels),
        },
      );
    }

    /// The panel on [project], its brush off, with the block's cel [cel]
    /// (inked, unless told), the page's printed picture [printed] and the
    /// handwriting [band] makes for a band surface of its size, keyed
    /// `band`, seen through [view].
    Future<Rect> pumpPanel(
      WidgetTester tester,
      Project project, {
      ui.Image? printed,

      /// The print at the height it is asked for, when it is not one image
      /// whatever the height ([printed]).
      ui.Image Function(double shownHeight)? printedAt,
      BitmapSurface? cel,
      CanvasViewport? view,
      BitmapSurface Function(CanvasSize size)? band,

      /// The pool files the band's photos are drawn from (I-97).
      SheetImageLookup? imageFor,

      /// This device's plugins, where its own are not the ones asked.
      InstalledFxPlugins? fxPlugins,
    }) async {
      session = EditorSessionManager(
        initialProject: project,
        fxPlugins: fxPlugins,
      );
      addTearDown(session.dispose);
      // Off the paper's one cut — parked past it — so its cell lies under
      // no playhead wash (`SheetPlayheadPainter`): these read the cell's
      // pictures, not where the playhead stands.
      session.parkGlobalFrame(project.tracks.single.cuts.single.duration);
      // The editor's canvas put the file's frames on screen: the brush is
      // not switched on over a file just opened, whose first frame stands
      // bare till its picture comes (the-standing-canvas-composes-a-frame-
      // twice-before-its-picture-Q7).
      session.playbackRig.framePictures.putOnScreen();
      await itsToolsOpen(tester, session.renderCaches.framePictureStore);
      final rows = BrushFrameStore();
      final ink = ConteInkController(rowStore: rows);
      addTearDown(ink.dispose);
      if (band != null) {
        final metrics = ConteSheetMetrics(
          cameraAspect: session.camera.cameraFrameAspect,
        );
        rows.storeBakedSurface(
          conteInkRowKey(cutId, 'band'),
          band(
            CanvasSize(
              width: (metrics.bodyWidth * metrics.paperScale).ceil(),
              height: (metrics.bodyHeight * metrics.paperScale).ceil(),
            ),
          ),
        );
      }
      final cels = ContePictureInkController(
        cels: session.renderCaches.brushFrameStore,
      );
      addTearDown(cels.dispose);
      final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brush.dispose);
      brushOn = ValueNotifier<bool>(false);
      addTearDown(brushOn.dispose);
      final drawn = session.repository.requireProject().tracks.single.cuts
          .single;
      session.renderCaches.brushFrameStore.storeBakedSurface(
        session.brushFrameKeyForCut(
          drawn,
          layerId,
          const PictureId.first(frameId),
        ),
        cel ?? inked(),
      );
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: boundary,
              child: ListenableBuilder(
                listenable: Listenable.merge([session, ink, cels, brushOn]),
                builder: (context, _) => ConteTabHost(
                  session: session,
                  thumbnails: printed == null && printedAt == null
                      ? null
                      : fixedThumbnails((
                          cut,
                          frame, {
                          required shownHeight,
                          region,
                        }) {
                          askedHeights.add(shownHeight);
                          askedRegions.add(region);
                          return printed ?? printedAt!(shownHeight);
                        }),
                  viewport: seedFromRender(
                    tester,
                    onConteBody(session, view ?? CanvasViewport()),
                  ),
                  inkController: ink,
                  pictures: cels,
                  brushToolState: brush,
                  brushAllowed: brushOn.value,
                  imageFor: imageFor,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = layoutConteSheet(
        buildConteSheetSource(project),
        metrics: ConteSheetMetrics(
          cameraAspect: session.camera.cameraFrameAspect,
        ),
      ).first;
      final pageTopLeft =
          conteBodyTopLeft(tester) -
          tester.getTopLeft(find.byKey(boundary));
      // On the screen: the view's zoom lays a paper unit that many logical
      // pixels wide.
      final zoom = (view ?? CanvasViewport()).zoom;
      final slot = contePictureSlot(page.cells.single, page.metrics);
      return Rect.fromLTWH(
        pageTopLeft.dx + zoom * slot.left,
        pageTopLeft.dy + zoom * slot.top,
        zoom * slot.width,
        zoom * slot.height,
      );
    }

    Future<_Screen> shoot(WidgetTester tester) async {
      await tester.pumpAndSettle();
      final ratio = tester.view.devicePixelRatio;
      final render = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundary),
      );
      return (await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: ratio);
        final data = await image.toByteData();
        final screen = _Screen(data!.buffer.asUint8List(), image.width, ratio);
        image.dispose();
        return screen;
      }))!;
    }

    /// The point [fraction] of the way across [slot].
    Offset within(Rect slot, double x, double y) =>
        slot.topLeft + Offset(slot.width * x, slot.height * y);

    testWidgets('the live picture stands on the print\'s ground inside the '
        'slot, and the page around it does not change', (tester) async {
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
        return recorder.endRecording().toImage(64, 36);
      }))!;
      addTearDown(printed.dispose);
      final slot = await pumpPanel(
        tester,
        framed(scale: 0.5),
        printed: printed,
      );
      final off = await shoot(tester);
      brushOn.value = true;
      final on = await shoot(tester);

      // The camera at 2× about the middle frames canvas x 160–480 and
      // y 90–270 in the slot.
      final empty = within(slot, 0.55, 0.6);
      expect(off.colorAt(empty), const Color(0xFFFF0000));
      expect(
        on.colorAt(empty),
        const Color(0xFFFFFFFF),
        reason: 'the live picture covers the printed one with the ground '
            'the print stands on',
      );
      expect(on.colorAt(within(slot, 0.1, 0.12)), blue);

      final around = slot.inflate(30);
      final kept = slot.inflate(2);
      final moved = [
        for (var y = around.top.ceil(); y < around.bottom; y += 1)
          for (var x = around.left.ceil(); x < around.right; x += 1)
            if (!kept.contains(Offset(x + 0.5, y + 0.5)) &&
                on.colorAt(Offset(x + 0.5, y + 0.5)) !=
                    off.colorAt(Offset(x + 0.5, y + 0.5)))
              Offset(x + 0.5, y + 0.5),
      ];
      expect(
        moved,
        isEmpty,
        reason: 'the canvas the camera does not frame stays off the page',
      );

      // The live picture is its frame's one picture, kept in the rig's
      // store — which the census counts whole (`framePictures`). ↩️Each
      // held a display buffer of its own, pushed to the census by name.
      final live = find.byKey(
        const ValueKey<String>('conte-picture-live-picture-39-0'),
      );
      expect(
        tester.widget<FramePictureView>(live).run.pictures,
        same(session.playbackRig.framePictures),
        reason: 'the census counts it',
      );
      brushOn.value = false;
      await tester.pumpAndSettle();
      expect(live, findsNothing, reason: 'and it goes with the brush');
    });

    testWidgets('🗣️F-215 · I-132-Q34 a: a frame that waits for its plugins '
        'shows the print it took over from until its picture is made — then '
        'the live one, on the print\'s ground', (tester) async {
      final plugins = await installedShiftingFxPlugin(tester);
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
        return recorder.endRecording().toImage(64, 36);
      }))!;
      addTearDown(printed.dispose);
      final slot = await pumpPanel(
        tester,
        framed(
          scale: 0.5,
          // A plugin past the cel's own pixels: a step, waited for.
          effects: [
            LayerEffect(
              id: const EffectId('bright'),
              kind: EffectKind.brightnessContrast,
              parameters: {'brightness': EffectParameter(value: 0.5)},
            ),
            shiftingFxPluginLayerEffect(),
          ],
        ),
        printed: printed,
        fxPlugins: plugins,
      );
      final empty = within(slot, 0.55, 0.6);
      expect(
        (await shoot(tester)).colorAt(empty),
        const Color(0xFFFF0000),
        reason: '⛔premise: the print',
      );

      brushOn.value = true;
      final live = find.byKey(
        const ValueKey<String>('conte-picture-live-picture-39-0'),
      );
      final on = await shoot(tester);
      expect(
        waitsForItsSteps(tester.widget<FramePictureView>(live).nodes),
        isTrue,
        reason: '⛔premise: the live picture took over, and waits',
      );
      expect(on.colorAt(empty), const Color(0xFFFF0000));

      final view = tester.widget<FramePictureView>(live);
      final pictures = session.playbackRig.framePictures;
      final key = pictures.keyOfStack(view.nodes, view.picture);
      expect(
        await settleAsync(tester, () => pictures.store.bytesOf(key) != null),
        isTrue,
        reason: 'LIVENESS: its picture is made',
      );
      expect(
        (await shoot(tester)).colorAt(empty),
        const Color(0xFFFFFFFF),
        reason: 'the live picture, on the ground the print stands on',
      );
    });

    testWidgets('🗣️F-215: the brush switch moves no pixel — the band\'s '
        'handwriting and the picture print where and as the live windows '
        'draw them (유저 2026-10-01: 「허용 on하면 칸 잉크는 선명해지고 '
        '살짝오른쪽이동, 픽쳐칸 그림은 왼쪽위 0.5픽셀?1픽셀? 이동. 대체 '
        '왜?」)', (tester) async {
      // The print here is drawn on the pixel grid — 초안's: the live one
      // lands as the screen's look says (F-652-Q3), 초안 here too.
      AppCameraLookSettings.settings.value = const AppCameraLookSettings(
        landing: PictureLanding.fitted,
      );
      addTearDown(
        () => AppCameraLookSettings.settings.value =
            const AppCameraLookSettings(),
      );
      // A ratio that leaves edges inside device pixels, so the print's snap
      // and the live views' each have something to round.
      tester.view.devicePixelRatio = 1.25;
      addTearDown(tester.view.resetDevicePixelRatio);
      // The camera at 4× frames canvas x 240–400, y 135–225: white, and
      // from x 384 — nine tenths across — the blue of tile (3, 1). What the
      // print renders of it, pixel for pixel, at the width it is asked for
      // (F-215-Q1: at most the camera's 640 — the live composite is drawn
      // into a raster of that width too).
      final prints = <ui.Image>[];
      addTearDown(() {
        for (final print in prints) {
          print.dispose();
        }
      });
      ui.Image printedAt(double shownHeight) {
        final width = pictureRenderWidthFor(
          shownHeight,
          Size(canvas.width.toDouble(), canvas.height.toDouble()),
        );
        final height = canvas.scaledToWidth(width).height;
        final recorder = ui.PictureRecorder();
        Canvas(recorder)
          ..drawColor(exportFrameGround, BlendMode.src)
          ..drawRect(
            Rect.fromLTRB(width * 0.9, 0, width.toDouble(), height.toDouble()),
            Paint()..color = blue,
          );
        final print = recorder.endRecording().toImageSync(width, height);
        prints.add(print);
        return print;
      }
      bool hatch(Color color) =>
          color.r < 0.1 && color.g < 0.1 && color.b < 0.1 && color.a > 0.9;
      bool isBlue(Color color) => color == blue;
      bool isMagenta(Color color) =>
          color.r > 0.9 && color.b > 0.9 && color.g < 0.1 && color.a > 0.9;
      // A photo under the handwriting, over the whole band (I-97): the
      // brush switch moves it no more than the ink over it.
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFF00FF), BlendMode.src);
      final photo = recorder.endRecording().toImageSync(64, 36);
      addTearDown(photo.dispose);
      const photoPath = 'C:/pool/band-photo.png';
      BitmapSurface hatchedOverAPhoto(CanvasSize size) =>
          hatched(size).withPhotos([
            photoOf(
              1,
              path: photoPath,
              center: CanvasPoint(x: size.width / 2, y: size.height / 2),
              size: size,
            ),
          ]);
      // Swept, not sampled: a shift under a pixel moves a nearest sample
      // only where it carries one across a boundary, and one view can sit
      // where neither print does.
      final moved = <String>[];
      for (final zoom in const [1.13, 1.37, 1.71, 2.29]) {
        for (final (panX, panY) in const [(13.3, 7.7), (5.61, 21.47)]) {
          final slot = await pumpPanel(
            tester,
            framed(scale: 0.25, inkId: 'band'),
            printedAt: printedAt,
            band: hatchedOverAPhoto,
            view: CanvasViewport(zoom: zoom, panX: panX, panY: panY),
            imageFor: (path, {width}) => path == photoPath ? photo : null,
          );
          final off = await shoot(tester);
          // The band beside the picture: no silhouette there to stand in
          // for the handwriting.
          final band = Rect.fromLTWH(
            slot.right + 20,
            slot.top + 10,
            60,
            slot.height - 20,
          );
          expect(
            off.countIn(band, hatch),
            greaterThan(200),
            reason: 'LIVENESS — the band\'s handwriting prints at $zoom',
          );
          expect(
            off.countIn(band, isMagenta),
            greaterThan(200),
            reason: 'LIVENESS — the photo under it prints at $zoom',
          );
          expect(
            off.countIn(slot, isBlue),
            greaterThan(200),
            reason: 'LIVENESS — the picture prints at $zoom',
          );
          brushOn.value = true;
          final on = await shoot(tester);
          final unlike = on.unlike(off);
          if (unlike.isNotEmpty) {
            moved.add('at $zoom ($panX, $panY): $unlike');
          }
        }
      }
      expect(moved, isEmpty, reason: 'device pixels the brush switch moved');
    });

    // 🚨conte-picture-print-and-live-part-at-edges (유저 11-07 「0 으로
    // 맞춘다」 — F-215 「on하든off하든 바뀌는게 없어야」): what the panel REALLY
    // prints (`PanelPictures`), not a print the test draws, is what the live
    // one composites — the raster within a level at a tie. ⚠️The test
    // runner's screen is held to a level too: the two lay their rasters on
    // the page by a draw and by a layer's filter, which its CPU raster
    // rounds apart (🔬0 on the Windows app, 11-07, 36 cases). 🔬Before: the
    // print drew through the camera unsnapped and the live one snapped,
    // half a pixel apart on an odd raster (532 pixels); the live one cut the
    // canvas's foot a row lower where it fell on a pixel (448, and 258 once
    // both asked one map); a moving camera's frames were written twice
    // where they ran past the shot (30–58 levels); and where a camera's frame
    // is off its raster's aspect, so that the raster's height is rounded, the
    // live one's own road to the map — through the paper — stood the camera
    // at the frame's middle and the print at the raster's, a row apart where
    // that crossed a pixel.
    BitmapSurface thinLines() {
      const size = defaultCelTileSize;
      bool inked(int x, int y) =>
          x == y ||
          x % 37 == 0 ||
          (x + 2 * y) % 53 == 0 ||
          x < 3 ||
          y < 3 ||
          x >= canvas.width - 3 ||
          y >= canvas.height - 3;
      return BitmapSurface(
        canvasSize: canvas,
        tileSize: size,
        tiles: {
          for (var ty = 0; ty * size < canvas.height; ty += 1)
            for (var tx = 0; tx * size < canvas.width; tx += 1)
              TileCoord(x: tx, y: ty): BitmapTile(
                size: size,
                pixels: Uint8List(size * size * 4)
                  ..setAll(0, [
                    for (var y = 0; y < size; y += 1)
                      for (var x = 0; x < size; x += 1)
                        ...inked(tx * size + x, ty * size + y)
                            ? const [0, 0, 0x60, 0xFF]
                            : const [0, 0, 0, 0],
                  ]),
              ),
        },
      );
    }

    for (final (what, scale, center, view, last, cameraSize)
        in <
          (
            String,
            double,
            CanvasPoint,
            CanvasViewport,
            CameraPose?,
            CanvasSize?,
          )
        >[
      (
        'a camera that stands the canvas half a pixel off an odd raster',
        0.25,
        CanvasPoint(x: 320, y: 180),
        CanvasViewport(zoom: 0.17, panX: 3.3, panY: 1.9),
        null,
        null,
      ),
      (
        'a camera past the canvas whose foot lands on a pixel',
        1 / 0.7,
        CanvasPoint(x: 300.3, y: 170.7),
        CanvasViewport(zoom: 1.37, panX: 5.61, panY: 21.47),
        null,
        null,
      ),
      (
        'a camera whose foot lands on a pixel the box\'s own pixels put '
            'an ulp past it',
        2.5,
        CanvasPoint(x: 300.3, y: 179.3),
        CanvasViewport(zoom: 1.37, panX: 5.61, panY: 21.47),
        null,
        null,
      ),
      (
        'a moving camera, its frames written over the picture it sweeps',
        1.0,
        CanvasPoint(x: 320, y: 180),
        CanvasViewport(zoom: 1.37, panX: 5.61, panY: 21.47),
        CameraPose(center: CanvasPoint(x: 305.1, y: 171.2), scale: 1.0),
        null,
      ),
      (
        // 160 × 92 for a frame of 160 × 91.6: the frame's middle and the
        // raster's stand the canvas 3.37 and 3.57 pixels down.
        'a camera frame off its raster\'s aspect, the raster\'s height '
            'rounded',
        1.0,
        CanvasPoint(x: 320, y: 170),
        CanvasViewport(zoom: 0.35, panX: 5.61, panY: 21.47),
        null,
        const CanvasSize(width: 641, height: 367),
      ),
    ]) {
      testWidgets('🎯the brush switch takes the live picture from its real '
          'print and changes no pixel of it: $what', (tester) async {
        tester.view.devicePixelRatio = 1.25;
        addTearDown(tester.view.resetDevicePixelRatio);
        final heights = <double>[];
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFFFF00FF), BlendMode.src);
        final placeholder = recorder.endRecording().toImageSync(8, 8);
        addTearDown(placeholder.dispose);
        ui.Image? real;
        ui.Image printedAt(double h) {
          heights.add(h);
          return real ?? placeholder;
        }

        final project = framed(
          scale: scale,
          center: center,
          last: last,
          cameraSize: cameraSize,
        );
        await pumpPanel(
          tester,
          project,
          printedAt: printedAt,
          cel: thinLines(),
          view: view,
        );
        final region = askedRegions.isEmpty ? null : askedRegions.last;
        final printed = (await tester.runAsync(
          () => PanelPictures(session: session).render(
            session.repository.requireProject().tracks.single.cuts.single,
            0,
            width: pictureRenderWidthFor(
              heights.last,
              region?.size ??
                  Size(
                    (cameraSize ?? canvas).width.toDouble(),
                    (cameraSize ?? canvas).height.toDouble(),
                  ),
            ),
            region: region,
          ),
        ))!;
        real = printed;
        addTearDown(printed.dispose);
        // The page again, on the print the panel makes.
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        await pumpPanel(
          tester,
          project,
          printedAt: printedAt,
          cel: thinLines(),
          view: view,
        );
        final off = await shoot(tester);
        var placeholderShown = 0;
        for (var i = 0; i < off.rgba.length; i += 4) {
          if (off.rgba[i] == 0xFF &&
              off.rgba[i + 1] == 0 &&
              off.rgba[i + 2] == 0xFF) {
            placeholderShown += 1;
          }
        }
        expect(placeholderShown, 0, reason: 'LIVENESS: the real print shows');
        brushOn.value = true;
        final on = await shoot(tester);

        final live = find.byType(FramePictureView);
        final raster = tester.widget<FramePictureView>(live).print!.raster;
        final liveBytes = pixelsOfScreen(
          (tester.renderObject(theFrameScreenIn(live)) as dynamic).printsRaster
              as EngineStackScreen,
          raster.canvasRect,
        );
        final printBytes = (await tester.runAsync(
          () async => (await printed.toByteData())!.buffer.asUint8List(),
        ))!;
        expect(
          (raster.width, raster.height),
          (printed.width, printed.height),
          reason: 'LIVENESS: the live one composites a raster of the print\'s',
        );
        // ⚠️A level at a tie, no more: the live one draws in the box's
        // logical pixels and the engine multiplies the ratio in, so at 1.25
        // a sample that falls on a tie can round the other way (🔬2 of
        // 230,400 pixels, a level each, the third case).
        final apart = <(int, int)>[
          for (var i = 0; i < liveBytes.length; i += 1)
            if ((liveBytes[i] - printBytes[i]).abs() > 1)
              (i ~/ 4 % printed.width, i ~/ 4 ~/ printed.width),
        ];
        expect(
          apart.take(8),
          isEmpty,
          reason: '${apart.length} channels of the live raster off its print',
        );
        var most = 0;
        for (var i = 0; i < on.rgba.length; i += 1) {
          final d = (on.rgba[i] - off.rgba[i]).abs();
          most = d > most ? d : most;
        }
        // ⚠️Three levels on the runner's page, a tie its two roads round
        // apart (above), a level for each line laid over the last: the
        // frame, its trail and the trail's arrowhead. 🔬I-232 (12-24) gave
        // this camera's short trails their arrowheads: five pixels of the
        // ~190 already a level apart came out two or three, all where a
        // head stands on the foot of the frame — and none without them.
        // ↩️Two, by F-631-Q1 (12-03): the sweep laid 0.2 px left put one of
        // them on such a tie. One, before.
        expect(most, lessThanOrEqualTo(3), reason: 'the page, off → on');
      });
    }

    testWidgets('🗣️F-215-Q1: magnified past the camera, the live picture is '
        'composited at the camera\'s pixels, not the screen\'s — and laid '
        'and filtered as the print is (유저 2026-10-08: 「둘 다 카메라 '
        '해상도로」)', (tester) async {
      tester.view.devicePixelRatio = 1.25;
      addTearDown(tester.view.resetDevicePixelRatio);
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(exportFrameGround, BlendMode.src);
        return recorder.endRecording().toImage(640, 360);
      }))!;
      addTearDown(printed.dispose);
      // The camera at 4× has four of its 640 pixels across each of the 160
      // canvas pixels it frames.
      final slot = await pumpPanel(
        tester,
        framed(scale: 0.25),
        printed: printed,
        view: CanvasViewport(zoom: 6),
      );
      expect(
        slot.width * 1.25,
        greaterThan(640),
        reason: '⛔전제: the screen shows more pixels than the camera has',
      );
      brushOn.value = true;
      await tester.pumpAndSettle();

      final live = find.byKey(
        const ValueKey<String>('conte-picture-live-picture-39-0'),
      );
      final shown = tester.widget<FramePictureView>(live);
      expect(
        shown.viewport.zoom * 1.25,
        closeTo(4, 1e-6),
        reason: 'device pixels per canvas pixel: the camera\'s, no more',
      );
      expect(
        shown.print!.quality,
        sheetPictureQuality(640, Offset.zero & Size(slot.width, 1), 1.25),
        reason: 'laid on the screen with the print\'s own filter',
      );
    });

    testWidgets('🗣️F-215-Q1: the live raster is the print\'s — as many pixels '
        'as the print is asked for, laid on the picture\'s frame — where the '
        'camera pans too', (tester) async {
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(exportFrameGround, BlendMode.src);
        return recorder.endRecording().toImage(64, 36);
      }))!;
      addTearDown(printed.dispose);
      const zoom = 6.0;
      for (final last in [
        null,
        CameraPose(center: CanvasPoint(x: 400, y: 180), scale: 0.25),
      ]) {
        askedHeights.clear();
        askedRegions.clear();
        await pumpPanel(
          tester,
          framed(scale: 0.25, last: last),
          printed: printed,
          view: CanvasViewport(zoom: zoom),
        );
        brushOn.value = true;
        await tester.pumpAndSettle();
        final pans = last != null;
        expect(
          askedRegions.last != null,
          pans,
          reason: '⛔전제: a panning camera\'s print shows the region it sweeps',
        );

        final live = find.byKey(
          const ValueKey<String>('conte-picture-live-picture-39-0'),
        );
        final region = askedRegions.last;
        final print = tester.widget<FramePictureView>(live).print!;
        expect(
          print.raster.width,
          pictureRenderWidthFor(
            askedHeights.last,
            region?.size ??
                Size(canvas.width.toDouble(), canvas.height.toDouble()),
          ),
          reason: 'as many pixels as the print${pans ? ' of the region' : ''}',
        );
        final page = layoutConteSheet(
          buildConteSheetSource(session.repository.requireProject()),
          metrics: ConteSheetMetrics(
            cameraAspect: session.camera.cameraFrameAspect,
          ),
        ).first;
        final frame = contePictureOf(page.cells.single, page.metrics).frame;
        final origin = conteBodyTopLeft(tester);
        expect(
          print.laid.shift(tester.getTopLeft(live)),
          rectMoreOrLessEquals(
            Rect.fromLTWH(
              origin.dx + zoom * frame.left,
              origin.dy + zoom * frame.top,
              zoom * frame.width,
              zoom * frame.height,
            ),
            epsilon: 1e-3,
          ),
          reason: 'laid on the picture\'s frame, edge to edge',
        );
      }
    });

    testWidgets('the camera\'s work is printed over the live picture — its '
        'frames, the trails of their corners and its names, as the page '
        'prints them (유저 2026-09-30)', (tester) async {
      // At 2× the camera pans from canvas x 160–480 to 240–560: the cell
      // shows the canvas the two frames sweep, OUT's frame in red.
      final slot = await pumpPanel(
        tester,
        framed(
          scale: 0.5,
          last: CameraPose(center: CanvasPoint(x: 400, y: 180), scale: 0.5),
        ),
      );
      bool red(Color color) =>
          color.r > 0.5 && color.g < 0.35 && color.b < 0.35;
      final off = await shoot(tester);
      expect(
        off.countIn(slot, red),
        greaterThan(10),
        reason: 'fixture: the page prints OUT\'s red frame',
      );
      brushOn.value = true;
      final on = await shoot(tester);
      expect(
        find.byKey(const ValueKey<String>('conte-picture-live-picture-39-0')),
        findsOneWidget,
        reason: 'fixture: the live picture is up',
      );
      expect(
        on.countIn(slot, red),
        greaterThan(10),
        reason: 'the live picture covers the print, and the camera\'s work '
            'is printed again over it',
      );
    });

    testWidgets("the camera's names over the live picture are set in the "
        "work's face, as the page sets them (I-215)", (tester) async {
      await tester.runAsync(loadTheAppFaces);
      final panning = framed(
        scale: 0.5,
        last: CameraPose(center: CanvasPoint(x: 400, y: 180), scale: 0.5),
      );
      Future<({_Screen screen, Rect slot})> liveIn(String? family) async {
        final slot = await pumpPanel(
          tester,
          panning.copyWith(
            timesheetInfo: panning.timesheetInfo.copyWith(
              conteFontFamily: () => family,
            ),
          ),
        );
        brushOn.value = true;
        return (screen: await shoot(tester), slot: slot);
      }

      final app = await liveIn(null);
      final own = await liveIn('Nanum Gothic');
      expect(
        find.byKey(const ValueKey<String>('conte-picture-live-picture-39-0')),
        findsOneWidget,
        reason: '⛔전제: the live picture is up',
      );
      // Inside the picture alone: the page around it sets its names in the
      // work's face whatever the live picture does.
      var unlike = 0;
      for (var y = own.slot.top.ceil(); y < own.slot.bottom.floor(); y += 1) {
        for (var x = own.slot.left.ceil(); x < own.slot.right.floor(); x += 1) {
          final at = Offset(x.toDouble(), y.toDouble());
          if (own.screen.colorAt(at) != app.screen.colorAt(at)) {
            unlike += 1;
          }
        }
      }
      expect(own.slot, app.slot, reason: '⛔전제: one slot');
      expect(unlike, greaterThan(0));
    });

    testWidgets('a row posed off the canvas is cropped at the canvas, as the '
        'print crops it', (tester) async {
      // The camera at ½× frames canvas x −320–960 and y −180–540: the
      // canvas sits in the slot's middle half. The row moved 100 left puts
      // its top-left ink at canvas x −100–156.
      final slot = await pumpPanel(
        tester,
        framed(
          scale: 2,
          rowPose: TransformPose(center: CanvasPoint(x: 220, y: 180)),
        ),
      );
      brushOn.value = true;
      final on = await shoot(tester);

      // Canvas (−51, 58): inked, but off the canvas.
      expect(on.colorAt(within(slot, 0.21, 0.33)), const Color(0xFFFFFFFF));
      // Canvas (64, 58): inked, on it.
      expect(on.colorAt(within(slot, 0.30, 0.33)), blue);
      // Canvas (200, 58): inked only where the row would be unposed.
      expect(
        on.colorAt(within(slot, 0.406, 0.33)),
        const Color(0xFFFFFFFF),
        reason: 'the row\'s pose is where the picture puts it',
      );
    });

    // 🗣️F-197 (유저 2026-09-27): 「해당컷 채우기로 전면 검정색됫는데
    // 콘티프리뷰패널에서 줌하거나 팬할때 그림이랑 실루엣 경계에 흰 여백? 선이
    // 생김」 · 「팬은 아니고 줌할때마다 생김」.
    testWidgets('🚨with the brush on, a cut filled black meets the silhouette '
        'with no light line across any side of its window, at any zoom', (
      tester,
    ) async {
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFF000000), BlendMode.src);
        return recorder.endRecording().toImage(64, 36);
      }))!;
      addTearDown(printed.dispose);
      final seams = <String>[];
      var scans = 0;
      for (final zoom in const [0.83, 1.37, 1.9]) {
        await pumpPanel(
          tester,
          framed(scale: 1),
          printed: printed,
          cel: filledBlack(),
          view: CanvasViewport(zoom: zoom, panX: 11, panY: 7),
        );
        brushOn.value = true;
        final on = await shoot(tester);
        expect(
          find.byKey(const ValueKey<String>('conte-picture-live-picture-39-0')),
          findsOneWidget,
          reason: 'fixture: the live picture is up',
        );

        // Where the page is on the screen: the form's own printer's view.
        final form = conteBodyForm();
        final painter =
            tester.widget<CustomPaint>(form).painter! as ContePagePainter;
        final view = renderSnappedViewport(
          painter.viewport!,
          painter.effectiveRatio,
        );
        final origin =
            tester.getTopLeft(form) - tester.getTopLeft(find.byKey(boundary));
        Offset onScreen(Offset paper) =>
            origin +
            Offset(
              view.panX + view.zoom * paper.dx,
              view.panY + view.zoom * paper.dy,
            );
        final slot = contePictureSlot(
          painter.page.cells.single,
          painter.page.metrics,
        );
        final middle = onScreen(slot.center);
        // Across each side: three device pixels either way of the edge.
        for (final (side, edge, axis) in [
          ('left', onScreen(slot.centerLeft).dx, Axis.horizontal),
          ('right', onScreen(slot.centerRight).dx, Axis.horizontal),
          ('top', onScreen(slot.topCenter).dy, Axis.vertical),
          ('bottom', onScreen(slot.bottomCenter).dy, Axis.vertical),
        ]) {
          final device = edge * on.ratio;
          for (var d = device.floor() - 3; d <= device.ceil() + 3; d += 1) {
            final point = offsetAlong(
              axis,
              along: (d + 0.5) / on.ratio,
              across: partAcross(axis, middle),
            );
            final red = (on.colorAt(point).r * 255).round();
            scans += 1;
            if (red > 64) {
              seams.add('zoom $zoom, $side side, device pixel $d: $red');
            }
          }
        }
      }
      expect(scans, greaterThan(50), reason: 'fixture: the edges are read');
      expect(seams, isEmpty);
    });

    testWidgets('🗣️the panel asks a cell\'s picture at the height it shows '
        'it, in device pixels — and twice as tall at twice the zoom '
        '(유저 2026-09-25 「화면이 필요한 만큼(최대 원본)」)', (tester) async {
      final printed = (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
        return recorder.endRecording().toImage(64, 36);
      }))!;
      addTearDown(printed.dispose);
      final ratio = tester.view.devicePixelRatio;

      askedHeights.clear();
      final slot = await pumpPanel(tester, framed(scale: 1), printed: printed);
      expect(askedHeights, isNotEmpty, reason: 'fixture: the cell asks');
      final atOne = askedHeights.last;
      expect(atOne, closeTo(slot.height * ratio, 2));

      await pumpPanel(
        tester,
        framed(scale: 1),
        printed: printed,
        view: CanvasViewport(zoom: 2),
      );
      expect(askedHeights.last, closeTo(atOne * 2, 2));
    });
  });
}

/// Whether [at] in [rgba] holds anything but the print's ground: drawn and
/// not opaque white ([exportFrameGround]).
bool _inkAt(Uint8List rgba, int width, Offset at) {
  final i = (at.dy.floor() * width + at.dx.floor()) * 4;
  return rgba[i + 3] > 0 &&
      (rgba[i] != 0xFF || rgba[i + 1] != 0xFF || rgba[i + 2] != 0xFF);
}

/// A capture of the screen, read at LOGICAL points.
class _Screen {
  _Screen(this.rgba, this.width, this.ratio);

  final Uint8List rgba;
  final int width;
  final double ratio;

  Color colorAt(Offset logical) {
    final i =
        ((logical.dy * ratio).floor() * width + (logical.dx * ratio).floor()) *
        4;
    return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
  }

  /// The first [most] device pixels where [other] differs from this, as
  /// `(x, y) this≠other` — and how many there are in all.
  List<String> unlike(_Screen other, {int most = 8}) {
    final found = <String>[];
    var count = 0;
    for (var i = 0; i < rgba.length; i += 4) {
      if (rgba[i] != other.rgba[i] ||
          rgba[i + 1] != other.rgba[i + 1] ||
          rgba[i + 2] != other.rgba[i + 2] ||
          rgba[i + 3] != other.rgba[i + 3]) {
        count += 1;
        if (found.length < most) {
          final pixel = i ~/ 4;
          found.add(
            '(${pixel % width}, ${pixel ~/ width}) '
            '${rgba.sublist(i, i + 4)}≠${other.rgba.sublist(i, i + 4)}',
          );
        }
      }
    }
    return [if (count > 0) '$count in all', ...found];
  }

  /// How many device pixels inside [rect] read as [test] says.
  int countIn(Rect rect, bool Function(Color color) test) {
    var count = 0;
    for (var y = (rect.top * ratio).ceil(); y < rect.bottom * ratio; y += 1) {
      for (var x = (rect.left * ratio).ceil(); x < rect.right * ratio; x += 1) {
        if (test(colorAt(Offset(x + 0.5, y + 0.5) / ratio))) {
          count += 1;
        }
      }
    }
    return count;
  }
}

/// A picture up on the paper that stands 30 px right and 20 px down of
/// the view as it is — a frame drawn for a view the paper has left.
final class _APictureLeftBehind implements StandingPicture {
  @override
  CanvasViewport standingFor(CanvasViewport now) =>
      now.translated(dx: 30, dy: 20);

  @override
  Object? get heldBeneath => null;

  @override
  bool get isDrawnToBeBeneath => false;
}
