import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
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
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/export/export_preview_document.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/settle_async.dart';

/// 🐛the-export-preview-spins-on-a-lost-movie (검증/서피스 2026-12-22): the
/// export window's preview of a frame whose picture would not read said it
/// was loading, for good, while the canvas said why. It says so on the
/// canvas's own pill, in the wait's place; and the picture comes back where
/// it stands once it can be had.
void main() {
  const tileSide = defaultCelTileSize;
  const canvasSize = CanvasSize(width: tileSide, height: tileSide);
  const cutId = CutId('cut');
  const row = LayerId('row');
  const drawing = FrameId('f1');

  final loading = find.byKey(const ValueKey<String>('export-preview-loading'));
  final pill = find.byKey(const ValueKey<String>('unread-cels-pill'));
  final pillWords = find.byKey(
    const ValueKey<String>('unread-cels-pill-words'),
  );
  final said = AppText.strings.unreadCelsOnTheCanvasTemplate.replaceAll(
    '{count}',
    '1',
  );

  late EditorSessionManager s;
  late BrushFrameKey cel;

  setUp(() {
    s = EditorSessionManager(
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
                duration: 2,
                canvasSize: canvasSize,
                layers: [
                  Layer(
                    id: row,
                    name: 'A',
                    frames: [Frame(id: drawing, duration: 1)],
                    timeline: const {
                      0: TimelineExposure.drawing(drawing, length: 2),
                    },
                  ),
                  createCameraLayer(cutId: cutId),
                ],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    cel = s.brushFrameKeyForCut(
      s.requireActiveCut,
      row,
      const PictureId.first(drawing),
    );
  });
  tearDown(() => s.dispose());

  /// The cel of one red tile, kept in [keptIn] and nowhere else: the file.
  File keep(CelKeptIn keptIn) {
    final pixels = Uint8List(tileSide * tileSide * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = 200;
      pixels[i + 3] = 255;
    }
    final store = s.renderCaches.brushFrameStore;
    final cels = {
      cel: BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSide,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(size: tileSide, pixels: pixels),
        },
      ),
    };
    if (keptIn == CelKeptIn.projectFile) {
      return File(keepInAFile(store, cels)[cel]!.filePath);
    }
    parkCold(store, cels);
    return File(store.bakedSnapshotForSave().cold[cel]!.filePath);
  }

  /// The panel over [shown], standing on [page].
  Future<void> pump(
    WidgetTester tester,
    ExportPreviewDocument shown, {
    int page = 0,
    Size size = const Size(600, 420),
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: ExportPreviewPanel(
                session: s,
                shape: ExportPreviewShape.runs,
                document: shown,
                page: page,
                onPage: (_) {},
                nothingToShow: 'Nothing to write',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The cut's frames as the window's own renderer makes them.
  ExportPreviewDocument film() {
    final renderer = ExportFrameRenderer(session: s);
    addTearDown(renderer.dispose);
    return ExportPreviewDocument(
      subject: 'film',
      look: 'plain',
      pageCount: 2,
      framesPerSecond: 24,
      sizeOf: (_) => canvasSize,
      renderAt: (page, size) => renderer.renderComposite(
        ExportFrameTask(cut: s.requireActiveCut, frameIndex: page),
        ExportSizeMode.canvas,
        outputSize: size,
      ),
    );
  }

  for (final (keptIn, why) in [
    (CelKeptIn.projectFile, (AppStrings t) => t.unreadCelFileGone),
    (CelKeptIn.runsRoom, (AppStrings t) => t.unreadCelRoomGone),
  ]) {
    testWidgets('🚨a picture kept in the ${keptIn.name} that would not read is '
        'said on the canvas\'s pill, with no wait beside it — its name and '
        'why under a press — and comes back where it stands once it reads', (
      tester,
    ) async {
      final file = (await tester.runAsync(() async => keep(keptIn)))!;
      final away = file.renameSync('${file.path}.away');
      addTearDown(() {
        if (away.existsSync()) {
          away.renameSync(file.path);
        }
      });
      await pump(tester, film());
      await tester.settleExportPreview();
      expect(tester.exportPreviewImage, isNull, reason: '⛔premise');
      expect(loading, findsNothing, reason: 'nothing is on its way');
      expect(tester.widget<Text>(pillWords).data, said);

      await tester.tap(pillWords);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Cut · A · ${unnamedDrawingMark.glyph} · 1'),
        findsOneWidget,
      );
      expect(find.textContaining(why(AppText.strings)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('unread-cel-close')));
      await tester.pumpAndSettle();
      expect(pill, findsOneWidget, reason: 'it stands while it is so');

      away.renameSync(file.path);
      expect(
        await tester.runAsync(() => s.unreadPictures.readAgain(cel)),
        isTrue,
      );
      await tester.pump();
      expect(pill, findsNothing);
      expect(loading, findsOneWidget, reason: 'asked for again, untouched');
      await tester.settleExportPreview();
      expect(tester.exportPreviewImage, isNotNull);
      expect(pill, findsNothing);
      expect(loading, findsNothing);
      await tester.untilTheExportPreviewLands();
    });
  }

  testWidgets('🚨a movie\'s picture that cannot be had is said too, and asked '
      'for again once its movie is — not at a word that leaves it as it was', (
    tester,
  ) async {
    final store = s.renderCaches.brushFrameStore;
    store.refuseMovieCel(cel, CelReadMiss.gone);
    final other = BrushFrameKey(
      projectId: cel.projectId,
      trackId: cel.trackId,
      cutId: cel.cutId,
      layerId: const LayerId('other'),
      pictureId: cel.pictureId,
    );
    var asks = 0;
    await pump(
      tester,
      ExportPreviewDocument(
        subject: 'film',
        look: 'plain',
        pageCount: 1,
        framesPerSecond: 24,
        sizeOf: (_) => canvasSize,
        renderAt: (page, size) async {
          asks += 1;
          if (store.cannotBeHadNow(cel)) {
            throw store.unreadNow(cel);
          }
          return null;
        },
      ),
    );
    await tester.pump();
    expect(loading, findsNothing);
    expect(tester.widget<Text>(pillWords).data, said);
    expect(asks, 1);

    store.refuseMovieCel(other, CelReadMiss.gone);
    await tester.pump();
    await tester.pump();
    expect(asks, 1, reason: 'another cel\'s news is none of it');
    expect(pill, findsOneWidget);

    store.forgetMovieCel(cel);
    await tester.pump();
    expect(asks, 2);
    await tester.settleExportPreview();
    expect(tester.exportPreviewImage, isNotNull);
    expect(pill, findsNothing);
  });

  group('one page of several', () {
    ExportPreviewDocument book(
      Future<ui.Image?> Function(int page) draw, {
      Object look = 'plain',
    }) => ExportPreviewDocument(
      subject: 'book',
      look: look,
      pageCount: 3,
      framesPerSecond: 24,
      sizeOf: (_) => canvasSize,
      renderAt: (page, _) => draw(page),
    );

    CelUnreadableNow miss() => CelUnreadableNow(
      cel,
      why: CelReadMiss.busy,
      keptIn: CelKeptIn.projectFile,
    );

    testWidgets('it is said on the page it stopped alone, and turned back to, '
        'that page is asked for again', (tester) async {
      var stopped = true;
      final shown = book(
        (page) async => page == 0 && stopped ? throw miss() : null,
      );
      await pump(tester, shown);
      await tester.settleExportPreview();
      expect(pill, findsOneWidget);

      // ⚠️Waited for, not settled ([ExportPreviewPanelState.debugSettle]
      // turns every ask away, and the refusals with them).
      await pump(tester, shown, page: 1);
      expect(
        await settleAsync(tester, () => tester.exportPreviewImage != null),
        isTrue,
      );
      expect(pill, findsNothing, reason: 'the next page is its own');
      await tester.untilTheExportPreviewLands();

      stopped = false;
      await pump(tester, shown);
      expect(
        await settleAsync(tester, () => tester.exportPreviewImage != null),
        isTrue,
        reason: 'turning a page is asking again',
      );
      expect(pill, findsNothing);
      await tester.untilTheExportPreviewLands();
    });

    testWidgets('🚨a page the graphics device refused is said on the canvas\'s '
        'own warning, and asked for again there — one it has gone from is '
        'not', (tester) async {
      final refused = find.byKey(const ValueKey<String>('refused-frame-pill'));
      GpuRefused? stopped = GpuRefused(
        'step 0 runs on 9 tiles; a page holds 8',
      );
      final shown = book(
        (page) async => switch (stopped) {
          final why? when page == 0 => throw why,
          _ => null,
        },
      );
      await pump(tester, shown);
      expect(
        await settleAsync(tester, () => refused.evaluate().isNotEmpty),
        isTrue,
      );
      expect(loading, findsNothing, reason: 'it is on no way');
      expect(pill, findsNothing);

      stopped = null;
      await tester.tap(
        find.byKey(const ValueKey<String>('refused-frame-pill-words')),
      );
      await tester.pumpAndSettle();
      expect(find.text(AppText.strings.gpuTooLargeNotice), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('refused-frame-draw-again')),
      );
      expect(
        await settleAsync(tester, () => tester.exportPreviewImage != null),
        isTrue,
        reason: 'asked for again',
      );
      expect(refused, findsNothing);
      await tester.untilTheExportPreviewLands();

      final gone = book(
        (page) async => throw GpuRefused('the graphics device is gone'),
        look: 'asked of one that is gone',
      );
      await pump(tester, gone);
      await tester.settleExportPreview();
      expect(tester.exportPreviewImage, isNull, reason: '⛔premise: it asked');
      expect(refused, findsNothing, reason: 'another is opened for that');
    });

    testWidgets('a page that is up says nothing of a finer one the graphics '
        'device refused', (tester) async {
      final small = await tester.runAsync(
        () => createTestImage(width: 8, height: 8, cache: false),
      );
      var asks = 0;
      final shown = book((page) async {
        if (page != 0) {
          return null;
        }
        asks += 1;
        return asks == 1
            ? small
            : throw GpuRefused('step 0 runs on 9 tiles; a page holds 8');
      });
      await pump(tester, shown, size: const Size(320, 160));
      expect(
        await settleAsync(tester, () => tester.exportPreviewImage != null),
        isTrue,
      );
      await pump(tester, shown);
      expect(await settleAsync(tester, () => asks > 1), isTrue);
      await tester.untilTheExportPreviewLands();
      await tester.pump();
      expect(tester.exportPreviewImage, isNotNull);
      expect(
        find.byKey(const ValueKey<String>('refused-frame-pill')),
        findsNothing,
      );
    });

    testWidgets('🚨a page read ahead that would not read says nothing of the '
        'page stood on, still on its way', (tester) async {
      final out = <int, Completer<ui.Image?>>{};
      final shown = book(
        (page) => (out[page] = Completer<ui.Image?>()).future,
      );
      await pump(tester, shown);
      out[0]!.complete(null);
      expect(
        await settleAsync(tester, () => out.containsKey(1)),
        isTrue,
        reason: '⛔premise: the next page is read ahead',
      );
      await pump(tester, shown, page: 2);
      out[1]!.completeError(miss());
      await tester.pump();
      await tester.pump();
      expect(loading, findsOneWidget, reason: '⛔premise: it is on its way');
      expect(pill, findsNothing);
    });

    testWidgets('🚨the answer of a file no longer shown says nothing of the '
        'one that is', (tester) async {
      final stale = Completer<ui.Image?>();
      final next = Completer<ui.Image?>();
      await pump(tester, book((_) => stale.future));
      await pump(tester, book((_) => next.future, look: 'another'));
      stale.completeError(miss());
      await tester.pump();
      await tester.pump();
      expect(pill, findsNothing);
      expect(loading, findsOneWidget);
    });
  });
}
