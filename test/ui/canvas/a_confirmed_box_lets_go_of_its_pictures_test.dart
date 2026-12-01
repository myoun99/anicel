@Tags(['gc'])
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuMask, GpuStampPicture;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/native/engine_selection_masks.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/collect_garbage.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart' show windowBehind;

/// 🎯A CONFIRMED BOX KEEPS NONE OF ITS PICTURES ON THE ENGINE — what it lifted
/// and what it warped of that — once its landings are asked; how each is
/// made stays with the tiles they made
/// (a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓑ, 관제
/// 2026-12-01 07:40 · 브러시/렌더링 07:57).
///
/// 🔬Each confirm kept them: 1,771.5 MB of pictures a confirm on S5_BA cut
/// 352 (218 cels, Surface Pro 11, 07:21), held by the records the landed
/// tiles keep of how they were made — and released by no rest, save or
/// history clear. So this reads what the engine's census reads, with the
/// control that the box held pictures while it was open.
///
/// 🎯AND THE MASK EACH ERASE WAS LAID UNDER, the selection's, whose clip
/// keeps how to make it again (관제 09:39 · 브러시/렌더링 11:36): 🔬+76 MB
/// of masks a confirm on the same scene (08:42 · 08:45), a cel's each.
void main() {
  testWidgets('🎯once a turned box is confirmed over a range, the engine holds '
      'the pictures and the masks it held before the box', (tester) async {
    const canvasSize = CanvasSize(width: 1024, height: 1024);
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

    // A 400×300 opaque picture in the middle of the cel stood on, and of
    // the cel the range reaches past it: each lands as its own, the one
    // stood on by its float, the other by its row's work.
    void drawAPicture() => coordinator.commitSourceStroke(
      sourceDabs: [
        for (var y = 382.0; y <= 642; y += 20)
          for (var x = 332.0; x <= 692; x += 20)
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
    drawAPicture();
    coordinator.selectFrame(frameKeys.first);
    drawAPicture();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: coordinator,
            canvasSize: canvasSize,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            historyManager: history,
            brushToolState: ValueNotifier(
              BrushToolState.defaults.copyWith(tool: CanvasTool.select),
            ),
            selectionCommands: commands,
            viewport: seedFromRender(tester, CanvasViewport(zoom: 0.5)),
            transformOptions: transformOptions,
            // A function: the ladder the session hands in.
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
    final bounds = bitmapSurfaceContentBounds(
      coordinator.currentSurfaceOf(coordinator.activeFrameKey),
    )!;
    commands.applyRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(
          left: bounds.left - 2.0,
          top: bounds.top - 2.0,
          right: bounds.rightExclusive + 2.0,
          bottom: bounds.bottomExclusive + 2.0,
        ),
      ),
    );
    await settle();
    await tester.runAsync(collectGarbage);
    final before = GpuStampPicture.liveBytes;
    final masksBefore = GpuMask.liveBytes;
    final masksMade = EngineSelectionMasks.debugMade;
    final theRangesCel = coordinator.currentSurfaceOf(frameKeys[1]);

    commands.beginTransform();
    await tester.pump();
    commands.editTransformValues(
      (now) => now.copyWith(rotationDegrees: 20, sx: 1.25, sy: 1.25),
    );
    await settle();
    expect(commands.transformActive, isTrue, reason: 'the box opened');
    expect(
      GpuStampPicture.liveBytes,
      greaterThan(before),
      reason: 'control: the open box holds pictures — the census sees them',
    );

    await windowBehind(tester, () async => commands.applyTransform());
    await tester.pump();
    await settle();
    expect(commands.transformActive, isFalse, reason: 'Enter closed it');
    expect(history.undoCount, 1, reason: 'the confirm landed as a step');
    expect(
      identical(coordinator.currentSurfaceOf(frameKeys[1]), theRangesCel),
      isFalse,
      reason: 'control: the cel the range reaches landed in that step',
    );
    expect(
      EngineSelectionMasks.debugMade,
      greaterThan(masksMade),
      reason: 'control: its erases were laid under a mask of the selection',
    );

    await tester.runAsync(
      () => collectGarbageUntil(
        () =>
            GpuStampPicture.liveBytes <= before &&
            GpuMask.liveBytes <= masksBefore,
      ),
    );
    expect(GpuStampPicture.liveBytes, before);
    expect(GpuMask.liveBytes, masksBefore);
  });
}
