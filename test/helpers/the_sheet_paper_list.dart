import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// The 「타임시트 서식」 window's one list of papers (🗣️F-647 ②) — ours and
/// the XDTS Viewer's.
const sheetPaperListKey = ValueKey<String>('timesheet-format-paper');

PanelFlyoutButton sheetPaperList(WidgetTester tester) =>
    tester.widget<PanelFlyoutButton>(find.byKey(sheetPaperListKey));

/// [kind]'s row in that list, as it would open now.
PanelFlyoutItem sheetPaperRow(WidgetTester tester, TimesheetSheetKind kind) =>
    flyoutRowsOf(sheetPaperList(tester).entriesBuilder()).singleWhere(
      (row) => row.keyValue == 'timesheet-format-paper-${kind.jsonValue}',
    );

/// The list opened and [kind] picked from it, as a hand picks it.
Future<void> pickSheetPaper(
  WidgetTester tester,
  TimesheetSheetKind kind,
) async {
  await tester.ensureVisible(find.byKey(sheetPaperListKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(sheetPaperListKey));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(ValueKey<String>('timesheet-format-paper-${kind.jsonValue}')),
  );
  await tester.pumpAndSettle();
}
