import '../../helpers/lifting_buttons.dart';
import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:io';

import 'package:anicel/src/models/playback_mode.dart';
import 'package:anicel/src/services/playback/playback_scope.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_value_group.dart';
import 'package:anicel/src/ui/brush/main_canvas_brush_host.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/layout/top_strip_bottom.dart'
    show projectTabMaxWidth, projectTabMinWidth;
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/stopwatch_panel.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/strip_group_rule.dart';
import 'package:anicel/src/ui/widgets/strip_pill.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/panel_finders.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settings_flyout.dart' show tapPanelsDrawerRow;
import '../../helpers/settle_async.dart';
import '../../helpers/test_window.dart';

/// 🗣️I-147 (유저 2026-10-30): 「캔버스베이스 패널들 … 상단띠 통해 배경에
/// 깔수있게 하도록. 다만 캔버스패널이랑 메인뷰어패널은 지금처럼 배경고정.
/// 못움직임. 그리고 깔 때는 하나씩만 여는거니까 탭 띠를 아이콘버튼위에
/// 만들도록. 그러고 이 버튼 자체 탭 띠는 공용으로 다른 사이드띠에도
/// 쓸수있게해서 해당 버튼들 패널들 통째로 옮길수있도록. 그리고 상단띠에서
/// 배경에 붙은 고정패널이랑 변동이랑 구분하기위해 사이에 세로선추가」 — with
/// its answers: Q1 a (a band per button, inside it — 「버튼을 길게하는게
/// 아니라」), Q2 a (「상단 띠에서는 패널마다 버튼 하나 — 버튼이 곧 바닥의
/// 탭」), Q3 c (「지금 자리 그대로 — 상단 띠의 그 자리는 처음엔 비어 있다」).
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot, ScreensLeft.ofALay});
  final sheets = EditorWorkspace.railGroupId(right: true, slot: 2);
  final media = EditorWorkspace.railGroupId(right: true, slot: 3);
  final onion = EditorWorkspace.railGroupId(right: true, slot: 4);
  String top(int slot) => EditorWorkspace.topGroupId(slot: slot);
  String leftSlot(int slot) =>
      EditorWorkspace.railGroupId(right: false, slot: slot);

  Future<void> pumpApp(WidgetTester tester) async {
    openTestWindow(tester, const Size(1600, 1100));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
  }

  Finder floorButton(String tabId) =>
      find.byKey(ValueKey<String>('top-strip-floor-$tabId'));

  /// Drags [groupId]'s button out and lets it go over [target],
  /// found once the lift has raised the strips' empty slots.
  Future<void> carry(
    WidgetTester tester,
    String groupId,
    Finder Function() target, {
    Offset nudge = const Offset(-30, 0),
  }) async {
    final gesture = await tester.startGesture(
      tester.getCenter(railGroupButton(groupId)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(nudge);
    await tester.pump();
    final to = tester.getCenter(target());
    await gesture.moveTo(to + const Offset(0, -5));
    await tester.pump();
    await gesture.moveTo(to);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// The pill [button] stands in.
  Finder pillOf(Finder button) =>
      find.ancestor(of: button, matching: find.byType(StripPill));

  testWidgets('the canvas and the main viewer stand in a pill of their own on '
      'the top strip, the projects next after them until a button is carried '
      'there (Q3 c)', (tester) async {
    await pumpApp(tester);
    final floor = pillOf(floorButton(EditorWorkspace.canvasTabId));
    expect(
      tester.element(floor),
      same(
        tester.element(pillOf(floorButton(EditorWorkspace.mediaViewerTabId))),
      ),
    );
    final settings = pillOf(
      find.byKey(const ValueKey<String>('top-strip-settings-button')),
    );
    final projects = pillOf(
      find.byKey(const ValueKey<String>('project-tab-0')),
    );
    expect(
      tester.getRect(floor).left - tester.getRect(settings).right,
      StripPill.gap,
    );
    expect(
      tester.getRect(projects).left - tester.getRect(floor).right,
      StripPill.gap,
      reason: 'a window tall enough to keep undo beside the tools',
    );
    expect(railGroupButton(top(1)), findsNothing);
    expect(
      find.descendant(of: floor, matching: find.byType(StripGroupRule)),
      findsNothing,
      reason: 'nothing that moves, and no rule (F-775)',
    );
    expect(railGroupButton(sheets), findsOneWidget);
  });

  testWidgets('every strip button that holds panels is dragged by the whole '
      'of itself; the floor switch and the tools move nothing', (
    tester,
  ) async {
    await pumpApp(tester);
    for (final groupId in [
      EditorWorkspace.leftGroupId,
      // The colour group's button is the swatch, and is dragged too.
      EditorWorkspace.rightGroupId,
      sheets,
      media,
      onion,
    ]) {
      final button = tester.getRect(railGroupButton(groupId));
      expect(button.height, ToolsPanel.buttonExtent, reason: groupId);
      expect(
        tester.getRect(liftIn(railGroupButton(groupId))),
        button,
        reason: groupId,
      );
    }
    expect(liftIn(floorButton(EditorWorkspace.canvasTabId)), findsNothing);
    expect(
      liftIn(find.byKey(const ValueKey<String>('tool-brush-button'))),
      findsNothing,
    );
  });

  testWidgets('carried to the top strip, the sheets stand there a button per '
      'panel (Q2 a) and the front one lies on the floor — the canvas is no '
      'longer built', (tester) async {
    await pumpApp(tester);
    expect(mainCanvasPanel(), findsOneWidget);

    await carry(tester, sheets, () => railGroupButton(top(1)));

    for (final slot in [1, 2, 3]) {
      expect(railGroupButton(top(slot)), findsOneWidget, reason: top(slot));
    }
    expect(railGroupButton(top(4)), findsNothing);
    // 🗣️the-onion-group-holds-five-panels-Q3 (유저 2026-12-15): 「시트 버튼에
    // 넣고, 상단 띠로 옮길 땐 깔 수 있는 패널만 간다」 — the stopwatch, no
    // canvas-base panel, stays on the sheets' side button, alone.
    expect(railGroupButton(sheets), findsOneWidget);
    // In the pill of the floor's own two, past a rule — what tells what may
    // be moved from what may not (🗣️I-147: 「고정패널이랑 변동이랑
    // 구분하기위해」, F-775: 「한 알약으로 하자 … 사이에 세로선넣고」).
    final pill = pillOf(floorButton(EditorWorkspace.canvasTabId));
    for (final slot in [1, 3]) {
      expect(
        tester.element(pillOf(railGroupButton(top(slot)))),
        same(tester.element(pill)),
      );
    }
    final rule = tester.getRect(
      find.descendant(of: pill, matching: find.byType(StripGroupRule)),
    );
    final fixed = tester.getRect(
      floorButton(EditorWorkspace.mediaViewerTabId),
    );
    final moved = tester.getRect(railGroupButton(top(1)));
    expect(rule.left - fixed.right, StripGroupRule.margin);
    expect(moved.left - rule.right, StripGroupRule.margin);
    expect(rule.height, fixed.height);
    expect(
      tester.getSize(pill),
      Size(
        StripPill.extentOf(2) + StripPill.ruledExtentOf(3),
        StripPill.thickness,
      ),
      reason: 'as long as the strip counts it',
    );
    expect(find.byType(TimesheetTabHost), findsOneWidget);
    expect(mainCanvasPanel(), findsNothing);
    // The timesheet lies on the floor: the whole room the floor has.
    final floor = tester.getRect(
      find.byKey(const ValueKey<String>('workspace-floor')),
    );
    expect(
      tester.getRect(find.byType(TimesheetTabHost)).width,
      greaterThan(floor.width / 2),
    );
    // What stayed behind is the side button's: it opens the stopwatch.
    expect(find.byType(StopwatchPanel), findsNothing, reason: '⛔premise');
    await tester.tap(railGroupButton(sheets));
    await tester.pumpAndSettle();
    expect(find.byType(StopwatchPanel), findsOneWidget);
    expect(find.byType(TimesheetTabHost), findsOneWidget);
  });

  testWidgets('the sheets past the rule count in how far the top strip '
      'reaches over the canvas, and in the room it has for undo', (
    tester,
  ) async {
    await pumpApp(tester);
    Finder key(String value) => find.byKey(ValueKey<String>(value));
    double reachPastTheTabs() =>
        CanvasFloorInsets.maybeOf(tester.element(mainCanvasPanel()))!
            .edgePills
            .standing
            .singleWhere((pill) => pill.name == 'strip-top')
            .rect
            .right -
        tester.getRect(pillOf(key('project-tab-0'))).left;
    const oneTab = projectTabMaxWidth + StripPill.pad * 2;
    expect(reachPastTheTabs(), moreOrLessEquals(oneTab));

    // As wide as the strip needs for undo, and half of what the three sheets
    // take over.
    final narrow = Size(
      StripPill.margin * 2 +
          StripPill.runOf(const [2, 2, 6, 1]) +
          StripPill.gap +
          projectTabMinWidth +
          StripPill.pad * 2 +
          StripPill.ruledExtentOf(3) / 2,
      900,
    );
    bool undoOnTop() =>
        tester.getSize(pillOf(key('undo-button'))).height ==
        StripPill.thickness;
    openTestWindow(tester, narrow);
    await tester.pumpAndSettle();
    expect(undoOnTop(), isTrue);

    openTestWindow(tester, const Size(1600, 1100));
    await tester.pumpAndSettle();
    await carry(tester, sheets, () => railGroupButton(top(1)));
    await tester.tap(floorButton(EditorWorkspace.canvasTabId));
    await tester.pumpAndSettle();
    expect(railGroupButton(top(3)), findsOneWidget, reason: '⛔premise');
    expect(reachPastTheTabs(), moreOrLessEquals(oneTab));
    openTestWindow(tester, narrow);
    await tester.pumpAndSettle();
    expect(undoOnTop(), isFalse);
  });

  testWidgets('the stopwatch in front, the sheets carried up: the first that '
      'went lies on the floor — what stayed behind lands nowhere', (
    tester,
  ) async {
    await pumpApp(tester);
    final tab = find.byKey(
      const ValueKey<String>('panel-tab-${EditorWorkspace.stopwatchTabId}'),
    );
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(find.byType(StopwatchPanel), findsOneWidget, reason: '⛔premise');

    await carry(tester, sheets, () => railGroupButton(top(1)));

    expect(find.byType(TimesheetTabHost), findsOneWidget);
    expect(mainCanvasPanel(), findsNothing);
    expect(find.byType(StopwatchPanel), findsNothing, reason: 'its button shut');
  });

  testWidgets('🚨a run plays with a sheet on the floor — its clock ticks where '
      'the workspace is, not on the canvas', (tester) async {
    // 🗣️conte-paper-follows-the-active-cut-and-the-playhead Q4 (유저
    // 2026-12-14): 「시계를 옮겨 어느 바닥에서나 재생이 돈다 · 버튼은 끄지
    // 않는다」. ↩️With the canvas off the floor a run stood on its first
    // frame (🔬12-13: 0 → 0 over sixty frames; the canvas's 0 → 23).
    await pumpApp(tester);
    await carry(tester, sheets, () => railGroupButton(top(1)));
    expect(mainCanvasPanel(), findsNothing, reason: '⛔전제: no canvas');
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    // The clock alone: a run that waits for no picture.
    session.playbackRig.setPlaybackMode(PlaybackMode.skipFrames);
    final playback = session.playbackRig.playback;

    playback.play(scope: PlaybackScope.activeCut);
    for (var step = 0; step < 30; step += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(playback.globalFrameIndexListenable.value, greaterThan(5));
    playback.stop();
    await tester.pumpAndSettle();
  });

  testWidgets('a top strip button lays its panel, one at a time; the canvas '
      'button gives the floor back', (tester) async {
    await pumpApp(tester);
    await carry(tester, sheets, () => railGroupButton(top(1)));

    // The sheets stand in their group's order: timesheet, conte, envelope.
    await tester.tap(railGroupButton(top(2)));
    await tester.pumpAndSettle();
    expect(find.byType(ConteTabHost), findsOneWidget);
    expect(find.byType(TimesheetTabHost), findsNothing);
    // The button of what lies on the floor reads open, as a rail's does.
    bool open(String groupId) => tester
        .widget<RailButton>(
          find.ancestor(
            of: railGroupButton(groupId),
            matching: find.byType(RailButton),
          ),
        )
        .selected;
    expect([open(top(1)), open(top(2)), open(top(3))], [false, true, false]);

    await tester.tap(railGroupButton(top(3)));
    await tester.pumpAndSettle();
    expect(find.byType(CutEnvelopeTabHost), findsOneWidget);
    expect(find.byType(ConteTabHost), findsNothing);

    // Pressed again, it stays.
    await tester.tap(railGroupButton(top(3)));
    await tester.pumpAndSettle();
    expect(find.byType(CutEnvelopeTabHost), findsOneWidget);

    await tester.tap(floorButton(EditorWorkspace.canvasTabId));
    await tester.pumpAndSettle();
    expect(mainCanvasPanel(), findsOneWidget);
    expect(find.byType(CutEnvelopeTabHost), findsNothing);
    // And the top strip keeps its buttons.
    expect(railGroupButton(top(3)), findsOneWidget);
  });

  testWidgets('🗣️F-515: the timeline lies on every sheet laid on the floor as '
      'it lies on the canvas', (tester) async {
    await pumpApp(tester);
    final timeline = canvasFloorCover(tester).bottom;
    expect(timeline, greaterThan(0), reason: '⛔premise: it lies on the floor');
    await carry(tester, sheets, () => railGroupButton(top(1)));

    for (final (slot, host) in [
      (1, TimesheetTabHost),
      (2, ConteTabHost),
      (3, CutEnvelopeTabHost),
    ]) {
      await tester.tap(railGroupButton(top(slot)));
      await tester.pumpAndSettle();
      final panel = find.descendant(
        of: find.byType(host),
        matching: find.byType(BrushCanvasPanel),
      );
      expect(
        CanvasFloorInsets.maybeOf(tester.element(panel.first))?.insets.bottom,
        timeline,
        reason: '$host',
      );
    }
  });

  testWidgets('🗣️I-157: the brush\'s pill stands on whatever lies on the '
      'floor — the canvas, the main viewer, every sheet laid there — and on '
      'no sheet docked in a rail; stood on the strip, on none', (
    tester,
  ) async {
    await pumpApp(tester);
    final pill = find.byKey(const ValueKey<String>('canvas-brush-pill'));
    final brush = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .brushTool;
    void standsOn(Type host) {
      final values = find.descendant(
        of: find.byType(host),
        matching: find.byType(BrushValuesPill),
      );
      expect(values, findsOneWidget, reason: '$host');
      expect(
        tester.widget<BrushValuesPill>(values).brushTool,
        same(brush),
        reason: '$host — the workspace\'s brush',
      );
      expect(pill, findsOneWidget, reason: '$host — one pill in the app');
    }

    // The sheets open in their rail as the app opens.
    expect(
      find.byType(TimesheetTabHost),
      findsOneWidget,
      reason: '⛔premise: docked in its rail',
    );
    expect(
      find.descendant(of: find.byType(TimesheetTabHost), matching: pill),
      findsNothing,
    );
    standsOn(MainCanvasBrushHost);

    await tester.tap(floorButton(EditorWorkspace.mediaViewerTabId));
    await tester.pumpAndSettle();
    standsOn(MediaViewerTabHost);

    await carry(tester, sheets, () => railGroupButton(top(1)));
    for (final (slot, host) in [
      (1, TimesheetTabHost),
      (2, ConteTabHost),
      (3, CutEnvelopeTabHost),
    ]) {
      await tester.tap(railGroupButton(top(slot)));
      await tester.pumpAndSettle();
      standsOn(host);
    }

    await tapPanelsDrawerRow(tester, 'menu-window-brush-bar');
    expect(pill, findsNothing, reason: 'put away');
  });

  testWidgets('a button holding a panel that is no canvas-base panel finds no '
      'place on the top strip — and an empty slot beside the drawing', (
    tester,
  ) async {
    await pumpApp(tester);
    final gesture = await tester.startGesture(tester.getCenter(railGroupButton(media)));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    expect(railGroupButton(top(1)), findsNothing);
    expect(railGroupButton(leftSlot(3)), findsOneWidget);
    await gesture.moveTo(tester.getCenter(railGroupButton(leftSlot(3))));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(railGroupButton(media), findsNothing);
    expect(find.byType(MediaPoolPanel), findsOneWidget, reason: 'lands open');
    expect(
      tester.getRect(railGroupButton(leftSlot(3))).center.dx,
      lessThan(800),
      reason: 'on the left strip',
    );
  });

  testWidgets('a top strip button carried onto a side button JOINS its group, '
      'in front (Q2 a: 「사이드 띠 버튼 위에 놓으면 그 묶음에 들어간다」) — and '
      'onto a side strip\'s empty slot it is a button of its own', (
    tester,
  ) async {
    await pumpApp(tester);
    await carry(tester, sheets, () => railGroupButton(top(1)));

    await carry(
      tester,
      top(3),
      () => railGroupButton(onion),
      nudge: const Offset(0, 30),
    );
    expect(railGroupButton(top(3)), findsNothing);
    expect(find.byType(CutEnvelopeTabHost), findsOneWidget);
    expect(
      panelTabToLift('envelope'),
      findsOneWidget,
      reason: 'a tab of the onion\'s group now',
    );

    await carry(
      tester,
      top(2),
      () => railGroupButton(leftSlot(3)),
      nudge: const Offset(0, 30),
    );
    expect(railGroupButton(top(2)), findsNothing);
    expect(railGroupButton(leftSlot(3)), findsOneWidget);
    expect(find.byType(ConteTabHost), findsOneWidget, reason: 'lands open');
  });

  testWidgets('a group carried onto a side button joins it with its own front '
      'panel in front', (tester) async {
    await pumpApp(tester);
    await carry(
      tester,
      sheets,
      () => railGroupButton(onion),
      nudge: const Offset(0, 30),
    );
    expect(railGroupButton(sheets), findsNothing);
    expect(find.byType(TimesheetTabHost), findsOneWidget);
    expect(find.byType(CutEnvelopeTabHost), findsNothing);
  });

  testWidgets('no panel but the floor\'s own two lies on an emptied floor — '
      '「캔버스패널이랑 메인뷰어패널은 지금처럼 배경고정」', (tester) async {
    await pumpApp(tester);
    await tapPanelsDrawerRow(tester, 'panels-menu-item-canvas');
    await tapPanelsDrawerRow(tester, 'panels-menu-item-media-viewer');
    expect(mainCanvasPanel(), findsNothing);
    if (find.byType(TimesheetTabHost).evaluate().isEmpty) {
      await tester.tap(railGroupButton(sheets));
      await tester.pumpAndSettle();
    }
    final sheet = panelTabToLift('timesheet');
    final gesture = await tester.startGesture(tester.getCenter(sheet));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveTo(const Offset(500, 500));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(sheet, findsOneWidget, reason: 'still a tab of its group');
    expect(tester.getRect(find.byType(TimesheetTabHost)).width, lessThan(800));
  });

  testWidgets('the panel that lay on the floor leaving the top strip gives '
      'the floor back to the canvas', (tester) async {
    await pumpApp(tester);
    await carry(tester, sheets, () => railGroupButton(top(1)));
    expect(find.byType(TimesheetTabHost), findsOneWidget);

    await carry(
      tester,
      top(1),
      () => railGroupButton(leftSlot(3)),
      nudge: const Offset(0, 30),
    );
    expect(mainCanvasPanel(), findsOneWidget);
    expect(
      find.byType(TimesheetTabHost),
      findsOneWidget,
      reason: 'open beside the drawing now',
    );
    expect(
      tester.getRect(find.byType(TimesheetTabHost)).width,
      lessThan(800),
    );
  });

  testWidgets('a panel tab may come to the top strip by its empty slot, and '
      'onto no top strip button — a top button is one panel (Q2 a)', (
    tester,
  ) async {
    final conteTab = panelTabToLift('conte');
    await pumpApp(tester);
    await carry(tester, sheets, () => railGroupButton(top(1)));
    // Back to the sheets' own button beside the drawing, but the timesheet.
    await carry(
      tester,
      top(2),
      () => railGroupButton(sheets),
      nudge: const Offset(0, 30),
    );
    await carry(
      tester,
      top(3),
      () => railGroupButton(sheets),
      nudge: const Offset(0, 30),
    );
    expect(conteTab, findsOneWidget);

    // The conte's tab onto the timesheet's top button: refused.
    var gesture = await tester.startGesture(tester.getCenter(conteTab));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(railGroupButton(top(1))));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(railGroupButton(top(2)), findsNothing);
    expect(conteTab, findsOneWidget);

    // …and onto the strip's empty slot: a button of its own, laid.
    gesture = await tester.startGesture(tester.getCenter(conteTab));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(railGroupButton(top(2))));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(railGroupButton(top(2)), findsOneWidget);
    expect(conteTab, findsNothing);
    expect(find.byType(ConteTabHost), findsOneWidget);
    expect(mainCanvasPanel(), findsNothing);
  });

  testWidgets('the canvas-base panels are the sheets and the viewers — the '
      'ones whose content stands on the canvas base', (tester) async {
    await pumpApp(tester);
    // Every group that ships closed, opened, so every panel's tab is here.
    for (final groupId in [
      leftSlot(2),
      EditorWorkspace.rightGroupId,
      media,
      onion,
      EditorWorkspace.railGroupId(right: true, slot: 5),
    ]) {
      await tester.tap(railGroupButton(groupId));
      await tester.pumpAndSettle();
    }
    final declared = <String, bool>{
      for (final group in tester.widgetList<EditorPanelTabs>(
        find.byType(EditorPanelTabs),
      ))
        for (final tab in group.tabs) tab.id: tab.canvasBase,
    };
    expect(
      {
        for (final entry in declared.entries)
          if (entry.value) entry.key,
      },
      {
        EditorWorkspace.timesheetTabId,
        EditorWorkspace.conteTabId,
        EditorWorkspace.envelopeTabId,
        EditorWorkspace.mediaViewerTabId,
        EditorWorkspace.mediaViewerSubTabId,
      },
    );
    // The two in front of their groups say so of what they build.
    BrushCanvasPanel canvasPanelIn(Finder host) => tester.widget(
      find.descendant(of: host, matching: find.byType(BrushCanvasPanel)).first,
    );
    expect(canvasPanelIn(find.byType(TimesheetTabHost)).canvasBase, isTrue);
    expect(canvasPanelIn(mainCanvasPanel()).canvasBase, isFalse);
  });

  testWidgets('the layout keeps the top strip\'s buttons and what lay on the '
      'floor', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('floor_bands'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: HomePage(layoutStore: store),
        ),
      );
      await tester.pumpAndSettle();
    }

    openTestWindow(tester, const Size(1600, 1100));
    await open();
    await carry(tester, sheets, () => railGroupButton(top(1)));
    await tester.tap(railGroupButton(top(2)));
    await tester.pumpAndSettle();
    // The save is debounced 800 ms behind the last change.
    await tester.pump(const Duration(milliseconds: 900));
    Map<String, Object?>? saved;
    await settleAsync(tester, () async {
      saved = await tester.runAsync<Map<String, Object?>?>(store.load);
      return saved?['laidFloorTab'] == EditorWorkspace.conteTabId;
    });
    expect(saved?['laidFloorTab'], EditorWorkspace.conteTabId);

    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    await settleAsync(
      tester,
      () async => find.byType(ConteTabHost).evaluate().isNotEmpty,
    );
    expect(railGroupButton(top(3)), findsOneWidget);
    expect(find.byType(ConteTabHost), findsOneWidget);
    expect(mainCanvasPanel(), findsNothing);
  });
}
