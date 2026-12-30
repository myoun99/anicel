import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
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
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/export_preview_document.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_cels_alone.dart';
import '../../helpers/export_cels_board_probe.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-289 (유저 2026-10-06): the export window's preview is a canvas-base
/// panel that wears what the tab's file is — the Sequence and the Image tab
/// stand on the transport (IN and OUT on the Sequence tab alone), the Conte
/// tab turns its pages in the same band (F-383), and a cel is one picture —
/// with the file's name in one place whatever the tab: 「그냥 제안한대로
/// 동영상뷰어던 뭐던 해당 위치 고정으로 두자」.
///
/// The window's side of it: which document each tab hands the panel, and
/// the name it writes on the plate.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const cutId = CutId('cut');
  const size = CanvasSize(width: 8, height: 8);
  const transport = ValueKey<String>('canvas-transport');
  const turner = ValueKey<String>('export-preview-page-readout');
  final loading = find.byKey(const ValueKey<String>('export-preview-loading'));

  Frame frame(String id, String name) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  /// One cut, 301, three frames long: a KEY row A with two cels.
  EditorSessionManager film() => inkEveryCel(EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            Cut(
              id: cutId,
              name: '301',
              duration: 3,
              canvasSize: size,
              layers: [
                Layer(
                  id: const LayerId('a'),
                  name: 'A',
                  frames: [frame('a1', '1'), frame('a2', '2')],
                  mark: const LayerMark(process: LayerProcess.key),
                ),
                createCameraLayer(cutId: cutId),
              ],
            ),
          ],
        ),
      ],
    ),
  ));

  /// A black dot on each of A's cels, so there are pictures to show.
  void draw(EditorSessionManager session) {
    final cut = session.cutById(cutId)!;
    final pixels = Uint8List(8 * 8 * 4)..[3] = 255;
    for (final cel in ['a1', 'a2']) {
      session.renderCaches.brushFrameStore.storeBakedSurface(
        session.brushFrameKeyForCut(
          cut,
          const LayerId('a'),
          PictureId.first(FrameId(cel)),
        ),
        BitmapSurface(
          canvasSize: size,
          tileSize: 8,
          tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: 8, pixels: pixels)},
        ),
      );
    }
  }

  Future<ExportDialogState> pumpWindow(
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
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));

  Future<void> press(WidgetTester tester, String key) async {
    await tester.ensureVisible(keyed(key));
    await tester.pump();
    await tester.tap(keyed(key), warnIfMissed: false);
    await tester.pump();
  }

  Future<void> openTab(WidgetTester tester, String tab) =>
      press(tester, 'export-tab-$tab');

  testWidgets('🚨each tab hands the panel what its file is: a run under the '
      'Sequence tab (with IN and OUT) and the Image tab (without), a book '
      'under the Conte tab, one picture under the Cels tab', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpWindow(tester, session);

    expect(tester.exportPreviewShape, ExportPreviewShape.runs);
    expect(find.byKey(transport), findsOneWidget);
    expect(tester.exportTransport.frameCount, 3);
    expect(tester.exportTransport.range, isNotNull);
    expect(find.byKey(turner), findsNothing);

    await openTab(tester, 'image');
    expect(tester.exportPreviewShape, ExportPreviewShape.runs);
    expect(tester.exportTransport.frameCount, 3);
    expect(
      tester.exportTransport.range,
      isNull,
      reason: 'one frame is written: there is nothing to trim',
    );

    await openTab(tester, 'conte');
    final book = tester.exportPreviewDocument!;
    expect(tester.exportPreviewShape, ExportPreviewShape.book);
    expect(book.pageCount, greaterThan(1), reason: 'LIVENESS — pages to turn');
    expect(find.byKey(transport), findsOneWidget);
    expect(tester.exportTransportBar, findsNothing);
    expect(find.byKey(turner), findsOneWidget);

    await openTab(tester, 'cels');
    expect(tester.exportPreviewShape, ExportPreviewShape.single);
    expect(find.byKey(transport), findsOneWidget);
    expect(
      tester.exportTransport.frameCount,
      1,
      reason: 'one picture: a still\'s band, its place kept and empty',
    );
  });

  testWidgets('a page is the pixels its FILE is written at: the camera\'s, '
      'the cut\'s canvas under 캔버스, a sheet\'s paper', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpWindow(tester, session);
    expect(tester.exportPreviewPageSize, const Size(32, 18));

    await openTab(tester, 'image');
    // The size is picked from the list its button opens — pumped through
    // the list's own motion, not settled: the panel may be saying it is
    // loading, and that never settles.
    await press(tester, 'export-size');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(keyed('export-size-canvas'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.exportPreviewPageSize, const Size(8, 8));

    await openTab(tester, 'cels');
    expect(
      tester.exportPreviewCheckered,
      isTrue,
      reason: 'a cel is open where its format says',
    );
    await press(tester, 'export-cels-stand-document-timesheet');
    expect(tester.exportPreviewPageSize, const Size(1754, 2480));
    expect(
      tester.exportPreviewCheckered,
      isFalse,
      reason: 'a document is its paper',
    );
  });

  testWidgets('🚨a tab is another subject: its picture does not linger under '
      'the next tab\'s', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    await pumpWindow(tester, session);
    await tester.settleExportPreview();
    final sequence = tester.exportPreviewImage;
    expect(sequence, isNotNull);
    final subject = tester.exportPreviewDocument!.subject;

    await openTab(tester, 'image');
    expect(tester.exportPreviewDocument!.subject, isNot(subject));
    // Whatever is up by now — nothing yet, or the image tab's own picture,
    // which lands when the raster says — it is not the sequence's.
    expect(identical(tester.exportPreviewImage, sequence), isFalse);
    await tester.settleExportPreview();
    expect(tester.exportPreviewImage, isNotNull);
    await tester.untilTheExportPreviewLands();
  });

  // 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자. 둘다 기본값은
  // 프로방식으로」.
  testWidgets('each tab that shoots through the camera says its 카메라 '
      '품질, 최고 till picked: a pick is the tab\'s last value, and the '
      'picture is asked again in it', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    await pumpWindow(tester, session);
    PictureLanding lookOf(ExportTab tab) =>
        switch (AppExport.settings.value.lastSpecs.specFor(tab)) {
          SequenceExportSpec(:final cameraLook) => cameraLook,
          ImageExportSpec(:final cameraLook) => cameraLook,
          CelsExportSpec(:final cameraLook) => cameraLook,
          ConteExportSpec(:final cameraLook) => cameraLook,
          final spec => throw StateError('$spec shoots through no camera'),
        };
    for (final tab in [
      ExportTab.sequence,
      ExportTab.image,
      ExportTab.cels,
      ExportTab.conte,
    ]) {
      await openTab(tester, tab.name);
      await tester.settleExportPreview();
      final shown = tester.exportPreviewDocument!;
      expect(lookOf(tab), PictureLanding.smooth, reason: '${tab.name} unsaid');
      await press(tester, 'export-${tab.name}-camera-look-fitted');
      expect(lookOf(tab), PictureLanding.fitted, reason: tab.name);
      final asked = tester.exportPreviewDocument!;
      expect(asked.subject, shown.subject, reason: tab.name);
      expect(asked.look, isNot(shown.look), reason: tab.name);
      await tester.untilTheExportPreviewLands();
    }
  });

  testWidgets('a setting of the tab stood on asks the picture again, in its '
      'new look', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    await pumpWindow(tester, session);
    await tester.settleExportPreview();
    final before = tester.exportPreviewImage;
    expect(before, isNotNull);
    final shown = tester.exportPreviewDocument!;

    final fxOff = keyed('export-apply-fx-off');
    await tester.ensureVisible(fxOff);
    await tester.pump();
    await tester.tap(fxOff);
    await tester.pump();
    // The same thing looked at, in another look. What stands up while the
    // new one is on its way is the panel's to pin, where a landing is the
    // test's to time (F-315: the loading widget, never the look before).
    final asked = tester.exportPreviewDocument!;
    expect(asked.subject, shown.subject);
    expect(asked.look, isNot(shown.look));
    await tester.settleExportPreview();
    expect(tester.exportPreviewImage, isNotNull);
    expect(identical(tester.exportPreviewImage, before), isFalse);
    expect(loading, findsNothing);
    await tester.untilTheExportPreviewLands();
  });

  testWidgets('a cel\'s plate is its file — and a file the run does not '
      'write keeps its name, in the ink of what is off', (tester) async {
    AppExport.settings.value = exportSettingsWritingCelsAlone();
    final session = film();
    addTearDown(session.dispose);
    await pumpWindow(tester, session);
    await openTab(tester, 'cels');

    expect(tester.exportPreviewLine, 'A1.png · 1 / 2');
    expect(tester.exportPreviewNameAbsent, isFalse);
    await press(tester, 'export-cels-next');
    expect(tester.exportPreviewLine, 'A2.png · 2 / 2');

    // The row switched off: every file of it is off, and they are still
    // what the panel turns through.
    await tester.pressInCelsBoard(tester.celsBoardSwitch('a'));
    expect(tester.exportPreviewLine, 'A2.png · 2 / 2');
    expect(tester.exportPreviewNameAbsent, isTrue);

    await tester.pressInCelsBoard(tester.celsBoardSwitch('a'));
    expect(tester.exportPreviewNameAbsent, isFalse);
  });

  testWidgets('the conte: the PDF is one name whatever page is up; as '
      'pictures, the plate names the page turned to', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpWindow(tester, session);
    await openTab(tester, 'conte');

    expect(tester.exportPreviewName, 'Project.pdf');
    await press(tester, 'export-preview-next-page-button');
    expect(tester.exportPreviewName, 'Project.pdf');

    await pickPaperFormat(tester, 'export-conteformat', 'png');
    expect(tester.exportPreviewName, 'Project_p2.png');
    await press(tester, 'export-preview-previous-page-button');
    expect(tester.exportPreviewName, 'Project_p1.png');
  });

  testWidgets('with nothing to write the panel says so in the tab\'s own '
      'word', (tester) async {
    AppExport.settings.value = exportSettingsWritingCelsAlone();
    final session = film();
    addTearDown(session.dispose);
    await pumpWindow(tester, session);
    await openTab(tester, 'cels');
    await press(tester, 'export-cels-kind-cel');

    expect(tester.exportPreviewDocument, isNull);
    expect(
      find.byKey(transport),
      findsOneWidget,
      reason: 'the band keeps its place while there is nothing to write',
    );
    expect(
      find.descendant(
        of: keyed('export-preview-empty'),
        matching: find.anyText(),
      ),
      findsOneWidget,
    );
    expect(tester.exportPreviewName, isNull);
  });
}
