import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/drag_chip.dart';

import '../../helpers/a_hand_held.dart';
import '../../helpers/lifting_buttons.dart';
import '../../helpers/rail_group_button.dart';

/// 🚨A PANEL'S BUTTON IS WHAT ONE DRAGS (card the-strips-own-button-is-what-
/// one-drags). 🗣️F-750 ① (유저 2026-12-24): 「버튼의 띠를 드래그하는데, 그거
/// 말고 그냥 버튼을 드래그하는 방식으로 … 드래그해서 버튼밖으로 나가야
/// 드래그시작. 왜냐면 펜으로 떨리면서 클릭할떄 많을테니 … 버튼내에서
/// 펜업까지 일어나면 클릭」 · 「패널 안의 탭도 똑같이 바꿈」.
void main() {
  /// The colour and the palettes: two tabs of one group.
  const colours = EditorWorkspace.rightGroupId;
  const palette = EditorWorkspace.colorPaletteTabId;

  /// Over the drawing: nothing there takes a panel.
  const nowhere = Offset(760, 330);

  Finder body(String railId) =>
      find.byKey(ValueKey<String>('rail-group-body-$railId'));

  EditorPanelTabs tabs(WidgetTester tester) => tester.widget(
    find.descendant(of: body(colours), matching: find.byType(EditorPanelTabs)),
  );

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    if (body(colours).evaluate().isEmpty) {
      await tester.tap(railGroupButton(colours));
      await tester.pumpAndSettle();
    }
    expect(body(colours), findsOneWidget, reason: '⛔premise');
    expect(tabs(tester).activeTabId, isNot(palette), reason: '⛔premise');
  }

  /// Every group that is open, what the colours hold, and which is in front.
  String standing(WidgetTester tester) => [
    [
      for (final element in find
          .byWidgetPredicate(
            (widget) =>
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                  'rail-group-body-',
                ),
          )
          .evaluate())
        (element.widget.key! as ValueKey<String>).value,
    ],
    [for (final tab in tabs(tester).tabs) tab.id],
    tabs(tester).activeTabId,
  ].join(' | ');

  /// Pressed on [button] and trembling inside it, two pixels at a time.
  Future<TestGesture> tremble(
    WidgetTester tester,
    Finder button,
    PointerDeviceKind kind, {
    int? pointer,
  }) async {
    final hand = await tester.startGesture(
      tester.getCenter(button),
      kind: kind,
      pointer: pointer,
    );
    for (final step in const [
      Offset(2, 1),
      Offset(-3, 2),
      Offset(2, -4),
      Offset(-1, 2),
    ]) {
      await tester.pump(const Duration(milliseconds: 16));
      await hand.moveBy(step);
    }
    await tester.pump();
    expect(find.byType(DragChip), findsNothing, reason: 'inside, no drag');
    return hand;
  }

  for (final kind in const [
    PointerDeviceKind.stylus,
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
  ]) {
    testWidgets('${kind.name}: a strip\'s button', (tester) async {
      await pump(tester);
      final button = railGroupButton(colours);

      var hand = await tremble(tester, button, kind);
      await hand.up();
      await tester.pumpAndSettle();
      expect(body(colours), findsNothing, reason: 'let go of inside: a click');

      hand = await tremble(tester, button, kind);
      await hand.up();
      await tester.pumpAndSettle();
      expect(body(colours), findsOneWidget);

      final before = standing(tester);
      const drawn = 4107;
      hand = await tremble(tester, button, kind, pointer: drawn);
      await hand.moveTo(nowhere);
      await tester.pump();
      expect(find.byType(DragChip), findsOneWidget, reason: 'out of it');
      expect(
        valueControlOwnsPointer(drawn),
        isTrue,
        reason: '⛔premise: the press is the drag\'s',
      );
      await hand.up();
      await tester.pumpAndSettle();
      expect(find.byType(DragChip), findsNothing);
      // An id is handed out again: one kept would leave a later press deaf.
      expect(valueControlOwnsPointer(drawn), isFalse);
      expect(pointerDragTookAStep(drawn), isFalse);
      expect(standing(tester), before, reason: 'over nothing that takes it');

      hand = await tremble(tester, button, kind);
      await hand.moveTo(nowhere);
      await tester.pump();
      await hand.moveTo(tester.getCenter(button));
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      expect(standing(tester), before, reason: 'brought back is no click');

      hand = await tremble(tester, button, kind);
      await hand.up();
      await tester.pumpAndSettle();
      expect(body(colours), findsNothing, reason: 'and the next press is one');
    });

    testWidgets('${kind.name}: a panel\'s tab', (tester) async {
      await pump(tester);
      final tab = panelTabToLift(palette);
      final before = standing(tester);

      var hand = await tremble(tester, tab, kind);
      await hand.moveTo(nowhere);
      await tester.pump();
      expect(find.byType(DragChip), findsOneWidget, reason: 'out of it');
      await hand.up();
      await tester.pumpAndSettle();
      expect(standing(tester), before, reason: 'over nothing that takes it');

      hand = await tremble(tester, tab, kind);
      await hand.moveTo(nowhere);
      await tester.pump();
      await hand.moveTo(tester.getCenter(tab));
      await tester.pump();
      await hand.up();
      await tester.pumpAndSettle();
      expect(standing(tester), before, reason: 'brought back is no click');

      hand = await tremble(tester, tab, kind);
      await hand.up();
      await tester.pumpAndSettle();
      expect(tabs(tester).activeTabId, palette, reason: 'a click');
    });
  }

  testWidgets('a folded group\'s tab is dragged as any other: let go of over '
      'nothing, or brought back, the group stays folded', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('$colours-collapse')));
    await tester.pumpAndSettle();
    final folded = tester.getSize(body(colours)).height;
    expect(folded, lessThan(40), reason: '⛔premise');

    final before = standing(tester);

    // The tab in front as well: put down, that is the one a group opens for.
    for (final id in [palette, tabs(tester).activeTabId]) {
      final tab = panelTabToLift(id);
      for (final MapEntry(key: where, value: end) in {
        'over nothing': nowhere,
        'brought back': tester.getCenter(tab),
      }.entries) {
        final hand = await tremble(tester, tab, PointerDeviceKind.stylus);
        await hand.moveTo(nowhere);
        await tester.pump();
        expect(find.byType(DragChip), findsOneWidget, reason: '$id, $where');
        await hand.moveTo(end);
        await tester.pump();
        await hand.up();
        await tester.pumpAndSettle();
        expect(
          tester.getSize(body(colours)).height,
          folded,
          reason: '$id, $where',
        );
        expect(standing(tester), before, reason: '$id, $where');
      }
    }
  });

  testWidgets('a button held still is told by its tooltip, and dragged off '
      'before that opens none', (tester) async {
    await pump(tester);
    final button = railGroupButton(colours);
    final names = [for (final tab in tabs(tester).tabs) tab.label].join(' · ');

    var hand = await tester.startGesture(tester.getCenter(button));
    await holdPastTheLongPress(tester);
    expect(find.text(names), findsOneWidget, reason: '⛔premise');
    await hand.up();
    await tester.pumpAndSettle(const Duration(seconds: 2));

    // At its very edge: a hand's width out of it is nearer than the
    // distance a long press lets go at.
    hand = await tester.startGesture(
      tester.getRect(button).centerLeft + const Offset(1, 0),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await hand.moveBy(const Offset(-4, 0));
    await holdPastTheLongPress(tester);
    expect(find.byType(DragChip), findsOneWidget, reason: '⛔premise');
    expect(find.text(names), findsNothing);
    await hand.up();
    await tester.pumpAndSettle();
  });
}
