import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/wait_window.dart' show StepUnderWay;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

/// 🚨A STEP UNDER WAY LANDS BEFORE ITS SESSION GOES: the app's one
/// (`StepUnderWay`) outlives a session, and a step taken after its session
/// was let go of wrote a history let go of — 🔬red in the next test that
/// pressed a door, and a closed project's in the app (관제 2026-12-10
/// 04:2x, master's red five after a-single-cel-confirm-still-waits-for-
/// the-gpu-in-its-step-Q1 = a).
void main() {
  testWidgets('a session let go of with a step under way lands it first', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    var landedOnALiveSession = false;
    unawaited(
      StepUnderWay.instance.take(
        () => landedOnALiveSession = !session.disposed,
        (_) => Completer<void>().future,
      ),
    );
    expect(StepUnderWay.instance.isUnderWay, isTrue, reason: '⛔premise');

    await tester.pumpWidget(const SizedBox());

    expect(landedOnALiveSession, isTrue);
    expect(StepUnderWay.instance.isUnderWay, isFalse);
  });
}
