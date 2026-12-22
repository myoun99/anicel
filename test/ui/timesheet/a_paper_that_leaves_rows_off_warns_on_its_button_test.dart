// 🗣️I-197-Q8 (유저 2026-12-10): 「서식 버튼이 빨개지고 툴팁으로」 — a cut whose
// cel rows overflow its company paper wears the warning on the 「타임시트
// 서식」 button, 「n행이 용지에 안 들어감」 under its name, and the same on
// that paper's row in the format window's list. No new place.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/the_sheet_paper_list.dart';

/// The default project, its cut on [aCompanyPaper] — three CELL columns —
/// with [inbetweens] 動画 rows more: the CELL block's (F-406).
Project _project({required int inbetweens}) {
  final project = createDefaultProject();
  final track = project.tracks.first;
  final cut = track.cuts.first;
  return project.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          cut.copyWith(
            metadata: cut.metadata.copyWith(sheetKind: aCompanyPaper),
            layers: [
              ...cut.layers,
              for (var index = 0; index < inbetweens; index += 1)
                Layer(
                  id: LayerId('inbetween-$index'),
                  name: 'IB$index',
                  mark: const LayerMark(process: LayerProcess.inbetween),
                  frames: const [],
                ),
            ],
          ),
        ],
      ),
    ],
  );
}

void main() {
  late EditorSessionManager session;

  Future<void> pumpHost(WidgetTester tester, {required int inbetweens}) async {
    session = EditorSessionManager(
      initialProject: _project(inbetweens: inbetweens),
    );
    addTearDown(session.dispose);
    final ink = TimesheetInkController();
    addTearDown(ink.dispose);
    final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(brush.dispose);
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PresetShelvesScope(
            shelves: () => const [],
            child: TimesheetTabHost(
              session: session,
              viewport: CanvasViewport(),
              onViewportChanged: (_) {},
              inkController: ink,
              brushToolState: brush,
              brushAllowed: false,
              onBrushAllowedChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The sheet the panel prints now.
  TimesheetDocument sheet(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<TimesheetDocumentPainter>()
      .first
      .document;

  AppIconButton formatButton(WidgetTester tester) => tester.widget(
    find.byWidgetPredicate(
      (widget) =>
          widget is AppIconButton &&
          widget.keyValue == 'timesheet-format-button',
    ),
  );

  testWidgets('a cut whose rows overflow its company paper wears the warning '
      'on the format button, saying how many under its name', (tester) async {
    await pumpHost(tester, inbetweens: 5);
    final leftOff = sheet(tester).unprintedCelRows;
    expect(leftOff, greaterThan(0));
    final button = formatButton(tester);
    expect(button.danger, isTrue);
    expect(
      button.tooltip,
      '${AppText.strings.sheetFormatTitle}\n'
      '${AppText.strings.sheetRowsLeftOff(leftOff)}',
    );
  });

  testWidgets('CONTROL: one whose rows fit wears none', (tester) async {
    await pumpHost(tester, inbetweens: 0);
    expect(sheet(tester).unprintedCelRows, 0);
    final button = formatButton(tester);
    expect(button.danger, isFalse);
    expect(button.tooltip, AppText.strings.sheetFormatTitle);
  });

  testWidgets('a row added past the paper\'s columns turns it on where it '
      'stands — the pages the same', (tester) async {
    await pumpHost(tester, inbetweens: 0);
    final pages = sheet(tester).pages.length;
    for (var row = 0; row < 5; row += 1) {
      session.layerStack.addLayerOfKind(LayerKind.animation);
    }
    await tester.pumpAndSettle();
    expect(sheet(tester).pages.length, pages);
    final leftOff = sheet(tester).unprintedCelRows;
    expect(leftOff, greaterThan(0));
    expect(formatButton(tester).danger, isTrue);
    expect(
      formatButton(tester).tooltip,
      endsWith(AppText.strings.sheetRowsLeftOff(leftOff)),
    );
  });

  testWidgets('the paper\'s row in the format window says the same; the '
      'app\'s own papers, which grow, say nothing of it', (tester) async {
    await pumpHost(tester, inbetweens: 5);
    final warning = AppText.strings.sheetRowsLeftOff(
      sheet(tester).unprintedCelRows,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('timesheet-format-button')),
    );
    await tester.pumpAndSettle();
    final rows = flyoutRowsOf(sheetPaperList(tester).entriesBuilder());
    expect(
      rows
          .singleWhere(
            (row) =>
                row.keyValue ==
                'timesheet-format-paper-form-${aCompanyPaper.form.id}',
          )
          .warning,
      warning,
    );
    expect(
      rows.where((row) => row.warning == warning),
      hasLength(1),
      reason: 'no other paper leaves the rows off',
    );
  });
}
