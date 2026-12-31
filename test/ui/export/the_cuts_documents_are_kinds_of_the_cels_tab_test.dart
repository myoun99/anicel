import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/models/export_format_selection.dart';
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
import 'package:anicel/src/ui/export/export_cels_board.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineDrawingHeldColor;
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/drawn_icons.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_cels_board_probe.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-289 (유저 2026-10-05): 「타임시트 탭을 그냥 셀 탭의 내부로 편입.
/// 컷봉투탭도 셀 내부로 편입. 위치는 추가버튼의 미술/디렉션/시트/컷봉투
/// 이렇게. 기존의 범위는 셀의 범위 규칙 따라가고, 형식만 타임시트 형식이라는
/// 항목 만들어서 법 통일해서 고를수있게. 그리고 기존 형식 항목은 구분하기위해
/// 셀 형식. 추가로 컷봉투용으로 컷봉투 형식도 만들기」.
///
/// The cut's timesheet and its cut envelope are KINDS the Cels tab writes:
/// a row each at the foot of the list, a block a file, turned off, stood on
/// and written by the one law every drawing of the list answers to.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot, ScreensLeft.ofALay});
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const cutId = CutId('cut');
  const size = CanvasSize(width: 8, height: 8);

  Frame frame(String id, String name) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  /// One cut, 301: a KEY row A with two cels.
  EditorSessionManager film({int duration = 2}) =>
      inkEveryCel(EditorSessionManager(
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
              duration: duration,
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

  /// A black dot on each of A's cels, so the run has pictures to write.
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

  Future<ExportDialogState> pumpCels(
    WidgetTester tester,
    EditorSessionManager session, {
    CelsExportSpec? spec,
    Directory? into,
  }) async {
    if (spec != null) {
      AppExport.settings.value = AppExportSettings(
        lastSpecs: ExportTabSpecs(cels: spec),
      );
    }
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            exportDirectoryPicker: into == null ? null : () async => into.path,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-cels')));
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

  String count(WidgetTester tester) =>
      tester.widget<Text>(keyed('export-cels-count')).data!;

  String textOf(WidgetTester tester, String key) =>
      tester.widget<Text>(keyed(key)).data!;

  /// The word a list button shows — the one [Text] it draws.
  String shown(WidgetTester tester, String key) => tester
      .widget<Text>(
        find.descendant(of: keyed(key), matching: find.anyText()),
      )
      .data!;

  /// The files the list says it writes: its bright blocks', top to bottom.
  List<String> listed(WidgetTester tester) => [
    for (final row in tester.celsBoard.rows)
      for (final sheet in row.sheets)
        if (sheet.written) sheet.fileName,
  ];

  const everything = CelsExportSpec(
    kinds: {
      ExportCelKind.cel,
      ExportCelKind.timesheet,
      ExportCelKind.envelope,
    },
  );

  testWidgets('🗣️by default the list closes with the TIMESHEET\'s row — a '
      'block a file — and the envelope\'s comes with its pill (유저 '
      '2026-10-06: 「기본값은 셀/미술/시트 체크 나머진 해제」)', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final state = await pumpCels(tester, session);

    expect(state.debugSpecs.cels.kinds, {
      ExportCelKind.cel,
      ExportCelKind.art,
      ExportCelKind.timesheet,
    });
    expect(tester.celsBoardRowIds, ['a', 'document-timesheet']);
    // One page: the block reads its cut, and its file is TS and the cut.
    expect(tester.celsBoardBlocksOf('document-timesheet'), [('301', true)]);
    expect(listed(tester), ['A1.png', 'A2.png', '_TS301.png']);
    expect(count(tester), '3 files');

    await press(tester, 'export-cels-kind-envelope');
    expect(tester.celsBoardRowIds, [
      'a',
      'document-timesheet',
      'document-envelope',
    ]);
    expect(tester.celsBoardBlocksOf('document-envelope'), [('301', true)]);
    expect(listed(tester).last, '_CUT301_envelope.png');
    expect(count(tester), '4 files');

    await press(tester, 'export-cels-kind-timesheet');
    expect(tester.celsBoardRowIds, ['a', 'document-envelope']);
    expect(count(tester), '3 files');
  });

  testWidgets('a document\'s row is drawn with the rail\'s cells: its '
      'switch, no label plate, its panel\'s drawing for a kind, its name — and '
      'its blocks are plain paper', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, spec: everything);
    final strings = AppText.strings;

    for (final (id, name, icon) in [
      ('document-timesheet', strings.panelTimesheet, DrawnIcons.timesheet),
      ('document-envelope', strings.panelEnvelope, DrawnIcons.envelope),
    ]) {
      final row = keyed('export-cels-row-$id');
      expect(textOf(tester, 'export-cels-name-$id'), name);
      expect(
        find.descendant(of: row, matching: find.byIcon(icon)),
        findsOneWidget,
        reason: '$id wears its panel\'s icon',
      );
      expect(
        find.descendant(of: row, matching: find.byType(LayerMarkPlates)),
        findsNothing,
        reason: 'a document wears no label',
      );
      expect(tester.celsBoardSwitchState(id), BooleanMix.on);
      final paper =
          tester
                  .widget<Container>(
                    find
                        .descendant(
                          of: find.byWidgetPredicate(
                            (widget) =>
                                widget is ExportCelBlock && widget.rowId == id,
                          ),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration;
      expect(
        paper.color,
        timelineDrawingHeldColor,
        reason: '$id: plain paper, as every file\'s block is (I-167)',
      );
    }
  });

  testWidgets('「내보낼 종류」: the kinds of the cut\'s rows in one strip, its '
      'documents in a strip under them', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session);
    PillStrip stripOf(ExportCelKind kind) => tester.widget<PillStrip>(
      find.ancestor(
        of: keyed('export-cels-kind-${kind.jsonValue}'),
        matching: find.byType(PillStrip),
      ),
    );
    List<String> keysOf(PillStrip strip) => [
      for (final item in strip.items) item.keyValue,
    ];
    expect(keysOf(stripOf(ExportCelKind.cel)), [
      'export-cels-kind-cel',
      'export-cels-kind-conte',
      'export-cels-kind-art',
      'export-cels-kind-direction',
    ]);
    expect(keysOf(stripOf(ExportCelKind.timesheet)), [
      'export-cels-kind-timesheet',
      'export-cels-kind-envelope',
      'export-cels-kind-video',
    ]);
    expect(
      tester.getTopLeft(keyed('export-cels-kind-timesheet')).dy,
      greaterThan(tester.getBottomLeft(keyed('export-cels-kind-cel')).dy),
    );
  });

  // export-four-tabs ③ (유저 2026-10-09): no row's switch is a row exception.
  // ↩️A document's was one, that refused every page and made the label read
  // 「커스텀」.
  testWidgets('a document\'s row switched off turns its files off — its '
      'blocks hollow, no label left its rule — a block\'s switch turns its '
      'file back, and 초기화 puts it all back', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, spec: everything);
    final strings = AppText.strings;
    expect(count(tester), '4 files');

    await tester.pressInCelsBoard(
      tester.celsBoardSwitch('document-timesheet'),
    );
    expect(tester.celsBoardSwitchState('document-timesheet'), BooleanMix.off);
    expect(tester.celsBoardBlocksOf('document-timesheet'), [('301', false)]);
    expect(count(tester), '3 files');
    expect(
      shown(tester, 'export-cels-label-picker'),
      isNot(strings.exSelCustom),
    );
    expect(
      session.repository
          .requireProject()
          .exportOverrides
          .deltaFor(cutId)!
          .offDocuments,
      {ExportCelKind.timesheet},
    );

    await tester.pressInCelsBoard(
      tester.celsBoardOutput('document-timesheet', 'timesheet-cut-0'),
    );
    expect(tester.celsBoardSwitchState('document-timesheet'), BooleanMix.on);
    expect(count(tester), '4 files');

    await tester.pressInCelsBoard(
      tester.celsBoardSwitch('document-timesheet'),
    );
    await press(tester, 'export-cels-reset');
    expect(tester.celsBoardSwitchState('document-timesheet'), BooleanMix.on);
    expect(count(tester), '4 files');
  });

  testWidgets('a document\'s block wears its file\'s switch: off it is hollow '
      'and out of the count — no row exception — and a document of ONE file '
      'turned off IS its row switched off', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, spec: everything);

    await tester.pressInCelsBoard(
      tester.celsBoardOutput('document-envelope', 'envelope-cut-0'),
    );
    expect(tester.celsBoardBlocksOf('document-envelope'), [('301', false)]);
    // export-four-tabs ③ (유저 2026-10-09): 「한 장만 있을때 그 블록
    // 빈블록만들면 해당 행 체크해제랑 동일한 로직」.
    expect(tester.celsBoardSwitchState('document-envelope'), BooleanMix.off);
    expect(count(tester), '3 files');
    expect(listed(tester), ['A1.png', 'A2.png', '_TS301.png']);
    expect(
      shown(tester, 'export-cels-label-picker'),
      isNot(AppText.strings.exSelCustom),
    );
    expect(
      session.repository
          .requireProject()
          .exportOverrides
          .deltaFor(cutId)!
          .skippedPages,
      {(document: ExportCelKind.envelope, page: 0, half: null)},
    );

    await tester.pressInCelsBoard(
      tester.celsBoardOutput('document-envelope', 'envelope-cut-0'),
    );
    expect(count(tester), '4 files');
  });

  testWidgets('the list stands on a document as on any row: the preview is '
      'its page, the line under it its file — and no direction is laid '
      'over a document', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, spec: everything);

    await press(tester, 'export-cels-stand-document-envelope');
    expect(tester.celsBoard.standing, 'document-envelope');
    expect(
      tester.exportPreviewLine,
      '_CUT301_envelope.png · 1 / 1',
    );
    await tester.settleExportPreview();
    final envelope = tester.exportPreviewImage!;
    expect(
      (envelope.width, envelope.height),
      (8, 8),
      reason: 'the cut\'s own pixels, the envelope\'s default paper',
    );

    await press(tester, 'export-cels-stand-document-timesheet');
    expect(tester.exportPreviewLine, '_TS301.png · 1 / 1');
    await tester.settleExportPreview();
    final sheet = tester.exportPreviewImage!;
    expect(
      sheet.width / sheet.height,
      closeTo(1754 / 2480, 0.01),
      reason: 'a timesheet page, fitted to the pane',
    );
  });

  testWidgets('a cel is open where its format says, and a document is its '
      'paper: the transparency checker stands under the one and not the '
      'other', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    await pumpCels(tester, session, spec: everything);

    await press(tester, 'export-cels-stand-a');
    await tester.settleExportPreview();
    expect(tester.exportPreviewImage, isNotNull);
    expect(
      tester.exportPreviewCheckered,
      isTrue,
      reason: 'LIVENESS — a cel, RGBA',
    );

    await press(tester, 'export-cels-stand-document-timesheet');
    await tester.settleExportPreview();
    expect(tester.exportPreviewImage, isNotNull);
    expect(tester.exportPreviewCheckered, isFalse);
  });

  testWidgets('셀 형식 · 타임시트 형식 · 컷봉투 형식 · 동영상 형식: a module '
      'a kind, there while that kind is written and gone while it is not — '
      'every one open (F-618 ②)', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final state = await pumpCels(
      tester,
      session,
      spec: const CelsExportSpec(kinds: {ExportCelKind.cel}),
    );
    final strings = AppText.strings;

    expect(find.text(strings.exCelFormat), findsOneWidget);
    expect(keyed('export-format-file'), findsOneWidget, reason: 'open');
    // 🗣️I-151 (유저 2026-11-03): 「그냥 필요없어진 형식설정 번거로우니
    // 없애서 안보이게」. ↩️They stood whatever was written.
    expect(find.text(strings.exTimesheetFormat), findsNothing);
    expect(find.text(strings.exEnvelopeFormat), findsNothing);
    expect(find.text(strings.exVideoFormat), findsNothing);
    for (final kind in ['timesheet', 'envelope', 'video']) {
      await press(tester, 'export-cels-kind-$kind');
    }
    expect(find.text(strings.exTimesheetFormat), findsOneWidget);
    expect(find.text(strings.exEnvelopeFormat), findsOneWidget);
    expect(find.text(strings.exVideoFormat), findsOneWidget);
    await press(tester, 'export-cels-kind-cel');
    expect(
      find.textContaining(strings.exCelFormat),
      findsNothing,
      reason: 'no kind of the rows is written: no cel is',
    );

    // 타임시트 형식: the pictures and XDTS in one list, and a quality while
    // it is a JPG.
    String shown(String keyPrefix) =>
        tester.widget<PanelFlyoutButton>(keyed('$keyPrefix-file')).label;
    PanelFlyoutItem listed(String key) =>
        tester.widget<PopupMenuItem<PanelFlyoutItem>>(keyed(key)).value!;
    expect(shown('export-tsformat'), 'PNG');
    expect(keyed('export-tsformat-quality'), findsNothing);
    await pickPaperFormat(tester, 'export-tsformat', 'jpg');
    expect(state.debugSpecs.cels.sheetFormat, ExportTimesheetFormat.sheetImage);
    expect(state.debugSpecs.cels.sheetImage.stillFormat, ExportStillFormat.jpg);
    expect(keyed('export-tsformat-quality'), findsOneWidget);
    await pickPaperFormat(tester, 'export-tsformat', 'xdts');
    expect(state.debugSpecs.cels.sheetFormat, ExportTimesheetFormat.xdts);
    expect(shown('export-tsformat'), 'XDTS');
    expect(keyed('export-tsformat-quality'), findsNothing);
    await tester.tap(keyed('export-tsformat-file'));
    await tester.pumpAndSettle();
    expect(
      [
        for (final key in ['png', 'jpg', 'xdts'])
          listed('export-tsformat-$key').selected,
      ],
      [false, false, true],
      reason: 'a picture format is marked only while a picture is written',
    );
    await tester.tap(keyed('export-tsformat-png'));
    await tester.pumpAndSettle();
    expect(state.debugSpecs.cels.sheetFormat, ExportTimesheetFormat.sheetImage);
    expect(state.debugSpecs.cels.sheetImage.stillFormat, ExportStillFormat.png);

    // 컷봉투 형식: its picture, and its paper.
    Pill pill(String key) => tester.widget<Pill>(keyed(key));
    expect(pill('export-envelope-paper-cut').selected, isTrue);
    await press(tester, 'export-envelope-paper-sheet');
    expect(state.debugSpecs.cels.envelopePaper, CutEnvelopePaperMode.sheet);
    await pickPaperFormat(tester, 'export-envelope-format', 'jpg');
    expect(
      state.debugSpecs.cels.envelopeImage.stillFormat,
      ExportStillFormat.jpg,
    );
    expect(
      state.debugSpecs.cels.sheetImage.stillFormat,
      ExportStillFormat.png,
      reason: 'each document keeps a format of its own',
    );
  });

  testWidgets('🚨ONE run writes the cels and the documents, each in its own '
      'format', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-cels-documents');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpCels(
      tester,
      session,
      spec: everything.copyWith(
        sheetImage: paperDocumentFormat.copyWith(
          stillFormat: ExportStillFormat.jpg,
        ),
      ),
      into: temp,
    );

    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), [
      'A1.png',
      'A2.png',
      '_CUT301_envelope.png',
      '_TS301.jpg',
    ]);
    List<int> head(String name) =>
        File('${temp.path}/$name').readAsBytesSync().take(4).toList();
    expect(head('A1.png'), [0x89, 0x50, 0x4E, 0x47]);
    expect(head('_CUT301_envelope.png'), [0x89, 0x50, 0x4E, 0x47]);
    expect(head('_TS301.jpg').take(3), [0xFF, 0xD8, 0xFF]);
    expect(textOf(tester, 'export-status'), 'Exported 4 files.');
  });

  // 🗣️I-162-Q6 (유저 2026-11-05): 「나누고, 내보내기도 원화 · 동화 두 파일로」.
  testWidgets('the digital sheet is its blocks\' TWO files of the same run — '
      'written, counted, and named TS, its cut and its block', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-cels-xdts');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpCels(
      tester,
      session,
      spec: const CelsExportSpec(
        kinds: {ExportCelKind.cel, ExportCelKind.timesheet},
        sheetFormat: ExportTimesheetFormat.xdts,
      ),
      into: temp,
    );
    const pair = ['_TS301_genga_ts.xdts', '_TS301_douga_ts.xdts'];
    expect(listed(tester), ['A1.png', 'A2.png', ...pair]);

    await tester.runAsync(state.export);
    await tester.pump();

    expect(
      filesWrittenUnder(temp),
      unorderedEquals(['A1.png', 'A2.png', ...pair]),
    );
    for (final name in pair) {
      expect(
        File('${temp.path}/$name').readAsStringSync(),
        contains('exchangeDigitalTimeSheet'),
        reason: name,
      );
    }
    expect(textOf(tester, 'export-status'), 'Exported 4 files.');
  });

  testWidgets('🚨a timesheet that runs over several pages is a file a PAGE: '
      'a block each, numbered — turned off one by one, stood on one by one, '
      'written one by one — and its digital sheet is its blocks\' two files, '
      'which no page turned off reaches', (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-cels-sheet-pages');
    deleteAfterSessionEnds(temp);
    // 300 frames at 24 a second: three pages of 144.
    final session = film(duration: 300);
    addTearDown(session.dispose);
    final state = await pumpCels(
      tester,
      session,
      spec: const CelsExportSpec(kinds: {ExportCelKind.timesheet}),
      into: temp,
    );

    expect(tester.celsBoardBlocksOf('document-timesheet'), [
      ('1', true),
      ('2', true),
      ('3', true),
    ]);
    expect(listed(tester), ['_TS301_1.png', '_TS301_2.png', '_TS301_3.png']);
    expect(count(tester), '3 files');

    // The second page alone goes — its row says its files disagree.
    await tester.pressInCelsBoard(
      tester.celsBoardOutput('document-timesheet', 'timesheet-cut-1'),
    );
    expect(tester.celsBoardBlocksOf('document-timesheet'), [
      ('1', true),
      ('2', false),
      ('3', true),
    ]);
    expect(
      tester.celsBoardSwitchState('document-timesheet'),
      BooleanMix.mixed,
    );
    expect(count(tester), '2 files');

    // Stood on, the row walks the pages it writes.
    await press(tester, 'export-cels-stand-document-timesheet');
    expect(tester.exportPreviewLine, '_TS301_1.png · 1 / 2');
    await press(tester, 'export-cels-next');
    expect(tester.exportPreviewLine, '_TS301_3.png · 2 / 2');

    await tester.runAsync(state.export);
    await tester.pump();
    expect(filesWrittenUnder(temp), ['_TS301_1.png', '_TS301_3.png']);
    expect(textOf(tester, 'export-status'), 'Exported 2 files.');

    // The digital sheet holds every page in each of its two files, and the
    // second page's off is no file of it (I-162-Q6).
    await pickPaperFormat(tester, 'export-tsformat', 'xdts');
    expect(tester.celsBoardBlocksOf('document-timesheet'), [
      (layerStepAbbrev(LayerProcess.key), true),
      (layerStepAbbrev(LayerProcess.inbetween), true),
    ]);
    expect(listed(tester), ['_TS301_genga_ts.xdts', '_TS301_douga_ts.xdts']);
  });

  testWidgets('🗣️F-618 ③: the digital sheet\'s format says which of its two '
      'files go out, each its own block — a row that a picture of the sheet '
      'holds dead', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      spec: const CelsExportSpec(kinds: {ExportCelKind.timesheet}),
    );
    // Under a picture the row stands and takes no press.
    await press(tester, 'export-tsformat-xdts-genga');
    expect(listed(tester), ['_TS301.png']);

    await pickPaperFormat(tester, 'export-tsformat', 'xdts');
    expect(listed(tester), ['_TS301_genga_ts.xdts', '_TS301_douga_ts.xdts']);

    await press(tester, 'export-tsformat-xdts-genga');
    expect(listed(tester), ['_TS301_douga_ts.xdts']);
    expect(tester.celsBoardBlocksOf('document-timesheet'), [
      (layerStepAbbrev(LayerProcess.inbetween), true),
    ]);
    await press(tester, 'export-tsformat-xdts-douga');
    expect(listed(tester), isEmpty);
    await press(tester, 'export-tsformat-xdts-genga');
    expect(listed(tester), ['_TS301_genga_ts.xdts']);
  });

  testWidgets('a document turned off is not written — its row, or its file',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('qa-cels-documents-off');
    deleteAfterSessionEnds(temp);
    final session = film();
    addTearDown(session.dispose);
    draw(session);
    final state = await pumpCels(tester, session, spec: everything, into: temp);
    await tester.pressInCelsBoard(
      tester.celsBoardSwitch('document-timesheet'),
    );
    await tester.pressInCelsBoard(
      tester.celsBoardOutput('document-envelope', 'envelope-cut-0'),
    );

    await tester.runAsync(state.export);
    await tester.pump();

    expect(filesWrittenUnder(temp), ['A1.png', 'A2.png']);
  });
}
