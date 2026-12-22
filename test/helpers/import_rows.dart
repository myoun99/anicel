import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/import/import_file_table.dart';

/// Answers 「래스터라이즈」 off for every row of the import window, which starts
/// with it on for a picture (I-233): what comes in is drawn from its file, so
/// there is a file to be kept.
Future<void> rasterizeNone(WidgetTester tester) async {
  final table = tester.widget<ImportFileTable>(find.byType(ImportFileTable));
  table.columns.singleWhere((column) => column.id == 'bake').onPick([
    for (final row in table.rows) row.path,
  ], false);
  await tester.pump();
}

/// Selects the import window's rows from [from]'s to [to]'s as the layer
/// rail selects its rows (H91): a mouse pressed on [from]'s NAME — a row's
/// cells and switch are controls, and a drag from one of them is theirs —
/// and dragged to [to]'s.
Future<void> sweepImportRows(
  WidgetTester tester, {
  required String from,
  required String to,
}) async {
  final start = tester.getCenter(
    find.byKey(ValueKey<String>('import-name-$from')),
  );
  final end = tester.getCenter(find.byKey(ValueKey<String>('import-name-$to')));
  final mouse = await tester.startGesture(
    start,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump();
  for (var step = 1; step <= 4; step += 1) {
    await mouse.moveTo(Offset.lerp(start, end, step / 4)!);
    await tester.pump();
  }
  await mouse.up();
  await tester.pump();
}
