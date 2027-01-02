import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/link_window.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

/// 검증/메인PC 2027-01-02 (card a-windows-list-bar-covers-the-ends-of-short-
/// lines): the window that asks which drawing to link listed 「2・A'・1」 with
/// its bar over the last letter.
void main() {
  Widget confirm(List<String> lines) => AppConfirmDialog(
    title: 'Title',
    message: 'Message',
    details: [NoticeDetails(lines, open: true)],
    actions: [AppWindowAction(label: 'OK', onPressed: () {})],
  );
  Widget linked(List<String> lines) =>
      LinkWindow(kind: LinkKind.link, targets: lines, action: null);

  Future<void> pump(WidgetTester tester, Widget window) async {
    await tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(body: window),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (name, window) in [
    ('the confirm window', confirm),
    ('the link window', linked),
  ]) {
    for (final (lines: what, line: line, count: count) in [
      (lines: 'short lines', line: "2・A'・1", count: 40),
      (lines: 'a short line alone', line: "2・A'・1", count: 1),
      (lines: 'long lines', line: 'a name as long as it can be ' * 8, count: 9),
    ]) {
      testWidgets('🚨$name lists $what whole, its one bar beside them', (
        tester,
      ) async {
        await pump(tester, window([for (var n = 0; n < count; n += 1) line]));

        final bar = find.byType(AppScrollbar);
        expect(bar, findsOneWidget, reason: 'and none laid over the lines');
        final lane = tester.getRect(bar);
        // The window as it is drawn: the widget is the screen it stands on.
        final box = find
            .descendant(of: find.byType(Dialog), matching: find.byType(Column))
            .first;
        final said = find.text(line);
        expect(said, findsNWidgets(count));
        for (final text in said.evaluate()) {
          final right = tester.getRect(find.byWidget(text.widget)).right;
          expect(right, lessThanOrEqualTo(lane.left));
        }
        expect(
          lane.right,
          tester.getRect(box).right - AppWindow.defaultBodyPadding.right,
          reason: 'at the window\'s side',
        );
      });
    }
  }
}
