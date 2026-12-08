import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/device_viewport.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPoseSample;
import 'package:anicel/src/models/transform_track.dart' show TransformPose;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/placement_reading.dart';
import '../helpers/surface_rgba_in_place.dart';

/// R28-S — the selection unification round.
///
/// Three contracts the old model could not hold, all of them the reason
/// R27 #19 read as "선택툴이 아예 작동 안 함":
///  1. the selection SURVIVES a tool switch (it was widget State inside a
///     layer that only mounted for selection tools);
///  2. its ants stay visible under every tool;
///  3. painting CLIPS to it (R26 #18).
void main() {
  const layerKey = ValueKey<String>('canvas-selection-layer');
  const idleAntsKey = ValueKey<String>('canvas-idle-selection-ants');

  BrushDab dab(double x, double y) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: 0xFFFF0000,
    size: 4,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
  );

  Future<
    ({
      BrushFrameEditingCoordinator coordinator,
      HistoryManager history,
      CanvasSelectionCommands commands,
      ValueNotifier<BrushToolState> brush,
      Future<void> Function(CanvasTool tool) setTool,
    })
  >
  pumpPanel(
    WidgetTester tester, {
    CanvasTool tool = CanvasTool.select,
    // a-marquee-on-a-posed-row: where the row stands on the canvas. Null =
    // unposed.
    LayerPoseSample? placement,
    // The shape the tool traces. Null = the tool's own default.
    CanvasShapeKind? shape,
    CutGuides? guides,
  }) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );
    final history = HistoryManager();
    final commands = CanvasSelectionCommands();

    BrushToolState holding(BrushToolState state, CanvasTool tool) =>
        shape == null
            ? state.copyWith(tool: tool)
            : state.copyWith(tool: tool).withShapeKind(shape, forTool: tool);
    final brush = ValueNotifier(holding(BrushToolState.defaults, tool));
    addTearDown(brush.dispose);

    Future<void> pumpWith(CanvasTool tool) async {
      brush.value = holding(brush.value, tool);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              historyManager: history,
              brushToolState: brush,
              selectionCommands: commands,
              guides: guides,
              interactiveContentPose: placementOfSample(
                placement,
                BrushCanvasFixture.canvasSize,
              ),
              // ⚠️An EXPLICIT render 1.0. These cases map screen offsets to
              // canvas coordinates one for one, and an uncontrolled panel
              // now opens at the IDENTITY — one artwork px per DEVICE px,
              // i.e. 1/3 on the 3x test view.
              viewport: seedFromRender(tester, CanvasViewport()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await pumpWith(tool);
    return (
      coordinator: coordinator,
      history: history,
      commands: commands,
      brush: brush,
      setTool: pumpWith,
    );
  }

  int inkAt(BrushFrameEditingCoordinator coordinator, int x, int y) =>
      surfaceRgbaInPlace(
        coordinator.currentSurfaceOf(coordinator.activeFrameKey),
        x,
        y,
      ) ??
      0;

  Future<void> dragOnLayer(
    WidgetTester tester,
    Finder target,
    Offset from,
    Offset to,
  ) async {
    final origin = tester.getTopLeft(target);
    final gesture = await tester.startGesture(
      origin + from,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await gesture.moveTo(origin + (from + to) / 2);
    await tester.pump();
    await gesture.moveTo(origin + to);
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  testWidgets('the region survives a tool switch and its ants keep showing', (
    tester,
  ) async {
    final env = await pumpPanel(tester);
    await dragOnLayer(
      tester,
      find.byKey(layerKey),
      const Offset(20, 20),
      const Offset(70, 70),
    );
    expect(env.commands.region, isNotNull);
    expect(
      find.byKey(idleAntsKey),
      findsNothing,
      reason: 'the layer owns them',
    );

    // Switch to the BRUSH: the interaction layer unmounts, the selection
    // does NOT (it used to die with the layer's State).
    await env.setTool(CanvasTool.brush);
    expect(find.byType(CanvasSelectionLayer), findsNothing);
    expect(env.commands.region, isNotNull);
    expect(find.byKey(idleAntsKey), findsOneWidget);

    // And coming back finds it again.
    await env.setTool(CanvasTool.select);
    expect(find.byKey(idleAntsKey), findsNothing);
    expect(env.commands.region, isNotNull);
  });

  testWidgets('R26 #18: with a selection the brush paints INSIDE it only', (
    tester,
  ) async {
    final env = await pumpPanel(tester);
    // Select the left half of a 200-wide band.
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 0, top: 0, right: 40, bottom: 200),
      ),
    );
    await env.setTool(CanvasTool.brush);

    // One stroke straddling the boundary: 20 → 60.
    final view = find.byKey(const ValueKey<String>('brush-canvas-view'));
    await dragOnLayer(tester, view, const Offset(20, 50), const Offset(60, 50));

    expect(inkAt(env.coordinator, 22, 50), isNonZero, reason: 'inside lands');
    expect(inkAt(env.coordinator, 55, 50), 0, reason: 'outside is clipped');
  });

  // 🚨a-marquee-on-a-posed-row (2026-09-25): the selection is drawn on the
  // CANVAS, the pen draws in the row's own artwork (the draw-through wrap).
  // On a posed row the two only meet once the selection is taken back
  // through the row's placement — without it, a stroke inside the outline
  // the user sees was clipped away whole.
  testWidgets('on a POSED row the brush paints inside the selection it '
      'shows', (tester) async {
    final env = await pumpPanel(
      tester,
      placement: (
        pose: TransformPose(center: CanvasPoint(x: 100, y: 0)),
        anchorPoint: CanvasPoint(x: 0, y: 0),
      ),
    );
    // The canvas band 100..140 — artwork 0..40 on this row.
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 100, top: 0, right: 140, bottom: 200),
      ),
    );
    await env.setTool(CanvasTool.brush);

    // The view is wrapped in the placement, so offsets from its corner are
    // the row's artwork: a stroke 20 → 60, shown at canvas 120 → 160.
    final view = find.byKey(const ValueKey<String>('brush-canvas-view'));
    await dragOnLayer(tester, view, const Offset(20, 50), const Offset(60, 50));

    expect(inkAt(env.coordinator, 22, 50), isNonZero, reason: 'inside lands');
    expect(inkAt(env.coordinator, 55, 50), 0, reason: 'outside is clipped');
  });

  testWidgets('a stroke entirely outside the selection lands NOTHING and '
      'records no history', (tester) async {
    final env = await pumpPanel(tester);
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 0, top: 0, right: 20, bottom: 20),
      ),
    );
    await env.setTool(CanvasTool.brush);
    final entriesBefore = env.history.undoCount;

    final view = find.byKey(const ValueKey<String>('brush-canvas-view'));
    await dragOnLayer(
      tester,
      view,
      const Offset(100, 100),
      const Offset(140, 100),
    );

    expect(inkAt(env.coordinator, 120, 100), 0);
    expect(env.history.undoCount, entriesBefore);
  });

  testWidgets('deselecting restores unclipped painting', (tester) async {
    final env = await pumpPanel(tester);
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 0, top: 0, right: 20, bottom: 20),
      ),
    );
    await env.setTool(CanvasTool.brush);
    env.commands.setRegion(null);
    await tester.pump();

    final view = find.byKey(const ValueKey<String>('brush-canvas-view'));
    await dragOnLayer(
      tester,
      view,
      const Offset(100, 100),
      const Offset(140, 100),
    );
    expect(inkAt(env.coordinator, 120, 100), isNonZero);
  });

  testWidgets('R26 #16: the marquee folds under the ACTIVE mode', (
    tester,
  ) async {
    final env = await pumpPanel(tester);
    final layer = find.byKey(layerKey);

    // Default 추가: two disjoint drags select BOTH lobes.
    expect(env.brush.value.selectionCombineMode, SelectionCombineMode.add);
    await dragOnLayer(
      tester,
      layer,
      const Offset(10, 10),
      const Offset(40, 40),
    );
    await dragOnLayer(
      tester,
      layer,
      const Offset(80, 10),
      const Offset(110, 40),
    );
    var region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 25, y: 25)), isTrue);
    expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);
    expect(region.containsPoint(CanvasPoint(x: 60, y: 25)), isFalse);

    // 삭제: a drag over the first lobe cuts it back out.
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.subtract,
    );
    await tester.pump();
    await dragOnLayer(tester, layer, const Offset(5, 5), const Offset(45, 45));
    region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 25, y: 25)), isFalse);
    expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);

    // 갱신: the next drag is the whole selection again.
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.replace,
    );
    await tester.pump();
    await dragOnLayer(
      tester,
      layer,
      const Offset(140, 10),
      const Offset(170, 40),
    );
    region = env.commands.region!;
    expect(region.steps, hasLength(1));
    expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isFalse);
    expect(region.containsPoint(CanvasPoint(x: 155, y: 25)), isTrue);
  });

  testWidgets('the PS/CSP modifier chord overrides the mode for one drag', (
    tester,
  ) async {
    final env = await pumpPanel(tester);
    final layer = find.byKey(layerKey);
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.replace,
    );
    await tester.pump();

    await dragOnLayer(
      tester,
      layer,
      const Offset(10, 10),
      const Offset(40, 40),
    );
    // SHIFT held: adds instead of replacing, even though the tool setting
    // says 갱신.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await dragOnLayer(
      tester,
      layer,
      const Offset(80, 10),
      const Offset(110, 40),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    var region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 25, y: 25)), isTrue);
    expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);

    // ALT held: subtracts.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await dragOnLayer(tester, layer, const Offset(5, 5), const Offset(45, 45));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 25, y: 25)), isFalse);
    expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);
    expect(
      env.brush.value.selectionCombineMode,
      SelectionCombineMode.replace,
      reason: 'the chord overrides the drag, never the setting',
    );
  });

  group('🗣️I-110-Q1 (유저 2026-10-20: 「누른 시점으로 가른다」): the chord is '
      'read where the outline begins', () {
    const shift = LogicalKeyboardKey.shiftLeft;

    testWidgets('a drag\'s at its press: a Shift pressed during it does not '
        'add, and one let go during it still does', (tester) async {
      final env = await pumpPanel(tester);
      final layer = find.byKey(layerKey);
      env.brush.value = env.brush.value.copyWith(
        selectionCombineMode: SelectionCombineMode.replace,
      );
      await tester.pump();
      await dragOnLayer(
        tester,
        layer,
        const Offset(10, 10),
        const Offset(40, 40),
      );

      Future<void> shiftingDrag(
        Offset from,
        Offset to, {
        required bool heldAtThePress,
      }) async {
        final origin = tester.getTopLeft(layer);
        if (heldAtThePress) {
          await tester.sendKeyDownEvent(shift);
        }
        final gesture = await tester.startGesture(
          origin + from,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryButton,
        );
        await tester.pump();
        await gesture.moveTo(origin + (from + to) / 2);
        await tester.pump();
        if (heldAtThePress) {
          await tester.sendKeyUpEvent(shift);
        } else {
          await tester.sendKeyDownEvent(shift);
        }
        await gesture.moveTo(origin + to);
        await tester.pump();
        await gesture.up();
        await tester.pump();
        if (!heldAtThePress) {
          await tester.sendKeyUpEvent(shift);
        }
      }

      await shiftingDrag(
        const Offset(80, 10),
        const Offset(110, 40),
        heldAtThePress: false,
      );
      var region = env.commands.region!;
      expect(
        region.containsPoint(CanvasPoint(x: 25, y: 25)),
        isFalse,
        reason: 'held only at the release: the setting\'s 갱신',
      );
      expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);

      await shiftingDrag(
        const Offset(140, 10),
        const Offset(170, 40),
        heldAtThePress: true,
      );
      region = env.commands.region!;
      expect(region.containsPoint(CanvasPoint(x: 95, y: 25)), isTrue);
      expect(region.containsPoint(CanvasPoint(x: 155, y: 25)), isTrue);
    });

    testWidgets('a polygon\'s at its first vertex', (tester) async {
      final env = await pumpPanel(tester, shape: CanvasShapeKind.polygon);
      final layer = find.byKey(layerKey);
      env.brush.value = env.brush.value.copyWith(
        selectionCombineMode: SelectionCombineMode.replace,
      );
      await tester.pump();

      Future<void> tapOut(
        List<Offset> vertices, {
        required bool shiftAtTheFirst,
      }) async {
        final origin = tester.getTopLeft(layer);
        for (final (index, vertex) in [...vertices, vertices.first].indexed) {
          final first = index == 0;
          if (first == shiftAtTheFirst) {
            await tester.sendKeyDownEvent(shift);
          }
          await tester.tapAt(origin + vertex, kind: PointerDeviceKind.mouse);
          await tester.pump();
          if (first == shiftAtTheFirst) {
            await tester.sendKeyUpEvent(shift);
          }
        }
      }

      const firstBox = [Offset(10, 10), Offset(40, 10), Offset(40, 40)];
      const secondBox = [Offset(80, 10), Offset(110, 10), Offset(110, 40)];
      const thirdBox = [Offset(140, 10), Offset(170, 10), Offset(170, 40)];
      await tapOut(firstBox, shiftAtTheFirst: false);
      expect(
        env.commands.region!.containsPoint(CanvasPoint(x: 35, y: 15)),
        isTrue,
      );

      // Shift at every vertex but the first: the setting's 갱신.
      await tapOut(secondBox, shiftAtTheFirst: false);
      var region = env.commands.region!;
      expect(region.containsPoint(CanvasPoint(x: 35, y: 15)), isFalse);
      expect(region.containsPoint(CanvasPoint(x: 105, y: 15)), isTrue);

      // Shift at the first alone: 추가.
      await tapOut(thirdBox, shiftAtTheFirst: true);
      region = env.commands.region!;
      expect(region.containsPoint(CanvasPoint(x: 105, y: 15)), isTrue);
      expect(region.containsPoint(CanvasPoint(x: 165, y: 15)), isTrue);
    });
  });

  testWidgets('🗣️I-110: a Shift pressed while a lasso runs locks it to the '
      'eight ways, as a stroke\'s — and let go, it runs free', (tester) async {
    final env = await pumpPanel(tester, shape: CanvasShapeKind.lasso);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(
      origin + const Offset(20, 20),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    Future<void> handTo(double x, double y) async {
      await gesture.moveTo(origin + Offset(x, y));
      await tester.pump();
    }

    await handTo(100, 20);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await handTo(140, 30);
    await handTo(180, 40);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await handTo(180, 100);
    await handTo(20, 100);
    await gesture.up();
    await tester.pump();

    final region = env.commands.region!;
    expect(
      region.containsPoint(CanvasPoint(x: 170, y: 25)),
      isTrue,
      reason: 'the run held level from (100, 20): the hand went below it',
    );
    expect(region.containsPoint(CanvasPoint(x: 60, y: 60)), isTrue);
    expect(region.containsPoint(CanvasPoint(x: 170, y: 105)), isFalse);
  });

  testWidgets('🗣️I-110-Q1: a Shift held from before a select lasso\'s press '
      'is the fold\'s — it adds, and locks nothing', (tester) async {
    final env = await pumpPanel(tester, shape: CanvasShapeKind.lasso);
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.replace,
    );
    await tester.pump();
    final origin = tester.getTopLeft(find.byKey(layerKey));
    Future<void> lasso(List<Offset> points) async {
      final gesture = await tester.startGesture(
        origin + points.first,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await tester.pump();
      for (final to in points.skip(1)) {
        await gesture.moveTo(origin + to);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
    }

    await lasso(const [
      Offset(150, 20),
      Offset(200, 20),
      Offset(200, 60),
      Offset(150, 60),
    ]);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await lasso(const [
      Offset(20, 20),
      Offset(100, 40),
      Offset(100, 100),
      Offset(20, 100),
    ]);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    final region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 175, y: 40)), isTrue);
    expect(
      region.containsPoint(CanvasPoint(x: 60, y: 70)),
      isTrue,
      reason: 'traced free: a locked trace would have been one line',
    );
  });

  testWidgets('what the lock still holds when the hand lifts lands on the '
      'outline', (tester) async {
    final env = await pumpPanel(tester, shape: CanvasShapeKind.lasso);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(
      origin + const Offset(20, 20),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    for (final to in const [Offset(100, 20), Offset(100, 100)]) {
      await gesture.moveTo(origin + to);
      await tester.pump();
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    // Too short a travel for the lock to have chosen a way: held.
    await gesture.moveTo(origin + const Offset(104, 100.5));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

    expect(
      env.commands.region!.containsPoint(CanvasPoint(x: 102, y: 99.5)),
      isTrue,
      reason: 'the outline ends at (104, 100), not where the lock held it',
    );
  });

  testWidgets('🗣️I-110-Q2 (「따른다」): under a snapping perspective a lasso '
      'goes along its ray — drawn freehand, it encloses nothing, the cost '
      'the answer took', (tester) async {
    Future<CanvasSelectionRegion?> lassoed({CutGuides? guides}) async {
      final env = await pumpPanel(
        tester,
        shape: CanvasShapeKind.lasso,
        guides: guides,
      );
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(
        origin + const Offset(10, 10),
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryButton,
      );
      await tester.pump();
      for (final to in const [
        Offset(90, 35),
        Offset(90, 90),
        Offset(10, 90),
      ]) {
        await gesture.moveTo(origin + to);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
      return env.commands.region;
    }

    final free = await lassoed();
    expect(free!.containsPoint(CanvasPoint(x: 50, y: 60)), isTrue);

    final guided = await lassoed(
      guides: CutGuides(
        guides: [
          DrawingGuide(
            id: const GuideId('p1'),
            name: 'p1',
            shape: PerspectiveShape(
              vanishingPoints: [
                VanishingPointAt(CanvasPoint(x: 150, y: 60)),
              ],
              eyeLevel: GuideAxis(
                origin: CanvasPoint(x: 80, y: 60),
                angleDegrees: 0,
              ),
              snapEnabled: true,
            ),
          ),
        ],
      ),
    );
    expect(guided?.containsPoint(CanvasPoint(x: 50, y: 60)) ?? false, isFalse);
  });

  testWidgets('every fold is ONE undo step, and undo restores the region '
      'even with the brush armed', (tester) async {
    final env = await pumpPanel(tester);
    final layer = find.byKey(layerKey);
    final entriesBefore = env.history.undoCount;

    await dragOnLayer(
      tester,
      layer,
      const Offset(10, 10),
      const Offset(40, 40),
    );
    await dragOnLayer(
      tester,
      layer,
      const Offset(80, 10),
      const Offset(110, 40),
    );
    expect(env.history.undoCount, entriesBefore + 2);

    await env.setTool(CanvasTool.brush);
    env.history.undo();
    await tester.pump();
    final region = env.commands.region!;
    expect(
      region.containsPoint(CanvasPoint(x: 95, y: 25)),
      isFalse,
      reason: 'the second lobe undid',
    );
    expect(region.containsPoint(CanvasPoint(x: 25, y: 25)), isTrue);

    env.history.undo();
    await tester.pump();
    expect(env.commands.region, isNull);
  });

  testWidgets('the LIVE preview is armed with the region in the real app — '
      'the painter gets it while an actual stroke is in flight', (
    tester,
  ) async {
    // [[parity-tests-must-drive-real-input]]: the display half of R26 #18
    // is only worth anything if it is switched ON in the shipping widget
    // tree. The pixels themselves are pinned deterministically in
    // selection_live_clip_paint_test.dart; this pins the wiring, under a
    // real gesture, the way R27 #4's near-miss taught.
    final env = await pumpPanel(tester);
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 0, top: 0, right: 40, bottom: 200),
    );
    env.commands.setRegion(region);
    await env.setTool(CanvasTool.brush);

    final view = find.byKey(const ValueKey<String>('brush-canvas-view'));
    final origin = tester.getTopLeft(view);
    final gesture = await tester.startGesture(
      origin + const Offset(20, 50),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pump();
    await gesture.moveTo(origin + const Offset(35, 50));
    await tester.pump();

    SelectionClip? cutBy() => tester
        .widget<InteractiveBrushEditCanvasView>(
          find.byType(InteractiveBrushEditCanvasView),
        )
        .selectionNow!();
    expect(
      cutBy()!.maskFor(left: 0, top: 0, width: 120, height: 120),
      region.maskFor(left: 0, top: 0, width: 120, height: 120),
      reason: 'the stroke rasterizer masks with this region',
    );

    await gesture.up();
    await tester.pump();

    // And with no selection the mask is OFF — the kernel then takes its
    // null-mask path, which is byte-identical to the no-selection
    // pipeline the R27 #4 parity suites pin.
    env.commands.setRegion(null);
    await tester.pump();
    expect(cutBy(), isNull);
  });

  testWidgets('the lift honours the composite region: a subtracted hole '
      'stays behind when the selection moves', (tester) async {
    final env = await pumpPanel(tester);
    env.coordinator.commitSourceStroke(
      sourceDabs: [for (var x = 20; x <= 60; x += 2) dab(x.toDouble(), 40)],
    );
    // Everything from 10..70 EXCEPT a hole around x = 40.
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 10, top: 20, right: 70, bottom: 60),
      ).combinedWith(
        CanvasSelectionShape.rect(left: 36, top: 20, right: 46, bottom: 60),
        SelectionCombineMode.subtract,
      ),
    );
    await env.setTool(CanvasTool.move);
    await tester.pump();

    await dragOnLayer(
      tester,
      find.byKey(layerKey),
      const Offset(30, 40),
      const Offset(30, 140),
    );
    expect(env.commands.movePending, isTrue);
    expect(
      inkAt(env.coordinator, 40, 40),
      isNonZero,
      reason: 'the hole was never selected, so its ink never lifted',
    );
    // ↩️This read 0 until 2026-09-17, when the lift stopped committing its
    // erase: a move session writes NOTHING until it lands, so the cel keeps
    // the selected ink too while the box is open. What the composite shows
    // is the session's holed picture; what the document holds is this.
    expect(
      inkAt(env.coordinator, 24, 40),
      isNonZero,
      reason: 'nothing is written yet — the cel is untouched at the origin',
    );
  });

  group('the open polygon trace lives on the channel', () {
    // It has to outlive the layer that draws it: 유저 확정 says a trace
    // survives a frame change AND a cut change, and changing cuts remounts
    // the layer outright.
    CanvasSelectionCommands commandsWith(int points) {
      final commands = CanvasSelectionCommands();
      for (var i = 0; i < points; i += 1) {
        commands.addPolygonPoint(CanvasPoint(x: i * 10, y: i * 10));
      }
      return commands;
    }

    test('undo takes the last vertex back, redo puts it there again', () {
      final commands = commandsWith(3);
      expect(commands.undoPolygonPoint(), isTrue);
      expect(commands.polygonPoints, hasLength(2));
      expect(commands.canClosePolygon, isFalse);
      expect(commands.redoPolygonPoint(), isTrue);
      expect(commands.polygonPoints, hasLength(3));
      expect(commands.polygonPoints.last, CanvasPoint(x: 20, y: 20));
    });

    test('undo past the first vertex hands the key back', () {
      // The rule that keeps undo from ever being a dead key: once the
      // trace is empty the channel says no and the caller lets undo mean
      // what it usually means.
      final commands = commandsWith(1);
      expect(commands.undoPolygonPoint(), isTrue);
      expect(commands.undoPolygonPoint(), isFalse);
      expect(commands.redoPolygonPoint(), isTrue);
    });

    test('a fresh vertex ends the redo road', () {
      final commands = commandsWith(2);
      commands.undoPolygonPoint();
      commands.addPolygonPoint(CanvasPoint(x: 99, y: 99));
      expect(commands.redoPolygonPoint(), isFalse);
      expect(commands.polygonPoints, hasLength(2));
    });

    test('two vertices enclose nothing, so confirming just ends the trace', () {
      final commands = commandsWith(2);
      expect(commands.takePolygonShape(), isNull);
      expect(commands.hasOpenPolygon, isFalse);
    });

    test('three vertices make the outline, and the trace is over', () {
      final commands = commandsWith(3);
      final shape = commands.takePolygonShape();
      expect(shape, isNotNull);
      expect(shape!.points, hasLength(3));
      expect(commands.hasOpenPolygon, isFalse);
      expect(commands.redoPolygonPoint(), isFalse, reason: 'redo went too');
    });

    test('closePolygon says whether it spent the confirm', () {
      // False means the confirm was not for a polygon, and its usual
      // meaning gets to run.
      final commands = CanvasSelectionCommands();
      expect(commands.closePolygon(), isFalse);
      commands.addPolygonPoint(CanvasPoint(x: 0, y: 0));
      expect(commands.closePolygon(), isTrue);
      expect(commands.hasOpenPolygon, isFalse);
    });
  });
}
