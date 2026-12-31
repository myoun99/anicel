import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/dart_sources.dart' show filesUnder;
import '../../helpers/export_cels_alone.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/frames_kept.dart';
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
///
/// 🚨EVERY TAB, AND EVERY PICTURE A FILE IS MADE OF: a sheet's handwriting
/// as a cut's cel, a conte's panels as a frame. ↩️Till 2026-12-17 a conte's
/// PDF and Photoshop document stopped with the error and asked nothing, its
/// pages skipped a cel a screen had noted unasked, and a sheet's
/// handwriting that would not read went out of every sheet unsaid.
void main() {
  const tileSide = defaultCelTileSize;
  const canvasSize = CanvasSize(width: tileSide, height: tileSide);
  const cutId = CutId('cut');
  const under = LayerId('under');
  const over = LayerId('over');
  const drawing = FrameId('f1');
  const blockInk = 'block-ink';

  late Directory temp;
  setUp(() {
    AppExport.settings.value = exportSettingsWritingCelsAlone();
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
    frames: [Frame(id: drawing, duration: 1, name: '1')],
    timeline: const {0: TimelineExposure.drawing(drawing, length: 1)},
    // A row of cels, as the Cels and the AE tabs write theirs.
    mark: const LayerMark(process: LayerProcess.key),
  );

  /// The storyboard row a conte prints the cut by: a frame a block, each
  /// written on — the first as [blockInk].
  Layer storyboard({int blocks = 1}) => Layer(
    id: const LayerId('sb'),
    name: 'SB',
    kind: LayerKind.storyboard,
    frames: [
      for (var n = 0; n < blocks; n += 1)
        Frame(id: FrameId('sb$n'), duration: 1),
    ],
    timeline: {
      for (var n = 0; n < blocks; n += 1)
        n: TimelineExposure.drawing(
          FrameId('sb$n'),
          length: 1,
          memo: ExposureMemo(inkId: n == 0 ? blockInk : '$blockInk-$n'),
        ),
    },
  );

  BrushFrameKey celOf(EditorSessionManager session, LayerId layer) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        layer,
        const PictureId.first(drawing),
      );

  /// A cut of the row under, red 40, and the one over, red 200 — each cel
  /// kept in a file of the run's room — the row under in hand; where
  /// [conte], with the storyboard row a conte prints it by, of [blocks].
  EditorSessionManager aCut({bool conte = false, int blocks = 1}) {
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
                duration: blocks,
                canvasSize: canvasSize,
                layers: [
                  row(under),
                  row(over),
                  if (conte) storyboard(blocks: blocks),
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
    parkCold(s.renderCaches.brushFrameStore, {
      celOf(s, under): ink(40),
      celOf(s, over): ink(200),
    });
    s.selectLayer(under);
    return s;
  }

  /// The file [store] keeps [cel] in, moved away: it would not read.
  ({File away, String home}) movedAway(
    BrushFrameStore store,
    BrushFrameKey cel,
  ) {
    final home = store.bakedSnapshotForSave().cold[cel]!.filePath;
    final away = File(home).renameSync('$home.away');
    addTearDown(() {
      if (away.existsSync()) {
        away.renameSync(home);
      }
    });
    return (away: away, home: home);
  }

  /// [aCut] with the file its cel over is kept in moved away.
  ({EditorSessionManager session, File away, String home}) aCelAway({
    bool conte = false,
  }) {
    final session = aCut(conte: conte);
    final (:away, :home) = movedAway(
      session.renderCaches.brushFrameStore,
      celOf(session, over),
    );
    return (session: session, away: away, home: home);
  }

  /// [aCut] with handwriting of red 120 kept in [store] as [key], its file
  /// moved away: it would not read.
  ({EditorSessionManager session, File away, String home}) inkAway(
    BrushFrameStore Function(EditorSessionManager session) store,
    BrushFrameKey key, {
    bool conte = false,
  }) {
    final session = aCut(conte: conte);
    final keeps = store(session);
    parkCold(keeps, {key: ink(120)});
    final (:away, :home) = movedAway(keeps, key);
    return (session: session, away: away, home: home);
  }

  Future<ExportDialogState> pumpDialog(
    WidgetTester tester,
    EditorSessionManager session,
    ExportTab tab, {
    String? conteFormat,
    VideoExportService? movie,
  }) async {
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
            videoExportService: movie ?? const VideoExportService(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(ValueKey<String>('export-tab-${tab.jsonValue}')));
    await tester.pump();
    if (conteFormat != null) {
      await pickPaperFormat(tester, 'export-conteformat', conteFormat);
    } else if (movie == null &&
        (tab == ExportTab.image || tab == ExportTab.sequence)) {
      await pickExportStill(tester, ExportStillFormat.png);
    }
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Finder way(String key) => find.byKey(ValueKey<String>('unread-cel-$key'));

  /// Starts [state]'s run, waits for the window it puts up over the cel
  /// that would not read, presses [key], and waits for the run to end.
  ///
  /// ⚠️Waited for as long as the run goes on, however slow: a conte's PSD
  /// meets its handwriting on its last page's last row, and on a machine
  /// full of other tests the pages before it took longer than the one wait
  /// (card a-conte-export-in-a-crowd-may-never-ask-of-ink-it-could-not-
  /// read, 2026-12-31). One that stands still is told, with where it stood.
  Future<void> exportAnswering(
    WidgetTester tester,
    ExportDialogState state,
    String key, {
    void Function()? before,
  }) async {
    var ended = false;
    var steps = 0;
    var step = 'none';
    state.debugOnProgress = (completed, total) {
      steps += 1;
      step = '$completed of $total';
    };
    Future<bool> asTheRunGoesOn(bool Function() ready) async {
      for (var heard = -1; heard != steps;) {
        heard = steps;
        if (await settleAsync(tester, ready)) {
          return true;
        }
      }
      return false;
    }

    await tester.runAsync(() async {
      unawaited(state.export().then((_) => ended = true));
    });
    expect(
      await asTheRunGoesOn(() => way(key).evaluate().isNotEmpty),
      isTrue,
      reason:
          'the run asks of the cel that would not read — ended: $ended, '
          'its last step: $step',
    );
    before?.call();
    await tester.tap(way(key));
    await tester.pump();
    expect(
      await asTheRunGoesOn(() => ended),
      isTrue,
      reason: 'the run went on and ended — its last step: $step',
    );
    await tester.pump();
  }

  /// The PNGs the run wrote, read, by their file's name.
  Map<String, img.Image> pngsWritten() => {
    for (final file in filesUnder(temp.path))
      if (file.path.endsWith('.png'))
        file.uri.pathSegments.last: img.decodePng(file.readAsBytesSync())!,
  };

  /// Every file the run wrote, by its path under the folder it went to.
  List<String> written() => [
    for (final file in filesUnder(temp.path))
      file.path.substring(temp.path.length + 1).replaceAll(r'\', '/'),
  ]..sort();

  /// The red of the first pixel of the one PNG the run wrote.
  int redWritten() => pngsWritten().values.single.getPixel(0, 0).r.toInt();

  /// Whether a PNG the run wrote shows the opaque red [red] anywhere.
  bool anyPageShows(int red) => pngsWritten().values.any(
    (png) => png.any(
      (pixel) =>
          pixel.r == red && pixel.g == 0 && pixel.b == 0 && pixel.a == 255,
    ),
  );

  final notice = find.byKey(const ValueKey<String>('export-left-out-notice'));

  /// The end's notice, naming [what].
  Finder theEndNames(String what) =>
      find.descendant(of: notice, matching: find.textContaining(what));

  /// The cel over, as every list names a drawing: its cut, its row, its
  /// name and the frame it stands on.
  String celOver() => 'Cut · over · 1 · 1';

  for (final (tab, wentWithout) in [
    (ExportTab.image, 'its frame of the row under alone'),
    (ExportTab.sequence, 'its frame of the row under alone'),
    (ExportTab.simpleCels, 'the screen of the row in hand, under alone'),
    (ExportTab.cels, 'the cel over, written with nothing in it'),
    (ExportTab.aeScript, 'the cel over, written with nothing in it'),
  ]) {
    testWidgets('🚨the ${tab.name} tab, a cel that would not read: the window '
        'asks, 「뺀 채로 내보내기」 writes the file without it, and the end '
        'names it', (tester) async {
      final (:session, away: _, home: _) = aCelAway();
      final state = await pumpDialog(tester, session, tab);

      await exportAnswering(tester, state, 'leave-out');

      if (tab == ExportTab.cels || tab == ExportTab.aeScript) {
        expect(
          pngsWritten()['over1.png']!.getPixel(0, 0).a,
          0,
          reason: wentWithout,
        );
      } else {
        expect(redWritten(), 40, reason: wentWithout);
      }
      expect(
        theEndNames(celOver()),
        findsOneWidget,
        reason: 'the end names the cel it went without',
      );
      await tester.untilTheExportPreviewLands();
    });
  }

  // 🗣️검증/메인PC 2026-12-17: the sequence tab as it opens films
  // (`_writeFilm`), its frames made by the run's renderer as a still's are.
  testWidgets('🚨the sequence tab\'s movie, a cel that would not read: the '
      'window asks, 「뺀 채로 내보내기」 films without it, and the end names '
      'it', (tester) async {
    final (:session, away: _, home: _) = aCelAway();
    final movie = FramesKept();
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.sequence,
      movie: movie,
    );

    await exportAnswering(tester, state, 'leave-out');

    expect(movie.frames, isNotEmpty, reason: '⛔premise: filmed');
    expect(
      movie.frames.first.rgba[0],
      40,
      reason: 'its frame of the row under alone',
    );
    expect(theEndNames(celOver()), findsOneWidget);
    await tester.untilTheExportPreviewLands();
  });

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

  // What a run went without is its own (-Q2): a preview after it draws
  // what the next run reads — the cel, once its file is back.
  testWidgets('🚨a preview after a run that went without a cel draws it, '
      'its file back', (tester) async {
    final (:session, :away, :home) = aCelAway(conte: true);
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.conte,
      conteFormat: 'png',
    );
    await exportAnswering(tester, state, 'leave-out');
    expect(anyPageShows(200), isFalse, reason: '⛔premise: went without it');
    away.renameSync(home);

    final document = tester.exportPreviewDocument!;
    Future<bool> shows(int index) async {
      final size = document.pageSize(index);
      final page = await document.renderPage(
        index,
        width: size.width.round(),
        height: size.height.round(),
      );
      final bytes = await page.toByteData(format: ui.ImageByteFormat.rawRgba);
      page.dispose();
      final rgba = bytes!.buffer.asUint8List();
      for (var at = 0; at < rgba.length; at += 4) {
        if (rgba[at] == 200 &&
            rgba[at + 1] == 0 &&
            rgba[at + 2] == 0 &&
            rgba[at + 3] == 255) {
          return true;
        }
      }
      return false;
    }

    final shown = await tester.runAsync(() async {
      for (var index = 0; index < document.pageCount; index += 1) {
        if (await shows(index)) {
          return true;
        }
      }
      return false;
    });
    expect(shown, isTrue, reason: 'the cel over, drawn on its page');
    await tester.untilTheExportPreviewLands();
  });

  // The conte's panels are cut from the frame's one picture
  // (`PanelPictures`), each written as a file writes its cels
  // (`celsAsWritten`, `CelLooks.forAFile`).
  for (final format in ['png', 'psd', 'pdf']) {
    testWidgets('🚨the conte tab\'s $format, a cel that would not read: the '
        'window asks, 「뺀 채로 내보내기」 writes the book without it, and '
        'the end names it', (tester) async {
      final (:session, away: _, home: _) = aCelAway(conte: true);
      final state = await pumpDialog(
        tester,
        session,
        ExportTab.conte,
        conteFormat: format,
      );

      await exportAnswering(tester, state, 'leave-out');

      expect(
        filesUnder(temp.path).where((file) => file.path.endsWith('.$format')),
        isNotEmpty,
        reason: 'the book is written',
      );
      if (format == 'png') {
        expect(anyPageShows(40), isTrue, reason: 'its panel, the row under');
        expect(anyPageShows(200), isFalse, reason: 'the cel over left out');
      }
      expect(theEndNames(celOver()), findsOneWidget);
      await tester.untilTheExportPreviewLands();
    });
  }

  testWidgets('🚨「다시 읽기」 once the file is back draws the cel into the '
      'conte\'s panel', (tester) async {
    final (:session, :away, :home) = aCelAway(conte: true);
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.conte,
      conteFormat: 'png',
    );

    await exportAnswering(
      tester,
      state,
      'read-again',
      before: () => away.renameSync(home),
    );

    expect(anyPageShows(200), isTrue, reason: 'the cel over, read again');
    expect(notice, findsNothing, reason: 'nothing was left out');
    await tester.untilTheExportPreviewLands();
  });

  // The PDF keeps each picture it took to the end ([ContePdfPictures]).
  testWidgets('the conte\'s PDF goes on from handwriting read again: none it '
      'took before is made anew', (tester) async {
    final session = aCut(conte: true, blocks: 2);
    final keys = [
      for (final id in [blockInk, '$blockInk-1']) conteInkRowKey(cutId, id),
    ];
    final store = session.renderCaches.sheetInkStoreFor(keys.first)!;
    parkCold(store, {for (final key in keys) key: ink(120)});
    final (:away, :home) = movedAway(store, keys.last);
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.conte,
      conteFormat: 'pdf',
    );
    await tester.untilTheExportPreviewLands();
    final before = state.debugSheetPartsMade;

    await exportAnswering(
      tester,
      state,
      'read-again',
      before: () => away.renameSync(home),
    );

    expect(
      state.debugSheetPartsMade - before,
      4,
      reason: 'a panel and a window of ink a block, each once',
    );
    expect(notice, findsNothing, reason: 'nothing was left out');
    await tester.untilTheExportPreviewLands();
  });

  // A screen skips a cel it noted it could not read till its content
  // changes (유저 2026-10-16); a file does not go without it unasked.
  testWidgets('🚨a cel a screen noted it could not read is asked of by the '
      'conte\'s pages, not left out of them unasked', (tester) async {
    final (:session, away: _, home: _) = aCelAway(conte: true);
    session.renderCaches.layerFrameImageCache.unreadable.note(
      celOf(session, over),
    );
    final state = await pumpDialog(
      tester,
      session,
      ExportTab.conte,
      conteFormat: 'png',
    );

    await exportAnswering(tester, state, 'leave-out');

    expect(theEndNames(celOver()), findsOneWidget);
    await tester.untilTheExportPreviewLands();
  });

  // A sheet's handwriting is a picture kept as a cel is, in its sheet's
  // own store (`RenderCaches.sheetInkStoreFor`).
  String handwriting() => '${AppText.strings.panelTimesheet} · Cut';

  /// The Cels tab writing the cut's timesheet beside its cels, as [format]
  /// — an XDTS with the pages' handwriting beside it, as its Viewer reads
  /// it.
  void sheetsWritten(ExportTimesheetFormat format) =>
      AppExport.settings.value = AppExportSettings(
        lastSpecs: ExportTabSpecs(
          cels: CelsExportSpec(
            kinds: {...celKindsAlone, ExportCelKind.timesheet},
            sheetFormat: format,
            sheetInk: true,
          ),
        ),
      );

  for (final (what, format, page) in [
    ('a timesheet page', ExportTimesheetFormat.sheetImage, '_TSCut.png'),
    (
      'an XDTS Viewer\'s ink page',
      ExportTimesheetFormat.xdts,
      '_TSCut_xdts/1.png',
    ),
  ]) {
    testWidgets('🚨the handwriting of $what that would not read: the window '
        'asks, 「뺀 채로 내보내기」 writes the page without it, and the end '
        'names it', (tester) async {
      sheetsWritten(format);
      final (:session, away: _, home: _) = inkAway(
        (session) => session.renderCaches.timesheetInkStore,
        timesheetInkPageKey(cutId, 0),
      );
      final state = await pumpDialog(tester, session, ExportTab.cels);

      await exportAnswering(tester, state, 'leave-out');

      expect(written(), contains(page), reason: 'the page is written');
      expect(anyPageShows(120), isFalse, reason: 'its handwriting left out');
      expect(theEndNames(handwriting()), findsOneWidget);
      await tester.untilTheExportPreviewLands();
    });
  }

  testWidgets('🚨「다시 읽기」 once the file is back reads a sheet\'s '
      'handwriting again from its sheet\'s store', (tester) async {
    sheetsWritten(ExportTimesheetFormat.sheetImage);
    final (:session, :away, :home) = inkAway(
      (session) => session.renderCaches.timesheetInkStore,
      timesheetInkPageKey(cutId, 0),
    );
    final state = await pumpDialog(tester, session, ExportTab.cels);

    await exportAnswering(
      tester,
      state,
      'read-again',
      before: () => away.renameSync(home),
    );

    expect(anyPageShows(120), isTrue, reason: 'its handwriting, read again');
    expect(
      session.renderCaches.timesheetInkStore.readsAgainOf(
        timesheetInkPageKey(cutId, 0),
      ),
      1,
      reason: 'read again by the store that keeps it — what a note of a '
          'read that failed is held till (`CelContentNotes`)',
    );
    expect(notice, findsNothing, reason: 'nothing was left out');
    await tester.untilTheExportPreviewLands();
  });

  for (final format in ['png', 'psd', 'pdf']) {
    testWidgets('🚨a conte block\'s handwriting that would not read, its '
        '$format: the window asks, 「뺀 채로 내보내기」 writes the book without '
        'it, and the end names it', (tester) async {
      final (:session, away: _, home: _) = inkAway(
        (session) => session.renderCaches.conteInkRowStore,
        conteInkRowKey(cutId, blockInk),
        conte: true,
      );
      final state = await pumpDialog(
        tester,
        session,
        ExportTab.conte,
        conteFormat: format,
      );

      await exportAnswering(tester, state, 'leave-out');

      expect(
        filesUnder(temp.path).where((file) => file.path.endsWith('.$format')),
        isNotEmpty,
        reason: 'the book is written',
      );
      if (format == 'png') {
        expect(
          written(),
          containsAll([
            for (var page = 1; page <= 3; page += 1) 'Project_p$page.png',
          ]),
          reason: 'every page, the one its handwriting is on too',
        );
      }
      expect(anyPageShows(120), isFalse, reason: 'its handwriting left out');
      expect(
        theEndNames('${AppText.strings.panelConte} · Cut · 1'),
        findsOneWidget,
      );
      await tester.untilTheExportPreviewLands();
    });
  }
}
