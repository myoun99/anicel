import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/drawn_icons.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

/// 🗣️simple-icons-that-fill-when-on (유저 2027-01-01, 「모두 안 1로」): the
/// four attach entries each wear a picture of what they make — above or
/// under the base, filled where it mirrors the base's exposures.
///
/// ↩️They wore the rail's own arrow, flipped for the ones above (① 유저
/// 확정), so FREE and SYNCED looked the same.
void main() {
  testWidgets('each attach entry wears the picture of what it makes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-toolbar-add-layer-button')),
    );
    await tester.pumpAndSettle();

    for (final (keyValue, icon) in const [
      ('add-layer-attach-free-above', DrawnIcons.attachFreeAbove),
      ('add-layer-attach-free-below', DrawnIcons.attachFreeBelow),
      ('add-layer-attach-above', DrawnIcons.attachSyncedAbove),
      ('add-layer-attach-below', DrawnIcons.attachSyncedBelow),
    ]) {
      final row = find.byKey(ValueKey<String>(keyValue));
      expect(
        tester.widget<PopupMenuItem<PanelFlyoutItem>>(row).value!.icon,
        icon,
        reason: keyValue,
      );
      expect(
        find.descendant(of: row, matching: find.byIcon(icon)),
        findsOneWidget,
        reason: keyValue,
      );
    }
  });
}
