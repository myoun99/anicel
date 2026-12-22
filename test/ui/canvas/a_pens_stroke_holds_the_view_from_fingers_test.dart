import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../brush_canvas_test_helpers.dart';

/// I-114 ④ on the canvas itself: a stroke under way holds the view, from the
/// fingers beside it as from the wheel — and the stroke lands as it would
/// have with none there. The engine's own cases are
/// `canvas_touch_control_engine_test`, 「a pen's stroke has the glass」.
void main() {
  tearDown(() {
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  testWidgets('a brush stroke of the pen, two fingers and a palm moving '
      'beside it: no view, no flip, and the stroke lands', (tester) async {
    // The app's own slots: one finger flips, two move the view.
    AppInput.settings.value = const AppInputSettings();
    final views = <CanvasViewport>[];
    final actions = <String>[];
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            brushToolState: ValueNotifier(
              BrushToolState.defaults.copyWith(
                tool: CanvasTool.brush,
                size: 40,
              ),
            ),
            onViewportChanged: views.add,
            onInvokeAction: actions.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    views.clear();

    Future<void> dragFingers(int count) async {
      final fingers = [
        for (var i = 0; i < count; i += 1)
          await tester.startGesture(
            canvasGlobalOffset(tester, Offset(200 + i * 60, 200)),
            kind: PointerDeviceKind.touch,
          ),
      ];
      for (var step = 0; step < 5; step += 1) {
        for (final finger in fingers) {
          await finger.moveBy(const Offset(24, 0));
        }
        await tester.pump();
      }
      for (final finger in fingers) {
        await finger.up();
      }
      await tester.pump();
    }

    bool drawn() => coordinator
        .activeSessionState
        .canvasState
        .currentSurface
        .tiles
        .isNotEmpty;

    expect(drawn(), isFalse);
    final pen = await tester.startGesture(
      canvasGlobalOffset(tester, const Offset(60, 60)),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveBy(const Offset(20, 10));
    await tester.pump();
    await dragFingers(2);
    await dragFingers(1);
    expect(views, isEmpty);
    expect(actions, isEmpty);
    await pen.moveBy(const Offset(20, 10));
    await pen.up();
    await tester.pumpAndSettle();
    expect(drawn(), isTrue);

    await dragFingers(2);
    expect(views, isNotEmpty, reason: 'the same two fingers, no stroke');
    await dragFingers(1);
    expect(actions, isNotEmpty, reason: 'the same finger, no stroke');
  });
}
