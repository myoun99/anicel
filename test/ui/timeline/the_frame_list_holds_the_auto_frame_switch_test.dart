import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/timeline/timeline_bar_menus.dart';
import 'package:anicel/src/ui/timeline/timeline_pill_buttons.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart' show PillNameCell;
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../flyout_test_helpers.dart' show noScreen;

/// 🗣️F-732 (유저 2026-12-20): 「타임라인 프레임 알약 버튼 최대한 간소화 전략.
/// 자주 안쓰는 프레임 자동생성버튼, 중간나누기 마크 자동추가 버튼을 프레임 버튼
/// 안으로」 — on both panels' bars, one list.
///
/// ↩️F-61 (유저): 「프레임 자동생성 버튼 … 프레임 알약 안, 중간나누기 버튼
/// 오른쪽에 두도록. 기존 잔재는 삭제」, kept there by I-58-Q1: 「토글은 지금
/// 자리, 새 버튼만 ● 오른쪽」.
void main() {
  setUp(() => AppInput.settings.value = const AppInputSettings());
  tearDown(() => AppInput.settings.value = const AppInputSettings());

  const theSwitch = ValueKey<String>('auto-frame-toggle-button');

  Future<void> pumpEditor(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
  }

  final theList = find.descendant(
    of: find.byType(TimelineActionToolbar),
    matching: find.byWidgetPredicate(
      (w) => w is PillNameCell && w.keyValue == 'timeline-frame-menu-button',
    ),
  );

  Future<void> open(WidgetTester tester) async {
    await tester.ensureVisible(theList);
    await tester.pumpAndSettle();
    await tester.tap(theList);
    await tester.pumpAndSettle();
  }

  bool dotInTheList(WidgetTester tester) => tester
      .widget<BooleanDot>(
        find.descendant(
          of: find.byKey(theSwitch),
          matching: find.byType(BooleanDot),
        ),
      )
      .value;

  test('the two end the 「프레임」 list on both panels, and neither pill holds '
      'a button of them', () {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    for (final panel in [
      TimelineToolbarPanelContext(session),
      StoryboardToolbarPanelContext(session),
    ]) {
      final rows = flyoutRowsOf(
        TimelineBarMenus(session: session, panel: panel).frame(noScreen),
      );
      expect([for (final row in rows) row.keyValue], [
        'select-row-span-button',
        'strip-leading-zeros-button',
        'auto-frame-toggle-button',
        'mark-every-button',
      ], reason: '$panel');

      final buttons = TimelinePillButtons(
        session: session,
        panel: panel,
      ).frameMakeButtons();
      expect([for (final button in buttons) button.row.keyValue], [
        'new-frame-button',
        'blank-exposure-button',
        'toggle-mark-one-button',
        'toggle-mark-button',
        'block-marker-button',
      ], reason: '$panel');
    }
  });

  testWidgets('pressing it flips the setting and closes the list, and the '
      'list opened again says so', (tester) async {
    await pumpEditor(tester);
    expect(
      AppInput.settings.value.autoCreateFrameOnDraw,
      isFalse,
      reason: 'the premise: OFF is the default this feature ships with',
    );

    await open(tester);
    expect(dotInTheList(tester), isFalse);
    await tester.tap(find.byKey(theSwitch));
    await tester.pumpAndSettle();
    expect(AppInput.settings.value.autoCreateFrameOnDraw, isTrue);
    expect(find.byKey(theSwitch), findsNothing, reason: 'as every row does');

    await open(tester);
    expect(dotInTheList(tester), isTrue);
    await tester.tap(find.byKey(theSwitch));
    await tester.pumpAndSettle();
    expect(AppInput.settings.value.autoCreateFrameOnDraw, isFalse);
  });

  // 「기존 잔재는 삭제」 — the switch it replaced is gone, not hidden.
  testWidgets('the brush panel no longer offers it', (tester) async {
    await pumpEditor(tester);
    expect(
      find.byKey(const ValueKey<String>('brush-auto-create-frame-switch')),
      findsNothing,
    );
  });
}
