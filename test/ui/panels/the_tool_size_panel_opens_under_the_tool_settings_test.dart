import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/rail_group_button.dart';

/// 🗣️the-tool-size-panel-opens-under-the-tool-settings (유저 2026-12-14,
/// 공개 기본 배치): 「툴 사이즈 패널은 왼쪽띠 도구설정 아래로」 — in the
/// factory arrangement the tool sizes are a button of their own on the
/// left strip, right under the tool settings'. ↩️They were a tab of the
/// onion's button on the right strip.
void main() {
  final settings = EditorWorkspace.railGroupId(right: false, slot: 2);
  final sizes = EditorWorkspace.railGroupId(right: false, slot: 3);
  final onion = EditorWorkspace.railGroupId(right: true, slot: 4);
  final sizeTab = find.byKey(
    const ValueKey<String>('panel-tab-${EditorWorkspace.toolSizeTabId}'),
  );

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
  }

  testWidgets('the left strip\'s third button, under the tool settings\', '
      'opens the tool sizes', (tester) async {
    await pumpApp(tester);
    final under = tester.getRect(railGroupButton(settings));
    final button = tester.getRect(railGroupButton(sizes));
    expect(button.left, under.left, reason: 'the same strip');
    expect(button.top, greaterThan(under.top), reason: 'under it');

    expect(sizeTab, findsNothing, reason: '⛔premise: it ships closed');
    await tester.tap(railGroupButton(sizes));
    await tester.pumpAndSettle();
    expect(sizeTab, findsOneWidget);
  });

  testWidgets('the onion\'s button holds no tool sizes', (tester) async {
    await pumpApp(tester);
    await tester.tap(railGroupButton(onion));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('panel-tab-onion-skin')),
      findsOneWidget,
      reason: '⛔premise: the onion\'s group is open',
    );
    expect(sizeTab, findsNothing);
  });
}
