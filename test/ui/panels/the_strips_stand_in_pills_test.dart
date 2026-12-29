import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_accents.dart';
import 'package:anicel/src/ui/brush/brush_bar_place.dart';
import 'package:anicel/src/ui/brush/brush_value_group.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineDrawingHeldColor;
import 'package:anicel/src/ui/widgets/strip_pill.dart';
import 'package:anicel/src/ui/workspace/strip_arrangement.dart';

import '../../helpers/brush_values_on_strip.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/test_window.dart';

/// 🗣️F-750-Q2 (유저 2026-12-25, 「띠는 가로 만들고」): the strips' clusters
/// stand in pills, and a strip too short for all of them gives some to the
/// other two.
void main() {
  Finder key(String value) => find.byKey(ValueKey<String>(value));

  /// The pill [button] stands in.
  Finder pillOf(Finder button) =>
      find.ancestor(of: button, matching: find.byType(StripPill));

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    openTestWindow(tester, size);
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
  }

  group('where the pills stand', () {
    // The app's own: undo's six, ten tools, five panels under them, and
    // five across.
    StripArrangement at(double down, {double top = 1000, int history = 6}) =>
        arrangeStrips(
          room: (down: down, top: top),
          history: history,
          tools: 10,
          panels: (beside: 5, across: 10),
        );
    final whole = StripPill.runOf(const [6, 10, 5]);
    final withoutUndo = StripPill.runOf(const [10, 5]);

    test('all of them beside the tools, where they have room', () {
      expect(at(whole), (historyOnTop: false, panelsAcross: false));
      expect(
        at(double.infinity),
        (historyOnTop: false, panelsAcross: false),
      );
    });

    test('undo goes first, and the panels only where that is not enough', () {
      expect(at(whole - 1), (historyOnTop: true, panelsAcross: false));
      expect(at(withoutUndo), (historyOnTop: true, panelsAcross: false));
      expect(at(withoutUndo - 1), (historyOnTop: true, panelsAcross: true));
    });

    test('a pill goes nowhere it does not fit', () {
      final undo = StripPill.gap + StripPill.extentOf(6);
      expect(at(whole - 1, top: undo).historyOnTop, isTrue);
      expect(at(whole - 1, top: undo - 1).historyOnTop, isFalse);
      final across = StripPill.extentOf(10);
      expect(at(across).panelsAcross, isTrue);
      expect(at(across - 1).panelsAcross, isFalse);
    });

    test('a strip held to its tools alone has no undo to give', () {
      expect(
        at(withoutUndo, history: 0),
        (historyOnTop: false, panelsAcross: false),
      );
      expect(
        at(withoutUndo - 1, history: 0),
        (historyOnTop: false, panelsAcross: true),
      );
    });
  });

  test('a run is as long as its pills lie', () {
    expect(StripPill.extentOf(1), StripPill.thickness);
    expect(
      StripPill.extentOf(3),
      3 * ToolsPanel.buttonExtent +
          2 * StripPill.buttonGap +
          2 * StripPill.pad,
    );
    expect(
      StripPill.runOf(const [1, 3]),
      StripPill.extentOf(1) + StripPill.gap + StripPill.extentOf(3),
    );
    expect(
      StripPill.runOf(const [0, 1, 0, 3]),
      StripPill.runOf(const [1, 3]),
      reason: 'a pill of no button does not stand',
    );
  });

  /// Every tool of the column, whole on the screen.
  void expectTheToolsWhole(WidgetTester tester) {
    final column = key('tools-panel');
    final seen = tester.getRect(
      find.ancestor(
        of: column,
        matching: find.byType(SingleChildScrollView),
      ).first,
    );
    expect(tester.getRect(column).bottom, lessThanOrEqualTo(seen.bottom));
    expect(tester.getRect(column).top, seen.top);
  }

  testWidgets('a window with the room: undo, the tools and the panels down '
      'one strip, each in a pill as long as its buttons', (tester) async {
    await pumpAt(tester, const Size(1600, 1100));
    final undo = pillOf(key('undo-button'));
    final tools = pillOf(key('tool-brush-button'));
    final panels = pillOf(railGroupButton(EditorWorkspace.leftGroupId));
    expect(tester.getRect(undo).height, StripPill.extentOf(6));
    expect(tester.getRect(tools).height, StripPill.extentOf(10));
    expect(
      [
        tester.getRect(tools).top - tester.getRect(undo).bottom,
        tester.getRect(panels).top - tester.getRect(tools).bottom,
      ],
      [StripPill.gap, StripPill.gap],
    );
    for (final pill in [undo, tools, panels]) {
      expect(tester.getRect(pill).left, StripPill.margin);
      expect(tester.getRect(pill).width, StripPill.thickness);
    }
    expectTheToolsWhole(tester);

    // Across, the button that shows the two colours with the other panels'
    // (유저 2026-12-26: 「컬러패널도 일반 패널이니까 독립되지 않도록」).
    final colours = pillOf(railGroupButton(EditorWorkspace.rightGroupId));
    expect(tester.getRect(colours).height, StripPill.extentOf(5));
    expect(
      tester.getRect(railGroupButton(EditorWorkspace.rightGroupId)).top,
      tester.getRect(colours).top + StripPill.pad,
      reason: 'first of them, as it was',
    );
  });

  testWidgets('🎯a tablet on its side: undo stands on the top strip, and '
      'every tool is whole', (tester) async {
    await pumpAt(tester, const Size(1475, 995));
    final undo = tester.getRect(pillOf(key('undo-button')));
    final settings = tester.getRect(pillOf(key('top-strip-settings-button')));
    expect(undo.top, settings.top);
    expect(undo.height, StripPill.thickness);
    expect(undo.width, StripPill.extentOf(6));
    expect(
      undo.right + StripPill.gap,
      tester.getRect(pillOf(key('project-tab-0'))).left,
    );
    expectTheToolsWhole(tester);
    expect(
      tester.getRect(railGroupButton(EditorWorkspace.leftGroupId)).left,
      lessThan(StripPill.stripExtent),
      reason: 'the panels stay beside the tools',
    );
  });

  testWidgets('🎯a phone on its side: the panels\' buttons stand across, and '
      'their panels open where they did', (tester) async {
    await pumpAt(tester, const Size(1000, 557));
    expectTheToolsWhole(tester);
    final button = railGroupButton(EditorWorkspace.leftGroupId);
    expect(
      tester.getRect(button).left,
      greaterThan(1000 - StripPill.stripExtent),
    );
    final across = pillOf(railGroupButton(EditorWorkspace.rightGroupId));
    expect(
      tester.getRect(across),
      tester.getRect(pillOf(button)),
      reason: 'one pill of all the panels\'',
    );
    expect(tester.getRect(across).height, StripPill.extentOf(10));
    final body = key('rail-group-body-${EditorWorkspace.leftGroupId}');
    expect(body, findsOneWidget, reason: '⛔premise: its panel is open');
    expect(tester.getRect(body).left, lessThan(500));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(body, findsNothing);
  });

  testWidgets('a strip held to its tools alone leaves no undo on the top one '
      'either', (tester) async {
    await pumpAt(tester, const Size(1475, 995));
    expect(key('undo-button'), findsOneWidget, reason: '⛔premise');
    tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip))
        .panelsMenu
        .setRailToolsOnly(true);
    await tester.pumpAndSettle();
    expect(key('undo-button'), findsNothing);
    expectTheToolsWhole(tester);
  });

  testWidgets('🎯the brush\'s bar put on the top strip keeps its whole room: '
      'undo goes back beside the tools for it, and up again after', (
    tester,
  ) async {
    await pumpAt(tester, const Size(1000, 995));
    double top() => tester.getRect(pillOf(key('undo-button'))).top;
    double aside() => tester.getRect(pillOf(key('undo-button'))).left;
    expect(top(), StripPill.margin, reason: '⛔premise: on the top strip');

    await standBrushValuesOnStrip(tester);
    expect(aside(), StripPill.margin);
    expect(top(), greaterThan(StripPill.stripExtent));
    expect(
      tester.getSize(key('top-strip-size-bar')).width,
      BrushValueBars.fullBar,
    );

    tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip))
        .panelsMenu
        .brushBar
        .stand(place: BrushBarPlace.home);
    await tester.pumpAndSettle();
    expect(top(), StripPill.margin);
  });

  testWidgets('the shown project fills its pill, and the view pill ends in '
      'half circles as the strips\' do', (tester) async {
    await pumpAt(tester, const Size(1600, 1100));
    final tab = tester.getRect(key('project-tab-0'));
    final tray = tester.getRect(pillOf(key('project-tab-0')));
    expect(tab, tray.deflate(StripPill.pad));

    final pill = tester.widget<DecoratedBox>(key('canvas-view-pill').first);
    final shape = (pill.decoration as ShapeDecoration).shape;
    expect(
      (shape as RoundedSuperellipseBorder).borderRadius,
      const BorderRadius.all(Radius.circular(CanvasCapsule.barPillHeight / 2)),
    );
  });

  // The sizes the app tells itself on each, at the scale it opens at.
  for (final (window, size, insets, ground) in const [
    (
      'a phone upright',
      Size(491, 1065),
      EdgeInsets.fromLTRB(0, 74, 0, 43),
      false,
    ),
    (
      'a phone on its side',
      Size(1065, 491),
      EdgeInsets.fromLTRB(74, 0, 74, 26),
      false,
    ),
    (
      'a third of a tablet',
      Size(400, 930),
      EdgeInsets.fromLTRB(0, 30, 0, 25),
      false,
    ),
    ('a desktop window pulled low', Size(1250, 400), EdgeInsets.zero, false),
    // Under 370 the top strip's own need the corner the right one's pills
    // have beside them on a wider window.
    (
      'a small phone at 130%',
      Size(346, 615),
      EdgeInsets.fromLTRB(0, 23, 0, 0),
      false,
    ),
    ('the narrowest', Size(320, 900), EdgeInsets.zero, false),
    ('the narrowest beside a ground', Size(300, 900), EdgeInsets.zero, true),
  ]) {
    testWidgets('🚨$window: nothing runs over, and no pill stands under the '
        'notch', (tester) async {
      AppColors.accentSettings.value = AppAccentSettings(stripGround: ground);
      addTearDown(
        () => AppColors.accentSettings.value = const AppAccentSettings(),
      );
      openTestWindow(tester, size, insets: insets);
      await tester.pumpWidget(const MaterialApp(home: HomePage()));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final pills = find.byType(StripPill);
      expect(pills, findsAtLeastNWidgets(6), reason: '⛔premise');
      for (final pill in pills.evaluate()) {
        final name = (pill.widget as StripPill).debugLabel;
        final box = tester.getRect(find.byWidget(pill.widget));
        expect(box.left, greaterThanOrEqualTo(insets.left), reason: name);
        expect(box.top, greaterThanOrEqualTo(insets.top), reason: name);
        expect(
          box.right,
          lessThanOrEqualTo(size.width - insets.right),
          reason: name,
        );
        // ⛔Not the home bar's: it draws over what stands there (유저, on
        // `HomePage`'s safe area).
      }
    });
  }

  testWidgets('a keyboard slid over the window moves no pill', (tester) async {
    await pumpAt(tester, const Size(1600, 1100));
    final before = tester.getRect(key('undo-button'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(tester.getRect(key('undo-button')), before);
  });

  for (final mode in AppColorMode.values) {
    testWidgets('${mode.name}: beside a ground the strips, their pills and '
        'what is shown in one are three tones', (tester) async {
      AppColors.accentSettings.value = AppAccentSettings(
        mode: mode,
        stripGround: true,
      );
      addTearDown(
        () => AppColors.accentSettings.value = const AppAccentSettings(),
      );
      await pumpAt(tester, const Size(1600, 1100));
      // Told apart by what stands on them, not by a line: each step at
      // least a tenth.
      double step(Color a, Color b) {
        final one = a.computeLuminance() + 0.05;
        final other = b.computeLuminance() + 0.05;
        return one > other ? one / other : other / one;
      }

      expect(step(AppColors.strip, AppColors.pill), greaterThan(1.2));
      expect(step(AppColors.pill, AppColors.pillShown), greaterThan(1.15));
      for (final side in ['tool-left', 'tool-right']) {
        expect(
          tester.renderObject(key('editor-panel-dock-$side')),
          paints..rect(color: AppColors.strip),
          reason: side,
        );
      }
      expect(
        tester.renderObject(pillOf(key('tool-brush-button'))),
        paints..rrect(color: AppColors.pill),
      );
    });
  }

  test('the light panels leave the timeline\'s white paper to be seen', () {
    expect(
      (timelineDrawingHeldColor.computeLuminance() + 0.05) /
          (AppPalette.light.surface.computeLuminance() + 0.05),
      greaterThan(1.2),
    );
  });
}
