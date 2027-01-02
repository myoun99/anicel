import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timesheet_info.dart'
    show TimesheetHeaderField;
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_builder.dart'
    show cutEnvelopeInkOwner;
import 'package:anicel/src/ui/envelope/cut_envelope_overlay.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/export_paper_panel.dart';
import 'package:anicel/src/ui/export/export_preview_panel.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/sheet/paper_editing.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_controller.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_funnel.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_layer.dart';
import 'package:anicel/src/ui/timesheet/timesheet_paper.dart';
import 'package:anicel/src/ui/widgets/page_turn_bar.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_screen_shows_ink.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/paper_editing_kit.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️I-127 (유저 2026-10-25): 「셀 출력의 타임시트나 컷봉투에도 타임시트
/// 용지패널/컷봉투 용지패널이랑 동일하게 잉크 사용이라던가, 눌러서 원화 이름
/// 텍스트편집이라던가 동등하게 가능하도록. 법 통일하면서. 그리고 도구 단축키
/// 통해서 변경하든 변경가능하게. 동일하게 선택중인 도구로 편집하는느낌.
/// 물론 언두도 가능.」
///
/// The Cels tab's timesheet pages and cut envelope are the panels' papers,
/// over the panels' own ink and switches, under the tool in hand; the
/// window takes the editor's tool keys and its undo; and what the window
/// shows is what the film is after them.
void main() {
  opensTheEnginesScreens();
  setUp(() => AppExport.settings.value = AppExportSettings());
  tearDown(() => AppExport.settings.value = AppExportSettings());

  const cutId = CutId('cut');

  Frame frame(String id, String name) =>
      Frame(id: FrameId(id), duration: 1, name: name);

  /// One cut, 301: a KEY row A with two cels.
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
              duration: 2,
              canvasSize: const CanvasSize(width: 8, height: 8),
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

  const everything = CelsExportSpec(
    kinds: {ExportCelKind.cel, ExportCelKind.timesheet, ExportCelKind.envelope},
  );


  Future<void> pumpCels(
    WidgetTester tester,
    EditorSessionManager session, {
    PaperEditing? editing,
    EditorKeyRoad? keys,
    CelsExportSpec spec = everything,
  }) async {
    AppExport.settings.value = AppExportSettings(
      lastSpecs: ExportTabSpecs(cels: spec),
    );
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session,
            formatAvailability: ExportFormatAvailability.permissive(),
            keys: keys,
            paperEditing: editing,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('export-tab-cels')));
    await tester.pump();
  }

  Finder keyed(String value) => find.byKey(ValueKey<String>(value));

  Future<void> press(WidgetTester tester, String key) async {
    await tester.ensureVisible(keyed(key));
    await tester.pump();
    await tester.tap(keyed(key), warnIfMissed: false);
    await tester.pump();
  }

  Future<void> standOn(WidgetTester tester, String row) =>
      press(tester, 'export-cels-stand-$row');

  /// The paper shown, as the window rules it.
  ExportPaper paperShown(WidgetTester tester) =>
      tester.widget<ExportPaperPanel>(find.byType(ExportPaperPanel)).paper;

  /// What the timesheet page shown prints in [field].
  String? printed(WidgetTester tester, TimesheetHeaderField field) =>
      (paperShown(tester) as ExportTimesheetPage).layout.typedHeaderValue(
        field,
      );

  /// The canvas panel the paper stands in.
  BrushCanvasPanel paperCanvas(WidgetTester tester) =>
      tester.widget<BrushCanvasPanel>(
        find.descendant(
          of: find.byType(ExportPaperPanel),
          matching: find.byType(BrushCanvasPanel),
        ),
      );

  Future<void> controlKey(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  Future<void> undoKey(WidgetTester tester) =>
      controlKey(tester, LogicalKeyboardKey.keyZ);

  /// [key] on the window's paper — the editor behind the window prints a
  /// sheet of its own.
  Finder onPaper(String key) =>
      find.descendant(of: find.byType(ExportPaperPanel), matching: keyed(key));

  /// Types [text] into the box keyed [box] on the paper shown — through its
  /// editor, keyed [editor] — and lands it.
  Future<void> typeOnPaper(
    WidgetTester tester, {
    required String box,
    required String editor,
    required String text,
  }) async {
    final target = onPaper(box);
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target, warnIfMissed: false);
    await tester.pumpAndSettle();
    await tester.enterText(onPaper(editor), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// Types [text] into the header box of [field] on the page shown, and
  /// lands it.
  Future<void> typeInto(
    WidgetTester tester,
    TimesheetHeaderField field,
    String text,
  ) => typeOnPaper(
    tester,
    box: 'timesheet-${field.name}-edit-p0',
    editor: 'timesheet-header-edit-field',
    text: text,
  );

  BrushStrokeCommitData oneDab() => BrushStrokeCommitData(
    sourceDabs: [
      BrushDab(
        center: CanvasPoint(x: 20, y: 20),
        color: 0xFF000000,
        size: 4,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ],
  );

  testWidgets('🎯the timesheet page the list stands on is its panel\'s '
      'paper — the panel\'s ink and switch, the tool in hand — written as '
      'its file: the name on it, its 1:1 on the pill', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final kit = paperEditingKit(session);
    await pumpCels(tester, session, editing: kit);
    await standOn(tester, 'document-timesheet');

    expect(find.byType(ExportPreviewPanel), findsNothing);
    expect(find.byType(TimesheetPaper), findsOneWidget);
    final paper = paperShown(tester) as ExportTimesheetPage;
    expect((paper.cutId, paper.page), (cutId, 0));
    expect(paperCanvas(tester).documentName, '_TS301.png');
    expect(paperCanvas(tester).oneToOneOnPill, isTrue);
    expect(find.byType(TimesheetInkLayer), findsNothing, reason: 'brush off');

    await press(tester, 'export-timesheet-brush-toggle-button');
    expect(kit.timesheetBrushAllowed.value, isTrue, reason: 'its panel\'s');
    final layer = tester.widget<TimesheetInkLayer>(
      find.byType(TimesheetInkLayer),
    );
    expect(layer.controller, same(kit.timesheetInk));
    expect(layer.brushToolState, same(kit.tool));
    expect(paperCanvas(tester).colorBackground, same(kit.colorBackground));

    final pen = await tester.startGesture(
      tester.getCenter(find.byType(InteractiveBrushEditCanvasView).first),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await pen.moveBy(const Offset(12, 8));
      await tester.pump();
    }
    await pen.up();
    await tester.pump();
    expect(
      kit.timesheetInk.hasInkFor(null, timesheetInkPageKey(cutId, 0)),
      isTrue,
      reason: 'the stroke lands on the page\'s paper',
    );
  });

  /// 🗣️실기 (I-127, 2026-11-01): 「끄는 동안은 보이고 떼는 순간 미리보기에서
  /// 사라집니다. 탭을 다녀오면 나옵니다.」 A stroke across the paper shown, its
  /// undo and its redo: after each, the paper's brush views show [ink] as it
  /// is now.
  Future<void> expectInkShownAsItIs(
    WidgetTester tester,
    EditorSessionManager session,
    SheetInkController<Null> ink,
  ) async {
    final pen = await tester.startGesture(
      tester.getCenter(find.byType(InteractiveBrushEditCanvasView).first),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    for (var step = 0; step < 4; step += 1) {
      await pen.moveBy(const Offset(12, 8));
      await tester.pump();
    }
    await pen.up();
    await tester.pump();

    final layer = tester.widget<SheetInkLayer>(find.byType(SheetInkLayer));
    final written = layer.windows.firstWhere(
      (window) => ink.hasInkFor(null, window.key),
    );
    bool viewHoldsInk() => aScreenShowsInkOf(tester, written.key);

    expect(viewHoldsInk(), isTrue, reason: 'the pen lifted, the stroke stays');

    session.undo();
    await tester.pump();
    expect(
      viewHoldsInk(),
      isFalse,
      reason: 'undone, it is gone from its screen',
    );

    session.redo();
    await tester.pump();
    expect(viewHoldsInk(), isTrue, reason: 'redone, it is back');
  }

  testWidgets('🚨the timesheet page shows its ink as it is — a stroke lifted, '
      'its undo, its redo — though nothing around the paper hears it', (
    tester,
  ) async {
    final session = film();
    addTearDown(session.dispose);
    final kit = paperEditingKit(session);
    kit.timesheetBrushAllowed.value = true;
    await pumpCels(tester, session, editing: kit);
    await standOn(tester, 'document-timesheet');

    await expectInkShownAsItIs(tester, session, kit.timesheetInk);
    expect(kit.lastStroke!.canReinput, isTrue);
  });

  testWidgets('🚨the cut envelope shows its ink as it is, the same', (
    tester,
  ) async {
    final session = film();
    addTearDown(session.dispose);
    final kit = paperEditingKit(session);
    kit.envelopeBrushAllowed.value = true;
    await pumpCels(
      tester,
      session,
      editing: kit,
      spec: CelsExportSpec(
        kinds: everything.kinds,
        envelopePaper: CutEnvelopePaperMode.sheet,
      ),
    );
    await standOn(tester, 'document-envelope');

    await expectInkShownAsItIs(tester, session, kit.envelopeInk);
    expect(kit.lastStroke!.canReinput, isTrue);
  });

  // Card sheet-and-viewer-writing-that-would-not-read-is-not-read-again.
  for (final (row, keyOf, storeOf) in [
    (
      'document-timesheet',
      () => timesheetInkPageKey(cutId, 0),
      (EditorSessionManager session) => session.renderCaches.timesheetInkStore,
    ),
    (
      'document-envelope',
      () => envelopeInkBoxKey(cutId, 'episode'),
      (EditorSessionManager session) => session.renderCaches.envelopeInkStore,
    ),
  ]) {
    testWidgets('🚨$row: ink that would not read is told of on the window\'s '
        'paper, as on its panel', (tester) async {
      final session = film();
      addTearDown(session.dispose);
      final key = keyOf();
      final path = keepInAFile(storeOf(session), {
        key: aCelOfManyColours(const CanvasSize(width: 256, height: 256), 1),
      })[key]!.filePath;
      File(path).deleteSync();
      await pumpCels(tester, session, editing: paperEditingKit(session));
      await standOn(tester, row);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(onPaper('unread-cels-pill'), findsOneWidget);
    });
  }

  testWidgets('the cut envelope is its panel\'s paper too, ruled onto the '
      'paper the export writes', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final kit = paperEditingKit(session);
    kit.envelopeBrushAllowed.value = true;
    await pumpCels(tester, session, editing: kit);
    await standOn(tester, 'document-envelope');

    expect(find.byType(ExportPreviewPanel), findsNothing);
    expect(find.byType(CutEnvelopePaper), findsOneWidget);
    final paper = paperShown(tester) as ExportEnvelopePage;
    expect(paper.owner, cutId);
    expect(paperCanvas(tester).documentName, '_CUT301_envelope.png');
    final overlay = tester.widget<CutEnvelopeInkOverlay>(
      find.byType(CutEnvelopeInkOverlay),
    );
    expect(overlay.controller, same(kit.envelopeInk));
    expect(overlay.brushToolState, same(kit.tool));
    expect(paperCanvas(tester).colorBackground, same(kit.colorBackground));
    expect(overlay.windows, isNotEmpty);
  });

  testWidgets('🗣️I-150-Q4 「타임라인을 넘어 한 묶음」: the cut envelope of a '
      'cut that stands in two timelines is written on where its panel writes '
      'on it', (tester) async {
    final session = film()
      ..cutClipboard.copy()
      ..timelineVerbs.addTimeline()
      ..cutVerbs.createCut()
      ..cutClipboard.pasteLinked()
      ..cutVerbs.createLinkedCutFromActiveCut();
    addTearDown(session.dispose);
    final shown = session.requireActiveCut.id;
    final kit = paperEditingKit(session);
    kit.envelopeBrushAllowed.value = true;
    await pumpCels(tester, session, editing: kit);
    await tester.untilTheExportPreviewLands();
    await standOn(tester, 'document-envelope');

    final keptUnder = cutEnvelopeInkOwner(
      session.repository.requireProject(),
      shown,
    );
    final paper = paperShown(tester) as ExportEnvelopePage;
    expect(keptUnder, cutId, reason: '⛔전제: the first timeline\'s cut');
    expect(paper.owner, isNot(cutId), reason: '⛔전제: one of the open one');
    expect(
      tester
          .widget<CutEnvelopeInkOverlay>(find.byType(CutEnvelopeInkOverlay))
          .windows
          .map((window) => window.key.cutId)
          .toSet(),
      {cutId},
    );
    await tester.pumpAndSettle();
  });

  // 🗣️I-127-Q1 (유저 2026-10-25): 「봉투 용지 패널에도 넣고, 셀 출력은 그대로
  // 부른다」.
  testWidgets('the envelope\'s staff box is typed into as its panel\'s — '
      'the cut\'s worker, printed at once', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      // The envelope's own paper: the cut's here is 8px, its words a
      // fraction of a pixel tall.
      spec: CelsExportSpec(
        kinds: everything.kinds,
        envelopePaper: CutEnvelopePaperMode.sheet,
      ),
    );
    await standOn(tester, 'document-envelope');

    await typeOnPaper(
      tester,
      box: 'cut-envelope-staff-name-genga-edit',
      editor: 'cut-envelope-edit-field',
      text: 'ユキ',
    );

    const key = LayerMark(process: LayerProcess.key);
    expect(session.cutById(cutId)!.metadata.staffNameFor(key), 'ユキ');
    expect(
      (paperShown(tester) as ExportEnvelopePage).source.staff[key.keySlug],
      'ユキ',
    );
  });

  // 🗣️I-127-Q2 (유저 2026-10-27): 「같은 값을 찍는 칸은 전부 — 타임시트
  // 머리와 같은 길」.
  testWidgets('the envelope\'s CUT box is typed into as its panel\'s — the '
      'cut\'s name, printed at once', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      spec: CelsExportSpec(
        kinds: everything.kinds,
        envelopePaper: CutEnvelopePaperMode.sheet,
      ),
    );
    await standOn(tester, 'document-envelope');

    await typeOnPaper(
      tester,
      box: 'cut-envelope-cut-0-number-edit',
      editor: 'cut-envelope-edit-field',
      text: '302',
    );

    expect(session.cutById(cutId)!.name, '302');
    expect(
      (paperShown(tester) as ExportEnvelopePage).source.cuts.single.name,
      '302',
    );
  });

  testWidgets('on a paper too small to set a line in, a press on the staff '
      'box opens nothing — the cut\'s 8px paper sets its words 0.12px tall', (
    tester,
  ) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, editing: paperEditingKit(session));
    await standOn(tester, 'document-envelope');

    expect(onPaper('cut-envelope-staff-name-genga-edit'), findsNothing);
  });

  testWidgets('🗣️a box typed in writes its cut and the page prints it at '
      'once; the undo key pressed in the window takes it back', (
    tester,
  ) async {
    final session = film();
    addTearDown(session.dispose);
    final (:road, :invoked, held: _) = recordingKeyRoad(session);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      keys: road,
    );
    await standOn(tester, 'document-timesheet');

    await typeInto(tester, TimesheetHeaderField.name, 'ユキ');
    expect(printed(tester, TimesheetHeaderField.name), 'ユキ');

    // The work's own box: the cut is the one it was, and the page reads
    // the work's title again all the same.
    await typeInto(tester, TimesheetHeaderField.title, '夜に駆ける');
    expect(printed(tester, TimesheetHeaderField.title), '夜に駆ける');

    await undoKey(tester);
    expect(invoked, [EditorActionIds.undo]);
    expect(printed(tester, TimesheetHeaderField.title), isNot('夜に駆ける'));
    await undoKey(tester);
    expect(printed(tester, TimesheetHeaderField.name), isNot('ユキ'));
  });

  testWidgets('a tool key and the undo keys reach the window; a key of the '
      'editor\'s own menus stands behind it', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final (:road, :invoked, held: _) = recordingKeyRoad(session);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      keys: road,
    );
    // ↩️It pressed H, which the shipped keys leave unbound — a key nothing
    // would have taken, window or not.
    expect(
      road.bindings.activatorsFor(EditorActionIds.fileSave),
      contains(const SingleActivator(LogicalKeyboardKey.keyS, control: true)),
      reason: 'the key pressed is the menu\'s',
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await controlKey(tester, LogicalKeyboardKey.keyS);
    await undoKey(tester);
    await tester.pump();

    expect(invoked, [EditorActionIds.toolEraser, EditorActionIds.undo]);
  });

  testWidgets('a drawing among the papers keeps their brush switch\'s '
      'place, standing off — and with no papers to edit, none stands', (
    tester,
  ) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session, editing: paperEditingKit(session));
    await standOn(tester, 'a');

    expect(find.byType(ExportPreviewPanel), findsOneWidget);
    expect(
      tester.appIconButton(keyed('export-cel-brush-toggle-button')).onPressed,
      isNull,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpCels(tester, session);
    await standOn(tester, 'document-timesheet');
    expect(find.byType(ExportPaperPanel), findsNothing);
    expect(find.byType(ExportPreviewPanel), findsOneWidget);
    expect(keyed('export-cel-brush-toggle-button'), findsNothing);
  });

  /// 301 and 302, 겸용: their rows A one. 301's sheet is two pages long,
  /// 302's one.
  EditorSessionManager pair() {
    final session = film();
    session.repository.updateProject((project) {
      final track = project.tracks.single;
      final first = track.cuts.single;
      return project.copyWith(
        linkRegistry: LayerLinkRegistry(
          groups: [
            LayerLinkGroup(
              id: 'pair',
              members: [
                for (final (cut, row) in [('cut', 'a'), ('cut-b', 'b')])
                  LayerLinkMember(
                    trackId: track.id,
                    cutId: CutId(cut),
                    layerId: LayerId(row),
                  ),
              ],
            ),
          ],
        ),
        tracks: [
          track.copyWith(
            cuts: [
              first.copyWith(duration: 200),
              first.copyWith(
                id: const CutId('cut-b'),
                name: '302',
                layers: [
                  first.layers.first.copyWith(id: const LayerId('b')),
                  createCameraLayer(cutId: const CutId('cut-b')),
                ],
              ),
            ],
          ),
        ],
      );
    });
    return session;
  }

  // 🗣️F-730 (유저 2026-12-20): 「겸용컷도 tdts로 잘 출력되나? 지금보니 출력탭에서
  // 다른 겸용컷의 시트 확인불가한데(출력리스트의 블록이 하나라서.) … 미리보기창
  // 밑에 남는줄(아마 영상있으면 그거 재생용 줄인거같은데)에 페이지 넘길수있게
  // 한다던가? pdf랑 같은규칙이기도하니까」.
  for (final edited in [true, false]) {
    testWidgets('🎯a 겸용 pair\'s TDTS is turned through, every page of both '
        'cuts\' sheets, under the '
        '${edited ? 'paper edited' : 'picture shown'} — in the place a '
        'cel\'s band keeps', (tester) async {
      final session = pair();
      addTearDown(session.dispose);
      await pumpCels(
        tester,
        session,
        editing: edited ? paperEditingKit(session) : null,
        spec: everything.copyWith(sheetFormat: ExportTimesheetFormat.tdts),
      );
      final band = keyed('canvas-transport');
      final next = keyed('export-preview-next-page-button');
      final previous = keyed('export-preview-previous-page-button');

      await standOn(tester, 'a');
      expect(next, findsNothing, reason: 'a cel is one picture');
      final place = tester.getRect(band);

      await standOn(tester, 'document-timesheet');
      expect(
        find.byType(ExportPaperPanel),
        edited ? findsOneWidget : findsNothing,
        reason: '⛔premise',
      );
      /// The page shown, as `cut page · its place`.
      String shown() {
        final turned = tester.widget<PageTurnBar>(find.byType(PageTurnBar)).page;
        final at = '${turned.index + 1}/${turned.count}';
        if (!edited) {
          return at;
        }
        final paper = paperShown(tester) as ExportTimesheetPage;
        return '${session.cutById(paper.cutId)!.name} ${paper.page} · $at';
      }

      final turned = [shown()];
      for (var turn = 0; turn < 2; turn += 1) {
        await press(tester, 'export-preview-next-page-button');
        turned.add(shown());
      }
      expect(
        turned,
        edited
            ? ['301 0 · 1/3', '301 1 · 2/3', '302 0 · 3/3']
            : ['1/3', '2/3', '3/3'],
      );
      expect(tester.appIconButton(next).onPressed, isNull, reason: 'the last');
      await press(tester, 'export-preview-previous-page-button');
      expect(shown(), turned[1]);
      expect(previous, findsOneWidget);
      expect(tester.getRect(band), place, reason: 'nothing moves');

      // A file of one page keeps the place, and has nothing to turn.
      await standOn(tester, 'document-envelope');
      expect(next, findsNothing);
      expect(tester.getRect(band), place);
    });
  }

  testWidgets('an XDTS\'s two files are each turned through, the cut\'s own '
      'sheet alone — from one to the other the page stays', (tester) async {
    final session = pair();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      spec: everything.copyWith(sheetFormat: ExportTimesheetFormat.xdts),
    );
    await standOn(tester, 'document-timesheet');
    (CutId, int, String?) shown() {
      final paper = paperShown(tester) as ExportTimesheetPage;
      return (paper.cutId, paper.page, paper.inFile?.spell(paper.inFile!.index));
    }

    expect(shown(), (cutId, 0, '1 / 2'));
    await press(tester, 'export-preview-next-page-button');
    expect(shown(), (cutId, 1, '2 / 2'));
    await press(tester, 'export-cels-next');
    expect(shown(), (cutId, 1, '2 / 2'), reason: 'the other half');
  });

  testWidgets('the page turned to is the file\'s: a shorter one of the same '
      'cut stands on its last, another cut\'s opens at its first', (
    tester,
  ) async {
    final session = pair();
    addTearDown(session.dispose);
    // 303, of no group, its sheet three pages long.
    session.repository.updateProject((project) {
      final track = project.tracks.single;
      return project.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              ...track.cuts,
              track.cuts.first.copyWith(
                id: const CutId('cut-c'),
                name: '303',
                duration: 400,
                layers: [
                  track.cuts.first.layers.first.copyWith(
                    id: const LayerId('c'),
                  ),
                  createCameraLayer(cutId: const CutId('cut-c')),
                ],
              ),
            ],
          ),
        ],
      );
    });
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      spec: everything.copyWith(
        sheetFormat: ExportTimesheetFormat.tdts,
        scope: ExportScopeKind.project,
      ),
    );
    await standOn(tester, 'document-timesheet');
    String shown() {
      final paper = paperShown(tester) as ExportTimesheetPage;
      final at = paper.inFile!;
      return '${session.cutById(paper.cutId)!.name} '
          '${at.index + 1}/${at.count}';
    }

    await press(tester, 'export-preview-next-page-button');
    await press(tester, 'export-preview-next-page-button');
    expect(shown(), '302 3/3');
    await pickPaperFormat(tester, 'export-tsformat', 'xdts');
    expect(shown(), '301 2/2', reason: 'its 원화 file has no 302');

    await press(tester, 'export-cels-folder-cut-cut-c');
    await standOn(tester, 'document-timesheet');
    expect(shown(), '303 1/3');
  });

  // 🗣️H92-Q1 「자리는 남기고 비운다」 (card a-still-picture-preview-shows-no-
  // playbar, 검증/서피스 2026-12-16): the papers stood on no band, their
  // picture 80 px taller than a cel's and the film's, and the list moving
  // between them moved it.
  testWidgets('🚨a paper, a cel and the film stand over one band, at one '
      'place', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(
      tester,
      session,
      editing: paperEditingKit(session),
      spec: const CelsExportSpec(
        kinds: {
          ExportCelKind.cel,
          ExportCelKind.timesheet,
          ExportCelKind.envelope,
          ExportCelKind.video,
        },
      ),
    );
    final band = keyed('canvas-transport');
    final places = <String, Rect>{};
    for (final row in [
      'a',
      'document-timesheet',
      'document-video',
      'document-envelope',
    ]) {
      await standOn(tester, row);
      expect(
        find.byType(ExportPaperPanel),
        row.endsWith('timesheet') || row.endsWith('envelope')
            ? findsOneWidget
            : findsNothing,
        reason: '⛔premise: $row is edited as its panel\'s paper or not',
      );
      expect(band, findsOneWidget, reason: row);
      places[row] = tester.getRect(band);
    }
    expect(places.values.toSet(), hasLength(1), reason: '$places');
  });

  testWidgets('🚨a drawing\'s picture is drawn again when the history moves '
      'under the window — a stroke, an undo — though the film is the same '
      'project', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    final kit = paperEditingKit(session);
    await pumpCels(tester, session, editing: kit);
    // The page written on, then a drawing looked at.
    await standOn(tester, 'document-timesheet');
    await standOn(tester, 'a');
    final project = session.repository.requireProject();
    final before = tester.exportPreviewDocument!.look;

    kit.timesheetInk.commitStroke(
      plane: null,
      key: timesheetInkPageKey(cutId, 0),
      strokeData: oneDab(),
      historyManager: session.historyManager,
    );
    await tester.pump();

    expect(
      session.repository.requireProject(),
      same(project),
      reason: 'premise: the film is the one it was',
    );
    expect(tester.exportPreviewDocument!.look, isNot(before));
  });

  testWidgets('🚨the cut the window is built around is read again when the '
      'film changes under it — the Image tab names its file for the cut as '
      'it is now', (tester) async {
    final session = film();
    addTearDown(session.dispose);
    await pumpCels(tester, session);
    await press(tester, 'export-tab-image');
    expect(tester.exportPreviewName, startsWith('301'), reason: 'premise');

    session.cutVerbs.renameCuts({cutId: '302'});
    await tester.pump();
    expect(tester.exportPreviewName, startsWith('302'));
  });

  testWidgets('🎯from the editor: the window opens over the workspace\'s own '
      'papers, and a tool key and the undo pressed in it are the '
      'editor\'s', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final strip = tester.widget<EditorTopStrip>(find.byType(EditorTopStrip));
    final tool = strip.brushTool!;
    expect(tool.value.tool, isNot(CanvasTool.eraser), reason: 'premise');

    await press(tester, 'top-strip-project-button');
    await tester.pumpAndSettle();
    await press(tester, 'menu-file-export');
    await tester.pump();
    await tester.settleExportPreview();
    await tester.pumpAndSettle();
    final window = tester.widget<ExportDialog>(find.byType(ExportDialog));
    expect(window.keys, isNotNull);
    expect(window.paperEditing!.tool, same(tool));
    expect(
      window.paperEditing!.colorBackground,
      same(
        tester.widget<EditorWorkspace>(find.byType(EditorWorkspace))
            .colorBackground,
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
    await tester.pump();
    expect(tool.value.tool, CanvasTool.eraser);

    await press(tester, 'export-tab-cels');
    await standOn(tester, 'document-timesheet');
    await typeInto(tester, TimesheetHeaderField.name, 'ユキ');
    expect(printed(tester, TimesheetHeaderField.name), 'ユキ');
    await undoKey(tester);
    expect(printed(tester, TimesheetHeaderField.name), isNot('ユキ'));
  });
}
