import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/export/held_pictures.dart';

import '../../helpers/a_film_frame_on_the_engine.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️export-film-preview-is-not-the-film (11-04): the export window's
/// preview of a film is the frame its file holds — the stage and its
/// paper, the tracks over it, the pose and the fade — drawn at the
/// preview's size. ↩️It drew a still of the cut: on the format's ground, a
/// checkerboard under a film that keeps its clear colour, where the file
/// lays the paper.
///
/// And Q1 (유저 2026-11-04: 「깐다 — 카메라 크기와 같게」): a canvas-size
/// film lays the paper as a camera-size one does. ↩️It stood on its ground
/// alone, whatever the paper.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const cream = 0xFFFFEECC;
  const creamPixel = (0xFF, 0xEE, 0xCC, 0xFF);
  const ink = (0, 0, 200, 255);
  // One tile at the engine's side; the pins read it in eighths.
  const tileSide = defaultCelTileSize;
  const eighth = tileSide ~/ 8;
  const size = CanvasSize(width: tileSide, height: tileSide);
  const cutId = CutId('c');
  const rowId = LayerId('row');
  const drawingId = FrameId('drawing');

  const mp4 = ExportFormatSelection();
  const gif = ExportFormatSelection(
    container: ExportVideoContainer.gif,
    videoCodec: ExportVideoCodec.gif,
  );

  /// One cut of one drawing, its camera the canvas — on [paper], and
  /// standing as [pose] says where named.
  EditorSessionManager sessionOn(ProjectBackground paper, {CameraPose? pose}) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        cameraSize: size,
        background: paper,
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [
              Cut(
                id: cutId,
                name: 'c',
                duration: 4,
                canvasSize: size,
                camera: pose == null ? null : CutCamera(keyframes: {0: pose}),
                layers: [
                  Layer(
                    id: rowId,
                    name: 'A',
                    frames: [
                      Frame(id: drawingId, duration: 4),
                    ],
                    timeline: const {
                      0: TimelineExposure.drawing(drawingId, length: 4),
                    },
                  ),
                  createCameraLayer(cutId: cutId),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// [session]'s drawing inked on its left half, its right half bare.
  void inkLeftHalf(EditorSessionManager session) {
    final pixels = Uint8List(tileSide * tileSide * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      if ((i ~/ 4) % tileSide < tileSide ~/ 2) {
        pixels
          ..[i + 2] = ink.$3
          ..[i + 3] = 255;
      }
    }
    parkCold(session.renderCaches.brushFrameStore, {
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        rowId,
        const PictureId.first(drawingId),
      ):
          BitmapSurface(
            canvasSize: size,
            tileSize: tileSide,
            tiles: {
              TileCoord(x: 0, y: 0): BitmapTile(size: tileSide, pixels: pixels),
            },
          ),
    });
  }

  ExportFrameTask first(EditorSessionManager session) =>
      ExportFrameTask(cut: session.requireActiveCut, frameIndex: 0);

  /// The renderer the window writes a film in [format] with.
  ExportFrameRenderer filmRenderer(
    EditorSessionManager session,
    ExportFormatSelection format,
  ) {
    final renderer = ExportFrameRenderer.forFormat(
      session: session,
      format: format,
      layerFx: ExportLayerFx.on,
      cameraLook: cameraLookUnsaid,
      alphaVideo: format.wantsAlpha,
    );
    addTearDown(renderer.dispose);
    return renderer;
  }

  Future<Uint8List> bytesOf(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  (int, int, int, int) pixelOf(Uint8List rgba, int x, int y, int width) {
    final at = (y * width + x) * 4;
    return (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
  }

  /// [session]'s first frame as a film in [format] draws it in [mode], at
  /// [outputSize] where one is asked.
  Future<Uint8List> filmFrame(
    EditorSessionManager session,
    ExportFormatSelection format,
    ExportSizeMode mode, {
    CanvasSize? outputSize,
  }) async => bytesOf(
    await filmRenderer(session, format).renderVideoFrame(
      first(session),
      mode,
      preserveAlpha: format.wantsAlpha,
      outputSize: outputSize,
    ),
  );

  testWidgets('🚨a canvas-size film lays the paper, as a camera-size one '
      'does — in an opaque film and in one that keeps its clear colour', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      for (final format in [mp4, gif]) {
        expect(format.wantsAlpha, format == gif, reason: '⛔premise');
        for (final mode in ExportSizeMode.values) {
          final frame = await filmFrame(session, format, mode);
          expect(
            (
              pixelOf(frame, eighth, 4 * eighth, tileSide),
              pixelOf(frame, 6 * eighth, 4 * eighth, tileSide),
            ),
            (ink, creamPixel),
            reason: '${format.container} at the $mode size',
          );
        }
      }
    });
  });

  // The paper is a film's (Q1): a picture of the screen — the image tab's,
  // a panel's — stands on its renderer's ground alone, as it did while it
  // composed its rows on that ground. On the engine that ground is the
  // page its picture is made on (7′), not the project's paper.
  testWidgets('🎯a still stands on its ground alone, whatever the paper — in '
      'either size', (tester) async {
    await tester.runAsync(() async {
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      final renderer = ExportFrameRenderer(session: session);
      addTearDown(renderer.dispose);
      for (final mode in ExportSizeMode.values) {
        final still = await bytesOf(
          await renderer.renderComposite(first(session), mode),
        );
        expect(
          (
            pixelOf(still, eighth, 4 * eighth, tileSide),
            pixelOf(still, 6 * eighth, 4 * eighth, tileSide),
          ),
          (ink, (255, 255, 255, 255)),
          reason: 'the ink, and the white ground where it is not ($mode)',
        );
      }
    });
  });

  testWidgets('under a paper that is NONE a canvas-size film lays nothing: '
      'clear where it keeps its clear colour, the white it stands on where '
      'it is opaque', (tester) async {
    // Q1's own words: 「캔버스 색이 「없음」이면 알파 형식에서 투명, 불투명
    // 형식에서 흰 바탕」. (A camera-size film shows the backdrop there, the
    // stage's floor — R3b.)
    await tester.runAsync(() async {
      final session = sessionOn(
        const ProjectBackground.color(cream, none: true),
      );
      expect(
        pixelOf(
          await filmFrame(session, gif, ExportSizeMode.canvas),
          4 * eighth,
          4 * eighth,
          tileSide,
        ),
        (0, 0, 0, 0),
      );
      expect(
        pixelOf(
          await filmFrame(session, mp4, ExportSizeMode.canvas),
          4 * eighth,
          4 * eighth,
          tileSide,
        ),
        (255, 255, 255, 255),
      );
    });
  });

  // Card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas:
  // what goes out in the place of a frame the graphics device refused.
  testWidgets('a film\'s bare frame is a gap\'s at the film\'s size: nothing '
      'of its cut, clear where the film keeps its clear colour', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      for (final format in [mp4, gif]) {
        for (final mode in ExportSizeMode.values) {
          final renderer = filmRenderer(session, format);
          final bare = await bytesOf(
            await pictureOfFilmFrame(
              renderer.bareFilmFrame(
                first(session),
                mode,
                preserveAlpha: format.wantsAlpha,
              ),
            ),
          );
          final gap = ExportFrameTask(
            cut: session.requireActiveCut,
            frameIndex: -1,
          );
          expect(
            bare,
            await bytesOf(
              await pictureOfFilmFrame(
                renderer
                    .videoRun([gap], mode, preserveAlpha: format.wantsAlpha)
                    .frame(0),
              ),
            ),
            reason: '${format.container} at the $mode size',
          );
          expect(
            pixelOf(bare, eighth, 4 * eighth, tileSide).$4,
            format.wantsAlpha ? 0 : 255,
          );
        }
      }
    });
  });

  testWidgets('🚨a film\'s frame asked at a preview\'s size is the same '
      'frame, smaller — and at its own size, the frame its run writes', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      const halfSide = tileSide ~/ 2;
      for (final mode in ExportSizeMode.values) {
        final half = await filmFrame(
          session,
          mp4,
          mode,
          outputSize: const CanvasSize(width: halfSide, height: halfSide),
        );
        expect(
          half.length,
          halfSide * halfSide * 4,
          reason: 'at the size asked ($mode)',
        );
        // A pixel in from the ink's edge: reduced as the canvas reduces
        // (7′, the engine's filter for the scale), the ink reaches the
        // first column of paper past it. ↩️Read at that column while a
        // reduced render's paper yielded the pixel the canvas's edge falls
        // in to the rows (#15).
        expect(
          (
            pixelOf(half, eighth, 2 * eighth, halfSide),
            pixelOf(half, 3 * eighth, 2 * eighth, halfSide),
          ),
          (ink, creamPixel),
          reason: 'the ink on the left, the paper on the right ($mode)',
        );

        final renderer = filmRenderer(session, mp4);
        expect(
          await filmFrame(session, mp4, mode),
          await bytesOf(
            await pictureOfFilmFrame(
              renderer
                  .videoRun([first(session)], mode, preserveAlpha: false)
                  .frame(0),
            ),
          ),
          reason: 'one frame, whoever asks for it ($mode)',
        );
      }
    });
  });

  testWidgets('one renderer asked for a frame at two sizes draws each at '
      'its own — and a frame nothing plays in at the size asked too', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      const halfSide = tileSide ~/ 2;
      const quarter = CanvasSize(width: halfSide, height: halfSide);
      for (final mode in ExportSizeMode.values) {
        // The window keeps one renderer for its preview, whatever the size
        // the preview asks at.
        final renderer = filmRenderer(session, mp4);
        Future<Uint8List> at(CanvasSize? size, {int frameIndex = 0}) async =>
            bytesOf(
              await renderer.renderVideoFrame(
                ExportFrameTask(
                  cut: session.requireActiveCut,
                  frameIndex: frameIndex,
                ),
                mode,
                preserveAlpha: false,
                outputSize: size,
              ),
            );
        expect(
          (await at(null)).length,
          tileSide * tileSide * 4,
          reason: '$mode',
        );
        final small = await at(quarter);
        expect(
          (
            small.length,
            pixelOf(small, eighth, 2 * eighth, halfSide),
            pixelOf(small, 3 * eighth, 2 * eighth, halfSide),
          ),
          (halfSide * halfSide * 4, ink, creamPixel),
          reason: 'not the picture held from the size before ($mode)',
        );
        expect(
          (await at(quarter, frameIndex: -1)).length,
          halfSide * halfSide * 4,
          reason: 'a gap ($mode)',
        );
      }
    });
  });

  group('the window', () {
    Future<void> pumpWindow(
      WidgetTester tester,
      EditorSessionManager session, {
      required ExportFormatSelection format,
      required ExportSizeMode sizeMode,
      PictureLanding cameraLook = cameraLookUnsaid,
    }) async {
      AppExport.settings.value = AppExportSettings(
        lastSpecs: ExportTabSpecs(
          sequence: SequenceExportSpec(
            format: format,
            sizeMode: sizeMode,
            cameraLook: cameraLook,
          ),
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      theTreeGoesFirst(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExportDialog(
              session: session,
              formatAvailability: ExportFormatAvailability.permissive(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.settleExportPreview();
    }

    /// The pixel of the preview's picture over the canvas's ([x], [y]).
    Future<(int, int, int, int)> previewPixel(
      WidgetTester tester,
      int x,
      int y,
    ) async {
      final image = tester.exportPreviewImage!;
      final width = image.width;
      final scale = width / size.width;
      final rgba = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!.buffer.asUint8List();
      return pixelOf(rgba, (x * scale).floor(), (y * scale).floor(), width);
    }

    for (final format in [mp4, gif]) {
      for (final sizeMode in ExportSizeMode.values) {
        testWidgets('🚨the Sequence tab\'s preview of a film is its file\'s '
            'frame: the paper under the bare canvas — ${format.container} '
            'at the ${sizeMode.name} size', (tester) async {
          final session = sessionOn(const ProjectBackground.color(cream));
          inkLeftHalf(session);
          await pumpWindow(
            tester,
            session,
            format: format,
            sizeMode: sizeMode,
          );
          expect(tester.exportPreviewImage, isNotNull, reason: 'LIVENESS');
          expect(await previewPixel(tester, eighth, 4 * eighth), ink);
          expect(
            await previewPixel(tester, 6 * eighth, 4 * eighth),
            creamPixel,
          );
        });
      }
    }

    testWidgets('the window lets go of what its film\'s preview held, as it '
        'closes', (tester) async {
      final heldBefore = HeldPictures.debugHeld;
      final session = sessionOn(const ProjectBackground.color(cream));
      inkLeftHalf(session);
      await pumpWindow(
        tester,
        session,
        format: mp4,
        sizeMode: ExportSizeMode.camera,
      );
      expect(
        HeldPictures.debugHeld,
        greaterThan(heldBefore),
        reason: 'LIVENESS: the preview holds its frame as a run does',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      expect(HeldPictures.debugHeld, heldBefore);
    });

    testWidgets('a film that keeps its clear colour is previewed clear where '
        'its file is: a canvas-size GIF under a paper that is none', (
      tester,
    ) async {
      final session = sessionOn(
        const ProjectBackground.color(cream, none: true),
      );
      inkLeftHalf(session);
      await pumpWindow(
        tester,
        session,
        format: gif,
        sizeMode: ExportSizeMode.canvas,
      );
      expect(
        await previewPixel(tester, eighth, 4 * eighth),
        ink,
        reason: 'LIVENESS',
      );
      expect(
        await previewPixel(tester, 6 * eighth, 4 * eighth),
        (0, 0, 0, 0),
      );
    });

    // 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자. 둘다 기본값은
    // 프로방식으로」. Each look on its own is the file's
    // (`what_a_tab_writes_lands_as_its_camera_quality_says_test.dart`).
    testWidgets('🎯the Sequence tab\'s 카메라 품질 picked anew draws its '
        'film anew in it: 최고 blends the ink into the paper where the camera '
        'magnifies, 초안 lays it on the pixels', (tester) async {
      final session = sessionOn(
        const ProjectBackground.color(cream),
        pose: CameraPose(
          center: CanvasPoint(x: tileSide / 2, y: tileSide / 2),
          scale: 0.5,
        ),
      );
      inkLeftHalf(session);
      await pumpWindow(
        tester,
        session,
        format: mp4,
        sizeMode: ExportSizeMode.camera,
      );
      Future<Iterable<(int, int, int, int)>> between() async {
        final image = tester.exportPreviewImage!;
        final rgba = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!.buffer.asUint8List();
        final across = [
          for (var x = 0; x < image.width; x += 1)
            pixelOf(rgba, x, image.height ~/ 2, image.width),
        ];
        expect(across.first, ink, reason: 'LIVENESS: the ink on the left');
        expect(across.last, creamPixel, reason: 'LIVENESS: the paper');
        return across.where((pixel) => pixel != ink && pixel != creamPixel);
      }

      expect(await between(), isNotEmpty, reason: '최고, nobody touched it');
      final draft = find.byKey(
        const ValueKey<String>('export-sequence-camera-look-fitted'),
      );
      await tester.ensureVisible(draft);
      await tester.pump();
      await tester.tap(draft);
      await tester.pump();
      await tester.settleExportPreview();
      expect(await between(), isEmpty, reason: '초안');
      await tester.untilTheExportPreviewLands();
    });

    testWidgets('an opaque film\'s preview stands on the white its file '
        'stands on, whatever colour the choice still carries for a still', (
      tester,
    ) async {
      final session = sessionOn(
        const ProjectBackground.color(cream, none: true),
      );
      await pumpWindow(
        tester,
        session,
        format: mp4.copyWith(backgroundArgb: 0xFF000000),
        sizeMode: ExportSizeMode.canvas,
      );
      expect(
        await previewPixel(tester, 4 * eighth, 4 * eighth),
        (255, 255, 255, 255),
      );
    });
  });
}
