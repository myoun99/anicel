import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';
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
import 'package:anicel/src/models/export_size_mode.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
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
            session: film(),
            exportDirectoryPicker: () async => temp.path,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(ValueKey<String>('export-tab-${tab.name}')));
    await tester.pump();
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
}
