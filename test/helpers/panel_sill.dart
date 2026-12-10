import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/panels/panel_sill.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// The ⋮ on the sill of the panel [keyValue] (`PanelSill`).
Finder thePanelsSettings(String keyValue) =>
    find.byKey(ValueKey<String>('$keyValue-settings'));

/// Opens the ⋮ on the sill of the panel [keyValue] and settles.
Future<void> openPanelSettings(WidgetTester tester, String keyValue) async {
  await tester.tap(thePanelsSettings(keyValue));
  await tester.pumpAndSettle();
}

/// Opens the ⋮ of the panel [keyValue] and picks its row [rowKey].
Future<void> pickPanelSetting(
  WidgetTester tester,
  String keyValue,
  String rowKey,
) async {
  await openPanelSettings(tester, keyValue);
  await tester.tap(find.byKey(ValueKey<String>(rowKey)));
  await tester.pumpAndSettle();
}

/// The row [rowKey] as the ⋮ of the panel [keyValue] lists it now — the ⋮
/// opened to read it and closed again.
Future<PanelFlyoutItem> readPanelSetting(
  WidgetTester tester,
  String keyValue,
  String rowKey,
) async {
  await openPanelSettings(tester, keyValue);
  // The row's key sits ON the PopupMenuItem itself, its entry its value.
  final row = tester
      .widget<PopupMenuItem<PanelFlyoutItem>>(
        find.byKey(ValueKey<String>(rowKey)),
      )
      .value!;
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
  return row;
}

/// [panel] under its sill, as its tab group stands them: [actions], then
/// the ⋮ listing [settings] (`PanelSill`) — for a panel pumped alone.
Widget underItsSill(
  String keyValue, {
  required Widget panel,
  List<Widget> actions = const [],
  List<PanelFlyoutEntry> Function()? settings,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Align(
      alignment: Alignment.centerRight,
      child: PanelSill(
        keyValue: keyValue,
        actions: actions,
        settings: settings,
      ),
    ),
    Expanded(child: panel),
  ],
);
