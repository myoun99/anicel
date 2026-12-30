import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scrolls the open flyout, from its top, until its row of [keyValue] is
/// shown — a long list builds the rows it shows and no other
/// (`RowsBuiltAsSeen`), so one further off is not there to be found.
Future<void> scrollToFlyoutRow(WidgetTester tester, String keyValue) async {
  final list = find.byType(Scrollable).last;
  tester.state<ScrollableState>(list).position.jumpTo(0);
  await tester.pump();
  await tester.scrollUntilVisible(
    find.byKey(ValueKey<String>(keyValue)),
    96,
    scrollable: list,
  );
  await tester.pumpAndSettle();
}
