import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/services/sheet_form_library.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';
import 'package:anicel/src/ui/dialogs/timesheet_format_window.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_file_itself.dart';
import '../../helpers/the_sheet_paper_list.dart';

const _save = ValueKey<String>('timesheet-format-save-button');

/// 🗣️I-197-Q4 (유저 2026-12-09): 「그림대로」 — the 타임시트 서식 window's
/// list of papers keeps this device's company papers under the app's own:
/// their heading, a row each, picked by its body and sent out or taken away
/// from its ▸, and the row that brings one in.
void main() {
  late Directory room;
  late SheetFormLibrary papers;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_paper_list_');
    papers = SheetFormLibrary(
      service: SheetFormLibraryService(directoryPath: '${room.path}/forms'),
    );
  });
  tearDown(() {
    papers.dispose();
    deleteTempQuietly(room);
  });

  /// [paper] kept in the library, as the device would keep it.
  Future<UserSheetForm> keep(WidgetTester tester, UserSheetForm paper) async =>
      (await tester.runAsync(
        () => papers.keep(paper, picture: Uint8List.fromList([1, 2, 3])),
      ))!;

  /// The window open on a cut printing on [kind], listing [library]'s papers
  /// — the saved format handed to [onFormat].
  Future<void> open(
    WidgetTester tester, {
    required TimesheetSheet kind,
    SheetFormLibrary? library,
    void Function(TimesheetFormat? format)? onFormat,
  }) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                final format = await showDialog<TimesheetFormat>(
                  context: context,
                  builder: (_) => TimesheetFormatWindow(
                    initialInfo: TimesheetInfo.empty,
                    sheet: (
                      kind: kind,
                      celRows: (action: 3, cel: 0),
                      fps: 24,
                      words: '39',
                      fixedText: null,
                    ),
                    papers: library,
                    fitting: library == null
                        ? null
                        : (hold: theFileItself, notation: AppLanguage.ko),
                  ),
                );
                onFormat?.call(format);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  /// The window closed unsaved, so another may open.
  Future<void> close(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(TimesheetFormatWindow))).pop();
    await tester.pumpAndSettle();
  }

  List<PanelFlyoutEntry> entries(WidgetTester tester) =>
      sheetPaperList(tester).entriesBuilder();

  /// What follows the app's own six: each entry's kind, and a row's key.
  List<String> companyPart(WidgetTester tester) => [
    for (final entry in entries(tester).skip(6))
      switch (entry) {
        PanelFlyoutHeader(:final label) => 'heading $label',
        PanelFlyoutDivider() => 'divider',
        PanelFlyoutItem(:final keyValue) => keyValue,
        _ => '$entry',
      },
  ];

  PanelFlyoutItem rowOf(WidgetTester tester, String id) =>
      flyoutRowsOf(entries(tester)).singleWhere(
        (row) => row.keyValue == 'timesheet-format-paper-form-$id',
      );

  testWidgets('the kept papers stand under the app\'s own six, the bringing '
      'row last — and each is a split row: picked by its body, sent out or '
      'taken away from its ▸', (tester) async {
    final kept = await keep(tester, aCompanyPaper.form);
    await open(
      tester,
      kind: TimesheetSheetKind.sixSeconds,
      library: papers,
    );
    expect(companyPart(tester), [
      'heading ${AppText.strings.sheetFormsMine}',
      'timesheet-format-paper-form-${kept.id}',
      'divider',
      'timesheet-format-paper-import',
    ]);
    final row = rowOf(tester, kept.id);
    expect(row.label, startsWith(kept.name));
    expect(row.selected, isFalse);
    expect(row.splits, isTrue);
    expect([for (final under in row.submenuBuilder!()) (under as PanelFlyoutItem)
        .keyValue], [
      'timesheet-format-paper-form-${kept.id}-refit',
      'timesheet-format-paper-form-${kept.id}-export',
      'timesheet-format-paper-form-${kept.id}-delete',
    ]);
  });

  testWidgets('a kept paper picked is saved as the device keeps it — on its '
      'picture\'s file, which the project carries a copy of', (tester) async {
    final kept = await keep(tester, aCompanyPaper.form);
    TimesheetFormat? saved;
    await open(
      tester,
      kind: TimesheetSheetKind.sixSeconds,
      library: papers,
      onFormat: (format) => saved = format,
    );
    rowOf(tester, kept.id).onSelected!();
    await tester.pumpAndSettle();
    expect(rowOf(tester, kept.id).selected, isTrue);
    await tester.tap(find.byKey(_save));
    await tester.pumpAndSettle();
    expect(saved?.kind, papers.paperOf(kept));
  });

  testWidgets('the paper the cut prints on is marked by its id — and keeps a '
      'row of its own where the device keeps none of that id', (tester) async {
    final kept = await keep(tester, aCompanyPaper.form);
    await open(
      tester,
      kind: CompanySheet(kept.withPicture('C:/pool/studio.png')),
      library: papers,
    );
    expect(rowOf(tester, kept.id).selected, isTrue);
    expect(companyPart(tester), hasLength(4), reason: 'no second row');

    final away = UserSheetForm.fromJson({
      ...aCompanyPaper.form.toJson(),
      'id': 'from-another-device',
      'name': '△△ 프로덕션',
    })!;
    await close(tester);
    await open(tester, kind: CompanySheet(away), library: papers);
    expect(companyPart(tester), [
      'heading ${AppText.strings.sheetFormsMine}',
      'timesheet-format-paper-form-${away.id}',
      'timesheet-format-paper-form-${kept.id}',
      'divider',
      'timesheet-format-paper-import',
    ]);
    final own = rowOf(tester, away.id);
    expect(own.selected, isTrue);
    expect(own.submenuBuilder, isNull, reason: 'the device keeps no such');
  });

  testWidgets('with no paper kept the heading and the bringing row stand all '
      'the same; with no library to bring into, the row is off', (
    tester,
  ) async {
    await open(
      tester,
      kind: TimesheetSheetKind.sixSeconds,
      library: papers,
    );
    expect(companyPart(tester), [
      'heading ${AppText.strings.sheetFormsMine}',
      'divider',
      'timesheet-format-paper-import',
    ]);
    PanelFlyoutItem bringing() => flyoutRowsOf(entries(tester)).singleWhere(
      (row) => row.keyValue == 'timesheet-format-paper-import',
    );
    expect(bringing().enabled, isTrue);

    await close(tester);
    await open(tester, kind: TimesheetSheetKind.sixSeconds);
    expect(companyPart(tester), hasLength(3));
    expect(bringing().enabled, isFalse);
  });

  testWidgets('taking a paper away from its ▸ takes it off the device', (
    tester,
  ) async {
    final kept = await keep(tester, aCompanyPaper.form);
    await open(
      tester,
      kind: TimesheetSheetKind.sixSeconds,
      library: papers,
    );
    final delete = rowOf(tester, kept.id).submenuBuilder!().singleWhere(
      (row) => (row as PanelFlyoutItem).keyValue.endsWith('-delete'),
    ) as PanelFlyoutItem;
    expect(delete.danger, isTrue);
    delete.onSelected!();
    expect(
      await settleAsync(tester, () => papers.forms.isEmpty),
      isTrue,
    );
    expect(companyPart(tester), hasLength(3));
  });
}
