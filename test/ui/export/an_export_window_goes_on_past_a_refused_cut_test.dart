import 'dart:async';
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
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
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
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/a_cut_the_engine_refuses.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/dart_sources.dart' show filesUnder;
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/frames_kept.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🚨card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas
/// (1.0.2, 검증/서피스): 「전체 작품 내보내기는 0장으로 끝난다」 — one cut the
/// graphics device refuses, and the film of all of them went. In the window,
/// through the renderers its runs make: the window asks, 「뺀 채로 내보내기」
/// writes the rest, and the end names what is not in it.
void main() {
  const tileSide = defaultCelTileSize;
  const small = CanvasSize(width: tileSide, height: tileSide);
  const cuts = ['1', '2', '3'];
  const row = LayerId('row');
  const drawing = FrameId('f1');

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('qa-refused-export'));
  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  /// Three cuts of two frames, the cuts 1 and 3 of an opaque red of 40 and
  /// 200, and the one between them refused.
  EditorSessionManager aFilm({bool conte = false}) {
    Cut cut(String name) {
      final refused = name == '2';
      final id = CutId('cut$name');
      return Cut(
        id: id,
        name: name,
        duration: 2,
        canvasSize: refused ? refusedCanvas : small,
        layers: [
          Layer(
            id: row,
            name: 'row',
            frames: [Frame(id: drawing, duration: 1, name: '1')],
            timeline: const {0: TimelineExposure.drawing(drawing, length: 2)},
            effects: refused ? [readsAllOfIt] : const <LayerEffect>[],
          ),
          if (conte)
            Layer(
              id: const LayerId('sb'),
              name: 'SB',
              kind: LayerKind.storyboard,
              frames: [Frame(id: const FrameId('sb0'), duration: 1)],
              timeline: const {
                0: TimelineExposure.drawing(FrameId('sb0'), length: 2),
              },
            ),
          createCameraLayer(cutId: id),
        ],
      );
    }

    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: small,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [for (final name in cuts) cut(name)],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(session.dispose);
    final all = session.repository.requireProject().tracks.single.cuts;
    BitmapSurface red(int red) => BitmapSurface(
      canvasSize: small,
      tileSize: tileSide,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: tileSide,
          pixels: Uint8List.fromList([
            for (var at = 0; at < tileSide * tileSide; at += 1)
              ...[red, 0, 0, 255],
          ]),
        ),
      },
    );
    parkCold(session.renderCaches.brushFrameStore, {
      for (final (cut, picture) in [
        (all[0], red(40)),
        (all[1], inkTooFarApart(tileSide)),
        (all[2], red(200)),
      ])
        session.brushFrameKeyForCut(
          cut,
          row,
          const PictureId.first(drawing),
        ): picture,
    });
    return session;
  }

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager session,
    ExportTab tab, {
    String? conteFormat,
    VideoExportService? movie,
    Size screen = const Size(1280, 720),
  }) async {
    AppExport.settings.value = AppExportSettings(
      lastSpecs: const ExportTabSpecs(
        sequence: SequenceExportSpec(scope: ExportScopeKind.project),
      ),
    );
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: () async => temp.path,
            formatAvailability: ExportFormatAvailability.permissive(),
            videoExportService: movie ?? const VideoExportService(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(ValueKey<String>('export-tab-${tab.jsonValue}')),
    );
    await tester.pump();
    if (conteFormat != null) {
      await pickPaperFormat(tester, 'export-conteformat', conteFormat);
    } else if (movie == null) {
      await pickExportStill(tester, ExportStillFormat.png);
    }
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  /// Starts [state]'s run, presses 「뺀 채로 내보내기」 on the window it puts
  /// up — once, for the whole run — and waits for its end.
  Future<void> exportLeavingOut(
    WidgetTester tester,
    ExportDialogState state,
  ) async {
    var ended = false;
    await tester.runAsync(() async {
      unawaited(state.export().then((_) => ended = true));
    });
    final way = find.byKey(const ValueKey<String>('refused-frame-leave-out'));
    expect(
      await settleAsync(tester, () => way.evaluate().isNotEmpty),
      isTrue,
      reason: 'the run asks of the frame that was refused',
    );
    await tester.tap(way);
    await tester.pump();
    expect(
      await settleAsync(tester, () => ended),
      isTrue,
      reason: 'the run went on, and asked no more',
    );
    await tester.pump();
  }

  /// What the end's notice lists, by the words it is said in — of [ends]
  /// runs, a notice each.
  void theEndNames(String place, {int ends = 1}) {
    final notice = find.byKey(const ValueKey<String>('export-left-out-notice'));
    expect(
      find.descendant(of: notice, matching: find.textContaining(place)),
      findsNWidgets(ends),
    );
  }

  String framesOf(EditorSessionManager session, String cut, int from, int to) =>
      'c$cut · ${session.framePlaceLabel(from)}'
      '${from == to ? '' : '–${session.framePlaceLabel(to)}'}';

  testWidgets('🚨the film of three cuts, the middle one refused: the frames '
      'of the others as they are, its own bare and in their place, and the '
      'end names them', (tester) async {
    final session = aFilm();
    final movie = FramesKept();
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.sequence,
      movie: movie,
    );

    await exportLeavingOut(tester, state);

    expect(
      [for (final frame in movie.frames) frame.rgba[0]],
      [40, 40, isNot(anyOf(40, 200)), isNot(anyOf(40, 200)), 200, 200],
      reason: '⛔never a frame fewer: its sound would run ahead',
    );
    expect(
      {for (final frame in movie.frames) (frame.width, frame.rgba.length)},
      hasLength(1),
      reason: 'the bare ones at the film\'s size',
    );
    theEndNames(framesOf(session, '2', 0, 1));
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('🚨its pictures, a file each: those of the others written, and '
      'the end names the frames that were not — not as blank ones', (
    tester,
  ) async {
    final session = aFilm();
    final state = await pumpDialog(tester, session, ExportTab.sequence);

    await exportLeavingOut(tester, state);

    expect(
      [
        for (final file in filesUnder(temp.path))
          if (file.path.endsWith('.png'))
            img.decodePng(file.readAsBytesSync())!.getPixel(0, 0).r.toInt(),
      ]..sort(),
      [40, 40, 200, 200],
    );
    theEndNames(framesOf(session, '2', 0, 1));
    final strings = AppText.strings;
    expect(find.text(strings.exDone(strings.exFrameCount(4))), findsOneWidget);
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('🚨the preview of a page with a refused panel says it on the '
      'page, and asks nothing', (tester) async {
    final session = aFilm(conte: true);
    await pumpDialog(tester, session, ExportTab.conte, conteFormat: 'png');

    // The book opens on its covers; the panels are on its last page.
    tester.exportPreview.turnToPage(
      tester.exportPreviewDocument!.pageCount - 1,
    );
    final pill = find.byKey(const ValueKey<String>('refused-frame-pill'));
    expect(
      await settleAsync(tester, () => pill.evaluate().isNotEmpty),
      isTrue,
    );
    expect(
      find.byKey(const ValueKey<String>('refused-frame-leave-out')),
      findsNothing,
      reason: 'nothing is on its way out: there is none to leave it out of',
    );
    await tester.untilTheExportPreviewLands();
  });

  for (final format in ['png', 'pdf']) {
    testWidgets('🚨the conte\'s $format, a panel of it refused: the book is '
        'written with that panel blank, and the end names it', (tester) async {
      final session = aFilm(conte: true);
      final state = await pumpDialog(
        tester,
        session,
        ExportTab.conte,
        conteFormat: format,
      );

      await exportLeavingOut(tester, state);

      final written = [
        for (final file in filesUnder(temp.path))
          if (file.path.endsWith('.$format')) file,
      ];
      expect(written, isNotEmpty);
      if (format == 'png') {
        bool anyShows(int red) => written.any(
          (file) => img
              .decodePng(file.readAsBytesSync())!
              .any(
                (pixel) =>
                    pixel.r == red && pixel.g == 0 && pixel.b == 0,
              ),
        );
        expect((anyShows(40), anyShows(200)), (true, true));
      }
      theEndNames(framesOf(session, '2', 0, 0));
      await tester.untilTheExportPreviewLands();
    });
  }


  testWidgets('🚨a queue goes on past it as a run does, and the run after it '
      'asks and names its own', (tester) async {
    final session = aFilm();
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.sequence,
      // Room for the queue beside the preview: its rows say what each wrote.
      screen: const Size(2040, 860),
    );
    final way = find.byKey(const ValueKey<String>('refused-frame-leave-out'));
    final add = find.byKey(const ValueKey<String>('export-queue-add-button'));
    await tester.ensureVisible(add);
    for (var job = 0; job < 2; job += 1) {
      await tester.tap(add);
      await tester.pump();
    }

    for (final run in [state.export, state.runQueue, state.export]) {
      var ended = false;
      await tester.runAsync(() async {
        unawaited(run().then((_) => ended = true));
      });
      expect(
        await settleAsync(tester, () => way.evaluate().isNotEmpty || ended),
        isTrue,
      );
      expect(way, findsOneWidget, reason: 'each run asks of its own');
      await tester.tap(way);
      await tester.pump();
      expect(await settleAsync(tester, () => ended), isTrue);
      await tester.pump();
    }
    theEndNames(framesOf(session, '2', 0, 1), ends: 3);
    final strings = AppText.strings;
    expect(
      find.text(strings.exDone(strings.exFrameCount(4))),
      findsNWidgets(3),
      reason: 'each of the queue\'s two and the run after it, the ones before '
          'it not among what it left out',
    );
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a run stopped by a refusal says so in the app\'s words, not '
      'the engine\'s', (tester) async {
    final session = aFilm();
    final state = await pumpDialog(tester, session, ExportTab.sequence);
    var ended = false;
    await tester.runAsync(() async {
      unawaited(state.export().then((_) => ended = true));
    });
    final way = find.byKey(const ValueKey<String>('refused-frame-leave-out'));
    expect(
      await settleAsync(tester, () => way.evaluate().isNotEmpty),
      isTrue,
    );
    // The window gone with neither pressed, as when what is under it goes.
    Navigator.of(tester.element(way)).pop();
    expect(await settleAsync(tester, () => ended), isTrue);
    await tester.pump();
    expect(
      find.textContaining(AppText.strings.gpuTooLargeNotice),
      findsWidgets,
    );
    expect(find.textContaining('a page holds'), findsNothing);
    await tester.untilTheExportPreviewLands();
  });
}
