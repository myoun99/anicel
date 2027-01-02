import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/named_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/the_layer_panel.dart';

/// 🗣️유저 2026-12-29 (card layers-have-a-panel-of-their-own): the layer
/// panel is the timeline's rows in another place — the same rows in its
/// order, their buttons the same buttons — and its views are in its ⋮
/// (「기존 패널 규칙대로 점선안에 넣는방식」), kept with the panel layout.
void main() {
  Future<EditorSessionManager> pumpTheApp(
    WidgetTester tester, {
    WorkspaceLayoutStore? store,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
  }

  /// The tabs of the group on the left strip's fourth button, opened by it.
  Future<List<String>> theFourthButtonOpens(WidgetTester tester) async {
    await tester.tap(railGroupButton('rail-L4'));
    await tester.pumpAndSettle();
    return tester
        .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
        .singleWhere((shown) => shown.groupId == 'rail-L4')
        .tabs
        .map((tab) => tab.id)
        .toList();
  }

  testWidgets('🚨it stands in no arrangement until it is turned on: the '
      'fourth button opens the effects alone', (tester) async {
    await pumpTheApp(tester);
    expect(await theFourthButtonOpens(tester), [EditorWorkspace.effectsTabId]);
  });

  testWidgets('🎯turned on, it opens in the effects\' group', (tester) async {
    await pumpTheApp(tester);
    await openTheLayerPanel(tester);
    final group = tester
        .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
        .singleWhere(
          (shown) => shown.tabs.any(
            (tab) => tab.id == EditorWorkspace.layersTabId,
          ),
        );
    expect(group.groupId, 'rail-L4');
    expect(
      [for (final tab in group.tabs) tab.id],
      contains(EditorWorkspace.effectsTabId),
    );
  });

  testWidgets('🚨an arrangement 1.0.1 saved gains no tab, and one it was '
      'turned on in keeps it', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('layers_layout'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await pumpTheApp(tester, store: store);
    await openTheLayerPanel(tester);
    await tester.pump(const Duration(milliseconds: 900));
    Map<String, Object?>? saved;
    await settleAsync(tester, () async {
      saved = await tester.runAsync<Map<String, Object?>?>(store.load);
      final layout = saved?['layout'];
      return '$layout'.contains(EditorWorkspace.layersTabId);
    });
    await tester.pumpWidget(const SizedBox.shrink());

    // As it was left.
    await pumpTheApp(tester, store: store);
    await settleAsync(
      tester,
      () => find.byType(LayersPanel).evaluate().isNotEmpty,
    );
    expect(find.byType(LayersPanel), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());

    // As 1.0.1 wrote it: it knew of no such tab, on or away. The stopwatch
    // stands beside the effects, so what is read is told from the first
    // arrangement.
    final docks = (saved!['layout']! as Map)['docks']! as Map;
    docks['rail-L4'] = {
      'tabs': [EditorWorkspace.effectsTabId, EditorWorkspace.stopwatchTabId],
      'active': EditorWorkspace.effectsTabId,
    };
    docks['rail-R2'] = {
      'tabs': [EditorWorkspace.timesheetTabId],
      'active': EditorWorkspace.timesheetTabId,
    };
    saved!
      ..remove('layersView')
      ..['hiddenTabs'] = <String>[]
      ..['openRails'] = <String>[];
    await tester.runAsync(() => store.save(saved!));
    await pumpTheApp(tester, store: store);
    await lendBothClocks(tester, rounds: 10);
    await tester.pumpAndSettle();
    expect(await theFourthButtonOpens(tester), [
      EditorWorkspace.effectsTabId,
      EditorWorkspace.stopwatchTabId,
    ]);
  });

  /// The layer ids of the rows a rail names under [prefix], top to bottom.
  List<String> rowsDown(WidgetTester tester, String prefix) {
    final named = find.namedWhere((name) => name.startsWith(prefix));
    final rows = [
      for (final element in named.evaluate())
        (
          top: (element.renderObject! as RenderBox)
              .localToGlobal(Offset.zero)
              .dy,
          id: nameOf(element)!.substring(prefix.length),
        ),
    ]..sort((a, b) => a.top.compareTo(b.top));
    return [for (final row in rows) row.id];
  }

  testWidgets('its rows are the timeline\'s, in its order, and an eye '
      'pressed there is the row\'s', (tester) async {
    final session = await pumpTheApp(tester);
    session.layerStack.addLayerOfKind(LayerKind.animation);
    session.layerStack.addLayerOfKind(LayerKind.animation);
    await tester.pumpAndSettle();
    await openTheLayerPanel(tester);

    final rows = rowsDown(tester, 'layers-layer-name-');
    expect(rows.length, greaterThan(2));
    // As many as it has room for, each cel's own lines among them, from
    // where the one stood on is in sight.
    final timeline = rowsDown(tester, 'timeline-layer-name-');
    expect(
      rows,
      timeline.skip(timeline.indexOf(rows.first)).take(rows.length),
    );

    final row = session.activeLayer!;
    expect(row.isVisible, isTrue);
    final eye = find.named('layers-layer-visibility-${row.id}');
    await tester.ensureVisible(eye);
    await tester.pumpAndSettle();
    await tester.tap(eye);
    await tester.pumpAndSettle();
    expect(session.layerById(row.id)!.isVisible, isFalse);
  });

  testWidgets('🚨Shift and a row\'s key stand on the layer inside the cel '
      'over or under, with the row where it is (F-761)', (tester) async {
    final session = await pumpTheApp(tester);
    final row = drawingRow(session, const [4]);
    session.selectFrameIndex(0);
    final cel = celsFirstShownIn(session.layerById(row)!).first.cel;
    session.celLayers.add(row, cel);
    await tester.pumpAndSettle();
    int stood() => session.standingCelLayers.numberIn(
      row,
      session.layerById(row)!.frameById(cel)!,
    );
    Future<int> press(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(session.activeLayerId, row);
      expect(session.playheadCursors.cutFrame.value, 0);
      return stood();
    }

    final top = stood();
    final under = await press(LogicalKeyboardKey.arrowDown);
    expect(under, isNot(top));
    expect(await press(LogicalKeyboardKey.arrowUp), top);
  });

  testWidgets('its views are in its ⋮, and a restart opens it in the ones '
      'it was left in', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('layers_view'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await pumpTheApp(tester, store: store);
    await openTheLayerPanel(tester);

    expect(
      (await readPanelSetting(tester, 'layers', 'layers-order')).enabled,
      isFalse,
      reason: 'the order is the listed cels\' alone',
    );
    await pickPanelSetting(tester, 'layers', 'layers-rows');
    await pickPanelSetting(tester, 'layers', 'layers-view');
    await pickPanelSetting(tester, 'layers', 'layers-order');
    await pickPanelSetting(tester, 'layers', 'layers-pictures-large');
    final left = tester.widget<LayersPanel>(find.byType(LayersPanel)).view;
    expect(left.allLayers, isFalse);
    expect(left.allCels, isTrue);
    expect(left.topDown, isTrue);

    await tester.pump(const Duration(milliseconds: 900));
    Object? saved;
    await settleAsync(tester, () async {
      final payload = await tester.runAsync<Map<String, Object?>?>(store.load);
      saved = payload?['layersView'];
      return saved is Map && (saved! as Map)['pictures'] == 'large';
    });
    expect(saved, left.toJson());

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpTheApp(tester, store: store);
    LayersPanel? shown() =>
        tester.widgetList<LayersPanel>(find.byType(LayersPanel)).firstOrNull;
    await settleAsync(tester, () => shown()?.view == left);
    expect(shown()?.view, left);
  });
}
