import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/panel_sill.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// 🗣️I-212 (유저 2026-12-10): 「패널에서 진짜 버튼 적은데 그거 넣기위해서 한
/// 줄 차지하는게있음 … 설정버튼 안에 넣고, 이런건 문턱에 탭 아이콘의
/// 반대(일반적으로 오른쪽정렬)로」 — a tab stands its own controls on its
/// group's sill, right-aligned ahead of the group's, while it is the one
/// shown; its ⋮ lists what its panel hands it, asked at the press.
void main() {
  Widget showing(String active) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 400,
          height: 200,
          child: EditorPanelTabs(
            groupId: 'g',
            tabs: [
              for (final id in ['a', 'b'])
                EditorPanelTab(
                  id: id,
                  label: id,
                  icon: Icons.abc,
                  builder: (context) => const SizedBox(),
                  sill: (context) =>
                      SizedBox(key: ValueKey<String>('own-$id'), width: 40),
                ),
              EditorPanelTab(
                id: 'c',
                label: 'c',
                icon: Icons.abc,
                builder: (context) => const SizedBox(),
              ),
            ],
            activeTabId: active,
            onTabSelected: (_) {},
            trailing: const [
              SizedBox(key: ValueKey<String>('group'), width: 24),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('the shown tab stands its controls on the sill, at its right '
      'end ahead of the group\'s — the others\' stand when they are shown', (
    tester,
  ) async {
    await tester.pumpWidget(showing('a'));
    final own = tester.getRect(find.byKey(const ValueKey<String>('own-a')));
    final groups = tester.getRect(find.byKey(const ValueKey<String>('group')));
    expect(own.right, groups.left, reason: 'ahead of the group\'s, touching');
    expect(groups.right, 400, reason: 'right-aligned on the sill');
    expect(
      own.center.dy,
      tester.getCenter(find.byKey(const ValueKey<String>('panel-tab-a'))).dy,
      reason: 'on the sill, level with the tabs — not in the panel',
    );
    expect(find.byKey(const ValueKey<String>('own-b')), findsNothing);

    await tester.pumpWidget(showing('b'));
    expect(find.byKey(const ValueKey<String>('own-a')), findsNothing);
    expect(find.byKey(const ValueKey<String>('own-b')), findsOneWidget);

    await tester.pumpWidget(showing('c'));
    expect(find.byKey(const ValueKey<String>('own-b')), findsNothing);
    expect(
      tester.getRect(find.byKey(const ValueKey<String>('group'))).right,
      400,
      reason: 'a tab with none leaves the group\'s where it was',
    );
  });

  group('the ⋮', () {
    Future<void> pumpSill(
      WidgetTester tester, {
      required List<PanelFlyoutEntry> Function() settings,
      bool live = true,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PanelSill(
              keyValue: 'p',
              actions: const [
                SizedBox(key: ValueKey<String>('act'), width: 20),
              ],
              settings: settings,
              settingsLive: live,
            ),
          ),
        ),
      ),
    );

    AppIconButton dots(WidgetTester tester) => tester.widget<AppIconButton>(
      find.byWidgetPredicate(
        (widget) => widget is AppIconButton && widget.keyValue == 'p-settings',
      ),
    );

    testWidgets('stands after the actions in the settings glyph, and lists '
        'what it is handed as it is pressed', (tester) async {
      var asked = 0;
      await pumpSill(
        tester,
        settings: () {
          asked += 1;
          return [
            PanelFlyoutItem(
              keyValue: 'row-$asked',
              label: 'row',
              onSelected: () {},
            ),
          ];
        },
      );
      expect(asked, 0, reason: 'nothing is asked before the press');
      Rect at(String key) => tester.getRect(find.byKey(ValueKey<String>(key)));
      expect(at('act').right, lessThanOrEqualTo(at('p-settings').left));
      expect((dots(tester).icon as Icon).icon, panelSettingsGlyph);
      expect(panelSettingsGlyph, Icons.more_vert, reason: 'I-212-Q2: ⋮');

      await tester.tap(find.byKey(const ValueKey<String>('p-settings')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('row-1')), findsOneWidget);
    });

    testWidgets('stands dead where the tab has nothing to settle now — never '
        'gone', (tester) async {
      await pumpSill(tester, settings: () => const [], live: false);
      expect(dots(tester).onPressed, isNull);
    });
  });

  test('a panel that lets go takes only its own list, not one handed over '
      'after it', () {
    final menu = PanelSettingsMenu();
    final first = Object();
    final second = Object();
    final one = [const PanelFlyoutDivider()];
    final two = [const PanelFlyoutDivider(), const PanelFlyoutDivider()];
    menu.attach(first, () => one);
    menu.attach(second, () => two);
    menu.detach(first);
    expect(menu.entries(), two);
    menu.detach(second);
    expect(menu.entries(), isEmpty);
  });
}
