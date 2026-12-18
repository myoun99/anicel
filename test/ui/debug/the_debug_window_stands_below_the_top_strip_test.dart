import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';

/// 🧪the-debug-window-keeps-the-open-file-submenu-shut (검증/메인PC
/// 2026-12-18, Galaxy Tab): the window laid over the app stands below the
/// editor's top strip — which itself stands under the status bar — so the
/// strip's PROJECT and SETTINGS buttons are pressed whole. ↩️Its top was 44
/// from the screen's edge, and on the tablet its head lay over the lower
/// half of both buttons: pressed there, neither opened.
void main() {
  testWidgets('under a status bar the window stands below the strip, both '
      'its buttons above it', (tester) async {
    // The tablet's ratio, and a status bar 24 logical pixels tall.
    tester.view
      ..devicePixelRatio = 1.75
      ..physicalSize = const Size(1600 * 1.75, 1000 * 1.75)
      ..padding = const FakeViewPadding(top: 42);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // As main.dart lays it: over every route.
        builder: (context, child) => DebugWindowHost(child: child!),
        home: HomePage(initialProject: createDefaultProject()),
      ),
    );
    await tester.pumpAndSettle();

    final windowTop = tester
        .getTopLeft(find.byKey(DebugWindowHost.placeKey))
        .dy;
    for (final button in [
      'top-strip-project-button',
      'top-strip-settings-button',
    ]) {
      expect(
        tester.getRect(find.byKey(ValueKey<String>(button))).bottom,
        lessThanOrEqualTo(windowTop),
        reason: '$button lies whole above the window',
      );
    }
    // And no lower than the strip's end (its seam below it): the window
    // holds the screen under it.
    final stripEnd = tester.getRect(find.byType(EditorTopStrip)).bottom;
    expect(windowTop, lessThanOrEqualTo(stripEnd + 1.5));
  });
}
