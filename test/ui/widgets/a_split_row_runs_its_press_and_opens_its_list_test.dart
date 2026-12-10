import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/settings_flyout.dart' show hoverFlyoutRow;

/// 🗣️F-670-Q1 (유저 2026-12-09): 「최종적으로 우클릭에서 칸 나누자. 마커
/// 버튼 왼쪽이 마커 찎는거고 오른쪽 누르면 리스트열려서 찍을 색 고르게?
/// 프레임알약이랑 완전통일이란느낌」 — a row with a press of its own and a
/// second level is SPLIT ([PanelFlyoutItem.splits]): its body runs the
/// press, its ▸ end opens the level, at every depth of the list; dark, its
/// end opens nothing, as the pill's caret beside a dark button.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  /// The live presses above [opener] — the hit areas that would answer a
  /// tap on it.
  Iterable<InkWell> pressesAbove(WidgetTester tester, String opener) => tester
      .widgetList<InkWell>(
        find.ancestor(of: key(opener), matching: find.byType(InkWell)),
      )
      .where((ink) => ink.onTap != null);

  testWidgets('its body runs its press, its end opens its level — at the '
      'top of the list and a level down; dark, its end opens nothing', (
    tester,
  ) async {
    final heard = <String>[];
    PanelFlyoutItem split(String name, {bool enabled = true}) =>
        PanelFlyoutItem(
          keyValue: name,
          label: name,
          enabled: enabled,
          onSelected: () => heard.add('$name pressed'),
          submenuBuilder: () => [
            PanelFlyoutItem(
              keyValue: '$name-child',
              label: '$name child',
              onSelected: () => heard.add('$name child picked'),
            ),
          ],
        );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: PanelFlyoutButton(
              key: const ValueKey<String>('flyout-under-test'),
              label: 'Test',
              entriesBuilder: () => [
                split('split'),
                split('dark', enabled: false),
                PanelFlyoutItem(
                  keyValue: 'parent',
                  label: 'parent',
                  submenuBuilder: () => [split('deep')],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(key('flyout-under-test'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(
      find.descendant(
        of: key('split'),
        matching: find.byIcon(Icons.chevron_right),
      ),
      findsOneWidget,
      reason: 'one ▸, at its end',
    );
    await tester.tap(find.text('split'));
    await tester.pumpAndSettle();
    expect(heard, ['split pressed'], reason: 'the body is the press');
    expect(key('split'), findsNothing, reason: 'and it closed the list');

    await open();
    await tester.tap(key('split-opener'));
    await tester.pumpAndSettle();
    await tester.tap(key('split-child'));
    await tester.pumpAndSettle();
    expect(heard, ['split pressed', 'split child picked']);

    // Dark: neither a hover nor a press opens its level.
    await open();
    expect(
      pressesAbove(tester, 'dark-opener'),
      isEmpty,
      reason: 'a dark end takes no press',
    );
    expect(pressesAbove(tester, 'split-opener'), isNotEmpty);
    await hoverFlyoutRow(tester, 'dark');
    expect(key('dark-child'), findsNothing, reason: 'no hover opens it');
    await tester.tap(key('dark-opener'));
    await tester.pumpAndSettle();
    expect(key('dark-child'), findsNothing);

    // A level down, the same row.
    await hoverFlyoutRow(tester, 'parent');
    await tester.tap(find.text('deep'));
    await tester.pumpAndSettle();
    expect(heard.last, 'deep pressed');
    expect(key('deep'), findsNothing, reason: 'the press closed the list');
    await open();
    await hoverFlyoutRow(tester, 'parent');
    await tester.tap(key('deep-opener'));
    await tester.pumpAndSettle();
    await tester.tap(key('deep-child'));
    await tester.pumpAndSettle();
    expect(heard.last, 'deep child picked');
  });
}
