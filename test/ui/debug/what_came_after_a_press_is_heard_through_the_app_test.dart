import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/press_aftermath.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';

import '../../helpers/panel_finders.dart';

/// H121 · F-642 (검증/서피스 2026-12-04): a press anywhere in the window is
/// heard from the window's one input entry, and what the session announces
/// and the drag preview it writes after it are kept with how long after and
/// by whom ([PressAftermath]) — the debug window writes them.
void main() {
  testWidgets('a press in the window starts the hearing, and the session\'s '
      'change, its stand, and its drag preview written and emptied after it '
      'are each heard', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    PressAftermath.debugMicros = () => 0;
    addTearDown(() {
      PressAftermath.debugMicros = null;
      PressAftermath.forget();
    });
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorTopStrip>(find.byType(EditorTopStrip).first)
        .projects
        .sessions
        .first;
    PressAftermath.forget();

    // The middle button pans the view: no stroke, no edit.
    final press = await tester.startGesture(
      tester.getCenter(mainCanvasView()),
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    session.notifyChanged();
    session.notifyStood();
    session.dragPreview.value = const BlockMoveDragPreview(previewLayers: {});
    session.dragPreview.value = null;

    final rows = PressAftermath.lines().skip(1);
    await press.up();
    expect(rows, contains(startsWith(' +0 changed  ')));
    expect(rows, contains(startsWith(' +0 stood  ')));
    expect(rows, contains(startsWith(' +0 preview  ')));
    expect(rows, contains(startsWith(' +0 no preview  ')));
  });
}
