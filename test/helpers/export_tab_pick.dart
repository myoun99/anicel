import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/export_cel_kind.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';

/// Opens the export window's [tab]. The timesheet and the cut envelope are
/// no tabs: they are kinds the Cels tab writes (F-289), so their names open
/// the Cels tab writing THAT document alone — its row the list's one row,
/// stood on.
Future<void> switchTab(WidgetTester tester, String tab) async {
  final document = switch (tab) {
    'timesheet' => ExportCelKind.timesheet,
    'envelope' => ExportCelKind.envelope,
    _ => null,
  };
  await tester.tap(
    find.byKey(
      ValueKey<String>('export-tab-${document == null ? tab : 'cels'}'),
    ),
  );
  await tester.pump();
  if (document == null) {
    return;
  }
  final state = tester.state<ExportDialogState>(find.byType(ExportDialog));
  for (final kind in ExportCelKind.values) {
    if (state.debugSpecs.cels.kinds.contains(kind) != (kind == document)) {
      await tester.tap(
        find.byKey(ValueKey<String>('export-cels-kind-${kind.jsonValue}')),
      );
      await tester.pump();
    }
  }
}
