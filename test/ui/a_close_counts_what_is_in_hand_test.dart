import 'dart:async' show unawaited;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/cel_text_tool_harness.dart'
    show settleWithTheEngine, textField, typeText;
import '../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../helpers/settle_async.dart';

/// 🚨WHAT IS IN THE HAND IS WORK A CLOSE ASKS ABOUT: a line whose pen is
/// still down, a text not set yet — on a project with nothing else to lose
/// each is all there is, and the app went without a word of it (관제
/// 2026-12-29, card a-macs-red-button-shuts-the-window-before-the-app-asks).
void main() {
  opensTheEnginesScreens();
  const exitWindow = ValueKey<String>('system-exit-dialog');
  const cancel = ValueKey<String>('system-exit-cancel');

  /// The default project, its drawing row with one blank drawing: nothing of
  /// it edited.
  Project drawnOn() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      frames: [Frame(id: const FrameId('d'), duration: 1)],
                      timeline: {
                        0: const TimelineExposure.drawing(
                          FrameId('d'),
                          length: 1,
                        ),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<EditorSessionManager> up(WidgetTester tester, CanvasTool tool) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(initialProject: drawnOn()),
      ),
    );
    await tester.pumpAndSettle();
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final session = workspace.session;
    session.selectLayer(
      session.layers.firstWhere((layer) => layer.frames.isNotEmpty).id,
    );
    session.selectFrameIndex(0);
    final brush = workspace.brushTool!;
    brush.value = brush.value.copyWith(tool: tool);
    await tester.pumpAndSettle();
    expect(
      session.projectFile.hasUnsavedChanges,
      isFalse,
      reason: '⛔premise: nothing to lose',
    );
    return session;
  }

  Future<TestGesture> aLineDown(WidgetTester tester) async {
    final pen = await tester.startGesture(
      visibleCanvasPoint(tester),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    for (var move = 0; move < 3; move += 1) {
      await pen.moveBy(const Offset(20, 6));
      await tester.pump();
    }
    return pen;
  }

  /// The app asked to quit: it asks, and 「cancel」 keeps it.
  Future<void> closeAsks(WidgetTester tester) async {
    AppExitResponse? answered;
    unawaited(
      tester.binding.handleRequestAppExit().then((it) => answered = it),
    );
    await settleAsync(
      tester,
      () => answered != null || find.byKey(exitWindow).evaluate().isNotEmpty,
      step: const Duration(milliseconds: 16),
    );
    expect(answered, isNull, reason: 'it went without a word');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
    expect(answered, AppExitResponse.cancel);
  }

  testWidgets('⛔CONTROL: with nothing in the hand it goes unasked', (
    tester,
  ) async {
    await up(tester, CanvasTool.brush);
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
  });

  testWidgets('⛔CONTROL: a text opened with nothing written goes unasked', (
    tester,
  ) async {
    await up(tester, CanvasTool.text);
    await tester.tapAt(visibleCanvasPoint(tester));
    await tester.pumpAndSettle();
    expect(textField(), findsOneWidget, reason: '⛔premise: opened');
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);
  });

  testWidgets('a line let go, no frame since', (tester) async {
    final session = await up(tester, CanvasTool.brush);
    final pen = await aLineDown(tester);
    await pen.up();
    await closeAsks(tester);
    expect(session.historyManager.undoCount, 1);
  });

  testWidgets('🚨a line whose pen is still down', (tester) async {
    final session = await up(tester, CanvasTool.brush);
    final pen = await aLineDown(tester);
    await closeAsks(tester);
    await pen.up();
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, 1, reason: 'one line, one step');
  });

  testWidgets('🚨a text not set yet', (tester) async {
    await up(tester, CanvasTool.text);
    await tester.tapAt(visibleCanvasPoint(tester));
    await tester.pumpAndSettle();
    await typeText(tester, 'A');
    await settleWithTheEngine(tester);
    await closeAsks(tester);
  });
}
