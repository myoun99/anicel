import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuShown;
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
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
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
import 'package:anicel/src/ui/export/png_sequence_export_service.dart'
    show ExportWriteSummary;
import 'package:anicel/src/ui/export/video_export_service.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// WHAT A TAB WRITES LANDS AS ITS 「카메라 품질」 SAYS — 🗣️F-652-Q3 (유저
/// 2026-12-05): 「따로로 하자. 둘다 기본값은 프로방식으로」. The preview and
/// the file each tab that shoots through the camera writes, read back:
/// 최고 blends the ink into the paper where the camera magnifies, 초안
/// lays it on the pixels.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  opensTheEnginesScreens();
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('qa-camera-look'));
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  const side = defaultCelTileSize;
  const size = CanvasSize(width: side, height: side);
  const cutId = CutId('cut');
  const rowId = LayerId('a');
  final drawing = Frame(id: const FrameId('f1'), duration: 1, name: '1');

  /// One cut of one key drawing inked on its left half, its camera the
  /// canvas's size zoomed twice around its middle.
  EditorSessionManager film() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        cameraSize: size,
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [
              Cut(
                id: cutId,
                name: 'Cut',
                duration: 1,
                canvasSize: size,
                camera: CutCamera(
                  keyframes: {
                    0: CameraPose(
                      center: CanvasPoint(x: side / 2, y: side / 2),
                      zoom: 2,
                    ),
                  },
                ),
                layers: [
                  Layer(
                    id: rowId,
                    name: 'A',
                    frames: [drawing],
                    timeline: {
                      0: TimelineExposure.drawing(drawing.id, length: 1),
                    },
                    mark: const LayerMark(process: LayerProcess.key),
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
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      if ((i ~/ 4) % side < side ~/ 2) {
        pixels
          ..[i + 2] = 200
          ..[i + 3] = 255;
      }
    }
    parkCold(session.renderCaches.brushFrameStore, {
      session.brushFrameKeyForCut(session.requireActiveCut, rowId, drawing.id):
          BitmapSurface(
            canvasSize: size,
            tileSize: side,
            tiles: {
              TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels),
            },
          ),
    });
    return session;
  }

  /// The pixels across the middle of [image].
  Future<List<(int, int, int, int)>> across(
    WidgetTester tester,
    ui.Image image,
  ) async {
    final rgba = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    final y = image.height ~/ 2;
    return [
      for (var x = 0; x < image.width; x += 1)
        (
          rgba[(y * image.width + x) * 4],
          rgba[(y * image.width + x) * 4 + 1],
          rgba[(y * image.width + x) * 4 + 2],
          rgba[(y * image.width + x) * 4 + 3],
        ),
    ];
  }

  /// The export window over [session] on [tab], its specs [spec] — its
  /// movies written by [movie] where one is given.
  Future<void> openOn(
    WidgetTester tester,
    EditorSessionManager session,
    ExportTab tab,
    ExportTabSpec spec, {
    VideoExportService? movie,
  }) async {
    AppExport.settings.value = AppExportSettings(
      lastSpecs: const ExportTabSpecs().withSpec(spec),
    );
    await tester.binding.setSurfaceSize(const Size(1880, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            key: ValueKey(spec),
            session: session,
            exportDirectoryPicker: () async => temp.path,
            formatAvailability: ExportFormatAvailability.permissive(),
            videoExportService: movie ?? const VideoExportService(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(ValueKey<String>('export-tab-${tab.name}')));
    await tester.pump();
  }

  /// The pixels across the middle of the picture [tab] previews of [film]
  /// under [spec], and of the one it writes.
  Future<
    ({List<(int, int, int, int)> preview, List<(int, int, int, int)> file})
  >
  shownAndWritten(
    WidgetTester tester,
    ExportTab tab,
    ExportTabSpec spec,
  ) async {
    await openOn(tester, film(), tab, spec);
    await tester.settleExportPreview();
    final preview = await across(tester, tester.exportPreviewImage!);
    await tester.untilTheExportPreviewLands();
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.runAsync(state.export);
    await tester.pump();
    final written = [
      for (final name in filesWrittenUnder(temp))
        if (name.endsWith('.png')) name,
    ];
    expect(written, hasLength(1), reason: '${tab.name} wrote $written');
    final image = (await tester.runAsync(
      () => ui.instantiateImageCodec(
        File('${temp.path}/${written.single}').readAsBytesSync(),
      ).then((codec) => codec.getNextFrame()).then((frame) => frame.image),
    ))!;
    addTearDown(image.dispose);
    return (preview: preview, file: await across(tester, image));
  }

  /// What lies between the ink at the left end and the bare paper at the
  /// right: neither.
  Iterable<(int, int, int, int)> between(List<(int, int, int, int)> across) {
    expect(across.first.$3, 200, reason: 'LIVENESS: the ink on the left');
    expect(across.last, isNot(across.first), reason: 'LIVENESS: the paper');
    return across.where(
      (pixel) => pixel != across.first && pixel != across.last,
    );
  }

  const still = ExportFormatSelection(kind: ExportMediaKind.still);
  final tabs = <ExportTab, ExportTabSpec Function(PictureLanding look)>{
    ExportTab.sequence: (look) => SequenceExportSpec(
      format: still,
      sizeMode: ExportSizeMode.camera,
      cameraLook: look,
    ),
    ExportTab.image: (look) => ImageExportSpec(cameraLook: look),
    ExportTab.cels: (look) => CelsExportSpec(
      kinds: const {ExportCelKind.cel},
      sizeMode: ExportSizeMode.camera,
      cameraLook: look,
    ),
  };

  for (final MapEntry(key: tab, value: spec) in tabs.entries) {
    for (final look in PictureLanding.values) {
      testWidgets('the ${tab.name} tab previews and writes its picture '
          '${look.name}', (tester) async {
        final (:preview, :file) = await shownAndWritten(
          tester,
          tab,
          spec(look),
        );
        for (final (what, pixels) in [('preview', preview), ('file', file)]) {
          switch (look) {
            case PictureLanding.smooth:
              expect(between(pixels), isNotEmpty, reason: '$what blended');
            case PictureLanding.fitted:
              expect(between(pixels), isEmpty, reason: '$what on the pixels');
          }
        }
      });
    }
  }

  /// The pixels across the middle of [rgba], [width] pixels a row.
  List<(int, int, int, int)> acrossBytes(Uint8List rgba, int width) {
    final y = rgba.length ~/ (width * 4) ~/ 2;
    return [
      for (var x = 0; x < width; x += 1)
        (
          rgba[(y * width + x) * 4],
          rgba[(y * width + x) * 4 + 1],
          rgba[(y * width + x) * 4 + 2],
          rgba[(y * width + x) * 4 + 3],
        ),
    ];
  }

  // The Sequence tab's movie and the Cels tab's film are one writer's
  // (`_writeFilm`): each frame is shot as the tab's row says.
  for (final look in PictureLanding.values) {
    testWidgets('the sequence tab films its movie ${look.name}', (
      tester,
    ) async {
      final movie = _FramesKept();
      await openOn(
        tester,
        film(),
        ExportTab.sequence,
        SequenceExportSpec(
          format: const ExportFormatSelection(),
          sizeMode: ExportSizeMode.camera,
          includeAudio: false,
          cameraLook: look,
        ),
        movie: movie,
      );
      final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
      await tester.runAsync(state.export);
      await tester.pump();

      expect(movie.frames, hasLength(1), reason: '⛔premise: one frame');
      final (:width, :rgba) = movie.frames.single;
      final pixels = acrossBytes(rgba, width);
      switch (look) {
        case PictureLanding.smooth:
          expect(between(pixels), isNotEmpty, reason: 'the frame blended');
        case PictureLanding.fitted:
          expect(between(pixels), isEmpty, reason: 'the frame on the pixels');
      }
    });
  }

  /// A conte of one cut, its one drawing inked on its left half, the
  /// camera half the canvas zoomed twice around its middle: each cell's
  /// picture magnified.
  EditorSessionManager book() {
    const canvas = CanvasSize(width: 64, height: 36);
    const conteId = CutId('conte');
    const row = LayerId('sb');
    final cell = Frame(id: const FrameId('c1'), duration: 6);
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('book'),
        name: 'Book',
        createdAt: DateTime.utc(2026),
        cameraSize: const CanvasSize(width: 32, height: 18),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'V',
            cuts: [
              Cut(
                id: conteId,
                name: '1',
                duration: 6,
                canvasSize: canvas,
                camera: CutCamera(
                  keyframes: {
                    0: CameraPose(center: CanvasPoint(x: 32, y: 18), zoom: 2),
                  },
                ),
                layers: [
                  Layer(
                    id: row,
                    name: 'SB',
                    kind: LayerKind.storyboard,
                    frames: [cell],
                    timeline: {
                      0: TimelineExposure.drawing(cell.id, length: 6),
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      if ((i ~/ 4) % side < canvas.width ~/ 2) {
        pixels
          ..[i + 2] = 200
          ..[i + 3] = 255;
      }
    }
    parkCold(session.renderCaches.brushFrameStore, {
      session.brushFrameKeyForCut(session.requireActiveCut, row, cell.id):
          BitmapSurface(
            canvasSize: canvas,
            tileSize: side,
            tiles: {
              TileCoord(x: 0, y: 0): BitmapTile(size: side, pixels: pixels),
            },
          ),
    });
    return session;
  }

  /// The RGBA of the last page the conte tab writes as pictures, its cells
  /// shot as [look] says.
  Future<Uint8List> lastPage(WidgetTester tester, PictureLanding look) async {
    await openOn(
      tester,
      book(),
      ExportTab.conte,
      ConteExportSpec(format: ExportConteFormat.pageImage, cameraLook: look),
    );
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.runAsync(state.export);
    await tester.pump();
    final pages = [
      for (final name in filesWrittenUnder(temp))
        if (name.endsWith('.png')) name,
    ]..sort();
    expect(pages, isNotEmpty, reason: '⛔premise: the pages are written');
    final file = File('${temp.path}/${pages.last}');
    final image = (await tester.runAsync(
      () => ui.instantiateImageCodec(
        file.readAsBytesSync(),
      ).then((codec) => codec.getNextFrame()).then((frame) => frame.image),
    ))!;
    addTearDown(image.dispose);
    final rgba = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!.buffer.asUint8List();
    for (final name in pages) {
      File('${temp.path}/$name').deleteSync();
    }
    return rgba;
  }

  // 🗣️F-652-Q3: the conte book follows its own tab's row — not the
  // screen's 「카메라 품질」, which stays 최고 here.
  testWidgets('the conte tab prints its cells as its own row says, '
      'whatever the screen shows', (tester) async {
    final best = await lastPage(tester, PictureLanding.smooth);
    final draft = await lastPage(tester, PictureLanding.fitted);

    expect(
      [for (var i = 2; i < best.length; i += 4) best[i] == 200].contains(true),
      isTrue,
      reason: 'LIVENESS: the cell prints the ink',
    );
    expect(best.length, draft.length, reason: '⛔premise: the same page');
    expect(
      best,
      isNot(equals(draft)),
      reason: '초안 lays the cell on the pixels where 최고 blends it',
    );
  });
}

/// A movie writer that keeps each frame's pixels — premultiplied RGBA,
/// row after row — and writes a byte for the file.
class _FramesKept extends VideoExportService {
  final List<({int width, Uint8List rgba})> frames = [];

  @override
  Future<ExportWriteSummary> exportVideo({
    required int count,
    required Future<GpuShown?> Function(int index) renderFrame,
    required String outputFilePath,
    required ProjectFrameRate frameRate,
    String? audioMixPath,
    SoundBefore? soundBefore,
    ExportVideoContainer container = ExportVideoContainer.mp4,
    ExportVideoCodec codec = ExportVideoCodec.h264,
    bool alpha = false,
    int bitrateBps = 0,
    ExportGifSettings gif = const ExportGifSettings(),
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    for (var index = 0; index < count; index += 1) {
      final frame = await renderFrame(index);
      if (frame != null) {
        frames.add((
          width: frame.width,
          rgba: frame.export.read(frame).take(),
        ));
      }
    }
    File(outputFilePath).writeAsBytesSync(const [0]);
    return (written: count, processed: count);
  }
}
