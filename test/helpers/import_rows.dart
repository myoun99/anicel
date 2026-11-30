import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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
