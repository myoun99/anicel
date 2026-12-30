import 'dart:async' show unawaited;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, SystemChannels;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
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
/// still down, a text not set yet, a fill let go of and still being worked
/// out — on a project with nothing else to lose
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

  Future<void> aTextWritten(WidgetTester tester) async {
    await tester.tapAt(visibleCanvasPoint(tester));
    await tester.pumpAndSettle();
    await typeText(tester, 'A');
    await settleWithTheEngine(tester);
  }

  /// Every way a project is let go of by hand, each saying whether it went.
  final doors =
      <String, Future<bool Function()> Function(WidgetTester tester)>{
    'the window closed': (tester) async {
      AppExitResponse? answered;
      unawaited(
        tester.binding.handleRequestAppExit().then((it) => answered = it),
      );
      return () => answered == AppExitResponse.exit;
    },
    'the app left by the back button': (tester) async {
      var left = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        left = left || call.method == 'SystemNavigator.pop';
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      unawaited(tester.binding.handlePopRoute());
      return () => left;
    },
    'its tab closed': (tester) async {
      EditorSessionManager on() =>
          tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;
      final session = on();
      await tester.tap(
        find.byKey(const ValueKey<String>('project-tab-close-0')),
      );
      return () => !identical(on(), session);
    },
  };

  /// Whether [close] asks — answered 「cancel」 then — or lets it go.
  Future<bool> asks(
    WidgetTester tester,
    Future<bool Function()> Function(WidgetTester tester) close,
  ) async {
    bool asked() => find.byKey(exitWindow).evaluate().isNotEmpty;
    final went = await close(tester);
    expect(
      await settleAsync(
        tester,
        () => asked() || went(),
        step: const Duration(milliseconds: 16),
      ),
      isTrue,
      reason: 'LIVENESS: it asks, or goes',
    );
    if (!asked()) {
      return false;
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
    expect(went(), isFalse, reason: 'cancelled, it stays');
    return true;
  }

  /// What the drawing holds is one step of the history, and one undo takes
  /// it off again.
  Future<void> isOneStep(
    WidgetTester tester,
    EditorSessionManager session,
  ) async {
    BitmapSurface? drawing() {
      final on = session.editingCanvas.activeBrushEditorSelection!;
      return session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        session.brushFrameKeyForCut(
          session.requireActiveCut,
          on.layerId,
          on.pictureId,
        ),
      );
    }

    expect(session.historyManager.undoCount, 1);
    expect(drawing()?.showsSomethingNow, isTrue);
    session.undo();
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, 0);
    expect(drawing()?.showsSomethingNow ?? false, isFalse);
  }

  for (final MapEntry(key: said, value: close) in doors.entries) {
    group('$said:', () {
      testWidgets('⛔CONTROL: with nothing in the hand it goes unasked', (
        tester,
      ) async {
        await up(tester, CanvasTool.brush);
        expect(await asks(tester, close), isFalse);
      });

      testWidgets('⛔CONTROL: a text opened with nothing written goes unasked', (
        tester,
      ) async {
        await up(tester, CanvasTool.text);
        await tester.tapAt(visibleCanvasPoint(tester));
        await tester.pumpAndSettle();
        expect(textField(), findsOneWidget, reason: '⛔premise: opened');
        expect(await asks(tester, close), isFalse);
      });

      testWidgets('a line let go, no frame since', (tester) async {
        final session = await up(tester, CanvasTool.brush);
        final pen = await aLineDown(tester);
        await pen.up();
        expect(await asks(tester, close), isTrue);
        await isOneStep(tester, session);
      });

      testWidgets('🚨a line whose pen is still down is asked about, and '
          'cancelled it is a step as any', (tester) async {
        final session = await up(tester, CanvasTool.brush);
        final pen = await aLineDown(tester);
        expect(await asks(tester, close), isTrue);
        await pen.up();
        await tester.pumpAndSettle();
        await isOneStep(tester, session);
      });

      testWidgets('🚨a text not set yet is asked about, and cancelled and '
          'then set it is a step as any', (tester) async {
        final session = await up(tester, CanvasTool.text);
        await aTextWritten(tester);
        expect(await asks(tester, close), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await isOneStep(tester, session);
      });

      testWidgets('🚨a letter typed and not shown yet is asked about', (
        tester,
      ) async {
        final session = await up(tester, CanvasTool.text);
        await tester.tapAt(visibleCanvasPoint(tester));
        await tester.pumpAndSettle();
        tester.testTextInput.enterText('A');
        expect(await asks(tester, close), isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await isOneStep(tester, session);
      });

      testWidgets('🚨a fill whose range is known, no frame since, is '
          'asked about', (tester) async {
        final session = await up(tester, CanvasTool.fill);
        await tester.tapAt(visibleCanvasPoint(tester));
        for (var turn = 0; turn < 40; turn += 1) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          turnThePumpedClock(tester);
        }
        expect(
          session.historyManager.undoCount,
          0,
          reason: '⛔premise: it has not landed',
        );
        expect(await asks(tester, close), isTrue);
        await isOneStep(tester, session);
      });

      testWidgets('🚨a fill let go, its range still being worked out, is '
          'asked about', (tester) async {
        final session = await up(tester, CanvasTool.fill);
        await tester.tapAt(visibleCanvasPoint(tester));
        expect(
          session.historyManager.undoCount,
          0,
          reason: '⛔premise: it has not landed',
        );
        expect(await asks(tester, close), isTrue);
        await isOneStep(tester, session);
      });
    });
  }
}
