import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/panels/panel_sill.dart' show PanelSettingsMenu;
import 'package:anicel/src/ui/widgets/app_tooltip.dart' show SummonedTooltip;
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/panel_sill.dart';

/// 🗣️the-shared-context-menu-spreads-to-more-panels (유저 2026-12-03: 「이
/// 공용 우클릭시스템은 점진적으로 확대하고싶어. 일단 브러시나 지우개나 그런
/// 브러시 프리셋 패널에 도입한다던가」) — a brush cell or a group tab,
/// right-clicked or held, opens I-188's press menu. Q2 (같은 날): 「누른 것의
/// 줄 + 하나 더하기 줄」 — what was pressed's own verbs, a rule, then the row
/// that makes one more.
void main() {
  const ink = BrushGroupId('ink');
  const paint = BrushGroupId('paint');
  final presets = [
    for (final (n, group) in [(0, ink), (1, ink), (2, paint), (3, null)])
      BrushPreset(
        id: BrushPresetId('b$n'),
        name: 'Brush $n',
        groupId: group,
        settings: BrushSettings(size: 10.0 + n),
      ),
  ];

  Future<_HostState> pumpHost(WidgetTester tester) async {
    final key = GlobalKey<_HostState>();
    await tester.pumpWidget(_Host(key: key, presets: presets));
    await tester.pumpAndSettle();
    return key.currentState!;
  }

  Finder cell(String id) =>
      find.byKey(ValueKey<String>('brush-preset-entry-$id'));
  Finder tab(String id) => find.byKey(ValueKey<String>('brush-preset-tab-$id'));

  /// The ⋯'s rows as it stands, by key — read by opening it and closing it.
  Future<Map<String, PanelFlyoutItem>> moreRows(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    final rows = {for (final row in _menuItems(tester)) row.keyValue: row};
    await _closeTheMenu(tester);
    return rows;
  }

  testWidgets('a brush right-clicked is taken up, and its menu is its own '
      'three — the ⋯\'s rows — a rule, then 「현재 설정을 프리셋으로 저장」', (
    tester,
  ) async {
    final host = await pumpHost(tester);
    expect(host.selected, const BrushPresetId('b0'), reason: '⛔premise');
    // The ⋮'s 「현재 설정을 프리셋으로 저장」 (I-212: off the header row,
    // where its ＋ stood as a button) — the row its press menu lists too.
    final inTheDots = (await moreRows(tester))['brush-preset-save-button'];
    expect(inTheDots?.icon, Icons.add);

    await _rightClick(tester, tester.getCenter(cell('b1')));

    expect(host.applied, ['b1'], reason: '「거기에 서고」 — as a tap on it');
    expect(_menuLine(tester), [
      'brush-preset-menu-rename',
      'brush-preset-menu-delete',
      'brush-preset-menu-export',
      '—',
      'brush-preset-save-button',
    ]);
    final save = _menuItems(tester).last;
    expect(save.icon, Icons.add, reason: 'the ⋮\'s own row');

    await tester.tap(_menuRow('brush-preset-menu-export'));
    await tester.pumpAndSettle();
    expect(host.exported, ['b1'], reason: 'on the brush pressed');

    // The same rows the ⋯ lists for the brush in the hand — now b1.
    final more = await moreRows(tester);
    await _rightClick(tester, tester.getCenter(cell('b1')));
    for (final row in _menuItems(tester).take(3)) {
      expect(
        (row.label, row.enabled),
        (more[row.keyValue]!.label, more[row.keyValue]!.enabled),
        reason: row.keyValue,
      );
    }
    await _closeTheMenu(tester);

    await _rightClick(tester, tester.getCenter(cell('b1')));
    await tester.tap(_menuRow('brush-preset-save-button'));
    await tester.pumpAndSettle();
    expect(host.saves, 1, reason: 'the ＋\'s press');
  });

  testWidgets('a group tab right-clicked opens its group, and its menu is '
      'the group\'s three, a rule, then 「새 그룹」', (tester) async {
    final host = await pumpHost(tester);

    await _rightClick(tester, tester.getCenter(tab('paint')));

    expect(host.opened, [paint], reason: 'as a tap on its tab (F-250)');
    expect(_menuLine(tester), [
      'brush-preset-menu-rename-group',
      'brush-preset-menu-delete-group',
      'brush-preset-menu-export-group',
      '—',
      'brush-preset-menu-new-group',
    ]);
    expect(
      _menuItems(tester).every((row) => row.enabled),
      isTrue,
      reason: 'a group has a name to change and itself to delete',
    );

    await tester.tap(_menuRow('brush-preset-menu-export-group'));
    await tester.pumpAndSettle();
    expect(host.exportedGroups, [paint]);
  });

  testWidgets('the root tab is no group: its rename and delete are dim, as '
      'on the ⋯, and its export takes the brushes of no group', (
    tester,
  ) async {
    final host = await pumpHost(tester);

    await _rightClick(tester, tester.getCenter(tab('root')));

    final rows = {for (final row in _menuItems(tester)) row.keyValue: row};
    expect(rows['brush-preset-menu-rename-group']!.enabled, isFalse);
    expect(rows['brush-preset-menu-delete-group']!.enabled, isFalse);
    await tester.tap(_menuRow('brush-preset-menu-export-group'));
    await tester.pumpAndSettle();
    expect(host.exportedGroups, [null]);
  });

  testWidgets('a finger held on a group tab opens its menu, and no tooltip '
      '— the press is the menu\'s; a mouse over it still names it', (
    tester,
  ) async {
    final host = await pumpHost(tester);

    final finger = await tester.startGesture(
      tester.getCenter(tab('paint')),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));
    expect(_menuLine(tester), isNotEmpty, reason: 'held, it opened');
    expect(SummonedTooltip.debugTarget, isNull, reason: 'no tooltip');
    await finger.up();
    await tester.pumpAndSettle();
    expect(host.opened, [paint]);
    await _closeTheMenu(tester);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(tab('ink')));
    addTearDown(mouse.removePointer);
    await tester.pump(const Duration(seconds: 1));
    expect(
      SummonedTooltip.debugShownMessage,
      contains('Ink'),
      reason: 'the hover\'s tooltip',
    );
  });

  testWidgets('a finger that went past a tap and held there opens no menu, '
      'and no tooltip either — the tooltip is the hover\'s alone', (
    tester,
  ) async {
    await pumpHost(tester);

    // Past the tap's slop (InstantTapRegion.travelSlop, 12), short of the
    // long press's (kTouchSlop, 18): no tap, so no menu, while a long-press
    // tooltip would still be counting.
    final finger = await tester.startGesture(
      tester.getCenter(tab('paint')),
      kind: PointerDeviceKind.touch,
    );
    await finger.moveBy(const Offset(9, 12));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(seconds: 1));
    expect(_menuLine(tester), isEmpty, reason: '⛔premise: moved, no menu');
    expect(SummonedTooltip.debugTarget, isNull, reason: 'no tooltip');
    await finger.up();
    await tester.pumpAndSettle();
  });
}

/// The open list as it stands, top to bottom: each row's key, and `—` for a
/// rule.
List<String> _menuLine(WidgetTester tester) => [
  for (final widget in tester.widgetList(
    find.byWidgetPredicate(
      (widget) =>
          widget is PopupMenuItem<PanelFlyoutItem> ||
          widget is PopupMenuDivider,
    ),
  ))
    if (widget is PopupMenuItem<PanelFlyoutItem>)
      widget.value?.keyValue ?? 'heading'
    else
      '—',
];

List<PanelFlyoutItem> _menuItems(WidgetTester tester) => [
  for (final item in tester.widgetList<PopupMenuItem<PanelFlyoutItem>>(
    find.byType(PopupMenuItem<PanelFlyoutItem>),
  ))
    ?item.value,
];

Finder _menuRow(String key) => find.byWidgetPredicate(
  (widget) =>
      widget is PopupMenuItem<PanelFlyoutItem> &&
      widget.key == ValueKey<String>(key),
);

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await hand.removePointer();
  await tester.pumpAndSettle();
}

Future<void> _closeTheMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

class _Host extends StatefulWidget {
  const _Host({super.key, required this.presets});

  final List<BrushPreset> presets;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<BrushPreset> presets = widget.presets;
  BrushPresetId? selected = const BrushPresetId('b0');
  final applied = <String>[];
  final opened = <BrushGroupId?>[];
  final exported = <String>[];
  final exportedGroups = <BrushGroupId?>[];
  int saves = 0;
  final settings = PanelSettingsMenu();

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 260,
          height: 360,
          child: underItsSill(
            'brush-preset',
            settings: settings.entries,
            panel: BrushPresetPanel(
            settings: settings,
            presets: presets,
            groups: const [
              BrushGroup(id: BrushGroupId('ink'), name: 'Ink'),
              BrushGroup(id: BrushGroupId('paint'), name: 'Paint'),
            ],
            selectedPresetId: selected,
            onPresetApplied: (preset) {
              applied.add(preset.id.value);
              setState(() => selected = preset.id);
            },
            onGroupOpened: opened.add,
            onPresetSaveRequested: () => saves += 1,
            onPresetDeleted: (_) {},
            onPresetRenamed: (_, _) {},
            onPresetExported: (id) => exported.add(id.value),
            onGroupCreated: (_) {},
            onGroupEdited: (_, _, _) {},
            onGroupDeleted: (_) {},
            onGroupExported: exportedGroups.add,
            ),
          ),
        ),
      ),
    ),
  );
}
