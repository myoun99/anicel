import 'dart:math' as math;

import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/text_finders.dart';

/// 🗣️R9-rest, 유저 2026-10-06 of the text tool's 「선택된 텍스트」 list:
/// 「거기서 다른 텍스트 선택할수있게 리스트 고르는. 팝오버로 리스트
/// 고를수있게하고. 텍스트의 이름은 그냥 텍스트 글자대로. 그리고 옆에
/// 삭제버튼 있고」 — and of the drawing made from it, a delete on every row:
/// 「1 ok」.
///
/// The list is the app's one picker (F-230), so what it lacked went INTO it
/// rather than round it: a row can carry small commands of its own at its
/// end ([PanelFlyoutRowAction]) — several since the shortcut presets'
/// rename and duplicate came beside their delete (I-107-Q3) — and a name
/// as long as its owner likes stays on one line.
void main() {
  const opener = ValueKey<String>('flyout-under-test');

  Future<void> pumpList(
    WidgetTester tester,
    List<PanelFlyoutEntry> Function() entries,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: PanelFlyoutButton(
              key: opener,
              label: 'Texts',
              entriesBuilder: entries,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(opener));
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));

  testWidgets('🚨the command at a row\'s end is pressed INSTEAD of the row: '
      'the list closes, the command runs, and the row is not chosen', (
    tester,
  ) async {
    final heard = <String>[];
    await pumpList(
      tester,
      () => [
        PanelFlyoutItem(
          keyValue: 'row-a',
          label: 'a',
          onSelected: () => heard.add('chose a'),
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-a-delete',
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              does: PanelFlyoutActionDoes.deletes,
              onPressed: () => heard.add('deleted a'),
            ),
          ],
        ),
        PanelFlyoutItem(
          keyValue: 'row-b',
          label: 'b',
          onSelected: () => heard.add('chose b'),
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-b-delete',
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              does: PanelFlyoutActionDoes.deletes,
              onPressed: () => heard.add('deleted b'),
            ),
          ],
        ),
      ],
    );
    expect(key('row-b-delete'), findsOneWidget, reason: '⛔fixture');

    await tester.tap(key('row-b-delete'));
    await tester.pumpAndSettle();

    expect(heard, ['deleted b']);
    expect(key('row-b'), findsNothing, reason: 'the list closed');
  });

  // 🗣️I-224-Q1 (유저 2026-12-16): 「리스트안 리스트식으로 ae처럼」 — the Fx
  // list's device plugins went one level down, each with its delete. The
  // level was answered, as a command answers the list (showPanelFlyout's
  // onDismissed): it tells no close with nothing chosen.
  testWidgets('one level down too: the command is drawn, pressed INSTEAD of '
      'its row, and the list and its level close', (tester) async {
    final heard = <String>[];
    await pumpList(
      tester,
      () => [
        PanelFlyoutItem(
          keyValue: 'level',
          label: 'Level',
          onSubmenuDismissed: () => heard.add('the level closed unanswered'),
          submenuBuilder: () => [
            PanelFlyoutItem(
              keyValue: 'row-a',
              label: 'a',
              onSelected: () => heard.add('chose a'),
              actions: [
                PanelFlyoutRowAction(
                  keyValue: 'row-a-delete',
                  icon: Icons.delete_outline,
                  tooltip: 'Delete',
                  does: PanelFlyoutActionDoes.deletes,
                  onPressed: () => heard.add('deleted a'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.tap(key('level'));
    await tester.pumpAndSettle();
    expect(key('row-a'), findsOneWidget, reason: '⛔fixture: the level open');
    expect(key('row-a-delete'), findsOneWidget);

    await tester.tap(key('row-a-delete'));
    await tester.pumpAndSettle();

    expect(heard, ['deleted a']);
    expect(key('row-a'), findsNothing, reason: 'the level closed');
    expect(key('level'), findsNothing, reason: 'the list closed');

    await tester.tap(find.byKey(opener));
    await tester.pumpAndSettle();
    await tester.tap(key('level'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(
      heard,
      ['deleted a', 'the level closed unanswered'],
      reason: '⛔fixture: a level closed with nothing chosen tells it',
    );
  });

  testWidgets('a row carries several commands at its end, in the order it '
      'gives them — each pressed alone, instead of the row', (tester) async {
    final heard = <String>[];
    PanelFlyoutRowAction command(String name) => PanelFlyoutRowAction(
      keyValue: 'row-a-$name',
      icon: switch (name) {
        'rename' => Icons.edit_outlined,
        'copy' => Icons.content_copy,
        _ => Icons.delete_outline,
      },
      tooltip: name,
      onPressed: () => heard.add(name),
    );
    final entries = [
      PanelFlyoutItem(
        keyValue: 'row-a',
        label: 'a',
        onSelected: () => heard.add('chose a'),
        actions: [command('rename'), command('copy'), command('delete')],
      ),
    ];
    await pumpList(tester, () => entries);

    final [rename, copy, delete] = [
      for (final name in ['rename', 'copy', 'delete'])
        tester.getRect(key('row-a-$name')),
    ];
    expect(rename.right, lessThanOrEqualTo(copy.left));
    expect(copy.right, lessThanOrEqualTo(delete.left));
    expect(
      tester.getRect(key('row-a-delete')).right,
      lessThanOrEqualTo(tester.getRect(key('row-a')).right),
    );

    await tester.tap(key('row-a-copy'));
    await tester.pumpAndSettle();
    expect(heard, ['copy']);

    await tester.tap(find.byKey(opener));
    await tester.pumpAndSettle();
    await tester.tap(key('row-a-rename'));
    await tester.pumpAndSettle();
    expect(heard, ['copy', 'rename']);
  });

  testWidgets('a press on the ROW chooses it, and its command is not run', (
    tester,
  ) async {
    final heard = <String>[];
    await pumpList(
      tester,
      () => [
        PanelFlyoutItem(
          keyValue: 'row-a',
          label: 'a',
          onSelected: () => heard.add('chose a'),
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-a-delete',
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              onPressed: () => heard.add('deleted a'),
            ),
          ],
        ),
      ],
    );

    // Where the row's own name is, well clear of the button at its end.
    await tester.tapAt(tester.getTopLeft(key('row-a')) + const Offset(24, 16));
    await tester.pumpAndSettle();

    expect(heard, ['chose a']);
  });

  testWidgets('the command runs AFTER the list has closed: nothing is left '
      'to go back from', (tester) async {
    bool? listStillOpen;
    await pumpList(
      tester,
      () => [
        PanelFlyoutItem(
          keyValue: 'row-a',
          label: 'a',
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-a-delete',
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              // The list is a route over the page: while it is open there
              // is one to pop.
              onPressed: () => listStillOpen = tester
                  .state<NavigatorState>(find.byType(Navigator))
                  .canPop(),
            ),
          ],
        ),
      ],
    );
    expect(
      tester.state<NavigatorState>(find.byType(Navigator)).canPop(),
      isTrue,
      reason: '⛔fixture: the open list is a route',
    );

    await tester.tap(key('row-a-delete'));
    await tester.pumpAndSettle();

    expect(listStillOpen, isFalse);
  });

  testWidgets('a command that DELETES wears the app\'s delete red; one that '
      'does not wears the row\'s ink', (tester) async {
    await pumpList(
      tester,
      () => [
        PanelFlyoutItem(
          keyValue: 'row-a',
          label: 'a',
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-a-delete',
              icon: Icons.delete_outline,
              tooltip: 'Delete',
              does: PanelFlyoutActionDoes.deletes,
              onPressed: () {},
            ),
          ],
        ),
        PanelFlyoutItem(
          keyValue: 'row-b',
          label: 'b',
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'row-b-rename',
              icon: Icons.edit_outlined,
              tooltip: 'Rename',
              onPressed: () {},
            ),
          ],
        ),
      ],
    );

    IconButtonReading glyph(String button) => tester.iconButtonIn(key(button));

    expect(
      (glyph('row-a-delete').icon, glyph('row-a-delete').iconColor),
      (Icons.delete_outline, AppColors.deleteGlyph(enabled: true)),
    );
    expect(
      (glyph('row-b-rename').icon, glyph('row-b-rename').iconColor),
      (Icons.edit_outlined, null),
    );
  });

  testWidgets('a row with no command of its own draws no button', (
    tester,
  ) async {
    await pumpList(
      tester,
      () => [const PanelFlyoutItem(keyValue: 'row-a', label: 'a')],
    );

    expect(
      find.descendant(of: key('row-a'), matching: find.byType(AppIconButton)),
      findsNothing,
    );
    expect(
      find.descendant(of: key('row-a'), matching: find.byType(Icon)),
      findsNothing,
    );
  });

  testWidgets('🚨a name as long as its owner likes stays on ONE line and '
      'ends in an ellipsis', (tester) async {
    final long = 'BG only 3コマ打ち、口パクなし ' * 12;
    await pumpList(
      tester,
      () => [PanelFlyoutItem(keyValue: 'row-a', label: long)],
    );

    final name = tester.widget<Text>(find.text(long));
    expect(name.maxLines, 1);
    expect(name.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(key('row-a')).height, flyoutRowHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('🚨and it is cut where the ROW ends, not after the last word '
      'that fits: a name of several words fills its row', (tester) async {
    // A short word, and then one longer than any row. It is the ELLIPSIS
    // that fills the line to the row's end: clipped instead, the line
    // would end after the first word and show two letters of the name.
    final long = 'ab ${'c' * 400}';
    await pumpList(
      tester,
      () => [PanelFlyoutItem(keyValue: 'row-a', label: long)],
    );

    final name = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(long), matching: find.anyRichText()),
    );
    final reach = name
        .getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: long.length),
        )
        .map((box) => box.right)
        .reduce(math.max);
    // In the test font a letter is as wide as its size, twelve: the name
    // runs to within a letter and the ellipsis of where the row ends.
    expect(reach, greaterThan(name.size.width - 3 * 12));
    expect(name.size.width, greaterThan(10 * 12), reason: '⛔fixture');
  });

  testWidgets('⛔a list with nothing in it does not open — a press is '
      'nothing, and nothing throws', (tester) async {
    await pumpList(tester, () => const []);

    expect(tester.takeException(), isNull);
    expect(find.byType(PopupMenuItem<PanelFlyoutItem>), findsNothing);
  });

  /// 🗣️I-13 (유저 2026-09-11, of 2치화's cut): 「버튼 안에 공간을 두개로
  /// 나눠서」 — a row carries the VALUE its command runs with, too: its name
  /// runs the command and closes the list, its knob turns and does neither.
  group('and the knob its command runs by', () {
    late ValueNotifier<double> cut;
    late List<String> heard;

    Future<void> pumpKnobbedRow(WidgetTester tester) async {
      cut = ValueNotifier<double>(128);
      addTearDown(cut.dispose);
      heard = <String>[];
      await pumpList(
        tester,
        () => [
          PanelFlyoutItem(
            keyValue: 'row-a',
            label: 'a',
            onSelected: () => heard.add('ran a at ${cut.value.round()}'),
            knob: PanelFlyoutKnob(
              listenable: cut,
              builder: (_) => FieldSlider(
                key: const ValueKey<String>('row-a-knob'),
                value: cut.value,
                min: 1,
                max: 255,
                divisions: 254,
                onChanged: (value) => cut.value = value,
              ),
            ),
          ),
        ],
      );
      expect(key('row-a-knob'), findsOneWidget, reason: '⛔fixture');
    }

    testWidgets('🚨a DRAG on the knob turns it, and neither runs the row nor '
        'closes the list', (tester) async {
      await pumpKnobbedRow(tester);

      await tester.drag(key('row-a-knob'), const Offset(-30, 0));
      await tester.pumpAndSettle();

      expect(cut.value, lessThan(128));
      expect(heard, isEmpty);
      expect(key('row-a'), findsOneWidget, reason: 'the list is still open');
    });

    testWidgets('🚨and a CLICK on it is the knob\'s too: the value lands '
        'where it was pressed, and the row does not run', (tester) async {
      await pumpKnobbedRow(tester);

      // Near the bar's left end: a value well under the 128 it holds.
      await tester.tapAt(
        tester.getRect(key('row-a-knob')).centerLeft + const Offset(4, 0),
      );
      await tester.pumpAndSettle();

      expect(cut.value, lessThan(50));
      expect(heard, isEmpty, reason: 'a bar takes no tap of its own — the '
          'row\'s must not get it');
      expect(key('row-a'), findsOneWidget, reason: 'the list is still open');
    });

    testWidgets('and so is a press BESIDE the bar, in the knob\'s own '
        'column: the row does not run', (tester) async {
      await pumpKnobbedRow(tester);
      final bar = tester.getRect(key('row-a-knob'));
      final row = tester.getRect(key('row-a'));
      expect(
        bar.top,
        greaterThan(row.top + 2),
        reason: '⛔fixture: the bar is thinner than its row',
      );

      await tester.tapAt(Offset(bar.center.dx, row.top + 1));
      await tester.pumpAndSettle();

      expect(cut.value, 128, reason: 'nothing turned');
      expect(heard, isEmpty);
      expect(key('row-a'), findsOneWidget, reason: 'the list is still open');
    });

    testWidgets('a press on the row\'s NAME runs it at the knob\'s value and '
        'closes the list', (tester) async {
      await pumpKnobbedRow(tester);
      await tester.drag(key('row-a-knob'), const Offset(-30, 0));
      await tester.pumpAndSettle();
      final turned = cut.value.round();
      expect(turned, lessThan(128), reason: '⛔fixture');

      await tester.tapAt(
        tester.getTopLeft(key('row-a')) + const Offset(24, 16),
      );
      await tester.pumpAndSettle();

      expect(heard, ['ran a at $turned']);
      expect(key('row-a'), findsNothing, reason: 'the list closed');
    });

    testWidgets('the knob shows a turn made while the list is open', (
      tester,
    ) async {
      await pumpKnobbedRow(tester);
      expect(
        find.descendant(of: key('row-a-knob'), matching: find.text('128')),
        findsOneWidget,
        reason: '⛔fixture',
      );

      cut.value = 12;
      await tester.pump();

      expect(
        find.descendant(of: key('row-a-knob'), matching: find.text('12')),
        findsOneWidget,
      );
    });
  });
}
