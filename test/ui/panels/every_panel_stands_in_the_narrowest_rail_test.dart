import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️F-723 (유저 2026-12-19: 「더 줄일수있게 … 아무튼 최대한 줄게」): a rail
/// is dragged down to what the brush library is laid whole at — and every
/// panel there is may be the one standing in it: each scrolls sideways on
/// its own floor there, or gives way, and nothing of it runs over.
/// ↩️A rail stopped at 160 whatever it held.
void main() {
  opensTheEnginesScreens();
  const panels = [
    EditorWorkspace.brushesTabId,
    EditorWorkspace.toolSizeTabId,
    EditorWorkspace.colorTabId,
    EditorWorkspace.colorPaletteTabId,
    EditorWorkspace.onionSkinTabId,
    EditorWorkspace.stopwatchTabId,
    EditorWorkspace.effectsTabId,
    EditorWorkspace.shiageTabId,
    EditorWorkspace.mediaTabId,
    EditorWorkspace.storyboardTabId,
    EditorWorkspace.conteTabId,
    EditorWorkspace.envelopeTabId,
    EditorWorkspace.timesheetTabId,
    EditorWorkspace.mediaViewerTabId,
    EditorWorkspace.mediaViewerSubTabId,
    EditorWorkspace.timelineTabId,
  ];
  final group = EditorWorkspace.railGroupId(right: true, slot: 8);
  final grip = find.byKey(ValueKey<String>('dock-resize-$group'));

  /// The app with [tabs] in one group of the right rail, open, as the layout
  /// file keeps them.
  Future<void> pumpHome(WidgetTester tester, List<String> tabs) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('narrow_rail'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await tester.runAsync(
      () => store.save({
        'layout': {
          'docks': {
            group: {'tabs': tabs, 'active': tabs.first},
          },
          'extents': {group: 640.0},
        },
        'openRails': [group],
      }),
    );
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
    );
    for (var beat = 0; beat < 40 && grip.evaluate().isEmpty; beat += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(grip, findsOneWidget, reason: '⛔premise: the group is open');
  }

  EditorPanelTabs theGroup(WidgetTester tester) => tester
      .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
      .singleWhere((shown) => shown.groupId == group);

  double widthOf(WidgetTester tester) => tester
      .getSize(
        find.byWidgetPredicate(
          (widget) => widget is EditorPanelTabs && widget.groupId == group,
        ),
      )
      .width;

  testWidgets('🚨every panel stands in a rail dragged as narrow as it goes, '
      'nothing of it running over', (tester) async {
    await pumpHome(tester, panels);
    await tester.drag(grip, const Offset(900, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      widthOf(tester),
      EditorWorkspace.sideDockLeastWidth,
      reason: 'the hand pulled past it, and the rail stopped there',
    );
    expect(EditorWorkspace.sideDockLeastWidth, BrushPresetPanel.leastWidth);
    final broke = <String, Object>{};
    for (final panel in panels) {
      theGroup(tester).onTabSelected(panel);
      for (var frame = 0; frame < 6; frame += 1) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(theGroup(tester).activeTabId, panel, reason: '⛔premise');
      if (tester.takeException() case final thrown?) {
        broke[panel] = '$thrown'.split('\n').first;
      }
    }
    expect(broke, isEmpty);
    // The sheets asked for their pictures: they land before the test ends.
    theGroup(tester).onTabSelected(EditorWorkspace.conteTabId);
    await tester.pump();
    await untilThePanelPicturesLand(
      tester,
      tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
    );
    expect(
      await settleAsync(
        tester,
        () => nothingOnItsWay(tester, within: mainCanvasPanel()),
      ),
      isTrue,
      reason: 'the canvas\'s own too',
    );
  });

  testWidgets('a rail that holds the tool settings stops where they need it, '
      'as before', (tester) async {
    await pumpHome(tester, const [
      EditorWorkspace.brushesTabId,
      EditorWorkspace.brushSettingsTabId,
    ]);
    await tester.drag(grip, const Offset(900, 0));
    await tester.pumpAndSettle();
    expect(
      widthOf(tester),
      greaterThanOrEqualTo(
        ToolSettingsPanel.minPanelWidthIn(
          tester.element(find.byType(BrushPresetPanel).first),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
