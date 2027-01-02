import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/conte/conte_ink_windows.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show appGpuExportKernels;
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/services/pdf/pdf_pressed_image.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/conte_pdf_pictures.dart';
import 'package:anicel/src/ui/export/conte_pdf_writer.dart';
import 'package:anicel/src/ui/export/export_conte_render.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfPicture;
import 'package:anicel/src/ui/sheet_painting.dart' show pictureOutline;
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_sheets_ink.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/checker_sampling.dart';
import '../../helpers/conte_book.dart';
import '../../helpers/draw_on_current_frame.dart' show inkCel;
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/pdf_content.dart';
import '../../helpers/sheet_image_runs.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// The Conte export tab (work-order step 6): the picture conte as one
/// VECTOR PDF (embedded OFL fonts, per-run JP/KR fallback) or as page
/// images — driven end-to-end through the dialog.
void main() {
  late Directory temp;

  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-export-conte');
  });

  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    deleteTempQuietly(temp);
  });

  // The project's name — what the conte's files are called while nobody
  // names them (F-404).
  const sheet = 'Conte Export';

  Layer storyboardLayer(String cutId, Map<int, int> divisions) => Layer(
    id: LayerId('$cutId-sb'),
    name: 'SB',
    kind: LayerKind.storyboard,
    frames: [
      for (final start in divisions.keys)
        Frame(id: FrameId('$cutId-$start'), duration: 1),
    ],
    timeline: {
      for (final entry in divisions.entries)
        entry.key: TimelineExposure.drawing(
          FrameId('$cutId-${entry.key}'),
          length: entry.value,
          // Written on: the printers print only a block's own handwriting.
          memo: ExposureMemo(inkId: 'ink-$cutId-${entry.key}'),
        ),
    },
  );

  /// Two cuts with storyboard rows; the SE row carries mixed-script
  /// dialogue (Japanese speaker brackets + Hangul) so the PDF's per-run
  /// font fallback is exercised for real.
  Project project({CutCamera? camera40}) => Project(
    id: const ProjectId('conte-export'),
    name: sheet,
    cameraSize: const CanvasSize(width: 32, height: 18),
    createdAt: DateTime.utc(2026, 7, 29),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          Cut(
            id: const CutId('39'),
            name: '39',
            duration: 10,
            canvasSize: const CanvasSize(width: 64, height: 36),
            layers: [storyboardLayer('39', {0: 5, 5: 5})],
          ),
          Cut(
            id: const CutId('40'),
            name: '40',
            duration: 12,
            canvasSize: const CanvasSize(width: 64, height: 36),
            camera: camera40 ?? CutCamera.empty(),
            layers: [storyboardLayer('40', {0: 12})],
          ),
        ],
        seLayers: [
          Layer(
            id: const LayerId('se-1'),
            name: 'S1',
            kind: LayerKind.se,
            frames: [
              Frame(
                id: const FrameId('line-1'),
                duration: 3,
                name: 'いくぞ 가자',
                seName: 'ハヤト',
              ),
            ],
            timeline: const {
              2: TimelineExposure.drawing(FrameId('line-1'), length: 3),
            },
          ),
        ],
      ),
    ],
  );

  bool isPdf(Uint8List bytes) =>
      bytes.length > 4 &&
      bytes[0] == 0x25 && // %
      bytes[1] == 0x50 && // P
      bytes[2] == 0x44 && // D
      bytes[3] == 0x46; // F

  testWidgets('writeContePdf produces a real multi-script PDF from the '
      'panel\'s own layout', (tester) async {
    final bytes = await tester.runAsync(() async {
      final source = buildConteSheetSource(project());
      final pages = layoutConteSheet(
        source,
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      );
      expect(pages, isNotEmpty);
      final fonts = await ContePdfFonts.load();
      return writeContePdf(
        source: source,
        pages: pages,
        fonts: fonts,
        words: conteWordsIn(AppLanguage.ja),
      );
    });

    expect(bytes, isNotNull);
    expect(isPdf(bytes!), isTrue, reason: 'starts with %PDF');
    // The embedded fonts SUBSET: only the used glyphs ship, so the file
    // stays kilobytes despite the app's multi-megabyte faces.
    expect(bytes.length, greaterThan(2000));
    expect(
      bytes.length,
      lessThan(1 << 20),
      reason: 'whole, one weight of the app\'s face is 4.6MB',
    );
  });

  Future<ui.Image> solidInk(int width, int height) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFFFF0000),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  Future<(int, int, int)> pixelAt(ui.Image image, int x, int y) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final offset = (y * image.width + x) * 4;
    return (
      data!.getUint8(offset),
      data.getUint8(offset + 1),
      data.getUint8(offset + 2),
    );
  }

  testWidgets('R5: cell ink draws on the page render inside its ROW BAND '
      'and is clipped to it — the PNG export inherits it from the same '
      'painter', (tester) async {
    await tester.runAsync(() async {
      final source = buildConteSheetSource(project());
      final pages = layoutConteSheet(
        source,
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      );
      final page = pages.first;
      final metrics = page.metrics;
      final cell = page.cells.first;
      final band = cell.rowBandRect(metrics);
      final rowKey = conteInkRowKey(
        CutId(cell.cutId),
        cell.source.inkId!,
      );
      // The body's size of it: its band shows the top.
      final written = inkedSurface(
        CanvasSize(
          width: (metrics.bodyWidth * metrics.paperScale).ceil(),
          height: (metrics.bodyHeight * metrics.paperScale).ceil(),
        ),
        const [255, 0, 0, 255],
      );
      final ink = (await inkPaperOf(
        conteInkMarks(page, metrics),
        (window) => window.key == rowKey ? written : null,
      ).picture())!;
      try {
        final rendered = await renderContePageImage(
          page: page,
          source: source,
          words: conteWordsIn(AppLanguage.ja),
          inkLaid: ink,
        );
        try {
          // At 1x the page is its paper's pixels (F-294): a point of the
          // page is `paperScale` of them.
          expect((rendered.width, rendered.height), (2480, 3508));
          final scale = metrics.paperScale;
          final inside = await pixelAt(
            rendered,
            (band.center.dx * scale).round(),
            (band.center.dy * scale).round(),
          );
          expect(inside.$1, greaterThan(200), reason: 'band center is inked');
          expect(inside.$2, lessThan(60));
          final above = await pixelAt(
            rendered,
            (band.center.dx * scale).round(),
            ((metrics.topBandTop + 4) * scale).round(),
          );
          expect(
            above,
            (255, 255, 255),
            reason: 'the header stays paper',
          );
          final under = await pixelAt(
            rendered,
            (band.center.dx * scale).round(),
            ((metrics.rowTop(1) + metrics.rowHeight / 2) * scale).round(),
          );
          expect(
            under,
            (255, 255, 255),
            reason: 'the row under it stays paper — the band clips its ink',
          );
        } finally {
          rendered.dispose();
        }
      } finally {
        ink.picture.dispose();
      }
    });
  });

  testWidgets('a photo on a cell\'s ink prints from its file, sampled for '
      'the pixels the page is rendered at — the screen\'s law (I-97)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final source = buildConteSheetSource(project());
      final page = layoutConteSheet(
        source,
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      ).first;
      final metrics = page.metrics;
      final cell = page.cells.first;
      final key = conteInkRowKey(CutId(cell.cutId), cell.source.inkId!);
      final placement = conteInkMarks(
        page,
        metrics,
      ).firstWhere((ink) => ink.key == key).placement;
      final slot = contePictureSlot(cell, metrics);
      // On the band, beside the cell's picture.
      final beside = placement.pixelOf(Offset(slot.right + 30, slot.center.dy));
      final file = await checkerImage(16);
      addTearDown(file.dispose);

      /// The reds about the photo, the page rendered at [size] of its
      /// paper's pixels — a pixel of its ink one of them at 1x — and a
      /// pixel of the file [perPixel] of them.
      Future<List<int>> printed({
        required double size,
        required double perPixel,
        List<({String path, int? width})>? asks,
      }) async {
        final photo = photoOf(
          1,
          center: CanvasPoint(x: beside.dx, y: beside.dy),
          size: const CanvasSize(width: 16, height: 16),
          scale: perPixel / size,
        );
        final images = sheetImageRunOf({
          photo.reference.assetPath: file,
        }, asks: asks);
        addTearDown(images.dispose);
        final rendered = await renderContePageImage(
          page: page,
          source: source,
          words: conteWordsIn(AppLanguage.ja),
          images: images,
          inkPhotosFor: (asked) => [if (asked == key) photo],
          outputSize: CanvasSize(
            width: (2480 * size).round(),
            height: (3508 * size).round(),
          ),
        );
        try {
          final shown = placement.paperOf(beside) * metrics.paperScale * size;
          return await redsAround(
            rendered,
            shown.dx.round(),
            shown.dy.round(),
          );
        } finally {
          rendered.dispose();
        }
      }

      // Either side of the display law's line, one: a scale handed in a
      // quarter wrong crosses it.
      final full = await printed(size: 1, perPixel: 1.25);
      expect(full, containsAll([0, 255]), reason: 'LIVENESS: the file');
      expect(
        full.every(isPure),
        isTrue,
        reason: 'a pixel of the file over one of the page\'s: hard-edged',
      );
      expect(
        (await printed(size: 0.5, perPixel: 0.75)).any(isGrey),
        isTrue,
        reason: 'under one: smoothed',
      );
      // And READ for those pixels: a file drawn at a fifth of its own is
      // asked for at the ladder's quarter of its width — the width the
      // screen asks at the same size — never whole.
      final asks = <({String path, int? width})>[];
      await printed(size: 1, perPixel: 0.2, asks: asks);
      expect(asks, [(path: photoOf(1).reference.assetPath, width: 4)]);
    });
  });

  testWidgets('a page image is paper from its first row to its last — the '
      'page is A4 in points and the image A4 in pixels, a hair apart in '
      'shape, and the page lies centred in it (F-294)', (tester) async {
    await tester.runAsync(() async {
      final source = buildConteSheetSource(project());
      final page = layoutConteSheet(
        source,
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      ).first;
      final rendered = await renderContePageImage(
        page: page,
        source: source,
        words: conteWordsIn(AppLanguage.ja),
      );
      try {
        expect((rendered.width, rendered.height), (2480, 3508));
        // The page at the paper's pixels a point takes is short of the
        // image's height.
        expect(
          page.metrics.pageHeight * page.metrics.paperScale,
          lessThan(3507.5),
          reason: 'fixture: laid from the corner, the last row is no paper',
        );
        for (final y in [0, 3507]) {
          for (final x in [0, 1240, 2479]) {
            expect(
              await pixelAt(rendered, x, y),
              (255, 255, 255),
              reason: 'paper at ($x, $y)',
            );
          }
        }
      } finally {
        rendered.dispose();
      }
    });
  });

  testWidgets('R5: the PDF embeds the cell ink raster (the file grows by '
      'an image object and stays a PDF)', (tester) async {
    final (without, withInk) = (await tester.runAsync(() async {
      final source = buildConteSheetSource(project());
      final pages = layoutConteSheet(
        source,
        metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
      );
      final band = pages.first.cells.first.rowBandRect(pages.first.metrics);
      final ink = await solidInk(
        (band.width * 4).ceil(),
        (band.height * 4).ceil(),
      );
      try {
        final fonts = await ContePdfFonts.load();
        final plain = await writeContePdf(
          source: source,
          words: conteWordsIn(AppLanguage.ja),
          pages: pages,
          fonts: fonts,
        );
        final inked = await writeContePdf(
          source: source,
          words: conteWordsIn(AppLanguage.ja),
          pages: pages,
          fonts: fonts,
          inkPictures: {
            0: (
              picture: PressedPicture.ofStraight(
                (await ink.toByteData(
                  format: ui.ImageByteFormat.rawStraightRgba,
                ))!.buffer.asUint8List(),
                ink.width,
                ink.height,
              ),
              onPaper: band,
            ),
          },
        );
        return (plain, inked);
      } finally {
        ink.dispose();
      }
    }))!;

    expect(isPdf(withInk), isTrue);
    expect(
      withInk.length,
      greaterThan(without.length),
      reason: 'the ink raster embeds as an image object',
    );
  });

  // Card conte-pdf-panels-read-back-twice: a cell made on the engine was
  // read back as a picture and read again from it, and carried an alpha
  // mask whatever it showed.
  testWidgets('🎯a cell made on the engine is read once as the PDF keeps '
      'it: three bytes a pixel and no alpha mask where it is opaque, '
      'straight with its mask where it lets the page through', (
    tester,
  ) async {
    final (opaque, seeThrough, plain, masked) = (await tester.runAsync(
      () async {
        final source = buildConteSheetSource(project());
        final pages = layoutConteSheet(
          source,
          metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
        );
        final page = pages.first;
        final key = contePictureOf(page.cells.first, page.metrics).key;
        Future<PressedPicture> cellOf(ui.Color colour) async {
          final recorder = ui.PictureRecorder();
          ui.Canvas(recorder).drawRect(
            const ui.Rect.fromLTWH(0, 0, 2, 2),
            ui.Paint()..color = colour,
          );
          final drawn = recorder.endRecording();
          final image = await drawn.toImage(2, 2);
          drawn.dispose();
          final frame = await frameOfPicture(appGpuExportKernels.kept, image);
          image.dispose();
          try {
            final pictures = ContePdfPictures();
            await pictures.takeCell(key, frame);
            await pictures.allIn();
            return pictures.cells[key]!;
          } finally {
            frame.free();
          }
        }

        final opaque = await cellOf(const ui.Color(0xFF336699));
        final seeThrough = await cellOf(const ui.Color(0x80FF0000));
        final fonts = await ContePdfFonts.load();
        Future<Uint8List> pdfOf(PressedPicture cell) => writeContePdf(
          source: source,
          words: conteWordsIn(AppLanguage.ja),
          pages: pages,
          fonts: fonts,
          pictures: {key: cell},
        );
        return (
          pressedPixels(opaque),
          pressedPixels(seeThrough),
          await pdfOf(opaque),
          await pdfOf(seeThrough),
        );
      },
    ))!;

    expect(opaque.alpha, isNull);
    expect(opaque.colour, [
      for (var pixel = 0; pixel < 4; pixel += 1) ...[0x33, 0x66, 0x99],
    ]);
    expect(seeThrough.alpha, [128, 128, 128, 128]);
    expect(seeThrough.colour, [
      for (var pixel = 0; pixel < 4; pixel += 1) ...[255, 0, 0],
    ]);
    expect(
      pdfMaskedImageCount(masked),
      1,
      reason: 'LIVENESS: a mask is counted',
    );
    expect(pdfMaskedImageCount(plain), 0);
  });

  testWidgets('the dialog\'s Conte tab exports the project\'s PDF into the '
      'chosen location', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));

    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();

    await tester.runAsync(state.export);
    await tester.pump();

    final pdf = File('${temp.path}${Platform.pathSeparator}$sheet.pdf');
    expect(pdf.existsSync(), isTrue);
    expect(isPdf(pdf.readAsBytesSync()), isTrue);
    final status = tester.widget<Text>(
      find.byKey(const ValueKey<String>('export-status')),
    );
    expect(status.data, contains('$sheet.pdf'));
  });

  testWidgets('🎯a stopped export makes no more pictures and writes no file, '
      'and the preview draws its pictures as before', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    final ink = conteInkRowKey(const CutId('39'), 'ink-39-0');
    parkCold(session.renderCaches.sheetInkStoreFor(ink)!, {
      ink: aCelFilled(
        const CanvasSize(width: 64, height: 64),
        const [20, 30, 40, 255],
      ),
    });
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await tester.untilTheExportPreviewLands();

    /// The parts a render makes: cells' pictures, windows of ink.
    Future<int> partsOf(Future<void> Function() render) async {
      final before = state.debugSheetPartsMade;
      await render();
      return state.debugSheetPartsMade - before;
    }

    Future<void> export() async {
      await tester.runAsync(state.export);
      await tester.pump();
    }

    /// The preview turned from the book's cover, which prints no part: it
    /// makes the pages after it.
    Future<void> turn() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('export-preview-next-page-button')),
      );
      await tester.pump();
      await tester.untilTheExportPreviewLands();
    }

    const all = 4; // three cells and a window of ink

    state.debugOnProgress = (done, _) {
      if (done == 0) {
        state.cancelExport();
      }
    };
    expect(await partsOf(export), 0);
    expect(temp.listSync(), isEmpty);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('export-status')))
          .data,
      AppText.strings.exCancelled,
    );

    state.debugOnProgress = null;
    expect(await partsOf(turn), all);
    expect(await partsOf(export), all, reason: 'LIVENESS: what a run makes');
    expect(temp.listSync(), hasLength(1));

    // A page that is a file of its own, begun, is written whole.
    await pickPaperFormat(tester, 'export-conteformat', 'png');
    await tester.untilTheExportPreviewLands();
    List<File> written() => [...temp.listSync().whereType<File>()]
        .where((file) => file.path.endsWith('.png'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    await export();
    final whole = [for (final file in written()) file.readAsBytesSync()];
    expect(whole, hasLength(3), reason: 'LIVENESS: a page a file');
    for (final file in written()) {
      file.deleteSync();
    }
    final parts = state.debugSheetPartsMade;
    await tester.runAsync(() async {
      final stop = Timer.periodic(Duration.zero, (_) {
        if (state.debugSheetPartsMade > parts) {
          state.cancelExport();
        }
      });
      await state.export();
      stop.cancel();
    });
    await tester.pump();
    final kept = [for (final file in written()) file.readAsBytesSync()];
    expect(kept, whole, reason: 'stopped as it drew its last page, the cells\'');
  });

  testWidgets('🗣️the PDF carries every cell\'s picture at the camera frame\'s '
      'own size (유저 2026-09-25: 「내보내기는 원본」 · 「내보낼땐 용지가 '
      '실제크기가 꽤 크니까 그에 맞춰서 해상도 높기만하면됨」)', (tester) async {
    // The fixture's camera is 32×18; the run used to ask every picture at
    // 640 wide whatever the camera was.
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();

    await tester.runAsync(state.export);
    await tester.pump();

    final pdf = File(
      '${temp.path}${Platform.pathSeparator}$sheet.pdf',
    ).readAsBytesSync();
    final sizes = pdfImageSizes(pdf);
    expect(sizes, isNotEmpty, reason: 'fixture: the cells print pictures');
    expect(sizes.toSet(), {(32, 18)});
    expect(
      pdfMaskedImageCount(pdf),
      0,
      reason: 'each cell on its ground, opaque (ContePdfPictures.takeCell)',
    );
  });

  testWidgets('a cell whose camera moves carries the canvas it sweeps, as '
      'sharp on the paper as every window (유저 2026-09-29: 「일단 카메라 '
      '팬대로 해당 코마에서 보여주고」)', (tester) async {
    // Cut 40's camera pans half a screen right across its one cell: a
    // screen and a half wide, laid on the page at a screen a window, so its
    // picture is a window and a half wide.
    //
    // ↩️It panned a whole screen until F-310 (유저 2026-10-06: 「초수칸말고
    // se칸까지만 최대치로 잡도록」). Two screens wide reached into the time
    // column at a screen a window; the picture stops where that column
    // begins now, so that sweep is laid smaller and its raster with it —
    // which is the layout's pin, not this one's.
    final session = EditorSessionManager(
      initialProject: project(
        camera40: CutCamera(
          keyframes: {
            0: CameraPose(center: CanvasPoint(x: 16, y: 9)),
            6: CameraPose(center: CanvasPoint(x: 32, y: 9)),
          },
        ),
      ).copyWith(
        timesheetInfo: TimesheetInfo.empty.copyWith(
          conteCameraRoom: ConteCameraRoom.grows,
        ),
      ),
    );
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();

    await tester.runAsync(state.export);
    await tester.pump();

    final sizes = pdfImageSizes(
      File('${temp.path}${Platform.pathSeparator}$sheet.pdf').readAsBytesSync(),
    );
    expect(
      sizes.toSet(),
      {(32, 18), (48, 18)},
      reason: 'the still cells\' camera frames, and the swept 48×18 canvas',
    );
  });

  testWidgets('the page-image format writes one PNG per page of the book '
      'through the shared stream', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));

    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');

    await tester.runAsync(state.export);
    await tester.pump();

    final files = temp
        .listSync()
        .whereType<File>()
        .map((file) => file.path.split(Platform.pathSeparator).last)
        .toList();
    expect(
      files,
      containsAll(['${sheet}_p1.png', '${sheet}_p2.png', '${sheet}_p3.png']),
      reason: 'the whole book: the cover, its blank back, then the body',
    );
    expect(
      state.debugContePictureSize,
      const CanvasSize(width: 32, height: 18),
      reason:
          '🗣️the pages print every picture at the camera frame\'s own '
          'size (유저 2026-09-25 「내보내기는 원본」) — ↩️320px a scale step',
    );
  });

  // 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  // 「내보내기는 솔로를 안 본다 (전부)」).
  testWidgets('🚨two panels that traded places are written where they stand '
      'now, as a work opened so writes them — whatever was written before '
      '(card a-moved-panels-picture-stays-behind-on-the-conte-paper)', (
    tester,
  ) async {
    const row = LayerId('39-sb');
    const panels = [FrameId('39-0'), FrameId('39-5')];
    EditorSessionManager inked(Project film) {
      final session = EditorSessionManager(initialProject: film);
      addTearDown(session.dispose);
      final cut = session.cutById(const CutId('39'))!;
      for (final (index, panel) in panels.indexed) {
        inkCel(
          session,
          session.brushFrameKeyForCut(cut, row, PictureId.first(panel)),
          canvasSize: cut.canvasSize,
          at: CanvasPoint(x: 26 + 12.0 * index, y: 18),
          size: 4 + 6.0 * index,
        );
      }
      return session;
    }

    Layer traded(Layer layer) => layer.copyWith(
      timeline: {
        0: layer.timeline[5]!,
        5: layer.timeline[0]!,
      },
    );

    await tester.binding.setSurfaceSize(const Size(1120, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);

    /// The window open on [session], and what it writes: the page images,
    /// and what the PDF draws.
    Future<Future<(List<List<int>>, List<String>)> Function()> windowOn(
      EditorSessionManager session,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExportDialog(
              key: ObjectKey(session),
              session: session,
              exportDirectoryPicker: () async => temp.path,
              formatAvailability: ExportFormatAvailability.permissive(),
            ),
          ),
        ),
      );
      await tester.pump();
      final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
      await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
      await tester.pump();
      return () async {
        for (final format in ['png', 'pdf']) {
          await pickPaperFormat(tester, 'export-conteformat', format);
          await tester.pump();
          await tester.runAsync(state.export);
          await tester.pump();
        }
        final files = [...temp.listSync().whereType<File>()]
          ..sort((a, b) => a.path.compareTo(b.path));
        final written = (
          [
            for (final file in files)
              if (file.path.endsWith('.png')) file.readAsBytesSync(),
          ],
          [
            for (final file in files)
              if (file.path.endsWith('.pdf'))
                ...pdfStreams(file.readAsBytesSync()),
          ],
        );
        for (final file in files) {
          file.deleteSync();
        }
        return written;
      };
    }

    final session = inked(project());
    final write = await windowOn(session);
    final before = await write();
    expect(before.$1, isNotEmpty, reason: '⛔premise');
    expect(before.$2, isNotEmpty, reason: '⛔premise');

    session.repository.updateLayer(
      layerId: row,
      update: traded,
    );
    session.notifyChanged();
    await tester.pump();
    final after = await write();

    final film = session.repository.requireProject();
    final afresh = await (await windowOn(inked(film)))();
    expect(after.$1, afresh.$1);
    expect(after.$2, afresh.$2);
    expect(after.$1, isNot(before.$1), reason: '⛔premise: they differ');
    expect(after.$2, isNot(before.$2), reason: '⛔premise: they differ');
  });

  testWidgets('🚨the pages written during the solo are the pages written '
      'without it: the window reads the film as the file has it', (
    tester,
  ) async {
    const drawn = LayerId('39-a');
    final row = Layer(
      id: drawn,
      name: 'A',
      frames: [
        Frame(id: const FrameId('39-a-f'), duration: 10),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('39-a-f'), length: 10),
      },
    );
    final base = project();
    final session = EditorSessionManager(
      initialProject: base.copyWith(
        tracks: [
          for (final track in base.tracks)
            track.copyWith(
              cuts: [
                for (final cut in track.cuts)
                  if (cut.id == const CutId('39'))
                    cut.copyWith(layers: [...cut.layers, row])
                  else
                    cut,
              ],
            ),
        ],
      ),
    );
    addTearDown(session.dispose);
    final cut = session.cutById(const CutId('39'))!;
    inkCel(
      session,
      session.brushFrameKeyForCut(
        cut,
        drawn,
        const PictureId.first(FrameId('39-a-f')),
      ),
      canvasSize: cut.canvasSize,
      at: CanvasPoint(x: 32, y: 18),
      size: 12,
    );
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');

    Future<Map<String, List<int>>> pages() async {
      await tester.pump();
      await tester.runAsync(state.export);
      await tester.pump();
      return {
        for (final file in temp.listSync().whereType<File>())
          if (file.path.endsWith('.png'))
            file.path.split(Platform.pathSeparator).last: file
                .readAsBytesSync(),
      };
    }

    bool shows() => session.cutById(const CutId('39'))!.layers
        .firstWhere((layer) => layer.id == drawn)
        .isVisible;

    final before = await pages();
    expect(before, isNotEmpty, reason: '⛔premise: the pages are written');

    session.selectCut(const CutId('39'));
    session.selectLayer(const LayerId('39-sb'));
    session.visibilitySolo.toggleLayerVisibilitySolo();
    expect(shows(), isFalse, reason: '⛔premise: the solo shut the row');
    expect(await pages(), before);

    session.visibilitySolo.toggleLayerVisibilitySolo();
    session.layerSwitches.toggleLayerVisibility(drawn);
    expect(shows(), isFalse, reason: '⛔premise: shut by hand');
    expect(
      await pages(),
      isNot(before),
      reason: '⛔premise: the pages print the row — an eye shut by hand is '
          'the file\'s',
    );
  });

  testWidgets('🎯the export prints the book the work keeps: its cover taken '
      'out, the blank back and the body are the whole book', (tester) async {
    // 유저 2026-10-02 (I-59): 「이게 내보내기시에도 연동. 내보내기는
    // 기본적으로 이런식으로 해당 패널에서 설정한 대로 내보내기임」.
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    session.updateTimesheetInfo(
      session.timesheetInfo.copyWith(conteCover: false),
    );
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));

    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');

    await tester.runAsync(state.export);
    await tester.pump();

    expect(
      {
        for (final file in temp.listSync().whereType<File>())
          if (file.path.endsWith('.png'))
            file.path.split(Platform.pathSeparator).last,
      },
      {'${sheet}_p1.png', '${sheet}_p2.png'},
    );
  });

  testWidgets('🎯the export prints the sheet in the form the work keeps — '
      'the digital one\'s picture column against its cut column', (
    tester,
  ) async {
    // 유저 2026-10-21 (I-118): 「디지털식? … 컷번호 항목도 본문인 화면쪽이랑
    // 붙어있고」 — chosen in the panel, printed as the panel shows it.
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    session.updateTimesheetInfo(
      session.timesheetInfo.copyWith(conteForm: ConteSheetForm.digital),
    );
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');
    await tester.runAsync(state.export);
    await tester.pump();

    // Where the analog sheet leaves paper between its cut box and the
    // table, the digital one's silhouette stands: half its border in from
    // the cut column's edge, halfway down the first row.
    const digital = ConteSheetMetrics(form: ConteSheetForm.digital);
    const analog = ConteSheetMetrics();
    final x = digital.cutColumnRight + digital.silhouetteBorder / 2;
    expect(
      x,
      inExclusiveRange(analog.cutColumnRight, analog.pictureLeft),
      reason: 'fixture: paper on the analog sheet',
    );
    final pixel = await tester.runAsync(() async {
      final bytes = File(
        '${temp.path}${Platform.pathSeparator}${sheet}_p3.png',
      ).readAsBytesSync();
      final codec = await ui.instantiateImageCodec(bytes);
      final image = (await codec.getNextFrame()).image;
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final scale = digital.paperScale;
      final at =
          ((digital.rowTop(0) + digital.rowHeight / 2) * scale).round() *
              image.width +
          (x * scale).round();
      image.dispose();
      codec.dispose();
      return data!.getUint32(at * 4);
    });
    expect(
      pixel,
      0x101010FF,
      reason: 'the silhouette\'s black, RGBA — not the analog sheet\'s paper',
    );
  });

  testWidgets('the page images and the PDF carry the cover\'s picture and '
      'the logo the panel prints — the pages name them, the export reads '
      'them through the project: carried, their originals gone', (
    tester,
  ) async {
    Future<String> solidPng(String name, Color color, int side) async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawPaint(Paint()..color = color);
      final picture = recorder.endRecording();
      final image = await picture.toImage(side, side);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      picture.dispose();
      image.dispose();
      final file = File('${temp.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(data!.buffer.asUint8List());
      return normalizedMediaPath(file.path);
    }

    final (cover, logo) = (await tester.runAsync(
      () async => (
        await solidPng('cover.png', const Color(0xFF00FF00), 8),
        await solidPng('logo.png', const Color(0xFF0000FF), 6),
      ),
    ))!;
    final session = EditorSessionManager(
      initialProject: project().copyWith(
        timesheetInfo: TimesheetInfo.empty.copyWith(
          coverImagePath: () => cover,
          logoAssetPath: () => logo,
        ),
      ),
      mediaStagingStore: MediaStagingStore(
        directoryPath: '${temp.path}/Staged',
      ),
    );
    addTearDown(session.dispose);
    // THE CARRIED COPY WINS: what prints is the project's copy, and the
    // files the paths name are gone.
    await tester.runAsync(
      () => session.mediaPool.importMediaFiles([
        cover,
        logo,
      ], copyIntoProject: true),
    );
    File(cover).deleteSync();
    File(logo).deleteSync();
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');

    await tester.runAsync(state.export);
    await tester.pump();

    // At 1× a page is its paper's pixels (F-294) — a point of the page is
    // `paperScale` of them. Where each picture sits is what the pages'
    // marks say.
    final scale = const ConteSheetMetrics().paperScale;
    Future<(int, int, int)> pageAt(String name, double x, double y) async {
      final image = (await tester.runAsync(
        () => decodeImageFromList(
          File('${temp.path}${Platform.pathSeparator}$name').readAsBytesSync(),
        ),
      ))!;
      addTearDown(image.dispose);
      return (await tester.runAsync(
        () => pixelAt(image, (x * scale).round(), (y * scale).round()),
      ))!;
    }

    final source = buildConteSheetSource(session.repository.requireProject());
    final book = layoutConteBook(
      source,
      metrics: ConteSheetMetrics(
        cameraAspect: session.camera.cameraFrameAspect,
      ),
    );
    Rect imageOn(int page) =>
        contePageMarks(
          book[page],
          source,
          words: conteWordsIn(AppLanguage.ja),
        ).whereType<SheetImage>().single.slot;
    final onCover = await pageAt(
      '${sheet}_p1.png',
      imageOn(0).center.dx,
      imageOn(0).center.dy,
    );
    expect(onCover, (0, 255, 0), reason: 'the cover picture ships');
    final onBody = await pageAt(
      '${sheet}_p3.png',
      imageOn(2).center.dx,
      imageOn(2).center.dy,
    );
    expect(onBody, (0, 0, 255), reason: 'and so does the logo');

    // The PDF carries each whole, at its own pixels.
    await pickPaperFormat(tester, 'export-conteformat', 'pdf');
    await tester.runAsync(state.export);
    await tester.pump();
    final pdf = File(
      '${temp.path}${Platform.pathSeparator}$sheet.pdf',
    ).readAsBytesSync();
    expect(pdfImageSizes(pdf), containsAll([(8, 8), (6, 6)]));
  });

  testWidgets('a page image is the page at its paper\'s own pixels, as PNG '
      'or as JPG — there is no scale to pick (유저 2026-10-06: 「시트 '
      '이미지는 배율 없앰. 늘 용지 그대로. 콘티든 컷봉투든 똑같음」)', (
    tester,
  ) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();
    await pickPaperFormat(tester, 'export-conteformat', 'png');

    /// A PNG's width from its IHDR — the first chunk, big-endian at 16.
    int pngWidth(String name) {
      final bytes = File('${temp.path}${Platform.pathSeparator}$name')
          .readAsBytesSync();
      return ByteData.sublistView(bytes).getUint32(16);
    }

    // The page's paper, its own pixels (F-294, 유저 2026-10-05: 「1x하더라도
    // 100%크기인채로 출력해야」).
    await tester.runAsync(state.export);
    await tester.pump();
    expect(pngWidth('${sheet}_p3.png'), 2480);
    expect(
      find.byKey(const ValueKey<String>('export-contescale-2')),
      findsNothing,
      reason: 'the scale row is gone',
    );

    await pickPaperFormat(tester, 'export-conteformat', 'jpg');
    expect(state.debugSpecs.conte.format, ExportConteFormat.pageImage);
    expect(state.debugSpecs.conte.image.stillFormat, ExportStillFormat.jpg);
    await tester.runAsync(state.export);
    await tester.pump();
    final jpg = File('${temp.path}${Platform.pathSeparator}${sheet}_p3.jpg');
    expect(jpg.existsSync(), isTrue);
    expect(
      jpg.readAsBytesSync().take(3),
      [0xFF, 0xD8, 0xFF],
      reason: 'a JPG by its bytes, not by its name alone',
    );
  });

  testWidgets('the handwriting under a picture prints nowhere the picture '
      'shows its canvas — in the page image and in the PDF, as on the '
      'panel (F-216)', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    // Red handwriting on the book's first body cell's band: under its
    // picture, and beside it.
    final book = layoutConteBook(
      buildConteSheetSource(session.repository.requireProject()),
      metrics: ConteSheetMetrics(
        cameraAspect: session.camera.cameraFrameAspect,
      ),
    );
    final body = book.indexWhere((page) => page.cells.isNotEmpty);
    final page = book[body];
    final cell = page.cells.first;
    final slot = contePictureSlot(cell, page.metrics);
    final under = slot.center;
    final beside = Offset(slot.right + 30, slot.center.dy);
    final ink = ConteInkController(
      rowStore: session.renderCaches.conteInkRowStore,
    )..syncGeometry(page.metrics);
    addTearDown(ink.dispose);
    ink.commitStroke(
      plane: null,
      key: conteInkRowKey(CutId(cell.cutId), cell.source.inkId!),
      strokeData: conteBandDabs(
        cell,
        page.metrics,
        [under, beside],
        color: 0xFFFF0000,
      ),
      historyManager: session.historyManager,
    );

    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();

    // The page image, at 1×: the paper's pixels, `paperScale` to a point.
    await pickPaperFormat(tester, 'export-conteformat', 'png');
    await tester.runAsync(state.export);
    await tester.pump();
    final image = (await tester.runAsync(
      () => decodeImageFromList(
        File(
          '${temp.path}${Platform.pathSeparator}${sheet}_p${body + 1}.png',
        ).readAsBytesSync(),
      ),
    ))!;
    addTearDown(image.dispose);
    final scale = page.metrics.paperScale;
    Future<bool> redAt(Offset point) async {
      final (r, g, _) = (await tester.runAsync(
        () => pixelAt(
          image,
          (point.dx * scale).round(),
          (point.dy * scale).round(),
        ),
      ))!;
      return r > 200 && g < 60;
    }

    expect(await redAt(beside), isTrue, reason: 'fixture: the band is inked');
    expect(
      await redAt(under),
      isFalse,
      reason: 'the picture shows its canvas there, over the band\'s ink',
    );

    // The PDF: the picture's outline, exactly, cut out of the band's ink.
    await pickPaperFormat(tester, 'export-conteformat', 'pdf');
    await tester.runAsync(state.export);
    await tester.pump();
    final outline = [
      for (final point in pictureOutline(
        contePicturesOverInkIn(session, page).first,
      ))
        // PDF y runs up.
        Offset(point.dx, page.metrics.pageHeight - point.dy),
    ];
    bool isTheOutline(List<Offset> path) =>
        path.length == outline.length &&
        outline.indexed.every(
          (corner) => (path[corner.$1] - corner.$2).distance < 0.01,
        );
    expect(
      pdfClosedPaths(
        File('${temp.path}${Platform.pathSeparator}$sheet.pdf')
            .readAsBytesSync(),
        then: 'W*',
      ).where(isTheOutline),
      hasLength(1),
    );
  });

  testWidgets('a photo laid on a cell\'s ink rides the page image and the '
      'PDF, drawn from its file where it was laid (I-97)', (tester) async {
    final session = EditorSessionManager(initialProject: project());
    addTearDown(session.dispose);
    final book = layoutConteBook(
      buildConteSheetSource(session.repository.requireProject()),
      metrics: ConteSheetMetrics(
        cameraAspect: session.camera.cameraFrameAspect,
      ),
    );
    final body = book.indexWhere((page) => page.cells.isNotEmpty);
    final page = book[body];
    final m = page.metrics;
    final cell = page.cells.first;
    final key = conteInkRowKey(CutId(cell.cutId), cell.source.inkId!);
    final placement = conteInkMarks(
      page,
      m,
    ).firstWhere((ink) => ink.key == key).placement;
    final slot = contePictureSlot(cell, m);
    // On the band, beside the cell's picture.
    final beside = placement.pixelOf(Offset(slot.right + 30, slot.center.dy));
    final path = (await tester.runAsync(
      () => writeSolidPng(
        temp,
        'pool/photo.png',
        width: 4,
        height: 4,
        rgba: 0x00FFFFFF,
      ),
    ))!;
    // No handwriting: the photo alone, 4×4 of its own at four times — 16
    // of the ink's pixels about [beside].
    session.renderCaches.conteInkRowStore.storeBakedSurface(
      key,
      BitmapSurface(
        canvasSize: CanvasSize(
          width: (m.bodyWidth * m.paperScale).ceil(),
          height: (m.bodyHeight * m.paperScale).ceil(),
        ),
        tileSize: 8,
        tiles: const {},
      ).withPhotos([
        photoOf(
          1,
          path: path,
          center: CanvasPoint(x: beside.dx, y: beside.dy),
          size: const CanvasSize(width: 4, height: 4),
          scale: 4,
        ),
      ]),
    );

    await tester.binding.setSurfaceSize(const Size(1120, 660));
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
    final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-conte')));
    await tester.pump();

    // The page image, at 1×: a pixel of the ink is one of the page's.
    await pickPaperFormat(tester, 'export-conteformat', 'png');
    await tester.runAsync(state.export);
    await tester.pump();
    final image = (await tester.runAsync(
      () => decodeImageFromList(
        File(
          '${temp.path}${Platform.pathSeparator}${sheet}_p${body + 1}.png',
        ).readAsBytesSync(),
      ),
    ))!;
    addTearDown(image.dispose);
    final shown = placement.paperOf(beside) * m.paperScale;
    final (r, g, b) = (await tester.runAsync(
      () => pixelAt(image, shown.dx.round(), shown.dy.round()),
    ))!;
    expect(r, lessThan(40), reason: 'cyan, from the file');
    expect((g, b), (255, 255));

    // The PDF: the file whole, its first row from the photo's corner.
    await pickPaperFormat(tester, 'export-conteformat', 'pdf');
    await tester.runAsync(state.export);
    await tester.pump();
    final pdf = File(
      '${temp.path}${Platform.pathSeparator}$sheet.pdf',
    ).readAsBytesSync();
    expect(pdfImageSizes(pdf), contains((4, 4)));
    final corner = placement.paperOf(beside - const Offset(8, 8));
    expect(
      pdfImageCorners(pdf).map((laid) => laid.topLeft),
      contains(
        predicate<Offset>(
          (laid) =>
              (laid - Offset(corner.dx, m.pageHeight - corner.dy)).distance <
              0.01,
        ),
      ),
    );
  });

  test('the conte spec round-trips through the persisted tab specs', () {
    final specs = ExportTabSpecs(
      conte: ConteExportSpec(
        format: ExportConteFormat.pageImage,
        image: paperDocumentFormat.copyWith(
          stillFormat: ExportStillFormat.jpg,
          jpgQuality: 70,
        ),
      ),
    );
    final restored = ExportTabSpecs.fromJson(specs.toJson());
    expect(restored.conte.format, ExportConteFormat.pageImage);
    expect(restored.conte.image.stillFormat, ExportStillFormat.jpg);
    expect(restored.conte.image.jpgQuality, 70);
    expect(restored, specs);
    // A scale a file of an older build names is not read: a page is its
    // paper.
    expect(
      ConteExportSpec.fromJson(const {'format': 'pageImage', 'sheetScale': 3}),
      const ConteExportSpec(format: ExportConteFormat.pageImage),
    );
    // Old persisted JSON without a conte entry stays readable.
    expect(
      ExportTabSpecs.fromJson(const {'sequence': <String, dynamic>{}}).conte,
      const ConteExportSpec(),
    );
  });
}
