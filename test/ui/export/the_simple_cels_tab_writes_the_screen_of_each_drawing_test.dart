import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';

import '../../helpers/export_preview_probe.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// I-220: the Simple Cels tab writes each drawing of the layer in hand as
/// the screen of the frame it first shows at — every row the screen shows,
/// not the layer alone (the script's `tv_SaveDisplay`) — on white, named as
/// a cel is; over the timeline's selection on the layer, else the layer
/// whole (Q1 「지금 레이어 하나」, Q2 「타임라인의 선택 범위」).
void main() {
  const size = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  const cutId = CutId('cut');
  const black = [0, 0, 0, 255];
  const blue = [10, 20, 220, 255];
  const green = [10, 200, 30, 255];

  late Directory temp;
  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-simple-cels');
  });
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  /// 「A」 shows its 1 on frames 0–1 and its 2 on 2–3; 「B」 shows its one
  /// drawing on all four. A's 1 is a black dot at (2, 2), its 2 a blue one
  /// at (3, 3); B's a green one at (5, 5).
  EditorSessionManager film() {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: size,
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: cutId,
                name: 'CUT',
                duration: 4,
                canvasSize: size,
                layers: [
                  Layer(
                    id: const LayerId('b'),
                    name: 'B',
                    frames: [
                      Frame(id: const FrameId('b1'), duration: 1, name: '1'),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('b1'),
                        length: 4,
                      ),
                    },
                  ),
                  Layer(
                    id: const LayerId('a'),
                    name: 'A',
                    frames: [
                      Frame(id: const FrameId('a1'), duration: 1, name: '1'),
                      Frame(id: const FrameId('a2'), duration: 1, name: '2'),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('a1'),
                        length: 2,
                      ),
                      2: const TimelineExposure.drawing(
                        FrameId('a2'),
                        length: 2,
                      ),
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
    final cut = session.requireActiveCut;
    for (final (row, cel, (x, y), rgba) in [
      ('a', 'a1', (2, 2), black),
      ('a', 'a2', (3, 3), blue),
      ('b', 'b1', (5, 5), green),
    ]) {
      final pixels = Uint8List(size.width * size.height * 4)
        ..setAll((y * size.width + x) * 4, rgba);
      session.renderCaches.brushFrameStore.storeBakedSurface(
        session.brushFrameKeyForCut(
          cut,
          LayerId(row),
          PictureId.first(FrameId(cel)),
        ),
        BitmapSurface(
          canvasSize: size,
          tileSize: defaultCelTileSize,
          tiles: {
            TileCoord(x: 0, y: 0): BitmapTile(
              size: defaultCelTileSize,
              pixels: pixels,
            ),
          },
        ),
      );
    }
    session.selectLayer(const LayerId('a'));
    return session;
  }

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: () async => temp.path,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('export-tab-simpleCels')),
    );
    await tester.pump();
    // What the preview asked for lands before the test ends: a screen it
    // was laid on stays unfreed otherwise (export_preview_probe.dart).
    await tester.untilTheExportPreviewLands();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Future<List<String>> exported(WidgetTester tester) async {
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.runAsync(state.export);
    await tester.untilTheExportPreviewLands();
    await tester.pump();
    return [for (final file in temp.listSync()) file.uri.pathSegments.last]
      ..sort();
  }

  /// The colour of [file]'s pixel at ([x], [y]), as its PNG reads.
  List<int> pixel(String file, int x, int y) {
    final image = img.decodePng(File('${temp.path}/$file').readAsBytesSync())!;
    final at = image.getPixel(x, y);
    return [at.r.toInt(), at.g.toInt(), at.b.toInt(), at.a.toInt()];
  }

  const white = [255, 255, 255, 255];

  testWidgets('each drawing of the layer in hand is a file, the screen of '
      'the frame it first shows at: every row it shows, on white', (
    tester,
  ) async {
    await pumpDialog(tester, film());

    expect(await exported(tester), ['A1.png', 'A2.png']);
    expect(pixel('A1.png', 2, 2), black);
    expect(pixel('A1.png', 3, 3), white);
    expect(pixel('A2.png', 3, 3), blue);
    expect(pixel('A2.png', 2, 2), white);
    for (final file in ['A1.png', 'A2.png']) {
      expect(
        pixel(file, 5, 5),
        green,
        reason: 'the screen, not the layer alone: B shows on $file\'s frame',
      );
    }
    expect(pixel('A1.png', 0, 0), white, reason: 'the script\'s white');
  });

  testWidgets('the timeline\'s selection on the layer keeps the drawings '
      'that show in it', (tester) async {
    final session = film();
    session.frameRangeSelection.value = const TimelineFrameRangeSelection(
      layerId: LayerId('a'),
      startIndex: 2,
      endIndexExclusive: 4,
    );
    await pumpDialog(tester, session);

    expect(await exported(tester), ['A2.png']);
  });

  testWidgets('a selection on another layer leaves the layer in hand whole', (
    tester,
  ) async {
    final session = film();
    session.frameRangeSelection.value = const TimelineFrameRangeSelection(
      layerId: LayerId('b'),
      startIndex: 2,
      endIndexExclusive: 4,
    );
    await pumpDialog(tester, session);

    expect(await exported(tester), ['A1.png', 'A2.png']);
  });

  testWidgets('another layer in hand writes its own drawings', (
    tester,
  ) async {
    final session = film()..selectLayer(const LayerId('b'));
    await pumpDialog(tester, session);

    expect(await exported(tester), ['B1.png']);
  });
}
