import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/conte_book.dart';
import '../helpers/device_viewport.dart';
import '../helpers/frame_census.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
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
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_words_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppStrings;
import 'package:anicel/src/ui/theme/app_theme.dart' show AppTypography;
import '../helpers/number_pad_keyboard.dart';
import '../helpers/text_finders.dart';
import '../helpers/surface_rgba_in_place.dart';

/// The conte panel IS the sheet: it draws the renderer the export draws, a
/// cell press picks that cut and frame, and the ACTION text lands on the
/// exposure that opens the cell.
Layer _storyboardLayer(String cutId, Map<int, int> divisions) => Layer(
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
        // Written on: a band shows only a block's own handwriting.
        memo: ExposureMemo(inkId: 'ink-$cutId-${entry.key}'),
      ),
  },
);

Cut _cut(String id, int duration, Map<int, int> divisions) => Cut(
  id: CutId(id),
  name: id,
  duration: duration,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [_storyboardLayer(id, divisions)],
);

Project _project() => Project(
  id: const ProjectId('conte-project'),
  name: 'Conte',
  createdAt: DateTime.utc(2026, 7, 28),
  tracks: [
    Track(
      id: const TrackId('conte-track'),
      name: 'Video',
      cuts: [
        _cut('39', 10, {0: 5, 5: 5}),
        _cut('40', 12, {0: 12}),
      ],
      seLayers: [
        Layer(
          id: const LayerId('conte-se'),
          name: 'S1',
          kind: LayerKind.se,
          frames: [
            Frame(
              id: const FrameId('line-1'),
              duration: 3,
              name: 'いくぞ',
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

Future<EditorSessionManager> _pumpConte(
  WidgetTester tester, {
  ConteInkController? inkController,
  ValueListenable<BrushToolState>? brushToolState,
  bool brushAllowed = false,
  Project? project,
}) async {
  final session = EditorSessionManager(initialProject: project ?? _project());
  addTearDown(session.dispose);
  await tester.binding.setSurfaceSize(const Size(900, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConteTabHost(
          session: session,
          thumbnails: null,
          // ⚠️An EXPLICIT render 1.0 — this file maps document coordinates
          // to screen offsets one for one, and an uncontrolled panel now
          // opens at the IDENTITY (one document px per DEVICE px), which
          // is 1/3 on the 3x test view.
          viewport: seedFromRender(
            tester,
            onConteBody(session, CanvasViewport()),
          ),
          inkController: inkController,
          brushToolState: brushToolState,
          brushAllowed: brushAllowed,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return session;
}

void main() {
  test('the sheet reads the project: cells are panels, the number is the '
      'cut NAME, and dialogue comes off the SE row', () {
    final source = buildConteSheetSource(_project());

    expect(source.cuts.map((cut) => cut.name), ['39', '40']);
    // Cut 39 is divided in two; cut 40 has one panel over the whole of it.
    expect(source.cuts.first.cells, hasLength(2));
    expect(source.cuts.last.cells, hasLength(1));
    expect(source.cuts.first.cells.map((cell) => cell.startFrame), [0, 5]);
    // The line lives on the SE block and prints in the sheet's shape.
    expect(source.cuts.first.dialogue.single.printed, 'ハヤト「いくぞ」');
    expect(source.cuts.first.dialogue.single.startFrame, 2);
    // The running total is the storyboard layout's global frame.
    expect(source.cuts.last.cumulativeEndFrames, 22);
  });

  test('the cover\'s words are the work\'s: its title — the project\'s name '
      'while it has none — its episode, its pictures and its conte artist', () {
    final project = _project();
    expect(buildConteSheetSource(project).title, project.name);

    final source = buildConteSheetSource(
      project.copyWith(
        timesheetInfo: TimesheetInfo.empty
            .copyWith(
              title: 'YOASOBI',
              episode: '#3',
              logoAssetPath: () => 'media/logo.png',
              coverImagePath: () => 'media/cover.png',
            )
            // 유저 답 conte-cover-staff: 「コンテ 한 줄」 — the conte
            // process's own assignee.
            .withStaffName(
              const LayerMark(process: LayerProcess.conte),
              '大川',
            ),
      ),
    );
    expect(source.title, 'YOASOBI');
    expect(source.episode, '#3');
    expect(source.logoAssetPath, 'media/logo.png');
    expect(source.coverImagePath, 'media/cover.png');
    expect(source.conteStaffName, '大川');
  });

  testWidgets('the page prints in the NOTATION language the settings name — '
      'not the program\'s', (tester) async {
    // 유저 2026-09-25: 「출력용 언어설정있잖아. 그거따르게하고」.
    final session = await _pumpConte(tester);
    ContePagePainter painter() =>
        tester
                .widget<CustomPaint>(
                  conteBodyForm(),
                )
                .painter!
            as ContePagePainter;
    expect(
      painter().words,
      conteWordsIn(session.languageSettings.value.notationLanguage),
    );

    session.languageSettings.value = session.languageSettings.value.copyWith(
      notationLanguage: AppLanguage.ko,
      programLanguage: AppLanguage.en,
    );
    tester.element(find.byType(ConteTabHost)).markNeedsBuild();
    await tester.pump();

    expect(painter().words, conteWordsIn(AppLanguage.ko));
    expect(
      painter().marks().whereType<SheetWords>().map((word) => word.text),
      containsAll(['내용', '대사']),
    );
  });

  testWidgets("🗣️an O.L's fixed line prints the NOTATION language's word, "
      'as the sheet does (I-93-Q1)', (tester) async {
    final project = _project();
    final track = project.tracks.single;
    final session = await _pumpConte(
      tester,
      project: project.copyWith(
        tracks: [
          track.copyWith(
            transitionLayer: track.transitionLayer.copyWith(
              instructions: const {
                8: InstructionEvent(instructionId: 'ol', length: 4),
              },
            ),
          ),
        ],
      ),
    );
    session.languageSettings.value = session.languageSettings.value.copyWith(
      notationLanguage: AppLanguage.ko,
      programLanguage: AppLanguage.en,
    );
    tester.element(find.byType(ConteTabHost)).markNeedsBuild();
    await tester.pump();

    final painter =
        tester.widget<CustomPaint>(conteBodyForm()).painter!
            as ContePagePainter;
    final word = AppStrings.of(AppLanguage.ko).tlTransitionCutOl;
    expect(
      painter.marks().whereType<SheetWords>().map((mark) => mark.text),
      contains('c39 × c40 $word (0+4)'),
    );
  });

  testWidgets('🗣️a move that runs a cut of one panel prints (全尺) in the '
      'NOTATION language\'s word, as the sheet does (F-622)', (tester) async {
    final project = _project();
    final track = project.tracks.single;
    final session = await _pumpConte(
      tester,
      project: project.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              track.cuts.first,
              track.cuts.last.copyWith(
                camera: CutCamera(
                  keyframes: {
                    for (final (frame, x) in const [(0, 0.0), (11, 40.0)])
                      frame: CameraPose(
                        center: CanvasPoint(x: x, y: 0),
                        scale: 1,
                        rotationDegrees: 0,
                      ),
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
    session.languageSettings.value = session.languageSettings.value.copyWith(
      notationLanguage: AppLanguage.ko,
      programLanguage: AppLanguage.en,
    );
    tester.element(find.byType(ConteTabHost)).markNeedsBuild();
    await tester.pump();

    final painter =
        tester.widget<CustomPaint>(conteBodyForm()).painter!
            as ContePagePainter;
    final word = AppStrings.of(AppLanguage.ko).cnWholeCut;
    expect(
      painter.marks().whereType<SheetWords>().map((mark) => mark.text),
      contains('1f-12f PAN ($word)'),
    );
  });

  testWidgets('the panel opens on the body\'s first page — the cover and its '
      'blank back a turn away, counted as a viewer counts: the cover is 1', (
    tester,
  ) async {
    await _pumpConte(tester);

    expect(conteBodyForm(), findsOneWidget);
    // Three cells over two cuts: ONE body page, and the book around it
    // (유저 2026-09-25: 「1페이지는 표지, 2페이지는 … 빈용지, 3페이지부터 콘티
    // 본 페이지」).
    String readout() => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey<String>('conte-page-readout')),
            matching: find.anyText(),
          ),
        )
        .data!;
    // 유저 2026-09-26: 「뷰어패널로서는 첫 페이지가 1이되도록」 — the page
    // itself still prints the body's number.
    expect(readout(), '3 / 3');

    await tester.tap(
      find.byKey(const ValueKey<String>('conte-previous-page-button')),
    );
    await tester.pumpAndSettle();
    expect(readout(), '2 / 3', reason: 'the cover\'s blank back');
    await tester.tap(
      find.byKey(const ValueKey<String>('conte-previous-page-button')),
    );
    await tester.pumpAndSettle();
    expect(readout(), '1 / 3', reason: 'the cover');

    // Typing reads the readout's own spelling: 3 is the third sheet of
    // paper — the body's first page.
    await tester.tap(find.byKey(const ValueKey<String>('conte-page-readout-edit')));
    await tester.pumpAndSettle();
    await openThePadsKeyboard(tester);
    await tester.enterText(
      find.byKey(const ValueKey<String>('conte-page-readout-input')),
      '3',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(readout(), '3 / 3');
  });

  testWidgets('a cell\'s picture picks its cut and frame; a tap on its '
      'ACTION edits the words ON the paper, and they land on the exposure '
      'that opens the cell', (tester) async {
    final session = await _pumpConte(tester);
    session.selectCut(const CutId('40'));
    await tester.pumpAndSettle();

    // The second cell of cut 39 — press its picture, through the shell's
    // viewport (identity at rest: document space = content-local space).
    final source = buildConteSheetSource(session.repository.requireProject());
    final pages = layoutConteSheet(
      source,
      metrics: ConteSheetMetrics(cameraAspect: session.camera.cameraFrameAspect),
    );
    final metrics = pages.first.metrics;
    final cell = pages.first.cells.firstWhere(
      (cell) => cell.cutId == '39' && cell.cellIndex == 1,
    );
    final pageTopLeft = conteBodyTopLeft(tester);
    await tester.tapAt(pageTopLeft + cell.pictureRect.center);
    await tester.pumpAndSettle();

    expect(session.activeCutOrNull?.id, const CutId('39'));
    expect(session.editingFrameCursor.value, 5);
    // Nothing mounted under the page for it (유저 2026-09-25: 「해당 칸
    // 누르면 텍스트 편집」 — the field that used to appear below is gone).
    expect(
      find.byKey(const ValueKey<String>('conte-action-field')),
      findsNothing,
    );

    // The cell's own rows of the ACTION column.
    final action = Rect.fromLTRB(
      cell.actionRect.left,
      metrics.rowTop(cell.rowOnPage),
      cell.actionRect.right,
      metrics.rowTop(cell.rowOnPage + cell.rowSpan),
    );
    await tester.tapAt(pageTopLeft + action.center);
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey<String>('conte-action-field'));
    expect(field, findsOneWidget);
    expect(
      action.contains(tester.getCenter(field) - pageTopLeft),
      isTrue,
      reason: 'the field sits on the cell\'s own ACTION, on the paper',
    );
    // It types in the face, size and ink the sheet prints (zoom 1 at
    // rest), so the words break while typing where they break on paper.
    final typed = tester.widget<TextField>(field).style!;
    expect(typed.fontFamily, AppTypography.bundledFamily);
    expect(typed.fontSize, conteCellTextSize);
    expect(typed.color, const Color(conteInkArgb));
    await tester.enterText(field, 'ハヤト走る');
    // A tap away commits, as on the timesheet.
    await tester.tapAt(pageTopLeft + const Offset(5, 5));
    await tester.pumpAndSettle();

    final layer = storyboardLayerForCut(session.requireActiveCut)!;
    expect(layer.timeline[5]!.memo?.actionMemo, 'ハヤト走る');
    // And the sheet reads it back where the cell is.
    expect(
      buildConteSheetSource(
        session.repository.requireProject(),
      ).cuts.first.cells.last.action,
      'ハヤト走る',
    );
  });

  // H40 ② (2026-09-24): the ink layer was rebuilt on every brush change —
  // each frame of a settings slider drag. Its windows read the brush when a
  // stroke starts now, so a change reaches none of them.
  testWidgets('a brush change rebuilds no ink window, and every window reads '
      'the brush in hand as it is — the paper\'s too (H50: 「원본 1:1그대로 '
      '공용로직 그대로」)', (tester) async {
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brush.dispose);
    await _pumpConte(
      tester,
      inkController: ink,
      brushToolState: brush,
      brushAllowed: true,
    );
    expect(find.byType(ConteInkLayer), findsOneWidget);

    final next = brush.value.copyWith(size: 40, color: 0xFF336699);
    final census = await frameCensus(tester, () => brush.value = next);

    expect(census.rebuilt, isNot(contains(ConteInkLayer)));
    expect(census.rebuilt, isNot(contains(InteractiveBrushEditCanvasView)));
    final windows = tester.widgetList<InteractiveBrushEditCanvasView>(
      find.byType(InteractiveBrushEditCanvasView),
    );
    expect(
      windows.map((window) => (window.key! as ValueKey<String>).value),
      contains(startsWith('conte-ink-row-')),
      reason: 'fixture: a paper window among them',
    );
    for (final window in windows) {
      expect(
        window.inputSettings(),
        next.toInputSettings(),
        reason: '${window.key} reads the brush in hand',
      );
    }
  });

  // a-tool-change-lets-the-sheet-panels-dock-image-go (11-22): with the
  // brush switch off — its default — a tool change between one a sheet
  // runs and one it does not built the sheet's panel again for the same
  // answer, and the dock around it let its image go: ALT's eyedropper did
  // it twice a press. The law is the sheets' panel's ([SheetCanvasPanel]),
  // so the conte stands for the three.
  testWidgets('with the brush off, a tool change builds and paints nothing '
      'of the sheet — the dock around it keeps its image', (tester) async {
    final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brush.dispose);
    await _pumpConte(tester, brushToolState: brush);
    final sheet = tester.renderObject(find.byType(ConteTabHost));

    for (final tool in [CanvasTool.eyedropper, CanvasTool.brush]) {
      final census = await frameCensus(
        tester,
        () => brush.value = brush.value.copyWith(tool: tool),
      );
      expect(
        census.rebuilt,
        isNot(contains(BrushCanvasPanel)),
        reason: '$tool',
      );
      expect(
        paintedInside(census.painted, sheet),
        isFalse,
        reason: '$tool: nothing of the sheet is painted again',
      );
    }
  });

  testWidgets('R5: a stroke on a cell\'s row band lands on that CELL\'s ink '
      'surface (its BLOCK\'s own ink id); the margins land on the page '
      'plane — '
      'one undo clears each, through the app history', (
    tester,
  ) async {
    final source = buildConteSheetSource(_project());
    final pages = layoutConteSheet(
      source,
      metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
    );
    final page = pages.first;
    final metrics = page.metrics;
    final controller = ConteInkController();
    controller.syncGeometry(metrics);
    final historyManager = HistoryManager();
    final strokeActive = ValueNotifier<bool>(false);
    addTearDown(strokeActive.dispose);
    final strokes = SheetInkStrokes();
    addTearDown(strokes.dispose);

    await tester.binding.setSurfaceSize(
      Size(metrics.pageWidth + 40, metrics.pageHeight + 40),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: metrics.pageWidth,
              height: metrics.pageHeight,
              child: ConteInkLayer(
                controller: controller,
                pages: [(page: page, at: Offset.zero)],
                brushToolState: ValueNotifier(BrushToolState.defaults),
                historyManager: historyManager,
                // ⛔NOT `seedFromRender`. The device-unit rule is
                // `BrushCanvasPanel`'s boundary and the hosts that forward
                // to it; this is a LEAF that paints, so it takes the logical
                // viewport every painter takes.
                viewport: CanvasViewport(),
                strokeActive: strokeActive,
                strokes: strokes,
                anEditMayBegin: null,
                readsOn: null,
              ),
            ),
          ),
        ),
      ),
    );

    final firstCell = page.cells.first;
    final rowKey = conteInkRowKey(
      CutId(firstCell.cutId),
      firstCell.source.inkId!,
    );
    expect(controller.hasInkFor(null, rowKey), isFalse);

    // (120,120) → (180,150) lies inside the first cell's row band: the
    // stroke lands on ITS surface.
    final layerBox = tester.getTopLeft(find.byType(ConteInkLayer));
    final gesture = await tester.startGesture(
      layerBox + const Offset(120, 120),
      pointer: 7,
    );
    await tester.pump();
    expect(strokeActive.value, isTrue, reason: 'nav holds during strokes');
    await gesture.moveTo(layerBox + const Offset(180, 150));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(strokeActive.value, isFalse);

    expect(controller.hasInkFor(null, rowKey), isTrue);

    // ⛔The band above the table is no cell's, and nothing takes ink there
    // (유저 09-26, H44 「칸에만 그려지도록」) — not even a step of history.
    final steps = historyManager.undoCount;
    final headerStroke = await tester.startGesture(
      layerBox + Offset(120, metrics.topBandTop + 10),
      pointer: 8,
    );
    await tester.pump();
    await headerStroke.moveTo(
      layerBox + Offset(200, metrics.topBandTop + 14),
    );
    await tester.pump();
    await headerStroke.up();
    await tester.pump();
    expect(historyManager.undoCount, steps, reason: 'the paper takes none');

    // App-history undo parity.
    historyManager.undo();
    expect(controller.hasInkFor(null, rowKey), isFalse);
    historyManager.redo();
    expect(controller.hasInkFor(null, rowKey), isTrue);
  });

  // The hand is the cell's it comes down on: a stroke runs on from a cell
  // (F-756), and none begins off them. ↩️From 09-25 (one paper) the cell
  // kept the piece of a stroke drawn over it wherever the stroke began.
  testWidgets('a stroke started above the table, on no cell, leaves nothing '
      '— not even in the cell it runs into', (tester) async {
    final source = buildConteSheetSource(_project());
    final page = layoutConteSheet(
      source,
      metrics: const ConteSheetMetrics(cameraAspect: 16 / 9),
    ).first;
    final metrics = page.metrics;
    final controller = ConteInkController()..syncGeometry(metrics);
    addTearDown(controller.dispose);
    final historyManager = HistoryManager();
    final strokeActive = ValueNotifier<bool>(false);
    addTearDown(strokeActive.dispose);
    final strokes = SheetInkStrokes();
    addTearDown(strokes.dispose);
    await tester.binding.setSurfaceSize(
      Size(metrics.pageWidth + 40, metrics.pageHeight + 40),
    );
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: metrics.pageWidth,
              height: metrics.pageHeight,
              child: ConteInkLayer(
                controller: controller,
                pages: [(page: page, at: Offset.zero)],
                brushToolState: ValueNotifier(BrushToolState.defaults),
                historyManager: historyManager,
                viewport: CanvasViewport(),
                strokeActive: strokeActive,
                strokes: strokes,
                anEditMayBegin: null,
                readsOn: null,
              ),
            ),
          ),
        ),
      ),
    );

    final firstCell = page.cells.first;
    final cell = conteInkWindows(page).singleWhere(
      (window) =>
          window.key ==
          conteInkRowKey(CutId(firstCell.cutId), firstCell.source.inkId!),
    );
    bool inkUnder(SheetInkWindow window, Offset at) {
      final surface = controller
          .sessionStateFor(null, window.key)
          .canvasState
          .currentSurface;
      final pixel = window.placement.pixelOf(at);
      return (surfaceRgbaInPlace(
                surface,
                pixel.dx.floor(),
                pixel.dy.floor(),
              ) ??
              0) !=
          0;
    }

    final start = Offset(120, metrics.topBandTop + 10);
    const end = Offset(120, 120);
    final layerBox = tester.getTopLeft(find.byType(ConteInkLayer));
    final gesture = await tester.startGesture(layerBox + start, pointer: 7);
    await tester.pump();
    await gesture.moveTo(layerBox + (start + end) / 2);
    await tester.pump();
    await gesture.moveTo(layerBox + end);
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(inkUnder(cell, end), isFalse);
    expect(controller.hasInkFor(null, cell.key), isFalse);
    expect(historyManager.canUndo, isFalse, reason: 'nothing landed');
  });
}
