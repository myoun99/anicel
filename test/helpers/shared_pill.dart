import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart'
    show SharedCommandPill;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart'
    show panelContextOf;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's shared verbs, opened over the canvas by the bar's 「편집」 as a
/// hand opens them (I-228) — left open where they are.
Future<void> openSharedPill(WidgetTester tester) async {
  if (find
      .byKey(const ValueKey<String>('timeline-toolbar-shared-group'))
      .evaluate()
      .isNotEmpty) {
    return;
  }
  final button = find.byKey(
    const ValueKey<String>('timeline-shared-pill-button'),
  );
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// How much higher the screen of a tab under its shared pill stands.
const double sharedPillRoom = CanvasCapsule.barPillHeight;

/// [panel]'s [tab] under its shared pill, for a tab pumped with no workspace
/// round it to seat the pill on the canvas.
Widget underItsSharedPill(
  EditorSessionManager session,
  WorkingPanel panel, {
  required Widget tab,
}) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Align(
      alignment: Alignment.centerLeft,
      child: Builder(
        builder: (context) => SharedCommandPill(
          session: session,
          panelContext: panelContextOf(session, panel, waitIn: context),
        ),
      ),
    ),
    Expanded(child: tab),
  ],
);
