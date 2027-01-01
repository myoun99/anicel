import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/lifting_buttons.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settings_flyout.dart' show tapPanelsDrawerRow;
import '../../helpers/settle_async.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🗣️F-772 (유저 2027-01-01): 「패널 버튼 자체를 드래그할때 아래 도킹패널로
/// 도킹안되는데, 그냥 여러개 한번에 도킹시켜버리면 문제없으니까 가능하도록.」
///
/// A strip's button let go of over a dock's own strip, or over the empty
/// dock, puts every panel it holds there: side by side as they stood, where
/// they were let go of, the one that was in front in front.
void main() {
  const region = EditorWorkspace.bottomGroupId;
  final sheets = EditorWorkspace.railGroupId(right: true, slot: 2);
  final media = EditorWorkspace.railGroupId(right: true, slot: 3);
  const held = [
    EditorWorkspace.timesheetTabId,
    EditorWorkspace.conteTabId,
    EditorWorkspace.envelopeTabId,
    EditorWorkspace.stopwatchTabId,
  ];
  const own = [EditorWorkspace.timelineTabId, EditorWorkspace.storyboardTabId];

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));
  final mark = keyed('panel-tab-insertion-mark');
  final conteButton = keyed('timeline-mode-storyboard-button');

  Future<void> pump(WidgetTester tester, {WorkspaceLayoutStore? store}) async {
    openTestWindow(tester, const Size(1600, 1100));
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
    );
    await tester.pumpAndSettle();
  }

  Iterable<EditorPanelTabs> groups(WidgetTester tester) =>
      tester.widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs));

  /// What stands in [dock]'s strip, and which of it is in front.
  ({List<String> tabs, String front}) dockOf(WidgetTester tester, String dock) {
    final group = groups(tester).singleWhere((group) => group.groupId == dock);
    return (
      tabs: [for (final tab in group.tabs) tab.id],
      front: group.activeTabId,
    );
  }

  /// [groupId]'s button lifted and held over [target] of what is there once
  /// it is in the air.
  Future<TestGesture> holdOver(
    WidgetTester tester,
    String groupId,
    Offset Function() target,
  ) async {
    final hand = await tester.startGesture(
      tester.getCenter(railGroupButton(groupId)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await hand.moveBy(const Offset(-30, 0));
    await tester.pump();
    final to = target();
    await hand.moveTo(to + const Offset(0, -3));
    await tester.pump();
    await hand.moveTo(to);
    await tester.pump();
    return hand;
  }

  Future<void> letGo(WidgetTester tester, TestGesture hand) async {
    await hand.up();
    await tester.pumpAndSettle();
  }

  /// The tab of the panel [id] of the sheets' group, opened from its button.
  Future<Finder> tabOfTheSheets(WidgetTester tester, String id) async {
    await tester.tap(railGroupButton(sheets));
    await tester.pumpAndSettle();
    final tab = keyed('panel-tab-$id');
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    return tab;
  }

  /// The near side of the conte's tab: between the region's own two.
  Offset beforeTheConte(WidgetTester tester) =>
      tester.getRect(conteButton).centerLeft + const Offset(4, 0);

  for (final (name, make) in <(String, Future<void> Function(WidgetTester))>[
    ('as it is', (_) async {}),
    (
      'folded',
      (tester) async {
        await tester.tap(keyed('floating-bottom-collapse'));
        await tester.pumpAndSettle();
      },
    ),
    (
      'on top',
      (tester) => tapPanelsDrawerRow(tester, 'menu-window-region-on-top'),
    ),
  ]) {
    testWidgets('🎯the sheets\' button let go of over the region $name puts '
        'the sheets in it where the mark was', (tester) async {
      await pump(tester);
      await make(tester);
      expect(dockOf(tester, region).tabs, own, reason: '⛔premise');

      final hand = await holdOver(tester, sheets, () => beforeTheConte(tester));
      expect(mark, findsOneWidget);
      expect(
        tester.getTopLeft(mark).dx,
        moreOrLessEquals(tester.getRect(conteButton).left, epsilon: 1),
        reason: 'marked as a tab is',
      );
      await letGo(tester, hand);

      final docked = dockOf(tester, region);
      expect(docked.tabs, [own.first, ...held, own.last]);
      expect(docked.front, held.first);
      expect(mark, findsNothing);
      expect(railGroupButton(sheets), findsNothing, reason: 'it holds none');
    });
  }

  testWidgets('the panel that was in front of the button\'s is in front of the '
      'region', (tester) async {
    await pump(tester);
    final tab = await tabOfTheSheets(tester, EditorWorkspace.envelopeTabId);
    await tester.tap(tab);
    await tester.pumpAndSettle();

    final hand = await holdOver(tester, sheets, () => beforeTheConte(tester));
    await letGo(tester, hand);
    expect(dockOf(tester, region).front, EditorWorkspace.envelopeTabId);
  });

  testWidgets('🎯over the region emptied they are its panels', (tester) async {
    await pump(tester);
    for (final tabId in own) {
      await tapPanelsDrawerRow(tester, 'panels-menu-item-$tabId');
    }
    final hand = await holdOver(
      tester,
      sheets,
      () => tester.getCenter(keyed('editor-dock-drop-rail-$region')),
    );
    await letGo(tester, hand);
    final docked = dockOf(tester, region);
    expect(docked.tabs, held);
    expect(docked.front, held.first);
  });

  testWidgets('a button of one panel goes the same way', (tester) async {
    await pump(tester);
    final hand = await holdOver(tester, media, () => beforeTheConte(tester));
    await letGo(tester, hand);
    final docked = dockOf(tester, region);
    expect(docked.tabs, [own.first, EditorWorkspace.mediaTabId, own.last]);
    expect(docked.front, EditorWorkspace.mediaTabId);
  });

  testWidgets('a button over its own group\'s strip marks nothing and moves '
      'nothing', (tester) async {
    await pump(tester);
    final tab = await tabOfTheSheets(tester, EditorWorkspace.conteTabId);

    final hand = await holdOver(tester, sheets, () => tester.getCenter(tab));
    expect(mark, findsNothing);
    await letGo(tester, hand);
    expect(dockOf(tester, sheets).tabs, held);
  });

  testWidgets('a button let go of over the canvas goes nowhere', (tester) async {
    await pump(tester);
    final hand = await holdOver(
      tester,
      sheets,
      () => tester.getCenter(keyed('workspace-floor')),
    );
    await letGo(tester, hand);
    expect(dockOf(tester, sheets).tabs, held);
    expect(dockOf(tester, region).tabs, own);
  });

  testWidgets('🚨a strip every button of which was docked takes a panel back', (
    tester,
  ) async {
    await pump(tester);
    final strip = [
      for (var slot = 1; slot <= EditorWorkspace.railSlots; slot += 1)
        EditorWorkspace.railGroupId(right: true, slot: slot),
    ];
    for (final group in strip) {
      if (railGroupButton(group).evaluate().isNotEmpty) {
        final hand = await holdOver(
          tester,
          group,
          () => beforeTheConte(tester),
        );
        await letGo(tester, hand);
      }
    }
    for (final group in strip) {
      expect(railGroupButton(group), findsNothing, reason: group);
    }

    final media = panelTabToLift(EditorWorkspace.mediaTabId);
    final hand = await tester.startGesture(tester.getCenter(media));
    await tester.pump(const Duration(milliseconds: 20));
    await hand.moveBy(const Offset(0, -30));
    await tester.pump();
    final slot = railGroupButton(strip.first);
    expect(slot, findsOneWidget, reason: 'the empty slot, raised by the lift');
    await hand.moveTo(tester.getCenter(slot) + const Offset(0, -3));
    await tester.pump();
    await hand.moveTo(tester.getCenter(slot));
    await tester.pump();
    await letGo(tester, hand);
    expect(dockOf(tester, strip.first).tabs, [EditorWorkspace.mediaTabId]);
  });

  testWidgets('🎯the app opened again has them where they were docked', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('a_button_docked'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await pump(tester, store: store);
    final hand = await holdOver(tester, sheets, () => beforeTheConte(tester));
    await letGo(tester, hand);
    await tester.pump(const Duration(milliseconds: 900));
    await settleAsync(tester, () async {
      final saved = await tester.runAsync(store.load);
      return '${saved?['layout']}'.contains(region) &&
          '${((saved!['layout']! as Map)['docks']! as Map)[region]}'.contains(
            EditorWorkspace.stopwatchTabId,
          );
    });
    await tester.pumpWidget(const SizedBox.shrink());

    await pump(tester, store: store);
    await settleAsync(tester, () => dockOf(tester, region).tabs.length > 2);
    final docked = dockOf(tester, region);
    expect(docked.tabs, [own.first, ...held, own.last]);
    expect(docked.front, held.first);
    expect(railGroupButton(sheets), findsNothing);
  });
}
