import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/layers_panel.dart';

import 'settings_flyout.dart';

/// Turns the layer panel on in the list of panels — it stands in no
/// arrangement until then — and brings it to the front of its group.
Future<void> openTheLayerPanel(WidgetTester tester) async {
  await tapPanelsDrawerRow(
    tester,
    'panels-menu-item-${EditorWorkspace.layersTabId}',
  );
  final tab = find.byKey(
    const ValueKey<String>('panel-tab-${EditorWorkspace.layersTabId}'),
  );
  await tester.tap(tab.first);
  await tester.pumpAndSettle();
  expect(find.byType(LayersPanel), findsOneWidget, reason: '⛔CONTROL');
}
