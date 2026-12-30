import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';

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

  Future<void> openThePanel(WidgetTester tester) async {
    await tester.tap(railGroupButton('rail-L4'));
    await tester.pumpAndSettle();
    final tab = find.byKey(
      const ValueKey<String>('panel-tab-${EditorWorkspace.layersTabId}'),
    );
    if (tab.evaluate().isNotEmpty) {
      await tester.tap(tab.first);
      await tester.pumpAndSettle();
    }
    expect(find.byType(LayersPanel), findsOneWidget);
  }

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
    await openThePanel(tester);

    final rows = rowsDown(tester, 'layers-layer-name-');
    expect(rows.length, greaterThan(2));
    expect(rows, rowsDown(tester, 'timeline-layer-name-'));

    final row = session.activeLayer!;
    expect(row.isVisible, isTrue);
    final eye = find.named('layers-layer-visibility-${row.id}');
    await tester.ensureVisible(eye);
    await tester.pumpAndSettle();
    await tester.tap(eye);
    await tester.pumpAndSettle();
    expect(session.layerById(row.id)!.isVisible, isFalse);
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
    await openThePanel(tester);

    expect(
      (await readPanelSetting(tester, 'layers', 'layers-order')).enabled,
      isFalse,
      reason: 'the order is the listed cels\' alone',
    );
    await pickPanelSetting(tester, 'layers', 'layers-view');
    await pickPanelSetting(tester, 'layers', 'layers-order');
    await pickPanelSetting(tester, 'layers', 'layers-pictures-large');
    final left = tester.widget<LayersPanel>(find.byType(LayersPanel)).view;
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
