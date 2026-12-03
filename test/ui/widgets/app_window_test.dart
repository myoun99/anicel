// THE ONE WINDOW SHELL: THE TITLE AND CLOSE, A TAB STRIP WHERE ONLY AN
// UNSELECTED, ENABLED TAB ANSWERS, AND A FOOTER WHERE A NULL ACTION IS DEAD.
//
// No test named this widget (audit 2026-09-03) although every dialog in
// the app is it. These pins drive the chrome itself, not a dialog built
// on it.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

void main() {
  Future<List<String>> pump(WidgetTester tester) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppWindow(
            title: 'Window under test',
            titleIcon: Icons.tune,
            windowKey: const ValueKey<String>('window-under-test'),
            onClose: () => events.add('close'),
            tabs: [
              AppWindowTab(
                label: 'First',
                tabKey: const ValueKey<String>('tab-first'),
                onSelected: () => events.add('first'),
              ),
              AppWindowTab(
                label: 'Second',
                tabKey: const ValueKey<String>('tab-second'),
                onSelected: () => events.add('second'),
              ),
              AppWindowTab(
                label: 'Locked',
                tabKey: const ValueKey<String>('tab-locked'),
                enabled: false,
                onSelected: () => events.add('locked'),
              ),
            ],
            selectedTab: 0,
            actions: [
              AppWindowAction(
                label: 'Cancel',
                actionKey: const ValueKey<String>('action-cancel'),
                onPressed: () => events.add('cancel'),
              ),
              const AppWindowAction(
                label: 'Never',
                actionKey: ValueKey<String>('action-never'),
                onPressed: null,
              ),
              AppWindowAction(
                label: 'Apply',
                actionKey: const ValueKey<String>('action-apply'),
                emphasis: AppWindowActionEmphasis.primary,
                onPressed: () => events.add('apply'),
              ),
            ],
            body: const Text('the body'),
          ),
        ),
      ),
    );
    return events;
  }

  testWidgets('the chrome shows the title and the body, and close closes', (
    tester,
  ) async {
    final events = await pump(tester);
    expect(find.text('Window under test'), findsOneWidget);
    expect(find.text('the body'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('app-window-close')));
    expect(events, ['close']);
  });

  testWidgets('only an unselected, enabled tab answers a tap', (tester) async {
    final events = await pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('tab-first')));
    await tester.tap(find.byKey(const ValueKey<String>('tab-locked')));
    await tester.tap(find.byKey(const ValueKey<String>('tab-second')));
    await tester.pump();
    expect(events, ['second']);
  });

  testWidgets('a footer action fires, and a null one is dead', (tester) async {
    final events = await pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('action-never')));
    await tester.tap(find.byKey(const ValueKey<String>('action-cancel')));
    await tester.tap(find.byKey(const ValueKey<String>('action-apply')));
    await tester.pump();
    expect(events, ['cancel', 'apply']);
  });

  testWidgets('an action that names its consequence wears it as a tooltip, '
      'and one that does not wears none', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppWindow(
            title: 'Window under test',
            titleIcon: Icons.tune,
            onClose: () {},
            actions: [
              AppWindowAction(
                label: 'Plain',
                actionKey: const ValueKey<String>('action-plain'),
                onPressed: () {},
              ),
              AppWindowAction(
                label: 'Told',
                actionKey: const ValueKey<String>('action-told'),
                tooltip: 'what it costs',
                onPressed: () {},
              ),
            ],
            body: const Text('the body'),
          ),
        ),
      ),
    );
    String? tipOf(String key) => tester
        .widgetList<AppTooltip>(
          find.ancestor(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.byType(AppTooltip),
          ),
        )
        .map((tip) => tip.message)
        .firstOrNull;

    expect(tipOf('action-told'), 'what it costs');
    expect(tipOf('action-plain'), isNull);
  });

  // F-337 (유저 2026-10-10): 「익스포트/임포트 창이 너무 큼. 앱 화면의
  // 절반정도로」 — by area (F-337-Q1, 유저 2026-10-13: 「면적얘기야」), and
  // two thirds of it (F-337-Q2, the same day: 「2/3정도 면적으로」).
  group('a share of the screen', () {
    test('two thirds by area — each side √⅔ of the screen\'s', () {
      expect(AppWindow.screenAreaShare, 2 / 3);
      final share = AppWindow.screenShare(
        const BoxConstraints(maxWidth: 1920, maxHeight: 1200),
      );
      expect(share.width, closeTo(1567.7, 0.1));
      expect(share.height, closeTo(979.8, 0.1));
      expect(share.width * share.height, closeTo(1920 * 1200 * 2 / 3, 1));
    });

    test('a window\'s least wins over its share', () {
      final share = AppWindow.screenShare(
        const BoxConstraints(maxWidth: 1200, maxHeight: 720),
        least: const Size(1018, 600),
      );
      expect((share.width, share.height), (1018.0, 600.0));
    });

    test('a part of each side, for a window sized against the share — and '
        'the least still wins over it (F-644)', () {
      const screen = BoxConstraints(maxWidth: 1920, maxHeight: 1200);
      const sides = (width: 1 / 2, height: 2 / 3);
      final whole = AppWindow.screenShare(screen);
      final part = AppWindow.screenShare(screen, sides: sides);
      expect(part.width, closeTo(whole.width / 2, 0.01));
      expect(part.height, closeTo(whole.height * 2 / 3, 0.01));
      final floored = AppWindow.screenShare(
        screen,
        least: const Size(1018, 600),
        sides: sides,
      );
      expect((floored.width, floored.height), (1018.0, part.height));
    });

    test('never more than the room the dialog leaves, least or not', () {
      final share = AppWindow.screenShare(
        const BoxConstraints(maxWidth: 1000, maxHeight: 640),
        least: const Size(1018, 600),
      );
      expect(
        (share.width, share.height),
        (920.0, 576.0),
        reason: 'the screen less the dialog\'s own inset, 80 by 64',
      );
    });
  });

  testWidgets('🗣️시안 ③: a second confirm is the quiet well washed with the '
      'accent, its word bold — and dead like the rest when it has nothing '
      'to do', (tester) async {
    Future<ButtonStyle> styleOf(VoidCallback? onPressed) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppWindow(
              title: 'Window under test',
              titleIcon: Icons.tune,
              onClose: () {},
              actions: [
                AppWindowAction(
                  label: 'All',
                  actionKey: const ValueKey<String>('action-all'),
                  emphasis: AppWindowActionEmphasis.second,
                  onPressed: onPressed,
                ),
              ],
              body: const Text('the body'),
            ),
          ),
        ),
      );
      return tester
          .widget<TextButton>(find.byKey(const ValueKey<String>('action-all')))
          .style!;
    }

    final style = await styleOf(() {});
    final scheme = Theme.of(
      tester.element(find.byKey(const ValueKey<String>('action-all'))),
    ).colorScheme;
    expect(
      style.backgroundColor?.resolve({}),
      AppWindowActionButton.secondFill(scheme),
    );
    expect(
      AppWindowActionButton.secondFill(scheme),
      isNot(scheme.surfaceContainerLowest),
      reason: 'the wash shows on the quiet well',
    );
    expect(style.textStyle?.resolve({})?.fontWeight, FontWeight.w700);
    await styleOf(null);
    expect(
      tester
          .widget<TextButton>(find.byKey(const ValueKey<String>('action-all')))
          .onPressed,
      isNull,
    );
  });

  // 🗣️F-638 (유저 2026-12-03): 「편집버튼 편집창, 바로 포커스가 적용에
  // 가있어서 엔터로 바로 적용가능하게 … 다른 모든 창 이걸 기본으로. 그때 말한
  // 닫기창만 예외인건 그대로.」 — every window, by the shell's default; the
  // confirm windows' own cases (the 닫기 창, a red answer) are
  // a_message_window_keeps_the_keyboard_on_its_buttons_test's.
  group('a window opens with the keyboard on its yes', () {
    Future<List<String>> pumpWindow(
      WidgetTester tester, {
      Widget body = const Text('the body'),
      bool opensOnItsYes = true,
      bool spread = false,
    }) async {
      final events = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AppWindow(
              title: 'Window under test',
              opensOnItsYes: opensOnItsYes,
              leadingActions: [
                if (spread)
                  AppWindowAction(
                    label: 'Reset',
                    onPressed: () => events.add('reset'),
                  ),
              ],
              actions: [
                AppWindowAction(
                  label: 'Cancel',
                  onPressed: () => events.add('cancel'),
                ),
                AppWindowAction(
                  label: 'Apply',
                  emphasis: AppWindowActionEmphasis.primary,
                  onPressed: () => events.add('apply'),
                ),
              ],
              body: body,
            ),
          ),
        ),
      );
      await tester.pump();
      return events;
    }

    for (final spread in [false, true]) {
      testWidgets('Enter applies, no Tab first'
          '${spread ? ' — a spread footer too' : ''}', (tester) async {
        final events = await pumpWindow(tester, spread: spread);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(events, ['apply']);
      });
    }

    testWidgets('a field the body focuses keeps the keyboard', (tester) async {
      final events = await pumpWindow(
        tester,
        body: const TextField(
          key: ValueKey<String>('the-field'),
          autofocus: true,
        ),
      );
      expect(
        tester.binding.focusManager.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<TextField>()
            ?.key,
        const ValueKey<String>('the-field'),
        reason: 'the field, not Apply',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(events, isEmpty, reason: 'its Enter is the field\'s');
    });

    testWidgets('one that must be a press opens on nothing', (tester) async {
      final events = await pumpWindow(tester, opensOnItsYes: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(events, isEmpty);
    });
  });
}
