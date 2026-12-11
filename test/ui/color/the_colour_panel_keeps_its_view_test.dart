import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/color/color_hsv_panel.dart';
import 'package:anicel/src/ui/color/color_panels.dart';
import 'package:anicel/src/ui/color/color_square_panel.dart';
import 'package:anicel/src/ui/color/color_wheel_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/panel_sill.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settings_flyout.dart';
import '../../helpers/settle_async.dart';

/// 🗣️F-684 (유저 2026-12-10): the colour panel's view is picked in the ⋮
/// on its sill — and, a view preference, it is kept where the panel layout
/// is, as the brush library's are (F-73 ①).
void main() {
  Future<void> pumpHome(
    WidgetTester tester, {
    WorkspaceLayoutStore? store,
  }) async {
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openColour(WidgetTester tester) async {
    await tester.tap(railGroupButton(EditorWorkspace.rightGroupId));
    await tester.pumpAndSettle();
  }

  /// The floor the colour tab states to its group.
  double? floorOfTheColour(WidgetTester tester) => tester
      .widget<EditorPanelTabs>(
        find
            .ancestor(
              of: find.byKey(const ValueKey<String>('panel-tab-color')),
              matching: find.byType(EditorPanelTabs),
            )
            .first,
      )
      .tabs
      .singleWhere((tab) => tab.id == EditorWorkspace.colorTabId)
      .minContentHeight;

  double? floorOf(WidgetTester tester, ColorPickerView view) =>
      ColorPickerPanel.contentExtentIn(
        tester.element(find.byType(ColorPickerPanel)),
        ColorPickerKind.color,
        view: view,
      );

  testWidgets('the ⋮ on the colour\'s sill shows the view it picks, and the '
      'tab\'s floor is that view\'s', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester);
    await openColour(tester);
    expect(find.byType(ColorWheelPanel), findsOneWidget, reason: 'the wheel');
    expect(floorOfTheColour(tester), floorOf(tester, ColorPickerView.wheel));

    for (final (view, picker) in [
      (ColorPickerView.square, ColorSquarePanel),
      (ColorPickerView.hsv, ColorHsvPanel),
    ]) {
      await pickPanelSetting(tester, 'color', 'color-view-${view.name}');
      expect(find.byType(picker), findsOneWidget, reason: '$view');
      expect(find.byType(ColorWheelPanel), findsNothing, reason: '$view');
      expect(floorOfTheColour(tester), floorOf(tester, view), reason: '$view');
      final row = await readPanelSetting(
        tester,
        'color',
        'color-view-${view.name}',
      );
      // The view in force as current, in colour: never ticked as a toggle
      // is (F-691 — 「선택 표시는 색상만」).
      expect(row.selected, isTrue, reason: 'the ⋮ shows $view current');
      expect(row.checked, isNull, reason: '$view is not a toggle');
    }
    expect(
      floorOf(tester, ColorPickerView.hsv),
      isNot(floorOf(tester, ColorPickerView.wheel)),
      reason: '⛔premise: the views state floors apart',
    );
  });

  testWidgets('the layout file keeps it — a restart opens the colour in the '
      'view it was left in, and a workspace reset brings the wheel back', (
    tester,
  ) async {
    // Real file IO only inside runAsync — awaited on the fake clock a
    // testWidgets body runs on, createTemp never completes.
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('colour_view'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpHome(tester, store: store);
    await openColour(tester);

    await pickPanelSetting(tester, 'color', 'color-view-square');
    // The save is debounced 800 ms behind the last change; the write is real
    // IO whose steps complete in real time and continue on the fake clock.
    await tester.pump(const Duration(milliseconds: 900));
    Object? saved;
    await settleAsync(tester, () async {
      final payload = await tester.runAsync<Map<String, Object?>?>(store.load);
      saved = payload?['colorView'];
      return saved == 'square';
    });
    expect(saved, 'square', reason: 'the pick is the change that saved');

    // A restart: the old workspace goes, a new one reads the same file.
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpHome(tester, store: store);
    await settleAsync(
      tester,
      () => find.byType(ColorSquarePanel).evaluate().isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ColorSquarePanel), findsOneWidget);

    await tapPanelsDrawerRow(tester, 'menu-window-reset-layout');
    if (find.byType(ColorPickerPanel).evaluate().isEmpty) {
      await openColour(tester);
    }
    expect(
      find.byType(ColorWheelPanel),
      findsOneWidget,
      reason: 'every field the save writes is reset — the view too',
    );
  });
}
