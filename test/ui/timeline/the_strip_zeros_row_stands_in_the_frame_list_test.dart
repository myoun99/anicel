import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// 🗣️I-206 (유저 2026-12-09): 「타임라인쪽 프레임 버튼에 들어가는 새 버튼. 0
/// 제거 버튼」, and (12-10) 「프레임 알약이 아니라 프레임이라는 이름의 버튼
/// 안에 리스트로 넣으란얘기임」 — a row of the 「프레임」 button's list, its
/// key, and the link notice a name already held asks before it is written.
void main() {
  Future<EditorSessionManager> pumpEditor(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  final frameGroup = find.descendant(
    of: find.byType(TimelineActionToolbar),
    matching: find.byKey(
      const ValueKey<String>('timeline-toolbar-frame-group'),
    ),
  );

  final frameList = find.descendant(
    of: frameGroup,
    matching: find.byWidgetPredicate(
      (w) => w is PillNameCell && w.keyValue == 'timeline-frame-menu-button',
    ),
  );

  const rowKey = 'strip-leading-zeros-button';

  /// The row as the 「프레임」 button's list would open it now.
  PanelFlyoutItem row(WidgetTester tester) => flyoutRowsOf(
    tester.widget<PillNameCell>(frameList).entriesBuilder!(),
  ).singleWhere((row) => row.keyValue == rowKey);

  final notice = find.byKey(
    const ValueKey<String>('frame-name-conflict-dialog'),
  );

  /// A drawing named [name] at [index] on the active row.
  void drawn(EditorSessionManager s, int index, String name) {
    s.selectFrameIndex(index);
    s.createDrawingAtCurrentFrame();
    expect(s.frameVerbs.renameSelectedFrame(name), isNull, reason: '⛔전제');
  }

  String? nameAt(EditorSessionManager s, int index) =>
      s.frameVerbs.celForLayer(s.activeLayer!, index)?.name;

  /// The list opened and the row picked from it, as a hand picks it.
  Future<void> press(WidgetTester tester) async {
    await tester.ensureVisible(frameList);
    await tester.tap(frameList);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>(rowKey)));
    await tester.pumpAndSettle();
  }

  testWidgets('it is a row of the list, and the pill holds no button of it',
      (tester) async {
    await pumpEditor(tester);
    expect(row(tester).label, isNotEmpty);
    expect(
      find.descendant(
        of: frameGroup,
        matching: find.byWidgetPredicate(
          (w) => w is AppIconButton && w.keyValue == rowKey,
        ),
      ),
      findsNothing,
      reason: '「프레임 알약이 아니라」',
    );
  });

  testWidgets('it lights with a drawing under the playhead and darkens on '
      'an empty cell', (tester) async {
    final s = await pumpEditor(tester);
    drawn(s, 0, '0001');

    s.selectFrameIndex(6);
    await tester.pumpAndSettle();
    expect(row(tester).enabled, isFalse, reason: 'an empty cell');
    s.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(row(tester).enabled, isTrue, reason: 'a drawing');
  });

  // ⚠️What only THIS row answers: from a drawing's row onto its synced
  // attach row, the cel under the playhead is shown either way — the
  // mirror's names are its base's (UI-R24 #2).
  testWidgets("it darkens on a synced attach row's cel, and lights again on "
      "its base's", (tester) async {
    final s = await pumpEditor(tester);
    drawn(s, 0, '0001');
    final base = s.activeLayerId!;
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final mirror = s.activeLayerId!;
    s.selectLayer(base);
    s.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(row(tester).enabled, isTrue, reason: "⛔전제: the base's drawing");

    s.selectLayer(mirror);
    await tester.pumpAndSettle();
    expect(row(tester).enabled, isFalse);
    s.selectLayer(base);
    await tester.pumpAndSettle();
    expect(row(tester).enabled, isTrue);
  });

  testWidgets('picked, the drawing under the playhead reads its name '
      'without the zeros before its number', (tester) async {
    final s = await pumpEditor(tester);
    drawn(s, 0, '0010');
    await tester.pumpAndSettle();

    await press(tester);

    expect(notice, findsNothing, reason: 'nothing to ask');
    expect(nameAt(s, 0), '10');
  });

  testWidgets('a name another drawing holds asks first: 링크 joins the two, '
      'cancel writes nothing', (tester) async {
    final s = await pumpEditor(tester);
    drawn(s, 0, '1');
    drawn(s, 1, '01');
    await tester.pumpAndSettle();

    await press(tester);
    expect(notice, findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('frame-name-conflict-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(nameAt(s, 1), '01', reason: 'declined: nothing written');

    await press(tester);
    expect(notice, findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('frame-name-conflict-link-button')),
    );
    await tester.pumpAndSettle();

    expect(nameAt(s, 1), '1');
    expect(
      s.frameVerbs.celForLayer(s.activeLayer!, 1)!.id,
      s.frameVerbs.celForLayer(s.activeLayer!, 0)!.id,
      reason: 'one drawing, shown twice',
    );
  });

  testWidgets('a key recorded for it presses it', (tester) async {
    final s = await pumpEditor(tester);
    drawn(s, 0, '0001');
    EditorShortcutScope.peek(
      tester.element(find.byType(EditorWorkspace)),
    )!.setActivators(EditorActionIds.frameStripLeadingZeros, const [
      SingleActivator(LogicalKeyboardKey.keyK),
    ]);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.pumpAndSettle();

    expect(nameAt(s, 0), '1');
  });
}
