import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/xdts_viewer_sheet.dart';
import 'package:anicel/src/ui/dialogs/timesheet_format_window.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_tab_pick.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/the_sheet_paper_list.dart' show sheetPaperListKey;
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️I-201 (유저 2026-12-08): 「타임시트의 서식, B4 3초 이런거, XDTS 뷰어
/// 기준이니까 XDTS Viewer B4 3초 이게 정확할듯. 길어지는거 문제없음」 — a
/// viewer sheet's name grew by the viewer's, and every button and list row
/// it stands in still shows it whole: in the app's own faces, in every
/// language.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});

  /// The words under [scope] laid short of their end.
  List<String> cutShort(WidgetTester tester, Finder scope) => [
    for (final paragraph in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: scope, matching: find.anyRichText()),
    ))
      if (paragraph.didExceedMaxLines) paragraph.text.toPlainText(),
  ];

  /// Frames enough for a list to open or close: the export's window never
  /// settles while its preview is made.
  Future<void> aMoment(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The list behind [button] opened and each of its [rows] read whole —
  /// then [picked] picked, and [button] read whole naming it.
  Future<void> expectWhole(
    WidgetTester tester, {
    required ValueKey<String> button,
    required List<String> rows,
    required String picked,
    required String where,
  }) async {
    await tester.ensureVisible(find.byKey(button));
    await aMoment(tester);
    await tester.tap(find.byKey(button));
    await aMoment(tester);
    for (final row in rows) {
      final found = find.byKey(ValueKey<String>(row));
      expect(found, findsOneWidget, reason: 'LIVENESS: $where · $row');
      expect(cutShort(tester, found), isEmpty, reason: '$where · $row');
    }
    await tester.tap(find.byKey(ValueKey<String>(picked)));
    await aMoment(tester);
    expect(
      cutShort(tester, find.byKey(button)),
      isEmpty,
      reason: '$where · its button',
    );
  }

  for (final language in AppLanguage.values) {
    testWidgets('the timesheet\'s paper list — ${language.name}', (
      tester,
    ) async {
      await loadTheAppFaces();
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await tester.binding.setSurfaceSize(const Size(800, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => const TimesheetFormatWindow(
                    initialInfo: TimesheetInfo.empty,
                    sheet: (
                      kind: TimesheetSheetKind.sixSeconds,
                      celColumns: 3,
                      fps: 24,
                      words: 'c1',
                      fixedText: null,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      for (final kind in TimesheetSheetKind.values) {
        if (kind.xdts == null) {
          continue;
        }
        await expectWhole(
          tester,
          button: sheetPaperListKey,
          rows: [
            for (final row in TimesheetSheetKind.values)
              'timesheet-format-paper-${row.jsonValue}',
          ],
          picked: 'timesheet-format-paper-${kind.jsonValue}',
          where: '${language.name} · $kind',
        );
      }
    });

    testWidgets('the export\'s XDTS paper list — ${language.name}', (
      tester,
    ) async {
      await loadTheAppFaces();
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      theTreeGoesFirst(tester);
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ExportDialog(
              session: session,
              formatAvailability: ExportFormatAvailability.permissive(),
            ),
          ),
        ),
      );
      await tester.pump();
      await switchTab(tester, 'timesheet');
      await pickPaperFormat(tester, 'export-tsformat', 'xdts');
      final ink = find.byKey(
        const ValueKey<String>('export-tsformat-xdts-ink'),
      );
      // On, whatever the window kept from the last one opened.
      final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
      if (!state.debugSpecs.cels.sheetInk) {
        await tester.ensureVisible(ink);
        await tester.pump();
        await tester.pressRingIn(ink);
        await tester.pump();
      }
      expect(state.debugSpecs.cels.sheetInk, isTrue, reason: '⛔전제: ink');

      const button = ValueKey<String>('export-tsformat-xdts-sheet');
      for (final sheet in XdtsViewerSheet.values) {
        await expectWhole(
          tester,
          button: button,
          rows: [
            for (final row in XdtsViewerSheet.values)
              'export-tsformat-xdts-sheet-${row.jsonValue}',
          ],
          picked: 'export-tsformat-xdts-sheet-${sheet.jsonValue}',
          where: '${language.name} · $sheet',
        );
      }
    });
  }
}
