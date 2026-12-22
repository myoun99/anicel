// HomePage widget tests — the cut rename window.
// Split from widget_test.dart (2026-09-04) so the suite runs across
// isolates; the shared probes live in helpers/home_page_probes.dart.
import 'helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/models/cut_id.dart';

import 'helpers/home_page_probes.dart';
import 'helpers/app_icon_button_probe.dart';

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  testWidgets('opens and cancels rename cut dialog without mutation', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());

    await openRenameCutDialog(tester);

    expect(
      find.byKey(const ValueKey<String>('rename-cut-dialog')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('rename-cut-text-field')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(const ValueKey<String>('rename-cut-text-field')),
          )
          .controller
          ?.text,
      '1',
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('rename-cut-text-field')),
      'Canceled Cut',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('rename-cut-cancel-button')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('rename-cut-dialog')),
      findsNothing,
    );
    await expectCutName(tester, 'default-cut-1', '1');
    await expectCutsNamed(tester, 'Canceled Cut', 0);
    await expectActiveCutName(tester, '1');
  });

  testWidgets('renames active cut and supports undo and redo', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());

    await renameActiveCut(tester, 'Scene A');

    await expectCutName(tester, 'default-cut-1', 'Scene A');
    await expectCutsNamed(tester, '1', 0);
    await expectActiveCutName(tester, 'Scene A');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));

    await tapUndoButton(tester);

    await expectCutName(tester, 'default-cut-1', '1');
    await expectCutsNamed(tester, 'Scene A', 0);
    await expectActiveCutName(tester, '1');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));

    await tapRedoButton(tester);

    await expectCutName(tester, 'default-cut-1', 'Scene A');
    await expectCutsNamed(tester, '1', 0);
    await expectActiveCutName(tester, 'Scene A');
    expect(await activeCutIdOf(tester), const CutId('default-cut-1'));
  });

  // 🗣️F-291 (유저 2026-10-28): 「컷 대상으로 한 이름편집에서 신이란 항목을
  // 위에 둬서 거기서도 편집가능 … 텍스트 선택된상태는 지금처럼 컷의 이름에
  // 가도록. 신은 그리고 이름 비울수있음」.
  testWidgets('the rename window holds the cut\'s scene over its name — the '
      'name keeps the focus and its selection — and both land as ONE undo '
      'step; the scene empties', (WidgetTester tester) async {
    await tester.pumpWidget(const AnicelApp());
    const sceneKey = ValueKey<String>('rename-cut-scene-field');
    const nameKey = ValueKey<String>('rename-cut-text-field');
    const confirmKey = ValueKey<String>('rename-cut-confirm-button');

    await openRenameCutDialog(tester);
    expect(
      tester.getTopLeft(find.byKey(sceneKey)).dy,
      lessThan(tester.getTopLeft(find.byKey(nameKey)).dy),
      reason: 'over the name',
    );
    final name = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(nameKey),
        matching: find.byType(EditableText),
      ),
    );
    expect(name.focusNode.hasFocus, isTrue);
    expect(
      name.controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 1),
      reason: 'the name, 「1」, selected',
    );

    await tester.enterText(find.byKey(sceneKey), 'S2');
    await tester.enterText(find.byKey(nameKey), 'C9');
    await tester.tap(find.byKey(confirmKey));
    await tester.pumpAndSettle();
    await showTimelinePanel(tester);
    await expectActiveCutName(tester, 'C9');
    expect(activeCutSceneOf(tester), 'S2');

    await tapUndoButton(tester);
    await expectActiveCutName(tester, '1');
    expect(activeCutSceneOf(tester), isEmpty, reason: 'ONE step');
    await tapRedoButton(tester);

    await openRenameCutDialog(tester);
    expect(
      tester.widget<TextField>(find.byKey(sceneKey)).controller!.text,
      'S2',
    );
    await tester.enterText(find.byKey(sceneKey), '');
    await tester.tap(find.byKey(confirmKey));
    await tester.pumpAndSettle();
    expect(activeCutSceneOf(tester), isEmpty);
    await expectActiveCutName(tester, 'C9');
  });

  testWidgets('ignores empty rename cut input', (WidgetTester tester) async {
    await tester.pumpWidget(const AnicelApp());

    await renameActiveCut(tester, '   ');

    await expectCutName(tester, 'default-cut-1', '1');
    await expectActiveCutName(tester, '1');
    final undoButton = tester.appIconButton(
      find.byKey(const ValueKey<String>('undo-button')),
    );
    expect(undoButton.onPressed, isNull);
  });

  testWidgets('allows duplicate cut names without merging cuts', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const AnicelApp());
    final second = await createSecondCut(tester);

    await renameActiveCut(tester, '1');

    await expectCutsNamed(tester, '1', 2);
    await expectCutExists(tester, 'default-cut-1', exists: true);
    await expectCutExists(tester, second, exists: true);
    await expectActiveCutName(tester, '1');
    expect(find.textContaining('already'), findsNothing);
    expect(find.textContaining('duplicate'), findsNothing);
  });
}
