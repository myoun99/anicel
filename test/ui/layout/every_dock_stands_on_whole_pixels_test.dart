import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_dock_host.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/rail_group_button.dart';

/// Every dock's four edges lie on whole device pixels, whatever height a
/// hand left the bottom one at.
///
/// Card every-control-lights-without-its-regions-image (검증/서피스
/// 2027-01-02): the bottom dock was laid at the height a hand left, or half
/// the window's, as it came. On the Surface (1.5 × 0.8) it stood at device
/// 958.5: its icons lay across two pixels, and the cut's name went down one
/// as the region under it was drawn from its image and no longer live.
///
/// ⚠️The heights are `lib/src/ui/workspace/workspace_docks.dart`'s, named in
/// what fails ([_heights]): a change to that file picks this one.
const _heights = 'lib/src/ui/workspace/workspace_docks.dart';

void main() {
  Finder region() =>
      find.byKey(const ValueKey<String>('floating-bottom-region'));

  /// The docks that show, and where the edges of each are off the grid.
  ({int docks, List<String> off}) docksOffTheGrid(double ratio) {
    var docks = 0;
    final off = <String>[];
    for (final dock in StillRaster.census) {
      final label = dock.debugLabel;
      if (!dock.attached || !label.startsWith('dock:')) {
        continue;
      }
      docks += 1;
      final box = dock.localToGlobal(Offset.zero) & dock.size;
      for (final (side, edge) in [
        ('left', box.left),
        ('top', box.top),
        ('right', box.right),
        ('bottom', box.bottom),
      ]) {
        final device = edge * ratio;
        if ((device - device.roundToDouble()).abs() > 1e-3) {
          off.add('$label $side ${device.toStringAsFixed(3)}');
        }
      }
    }
    return (docks: docks, off: off);
  }

  // The Surface's own, then what Windows ships.
  for (final ratio in const [1.2, 1.25, 1.5, 1.75]) {
    testWidgets('at $ratio, pulled to any height', (tester) async {
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = const Size(2400, 1499);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      );
      await tester.pumpAndSettle();
      for (final group in const ['rail-R2', 'rail-R3', 'rail-R4']) {
        await tester.tap(railGroupButton(group));
        await tester.pumpAndSettle();
      }

      final heights = <double>{};
      void onTheGrid(String where) {
        final (:docks, :off) = docksOffTheGrid(ratio);
        expect(docks, greaterThan(3), reason: 'premise: docks show');
        expect(off, isEmpty, reason: where);
        heights.add(tester.getSize(region()).height);
      }

      Future<void> pull(double by) async {
        await tester.drag(
          find.byKey(const ValueKey<String>('dock-resize-bottom')),
          Offset(0, by),
        );
        await tester.pumpAndSettle();
      }

      onTheGrid('as it opens');
      for (final by in const [-41.37, -3.3, 17.61]) {
        await pull(by);
        onTheGrid('pulled by $by');
      }
      await pull(-2000);
      onTheGrid('at the most a hand takes it to');
      expect(
        railPosition(tester, right: true).maxScrollExtent,
        greaterThan(0),
        reason: 'premise: the column beside it holds more than it shows — '
            'its last panel is cut off where the dock\'s place begins',
      );
      // Stood on its side it needs more than any dock's least.
      await tester.tap(
        find.byKey(
          const ValueKey<String>('timeline-orientation-toggle-button'),
        ),
      );
      await tester.pumpAndSettle();
      await pull(2000);
      onTheGrid('at the least');
      expect(heights, hasLength(6), reason: 'premise: every pull moved it');

      final tabs = tester
          .widget<EditorPanelTabs>(
            find.descendant(
              of: region(),
              matching: find.byType(EditorPanelTabs),
            ),
          )
          .tabs;
      expect(
        tester.getSize(region()).height,
        greaterThanOrEqualTo(panelGroupFloorExtent(tabs)),
        reason: 'the least is what its panels are laid whole in ($_heights)',
      );
    });

    // Its row is as tall as its words, whatever that comes to. One that the
    // dock is too short for says so itself: an overflow fails the test.
    for (final scale in const [1.0, 1.35, 2.0]) {
      testWidgets('at $ratio with words $scale times as large, folded, it '
          'holds its row', (tester) async {
        tester.view.devicePixelRatio = ratio;
        tester.view.physicalSize = const Size(2400, 1499);
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(theme: buildAppTheme(), home: const HomePage()),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('floating-bottom-collapse')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(CollapsedRowOverlay), findsOneWidget);
        expect(docksOffTheGrid(ratio).off, isEmpty, reason: _heights);
      });
    }
  }
}
