import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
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
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/dart_sources.dart' show filesUnder;
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1 (유저
/// 2026-12-16): 「투명하게 공개하고 선택지 주는게 중요… 해당 상황 메시지로
/// 알리고, 거기에 다시 읽기 시도하는 버튼 두고, 뺀 채로 내보내는 버튼 둠」 —
/// in the export window, through the renderers its runs make
/// (`ExportFrameRenderer.forFormat`), each handed the run's cels to leave
/// out. ↩️No run handed them on (검증/메인PC 12-17: the renderer's own pins
/// make it directly, and the window's six `forFormat`s passed none).
void main() {
  const tileSide = defaultCelTileSize;
  const canvasSize = CanvasSize(width: tileSide, height: tileSide);
  const cutId = CutId('cut');
  const under = LayerId('under');
  const over = LayerId('over');
  const drawing = FrameId('f1');

  late Directory temp;
  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-unread-export');
  });
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  /// A cel of one tile, opaque, its red [red].
  BitmapSurface ink(int red) {
    final pixels = Uint8List(tileSide * tileSide * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = red;
      pixels[i + 3] = 255;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: tileSide,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(size: tileSide, pixels: pixels),
      },
    );
  }

  Layer row(LayerId id) => Layer(
    id: id,
    name: id.value,
    frames: [Frame(id: drawing, duration: 1)],
    timeline: const {0: TimelineExposure.drawing(drawing, length: 1)},
  );

  /// A cut of the row under, red 40, and the one over, red 200 — each cel
  /// kept in a file of the run's room — and the file the one over is kept
  /// in, moved away: it would not read.
  ({EditorSessionManager session, File away, String home}) aCelAway() {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: canvasSize,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: cutId,
                name: 'Cut',
                duration: 1,
                canvasSize: canvasSize,
                layers: [
                  row(under),
                  row(over),
                  createCameraLayer(cutId: cutId),
                ],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(s.dispose);
    BrushFrameKey celOf(LayerId layer) =>
        s.brushFrameKeyForCut(s.requireActiveCut, layer, drawing);
    final store = s.renderCaches.brushFrameStore;
    parkCold(store, {celOf(under): ink(40), celOf(over): ink(200)});
    final home = store.bakedSnapshotForSave().cold[celOf(over)]!.filePath;
    final away = File(home).renameSync('$home.away');
    addTearDown(() {
      if (away.existsSync()) {
        away.renameSync(home);
      }
    });
    return (session: s, away: away, home: home);
  }

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager session,
    ExportTab tab,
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
    await tester.tap(find.byKey(ValueKey<String>('export-tab-${tab.jsonValue}')));
    await tester.pump();
    await pickExportStill(tester, ExportStillFormat.png);
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Finder way(String key) => find.byKey(ValueKey<String>('unread-cel-$key'));

  /// Starts [state]'s run, waits for the window it puts up over the cel
  /// that would not read, presses [key], and waits for the run to end.
  Future<void> exportAnswering(
    WidgetTester tester,
    ExportDialogState state,
    String key, {
    void Function()? before,
  }) async {
    var ended = false;
    await tester.runAsync(() async {
      unawaited(state.export().then((_) => ended = true));
    });
    expect(
      await settleAsync(tester, () => way(key).evaluate().isNotEmpty),
      isTrue,
      reason: 'the run asks of the cel that would not read',
    );
    before?.call();
    await tester.tap(way(key));
    await tester.pump();
    expect(
      await settleAsync(tester, () => ended),
      isTrue,
      reason: 'the run went on and ended',
    );
    await tester.pump();
  }

  /// The red of the first pixel of the one PNG the run wrote.
  int redWritten() {
    final png = filesUnder(
      temp.path,
    ).singleWhere((file) => file.path.endsWith('.png'));
    return img.decodePng(png.readAsBytesSync())!.getPixel(0, 0).r.toInt();
  }

  final notice = find.byKey(const ValueKey<String>('export-left-out-notice'));

  for (final tab in [
    ExportTab.image,
    ExportTab.sequence,
  ]) {
    testWidgets('🚨the ${tab.name} tab, a cel that would not read: the window '
        'asks, 「뺀 채로 내보내기」 writes the file without it, and the end '
        'names it', (tester) async {
      final (:session, away: _, home: _) = aCelAway();
      final state = await pumpDialog(tester, session, tab);

      await exportAnswering(tester, state, 'leave-out');

      expect(redWritten(), 40, reason: 'the row under, the cel over left out');
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(
            AppText.strings.imIntoRowCell('over', 1),
          ),
        ),
        findsOneWidget,
        reason: 'the end names the cel it went without',
      );
      await tester.untilTheExportPreviewLands();
    });
  }

  testWidgets('🚨「다시 읽기」 once the file is back draws the cel into the '
      'file', (tester) async {
    final (:session, :away, :home) = aCelAway();
    final state = await pumpDialog(tester, session, ExportTab.image);

    await exportAnswering(
      tester,
      state,
      'read-again',
      before: () => away.renameSync(home),
    );

    expect(redWritten(), 200, reason: 'the cel over, read again');
    expect(notice, findsNothing, reason: 'nothing was left out');
    await tester.untilTheExportPreviewLands();
  });

  // -Q2 (유저 12-16 「추천대로」 = b): 「뺀 채로 내보내기」 is of the one
  // export it was pressed in.
  testWidgets('🚨the next export in the same window asks again', (
    tester,
  ) async {
    final (:session, away: _, home: _) = aCelAway();
    final state = await pumpDialog(tester, session, ExportTab.image);

    await exportAnswering(tester, state, 'leave-out');
    await exportAnswering(tester, state, 'leave-out');
    await tester.untilTheExportPreviewLands();
  });
}
