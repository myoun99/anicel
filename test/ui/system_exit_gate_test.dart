import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// PEN-11: the Android back button never silently kills the editor — a
/// system pop lands in the exit dialog, and Cancel keeps the app alive.
/// R26 #43: the dialog only appears when the project was EDITED, and it
/// offers Save, Don't save and Cancel — F-752, in that order.
void main() {
  Future<void> makeDirty(WidgetTester tester) async {
    // Any command marks the session dirty (the history manager raises the
    // flag) — creating a drawing is the cheapest one from the toolbar.
    // The toolbar scrolls horizontally and grew a blend dropdown (R26
    // #30-1), so the button must scroll into view at the test width.
    final button = find.byKey(const ValueKey<String>('new-frame-button'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('an EDITED project: system back opens the gate with its three '
      'answers; Cancel stays', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pump();
    await makeDirty(tester);

    final popped = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(popped, isTrue, reason: 'the pop is consumed by the gate');
    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsOneWidget,
    );
    // 🗣️F-752 (유저 2026-12-26): 「다른프로툴처럼 저장/저장안함/취소」.
    final answers = tester.widget<AppConfirmDialog>(
      find.byType(AppConfirmDialog),
    ).actions;
    expect([for (final answer in answers) answer.label], [
      AppText.strings.commonSave,
      AppText.strings.commonDontSave,
      AppText.strings.commonCancel,
    ]);
    final across = [
      for (final answer in answers)
        tester.getCenter(find.byKey(answer.actionKey!)).dx,
    ];
    expect(across, [...across]..sort(), reason: 'as said, left to right');

    await tester.tap(find.byKey(const ValueKey<String>('system-exit-cancel')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsNothing,
    );
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('R26 #43: an UNEDITED project never asks — there is nothing '
      'to lose', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('system-exit-dialog')),
      findsNothing,
    );
  });
}
