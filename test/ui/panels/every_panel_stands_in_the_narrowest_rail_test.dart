import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';
import 'package:anicel/src/ui/widgets/group_tab.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/an_answer_reads.dart';
import '../../helpers/app_faces.dart';
import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️F-723 (유저 2026-12-19: 「더 줄일수있게 … 아무튼 최대한 줄게」): a rail
/// is dragged down to what the brush library is laid whole at — and every
/// panel there is may be the one standing in it: each scrolls sideways on
/// its own floor there, or gives way, and nothing of it runs over.
/// ↩️A rail stopped at 160 whatever it held.
///
/// 🗣️every-rail-narrows-alike (유저 2026-12-20): 「왼쪽띠의 패널만 이상한
/// 제한있는데 띠 구분없이 하자. 통일해서.」 — whichever side the rail is on
/// and whatever it holds. ↩️One that held the tool settings, open or shut,
/// stopped at what they need (tool-settings-segments-overlap-at-the-
/// narrowest-Q1 · Q3, 유저 11-17 · 11-18), and the left one holds them as
/// the app opens.
void main() {
  opensTheEnginesScreens();
  const panels = [
    EditorWorkspace.brushesTabId,
    EditorWorkspace.brushSettingsTabId,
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
    await settleAsync(tester, () => grip.evaluate().isNotEmpty);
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

  // The workspace as it opens, nothing of it stored: the library over the
  // tool settings on the left rail, the colour over the media on the right.
  const library = EditorWorkspace.leftGroupId;
  final colour = EditorWorkspace.railGroupId(right: true, slot: 2);

  Future<void> pumpAsItOpens(
    WidgetTester tester,
    Size screen, {
    AppLanguage language = AppLanguage.ko,
  }) async {
    await loadTheAppFaces();
    AppText.settings.value = AppLanguageSettings(programLanguage: language);
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await untilTheBrushesLand(tester);
  }

  double bodyOf(WidgetTester tester, String railId) => tester
      .getSize(find.byKey(ValueKey<String>('rail-group-body-$railId')))
      .width;

  Future<void> pull(WidgetTester tester, String railId, double dx) async {
    await tester.drag(
      find.byKey(ValueKey<String>('dock-resize-$railId')),
      Offset(dx, 0),
    );
    await tester.pumpAndSettle();
  }

  for (final (device, screen) in const [
    ('a desktop', Size(2000, 1000)),
    ('an iPad upright', Size(1025, 1475)),
    ('a phone upright', Size(514, 1154)),
  ]) {
    testWidgets('🚨both rails narrow alike as the app opens on $device, the '
        'tool settings open in one of them', (tester) async {
      await pumpAsItOpens(tester, screen);
      await pressToolSettingsButton(tester);
      await tester.pumpAndSettle();
      expect(
        bodyOf(tester, toolSettingsGroupId),
        bodyOf(tester, library),
        reason: '⛔premise: the tool settings stand in the library\'s rail',
      );
      final group = find
          .descendant(
            of: find.byKey(const ValueKey<String>('rail-group-body-$library')),
            matching: find.byType(GroupTab),
          )
          .first;
      final opened = tester.getSize(group).width;

      // The left rail's inner edge is its right one, the right's its left.
      await pull(tester, library, -1500);
      await pull(tester, colour, 1500);

      for (final rail in [library, toolSettingsGroupId, colour]) {
        expect(
          bodyOf(tester, rail),
          EditorWorkspace.sideDockLeastWidth,
          reason: rail,
        );
      }
      expect(
        tester.getSize(group).width,
        lessThan(opened),
        reason: 'the groups\' names give way with it',
      );
      expect(tester.takeException(), isNull);

      // The GRIP stopped there, not only the drawing: the way back out moves
      // the edge from the first pixel (유저 R4 #13).
      await pull(tester, library, 40);
      expect(
        bodyOf(tester, library),
        closeTo(EditorWorkspace.sideDockLeastWidth + 40, 1),
      );
    });
  }

  // 🗣️tool-settings-segments-overlap-at-the-narrowest-Q2 (유저 11-18):
  // 「단추마다 첫 글자는 보이는 폭」 — kept by the panel, laid at its own
  // width and scrolled, where the rail is narrower.
  for (final language in AppLanguage.values) {
    testWidgets('the tool settings\' answers read in a rail of 80 — in '
        '${language.name}', (tester) async {
      await pumpAsItOpens(tester, const Size(2000, 1000), language: language);
      await pressToolSettingsButton(tester);
      await tester.pumpAndSettle();
      await pull(tester, library, -1500);
      expect(
        bodyOf(tester, toolSettingsGroupId),
        EditorWorkspace.sideDockLeastWidth,
        reason: '⛔premise',
      );

      final panel = find.byType(ToolSettingsPanel);
      expect(
        tester.getSize(panel).width,
        ToolSettingsPanel.minPanelWidthIn(tester.element(panel)),
      );
      final answers = find
          .descendant(
            of: find.descendant(of: panel, matching: find.byType(Pill)),
            matching: find.byWidgetPredicate((line) => line is RichText),
          )
          .evaluate()
          .map((line) => line.renderObject! as RenderParagraph)
          .toList();
      expect(answers, isNotEmpty, reason: '⛔premise: a choice stands');
      for (final answer in answers) {
        expect(lineReads(answer), isTrue, reason: answer.text.toPlainText());
      }
    });
  }

  testWidgets('a rail no hand has dragged opens wide enough for the tool '
      'settings it holds, open or shut', (tester) async {
    // A window whose share for a rail is less than they need.
    await pumpAsItOpens(tester, const Size(1400, 1000));
    final shut = bodyOf(tester, library);
    await pressToolSettingsButton(tester);
    await tester.pumpAndSettle();
    expect(bodyOf(tester, toolSettingsGroupId), shut);
    final needed =
        ToolSettingsPanel.minPanelWidthIn(
          tester.element(find.byType(ToolSettingsPanel)),
        ) +
        DockEdgeSplitter.thickness;
    expect(needed, greaterThan(EditorWorkspace.sideDockWidth));
    expect(shut, allOf(greaterThanOrEqualTo(needed), lessThan(needed + 1)));
  });
}
