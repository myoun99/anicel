import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/wait_window.dart' show windowBehind;

/// A box confirmed over a range lands the range's other cels by their
/// rows' own work, each lifted through the selection — at the softness the
/// selection's tile holds (R26 확장 · 페더 · AA; I-190-Q8: the select tile's
/// own), the one the cel stood on is lifted at.
void main() {
  /// The picture square both cels hold, and the marquee inside it.
  const picture = (left: 40.0, top: 40.0, right: 160.0, bottom: 160.0);
  const marquee = (left: 80.0, top: 80.0, right: 120.0, bottom: 120.0);

  /// The range's other cel after a box over [marquee], its selection grown
  /// by [growPx], is moved 60 to the right and confirmed.
  Future<int Function(int x, int y)> confirmedOverTheRange(
    WidgetTester tester, {
    required int growPx,
  }) async {
    const canvasSize = CanvasSize(width: 256, height: 256);
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: frameKeys.first,
      frameStore: BrushFrameStore(),
      sessionStore: BrushFrameEditSessionStore(canvasSize: canvasSize),
      historyPolicy: const BrushHistoryPolicy(),
    );
    final history = HistoryManager();
    addTearDown(history.dispose);
    final commands = CanvasSelectionCommands();
    final transformOptions = ValueNotifier(TransformToolOptions.defaults);
    addTearDown(transformOptions.dispose);
    final tool = ValueNotifier(
      BrushToolState.defaults.copyWith(
        tool: CanvasTool.select,
        selectionMaskOptions: SelectionMaskOptions(growPx: growPx),
      ),
    );
    addTearDown(tool.dispose);

    void drawThePicture() => coordinator.commitSourceStroke(
      sourceDabs: [
        for (var y = picture.top + 10; y < picture.bottom; y += 20)
          for (var x = picture.left + 10; x < picture.right; x += 20)
            BrushDab(
              center: CanvasPoint(x: x, y: y),
              color: 0xFF3060C0,
              size: 24,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.square,
              pressure: 1,
              sequence: 0,
            ),
      ],
    );
    coordinator.selectFrame(frameKeys[1]);
    drawThePicture();
    coordinator.selectFrame(frameKeys.first);
    drawThePicture();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            canvasSize: canvasSize,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            historyManager: history,
            brushToolState: tool,
            selectionCommands: commands,
            viewport: seedFromRender(tester, CanvasViewport()),
            transformOptions: transformOptions,
            transformTargetKeys: () => [frameKeys[0], frameKeys[1]],
          ),
        ),
      ),
    );
    Future<void> settle() => lendBothClocks(
      tester,
      rounds: 12,
      beat: const Duration(milliseconds: 16),
    );
    await settle();
    commands.applyRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: marquee.left,
          top: marquee.top,
          right: marquee.right,
          bottom: marquee.bottom,
        ),
      ),
    );
    await settle();

    commands.beginTransform();
    await tester.pump();
    commands.editTransformValues((now) => now.copyWith(tx: 60));
    await settle();
    expect(commands.transformActive, isTrue, reason: '⛔premise: the box');
    await windowBehind(tester, () async => commands.applyTransform());
    await tester.pump();
    await settle();
    expect(commands.transformActive, isFalse, reason: '⛔premise: confirmed');

    final theRangesCel = coordinator.currentSurfaceOf(frameKeys[1]);
    return (x, y) => (surfaceRgbaInPlace(theRangesCel, x, y) ?? 0) & 0xFF;
  }

  testWidgets('the range\'s other cel is cut at the selection\'s grow — a '
      'pixel the grown marquee takes is gone from where it stood', (
    tester,
  ) async {
    // Two pixels outside the marquee's left side, well inside the picture.
    const x = 78;
    const y = 100;
    final hard = await confirmedOverTheRange(tester, growPx: 0);
    expect(hard(x, y), 255, reason: '⛔premise: outside the marquee, kept');
    expect(hard(100, y), 0, reason: '⛔premise: the marquee moved away');

    final grown = await confirmedOverTheRange(tester, growPx: 4);
    expect(grown(x, y), 0, reason: 'inside the marquee grown by 4');
  });
}
