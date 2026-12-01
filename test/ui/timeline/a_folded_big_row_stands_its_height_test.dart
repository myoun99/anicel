import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineBigRowRows;
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';

import '../../helpers/screens_left_of_the_engine.dart';

/// 🗣️유저 2026-08-21: 「간편오버레이 높이도 해당 행 높이에따라서 맞춤. 이 높이
/// 맞추는건 타임라인의 간편오버레이든 동일하게」 — so a row stood BIG (I-187)
/// folds into a row three rows tall, its controls on the first line as in
/// the panel. ↩️It folded into one row whatever the row stood.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});

  testWidgets('🚨folded on a big row, the timeline\'s row stands the row\'s '
      'own height, and its controls stand it big', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: createDefaultProject()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-timeline-button')),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final row = session.currentRow;
    expect(row, isA<LayerRowAddress>(), reason: '⛔전제: a layer row stood on');

    await tester.tap(
      find.byKey(const ValueKey<String>('floating-bottom-collapse')),
    );
    await tester.pumpAndSettle();
    double foldedHeight() => tester
        .widget<CollapsedRowOverlay>(find.byType(CollapsedRowOverlay))
        .height;
    bool controlsBig() => tester
        .widget<TimelineLayerControlsRow>(
          find.descendant(
            of: find.byType(CollapsedRowOverlay),
            matching: find.byType(TimelineLayerControlsRow),
          ),
        )
        .big;
    final one = foldedHeight();
    expect(controlsBig(), isFalse, reason: '⛔전제');

    session.railView.bigRowIds.value = {(row! as LayerRowAddress).layerId};
    await tester.pumpAndSettle();
    expect(foldedHeight(), one * timelineBigRowRows);
    expect(controlsBig(), isTrue);

    session.railView.bigRowIds.value = const {};
    await tester.pumpAndSettle();
    expect(foldedHeight(), one);
  });
}
