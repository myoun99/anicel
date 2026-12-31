import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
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
                  icon: const Icon(Icons.abc),
                  builder: (context) => const SizedBox(),
                  sill: (context) =>
                      SizedBox(key: ValueKey<String>('own-$id'), width: 40),
                ),
              EditorPanelTab(
                id: 'c',
                label: 'c',
                icon: const Icon(Icons.abc),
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

  // 🗣️I-228-Q2 (유저 2026-12-24), of the frame panels' pace and turn:
  // 「얘네는 공간부족해지면 그냥 잘려도되」.
  group('a sill that gives way', () {
    const first = ValueKey<String>('first');
    const last = ValueKey<String>('last');
    const fold = ValueKey<String>('group');
    const whole = ValueKey<String>('whole');
    const ink = Color(0xFF00FF00);
    final pressed = <Key>[];

    Future<void> pumpStrip(
      WidgetTester tester,
      double width, {
      ValueNotifier<EditorPanelTabDragData?>? inFlight,
    }) => tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => RepaintBoundary(key: whole, child: child),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 200,
              child: EditorPanelTabs(
                groupId: 'g',
                tabs: [
                  for (final id in ['a', 'b', 'c'])
                    EditorPanelTab(
                      id: id,
                      label: id,
                      icon: const Icon(Icons.abc),
                      builder: (context) => const SizedBox(),
                      sillGivesWay: true,
                      sill: (context) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final key in [first, last])
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => pressed.add(key),
                              child: ColoredBox(
                                color: ink,
                                child: SizedBox(
                                  key: key,
                                  width: 60,
                                  height: 20,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
                activeTabId: 'a',
                onTabSelected: (_) {},
                draggingTab: inFlight,
                trailing: const [SizedBox(key: fold, width: 24)],
              ),
            ),
          ),
        ),
      ),
    );

    Rect at(WidgetTester tester, Key key) => tester.getRect(find.byKey(key));
    Rect tab(WidgetTester tester, String id) =>
        at(tester, ValueKey<String>('panel-tab-$id'));

    /// Whether each of [points] shows the sill's ink.
    Future<List<bool>> inked(WidgetTester tester, List<Offset> points) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(whole),
      );
      return (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData())!;
        final row = image.width;
        image.dispose();
        return [
          for (final point in points)
            data.getUint32((point.dy.floor() * row + point.dx.floor()) * 4) ==
                0x00FF00FF,
        ];
      }))!;
    }

    setUp(pressed.clear);

    testWidgets('stands up against the group\'s button where there is room', (
      tester,
    ) async {
      await pumpStrip(tester, 400);
      expect(at(tester, last).right, at(tester, fold).left);
      expect(at(tester, fold).right, 400);
      expect(at(tester, first).size, const Size(60, 20));
      expect(
        at(tester, first).center.dy,
        moreOrLessEquals(tab(tester, 'a').center.dy, epsilon: 1),
      );
    });

    testWidgets('🚨short of room it is cut from its start — the tabs all '
        'stand, the group\'s button whole, what is by it the last to go', (
      tester,
    ) async {
      // Three tabs, the group's 24, and 90 for the sill's 120.
      await pumpStrip(tester, 3 * 32 + 90 + 24);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('panel-tab-overflow-g')),
        findsNothing,
        reason: 'no tab is folded away for it',
      );
      expect(at(tester, fold).size.width, 24, reason: 'not shown smaller');
      expect(at(tester, last).right, at(tester, fold).left);
      expect(at(tester, last).width, 60, reason: 'cut, not shown smaller');

      await tester.tapAt(at(tester, last).center);
      expect(pressed, [last]);
      // What is cut off is not there to press, nor drawn over the tabs: the
      // last tab's own press.
      final onTheLastTab =
          tab(tester, 'c').centerRight - const Offset(5, 0);
      expect(
        at(tester, first).contains(onTheLastTab),
        isTrue,
        reason: '⛔premise: laid out, it reaches over the tab',
      );
      expect(await inked(tester, [at(tester, last).center, onTheLastTab]), [
        true,
        false,
      ]);
      await tester.tapAt(onTheLastTab);
      expect(pressed, [last]);

      // With no room at all it is gone and the tabs stand.
      await pumpStrip(tester, 3 * 32 + 24);
      expect(tester.takeException(), isNull);
      expect(tab(tester, 'c').right, at(tester, fold).left);
      await tester.tapAt(tab(tester, 'c').centerRight - const Offset(5, 0));
      expect(pressed, [last]);
    });

    testWidgets('it hands its place to a tab in flight, as the group\'s '
        'does', (tester) async {
      final inFlight = ValueNotifier<EditorPanelTabDragData?>(null);
      addTearDown(inFlight.dispose);
      await pumpStrip(tester, 400, inFlight: inFlight);
      inFlight.value = const EditorPanelTabDragData(
        tabId: 'x',
        fromGroupId: 'other',
      );
      await tester.pumpAndSettle();
      for (final key in [last, fold]) {
        expect(
          tester
              .widget<AnimatedOpacity>(
                find.ancestor(
                  of: find.byKey(key),
                  matching: find.byType(AnimatedOpacity),
                ),
              )
              .opacity,
          0,
          reason: '$key',
        );
      }
      await tester.tapAt(at(tester, last).center);
      expect(pressed, isEmpty);
    });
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
