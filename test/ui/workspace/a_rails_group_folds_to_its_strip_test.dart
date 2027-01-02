import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🚨EVERY PANEL GROUP FOLDS TO ITS STRIP, AS THE TIMELINE'S REGION DOES
/// (card every-panel-folds-to-a-line). 🗣️유저 2026-12-24: 「아래의
/// 타임라인패널처럼 접기 버튼을 통해 한줄로 접는 기능」, and -Q1 = 1 that day:
/// 「접기 단추를 두고, 탭을 누르면 펴진다」.
void main() {
  /// The colour and the palettes, two tabs of one group — and the sheets'
  /// under it.
  const colours = EditorWorkspace.rightGroupId;
  final sheets = EditorWorkspace.railGroupId(right: true, slot: 2);
  const region = 'floating-bottom-collapse';

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));
  Finder body(String railId) => keyed('rail-group-body-$railId');

  Future<void> press(WidgetTester tester, Finder what) async {
    // A rail stands where its last opened group shows.
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Future<void> pump(WidgetTester tester, {WorkspaceLayoutStore? store}) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
    );
    await tester.pumpAndSettle();
  }

  /// [railId]'s group shown, whatever the workspace opens on.
  Future<void> open(WidgetTester tester, String railId) async {
    if (body(railId).evaluate().isEmpty) {
      await press(tester, railGroupButton(railId));
    }
    expect(body(railId), findsOneWidget, reason: '⛔premise');
  }

  EditorPanelTabs groupOf(WidgetTester tester, String railId) => tester.widget(
    find.descendant(of: body(railId), matching: find.byType(EditorPanelTabs)),
  );

  double heightOf(WidgetTester tester, String railId) =>
      tester.getSize(body(railId)).height;

  final isFolded = moreOrLessEquals(EditorPanelTabs.stripHeight, epsilon: 1);

  testWidgets('🎯a rail\'s group folds to its strip, what stands under it '
      'comes up at the height it had, and it opens as tall as it was', (
    tester,
  ) async {
    await pump(tester);
    await open(tester, colours);
    await open(tester, sheets);
    final tall = heightOf(tester, colours);
    final sheetsTall = heightOf(tester, sheets);
    final sheetsTop = tester.getTopLeft(body(sheets)).dy;
    Finder grip(String edge) => keyed('dock-resize-$colours-$edge');
    expect(grip('height'), findsOneWidget, reason: '⛔premise');
    expect(grip('corner'), findsOneWidget, reason: '⛔premise');

    await press(tester, keyed('$colours-collapse'));
    expect(heightOf(tester, colours), isFolded);
    expect(grip('height'), findsNothing, reason: 'as tall as its strip');
    expect(grip('corner'), findsNothing);
    expect(heightOf(tester, sheets), sheetsTall);
    expect(
      tester.getTopLeft(body(sheets)).dy,
      moreOrLessEquals(
        sheetsTop - (tall - EditorPanelTabs.stripHeight),
        epsilon: 1,
      ),
    );
    expect(
      keyed('panel-tab-${EditorWorkspace.colorPaletteTabId}').hitTestable(),
      findsOneWidget,
      reason: 'the strip stays whole',
    );

    await press(tester, keyed('$colours-collapse'));
    expect(heightOf(tester, colours), tall);
    expect(tester.getTopLeft(body(sheets)).dy, sheetsTop);
  });

  for (final tab in [
    EditorWorkspace.colorTabId,
    EditorWorkspace.colorPaletteTabId,
  ]) {
    testWidgets('🚨the tab $tab pressed on a folded strip opens it, in front',
        (tester) async {
      await pump(tester);
      await open(tester, colours);
      final tall = heightOf(tester, colours);
      await press(tester, keyed('$colours-collapse'));
      expect(heightOf(tester, colours), isFolded, reason: '⛔premise');

      await press(tester, keyed('panel-tab-$tab'));

      expect(heightOf(tester, colours), tall);
      expect(groupOf(tester, colours).activeTabId, tab);
    });
  }

  testWidgets('🚨a panel asked for by name opens the group it is folded in',
      (tester) async {
    final onion = EditorWorkspace.railGroupId(right: true, slot: 4);
    await pump(tester);
    await open(tester, onion);
    final tall = heightOf(tester, onion);
    await press(tester, keyed('$onion-collapse'));
    expect(heightOf(tester, onion), isFolded, reason: '⛔premise');

    await press(tester, keyed('legend-onion').first);
    await press(tester, keyed('legend-onion-open-panel'));

    expect(heightOf(tester, onion), tall);
  });

  testWidgets('🚨a panel put down in a folded group opens it', (tester) async {
    final onion = EditorWorkspace.railGroupId(right: true, slot: 4);
    await pump(tester);
    await open(tester, colours);
    await press(tester, keyed('$colours-collapse'));
    expect(heightOf(tester, colours), isFolded, reason: '⛔premise');

    groupOf(tester, colours).onPanelsDropped!(
      PanelsInHand(
        tabIds: [EditorWorkspace.onionSkinTabId],
        front: EditorWorkspace.onionSkinTabId,
        fromGroupId: onion,
      ),
      0,
    );
    await tester.pumpAndSettle();

    expect(
      groupOf(tester, colours).activeTabId,
      EditorWorkspace.onionSkinTabId,
    );
    expect(
      heightOf(tester, colours),
      greaterThan(EditorPanelTabs.stripHeight * 2),
    );
  });

  testWidgets('🚨the timeline and the conte, a line of their own to show, '
      'change in the folded region as it stands', (tester) async {
    await pump(tester);
    final tall = tester.getSize(keyed('floating-bottom-region')).height;
    await press(tester, keyed(region));
    final folded = tester.getSize(keyed('floating-bottom-region')).height;
    expect(folded, lessThan(tall), reason: '⛔premise');

    await press(tester, keyed('timeline-mode-storyboard-button'));
    expect(tester.getSize(keyed('floating-bottom-region')).height, folded);
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );
    await press(tester, keyed('timeline-mode-timeline-button'));
    expect(tester.getSize(keyed('floating-bottom-region')).height, folded);
  });

  // 유저 2026-10-14: 「열려있을때만 지어지는게 맞는구조」 — and F-103
  // (2026-09-16): a neighbour is not built again for it.
  testWidgets('🚨a panel is not built while it is folded away, and the one '
      'under it is the same panel all along', (tester) async {
    final viewer = EditorWorkspace.railGroupId(right: true, slot: 5);
    Finder host() => find.byType(MediaViewerTabHost);
    await pump(tester);
    await open(tester, colours);
    await open(tester, viewer);
    final before = tester.state<State>(host());

    await press(tester, keyed('$colours-collapse'));
    expect(heightOf(tester, colours), isFolded, reason: '⛔premise');
    expect(tester.state<State>(host()), same(before));

    await press(tester, keyed('$viewer-collapse'));
    expect(host(), findsNothing);
    await press(tester, keyed('$viewer-collapse'));
    expect(host(), findsOneWidget);
  });

  testWidgets('🎯the folded groups are kept with the layout: the next start '
      'opens on them', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('fold_save'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await pump(tester, store: store);
    await open(tester, colours);
    await open(tester, sheets);
    final tall = heightOf(tester, colours);
    await press(tester, keyed('$colours-collapse'));
    // The save is debounced 800 ms behind the last change.
    await tester.pump(const Duration(milliseconds: 900));
    Map<String, Object?>? payload;
    await settleAsync(tester, () async {
      payload = await tester.runAsync<Map<String, Object?>?>(store.load);
      return payload != null;
    });
    expect(payload?['foldedRails'], [colours]);
    expect(payload?['bottomCollapsed'], isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await pump(tester, store: store);
    await settleAsync(
      tester,
      () => body(colours).evaluate().isNotEmpty &&
          heightOf(tester, colours) < tall / 2,
    );
    expect(heightOf(tester, colours), isFolded);
    expect(heightOf(tester, sheets), greaterThan(tall / 4));
  });
}
