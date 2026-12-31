import 'dart:async' show Timer;
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat, PictureRecorder;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/app_icon_button_probe.dart';
import '../helpers/device_viewport.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/corner_roundness.dart';
import 'package:anicel/src/models/line_arrowheads.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/transform_values.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show solveHomography;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/wait_window.dart' show StepUnderWay;
import 'package:anicel/src/services/stamp_carry.dart' show applyHomography;
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPoseSample;
import 'package:anicel/src/models/transform_track.dart' show TransformPose;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/bitmap_tile_image_cache.dart';
import 'package:anicel/src/core/point_bounds.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/canvas_target_pill.dart';
import 'package:anicel/src/ui/canvas/float_warp.dart'
    show debugLastResampledFloat;
import 'package:anicel/src/ui/canvas/box_chrome.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';
import 'package:anicel/src/ui/dialogs/app_progress_dialog.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart'
    show InputInspectorHost;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart'
    show modifiersAlone;
import 'package:anicel/src/ui/shortcuts/tool_modifier.dart';
import 'package:anicel/src/ui/shortcuts/tool_modifier_held.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/models/app_input_settings.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/placement_reading.dart';
import '../helpers/the_points_the_os_saw.dart';
import '../helpers/a_hold_over.dart';
import '../helpers/poll_until.dart';
import '../helpers/settle_async.dart';
import '../helpers/steps_kept.dart';
import '../helpers/wait_window.dart'
    show expectOneBar, stepBehind, watchTheBar, windowBehind;
import '../helpers/surface_rgba_in_place.dart';

/// P9 widget routing on the R19 pixel model: the selection layer mounts
/// only for selection tools, regions select PIXELS, move sessions float
/// until ONE confirmed history entry, and all oracles are the raster
/// itself (commands retired — the picture is the record).
void main() {
  tearDown(CanvasTouchContacts.reset);
  const layerKey = ValueKey<String>('canvas-selection-layer');

  /// A press INSIDE the box but off the anchor cross — the start of an
  /// ordinary MOVE drag.
  ///
  /// 🚨★★★**THE CENTRE IS THE CROSS'S NOW** (R5, 2026-09-20: 「그걸 유저가
  /// **드래그해서 움직이는방식**」). This file's selection runs
  /// (20,20)-(70,70), so its centre is (45,45) — which is exactly where
  /// every move pin used to grab, and exactly where the cross sits until
  /// someone drags it.
  ///
  /// ⚠️A HOLE IN 「상자 안은 이동」 IS UNAVOIDABLE, not invented: 유저 asked
  /// for both 「사각형 내부 조작은 지금처럼 위치이동」 and a cross you can
  /// drag, and the cross is inside. It is small against a real selection;
  /// it is 40% of this fixture's 50×50 box, which is why so many pins had
  /// to move their thumb.
  ///
  /// ↩️**THIS EXACT POINT was the only one worth having** while each of the
  /// nine grab targets on a 50×50 box — four corners, four edge middles and
  /// the cross — claimed a 16px radius: the free floor was four small
  /// diamonds, and (32.5,32.5) is the middle of one, 17.68px from the TL
  /// corner, the two nearest edge middles and the cross alike. A handle is
  /// taken in the 16px box round it now (H79-Q2, after F-262's 「보이는 만큼
  /// 존재하도록」), so most of the box is floor again; the point stays
  /// because it is still as far from all of them as a point can be.
  const insideOffTheCross = Offset(32.5, 32.5);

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
      Future<void> Function(CanvasTool tool) setTool,
      Future<void> Function(CanvasViewport viewport) setViewport,
      ValueNotifier<TransformToolOptions> transformOptions,
      BrushEditCacheInvalidationSink cacheSink,
      ValueNotifier<BrushToolState> brush,
    })
  >
  pumpSelectionPanel(
    WidgetTester tester, {
    CanvasTool tool = CanvasTool.select,
    CanvasShapeKind shapeKind = CanvasShapeKind.rect,
    BrushBlendMode blendMode = BrushBlendMode.color,
    ShapeToolOptions shapeOptions = const ShapeToolOptions(),
    // The brush in hand, for a case about what a tool does NOT read of it.
    // Null = the defaults.
    BrushToolState Function(BrushToolState defaults)? brushInHand,
    // Every view the panel ASKS for. The fixture's view is held — it does
    // not move for the asking — so a case reads here whether a gesture was
    // taken as navigation.
    ValueChanged<CanvasViewport>? onViewportChanged,
    TransformMode transformMode = TransformMode.normal,
    CanvasViewport? viewport,
    // Extra committed ink, mounted with the fixture. `null` replaces the
    // in-canvas stroke entirely (a cel whose only ink is off-canvas).
    List<BrushDab>? sourceDabs,
    // A canvas SMALLER than the 800×600 test viewport, so pasteboard
    // coordinates are reachable by a pointer at all.
    CanvasSize canvasSize = BrushCanvasFixture.canvasSize,
    // F-116: the production wiring hands these edges to the session's
    // counting EDIT HOLD. A case that watches the hold passes a recorder.
    ValueChanged<bool>? onSelectionInteractionChanged,
    // F-116-b: the cel ladder a confirm lands on. Null = the standing cel,
    // which is what the session answers with no range live.
    List<BrushFrameKey> Function()? transformTargetKeys,
    // a-marquee-on-a-posed-row: where the row stands on the canvas — the
    // placement the editing canvas wraps the active row in. Null = unposed.
    LayerPoseSample? placement,
    // …and where each cel of the ladder's row stands (④). Null = every cel
    // through the standing row's.
    LayerPoseSample? Function(BrushFrameKey key)? cellPlacementOf,
    // The history the panel lands in. Null = a plain one.
    HistoryManager? withHistory,
    // The app's one memory of a tool held. Null = no hold reaches.
    ToolHoldMemory? toolHold,
    // The panel's key at each pump — a new one mounts a new panel over the
    // same commands, brush and hold. Null = none.
    Key Function()? panelKey,
  }) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
      canvasSize: canvasSize,
    );
    final history = withHistory ?? HistoryManager();
    final commands = CanvasSelectionCommands();
    // 🚨★★★**ONE SINK, HELD.** It was built inline in `pumpWith`, so every
    // pump handed the panel a NEW one and nothing outside could tell the
    // panel a cel had changed.
    //
    // 🧪That is not a tidiness point — it made a whole class of case
    // unmeasurable, and cost F-164 a wrong conclusion: committing a stroke
    // through the coordinator moved the panel's drawn pixels by exactly
    // zero, which reads as 「the picture is gone」 and is actually 「this
    // fixture never repaints a commit」. A control caught it; the sink is
    // what fixes it.
    final cacheSink = BrushEditCacheInvalidationSink();
    final transformOptions = ValueNotifier(
      TransformToolOptions(mode: transformMode),
    );
    addTearDown(transformOptions.dispose);
    // One committed stroke around canvas (30..60, 30..60). An EMPTY list
    // means a blank cel — the coordinator refuses to commit nothing, and
    // "nothing was committed" is exactly the state under test.
    final dabs = sourceDabs ?? [dab(30, 30), dab(45, 45), dab(60, 60)];
    if (dabs.isNotEmpty) {
      coordinator.commitSourceStroke(sourceDabs: dabs);
    }

    // ⚠️Default to an EXPLICIT render 1.0. These cases map screen pixels
    // to canvas pixels one-for-one, and an uncontrolled panel opens at the
    // identity (one artwork px per DEVICE px), which on the 3x test view is
    // a render zoom of 1/3. Saying it here keeps the geometry the
    // assertions were written against, and states the assumption.
    //
    // ⛔Through `seedFromRender`, because the panel's viewport channels are
    // in DEVICE pixels — a bare `CanvasViewport()` here means 100%, and
    // every one-screen-pixel-is-one-canvas-pixel claim below would be off
    // by the harness ratio.
    var liveViewport = viewport ?? seedFromRender(tester, CanvasViewport());
    var liveTool = tool;
    // ONE brush, HELD, the way the workspace holds it: a tool switch is a
    // change IN HAND that the panel hears (H40 ②), not a new panel.
    final inHand =
        brushInHand?.call(BrushToolState.defaults) ?? BrushToolState.defaults;
    final brush = ValueNotifier(
      inHand.copyWith(
        tool: tool,
        // Each verb takes the shape only if it speaks it: a line is the
        // shape tool's alone.
        selectShape: canvasShapeEncloses(shapeKind) ? shapeKind : null,
        fillShape: canvasShapeEncloses(shapeKind) ? shapeKind : null,
        drawShape: canvasToolShapes(CanvasTool.shape).contains(shapeKind)
            ? shapeKind
            : null,
        fillBlendMode: blendMode,
        shapeBlendMode: blendMode,
        shapeOptions: shapeOptions,
      ),
    );
    addTearDown(brush.dispose);
    Future<void> pumpWith(CanvasTool tool) async {
      liveTool = tool;
      brush.value = brush.value.copyWith(tool: tool);
      await tester.pumpWidget(
        MaterialApp(
          // Under the app's one observer of every pointer, which counts the
          // fingers resting on the glass (`CanvasTouchContacts`).
          home: InputInspectorHost(
            child: Scaffold(
              body: RepaintBoundary(
                key: const ValueKey<String>('panel-capture'),
                child: BrushCanvasPanel(
                  key: panelKey?.call(),
                  coordinator: coordinator,
                  // The panel carries its OWN canvas size, independent of the
                  // coordinator's session store — passing only the fixture's
                  // left the panel at the 2340×1654 default, which silently
                  // put every reachable pointer position back on canvas.
                  canvasSize: canvasSize,
                  availableFrameKeys: frameKeys,
                  cacheInvalidationSink: cacheSink,
                  transformTargetKeys: transformTargetKeys,
                  cellPlacementOf: cellPlacementOf == null
                      ? null
                      : (key) => placementOfSample(
                          cellPlacementOf(key),
                          canvasSize,
                        ),
                  interactiveContentPose: placementOfSample(
                    placement,
                    canvasSize,
                  ),
                  historyManager: history,
                  brushToolState: brush,
                  selectionCommands: commands,
                  viewport: liveViewport,
                  onViewportChanged: onViewportChanged,
                  shapeFillDabsFor: (area, color) => buildRegionFillDabs(
                    region: area,
                    color: color,
                    antiAlias: false,
                  ),
                  transformOptions: transformOptions,
                  onSelectionInteractionChanged:
                      onSelectionInteractionChanged,
                  toolHold: toolHold,
                ),
              ),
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
      setTool: pumpWith,
      setViewport: (next) async {
        liveViewport = next;
        await pumpWith(liveTool);
      },
      transformOptions: transformOptions,
      cacheSink: cacheSink,
      brush: brush,
    );
  }

  /// A picture that covers more than the painter's four-tile per-pixel
  /// budget (tiles are 256 px), which is the threshold below which every
  /// float defect is invisible.
  ///
  /// ⚠️ A grid, not a diagonal. The first version of this ran from
  /// (30,30) to (710,506) and touched EXACTLY four tiles, so the budget
  /// covered all of it and the tests it was written for passed without
  /// their fixes. Nine tiles here, comfortably past it.
  final widePicture = <BrushDab>[
    for (var y = 30; y <= 550; y += 40)
      for (var x = 30; x <= 750; x += 40) dab(x.toDouble(), y.toDouble()),
  ];

  /// A picture whose pixels are SEMI-TRANSPARENT and soft-edged, so a
  /// landing dropped on top of it makes the stand-in composition actually
  /// blend.
  ///
  /// ⚠️ The hard opaque squares above cannot measure the composition at
  /// all: `srcOver` of an opaque source is exact by construction, so a
  /// landing made of them agrees with the commit whatever the rounding
  /// does. Every other fixture in this file lifts the WHOLE picture too,
  /// which leaves the pre-commit tiles EMPTY — and composing over nothing
  /// is exact for the same reason.
  BrushDab softDab(double x, double y) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: 0xFFFF2020,
    size: 26,
    opacity: 0.45,
    flow: 0.8,
    hardness: 0.25,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
  );
  final blendedPicture = <BrushDab>[
    for (var y = 40; y <= 520; y += 26)
      for (var x = 40; x <= 720; x += 26) softDab(x.toDouble(), y.toDouble()),
  ];

  /// The cel's CURRENT pixels — 0/null means transparent.
  int inkAt(BrushFrameEditingCoordinator coordinator, int x, int y) {
    return surfaceRgbaInPlace(
          coordinator.currentSurfaceOf(coordinator.activeFrameKey),
          x,
          y,
        ) ??
        0;
  }

  BitmapSurface currentSurface(BrushFrameEditingCoordinator coordinator) =>
      coordinator.currentSurfaceOf(coordinator.activeFrameKey);

  /// How much of the RED fixture ink the COMPOSITED panel is showing —
  /// base, float, held preview and all, exactly what the user's eye gets.
  ///
  /// ⚠️ `toImageSync`, captured before any `runAsync`: the frame under
  /// test is one where nothing has decoded yet, and giving the pipeline an
  /// idle slice first would let the committed tiles land and report the
  /// defect as fixed. The snapshot is read afterwards, which is safe
  /// because it is a snapshot.
  /// WHERE the ink is, not how much of it there is.
  ///
  /// ⚠️ Counting is not enough, and believing a count cost this file a
  /// wrong conclusion once. The base painter's stale fallback draws the
  /// pre-lift picture at the PRE-lift place; on a move whose landing
  /// overlaps its origin those wrong pixels are ink too, so a count reads
  /// them as "covered" and removing the lie reads as a regression.
  /// ↩️That fallback is gone since 2026-09-17 (a tile with no picture is
  /// pictured inside the paint); where, not how much, is still the question.
  Future<List<bool>> screenInkMask(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('panel-capture')),
    );
    final image = boundary.toImageSync();
    late List<bool> mask;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      final bytes = data!.buffer.asUint8List();
      mask = List<bool>.generate(
        bytes.length ~/ 4,
        (i) =>
            bytes[i * 4] > 128 &&
            bytes[i * 4 + 1] < 100 &&
            bytes[i * 4 + 2] < 100,
        growable: false,
      );
    });
    image.dispose();
    return mask;
  }

  /// The panel's raw pixels, same capture as [screenInkMask] but without
  /// the red threshold — for questions about the VALUE of a pixel rather
  /// than whether it counts as ink.
  Future<Uint8List> screenBytes(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey<String>('panel-capture')),
    );
    final image = boundary.toImageSync();
    late Uint8List bytes;
    await tester.runAsync(() async {
      final data = await image.toByteData(format: ImageByteFormat.rawRgba);
      bytes = Uint8List.fromList(data!.buffer.asUint8List());
    });
    image.dispose();
    return bytes;
  }

  /// What the frame gets WRONG against the settled result: ink where the
  /// result has none (`ghost` — a displaced or leftover copy) and none
  /// where the result has ink (`hole`).
  ///
  /// ⚠️ RUN THE FILE WHOLE. `ghost` is drawn by the tile cache's stale
  /// fallback, so its size is how much of the cel had already decoded —
  /// and the cache is a shared singleton that earlier tests in this file
  /// warm. Measured on the same code: 4020 with the file, 0 with
  /// `--plain-name`. A ghost assertion run in isolation is vacuous.
  /// ↩️The stale fallback is gone since 2026-09-17 — a tile with no picture
  /// is pictured inside the paint — so that premise no longer stands; not
  /// measured again since.
  ({int ghost, int hole}) inkDelta(List<bool> frame, List<bool> settled) {
    var ghost = 0;
    var hole = 0;
    for (var i = 0; i < settled.length; i += 1) {
      if (frame[i] && !settled[i]) ghost += 1;
      if (!frame[i] && settled[i]) hole += 1;
    }
    return (ghost: ghost, hole: hole);
  }

  /// Waits for a CONDITION, never for a clock.
  ///
  /// The float preview lands through a real `decodeImageFromPixels`
  /// callback, so a test has to let real async work run — and how long
  /// that takes depends on what else the machine is doing. A fixed delay
  /// passes when the file runs alone and fails in a full suite, which is
  /// the worst way for a test to be wrong: it comes back as a failure in
  /// whatever landed that day.
  ///
  /// Fails loudly on timeout rather than falling through to an assertion
  /// that would blame the code.
  ///
  /// ↩️It ran its own stopwatch, 15 s, until 2026-10-16 — the wait is
  /// [settleAsync]'s now, and so is its ceiling ([waitPatience]).
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() ready, {
    required String reason,
  }) async {
    final came = await settleAsync(
      tester,
      ready,
      beat: const Duration(milliseconds: 10),
    );
    if (!came) {
      fail(
        'timed out after ${waitPatience.inSeconds}s waiting for $reason — '
        'the pipeline never got there, which is a real failure and not a '
        'slow machine',
      );
    }
  }

  /// True once the transform preview widget is mounted — the observable
  /// end of the resample, run once a frame has ended.
  bool previewIsUp() => find
      .byKey(const ValueKey<String>('transform-resample-preview'))
      .evaluate()
      .isNotEmpty;

  /// True once a float draws its warped preview's resample — what a
  /// confirm keeps. ⚠️Not [previewIsUp]: that key is the float overlay's,
  /// mounted wherever a float is.
  bool resampledPreviewIsUp(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<SelectionFloatPainter>()
      .any(
        (painter) => painter.floats.any((float) => float.resampled != null),
      );

  /// A window of both clocks, so the committed surface can paint and any
  /// hold releases.
  Future<void> settle(WidgetTester tester) => lendBothClocks(
    tester,
    rounds: 8,
    beat: const Duration(milliseconds: 16),
  );

  /// The FLOAT's surface painters — every one whose surface is not the
  /// committed cel.
  ///
  /// TS1 moved the float out of the widget tree's own painters: it is a
  /// canvas-space DESCRIPTION now, published so the composite can draw it at
  /// the active layer's depth (that is what makes the rows above occlude it).
  /// Hosts with no composite — this test's panel among them — draw the same
  /// description through [SelectionFloatPainter], so the way to the float is
  /// through that painter's `float`.
  List<BitmapSurfacePainter> floatPainters(
    WidgetTester tester,
    BitmapSurface committed,
  ) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<SelectionFloatPainter>()
      .expand((painter) => painter.floats)
      .map((float) => float.surface)
      .whereType<BitmapSurfacePainter>()
      .where((painter) => !identical(painter.surface, committed))
      .toList();

  Future<void> dragOnLayer(WidgetTester tester, Offset from, Offset to) async {
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + from);
    await tester.pump();
    await gesture.moveTo(origin + to);
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  /// An ordinary MOVE drag: grab the box somewhere that is not a handle
  /// and carry it [by].
  ///
  /// ⚠️THE DELTA IS THE SUBJECT, so it is the argument. These pins used to
  /// spell two absolute points and read the move out of the difference,
  /// and when the grab point had to move off the cross (R5) that spelling
  /// silently changed every one of their deltas.
  Future<void> moveBoxBy(WidgetTester tester, Offset by) =>
      dragOnLayer(tester, insideOffTheCross, insideOffTheCross + by);

  /// A move drag on a box too small to be grabbed at zoom 1, stated in
  /// CANVAS pixels so the pin keeps asserting the landing it always did.
  ///
  /// ↩️**NINE 16px TARGETS DID NOT FIT ON A SMALL BOX.** Four corners,
  /// four edge middles and the anchor cross each claimed a 16px SCREEN
  /// radius, so a box had to be wider than ~46 screen px before any of it
  /// could start a move; the fixture's implicit whole-picture box is 34
  /// canvas px, and at zoom 1 R5's cross took its last free pixel. Zooming
  /// in bought the room back, which is what this helper does.
  ///
  /// ↩️「The answer is not to shrink a radius — those are touch targets」
  /// stood here, and it was this session's reasoning, not the user's. 유저
  /// 2026-10-02 (F-262): 「작동박스가 보이는것보다 큰거같음 … 보이는 만큼
  /// 존재하도록」 — a handle was the square drawn for it, and is the 16px
  /// box it is drawn as big as under the hand now (H79). The pins below keep
  /// their zoom; they are about the landing, and it is the same one.
  Future<void> moveAtZoom(
    WidgetTester tester, {
    required double zoom,
    required Offset grabCanvas,
    required Offset byCanvas,
  }) => dragOnLayer(
    tester,
    grabCanvas * zoom,
    (grabCanvas + byCanvas) * zoom,
  );

  /// One polygon vertex tap: down where it aims, up to commit it.
  Future<void> tapOnLayer(WidgetTester tester, Offset at) async {
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + at);
    await tester.pump();
    await gesture.up();
    await tester.pump();
  }

  /// The ants painter as MOUNTED — so a fix that only reaches the model
  /// cannot pass.
  SelectionAntsPainter? antsOnScreen(WidgetTester tester) {
    final paints = tester.widgetList<CustomPaint>(
      find.descendant(
        of: find.byKey(layerKey),
        matching: find.byType(CustomPaint),
      ),
    );
    for (final paint in paints) {
      final painter = paint.painter;
      if (painter is SelectionAntsPainter) {
        return painter;
      }
    }
    return null;
  }

  SelectionTransformChrome? chromeOnScreen(WidgetTester tester) =>
      antsOnScreen(tester)?.transformChrome;

  /// Horizontal extent in VIEWPORT space, so the assertions never have to
  /// know the zoom the panel settled on.
  ({double left, double right, double width}) extentOf(List<Offset> points) {
    var left = points.first.dx;
    var right = points.first.dx;
    for (final point in points) {
      if (point.dx < left) left = point.dx;
      if (point.dx > right) right = point.dx;
    }
    return (left: left, right: right, width: right - left);
  }

  /// 🗣️F-671 (유저 2026-12-09, through 관제): 「선택 → 다른 브러시 → 선택
  /// 도구로 돌아오면 개미행렬이 멈춘다」 — 「성능 때문이 아니면 조건 없이
  /// 움직이게」. A painting tool unmounts the layer and the region outlives
  /// it (R28-S), so coming back MOUNTS a layer holding a selection.
  ///
  /// Read off the ants as mounted: how often their painter is told to
  /// repaint over a few frames — the march, and nothing else ticks it.
  testWidgets('F-671 the ants march again when the selection tool comes '
      'back from a painting tool', (tester) async {
    Future<int> antsStepsOver(WidgetTester tester) async {
      final ants = antsOnScreen(tester)!;
      var steps = 0;
      void step() => steps += 1;
      ants.addListener(step);
      for (var frame = 0; frame < 3; frame += 1) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      ants.removeListener(step);
      return steps;
    }

    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(120, 120));
    // Its own ants, once its runs are told: none is up before, and none
    // marches.
    expect(
      await settleAsync(
        tester,
        () => antsOnScreen(tester)!.committed!.told.up != null,
      ),
      isTrue,
      reason: '⛔premise: the selection\'s ants are up',
    );
    expect(
      await antsStepsOver(tester),
      greaterThan(0),
      reason: '⛔premise: a fresh marquee marches',
    );

    await env.setTool(CanvasTool.brush);
    expect(antsOnScreen(tester), isNull, reason: '⛔premise: no layer here');

    await env.setTool(CanvasTool.select);
    expect(antsOnScreen(tester), isNotNull, reason: 'the region came back');
    expect(
      await antsStepsOver(tester),
      greaterThan(0),
      reason: 'the ants march as soon as the layer is back, not at the '
          'next write',
    );
  });

  testWidgets('㉝ 삭제 pulls the move box in with it — the chrome frames '
      'what is selected NOW, not what was selected first', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(120, 120));

    await env.setTool(CanvasTool.move);
    final before = chromeOnScreen(tester);
    expect(before, isNotNull, reason: 'the move tool shows the box at once');
    final wide = extentOf(before!.box);
    expect(wide.width, greaterThan(0));

    // 삭제: a second drag cuts the right half back out.
    await env.setTool(CanvasTool.select);
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.subtract,
    );
    await tester.pump();
    await dragOnLayer(tester, const Offset(70, 10), const Offset(140, 140));

    final region = env.commands.region!;
    expect(
      region.selectedBounds.right,
      lessThan(region.coverageBounds.right),
      reason: 'precondition: the 삭제 really took an edge band off',
    );

    await env.setTool(CanvasTool.move);
    final after = chromeOnScreen(tester)!;
    final narrow = extentOf(after.box);

    expect(
      narrow.left,
      moreOrLessEquals(wide.left, epsilon: 1),
      reason: 'the untouched side stays put',
    );
    expect(
      narrow.right,
      lessThan(wide.right - wide.width / 4),
      reason: 'the box gave up the subtracted half',
    );
    // The handles are the same box, so they have to come along; reading
    // them separately is what catches a chrome built from two sources.
    expect(
      extentOf(after.handles).right,
      moreOrLessEquals(narrow.right, epsilon: 1),
    );
  });

  testWidgets('P3a: the bytes the PREVIEW showed are the bytes Enter '
      'writes — the contract, tested at last', (tester) async {
    // Before P3a this was untestable because it was false. The affine and
    // quad previews were a Skia widget Transform over tiles drawn at
    // FilterQuality.none, and the mesh preview was drawVertices through an
    // ImageShader at FilterQuality.medium — three screen approximations,
    // none of which agreed with the Catmull-Rom the commit ran. The whole
    // point of a mode that preserves colours exactly is to SEE the result
    // before committing to it, so the preview and the commit now share one
    // buffer rather than two computations that ought to match.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    debugLastResampledFloat = null;
    env.commands.beginTransform();
    await tester.pump();
    // A rotation, so the resampler actually runs (a pure translation
    // short-circuits and never reaches it).
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 0,
        ty: 0,
        rotationDegrees: 24,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();

    final previewed = debugLastResampledFloat;
    expect(
      previewed,
      isNotNull,
      reason: 'an open rotation must have produced a resampled float',
    );
    final stamp = previewed!.stamp!;
    final previewBytes = Uint8List.fromList(stamp.rgba);
    final landing = stamp.landingRect(previewed.center);
    final (left, top) = (landing.left, landing.top);

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.movePending, isFalse);

    // Every fully opaque pixel of the preview must be exactly that colour
    // in the landed picture. Opaque only: a partial-alpha pixel composites
    // against whatever was underneath, which is a different question.
    var checked = 0;
    for (var y = 0; y < stamp.height; y += 1) {
      for (var x = 0; x < stamp.width; x += 1) {
        final offset = (y * stamp.width + x) * 4;
        if (previewBytes[offset + 3] != 255) {
          continue;
        }
        final landed = surfaceRgbaInPlace(
          currentSurface(env.coordinator),
          left + x,
          top + y,
        );
        expect(
          landed,
          isNotNull,
          reason: 'the preview showed a pixel at ($x,$y) and nothing landed',
        );
        expect(
          [
            landed! & 0xff,
            (landed >> 8) & 0xff,
            (landed >> 16) & 0xff,
            (landed >> 24) & 0xff,
          ],
          [
            previewBytes[offset],
            previewBytes[offset + 1],
            previewBytes[offset + 2],
            previewBytes[offset + 3],
          ],
          reason: 'preview and commit disagree at ($x,$y)',
        );
        checked += 1;
      }
    }
    expect(
      checked,
      greaterThan(0),
      reason: 'a preview with no opaque pixel proves nothing',
    );
  });

  // ↩️「🚨a REFUSED resample still opens the gate, so the next transform
  // previews」 stood here: one resample at a time was paced by its upload,
  // and an upload the engine refused had left that gate closed for the life
  // of the widget — the handles and ants at 60 fps over pixels that
  // stopped. Its refusal came through `debugRawRgbaUploader`. Nothing is
  // uploaded for the screen of a warp now — its resample is laid as tiles,
  // and pictured, where a canvas asks, through the door every tile takes —
  // and the frame paces it (a-float-premultiplies-in-the-c-each-step,
  // `float_warp_test` 「what an open box shows, a frame at a time」).

  // ↩️「P3a: an arrow-key nudge with the box open moves the PICTURE, not just
  // the outline」 stood here. It pinned the nudge's own `_preview.schedule()`
  // — a mutation of the open warp that forgot to resample moved the ants
  // while the artwork stayed put. The nudge is gone with its schedule call
  // (F-86, 유저 2026-09-12: 「기능부터 잔존코드 싹 삭제」); the numbers and the
  // handles that still move an open box are pinned by the resample tests
  // above.

  testWidgets('the DEFAULT mode smooths — the guard that keeps the '
      'colour-preservation assertions from being vacuous', (tester) async {
    // Named for what it actually does. It does NOT drive the AA-off
    // switch: this harness builds BrushCanvasPanel without
    // transformResampleMode, so the layer reads the blend default and no
    // test here can change it.
    //
    // What it is for: the colour-preservation tests elsewhere assert that
    // Pick invents no new colours. That assertion is worth nothing unless
    // the default DOES invent them on the same transform — otherwise a
    // resampler that had quietly stopped interpolating would satisfy both.
    // This is the control.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    final before = currentSurface(env.coordinator);
    final sourceColours = <int>{};
    for (var y = 0; y < 90; y += 1) {
      for (var x = 0; x < 90; x += 1) {
        final pixel = surfaceRgbaInPlace(before, x, y);
        if (pixel != null && (pixel >> 24) != 0) sourceColours.add(pixel);
      }
    }
    expect(sourceColours, isNotEmpty);

    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 0,
        ty: 0,
        rotationDegrees: 24,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    // Blend is the default, and a rotation through it MUST invent
    // in-between colours — otherwise the assertion below proves nothing.
    final landed = currentSurface(env.coordinator);
    var invented = 0;
    for (var y = 0; y < 90; y += 1) {
      for (var x = 0; x < 90; x += 1) {
        final pixel = surfaceRgbaInPlace(landed, x, y);
        if (pixel != null &&
            (pixel >> 24) != 0 &&
            !sourceColours.contains(pixel)) {
          invented += 1;
        }
      }
    }
    expect(
      invented,
      greaterThan(0),
      reason:
          'AA on must smooth; if it does not, the AA-off assertion in '
          'the sibling test is vacuous',
    );
  });

  testWidgets('the layer mounts for selection tools only', (tester) async {
    await pumpSelectionPanel(tester, tool: CanvasTool.brush);
    expect(find.byKey(layerKey), findsNothing);

    await pumpSelectionPanel(tester);
    expect(find.byKey(layerKey), findsOneWidget);
    expect(find.byType(CanvasSelectionLayer), findsOneWidget);
  });

  // 🗣️F-231 ② (유저 2026-09-29): 「선택도구 쓴채로 변형하고, 언두하면 선택도구
  // 개미행렬 라인이 과거로 안돌아가고 그것만 남아있는데 그거도 같이 한번에
  // 언두되도록」. The entry has carried the selection since F-38c — but it was
  // told the shape the box had ALREADY moved, so the undo put that one back.
  testWidgets('a moved selection comes back with its pixels in the one undo '
      'the confirm made — and a redo moves it again', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    final selected = env.commands.region!.selectedBounds;

    await env.setTool(CanvasTool.move);
    await moveBoxBy(tester, const Offset(10, 5));
    env.commands.confirmPendingMove();
    await tester.pump();
    final moved = env.commands.region!.selectedBounds;
    expect(moved.left, selected.left + 10, reason: 'the outline went too');

    env.history.undo();
    await tester.pump();
    expect(env.commands.region!.selectedBounds, selected);
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'and the pixels, in the same step',
    );

    env.history.redo();
    await tester.pump();
    expect(env.commands.region!.selectedBounds, moved);
  });

  testWidgets('marquee selects; the MOVE tool floats a session and the '
      'confirm lands ONE undoable pixel move (R11-⑧/R16-①)', (tester) async {
    final env = await pumpSelectionPanel(tester);

    // Marquee around the whole stroke (viewport is identity: local ==
    // canvas coordinates).
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(env.commands.hasSelection, isTrue);

    // A MARQUEE-tool drag inside the region draws a NEW region — content
    // never moves on the selection tools.
    await dragOnLayer(tester, const Offset(25, 25), const Offset(68, 68));
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
    expect(env.commands.hasSelection, isTrue);

    // The MOVE tool opens a TVP-style SESSION: the lift's erase lands raw
    // (origin vanishes), drags move only the floating stamp — nothing is
    // undoable until the CONFIRM.
    await env.setTool(CanvasTool.move);
    final entriesBeforeMove = env.history.undoCount;
    await moveBoxBy(tester, const Offset(10, 5));

    // 🚨★★★**THE CEL KEEPS ITS INK WHILE THE BOX IS OPEN** (2026-09-17).
    // This read the opposite until then — 「pending: the base holds only the
    // erase — origin is blank」 — because the lift committed its erase at
    // once. A move session writes nothing until it lands now, so the
    // document still holds the original and the hole lives only in what the
    // panel DRAWS. The screen half is pinned by 「전/중/후 같은 그림」 below.
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'pending: nothing is written yet, so the cel is untouched',
    );
    expect(env.commands.movePending, isTrue);
    expect(
      env.history.undoCount,
      entriesBeforeMove,
      reason: 'nothing is undoable before the confirm',
    );

    // CONFIRM: one history entry; the pixels land moved by (+10,+5).
    env.commands.confirmPendingMove();
    await tester.pump();
    expect(env.commands.movePending, isFalse);
    expect(env.history.undoCount, entriesBeforeMove + 1);
    expect(inkAt(env.coordinator, 40, 35), isNonZero);
    expect(inkAt(env.coordinator, 28, 28), 0);

    env.history.undo(); // the WHOLE session (lift + move) as one step
    await tester.pump();
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'one undo restores the pre-lift picture',
    );

    env.history.redo();
    await tester.pump();
    expect(inkAt(env.coordinator, 40, 35), isNonZero);

    // Outside the region the move tool does nothing.
    await dragOnLayer(tester, const Offset(150, 150), const Offset(170, 170));
    expect(inkAt(env.coordinator, 40, 35), isNonZero);
  });

  /// 🚨a-marquee-on-a-posed-row (found 2026-09-25, measured): the marquee
  /// is drawn on the CANVAS, around the picture the user sees; a posed row
  /// shows its artwork somewhere else. The lift took the marquee as the
  /// row's own coordinates, lifted the empty artwork under it, and the move
  /// opened no session at all — the picture stayed where it was.
  ///
  /// The oracle is the one sentence for every placement: the row's ARTWORK
  /// ends up where the placement puts the moved picture — the pixels move
  /// by the canvas drag carried back through the placement.
  group('a POSED row: the box moves the picture the user sees', () {
    Future<void> selectMoveConfirm(
      WidgetTester tester,
      ({
        BrushFrameEditingCoordinator coordinator,
        HistoryManager history,
        CanvasSelectionCommands commands,
        Future<void> Function(CanvasTool tool) setTool,
        Future<void> Function(CanvasViewport viewport) setViewport,
        ValueNotifier<TransformToolOptions> transformOptions,
        BrushEditCacheInvalidationSink cacheSink,
        ValueNotifier<BrushToolState> brush,
      })
      env,
    ) async {
      // Around what the canvas SHOWS: artwork 30..60 placed at 130..160.
      await dragOnLayer(tester, const Offset(120, 20), const Offset(170, 70));
      expect(env.commands.hasSelection, isTrue);
      await env.setTool(CanvasTool.move);
      await dragOnLayer(
        tester,
        const Offset(132.5, 32.5),
        const Offset(142.5, 37.5),
      );
      expect(
        env.commands.movePending,
        isTrue,
        reason: 'the lift found the picture under the marquee',
      );
      // The float is on the CANVAS, where the box carried the picture: the
      // middle dab — shown at (145,45) under both placements below — moved
      // by the drag.
      final float = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<SelectionFloatPainter>()
          .single
          .floats
          .single;
      expect(
        surfaceRgbaInPlace(
          float.surface!.surface,
          155 - float.surfaceOffset.x.round(),
          50 - float.surfaceOffset.y.round(),
        ),
        isNonZero,
        reason: 'the float shows the picture where the box is',
      );
      env.commands.confirmPendingMove();
      await tester.pump();
    }

    testWidgets('moved right by 100: the drag moves the artwork by the drag',
        (tester) async {
      const size = BrushCanvasFixture.canvasSize;
      final env = await pumpSelectionPanel(
        tester,
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
          ),
          anchorPoint: null,
        ),
      );
      await selectMoveConfirm(tester, env);

      expect(inkAt(env.coordinator, 40, 35), isNonZero);
      expect(inkAt(env.coordinator, 70, 65), isNonZero);
      expect(
        inkAt(env.coordinator, 30, 30),
        0,
        reason: 'the picture LEFT where it was — it did not stay behind',
      );
      expect(
        inkAt(env.coordinator, 140, 35),
        0,
        reason: 'and nothing landed at the canvas coordinates as artwork',
      );
    });

    testWidgets('turned a quarter about its middle and moved right by 100: '
        'the artwork moves by the drag turned back', (tester) async {
      // The ink's own middle (45,45) is the anchor, placed at (145,45) and
      // turned 90° clockwise — the diagonal (30,30)→(60,60) shows as
      // (160,30)→(130,60), inside the same marquee.
      final env = await pumpSelectionPanel(
        tester,
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: 145, y: 45),
            rotationDegrees: 90,
          ),
          anchorPoint: CanvasPoint(x: 45, y: 45),
        ),
      );
      await selectMoveConfirm(tester, env);

      // The canvas drag (+10,+5), turned back a quarter: (+5,−10).
      expect(inkAt(env.coordinator, 35, 20), isNonZero);
      expect(inkAt(env.coordinator, 65, 50), isNonZero);
      expect(inkAt(env.coordinator, 30, 30), 0);
    });

    // With NO selection the move tool's box frames the whole picture
    // (R26 #13) — the picture the canvas SHOWS, which on a posed row is
    // not where its ink sits in the artwork.
    testWidgets('with no selection, the box frames the picture where the '
        'row shows it', (tester) async {
      const size = BrushCanvasFixture.canvasSize;
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
          ),
          anchorPoint: null,
        ),
      );
      expect(env.commands.hasSelection, isFalse);

      // The unposed pin's grab point, where the row shows it.
      await moveAtZoom(
        tester,
        zoom: 3,
        grabCanvas: const Offset(136.5, 36.5),
        byCanvas: const Offset(10, 5),
      );
      expect(
        env.commands.movePending,
        isTrue,
        reason: 'the press on the picture opened the whole-picture session',
      );
      env.commands.confirmPendingMove();
      await tester.pump();
      expect(inkAt(env.coordinator, 40, 35), isNonZero, reason: '+10,+5');
      expect(inkAt(env.coordinator, 30, 30), 0);
    });

    // The shape fill paints the outline it was handed (R26 #10) — drawn on
    // the canvas, so on a posed row the fill goes where the row SHOWS it.
    testWidgets('a shape fill paints the artwork its outline shows', (
      tester,
    ) async {
      const size = BrushCanvasFixture.canvasSize;
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.fillShape,
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
          ),
          anchorPoint: null,
        ),
      );
      expect(inkAt(env.coordinator, 70, 70), 0, reason: 'blank to begin with');

      await dragOnLayer(tester, const Offset(160, 60), const Offset(190, 90));
      await tester.pump();

      expect(
        inkAt(env.coordinator, 70, 70),
        isNonZero,
        reason: 'the canvas outline (160..190) shows artwork (60..90)',
      );
      expect(inkAt(env.coordinator, 170, 70), 0);
    });

    // The COMMIT's clip, for what reaches it with no live raster to have
    // been pre-blended through — a shape fill is one (R26 #18: 「선택하고
    // 그리면 선택 내부만 그려진다」, whatever drew it).
    testWidgets('a shape fill inside the selection the user sees lands, and '
        'is clipped to it', (tester) async {
      const size = BrushCanvasFixture.canvasSize;
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.fillShape,
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
          ),
          anchorPoint: null,
        ),
      );
      // The canvas 150..180 × 50..100 — artwork 50..80 on this row.
      env.commands.setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 150, top: 50, right: 180, bottom: 100),
        ),
      );
      await tester.pump();

      await dragOnLayer(tester, const Offset(160, 60), const Offset(190, 90));
      await tester.pump();

      expect(inkAt(env.coordinator, 70, 70), isNonZero, reason: 'inside');
      expect(
        inkAt(env.coordinator, 85, 70),
        0,
        reason: 'past the selection it was clipped',
      );
    });

    // ④ A range confirm lands every cel of the range (F-116-b), and a range
    // can name rows placed differently: each cel crosses through its OWN
    // row's placement, the one the pixel verbs restate an outline through.
    testWidgets('a range confirm lands each cel through its OWN row\'s '
        'placement', (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      // The other cel's row is placed 100 to the LEFT: its ink at artwork
      // (130,40) shows at canvas (30,40), inside the same outline as the
      // standing cel's (unplaced) picture.
      final placedLeft = (
        pose: TransformPose(center: CanvasPoint(x: -100, y: 0)),
        anchorPoint: CanvasPoint(x: 0, y: 0),
      );
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => [keys[0], keys[1]],
        cellPlacementOf: (key) => key == keys[1] ? placedLeft : null,
      );
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(sourceDabs: [dab(130, 40)]);
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      env.commands.setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 20, top: 20, right: 70, bottom: 70),
        ),
      );
      await tester.pump();

      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      env.coordinator.selectFrame(keys[1]);
      expect(
        inkAt(env.coordinator, 140, 45),
        isNonZero,
        reason: 'its own ink, moved +10,+5 in its own artwork',
      );
      expect(inkAt(env.coordinator, 130, 40), 0, reason: 'and not left');
    });
  });

  /// 🚨★★★**F-164 — 유저 2026-09-18 실기**: 「변형중에 다른프레임가면 변형
  /// 실루엣 초록색되고 **돌아가면 그림사라져있는데**」.
  ///
  /// A move session lives in TWO places: the layer holds the float, the
  /// panel holds the HOLE it draws in that cel's place
  /// (`CanvasPanelLift`). Walking the sheet drops the float (유저 확정
  /// 2026-09-17: 「프레임이동 … 착지안하고」) — and the host has to be told,
  /// or its session stays open for the rest of the run: its derived view
  /// stays held under the store's discipline, and the cel it was cut from
  /// keeps drawing a hole nothing can close.
  ///
  /// ⛔`inkAt` cannot see it — the cel is untouched until the confirm
  /// (`314aa6e8`). The release is the thing to measure.
  testWidgets('F-164: an OPEN transform box that walks to another frame and '
      'back still shows the picture, and still reads as changed',
      (tester) async {
    /// The panel's DARK pixels — the fixture's committed stroke paints
    /// near-black. ⛔Not [screenInkMask], whose threshold is red: that
    /// counts the marching ANTS, and measured 16 px of an 800×600 panel
    /// while saying nothing at all about the picture.
    Future<int> drawnInk() async {
      final bytes = await screenBytes(tester);
      var dark = 0;
      for (var i = 0; i + 3 < bytes.length; i += 4) {
        if (bytes[i] < 80 && bytes[i + 1] < 80 && bytes[i + 2] < 80) {
          dark += 1;
        }
      }
      return dark;
    }

    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    final settled = await drawnInk();
    expect(
      settled,
      greaterThan(100),
      reason: '⛔fixture premise: the panel DRAWS the committed stroke',
    );

    // The user's state: a box OPEN and already dragged — 변형중, and red.
    env.commands.beginTransform();
    await tester.pump();
    await moveBoxBy(tester, const Offset(10, 0));
    expect(env.commands.transformActive, isTrue);
    expect(
      antsOnScreen(tester)?.sessionHasChanges,
      isTrue,
      reason: '⛔fixture premise: a dragged box is red (H28)',
    );

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    expect(
      await drawnInk(),
      greaterThan(settled ~/ 2),
      reason:
          '🚨유저 2026-09-18: 「돌아가면 그림사라져있는데」 — the cel this box '
          'was cut from must not still be drawn with its hole',
    );
    expect(
      antsOnScreen(tester)?.sessionHasChanges,
      isTrue,
      reason:
          '🚨유저: 「변형중이면 빨간색 유지여야하고」 — the box is still open '
          'and still holds an unconfirmed change, so it still reads red',
    );
    expect(
      env.history.undoCount,
      0,
      reason: '⛔and nothing landed on the way — 「착지안하고」',
    );
  });

  /// 🚨★★★**F-164 — 유저 2026-09-18, the whole procedure they gave**:
  ///
  /// > 「프레임1,2에 그림을 그려두고, 프레임1에서 변형으로 확대한 다음
  /// > **확정하지 않고**, 프레임2가면 **프레임1의 그림이 그대로 남아있는**
  /// > 문제. 그리고 **확정버튼도 사라지는** 문제. 그리고 **프레임2의 변형이
  /// > 시작되야하는데 시작되지도 않는** 문제. 그 상태에서 엔터버튼으로
  /// > 확정시키고 프레임1가면 **프레임1의 그림이 사라짐**. **새로 선을 그어도
  /// > 긋고나서 커밋하면 사라짐**」
  ///
  /// ⚠️**BOTH FRAMES HAVE INK, and that is the condition the first attempt at
  /// this pin was missing.** With ink on only one cel the holed surface
  /// shares every tile it did not hole, so nothing on screen changes and the
  /// leak is invisible. 🧪Measured: that version passed while the shipped app
  /// lost pictures.
  ///
  /// The last symptom is the one that matters most — it is not about the
  /// transform at all any more. A session the layer let go of without telling
  /// the HOST leaves `CanvasPanelLift`'s session open for that cel, so
  /// `holedSurfaceFor` keeps drawing it with its hole, and anything drawn
  /// there afterwards is masked away on commit.
  testWidgets('F-164: a box left open on one frame lets that cel go, and the '
      'cel it came from keeps its picture', (tester) async {
    Future<int> drawnInk() async {
      final bytes = await screenBytes(tester);
      var dark = 0;
      for (var i = 0; i + 3 < bytes.length; i += 4) {
        if (bytes[i] < 80 && bytes[i + 1] < 80 && bytes[i + 2] < 80) {
          dark += 1;
        }
      }
      return dark;
    }

    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    // Frame TWO gets ink of its own, somewhere else on the canvas.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(
      sourceDabs: [dab(120, 120), dab(140, 140)],
    );
    await env.setTool(CanvasTool.move);
    // ⚠️**BASELINE UNDER THE SAME CHROME.** This counts dark pixels over
    // the whole panel, and the box's own buttons are dark chrome — the
    // cancel button 유저 asked for on 2026-09-22 added ~950 of them, which
    // a bare baseline read as a picture arriving. So the baseline is taken
    // with a box open too, and what is left in the comparison is the
    // PICTURE, which is what the pin is about.
    env.commands.beginTransform();
    await tester.pump();
    final frameTwoSettled = await drawnInk();
    env.commands.cancelTransform();
    await tester.pump();
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    final frameOneSettled = await drawnInk();
    expect(
      frameOneSettled,
      greaterThan(100),
      reason: '⛔fixture premise: frame one draws its own stroke',
    );
    expect(
      frameTwoSettled,
      greaterThan(100),
      reason: '⛔fixture premise: frame two draws a stroke of ITS own',
    );

    // Scale the box on frame one and DO NOT confirm.
    env.commands.beginTransform();
    await tester.pump();
    await moveBoxBy(tester, const Offset(15, 15));
    expect(env.commands.transformActive, isTrue, reason: 'the box is open');

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);

    expect(
      await drawnInk(),
      closeTo(frameTwoSettled, frameTwoSettled * 0.2),
      reason:
          '①유저: 「프레임2가면 프레임1의 그림이 그대로 남아있는 문제」 — the '
          'float belongs to the cel it was cut from and may not follow',
    );
    expect(
      env.commands.transformActive,
      isTrue,
      reason:
          '③유저: 「프레임2의 변형이 시작되야하는데 시작되지도 않는 문제」. '
          'The box and its numbers survive a frame walk on purpose (유저 확정 '
          '2026-09-17) and apply to whatever cel they then stand on',
    );
    // 🚨★★★**THE HOST LET GO TOO** — the half that costs a picture. A
    // session the layer drops without telling the host stays open there,
    // and the cel it was cut from goes on being drawn through its hole
    // (유저: 「돌아가면 그림사라져있는데 … 새로 선을 그어도 긋고나서 커밋하면
    // 사라짐」).
    //
    // ⛔It counts VIEWS, not bytes. An open session is worth 0 bytes — its
    // holed surface shares every tile it did not hole — which is how an
    // earlier attempt at this pin measured nothing and passed.
    //
    // 🚨★★★**EXACTLY ONE, AND THE TWO WRONG ANSWERS ARE DIFFERENT BUGS.**
    // ↩️This asked for ZERO until 2026-09-19, when the box still arrived
    // EMPTY and the count was of nothing at all. Now the arrival starts
    // the transform here, so:
    // · 2 = the session the layer let go of is still open on the cel we
    //   left, which is the leak this pin was built for;
    // · 0 = the box arrived and lifted nothing, which is 유저's ③
    //   「프레임2의 변형이 시작되야하는데 시작되지도 않는 문제」.
    expect(
      env.coordinator.frameStore.reclaimableViewCount,
      1,
      reason:
          'the cel we LEFT was let go of, and the cel we arrived at opened '
          'one of its own — two would be the leak, zero would be the box '
          'arriving empty',
    );
    expect(
      find.byKey(const ValueKey<String>('selection-move-confirm')),
      findsOneWidget,
      reason: '②유저: 「확정버튼도 사라지는 문제」',
    );

    // Enter, then back to frame one.
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    expect(
      await drawnInk(),
      greaterThan(frameOneSettled ~/ 2),
      reason: '④유저: 「프레임1가면 프레임1의 그림이 사라짐」',
    );

    // ⛔**⑤ IS PINNED BY ITS CAUSE, NOT BY ITS PICTURE — and that is a
    // measurement, not a shrug.** 유저's last symptom is 「새로 선을 그어도
    // 긋고나서 커밋하면 사라짐」: a cel still drawn through a stale hole
    // swallows whatever is drawn on it next. The hole exists only while the
    // HOST's session is open, and the assertion above says it is not — which
    // is the same fact one step earlier, and the step a mutant can reach.
    //
    // 🧪Why not the picture too, with a CONTROL rather than a guess: commit
    // a stroke through the coordinator on a cel this panel has ALREADY
    // drawn, and its pixels do not move — with the cache sink wired, which
    // this fixture could not even reach until this round built ONE instead
    // of a fresh one per pump. (A cel it has NOT drawn yet does show, which
    // is how the two-frame setup above works at all.) Nothing pokes the
    // panel the way the brush host does, so the picture half needs a rig
    // that DRAWS — and that rig must open with this same control, because
    // an instrument that cannot move satisfies 「the ink went up」 by
    // failing, and satisfies nothing at all by passing.
  });

  /// 🚨`a-box-walked-onto-an-empty-cel-floats-the-old-picture` (measured
  /// 2026-10-09): a box walked onto a cel with nothing to lift went on
  /// showing the float of the cel it had left — the float's pictures lived
  /// on the layer and outlived the session they were made from. F-164 ①
  /// (「프레임2가면 프레임1의 그림이 그대로 남아있는 문제」) was pinned only
  /// where the cel walked to HAS ink, whose fresh lift replaced them.
  testWidgets('a box walked onto a cel with nothing to lift floats nothing '
      'there — the cel it left does not follow', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    await moveBoxBy(tester, const Offset(15, 15));
    final preview = find.byKey(
      const ValueKey<String>('transform-resample-preview'),
    );
    expect(
      preview,
      findsOneWidget,
      reason: '⛔fixture premise: frame one floats its stroke',
    );

    // Frame two has no ink at all.
    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();

    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'the box walks with its numbers (유저 확정 2026-09-17)',
    );
    expect(
      preview,
      findsNothing,
      reason: '🚨frame one\'s float is drawn over frame two',
    );
  });

  /// 🚨★★★**③ 유저 2026-09-18: 「프레임2의 변형이 시작되야하는데 시작되지도
  /// 않는 문제」**, and in the same breath 「변형이 제대로 **프레임바뀌면
  /// 다음 프레임에 적용시작** 한다던가」.
  ///
  /// ⛔**AN OPEN BOX IS NOT A STARTED TRANSFORM**, and the pin above cannot
  /// tell the two apart — it counts ink, and a translation moves every
  /// pixel without changing how many there are. 유저's own next step says
  /// what「시작됐다」means: 「그 상태에서 **엔터버튼으로 확정**시키고」. So
  /// the question this asks is the one they asked: press Enter on the cel
  /// you walked to, and THAT cel must move by the numbers you carried.
  testWidgets('③stepping to another cel STARTS its transform — Enter there '
      'moves THAT cel by the numbers you carried', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    // 유저: 「프레임1,2에 그림을 그려두고」 — and frame two's drawing is
    // somewhere ELSE on the canvas, the way a drawing that moves is.
    //
    // 🚨★★★**THAT IS THE POINT, AND IT IS 유저'S ANSWER TO F-164-Q1**
    // (2026-09-19): with no selection the box is 「the picture」, and which
    // picture that is depends on the cel you stand on — so the outline is
    // re-read here and frame two's own drawing is what gets lifted. Frame
    // ONE's silhouette is 28..62; (120,120) is nowhere near it, and it
    // still has to work.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    // ⚠️Stated rather than dragged: a drag is in LAYER coordinates and the
    // answer is read in CANVAS ones, so a displacement written as a number
    // is the only one both ends agree about.
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 15,
        ty: 15,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    expect(env.commands.transformActive, isTrue, reason: 'the box is open');

    // Walk to frame two WITHOUT confirming — 유저: 「확정하지 않고, 프레임2
    // 가면」.
    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();
    expect(
      env.commands.transformActive,
      isTrue,
      reason: '②유저: 「확정버튼도 사라지는문제」 — the box survives the walk',
    );

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      inkAt(env.coordinator, 135, 135),
      isNonZero,
      reason:
          '유저: 「프레임2의 변형이 시작되야하는데」 — 배율·회전·이동의 '
          '편집값이 그대로 전달돼 이 셀 제 그림에 걸렸으니, 엔터가 그만큼 '
          '옮긴다',
    );
    expect(
      inkAt(env.coordinator, 120, 120),
      0,
      reason: '옮긴 것이지 복사한 것이 아니다',
    );
  });

  /// 🚨★★★**선택을 하던 안하던 동작이 바뀌는게 없다** (유저 2026-09-19,
  /// answering F-164-Q1: 「1번. 상자의 크기가 달라지는게 중요한게아니야.
  /// **중요한건 배율 회전 이동의 편집값이 그대로 전달되는거야**」).
  ///
  /// The two kinds of region ARE different things — one is a place the user
  /// drew, the other is 「the picture」 — so the law cannot be 「they behave
  /// identically」 in general. It is one sentence that covers both: **the
  /// numbers transfer, and the cel you arrive at moves its own pixels under
  /// whatever the region means there.**
  ///
  /// ⛔So this is not a pin on 「the code has no branch」, which a reader can
  /// check and a mutant cannot. It runs the two states through the SAME
  /// script on content BOTH regions cover, where the law says the answers
  /// must match — and they can only match if neither path is special.
  testWidgets('선택을 하던 안하던 — 걸어간 셀이 제 그림을 같은 값만큼 옮긴다', (
    tester,
  ) async {
    Future<int> confirmedOnFrameTwo({required bool withSelection}) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      if (withSelection) {
        // ⚠️A rect that covers BOTH cels' drawings, so the OUTLINE is not
        // what makes the two answers differ — otherwise this would be
        // measuring the fixture, not the law.
        env.commands.setRegion(
          CanvasSelectionRegion.shape(
            CanvasSelectionShape.rect(
              left: 20,
              top: 20,
              right: 160,
              bottom: 160,
            ),
          ),
        );
        await tester.pump();
      }
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 15,
          ty: 15,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      env.coordinator.selectFrame(keys[1]);
      await env.setTool(CanvasTool.move);
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      return inkAt(env.coordinator, 135, 135);
    }

    final drawn = await confirmedOnFrameTwo(withSelection: true);
    expect(
      drawn,
      isNonZero,
      reason: '⛔CONTROL: 선택이 있을 때는 옮겨졌다 — 두 0을 비교하지 않는다',
    );
    expect(
      await confirmedOnFrameTwo(withSelection: false),
      drawn,
      reason: '유저: 「선택을 하던 안하던 동작이 바뀌는게 없으니까」',
    );
  });

  /// 🚨★★★**THE PIVOT TRAVELS WITH THE BOX, NOT WITH THE NUMBERS.**
  ///
  /// 유저 2026-09-19: 「중요한건 **배율 회전 이동의 편집값이 그대로
  /// 전달**되는거야」. Carrying the cel-you-left's pivot would read the same
  /// in the panel and land this cel's drawing somewhere off to one side —
  /// the numbers would look transferred and not be.
  ///
  /// ⚠️**IT TAKES A SCALE TO SEE IT AT ALL.** 🧪Measured 2026-09-19: with
  /// the pins above, which all move the box by a pure translation, deleting
  /// the re-aim outright changed NOTHING — a translation is the same about
  /// any pivot. Only a scale (or a rotation) asks where the centre is.
  // 🗣️유저 2026-09-19: 「중요한건 배율 회전 이동의 편집값이 그대로 전달
  // 되는거야」, and of the cross on 09-20: 「편집값은 절대값이야. 그냥
  // 고정이야」. ↩️The walk named the scales, the rotation and the move one by
  // one — the list predates the cross — so the cross went back to the middle
  // on every step, and a turn about it landed somewhere else on the next cel.
  testWidgets('🚨every value walks to the next cel — the cross with the '
      'rest, and each axis\'s own scale', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    const held = TransformValues(
      sx: -1.5,
      sy: 0.75,
      rotationDegrees: 30,
      tx: 3,
      ty: -2,
      anchorX: 9,
      anchorY: -4,
    );
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues((_) => held);
    await tester.pump();
    expect(env.commands.transformValues, held, reason: '⛔전제');

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();

    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 따라왔다');
    expect(env.commands.transformValues, held);
  });

  testWidgets('⛔×2 on the cel walked to grows ITS drawing where it stands, '
      'not about the pivot of the cel left behind', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    // Frame ONE's picture is 28..62, so its centre is (45,45). Frame two's
    // single dab is at (120,120) — far enough that the two pivots send it
    // to places no tolerance could confuse.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 0,
        ty: 0,
        rotationDegrees: 0,
        sx: 2,
        sy: 2,
      ),
    );
    await tester.pump();

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      inkAt(env.coordinator, 120, 120),
      isNonZero,
      reason:
          '×2 는 이 셀 제 그림의 중심에 걸린다 — 그림은 그 자리에서 커진다',
    );
    expect(
      inkAt(env.coordinator, 195, 195),
      0,
      reason:
          '⛔떠나온 셀의 피벗(45,45)으로 ×2 하면 (120,120)이 (195,195)로 '
          '날아간다. 숫자는 같아 보이는데 전달된 것이 아니다',
    );
  });

  testWidgets('a box that walks to another cel frames THAT cel\'s picture — '
      'the box a fresh open there would show', (tester) async {
    // ⛔The ×2 pins above read where the ink LANDS, which the pivot decides.
    // The box's own size is what the user sees and grabs, and a walk that
    // kept the old one passed them all.
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
    await env.setTool(CanvasTool.move);

    // The oracle: the box a fresh open on frame two shows.
    env.commands.beginTransform();
    await tester.pump();
    final fresh = antsOnScreen(tester)!.transformChrome!.box;
    env.commands.cancelTransform();
    await tester.pump();

    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    expect(
      antsOnScreen(tester)!.transformChrome!.box,
      isNot(fresh),
      reason: '⛔전제: 두 셀의 그림 크기가 다르다',
    );

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();
    expect(antsOnScreen(tester)!.transformChrome!.box, fresh);
  });

  /// 🚨★★★**BOTH AT ONCE — 「오른쪽으로 옮기고 2배 키운 상태」.**
  ///
  /// 🗣️유저 2026-09-20: 「즉 프레임 1을 오른쪽으로 옮기고, 2배 키운상태에서
  /// 프레임2가면 **오른쪽으로 옮긴 값이 사라지고 2배만 키워진단건가?**」.
  ///
  /// ⚠️**NEITHER PIN ABOVE COULD ANSWER THAT.** One moves the box and never
  /// scales it; the other scales it and never moves it. Each was built to
  /// kill one mutant, and between them they left the ordinary case — a user
  /// doing both — unmeasured. 유저 found the hole by reading the answer.
  ///
  /// 🔬The arithmetic it pins: the affine is 「scale about the pivot, THEN
  /// translate」 — `q = R·S·(p − pivot) + pivot + t`. Frame two's dab sits
  /// at its own box centre, so ×2 leaves it there and +50 carries it to
  /// (170,120). ⛔Both wrong answers are named: 120 would mean the move was
  /// dropped, 245 would mean frame one's pivot came along (45 + 75×2 + 50).
  testWidgets('오른쪽으로 옮기고 2배 키운 채로 걸어가면 — 옮긴 값도 배율도 '
      '둘 다 이 셀에 걸린다', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);

    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 50,
        ty: 0,
        rotationDegrees: 0,
        sx: 2,
        sy: 2,
      ),
    );
    await tester.pump();

    env.coordinator.selectFrame(keys[1]);
    await env.setTool(CanvasTool.move);
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      inkAt(env.coordinator, 170, 120),
      isNonZero,
      reason:
          '유저: 옮긴 값은 사라지지 않는다 — 이 셀 제 그림이 제자리에서 2배가 '
          '되고, 그 다음 +50 만큼 오른쪽으로 간다',
    );
    expect(
      inkAt(env.coordinator, 120, 120),
      0,
      reason: '⛔120 에 남아 있으면 「2배만 되고 이동은 버려졌다」는 뜻이다',
    );
    expect(
      inkAt(env.coordinator, 245, 120),
      0,
      reason: '⛔245 면 떠나온 셀의 피벗이 따라온 것이다(45 + 75×2 + 50)',
    );
  });

  // TP4 (유저: 선택된 내부를 끌어야 변형툴이 움직이는데 … 변형툴 내부 사각형
  // 안이라면 언제든 작동하도록).
  /// 🚨★★★**F-116-b / F-164 — 여러 행·프레임 확정.**
  ///
  /// 🗣️유저 2026-09-17: 「몇 행에 걸쳐서 적용하던 **동시적용은 가능하게**.
  /// **적용시만 각 행에 따라 불가능하면 그냥 무시**하는방식」, and 2026-09-18:
  /// 「**여러프레임 확정가능**하게한다던가」. Rows and frames are one law —
  /// `pixelVerbCellKeys()` is that law, and it already skips what cannot
  /// take the edit.
  ///
  /// ⛔**AND THE SAME AFFINE, NOT THE SAME STAMP.** The float carries the
  /// pixels lifted from the cel it started on; stamping it onto another cel
  /// would paste the first cel's drawing there. Each cel lifts its OWN
  /// pixels through the same region and takes the same transform.
  testWidgets('a confirm over a frame RANGE moves every cel in it, each by '
      'its own pixels, as ONE undo', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      // The ladder the session would hand in. ⚠️A FUNCTION, because the
      // range changes under the panel and a list would be the state as it
      // was when the panel was built.
      transformTargetKeys: () => [keys[0], keys[1]],
    );

    // Each frame gets ink of its OWN, in its own place — and each keeps a
    // witness OUTSIDE the selection. 🚨That witness is the whole point: a
    // landing derives against a BASE, and only pixels the move does not
    // touch can say which cel's base it was. Frame two's own is (70,20),
    // where frame one has nothing; frame one's is the fixture's (60,60).
    //
    // ⚠️Frame two's inside ink is OFF the box centre (25..55 centres at
    // 40,40) — at the centre a scale moves nothing, and this pin exists to
    // see the scale.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(50, 50), dab(70, 20)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    // ⛔A PARTIAL region, not the implicit whole picture: a whole-picture
    // erase clears the base before the stamp lands, so every cel would
    // come out the same however wrong the base was.
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 25, top: 25, right: 55, bottom: 55),
      ),
    );
    await tester.pump();

    final entriesBefore = env.history.undoCount;
    // ⚠️The transform's own door rather than a pointer drag: a drag is in
    // LAYER coordinates and the region above is in CANVAS coordinates, so
    // a press written as a canvas point would only look like it landed
    // inside the outline. Stating the displacement says what is meant.
    env.commands.beginTransform();
    await tester.pump();
    // 🚨★★★**A MOVE AND A SCALE, TOGETHER** — 유저 2026-09-22, 실기:
    // 「이동+확대하고 둘다 동시적용 해봤는데 **한쪽 값의 확대가 사라졌어.
    // 이동은 남아있는데**」. ⛔A pin that sets one of them measures half the
    // law, and that is exactly why this one let the defect through.
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 5,
        rotationDegrees: 0,
        sx: 2,
        sy: 2,
      ),
    );
    await tester.pump();
    // 🗣️F-566: it lands on the cel it lifted and the one the ladder names
    // beside it — two blocks, so it waits behind the window.
    expect(
      await windowBehind(tester, () async => env.commands.applyTransform()),
      isNotNull,
    );
    await tester.pump();

    expect(
      env.history.undoCount,
      entriesBefore + 1,
      reason: '유저: 한 번의 확정은 한 번의 언두다',
    );

    // Frame ONE moved: its (30,30) doubles about (40,40) to (20,20), then
    // +10,+5.
    expect(inkAt(env.coordinator, 30, 25), isNonZero);
    // And frame TWO took the SAME transform on its OWN ink: (50,50)
    // doubles about (40,40) to (60,60), then +10,+5.
    env.coordinator.selectFrame(keys[1]);
    expect(
      inkAt(env.coordinator, 70, 65),
      isNonZero,
      reason: '같은 아핀이 이 셀의 제 그림에 적용됐다 — 배율까지',
    );
    expect(
      inkAt(env.coordinator, 60, 55),
      0,
      reason:
          '⛔60,55 는 **이동만** 전달됐을 때 가는 자리다. 유저가 실기에서 '
          '찾은 그 결함이고, 여기가 그것을 잡는 곳이다',
    );
    expect(
      inkAt(env.coordinator, 50, 50),
      0,
      reason: '그리고 원래 자리는 비었다 — 복사가 아니라 이동이다',
    );
    // 🚨★★★THE BASE WAS THIS CEL'S. Both witnesses sit outside the
    // selection, so the move must not have touched either: frame two keeps
    // its own, and frame one's never arrives. ⛔A landing derived against
    // the standing cel passes every check above and fails exactly these
    // two — measured 2026-09-18, which is why they exist.
    expect(
      inkAt(env.coordinator, 70, 20),
      isNonZero,
      reason: '선택 밖은 그대로다 — 이 셀 자신의 그림 위에 착지했다',
    );
    expect(
      inkAt(env.coordinator, 60, 60),
      0,
      reason: '⛔프레임1의 선택 밖 그림이 여기 올 리 없다',
    );

    env.history.undo();
    await tester.pump();
    expect(
      inkAt(env.coordinator, 50, 50),
      isNonZero,
      reason: '⛔ONE undo takes BOTH cels back, or it was two entries',
    );
  });

  /// 🗣️F-615 (유저 2026-11-19): 「항상 하듯이 ui안멈추게 뒤에서 돌게?하고
  /// 대상 프레임 수에 맞춰서 몇퍼센트인지 표시. 말한것들은 다른 진행창뜨는거에
  /// 다 통일적용」. A confirm over a range works every cel past the one it
  /// lifted out ahead of its step, behind its window, a cel at a time — and
  /// the step lands what was worked out.
  group('🗣️F-615: a confirm over a range works the range out ahead', () {
    /// Frames two and three drawn at (45,45) beside the fixture's frame one
    /// — three at ([thirdAt], [thirdAt]) —, a box opened over frame one —
    /// over [selecting], or with nothing selected — and moved by (10,5), and
    /// [history] the panel lands in.
    Future<
      ({
        BrushFrameEditingCoordinator coordinator,
        List<BrushFrameKey> keys,
        CanvasSelectionCommands commands,
        Future<void> Function(CanvasTool tool) setTool,
      })
    >
    moved(
      WidgetTester tester,
      HistoryManager history, {
      CanvasSelectionRegion? selecting,
      double thirdAt = 45,
    }) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => keys,
        withHistory: history,
      );
      for (final (key, at) in [(keys[1], 45.0), (keys[2], thirdAt)]) {
        env.coordinator.selectFrame(key);
        env.coordinator.commitSourceStroke(sourceDabs: [dab(at, at)]);
      }
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      if (selecting != null) {
        env.commands.setRegion(selecting);
        await tester.pump();
      }
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      return (
        coordinator: env.coordinator,
        keys: keys,
        commands: env.commands,
        setTool: env.setTool,
      );
    }

    /// 🗣️F-615 (관제 2026-11-19, 절대명령 1): every other path that lands
    /// the session takes 확정's door, and does what it is for once the
    /// window is down — so what it writes stands behind no window (F-566).
    final selection = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 20, top: 20, right: 70, bottom: 70),
    );

    testWidgets('a cel of the range the selection takes nothing of lands '
        'nothing — the step holds no landing for it', (tester) async {
      final history = StepsKept();
      final env = await moved(
        tester,
        history,
        selecting: selection,
        thirdAt: 90,
      );

      expect(
        await windowBehind(tester, () async => env.commands.applyTransform()),
        isNotNull,
      );
      await tester.pump();

      expect(history.derivesAtTheStep, [1, 1], reason: 'frames one and two');
      env.coordinator.selectFrame(env.keys[1]);
      expect(inkAt(env.coordinator, 55, 50), isNonZero, reason: 'it moved');
      env.coordinator.selectFrame(env.keys[2]);
      expect(inkAt(env.coordinator, 90, 90), isNonZero, reason: 'it did not');
    });

    testWidgets('a deselect lands the range behind the window first, and '
        'deselects as an entry no window stood over', (tester) async {
      final history = StepsKept();
      final env = await moved(tester, history, selecting: selection);

      final told = watchTheBar(tester);
      expect(
        await windowBehind(tester, () async => env.commands.deselect()),
        isNotNull,
      );
      expectOneBar(told, [1 / 3, 2 / 3, 1]);
      expect(history.derivesAtTheStep, [1, 1, 1]);
      expect(env.commands.region, isNull, reason: 'it deselected');
      expect(
        history.stepBehind(undo: true),
        isNull,
        reason: 'the deselect is undone at once — no window stood over it',
      );
      env.coordinator.selectFrame(env.keys[2]);
      expect(inkAt(env.coordinator, 55, 50), isNonZero, reason: 'it moved');
    });

    testWidgets('an inverse lands the range behind the window first, and '
        'inverts what the landing left', (tester) async {
      final history = StepsKept();
      final env = await moved(tester, history, selecting: selection);
      final pasteboard = env.coordinator.sessionStore.canvasSize.pasteboardAt(
        PasteboardReach.whole,
      );

      final told = watchTheBar(tester);
      expect(
        await windowBehind(
          tester,
          () async => env.commands.invertSelection(
            pasteboard: pasteboard,
            reach: InvertReach.pasteboard,
          ),
        ),
        isNotNull,
      );
      expectOneBar(told, [1 / 3, 2 / 3, 1]);
      expect(history.derivesAtTheStep, [1, 1, 1]);
      final inverse = env.commands.region!;
      expect(
        inverse.containsPoint(CanvasPoint(x: 25, y: 22)),
        isTrue,
        reason: 'the inverse of the outline the box moved away from there',
      );
      expect(inverse.containsPoint(CanvasPoint(x: 60, y: 60)), isFalse);
      expect(
        history.stepBehind(undo: true),
        isNull,
        reason: 'the inverse is undone at once — no window stood over it',
      );
    });

    testWidgets('a switch to another selecting tool lands the range behind '
        'the window', (tester) async {
      final history = StepsKept();
      final env = await moved(tester, history);

      final told = watchTheBar(tester);
      expect(
        await windowBehind(tester, () async {
          await env.setTool(CanvasTool.select);
        }),
        isNotNull,
      );
      expectOneBar(told, [1 / 3, 2 / 3, 1]);
      expect(history.derivesAtTheStep, [1, 1, 1]);
      env.coordinator.selectFrame(env.keys[2]);
      expect(inkAt(env.coordinator, 55, 50), isNonZero, reason: 'it moved');
    });

    /// One cel's box moved and left open, its landing kept count of.
    Future<
      ({CanvasSelectionCommands commands, StepsKept history})
    >
    movedOnOneCel(WidgetTester tester) async {
      final history = StepsKept();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        withHistory: history,
      );
      env.commands.setRegion(selection);
      await tester.pump();
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(tx: 10, ty: 5),
      );
      await tester.pump();
      addTearDown(StepUnderWay.instance.settle);
      return (commands: env.commands, history: history);
    }

    // 🗣️a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 (유저
    // 2026-12-09: 「상자는 착지가 다 될 때까지 그대로, 그다음 한 번에 닫힘」).
    testWidgets('over one cel the door stands behind no window: the box '
        'stays till its landing is worked out, the step makes none of it, '
        'and the deselect follows', (tester) async {
      final env = await movedOnOneCel(tester);

      env.commands.deselect();

      expect(
        env.commands.region,
        isNotNull,
        reason: 'the box as it was, its landing worked out meanwhile',
      );
      expect(StepUnderWay.instance.isUnderWay, isTrue);
      expect(
        await settleAsync(tester, () {
          expect(find.byType(AppProgressDialog), findsNothing);
          return env.commands.region == null;
        }),
        isTrue,
        reason: 'landed, then deselected',
      );
      expect(env.history.derivesAtTheStep, [1], reason: 'worked out ahead');
      expect(env.history.derivesAfterIt, [1], reason: 'the step made none');
    });

    testWidgets('over one cel a key as its landing is worked out takes the '
        'step first, where it stands', (tester) async {
      final env = await movedOnOneCel(tester);

      env.commands.deselect();
      expect(StepUnderWay.instance.isUnderWay, isTrue);
      await simulateKeyDownEvent(LogicalKeyboardKey.shiftLeft);

      expect(StepUnderWay.instance.isUnderWay, isFalse);
      expect(env.history.derivesAfterIt, hasLength(1), reason: 'it landed');
      await tester.pump();
      expect(env.commands.region, isNull, reason: 'and the deselect came');
      await simulateKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    });

    testWidgets('a session that holds no change lands on nothing — a '
        'deselect over the range stands behind no window', (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => keys,
      );
      for (final key in keys.skip(1)) {
        env.coordinator.selectFrame(key);
        env.coordinator.commitSourceStroke(sourceDabs: [dab(45, 45)]);
      }
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      env.commands.setRegion(selection);
      await tester.pump();
      env.commands.beginTransform();
      await tester.pump();
      expect(env.commands.movePending, isTrue, reason: '⛔premise: lifted');

      expect(
        await windowBehind(tester, () async => env.commands.deselect()),
        isNull,
      );
      expect(env.commands.region, isNull);
    });

    // 🗣️card an-edit-of-a-full-cel-takes-a-long-turn-on-the-ui-thread
    // (2026-12-05): the lifted cel's own landing is worked out ahead too —
    // ↩️it was made in the step, waiting for the GPU on the UI's thread.
    testWidgets('it tells the share of the cels it lands on a cel at a time, '
        'the lifted one\'s too, and its step makes none of what was made '
        'ahead', (tester) async {
      final history = StepsKept();
      final env = await moved(tester, history);

      final told = watchTheBar(tester);
      expect(
        await windowBehind(tester, () async => env.commands.applyTransform()),
        isNotNull,
      );
      // Frame one is the lift's own, then frames two and three: a third
      // each.
      expectOneBar(told, [1 / 3, 2 / 3, 1]);
      expect(
        history.derivesAtTheStep,
        [1, 1, 1],
        reason: 'the step came to every cel made — the lifted one\'s too',
      );
      expect(history.derivesAfterIt, [1, 1, 1], reason: 'and made no more');
      env.coordinator.selectFrame(env.keys[2]);
      expect(inkAt(env.coordinator, 55, 50), isNonZero, reason: 'it moved');
      expect(inkAt(env.coordinator, 45, 45), 0, reason: 'and left nothing');
    });

    testWidgets('a cel drawn on after it was worked out is worked again '
        'over what it holds — its new ink moves with the rest', (tester) async {
      final history = StepsKept();
      final env = await moved(tester, history);
      final drawnOn = env.keys[1];
      var drawn = false;

      watchTheBar(
        tester,
        onShare: (share) {
          // Frame two's share told: it is worked out and made, and the step
          // has not come. ⚠️Straight into the cel, not by standing on it —
          // a walk would carry the session off.
          if (drawn || share < 0.5) {
            return;
          }
          drawn = true;
          env.coordinator.restoreSurfaceSnapshot(
            drawnOn,
            env.coordinator.deriveSurfaceWith([dab(30, 30)], key: drawnOn)!,
          );
        },
      );
      await windowBehind(tester, () async => env.commands.applyTransform());

      expect(drawn, isTrue, reason: '⛔premise: drawn on behind the window');
      expect(
        history.derivesAtTheStep,
        [1, 0, 1],
        reason:
            'frame two was worked again in the step, frames one and three '
            'not',
      );
      env.coordinator.selectFrame(drawnOn);
      expect(
        inkAt(env.coordinator, 40, 35),
        isNonZero,
        reason: 'the ink drawn on it moved with the rest of its picture',
      );
      expect(
        inkAt(env.coordinator, 30, 30),
        0,
        reason: '⛔left behind is a landing worked out over the old picture',
      );
    });

    testWidgets('the bar closes full when the range ends on a cel already '
        'landing', (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        // The standing cel named again last: it tells no share of its own.
        transformTargetKeys: () => [keys[0], keys[1], keys[0]],
      );
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(sourceDabs: [dab(45, 45)]);
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();

      final told = watchTheBar(tester);
      await windowBehind(tester, () async => env.commands.applyTransform());
      // Two cels: the standing one, then frame two.
      expectOneBar(told, [1 / 2, 1]);
    });

    // A cel that lands nothing has no making to wait on, so nothing else
    // gives the screen its turn after it.
    testWidgets('🚨the screen has its turn between two cels it works out — '
        'cels that land nothing too', (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        // Frames two and three were never drawn on.
        transformTargetKeys: () => keys,
      );
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();

      final events = <String>[];
      watchTheBar(
        tester,
        onShare: (share) {
          if (share <= 0) {
            return;
          }
          events.add('cel');
          Timer.run(() => events.add('turn'));
        },
      );
      await windowBehind(tester, () async => env.commands.applyTransform());

      final cels = [
        for (final (index, event) in events.indexed)
          if (event == 'cel') index,
      ];
      expect(
        cels,
        hasLength(3),
        reason: '⛔premise: three cels told — the standing one, then two',
      );
      for (var at = 1; at < cels.length; at += 1) {
        expect(
          events.sublist(cels[at - 1], cels[at]),
          contains('turn'),
          reason: '$events',
        );
      }
    });

    // Linked rows are windows onto one bank, so a range can name one cel
    // under two row keys — and the two rows may be placed differently. The
    // cel lands once, through the first row that lands it.
    testWidgets('a cel two rows name lands once, through the first of them',
        (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final linked = BrushFrameKey(
        projectId: BrushCanvasFixture.projectId,
        trackId: BrushCanvasFixture.trackId,
        cutId: BrushCanvasFixture.cutId,
        layerId: const LayerId('linked-row'),
        pictureId: PictureId.first(keys[1].pictureId.cel),
      );
      // The linked row shows the cel twice its size: a move of (10,5) on
      // the canvas is (5,2.5) in the cel through it.
      final doubled = (
        pose: TransformPose(
          center: CanvasPoint(x: 0, y: 0),
          scaleX: 2,
          scaleY: 2,
        ),
        anchorPoint: CanvasPoint(x: 0, y: 0),
      );
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => [keys[0], keys[1], linked],
        cellPlacementOf: (key) => key == linked ? doubled : null,
      );
      env.coordinator.frameStore.setLinkResolver(
        (key) => key == linked ? keys[1] : key,
      );
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(sourceDabs: [dab(45, 45)]);
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());

      env.coordinator.selectFrame(keys[1]);
      expect(
        inkAt(env.coordinator, 55, 50),
        isNonZero,
        reason: 'moved (10,5) — through its own, unplaced row',
      );
      expect(
        inkAt(env.coordinator, 50, 47),
        0,
        reason: '⛔(5,2.5) is the linked row landing it over the first',
      );
    });
  });

  /// 🚨★★★**H41 — WITH NOTHING SELECTED, EVERY CEL MOVES ITS WHOLE PICTURE.**
  ///
  /// 🗣️유저 2026-09-24, 실기: 「현재 프레임의 그림을 기준으로 선택해서 다른
  /// 프레임도 변형하는느낌? 선택도구 사용했으면 어떤프레임이든 선택도구
  /// 안쪽만, 아니면 각자 그림 전체적용이 안지켜지고있는거같아. 다른 프레임
  /// 그림의 잘려서 변형안먹힌 부분이 있었어」. With nothing selected the box
  /// frames the STANDING cel's ink, and the other cels were cut through that
  /// same box: frame two's drawing outside frame one's picture stayed put.
  /// (The selected half of the law is the case above: its witness outside
  /// the outline stays where it was.)
  testWidgets('🚨with NOTHING selected every cel in the range moves its whole '
      'picture — not what the standing cel\'s box happens to cover', (
    tester,
  ) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      transformTargetKeys: () => [keys[0], keys[1]],
    );
    // Frame two: ink where frame one has ink too, and ink FAR outside frame
    // one's picture (the fixture draws 30..60).
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(
      sourceDabs: [dab(45, 45), dab(120, 120)],
    );
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    expect(env.commands.region, isNull, reason: '⛔전제: 아무것도 선택 안 함');

    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 5,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    env.coordinator.selectFrame(keys[1]);
    expect(
      inkAt(env.coordinator, 130, 125),
      isNonZero,
      reason: '「각자 그림 전체적용」 — frame two\'s ink outside frame one\'s '
          'picture moved with the rest of it',
    );
    expect(
      inkAt(env.coordinator, 120, 120),
      0,
      reason: '⛔left behind here is the defect: cut by frame one\'s box',
    );
    expect(
      inkAt(env.coordinator, 55, 50),
      isNonZero,
      reason: 'and its ink inside that box moved too',
    );
  });

  // A scale of zero on an axis — the frame a flip passes through
  // (F-256-Q1) — is the row shown as nothing: the box moved nothing of that
  // cel, so its confirm leaves the cel as it is (「불가능하면 그냥 무시」).
  // ↩️Only a cel read through the user's selection was turned away; one
  // taken whole was moved as if its row lay unplaced.
  testWidgets('🚨a cel its row shows as NOTHING is left as it is by a range '
      'confirm — with nothing selected too', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final collapsed = (
      pose: TransformPose(center: CanvasPoint(x: 0, y: 0), scaleX: 0),
      anchorPoint: CanvasPoint(x: 0, y: 0),
    );
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      transformTargetKeys: () => [keys[0], keys[1]],
      cellPlacementOf: (key) => key == keys[1] ? collapsed : null,
    );
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(
      sourceDabs: [dab(45, 45), dab(120, 120)],
    );
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    expect(env.commands.region, isNull, reason: '⛔전제: 아무것도 선택 안 함');

    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 5,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      inkAt(env.coordinator, 55, 50),
      isNonZero,
      reason: 'LIVENESS — the standing cel moved',
    );
    env.coordinator.selectFrame(keys[1]);
    expect(inkAt(env.coordinator, 120, 120), isNonZero, reason: 'as it was');
    expect(
      inkAt(env.coordinator, 130, 125),
      0,
      reason: '⛔moved here it was moved as if its row lay unplaced',
    );
  });

  /// 🚨★★★**A WARP OVER A RANGE BENDS EVERY CEL IN IT**
  /// (`a-warp-over-a-frame-range-lands-on-one-cel`, measured 2026-10-06).
  ///
  /// The two cases above are the 일반 transform's. Under 퍼스 and 메쉬 the
  /// box's AFFINE is the identity while its corners or its grid carry the
  /// warp — and the affine was all the confirm handed the range's other
  /// cels, so a warp bent the cel you stood on and left the rest untouched.
  /// What comes down now is the box's mapping of the canvas (`StampCarry`),
  /// the one the float itself went through.
  for (final mode in const [TransformMode.perspective, TransformMode.mesh]) {
    testWidgets('🚨a WARP confirmed over a frame range bends every cel in '
        'it — the same warp, each on its own pixels, as ONE undo ($mode)', (
      tester,
    ) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        transformMode: mode,
        transformTargetKeys: () => [keys[0], keys[1]],
      );
      // The SAME ink inside the outline on both frames — the fixture's, at
      // (30,30) · (45,45) · (60,60) — and a witness of its own outside it on
      // each: only pixels the warp does not touch can say whose cel a
      // landing was derived against.
      env.coordinator.commitSourceStroke(sourceDabs: [dab(100, 100)]);
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(
        sourceDabs: [dab(30, 30), dab(45, 45), dab(60, 60), dab(90, 20)],
      );
      env.coordinator.selectFrame(keys.first);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      final before = env.coordinator.currentSurfaceOf(keys.first);
      final entriesBefore = env.history.undoCount;

      // A quad corner, or an interior grid point (pitch 17 from (20,20)).
      final grab = mode == TransformMode.perspective
          ? const Offset(20, 20)
          : const Offset(37, 37);
      await dragOnLayer(tester, grab, grab + const Offset(-8, 6));
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      expect(env.history.undoCount, entriesBefore + 1, reason: 'one confirm');
      final one = env.coordinator.currentSurfaceOf(keys.first);
      final two = env.coordinator.currentSurfaceOf(keys[1]);
      var changed = 0;
      for (var y = 5; y < 85; y += 1) {
        for (var x = 5; x < 85; x += 1) {
          final onOne = surfaceRgbaInPlace(one, x, y);
          if (onOne != surfaceRgbaInPlace(before, x, y)) {
            changed += 1;
          }
          if (onOne != surfaceRgbaInPlace(two, x, y)) {
            fail('the other cel was not bent as the standing one was — at '
                '($x, $y): ${surfaceRgbaInPlace(two, x, y)}, not $onOne');
          }
        }
      }
      expect(changed, greaterThan(0), reason: '⛔premise: the warp bent it');
      expect(surfaceRgbaInPlace(one, 100, 100), isNonZero);
      expect(
        surfaceRgbaInPlace(two, 90, 20),
        isNonZero,
        reason: 'outside the outline the other cel kept its own ink — it '
            'was landed on itself',
      );
      expect(surfaceRgbaInPlace(two, 100, 100), 0);
      expect(surfaceRgbaInPlace(one, 90, 20), 0);

      env.history.undo();
      await tester.pump();
      expect(
        surfaceRgbaInPlace(env.coordinator.currentSurfaceOf(keys[1]), 30, 30),
        isNonZero,
        reason: '⛔ONE undo takes BOTH cels back',
      );
    });
  }

  testWidgets('🚨with NOTHING selected a quad carries every cel\'s whole '
      'picture by the same perspective — past the box it stood on too', (
    tester,
  ) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      transformMode: TransformMode.perspective,
      transformTargetKeys: () => [keys[0], keys[1]],
    );
    // Frame two: ink inside frame one's picture (the fixture draws 28..62)
    // and ink well past its bottom-right corner.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(sourceDabs: [dab(45, 45), dab(90, 90)]);
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    expect(env.commands.region, isNull, reason: '⛔전제: 아무것도 선택 안 함');
    env.commands.beginTransform();
    await tester.pump();

    // The box frames frame one's ink; its bottom-right corner, pulled out.
    await dragOnLayer(tester, const Offset(62, 62), const Offset(74, 72));
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    // Where the SAME homography sends frame two's far ink — the corners as
    // the confirm recorded them.
    final offsets = env.commands
        .recallFor(TransformMode.perspective)!
        .cornerOffsets;
    final base = [
      CanvasPoint(x: 28, y: 28),
      CanvasPoint(x: 62, y: 28),
      CanvasPoint(x: 62, y: 62),
      CanvasPoint(x: 28, y: 62),
    ];
    final h = solveHomography(base, [
      for (var i = 0; i < 4; i += 1)
        CanvasPoint(x: base[i].x + offsets[i].x, y: base[i].y + offsets[i].y),
    ])!;
    final sent = applyHomography(h, CanvasPoint(x: 90, y: 90));
    expect(
      sent.distanceTo(CanvasPoint(x: 90, y: 90)),
      greaterThan(8),
      reason: '⛔premise: the perspective moves that place',
    );

    env.coordinator.selectFrame(keys[1]);
    expect(
      inkAt(env.coordinator, sent.x.round(), sent.y.round()),
      isNonZero,
      reason: '「각자 그림 전체적용」 — frame two\'s ink past frame one\'s '
          'picture went where the quad sends that place',
    );
    expect(
      inkAt(env.coordinator, 90, 90),
      0,
      reason: '⛔left behind here is the defect',
    );
  });

  testWidgets('🚨with NOTHING selected a mesh carries the part of another '
      'cel\'s picture past the box ON, the way its edge was going', (
    tester,
  ) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      transformMode: TransformMode.mesh,
      transformTargetKeys: () => [keys[0], keys[1]],
    );
    // Frame two: ink just past the corner that will be pulled, and ink past
    // the opposite corner, which nothing moves.
    env.coordinator.selectFrame(keys[1]);
    env.coordinator.commitSourceStroke(
      sourceDabs: [dab(45, 45), dab(68, 68), dab(14, 14)],
    );
    env.coordinator.selectFrame(keys.first);
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    // The grid's bottom-right node, pulled out by (12, 10).
    await dragOnLayer(tester, const Offset(62, 62), const Offset(74, 72));
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    env.coordinator.selectFrame(keys[1]);
    bool inkWithin(int left, int top, int right, int bottom) {
      for (var y = top; y < bottom; y += 1) {
        for (var x = left; x < right; x += 1) {
          if (inkAt(env.coordinator, x, y) != 0) {
            return true;
          }
        }
      }
      return false;
    }

    expect(
      inkWithin(64, 64, 73, 73),
      isFalse,
      reason: '⛔left where it was is a tear along the box\'s edge',
    );
    expect(
      inkWithin(80, 78, 112, 106),
      isTrue,
      reason: 'past the pulled corner the ink went FURTHER than the corner '
          'did — the edge cell\'s step, carried on',
    );
    expect(
      inkWithin(12, 12, 17, 17),
      isTrue,
      reason: 'and past the corner nothing moved, nothing moved',
    );
  });

  /// ⛔**A LADDER THAT NAMES THE STANDING CEL COSTS THE SAME.** The range a
  /// user selects normally DOES include the cel they are standing on, so
  /// the confirm must not land that one twice.
  ///
  /// 🧪The picture cannot report this — measured 2026-09-18, a duplicate
  /// landing draws the identical result, because the second erase clears
  /// the second stamp's ground and the stamp puts the same pixels back.
  /// What doubles is history: a second resample and a second pre-landing
  /// surface held for that cel. So the axis is BYTES, with the same
  /// confirm run twice and only the ladder differing.
  testWidgets('⛔the standing cel lands ONCE even when the ladder names it '
      'too — same bytes either way', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();

    Future<int> bytesAfterConfirm(List<BrushFrameKey> ladder) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => ladder,
        // The standing cel's ink is 14 canvas px across, so the box only
        // has room to be grabbed once it is 70 screen px — see [moveAtZoom].
        viewport: seedFromRender(tester, CanvasViewport(zoom: 5)),
      );
      env.coordinator.selectFrame(keys[1]);
      env.coordinator.commitSourceStroke(
        sourceDabs: [dab(40, 40), dab(50, 50)],
      );
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      await moveAtZoom(
        tester,
        zoom: 5,
        grabCanvas: const Offset(41.5, 41.5),
        byCanvas: const Offset(10, 5),
      );
      env.commands.confirmPendingMove();
      await tester.pump();
      return env.history.retainedBytes;
    }

    final without = await bytesAfterConfirm([keys[1]]);
    final with_ = await bytesAfterConfirm([keys[0], keys[1]]);

    expect(
      without,
      isNonZero,
      reason: '⛔a pin that compares two zeros measures nothing',
    );
    expect(
      with_,
      without,
      reason: '유저의 범위는 서 있는 셀을 포함한다 — 그 셀은 한 번만 착지한다',
    );
  });

  testWidgets('⛔a cel that cannot take it is skipped, and the rest still '
      'land — 유저: 「불가능하면 그냥 무시」', (tester) async {
    // The ladder is allowed to name a cel with nothing in it; the walk that
    // builds it already refuses those, and this is the belt: a target that
    // yields no lift must not take the whole confirm down with it.
    final keys = BrushCanvasFixture.createFrameKeys();
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      // keys[2] is EMPTY — no stroke was ever committed there.
      transformTargetKeys: () => [keys[0], keys[2]],
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );

    final entriesBefore = env.history.undoCount;
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    env.commands.confirmPendingMove();
    await tester.pump();

    expect(env.history.undoCount, entriesBefore + 1);
    expect(
      inkAt(env.coordinator, 40, 35),
      isNonZero,
      reason: 'the cel that COULD take it still did',
    );
  });

  testWidgets('⛔with no range the ladder is the standing cel, so nothing '
      'about a single confirm changed', (tester) async {
    // 🎯THE REASON THERE IS NO 「여러 개일 때만」 BRANCH. `pixelVerbCellKeys`
    // answers `[the cel you stand on]` when no range is live, so the
    // multi-cel path IS the single-cel path. A branch here would be the
    // second rule this round exists to avoid.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    final entriesBefore = env.history.undoCount;
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    env.commands.confirmPendingMove();
    await tester.pump();

    expect(env.history.undoCount, entriesBefore + 1);
    expect(inkAt(env.coordinator, 40, 35), isNonZero);
    expect(inkAt(env.coordinator, 28, 28), 0);
  });

  testWidgets('the move tool grabs anywhere inside the BOX it draws, not '
      'only inside the outline', (tester) async {
    // A lasso triangle: its bounding box has corners the outline does not
    // fill, and those corners are what the user was pressing on.
    final env = await pumpSelectionPanel(
      tester,
      shapeKind: CanvasShapeKind.lasso,
    );
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + const Offset(20, 20));
    await tester.pump();
    for (final point in const [Offset(120, 20), Offset(120, 120)]) {
      await gesture.moveTo(origin + point);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    final region = env.commands.region!;
    // The press point: inside the box, OUTSIDE the triangle (the half the
    // hypotenuse cuts off) — and clear of every handle, which would
    // otherwise open a SCALE instead.
    final inBoxOutsideOutline = CanvasPoint(x: 40, y: 90);
    expect(
      region.containsPoint(inBoxOutsideOutline),
      isFalse,
      reason: 'precondition: this point is not in the lasso',
    );
    expect(
      region.selectedBounds.left <= inBoxOutsideOutline.x &&
          inBoxOutsideOutline.x <= region.selectedBounds.right &&
          region.selectedBounds.top <= inBoxOutsideOutline.y &&
          inBoxOutsideOutline.y <= region.selectedBounds.bottom,
      isTrue,
      reason: 'precondition: but it IS inside the drawn box',
    );

    await env.setTool(CanvasTool.move);
    expect(region.selectedBounds.left, 20, reason: 'precondition');

    await dragOnLayer(tester, const Offset(40, 90), const Offset(70, 90));

    expect(
      env.commands.movePending,
      isTrue,
      reason: 'the press inside the box started a move',
    );
    // ⚠️CONFIRM FIRST. A move is the affine's tx/ty now, so the committed
    // region stands still until Enter — exactly as a scale or a rotation
    // always has. What the drag moved is on screen and in X/Y; what lands
    // is what this reads.
    env.commands.confirmPendingMove();
    await tester.pump();
    // …and what moved is the LASSO's own outline, +30 across: the box
    // widened the door, it did not become the thing carried through it.
    expect(env.commands.region!.selectedBounds.left, 50);
    expect(env.commands.region!.selectedBounds.right, 150);
  });

  // TP5 (유저: 변형툴쓸때 확정하면 그림이 미세하게 바뀌거든? 살짝 움직이거나?).
  //
  // The confirm lands the stamp at `(centre - size/2).round()`, so a
  // fractional centre snapped AT COMMIT TIME and the artwork stepped by up
  // to half a canvas pixel the moment you pressed confirm. Zoom made it
  // visible: at 400% half a canvas pixel is two screen pixels.
  //
  // 유저 확정 A — round the MOVE itself, so the drag can only ever ask for
  // a whole-pixel translation and the preview is already standing where
  // the commit will write ("바이트단위로 동일해야하니까").
  testWidgets('a move asks for whole canvas pixels, so the confirm moves '
      'nothing', (tester) async {
    // Zoom 3: one screen pixel is a third of a canvas pixel, so a drag of
    // 10 screen px is 3.33… canvas px — fractional by construction.
    // ONE small dab at (40,40) — a 4px square, so "did it land a pixel
    // off" is a question the raster can answer.
    final env = await pumpSelectionPanel(
      tester,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
      sourceDabs: [dab(40, 40)],
    );
    // Select it, then move: a selection makes the region's own bounds the
    // thing to measure. Screen ÷ 3 = canvas, so this marquee is canvas
    // 30..60 and the dab sits inside it.
    await dragOnLayer(tester, const Offset(90, 90), const Offset(180, 180));
    await env.setTool(CanvasTool.move);
    expect(env.commands.region!.selectedBounds.left, 30, reason: 'start');

    // 10 screen px = 3.33… canvas px: fractional by construction.
    // ⚠️(112.5,112.5) rather than the box's screen centre (135,135), which
    // is where the anchor cross sits (R5) — this pin is about the MOVE.
    await dragOnLayer(
      tester,
      const Offset(112.5, 112.5),
      const Offset(122.5, 112.5),
    );

    // 🚨★★★**READ IT OFF X/Y — THAT IS WHERE A MOVE LIVES** (유저
    // 2026-09-22: 「이동값이 X,Y잖아. tvp도 그렇고」). ↩️This used to read the
    // committed region, because the drag walked it over on release; the
    // affine holds the move now and the region stands still until Enter,
    // like every other transform value.
    final moved = env.commands.transformValues!.tx;
    expect(
      moved,
      moved.roundToDouble(),
      reason:
          '유저: 「캔버스쪽 직접 손으로 끌어서 이동하는거는 소수점은 '
          '이동안되게. 즉 스냅. 15다음이 15.2 이런식말고 16되도록」',
    );
    expect(moved, isNot(0), reason: 'precondition: it did move');

    // And the CEL lands on exactly that: the commit rounds
    // `(centre - size/2)`, so a fractional ask would arrive a pixel away
    // from where the float had been showing it all through the drag.
    env.commands.confirmPendingMove();
    await tester.pump();
    await settle(tester);
    final shift = moved.round();
    expect(
      inkAt(env.coordinator, 40 + shift, 40),
      isNonZero,
      reason: 'the ink is exactly where the preview promised',
    );
    expect(
      inkAt(env.coordinator, 40 + shift + 3, 40),
      0,
      reason: 'and not one pixel past it',
    );
  });

  // F-222 ①: the snap belongs to the ENTRANCE — a hand on the canvas — so it
  // cannot depend on whether the box was already open. The first drag
  // opens the box (the move path); the second lands on the OPEN box, a
  // different path that did not round.
  testWidgets('a SECOND drag inside the box the first one opened asks for '
      'whole canvas pixels too', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
      sourceDabs: [dab(40, 40)],
    );
    await dragOnLayer(tester, const Offset(90, 90), const Offset(180, 180));
    await env.setTool(CanvasTool.move);
    // 10 screen px = 3.33… canvas px each time: fractional by construction.
    await dragOnLayer(
      tester,
      const Offset(112.5, 112.5),
      const Offset(122.5, 112.5),
    );
    expect(
      env.commands.transformValues!.tx,
      3,
      reason: 'precondition: the drag that opened the box snapped',
    );

    await dragOnLayer(
      tester,
      const Offset(122.5, 112.5),
      const Offset(132.5, 112.5),
    );

    final moved = env.commands.transformValues!.tx;
    expect(
      moved,
      6,
      reason:
          '유저: 「캔버스쪽 직접 손으로 끌어서 이동하는거는 소수점은 '
          '이동안되게. 즉 스냅. 15다음이 15.2 이런식말고 16되도록」 — '
          'the open box took 3.33… as it came',
    );
  });

  testWidgets('R26 #13: the MOVE tool with NO selection drags the WHOLE '
      'picture — implicit whole-canvas session, ONE confirmed entry, and '
      'the end returns to no selection', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    expect(env.commands.hasSelection, isFalse);

    final entriesBefore = env.history.undoCount;
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.movePending, isTrue);
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'pending: nothing is written yet, so the cel is untouched '
          '(2026-09-17 — the hole lives in what the panel DRAWS)',
    );

    env.commands.confirmPendingMove();
    await tester.pump();
    expect(env.history.undoCount, entriesBefore + 1);
    expect(inkAt(env.coordinator, 40, 35), isNonZero, reason: '+10,+5 landed');
    expect(
      env.commands.hasSelection,
      isFalse,
      reason: 'the implicit shape ends with the session — no stray ants',
    );

    env.history.undo();
    await tester.pump();
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'one undo restores the pre-lift picture',
    );
  });

  testWidgets('the whole picture means the PASTEBOARD too — no-selection '
      'move carries off-canvas ink with the rest', (tester) async {
    // User report (08-04): "when the drawing runs out into the pasteboard
    // and I transform with nothing selected, only the part inside the
    // canvas becomes the target". The implicit whole-picture shape was
    // reading the cel's true ink bounds and then clamping them to the
    // canvas rect, so off-canvas ink stood still while the picture moved
    // out from under it.
    //
    // The oracle is the RASTER at the off-canvas coordinate, not the
    // region bounds: a fix that lifts the right rect and then clips at
    // the commit would pass a bounds assertion and still be the bug.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      sourceDabs: [dab(-20, -20), dab(30, 30), dab(45, 45), dab(60, 60)],
    );
    expect(
      inkAt(env.coordinator, -20, -20),
      isNonZero,
      reason: 'the fixture really does hold pasteboard ink',
    );

    await moveBoxBy(tester, const Offset(10, 5));
    env.commands.confirmPendingMove();
    await tester.pump();

    expect(inkAt(env.coordinator, 40, 35), isNonZero, reason: '+10,+5 landed');
    expect(
      inkAt(env.coordinator, -10, -15),
      isNonZero,
      reason: 'the pasteboard dab moved by the same +10,+5',
    );
    expect(
      inkAt(env.coordinator, -20, -20),
      0,
      reason: 'and it LEFT its old place — not copied, moved',
    );
  });

  testWidgets('a cel whose only ink is on the pasteboard still has a whole '
      'picture to move', (tester) async {
    // The degenerate branch: with the canvas clamp, pasteboard-only ink
    // collapsed to an empty rect and fell back to the whole canvas —
    // which holds nothing — so the drag lifted emptiness and the drawing
    // could not be moved at all.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      sourceDabs: [dab(-200, -200), dab(-180, -180)],
    );
    expect(inkAt(env.coordinator, -200, -200), isNonZero);

    // ⚠️Stated rather than dragged. ↩️This pressed at (45,45) and relied on
    // 「a press anywhere on the pasteboard grabs the whole picture」, which
    // 유저 superseded on 2026-09-22: 「사각형 밖 조작은 회전으로 통하도록」.
    // The subject here was never the gesture — it is the degenerate bounds
    // branch, where pasteboard-only ink used to collapse to an empty rect
    // and fall back to a whole canvas holding nothing.
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 5,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      inkAt(env.coordinator, -190, -195),
      isNonZero,
      reason: 'pasteboard-only ink moves like any other picture',
    );
    expect(inkAt(env.coordinator, -200, -200), 0);
  });

  testWidgets('a press on the PASTEBOARD grabs the whole picture too — the '
      'box frames ink you can also take hold of', (tester) async {
    // The handles were already grabbable off-canvas (_hitTestTransformHandle
    // has no stage gate), so once the box frames pasteboard ink, a
    // canvas-only press gate leaves exactly one thing you can see framed
    // and cannot grab by pressing on it.
    const small = CanvasSize(width: 200, height: 150);
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      canvasSize: small,
      sourceDabs: [dab(30, 30), dab(300, 100)],
    );
    // The viewport is identity here, so widget offsets ARE canvas
    // coordinates. (250,60) is past the 200-wide canvas — pasteboard —
    // and well clear of the implicit box's handles, which sit on the
    // corners and edge midpoints of the ink bounds and are grabbable
    // off-canvas already: pressing the corner at (300,100) scales
    // instead of moving, which is how this test first read as a failure.
    expect(inkAt(env.coordinator, 300, 100), isNonZero);
    expect(
      small.pasteboardAt(PasteboardReach.whole).containsPoint(x: 250, y: 60),
      isTrue,
      reason: '(250,60) is past the 200×150 canvas but inside its pasteboard',
    );

    await dragOnLayer(tester, const Offset(250, 60), const Offset(260, 65));
    expect(
      env.commands.movePending,
      isTrue,
      reason: 'the press on the pasteboard opened the implicit session',
    );
    env.commands.confirmPendingMove();
    await tester.pump();
    // TRANSLATION, asserted at both ends: a handle grab would scale about
    // the opposite corner and leave the anchor ink standing, so "the old
    // place is empty" is the assertion that tells a move from a scale.
    expect(
      inkAt(env.coordinator, 310, 105),
      isNonZero,
      reason: 'the pasteboard dab moved +10,+5',
    );
    expect(inkAt(env.coordinator, 298, 98), 0, reason: 'and left its old one');
    expect(
      inkAt(env.coordinator, 40, 35),
      isNonZero,
      reason: 'and so did the in-canvas one — one picture, one move',
    );
    expect(inkAt(env.coordinator, 28, 28), 0, reason: 'nothing stayed behind');
  });

  /// 🚨★★★**I-38 — 유저 2026-09-16**: 「변형 도구 사용시, 자유든 일반이든
  /// 뭐든 묻지말고 변형도구 사용시 **기존의 실루엣**(사각형 라인이나
  /// 메시워프든 **낡지 않을 구조로**)을 **초록색 선**(변형하지 않았다는 그
  /// 선 ui 그대로)으로 보여줌. **확정시 사라짐.** 즉 변형중에는 보이도록」.
  testWidgets('I-38: the box shows where it STARTED while it is open, and '
      'that line goes on the confirm', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    expect(
      antsOnScreen(tester)?.startShape,
      isNull,
      reason: '⛔fixture premise: nothing to show before a box is open',
    );

    env.commands.beginTransform();
    await tester.pump();
    final started = antsOnScreen(tester)?.startShape;
    expect(started, isNotNull, reason: '변형중에는 보이도록');

    // Moving the box does not move the line — that is the whole point of
    // it: it says where this started, against what the chrome now shows.
    await moveBoxBy(tester, const Offset(15, 5));
    expect(
      antsOnScreen(tester)?.startShape,
      started,
      reason:
          '🚨it is the box the SESSION began with, not the live one — a '
          'line that followed the drag would be saying nothing',
    );

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(
      antsOnScreen(tester)?.startShape,
      isNull,
      reason: '유저: 「확정시 사라짐」',
    );
  });

  /// 🚨★★★**⑦상자 밖에서 시작한 드래그는 회전이다.**
  ///
  /// 🗣️유저 2026-09-22: 「우선 **사각형 밖 조작은 회전으로 통하도록**. 지금
  /// 있는 **회전 꼭짓점은 잔재 싹 삭제**하고. **사각형 내부 조작은 지금처럼
  /// 위치이동**」.
  testWidgets('⑦상자 밖에서 시작한 드래그는 회전, 안은 이동', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformValues!.rotationDegrees, 0, reason: '시작');

    // The implicit box frames the fixture's picture (28..62), so (100,100)
    // is outside it and still on the canvas.
    await dragOnLayer(tester, const Offset(100, 100), const Offset(100, 140));

    expect(
      env.commands.transformValues!.rotationDegrees,
      isNot(0),
      reason: '유저: 「사각형 밖 조작은 회전으로 통하도록」',
    );
    expect(
      env.commands.transformValues!.tx,
      0,
      reason: '⛔밖은 이동이 아니다 — 둘이 섞이면 그게 두 법이다',
    );
  });

  testWidgets('a turn the OS merged into one move counts every point of it '
      '— three quarters round is not a quarter back (card '
      'every-path-takes-every-point-the-os-saw ⓐ⑥)', (tester) async {
    Future<double> turned(List<List<Offset>> moves) async {
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      // ⚠️The box a second pump finds stands where the first left it.
      final before = env.commands.transformValues!.rotationDegrees;
      final origin = tester.getTopLeft(find.byKey(layerKey));
      // Due right of the box's middle (45,45) — the fixture's picture
      // frames 28..62 — so outside it: a turn.
      await dragThroughMergedMoves(tester, origin + const Offset(85, 45), [
        for (final points in moves) [
          for (final point in points) origin + point,
        ],
      ]);
      return env.commands.transformValues!.rotationDegrees - before;
    }

    // Round by below and left to above it.
    const round = [Offset(45, 85), Offset(5, 45), Offset(45, 5)];

    expect(await turned([round]), closeTo(270, 1e-6));
    expect(
      await turned([for (final point in round) [point]]),
      closeTo(270, 1e-6),
      reason: 'the same points moved one by one',
    );
  });

  /// 🚨★★★**앵커를 옮기고 상자 밖을 돌리면, 손이 앵커를 돈 만큼 돈다.**
  ///
  /// 🗣️유저 2026-09-25: 「십자 앵커 위치 바꾸고 사각형 바깥 조작해서
  /// 회전시킬때 아직도 전위치랑 현위치랑 순간이동 존재하는거같으니까
  /// 확인해주고」. The box turns about the ANCHOR since 09-20, but the drag
  /// read the pointer's angle about the BOX CENTRE — a point the turn itself
  /// carries round the anchor. Every move then measured the hand against a
  /// centre the last move had moved, and the box turned by an angle the
  /// hand never made.
  ///
  /// The hand goes round the cross in ten-degree steps, outside the box
  /// the whole way, and each step must turn the box by ten degrees.
  testWidgets('⑦앵커를 옮긴 뒤 상자 밖 회전은 손이 앵커를 돈 각도만큼', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        anchorX: 30,
        anchorY: 0,
      ),
    );
    await tester.pump();
    expect(env.commands.transformValues!.anchorX, 30, reason: 'the premise');

    // The implicit box frames the fixture's picture (28..62), so its centre
    // is (45, 45) and the cross stands 30 to its right.
    const anchor = Offset(75, 45);
    Offset around(double degrees) =>
        anchor + Offset.fromDirection(degrees * math.pi / 180, 50);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    // Round its upper right: under the box stands its pill (I-165), and a
    // press there is the pill's.
    final gesture = await tester.startGesture(origin + around(-50));
    await tester.pump();
    final turned = <double>[];
    for (var step = 1; step <= 6; step += 1) {
      await gesture.moveTo(origin + around(-50 + step * 10.0));
      await tester.pump();
      turned.add(env.commands.transformValues!.rotationDegrees);
    }
    // A pen reports moves while the hand holds still. The same point again
    // must turn nothing — measured about a centre the turn carries round,
    // it turned the box again, and back: the flip between two positions.
    await gesture.moveTo(origin + around(10));
    await tester.pump();
    final stillHand = env.commands.transformValues!.rotationDegrees;
    await gesture.up();
    await tester.pump();

    expect(stillHand, closeTo(turned.last, 1e-9), reason: 'a still hand');
    expect(
      turned,
      [for (var step = 1; step <= 6; step += 1) closeTo(step * 10.0, 0.5)],
      reason: 'the box turns as far as the hand went round the cross',
    );
  });

  testWidgets('⑦…그리고 상자 안은 회전이 아니라 이동이다', (tester) async {
    // ⛔CONTROL for the pin above: without it, 「밖은 회전」 would also pass
    // on a box that rotates wherever you press.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    env.commands.beginTransform();
    await tester.pump();

    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );

    expect(env.commands.transformValues!.rotationDegrees, 0);
    expect(env.commands.transformValues!.tx, isNot(0));
  });

  /// 🚨★★★**⑪취소는 버튼이고, Escape와 같은 일을 한다.**
  ///
  /// 🗣️유저 2026-09-22: 「상자밖은 기본은 회전에 **확정/취소만 버튼** 만들면
  /// 쉽겟고」 — a press outside the box turns it now, so the way out cannot
  /// be a press outside the box.
  ///
  /// ⛔And it reverts the MOVE too. ↩️Cancel used to leave a box that had
  /// been moved pending while reverting one that had been scaled — two
  /// answers to 「취소」 by which handle you had used. That split was only
  /// real while the move lived outside the affine.
  /// 🚨★★★**A PRESS THAT LANDS ON A BUTTON IS THE BUTTON'S. ALL OF IT.**
  ///
  /// 🗣️유저 2026-09-22, the fifth time and explicitly the last: 「왜
  /// **확정/취소버튼을 클릭하면서 드래그하면 회전이 작동**하지? 버튼에 오는
  /// 동작은 **버튼이 무조건 가져가야하는거아냐**? 지금 우리 프로그램
  /// 그렇게 짜고있을텐데? **마지막 경고니까 다신 이딴식으로 하지마. 버튼에
  /// 오는 동작은 무조건 버튼꺼야**」.
  ///
  /// ⛔The law and its keeper both already existed (`control_press_claim`,
  /// CLAUDE.md). The buttons wore the claim; this LAYER never asked. Its
  /// `Listener` is an ancestor of them, so the press reached the canvas
  /// after the button had already taken it, and 「outside the box」 — which
  /// the button floats in — is the rotation.
  testWidgets('🚨확정/취소 버튼 위에서 시작한 드래그는 회전이 아니다', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');
    final before = env.commands.transformValues!;

    for (final key in const ['selection-move-confirm', 'selection-move-cancel']) {
      final button = find.byKey(ValueKey<String>(key));
      expect(button, findsOneWidget, reason: '⛔전제: $key 가 화면에 있다');
      final press = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await press.moveBy(const Offset(24, 18));
      await tester.pump();
      await press.moveBy(const Offset(24, 18));
      await tester.pump();

      expect(
        env.commands.transformValues?.rotationDegrees,
        before.rotationDegrees,
        reason: '🚨$key 위에서 끈 것은 회전이 아니다 — 유저: 「버튼에 오는 동작은 '
            '무조건 버튼꺼야」',
      );
      expect(
        env.commands.transformValues?.tx,
        before.tx,
        reason: '⛔그리고 이동도 아니다 — 버튼의 것이지 캔버스의 것이 아니다',
      );
      await press.up();
      await tester.pump();
    }
  });

  // 🗣️I-79 (유저 2026-10-06): 「변형도구 체크버튼도 이 공용화된거 쓰도록」, and
  // I-79-Q1 (10-08): 「아니 그냥 위쪽 가운데 말고 아래쪽 가운데로 하자」 — the
  // box's ✓/✕ wear the canvas's pill, under the middle of the box AS DRAWN.
  testWidgets('🚨the ✓/✕ pill stands under the middle of the box as drawn — '
      'a turned box, not the shape it carries', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    // A diamond: turned an eighth, its box stands well past it.
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape([
          CanvasPoint(x: 45, y: 20),
          CanvasPoint(x: 70, y: 45),
          CanvasPoint(x: 45, y: 70),
          CanvasPoint(x: 20, y: 45),
        ]),
      ),
    );
    await tester.pump();
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(rotationDegrees: 45),
    );
    await tester.pump();

    final pill = find.byKey(const ValueKey<String>('selection-confirm-pill'));
    for (final key in const ['selection-move-confirm', 'selection-move-cancel']) {
      expect(
        find.descendant(of: pill, matching: find.byKey(ValueKey<String>(key))),
        findsOneWidget,
        reason: '$key 는 알약 안에 있다',
      );
    }
    final chrome = chromeOnScreen(tester)!;
    final drawn = pointsBounds(
      chrome.box,
    ).shift(tester.getTopLeft(find.byKey(layerKey)));
    final rect = tester.getRect(pill);
    expect(rect.center.dx, closeTo(drawn.center.dx, 0.01), reason: '가운데');
    expect(
      rect.top,
      closeTo(drawn.bottom + targetPillGap, 0.01),
      reason: '상자 아래 — 상자가 실은 모양 아래가 아니다',
    );
  });

  // The rim round the buttons is the PILL's. A press there reached the layer
  // as 「outside the box」, which is the rotation.
  testWidgets('🚨알약 테두리에서 시작한 드래그도 회전이 아니다', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');
    final before = env.commands.transformValues!;

    final pill = tester.getRect(
      find.byKey(const ValueKey<String>('selection-confirm-pill')),
    );
    final rim = Offset(pill.left + CanvasCapsule.barPillEnd / 2, pill.center.dy);
    expect(
      tester
          .getRect(find.byKey(const ValueKey<String>('selection-move-confirm')))
          .contains(rim),
      isFalse,
      reason: '⛔전제: 버튼이 아니라 테두리',
    );
    final press = await tester.startGesture(rim);
    await tester.pump();
    await press.moveBy(const Offset(24, 18));
    await tester.pump();
    await press.moveBy(const Offset(24, 18));
    await tester.pump();

    expect(
      env.commands.transformValues?.rotationDegrees,
      before.rotationDegrees,
      reason: '🚨알약 위에서 끈 것은 회전이 아니다',
    );
    expect(env.commands.transformValues?.tx, before.tx, reason: '⛔이동도 아니다');
    await press.up();
    await tester.pump();
  });

  // 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록」 — these
  // two were in the list all along (Enter · Esc) and did not say so. A
  // button names the action it is, and its tooltip wears that action's key.
  testWidgets('the box\'s ✓ and ✕ name the actions they press', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');

    List<String> actionsOf(String key) => tester
        .widget<AppIconButton>(
          find.ancestor(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.byType(AppIconButton),
          ),
        )
        .shortcuts;
    expect(actionsOf('selection-move-confirm'), [EditorActionIds.confirm]);
    expect(actionsOf('selection-move-cancel'), [
      EditorActionIds.selectionTransformCancel,
    ]);
  });

  // The ✓'s ON state is 「this session has changes」 — the fact the ants
  // and the box show in the session's red (`targetPillVerbs`' `changed`).
  testWidgets('the box\'s ✓ is lit once the box has changes', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.transformValues!.tx, isNot(0), reason: '⛔전제: 옮김');

    expect(
      tester
          .appIconButton(
            find.byKey(const ValueKey<String>('selection-move-confirm')),
          )
          .isSelected,
      isTrue,
    );
  });

  testWidgets('⑪취소 버튼이 상자도 이동도 되돌린다', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 5),
    );
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');
    expect(env.commands.transformValues!.tx, isNot(0), reason: '⛔전제: 옮김');

    await tester.tap(
      find.byKey(const ValueKey<String>('selection-move-cancel')),
    );
    await tester.pump();

    expect(env.commands.transformActive, isFalse, reason: '상자가 닫혔다');
    expect(env.commands.movePending, isFalse, reason: '세션도 끝났다');
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: '그림이 제자리로 — 취소는 취소다',
    );
    expect(inkAt(env.coordinator, 40, 35), 0, reason: '옮겨진 자리는 비었다');
  });

  /// 🗣️undoing-every-box-step-leaves-the-session-moved (관제 2026-11-19, from
  /// F-615): a box dragged and then stepped back to where it opened holds
  /// no change — its ants read as before the drag, and a 확정 or a deselect
  /// over a range lands nothing, so neither stands behind the wait window.
  for (final press in ['확정', 'deselect']) {
    testWidgets('a box stepped back to where it opened holds no change — '
        '$press stands behind no window', (tester) async {
      final keys = BrushCanvasFixture.createFrameKeys();
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        transformTargetKeys: () => keys,
        viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
      );
      for (final key in keys.skip(1)) {
        env.coordinator.selectFrame(key);
        env.coordinator.commitSourceStroke(sourceDabs: [dab(45, 45)]);
      }
      env.coordinator.selectFrame(keys.first);
      await env.setTool(CanvasTool.move);
      await moveAtZoom(
        tester,
        zoom: 3,
        grabCanvas: const Offset(36.5, 36.5),
        byCanvas: const Offset(10, 0),
      );
      expect(
        antsOnScreen(tester)?.sessionHasChanges,
        isTrue,
        reason: '⛔premise: a dragged box is red (H28)',
      );

      expect(env.commands.undoTransformStep(), isTrue);
      await tester.pump();
      expect(
        env.commands.transformValues!.tx,
        0,
        reason: '⛔premise: the drag is stepped back',
      );

      // Read together, so a red run shows all three at once.
      final redAfter = antsOnScreen(tester)?.sessionHasChanges;
      final entries = env.history.undoCount;
      final waited = await windowBehind(
        tester,
        () async => press == '확정'
            ? env.commands.applyTransform()
            : env.commands.deselect(),
      );
      expect(
        (
          red: redAfter,
          waited: waited != null,
          landed: env.history.undoCount - entries,
        ),
        (red: false, waited: false, landed: 0),
        reason:
            'nothing the box holds is a change any more: its ants read so, '
            'and nothing lands, so nothing waits',
      );
    });
  }

  /// 🚨★★★**⑤변형 중에는 조작 하나가 한 걸음이다.**
  ///
  /// 🗣️유저 2026-09-20: 「클튜 보니 좋은점이 있는데, **변형도구 사용시
  /// 변형에 대한 조작마다 언두로 기록**된단거야. 즉 변형도구 사용중에
  /// **앵커포인트 이동하거나, 확대하거나. 이런 동작마다 언두 기록**되고
  /// **확정하면 변형 하나로서의 언두만 작동**」.
  testWidgets('⑤변형 중 언두는 조작 하나씩 되돌린다', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    // Three operations: scale, move, and the anchor.
    await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
    final scaled = env.commands.transformValues!.sx;
    expect(scaled, isNot(1));
    await moveBoxBy(tester, const Offset(10, 5));
    expect(env.commands.transformValues!.tx, isNot(0));
    await dragOnLayer(tester, const Offset(55, 50), const Offset(65, 50));
    expect(env.commands.transformValues!.anchorX, isNot(0));

    // …and back, one at a time.
    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();
    expect(env.commands.transformValues!.anchorX, 0, reason: '앵커만 돌아왔다');
    expect(env.commands.transformValues!.tx, isNot(0), reason: '이동은 남아 있다');

    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();
    expect(env.commands.transformValues!.tx, 0, reason: '이동이 돌아왔다');
    expect(env.commands.transformValues!.sx, scaled, reason: '배율은 남았다');

    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();
    expect(env.commands.transformValues!.sx, 1, reason: '배율도 돌아왔다');

    expect(
      env.commands.undoTransformStep(),
      isFalse,
      reason: '⛔상자가 열린 그대로면 더 되돌릴 것이 없다 — 폴리곤과 같은 계약',
    );
    expect(env.commands.transformActive, isTrue, reason: '상자는 그대로 열려 있다');
  });

  testWidgets('⑤확정하면 걸음들은 사라지고 변형 하나만 남는다', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    final entriesBefore = env.history.undoCount;

    await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
    await moveBoxBy(tester, const Offset(10, 5));
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      env.history.undoCount,
      entriesBefore + 1,
      reason: '유저: 「확정하면 **변형 하나로서의 언두만 작동**」',
    );

    // 🚨★★★**ASKED WITH A BOX OPEN, because with none the answer is
    // false whatever the stack holds.** ↩️This pin asked right after the
    // confirm and passed on a build that never cleared the stack at all —
    // the mutation campaign is what said so.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 새 상자');
    expect(
      env.commands.undoTransformStep(),
      isFalse,
      reason: '⛔지난 변형의 걸음이 새 상자로 넘어오지 않았다',
    );
  });

  testWidgets('⑤퍼스의 모서리 조작도 한 걸음이다', (tester) async {
    // ⛔THE STEP CARRIES THE WARP TOO. A step that held only the affine
    // would give 퍼스/메쉬 a Ctrl+Z that restores nothing — a law that
    // works in one mode and quietly does not in the others.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.perspective,
    );
    await tester.pump();

    // 🚨★★★**TWO CORNERS, and the second undo is not asked.** ↩️One corner
    // was not enough: undoing it to a NULL warp looks exactly like undoing
    // it to a zero warp, so a step that dropped the offsets it was meant
    // to carry passed this pin (2026-09-22). Moving a second corner makes
    // the two answers different — dropping them blanks the first one too.
    final flat = antsOnScreen(tester)!.transformChrome!.box;
    await dragOnLayer(tester, const Offset(20, 20), const Offset(8, 14));
    final firstMoved = antsOnScreen(tester)!.transformChrome!.box;
    expect(firstMoved.first, isNot(flat.first), reason: '⛔전제: TL이 움직였다');

    await dragOnLayer(tester, const Offset(70, 70), const Offset(84, 78));
    expect(
      antsOnScreen(tester)!.transformChrome!.box[2],
      isNot(firstMoved[2]),
      reason: '⛔전제: BR도 움직였다',
    );

    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();
    final afterOne = antsOnScreen(tester)!.transformChrome!.box;
    expect(afterOne[2], firstMoved[2], reason: 'BR만 돌아왔다');
    expect(
      afterOne.first,
      firstMoved.first,
      reason: '⛔그리고 TL은 그대로 — 걸음이 워프를 들고 있다는 증거',
    );
  });

  testWidgets('⑤메쉬의 점 조작도 한 걸음이다', (tester) async {
    // ⛔The same law on the other warp. The 퍼스 pin above cannot see the
    // grid: a step that restored the corners and not the mesh passed it.
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.mesh,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    // Stamp rect (20,20)-(71,71), 3×3 cells → pitch 17: interior points at
    // (37,37) and (54,54). Two of them, for the 퍼스 pin's reason.
    await dragOnLayer(tester, const Offset(37, 37), const Offset(31, 42));
    final firstMoved = antsOnScreen(tester)!.transformChrome!.handles;
    await dragOnLayer(tester, const Offset(54, 54), const Offset(60, 49));
    expect(
      antsOnScreen(tester)!.transformChrome!.handles,
      isNot(firstMoved),
      reason: '⛔전제: 두 번째 점도 움직였다',
    );

    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();
    expect(
      antsOnScreen(tester)!.transformChrome!.handles,
      firstMoved,
      reason: '두 번째 점만 돌아왔다 — 걸음이 격자를 들고 있다',
    );
  });

  testWidgets('⑤걸음은 그림이 아니라 값이다 — 되돌려도 히스토리는 그대로', (
    tester,
  ) async {
    // ⛔The cost this design refuses: a raster per drag. The step stack
    // holds the affine and the warp, so stepping back costs nothing the
    // history can see.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    final entriesBefore = env.history.undoCount;
    final bytesBefore = env.history.retainedBytes;

    await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
    await moveBoxBy(tester, const Offset(10, 5));
    expect(env.commands.undoTransformStep(), isTrue);
    expect(env.commands.undoTransformStep(), isTrue);
    await tester.pump();

    expect(env.history.undoCount, entriesBefore, reason: '기록된 것이 없다');
    expect(env.history.retainedBytes, bytesBefore, reason: '보관한 바이트도 없다');
  });

  /// 🚨★★★**⑧일반변형에도 각 변 중앙에 핸들이 있다.**
  ///
  /// 🗣️유저 2026-09-22: 「**일반변형도 자유변형처럼 각 변 중앙에 버튼? 두도록.
  /// 자유변형이랑 법 통일**해서. 이제 기본조작은 어떤 꼭짓점 편집하든
  /// 중심기준 크기변형이지만, **수정자통한 조작이 변 중앙의 꼭짓점 조작이
  /// 필요**해진다는게 이유임」.
  testWidgets('⑧일반변형의 변 중앙 핸들이 한 축만 늘린다', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    final chrome = antsOnScreen(tester)!.transformChrome!;
    final topMid = (chrome.box[0] + chrome.box[1]) / 2;
    // ⛔Found by WHERE it is, not by its index: the order `_scaleHandles`
    // happens to build in is spelling, and this pin is about the middle of
    // an edge having a grip.
    final grip = chrome.handles.reduce(
      (a, b) => (a - topMid).distance <= (b - topMid).distance ? a : b,
    );
    expect(
      (grip - topMid).distance,
      lessThan(1),
      reason: '변 중앙에 핸들이 있다',
    );

    // ⚠️Measured on the BOX, not on `transformValues.scale` — that field
    // carries `sx` alone, so a stretch along y is invisible to it. The box
    // is what the user sees and what the pin is about.
    double width(SelectionTransformChrome c) =>
        (c.box[1] - c.box[0]).distance;
    double height(SelectionTransformChrome c) =>
        (c.box[3] - c.box[0]).distance;
    final wasWide = width(chrome);
    final wasTall = height(chrome);

    await dragOnLayer(tester, grip, grip + const Offset(0, -20));

    final after = antsOnScreen(tester)!.transformChrome!;
    expect(height(after), greaterThan(wasTall), reason: '끌린 축이 늘었다');
    expect(
      width(after),
      closeTo(wasWide, 0.5),
      reason: '⛔그리고 다른 축은 그대로 — 변 핸들은 한 축이다',
    );
  });

  testWidgets('a WIDE marquee opens a wide box — width and height are two '
      'numbers', (tester) async {
    // ⛔Every other box in this file is square, so a width read where the
    // height belongs passed all of them.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 30), const Offset(90, 50));
    env.commands.beginTransform();
    await tester.pump();

    final box = antsOnScreen(tester)!.transformChrome!.box;
    expect(
      (box[1] - box[0]).distance,
      greaterThan((box[3] - box[0]).distance * 2),
      reason: '70×20 의 선택은 70×20 의 상자다',
    );
  });

  /// 🚨★★★**F-108 — 선택 없이 연 변형에는 개미가 없다.**
  ///
  /// 🗣️유저 2026-09-12: 「선택툴 안하고 그냥 변형사용시 … **선택툴의
  /// 개미행렬이 남아있음** … 그러지않도록」. Landed once (`d0d6089f`, the
  /// channel's `region`/`liveShape` split) and found again by hand on
  /// 2026-09-22: 「**아직도** 선택없이 변형시작하면 사각형에 뒤에 잘보면
  /// 개미행렬 있는데 … **구조적으로 생길수밖에 없는게 문제라면 구조를
  /// 바꾸라고**」.
  ///
  /// ⛔**AND NOTHING PINNED IT.** The whole file passed either way, which
  /// is how it came back. The structure it pins now is that the ants draw
  /// the SELECTION and the box draws itself — so an implicit shape, which
  /// R26 #13 already says is not a selection, gets no ants.
  testWidgets('🚨F-108: a box opened with NO selection draws no ants', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue, reason: '⛔fixture: a box');

    expect(
      antsOnScreen(tester)?.committedRegion,
      isNull,
      reason:
          '유저: 「선택툴 안하고 그냥 변형사용시 … 개미행렬이 남아있음」 — '
          '암시 상자는 선택이 아니다(R26 #13)',
    );
    expect(
      env.commands.hasSelection,
      isFalse,
      reason: 'and the channel says the same thing, because it is the '
          'same question',
    );
  });

  testWidgets('⛔CONTROL for F-108: a REAL selection still draws its ants', (
    tester,
  ) async {
    // Without this the pin above passes on a painter that never draws.
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    expect(antsOnScreen(tester)?.committedRegion, isNotNull);
    expect(env.commands.hasSelection, isTrue);
  });

  testWidgets('F-231 ①: over a LASSO the line is still the box the transform '
      'began from — the tool\'s rectangle, not the selection\'s outline', (
    tester,
  ) async {
    // 🎯유저 I-38: 「사각형 라인이나 메시워프든 **낡지 않을 구조로**」, and
    // F-231 ① (2026-09-29): 「기존 초록 프리뷰는 항상 사각형 변형도구
    // 실루엣만으로 작동됨. 이상한 쓸데없는 규칙 넣지말고 … 잔재 삭제」.
    // ↩️This pinned the opposite — a lasso started as a lasso — which is the
    // rule the user named and asked gone.
    final env = await pumpSelectionPanel(
      tester,
      shapeKind: CanvasShapeKind.lasso,
    );
    // A lasso needs a PATH — a straight two-point drag encloses nothing.
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + const Offset(20, 20));
    await tester.pump();
    for (final point in const [Offset(120, 20), Offset(120, 120)]) {
      await gesture.moveTo(origin + point);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
    expect(env.commands.hasSelection, isTrue);

    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    final started = antsOnScreen(tester)?.startShape;
    expect(started, isNotNull);
    final corners = started!.singleShape!.points;
    expect(corners, hasLength(4), reason: 'the box, not the triangle');
    final bounds = env.commands.region!.selectedBounds;
    expect(
      {for (final point in corners) point.x},
      {bounds.left, bounds.right},
      reason: 'the triangle\'s own box, edge to edge',
    );
    expect({for (final point in corners) point.y}, {bounds.top, bounds.bottom});
  });

  testWidgets('H28: an OPEN box that has moved already reads as changed — 유저: '
      '「변형중일땐 … 변경사항이 있으면 … 빨간색」', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    env.commands.beginTransform();
    await tester.pump();
    expect(chromeOnScreen(tester), isNotNull, reason: 'the box is open');
    expect(
      antsOnScreen(tester)?.sessionHasChanges,
      isFalse,
      reason: 'an untouched box has changed nothing — green',
    );

    // Still OPEN: no confirm, no commit. 🚨Every place that sets the
    // move-session dirty flag is a COMMIT point, so this is exactly the
    // window that used to stay green however far the user dragged.
    await moveBoxBy(tester, const Offset(10, 0));
    expect(env.commands.transformActive, isTrue, reason: 'still open');
    expect(
      antsOnScreen(tester)?.sessionHasChanges,
      isTrue,
      reason:
          'the box would change pixels, and the user has not confirmed '
          'it — that is what red means',
    );
  });

  testWidgets('R28 #10: a SECOND transform on the same tool works — the '
      'first one\'s confirm must not leave the layer unable to lift', (
    tester,
  ) async {
    // The user\'s report is about transforming twice in a row WITHOUT
    // switching tools ("변형 한번하고 다시 변형하면"), which is the one path
    // the R27 #18 fix did not cover — it hung the cleanup on a tool
    // change. Both rounds here run on the Move tool.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
    );

    // Round 1: implicit whole-picture transform, confirmed.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue);
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(36.5, 36.5),
      byCanvas: const Offset(10, 0),
    );
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.transformActive, isFalse);
    expect(inkAt(env.coordinator, 40, 30), isNonZero, reason: '+10 landed');
    expect(
      inkAt(env.coordinator, 30, 30),
      0,
      reason: 'the origin is empty — the lift erased it',
    );

    // Round 2: the SAME thing again.
    env.commands.beginTransform();
    await tester.pump();
    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'R28 #10: the second transform must actually OPEN',
    );
    // ↩️This asked the CEL until 2026-09-17 — 「the second lift has to ERASE
    // its origin too」 — and the defect it guards is the user's: 「원본그림
    // 존재하고 변형된 그림도 존재」. A session writes nothing now, so the cel
    // legitimately holds the original while the box is open; what must not
    // show the ink twice is the SCREEN, which 「전/중/후 같은 그림」 pins.
    expect(
      inkAt(env.coordinator, 40, 30),
      isNonZero,
      reason: 'the second lift wrote nothing either — the cel is untouched',
    );

    // The picture moved +10, so the box did too — grab it where it now is
    // (canvas 38..72, so its free quadrant midpoint is (46.5,36.5)).
    await moveAtZoom(
      tester,
      zoom: 3,
      grabCanvas: const Offset(46.5, 36.5),
      byCanvas: const Offset(10, 0),
    );
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(
      inkAt(env.coordinator, 50, 30),
      isNonZero,
      reason: 'the second +10 landed',
    );
    expect(inkAt(env.coordinator, 40, 30), 0);
  });

  testWidgets('R26 #13: REVERTING the implicit whole-picture session '
      'restores the picture, leaves NO selection and records NOTHING', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    final entriesBefore = env.history.undoCount;

    await moveBoxBy(tester, const Offset(10, 5));
    expect(env.commands.movePending, isTrue);

    env.commands.cancelTransform();
    await tester.pump();
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
    expect(env.commands.hasSelection, isFalse);
    expect(env.history.undoCount, entriesBefore);
  });

  // ⛔The pins above ask `hasSelection`, and an implicit shape answers null
  // to it whether it is gone or left standing (F-108) — so they cannot
  // tell 「back to no selection」 from 「the picture as it was, still the
  // shape」. A shape left standing is what the next press takes hold of,
  // and whatever was drawn since is left behind (mutants of the two
  // `_setRegion(null)` lived, 2026-10-19).
  for (final (ending, end) in [
    ('확정', (CanvasSelectionCommands commands) => commands.confirmPendingMove()),
    ('취소', (CanvasSelectionCommands commands) => commands.cancelTransform()),
  ]) {
    testWidgets('R26 #13: after the implicit session\'s $ending the next move '
        'takes the picture as it is THEN — ink drawn since comes along', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        viewport: seedFromRender(tester, CanvasViewport(zoom: 3)),
      );
      await moveAtZoom(
        tester,
        zoom: 3,
        grabCanvas: const Offset(36.5, 36.5),
        byCanvas: const Offset(10, 5),
      );
      expect(env.commands.movePending, isTrue, reason: '⛔전제: 세션이 열림');
      end(env.commands);
      await tester.pump();
      expect(env.commands.movePending, isFalse);

      // Drawn after the session ended, well away from the picture it took.
      env.coordinator.commitSourceStroke(sourceDabs: [dab(120, 120)]);
      await env.setTool(CanvasTool.move);

      // Inside the box over the whole picture as it now stands, and clear
      // of its grips at zoom 3.
      await moveAtZoom(
        tester,
        zoom: 3,
        grabCanvas: const Offset(60, 50),
        byCanvas: const Offset(10, 5),
      );
      env.commands.confirmPendingMove();
      await tester.pump();

      expect(
        inkAt(env.coordinator, 130, 125),
        isNonZero,
        reason:
            '「선택하지 않은 상황이어도 그림 전체를 이동」 — what was drawn '
            'after the $ending is part of the picture',
      );
      expect(inkAt(env.coordinator, 120, 120), 0, reason: 'moved, not copied');
    });
  }

  testWidgets('Escape after grabbing a HANDLE of the implicit box ends the '
      'whole session — the grab is what opened it', (tester) async {
    // ⛔The pin above grabs INSIDE the box and reverts by name. A handle
    // opens the session through its own door, and Escape asks that door
    // whether this box opened the lift.
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    final entriesBefore = env.history.undoCount;
    final chrome = antsOnScreen(tester)!.transformChrome!;
    final topLeft = chrome.handles.reduce(
      (a, b) =>
          (a - chrome.box.first).distance <= (b - chrome.box.first).distance
          ? a
          : b,
    );

    await dragOnLayer(tester, topLeft, topLeft + const Offset(-10, -10));
    expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');
    expect(env.commands.movePending, isTrue);

    env.commands.cancelTransform();
    await tester.pump();
    expect(env.commands.transformActive, isFalse);
    expect(
      env.commands.movePending,
      isFalse,
      reason: '상자만 닫히고 떠 있는 그림이 남으면 취소가 반쪽이다',
    );
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
    expect(env.history.undoCount, entriesBefore);
  });

  testWidgets('퍼스 mode: a corner drag warps the quad with NO modifier, '
      'and Enter commits ONE resampled entry', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    final entriesBefore = env.history.undoCount;

    // Straight onto the top-left corner and inward. No Ctrl: the MODE is
    // the door, which is what makes the gesture reachable on a tablet.
    await dragOnLayer(tester, const Offset(20, 20), const Offset(34, 24));

    expect(env.commands.transformActive, isTrue, reason: 'quad session open');
    expect(
      env.commands.transformValues,
      isNotNull,
      reason:
          'the affine lives UNDER the warp now, so the numeric channels '
          'keep their meaning in every mode',
    );

    // Enter: resample through the homography + confirm as ONE entry.
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.movePending, isFalse);
    expect(env.history.undoCount, entriesBefore + 1);

    // One undo restores the pre-lift picture whole.
    env.history.undo();
    await tester.pump();
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
  });

  testWidgets('퍼스 mode with every offset still zero resamples through the '
      'AFFINE path — an untouched quad is not a warp', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    // 🚨THE VEHICLE CHANGED, THE LAW DID NOT (F-42, 유저 2026-08-29). This
    // used to drag an EDGE handle, on the reasoning that an edge was an
    // affine scale in 퍼스 and so left every corner offset at zero. An edge
    // handle now carries its two quad corners, so it is no longer a way to
    // leave the quad untouched. An opened box that is only TRANSLATED is.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue);
    await moveBoxBy(tester, const Offset(8, 0));
    final values = env.commands.transformValues;
    expect(values, isNotNull);
    expect(values!.rotationDegrees, 0, reason: 'a translate does not rotate');

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.movePending, isFalse);
    // ⛔THE ASSERTION THE OLD TEST WAS MISSING. Its title said "resamples
    // through the AFFINE path" and it checked neither the path nor the
    // quad — it would have passed with every corner warped. The quad is
    // what "untouched" means, so the quad is what gets asserted.
    expect(
      env.commands
          .recallFor(TransformMode.perspective)!
          .cornerOffsets
          .every((offset) => offset.x == 0 && offset.y == 0),
      isTrue,
      reason:
          'nothing touched a corner, so the quad is identity and the '
          'commit had no homography to run',
    );
  });

  testWidgets('퍼스 mode: an EDGE handle carries that edge\'s two corners, '
      'so the side moves off its own axis (F-42)', (tester) async {
    // 🚨유저 2026-08-29: 「오른쪽 중앙 조절시 **상하가 안바뀌게 스냅되있는데
    // 스냅해제. 자유롭게 바뀌게**」 — and it was never a snap. The handle
    // drove a one-axis affine SCALE, and a scale cannot move a point along
    // the axis it does not scale, so dragging the right handle UP did
    // nothing however far the hand went. 유저 chose (F-42-Q1) to make the
    // handle carry the edge's two QUAD corners instead.
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    // The RIGHT edge's midpoint, dragged straight UP — the exact gesture
    // that used to do nothing.
    await dragOnLayer(tester, const Offset(70, 45), const Offset(70, 31));
    expect(env.commands.transformActive, isTrue);

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    final recall = env.commands.recallFor(TransformMode.perspective);
    // 🚨THE FIRST THING THE OLD BEHAVIOUR FAILED. Routed to the affine
    // scale, this exact drag changed NOTHING — a one-axis scale cannot move
    // a point along the axis it does not scale — so the box was never
    // dirty and the commit recorded no transform at all. That is precisely
    // 「상하가 안바뀌게」 as the user saw it.
    expect(
      recall,
      isNotNull,
      reason: 'dragging the right edge upward must BE a transform',
    );
    final offsets = recall!.cornerOffsets;
    expect(offsets, hasLength(4), reason: 'TL/TR/BR/BL');

    // ⛔THE PAIR, AND ONLY THE PAIR. Asserting "something moved" would pass
    // just as well if every corner had moved, which is a translation and
    // not what an edge handle means.
    expect(
      offsets[1].y,
      lessThan(0),
      reason: 'TR followed the hand upward — the whole point of F-42',
    );
    expect(
      offsets[2].y,
      moreOrLessEquals(offsets[1].y, epsilon: 0.01),
      reason:
          'BR moved by the SAME vector, so the right edge stayed straight '
          'instead of shearing',
    );
    expect(
      offsets[0].y,
      0,
      reason: 'TL is on the other edge and must not have moved',
    );
    expect(offsets[3].y, 0, reason: 'BL likewise');
  });

  group('a transform handle is where the hand and the quad say (F-127, F-42)', () {
    testWidgets('🚨F-127: a pen pressed off a scale handle\'s middle and moved '
        'one pixel moves the handle about one pixel — it never jumps to the '
        'pen', (
      tester,
    ) async {
      // 유저 2026-09-13: 「펜만 변형툴 사용하려고 꼭짓점 클릭시작하면 그 순간
      // 변형이 커진다거나? … 클릭하면 수치가 바로 바뀜. 마우스는 그냥 클릭해도
      // 클릭한다고 변형이 바뀌지 않는데. 로직 한번 확인」.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      final before = chromeOnScreen(tester)!;

      // The bottom-right handle, pressed 4px further down and right — in
      // its box, off its middle. ↩️It pressed 8px off, inside a 16px grab
      // radius that is gone (F-262): out there is the turn.
      var index = 0;
      for (var i = 1; i < before.handles.length; i += 1) {
        final candidate = before.handles[i];
        final best = before.handles[index];
        if (candidate.dx + candidate.dy > best.dx + best.dy) {
          index = i;
        }
      }
      final handle = before.handles[index];
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(
        origin + handle + const Offset(4, 4),
        kind: PointerDeviceKind.stylus,
      );
      await tester.pump();
      await gesture.moveBy(const Offset(1, 0));
      await tester.pump();

      final after = chromeOnScreen(tester)!;
      expect(
        env.commands.transformValues!.sx,
        isNot(1),
        reason: '⛔전제: the press took the handle — the box scaled',
      );
      expect(
        (after.handles[index] - handle).distance,
        lessThan(2),
        reason: 'a one-pixel move is a one-pixel move, wherever on the '
            'handle the pen came down',
      );
      await gesture.up();
      await tester.pump();
    });

    testWidgets('🚨F-42: in 퍼스 an edge handle stands at the middle of the '
        'quad edge it carries, once a corner has moved', (tester) async {
      // 유저 2026-08-31: 「작동은 하는데 변형툴 ui의 사각형, 상하좌우 중앙의
      // 사각형이 따라서 안움직임. 로직통일」.
      final env = await pumpSelectionPanel(
        tester,
        transformMode: TransformMode.perspective,
      );
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(34, 24));
      expect(env.commands.transformActive, isTrue, reason: 'fixture premise');

      final chrome = chromeOnScreen(tester)!;
      expect(chrome.handles, hasLength(8), reason: 'four corners, four edges');
      const pairs = [
        [0, 1],
        [1, 2],
        [2, 3],
        [3, 0],
      ];
      for (var edge = 0; edge < pairs.length; edge += 1) {
        final middle =
            (chrome.handles[pairs[edge][0]] + chrome.handles[pairs[edge][1]]) /
            2;
        expect(
          (chrome.handles[4 + edge] - middle).distance,
          lessThan(0.5),
          reason: 'edge ${pairs[edge]}',
        );
      }
    });

    testWidgets('🚨F-42: …and it is grabbed where it is drawn', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        transformMode: TransformMode.perspective,
      );
      await dragOnLayer(tester, const Offset(20, 20), const Offset(120, 120));
      await env.setTool(CanvasTool.move);
      // Far enough that the top edge's middle leaves the affine box's.
      await dragOnLayer(tester, const Offset(20, 20), const Offset(60, 50));
      final before = chromeOnScreen(tester)!;

      final topEdge = before.handles[4];
      await dragOnLayer(tester, topEdge, topEdge + const Offset(0, 10));

      final after = chromeOnScreen(tester)!;
      for (final corner in [0, 1]) {
        expect(
          (after.handles[corner] - before.handles[corner] - const Offset(0, 10))
              .distance,
          lessThan(0.5),
          reason: 'the top edge carries corner $corner',
        );
      }
      for (final corner in [2, 3]) {
        expect(
          (after.handles[corner] - before.handles[corner]).distance,
          lessThan(0.5),
          reason: 'corner $corner is not on the top edge',
        );
      }
    });
  });

  /// 🚨F-570 (유저 2026-11-06): 「선택도구 사용 후 변형도구의 자유변형시
  /// 제대로 왼쪽 중앙 꼭짓점 사각형 클릭했는데 안쪽 클릭한것처럼 그림 자체가
  /// 이동하는 동작 실행됨 … 일반변형시에는 문제없는거보니 자유변형만 뭔가 법이
  /// 다른가? 확인하고 통일」.
  ///
  /// A selection whose bounds fall between pixels, seen at 8×: the lift
  /// rounds it out to whole pixels, and 퍼스 · 메쉬 stood on that wider rect
  /// while the closed box — and 일반 — stood on the selection. The press
  /// opened the box, was asked again of the opened one, and missed the grip
  /// that had moved under it.
  group('🚨F-570: a press opens the box where it was drawn and takes the '
      'grip drawn there, in every mode', () {
    const zoom = 8.0;
    // A corner is dragged out along its diagonal, which a uniform scale
    // follows too; an edge's middle straight out.
    const grips = {
      1: ('the top-right corner', Offset(15, -15)),
      5: ('the right edge\'s middle', Offset(15, 0)),
    };
    for (final mode in TransformMode.values) {
      for (final MapEntry(key: index, value: (name, by)) in grips.entries) {
        // A closed 메쉬 box offers its corners alone.
        if (mode == TransformMode.mesh && index >= 4) {
          continue;
        }
        testWidgets('$mode · $name', (tester) async {
          final env = await pumpSelectionPanel(
            tester,
            transformMode: mode,
            viewport: seedFromRender(tester, CanvasViewport(zoom: zoom)),
          );
          await dragOnLayer(
            tester,
            const Offset(24.3, 24.3) * zoom,
            const Offset(66.6, 66.6) * zoom,
          );
          await env.setTool(CanvasTool.move);
          final drawn = chromeOnScreen(tester)!;
          // On the square drawn for it, off its middle, toward the inside.
          final press = drawn.handles[index] + const Offset(-3, 3);
          final origin = tester.getTopLeft(find.byKey(layerKey));
          final gesture = await tester.startGesture(origin + press);
          await tester.pump();

          // A 메쉬 outline walks its grid's edge, so its points are more than
          // the closed box's four: the rect they span is what is compared.
          Rect spanned(List<Offset> outline) => outline
              .skip(1)
              .fold(
                Rect.fromPoints(outline.first, outline.first),
                (rect, point) => rect.expandToInclude(
                  Rect.fromPoints(point, point),
                ),
              );
          final opened = spanned(chromeOnScreen(tester)!.box);
          final closed = spanned(drawn.box);
          for (final (side, now, before) in [
            ('left', opened.left, closed.left),
            ('top', opened.top, closed.top),
            ('right', opened.right, closed.right),
            ('bottom', opened.bottom, closed.bottom),
          ]) {
            expect(
              (now - before).abs(),
              lessThan(0.01),
              reason: 'opening the box moved its $side side',
            );
          }

          await gesture.moveTo(origin + press + by);
          await tester.pump();
          final values = env.commands.transformValues!;
          expect(
            (values.tx, values.ty),
            (0, 0),
            reason: 'the press took the grip, not the move inside it',
          );
          final reached = drawn.handles[index] + by;
          expect(
            chromeOnScreen(tester)!.handles.any(
              (handle) => (handle - reached).distance < 0.5,
            ),
            isTrue,
            reason: 'the grip pressed followed the hand',
          );
          await gesture.up();
          await tester.pump();
        });
      }
    }
  });

  testWidgets('mode switches carry the box: a 퍼스 warp survives a trip '
      'through 일반 and back', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(34, 24));
    expect(env.commands.transformActive, isTrue);

    // Narrowing drops the warp on screen...
    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.normal,
    );
    await tester.pump();
    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'a mode switch must not confirm or close the open box',
    );

    // ...and widening brings it back, because narrowing stashed it. The
    // alternative — losing the warp on a mis-click — is the reason the
    // offsets are held rather than baked.
    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.perspective,
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.movePending, isFalse);
  });

  testWidgets('the OUTLINE crosses 퍼스 ↔ 메쉬: a pulled corner comes into '
      'the grid, and a grid corner comes back as the quad', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    await dragOnLayer(tester, const Offset(20, 20), const Offset(8, 14));
    final pulledTopLeft = antsOnScreen(tester)!.transformChrome!.box.first;

    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.mesh,
    );
    await tester.pump();
    expect(
      antsOnScreen(tester)!.transformChrome!.handles.first,
      pulledTopLeft,
      reason: '퍼스의 모서리가 격자의 모서리가 됐다',
    );

    // Stamp rect (20,20)-(71,71): the grid's bottom-right point is its last.
    await dragOnLayer(tester, const Offset(71, 71), const Offset(80, 78));
    final gridBottomRight = antsOnScreen(
      tester,
    )!.transformChrome!.handles.last;

    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.perspective,
    );
    await tester.pump();
    final quad = antsOnScreen(tester)!.transformChrome!.box;
    expect(
      (quad[2] - gridBottomRight).distance,
      lessThan(1e-6),
      reason: '격자의 모서리가 퍼스로 돌아왔다',
    );
    expect(
      (quad.first - pulledTopLeft).distance,
      lessThan(1e-6),
      reason: '⛔그리고 처음 당긴 모서리도 그대로 — 보관본이 아니라 격자에서 왔다',
    );
  });

  // 🚨F-412 (유저 2026-10-19): 「자유변형으로 그림 크게 조정하면, 사각형 도구
  // ui 밖을 클릭한게 아닌데도 회전이 작동함. … 일반변형은 문제없으니 그부분
  // 법 통일하면서 해결」. A corner pulled out grows the outline past the box
  // it was pulled from; a press in the grown part is inside what is drawn,
  // so it is the move — in 퍼스 and in 메쉬 alike.
  for (final mode in [TransformMode.perspective, TransformMode.mesh]) {
    testWidgets('$mode: inside the outline a corner was pulled out to is '
        'the move', (tester) async {
      final env = await pumpSelectionPanel(tester, transformMode: mode);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();

      // The box (20,20)-(70,70): its bottom-right is a quad corner in 퍼스
      // and the grid's last point in 메쉬 (F-570 — the box 일반 draws, not
      // the lifted pixels' (20,20)-(71,71)).
      await dragOnLayer(tester, const Offset(70, 70), const Offset(120, 120));
      final pulled = antsOnScreen(tester)!.transformChrome!.box;
      expect(
        pulled,
        contains(const Offset(120, 120)),
        reason: 'the premise: the outline grew to the pulled corner',
      );

      // Inside the grown outline, past the box it was pulled from (x > 70).
      await dragOnLayer(tester, const Offset(85, 80), const Offset(95, 80));
      final moved = antsOnScreen(tester)!.transformChrome!.box;
      expect(moved, hasLength(pulled.length));
      for (var i = 0; i < pulled.length; i += 1) {
        expect(
          moved[i] - pulled[i],
          const Offset(10, 0),
          reason: 'point $i rides the move — a turn would swing it',
        );
      }
    });
  }

  testWidgets('메쉬 mode: the control grid comes up WITH the box, a dragged '
      'point + Enter commits ONE warped entry', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.mesh,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    final entriesBefore = env.history.undoCount;

    // The mesh has no button any more — the mode is the door, and any
    // ordinary open brings the grid with it.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue);
    expect(
      env.commands.transformValues,
      isNotNull,
      reason:
          'the grid rides ON an affine, so X/Y/angle/scale still describe '
          'something even here',
    );
    // Drag an interior control point (stamp rect (20,20)-(71,71), 3×3
    // cells → pitch 17: the (1,1) point sits at (37,37)).
    await dragOnLayer(tester, const Offset(37, 37), const Offset(31, 42));
    await pumpUntil(
      tester,
      previewIsUp,
      reason:
          'the live warp preview to mount — it appears once there is a warp '
          'to show, an all-zero grid resampling nothing by design',
    );
    expect(
      find.byKey(const ValueKey<String>('transform-resample-preview')),
      findsOneWidget,
    );

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.movePending, isFalse);
    expect(env.history.undoCount, entriesBefore + 1);

    env.history.undo();
    await tester.pump();
    expect(
      inkAt(env.coordinator, 30, 30),
      isNonZero,
      reason: 'one undo restores the pre-lift picture',
    );
  });

  testWidgets('an EMPTY cel takes the transform tool and refuses the EDIT: '
      'quietly, and it says so through the channel', (tester) async {
    // A cel whose only ink is off-canvas is still ink; `sourceDabs: []`
    // is the empty one this needs.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      sourceDabs: const [],
    );

    expect(
      env.commands.canEditTransform,
      isFalse,
      reason: 'nothing to transform — but the TOOL is armed regardless',
    );

    // Every edit entrance is inert, and none of them says anything: the
    // refusal is the flat control, not a notice per tap.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isFalse);

    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 10,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    expect(env.commands.transformActive, isFalse);
    expect(env.commands.hasSelection, isFalse);
    expect(env.history.undoCount, 0);
  });

  testWidgets('the gate follows the CEL, not the tool switch: ink makes the '
      'same tool editable', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
    expect(
      env.commands.canEditTransform,
      isTrue,
      reason: 'the fixture cel has a stroke in it',
    );

    // The old gate asked `celHasRenderableContent` — three map lookups
    // that answer "does a cel exist", so a blank one passed and the lift
    // then came back empty. The live predicate reads the INK bounds.
    env.commands.beginTransform();
    await tester.pump();
    expect(env.commands.transformActive, isTrue);
  });

  testWidgets('flip mirrors the box, and 리셋 clears the numbers AND the '
      'warp', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    env.commands.flipTransform(horizontal: true);
    await tester.pump();
    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'with no box open, a flip opens one — like the numeric fields',
    );
    expect(env.commands.transformValues?.sx, -1);

    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 12,
        ty: 0,
        rotationDegrees: 30,
        sx: 2,
        sy: 2,
      ),
    );
    await tester.pump();
    expect(
      env.commands.canResetTransform,
      isTrue,
      reason: 'the box is moved: the reset has something to put back',
    );
    env.commands.resetTransform();
    await tester.pump();
    final values = env.commands.transformValues;
    expect(values?.tx, 0);
    expect(values?.rotationDegrees, 0);
    expect(values?.sx, 1);
    expect(
      env.commands.canResetTransform,
      isFalse,
      reason: 'the box stands as it opened: its reset is out (F-583)',
    );
  });

  testWidgets('리셋 flattens the WARP in 퍼스 and 메쉬 alike, and keeps nothing '
      'aside for a mode switch to bring back', (tester) async {
    // 유저 확정 08-13: 「리셋은 전부」. The pin above only reads the numbers,
    // which a reset that left the warp standing also zeroes.
    final env = await pumpSelectionPanel(
      tester,
      transformMode: TransformMode.perspective,
    );
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    final flatQuad = antsOnScreen(tester)!.transformChrome!.box;

    await dragOnLayer(tester, const Offset(20, 20), const Offset(8, 14));
    expect(
      antsOnScreen(tester)!.transformChrome!.box,
      isNot(flatQuad),
      reason: '⛔전제: 모서리가 움직였다',
    );
    env.commands.resetTransform();
    await tester.pump();
    expect(antsOnScreen(tester)!.transformChrome!.box, flatQuad);

    // Pulled again and put aside by a narrowing switch: a reset there must
    // leave nothing for the widening switch to restore.
    await dragOnLayer(tester, const Offset(20, 20), const Offset(8, 14));
    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.normal,
    );
    await tester.pump();
    env.commands.resetTransform();
    await tester.pump();
    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.perspective,
    );
    await tester.pump();
    expect(
      antsOnScreen(tester)!.transformChrome!.box,
      flatQuad,
      reason: '⛔보관해 둔 워프가 되살아나면 리셋이 전부가 아니다',
    );

    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.mesh,
    );
    await tester.pump();
    final flatGrid = antsOnScreen(tester)!.transformChrome!.handles;
    await dragOnLayer(tester, const Offset(37, 37), const Offset(31, 42));
    expect(
      antsOnScreen(tester)!.transformChrome!.handles,
      isNot(flatGrid),
      reason: '⛔전제: 격자 점이 움직였다',
    );
    env.commands.resetTransform();
    await tester.pump();
    expect(antsOnScreen(tester)!.transformChrome!.handles, flatGrid);
  });

  testWidgets('적용 with nothing transformed REPLAYS the last committed '
      'values, and does not commit them until pressed again', (tester) async {
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);

    // Commit something worth remembering.
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 10,
        ty: 4,
        rotationDegrees: 0,
        sx: 1,
        sy: 1,
      ),
    );
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    final entriesAfterFirst = env.history.undoCount;

    // Now an untouched box. 적용 recalls rather than committing — the
    // values land where they can be seen, and history does not move.
    env.commands.beginTransform();
    await tester.pump();
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.commands.transformValues?.tx, 10);
    expect(env.commands.transformValues?.ty, 4);
    expect(
      env.history.undoCount,
      entriesAfterFirst,
      reason: '재현만 — the recall is not a commit',
    );

    // The second press is the one that applies.
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();
    expect(env.history.undoCount, entriesAfterFirst + 1);
  });

  /// 🚨★★★**재현 REPLAYS THE TRANSFORM THAT LANDED — ALL OF IT** (F-265 ·
  /// F-256).
  ///
  /// 🗣️유저 2026-10-03: 「변형으로 좌우반전하고, 다음프레임에서 기록된
  /// 내역대로 하려고 엔터누르니 좌우반전이아니라 좌우/상하반전이 됨」 —
  /// 「구조적으로 반전이 제대로 기록안되는? 반전을 숫자로서 표현못하는게
  /// 원인인거같으니 구조적으로 해결. 심플한 데이터로서 해결하도록」. And
  /// 10-01: 「변형도구 일반변형, 가로에 대한 단독배율변경같은게 저장안됨.
  /// 가로세로 통합으로서 저장? 기록됨」.
  ///
  /// ↩️The record was four numbers with ONE scale read off the horizontal
  /// axis. 🧪Measured 2026-10-06, before the fix, on this fixture: a 좌우
  /// 반전 replayed as both mirrors, a 상하반전 and a top-edge stretch left
  /// 「nothing to replay」, and a right-edge stretch replayed on both axes.
  ///
  /// ⛔Each case goes in through the door a hand uses — the flip buttons'
  /// verb, a drag on an edge middle — because a record that is right only
  /// for values typed into it is the bug.
  group('재현 replays the transform that landed, whole', () {
    final cases =
        <
          String,
          ({
            Future<void> Function(
              WidgetTester tester,
              CanvasSelectionCommands commands,
            )
            perform,
            TransformValues landed,
          })
        >{
          '좌우반전 — the horizontal mirror alone': (
            perform: (tester, commands) async {
              commands.flipTransform(horizontal: true);
              await tester.pump();
            },
            landed: const TransformValues(sx: -1),
          ),
          '상하반전 — the vertical mirror alone': (
            perform: (tester, commands) async {
              commands.flipTransform(horizontal: false);
              await tester.pump();
            },
            landed: const TransformValues(sy: -1),
          ),
          'a right-edge stretch — the horizontal scale alone': (
            perform: (tester, commands) => dragOnLayer(
              tester,
              const Offset(70, 45),
              const Offset(82.5, 45),
            ),
            landed: const TransformValues(sx: 1.5),
          ),
          'a top-edge stretch — the vertical scale alone': (
            perform: (tester, commands) => dragOnLayer(
              tester,
              const Offset(45, 20),
              const Offset(45, 7.5),
            ),
            landed: const TransformValues(sy: 1.5),
          ),
          'a turn about a cross that was moved': (
            perform: (tester, commands) async {
              commands.editTransformValues(
                (now) => now.copyWith(
                  anchorX: 9,
                  anchorY: -4,
                  rotationDegrees: 30,
                ),
              );
              await tester.pump();
            },
            landed: const TransformValues(
              rotationDegrees: 30,
              anchorX: 9,
              anchorY: -4,
            ),
          ),
        };

    for (final entry in cases.entries) {
      testWidgets(entry.key, (tester) async {
        final env = await pumpSelectionPanel(tester);
        await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
        await env.setTool(CanvasTool.move);
        env.commands.beginTransform();
        await tester.pump();

        await entry.value.perform(tester, env.commands);
        expect(
          env.commands.transformValues,
          entry.value.landed,
          reason: '⛔전제: the box holds what the hand did',
        );
        await windowBehind(tester, () async => env.commands.applyTransform());
        await tester.pump();
        expect(env.commands.transformActive, isFalse, reason: '⛔전제: 확정');

        // The next piece: an untouched box, and 적용 with nothing to confirm.
        env.commands.beginTransform();
        await tester.pump();
        expect(
          env.commands.canApplyTransform,
          isTrue,
          reason: 'there is a transform to replay',
        );
        await windowBehind(tester, () async => env.commands.applyTransform());
        await tester.pump();

        expect(env.commands.transformValues, entry.value.landed);
      });
    }

    testWidgets('🚨a write that names one value is handed the box as it '
        'stands — a typed X over a 상하반전 leaves it mirrored', (tester) async {
      // 🧪2026-10-06, before the fix: the four-value write restated a scale
      // read off the horizontal axis, and the picture stood back up.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.flipTransform(horizontal: false);
      await tester.pump();

      env.commands.editTransformValues((now) => now.copyWith(tx: now.tx + 5));
      await tester.pump();

      expect(
        env.commands.transformValues,
        const TransformValues(sy: -1, tx: 5),
      );
    });

    testWidgets('🚨a corner of a mirrored box grows the mirror — one drag '
        'after 좌우반전 neither stands it back up nor collapses it', (
      tester,
    ) async {
      // 🧪2026-10-06, before the fix: one pixel of this drag left the
      // picture at 1% ([TransformBoxLaw.scaled] has the arithmetic).
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.flipTransform(horizontal: true);
      await tester.pump();

      // Whichever handle stands at the bottom right now, pulled outward
      // along the diagonal: 25 → 30 from the centre.
      await dragOnLayer(tester, const Offset(70, 70), const Offset(75, 75));

      final values = env.commands.transformValues!;
      expect(values.sx, closeTo(-1.2, 1e-9));
      expect(values.sy, closeTo(1.2, 1e-9));
    });

    testWidgets('🚨a corner keeps the proportions an edge middle gave the box',
        (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      await dragOnLayer(tester, const Offset(70, 45), const Offset(82.5, 45));
      expect(env.commands.transformValues, const TransformValues(sx: 1.5));

      // The bottom-right corner stands at (82.5, 70) — 37.5 by 25 from the
      // centre — and is pulled a fifth further along that diagonal.
      await dragOnLayer(tester, const Offset(82.5, 70), const Offset(90, 75));

      final values = env.commands.transformValues!;
      expect(values.sx, closeTo(1.8, 1e-9));
      expect(values.sy, closeTo(1.2, 1e-9));
    });
  });

  /// 🚨★★★**THE HANDLE THE HAND IS ON IS DRAWN AS BIG AS IT IS TAKEN**
  /// (H79) — through a mouse over the layer, as the hand is.
  ///
  /// 🗣️유저 2026-11-24: 「평소엔 작다가(인식박스크기는 동일) 호버되있거나
  /// 조작중에 인식박스크기만큼 커지도록」.
  testWidgets('🎯a mouse over a corner draws it as big as it is taken, and '
      'off it, small again', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();
    final corner = chromeOnScreen(tester)!.handles.reduce(
      (a, b) => a.dx + a.dy <= b.dx + b.dy ? a : b,
    );
    // The ants that wear the box — one of them.
    final ants = find.byWidgetPredicate(
      (widget) => switch (widget) {
        CustomPaint(painter: SelectionAntsPainter(:final transformChrome?)) =>
          transformChrome.handles.isNotEmpty,
        _ => false,
      },
    );
    expect(ants, findsOneWidget, reason: '⛔전제');
    final grown = Rect.fromCenter(center: corner, width: 14.5, height: 14.5);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: origin + corner + const Offset(30, 30));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(ants, isNot(_drawsRect(grown)), reason: 'at rest');
    // In its box and off the square it draws at rest.
    await mouse.moveTo(origin + corner + const Offset(6, 6));
    await tester.pump();
    expect(ants, _drawsRect(grown));
    await mouse.moveTo(origin + corner + const Offset(30, 30));
    await tester.pump();
    expect(ants, isNot(_drawsRect(grown)));
  });

  /// 🚨★★★**THE CROSS IS TAKEN WHERE IT IS DRAWN** (F-262), **A HANDLE IN
  /// ITS 16px BOX** (H79), through the layer's own press.
  ///
  /// 🗣️유저 2026-10-02: 「변형도구의 사각형 공통ui, 꼭짓점이나 십자가 등
  /// 작동박스가 보이는것보다 큰거같음. **박스 외 부분 조작하는데도 크기가
  /// 줄어든다거나 십자가가 움직인다거나.** 보이는 만큼 존재하도록」 ·
  /// 2026-11-24 (H79): 「일단 범위 더 크게하고 … 호버되있거나 조작중에
  /// 인식박스크기만큼 커지도록」 · H79-Q2 「16px」.
  ///
  /// ↩️Each was taken within 16px of its centre. Every press below is
  /// inside that disc and off the handle's box: it scaled the box, or
  /// carried the cross, where the user meant the turn or the move that
  /// lives there.
  testWidgets('🚨a press beside a corner or beside the cross is the box\'s own '
      '— the turn outside it, the move inside — and on them it is theirs', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    env.commands.beginTransform();
    await tester.pump();

    Future<TransformValues> dragged(Offset from, Offset by) async {
      env.commands.resetTransform();
      await tester.pump();
      await dragOnLayer(tester, from, from + by);
      return env.commands.transformValues!;
    }

    // 9px out from the top-left corner (20,20), on the diagonal: past its
    // box and outside the box, so the turn.
    final outside = await dragged(const Offset(11, 11), const Offset(0, 12));
    expect(outside.sx, 1, reason: '유저: 「크기가 줄어든다거나」');
    expect(outside.sy, 1);
    expect(outside.rotationDegrees, isNot(0), reason: '상자 밖은 회전이다');

    // 9px in from the same corner: inside the box, so the move.
    final inside = await dragged(const Offset(29, 29), const Offset(5, 0));
    expect(inside, const TransformValues(tx: 5));

    // 10px right of the cross at the centre (45,45): past the box its arms
    // span, so the move again.
    final beside = await dragged(const Offset(55, 45), const Offset(0, 5));
    expect(beside, const TransformValues(ty: 5), reason: '「십자가가 움직인다」');

    // ⛔And ON them, they are still theirs — the corner scales, 7px in its
    // box off what it draws at rest (H79), and the cross is carried, the
    // corner of the cross's box included.
    final corner = await dragged(const Offset(27, 27), const Offset(-5, -5));
    expect(corner.sx, closeTo(1.2, 1e-9));
    expect(corner.sy, closeTo(1.2, 1e-9));
    final cross = await dragged(const Offset(50, 50), const Offset(3, 0));
    expect(cross, const TransformValues(anchorX: 3));
  });

  /// 🚨★★★**WHATEVER ENDS AN OPEN TRANSFORM LANDS WHAT 확정 LANDS** (F-280).
  ///
  /// 🗣️유저 2026-10-04: 「일반변형은 도중에 도구 바꾼다거나 하는 동작하면
  /// 확정되고 바뀌는데, 자유변형은 취소되고 바뀜. 동작이 서로 다르니
  /// 변형도구는 기본적으로 확정되고 바뀌도록. 기록도 남기는거 등 법 통일도」.
  ///
  /// The landing had three implementations, and which one ran depended on
  /// how the session ended. 🧪Measured 2026-10-06, before the fix, each
  /// ending against 확정 on the same gesture:
  ///
  /// · a painting tool (the layer unmounts) folded the AFFINE alone — a
  ///   quad or a mesh whose numbers were at rest landed unwarped (유저's
  ///   「취소되고 바뀜」), and no mode left a record for 재현;
  /// · another selection tool (the layer stays) folded and then committed —
  ///   a scaled or turned picture went through its transform TWICE;
  /// · Ctrl+D landed raw: the same unwarped quad, no record, and NO undo
  ///   entry — one undo brought the outline back over a picture that stayed
  ///   transformed;
  /// · a new selection arriving (전체 선택, 선택 반전) confirmed through the
  ///   affine-only fold: the unwarped quad again.
  ///
  /// ⛔Compared against 확정's own landing rather than a number, because
  /// 「the same as Enter」 is the law — the pixels, the record 재현 replays,
  /// and an undo that brings the picture back.
  group('whatever ends an open transform lands what 확정 lands', () {
    final gestures =
        <
          String,
          ({
            TransformMode mode,
            Future<void> Function(
              WidgetTester tester,
              CanvasSelectionCommands commands,
            )
            perform,

            /// Where the gesture left the outline's top-left corner, when it
            /// carried that corner somewhere a reader can name.
            Offset? topLeft,
          })
        >{
          '일반 — an edge middle stretched': (
            mode: TransformMode.normal,
            perform: (tester, commands) => dragOnLayer(
              tester,
              const Offset(70, 45),
              const Offset(82.5, 45),
            ),
            // The left edge went out as far as the right one: 25 → 37.5.
            topLeft: const Offset(7.5, 20),
          ),
          '자유 — a corner pulled, every number at rest': (
            mode: TransformMode.perspective,
            perform: (tester, commands) =>
                dragOnLayer(tester, const Offset(20, 20), const Offset(8, 14)),
            topLeft: const Offset(8, 14),
          ),
          '자유 — a corner pulled, then turned and moved': (
            mode: TransformMode.perspective,
            perform: (tester, commands) async {
              await dragOnLayer(
                tester,
                const Offset(20, 20),
                const Offset(8, 14),
              );
              commands.editTransformValues(
                (now) => now.copyWith(rotationDegrees: 20, tx: 6),
              );
              await tester.pump();
            },
            topLeft: null,
          ),
          '메쉬 — a grid point pulled, every number at rest': (
            mode: TransformMode.mesh,
            perform: (tester, commands) => dragOnLayer(
              tester,
              const Offset(37, 37),
              const Offset(31, 42),
            ),
            topLeft: null,
          ),
          '메쉬 — the corner of the grid pulled': (
            mode: TransformMode.mesh,
            perform: (tester, commands) => dragOnLayer(
              tester,
              const Offset(20, 20),
              const Offset(10, 12),
            ),
            topLeft: const Offset(10, 12),
          ),
        };

    for (final gesture in gestures.entries) {
      testWidgets(gesture.key, (tester) async {
        late List<int> original;
        // One ending of the gesture: what it left on the cel, what it left
        // for 재현, and whether undo brings the picture back.
        Future<
          ({
            List<int> pixels,
            TransformRecall? recall,
            String outline,
            Offset? outlineTopLeft,
            int entries,
            List<int> undone,
            bool boxOpen,
          })
        >
        endedBy(String ending) async {
          final env = await pumpSelectionPanel(
            tester,
            transformMode: gesture.value.mode,
          );
          List<int> read() {
            final surface = currentSurface(env.coordinator);
            return [
              for (var y = 0; y < 120; y += 1)
                for (var x = 0; x < 120; x += 1)
                  surfaceRgbaInPlace(surface, x, y) ?? 0,
            ];
          }

          original = read();
          await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
          await env.setTool(CanvasTool.move);
          env.commands.beginTransform();
          await tester.pump();
          final before = env.history.undoCount;
          await gesture.value.perform(tester, env.commands);
          switch (ending) {
            case '확정':
              await windowBehind(
                tester,
                () async => env.commands.applyTransform(),
              );
            case 'a painting tool':
              await env.setTool(CanvasTool.brush);
            case 'another selection tool':
              await env.setTool(CanvasTool.select);
            case 'Ctrl+D':
              env.commands.deselect();
            case 'a new selection':
              // What 전체 선택 · 선택 반전 hand the layer.
              env.commands.applyRegion(
                CanvasSelectionRegion.shape(
                  CanvasSelectionShape.rect(
                    left: 0,
                    top: 0,
                    right: 100,
                    bottom: 100,
                  ),
                ),
              );
          }
          // The unmount lands a frame later — history never runs in a build.
          await tester.pump();
          await tester.pump();
          await settle(tester);
          final pixels = read();
          final boxOpen = env.commands.transformActive;
          final box = env.commands.region?.selectedBounds;
          final outline = '$box';
          final entries = env.history.undoCount - before;
          for (var i = 0; i < entries; i += 1) {
            env.history.undo();
            await tester.pump();
          }
          await settle(tester);
          final landed = (
            pixels: pixels,
            recall: env.commands.recallFor(gesture.value.mode),
            outline: outline,
            outlineTopLeft: box == null ? null : Offset(box.left, box.top),
            entries: entries,
            undone: read(),
            boxOpen: boxOpen,
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          return landed;
        }

        final confirmed = await endedBy('확정');
        expect(
          confirmed.pixels,
          isNot(original),
          reason: '⛔전제: 확정이 그림을 바꿨다',
        );
        expect(confirmed.boxOpen, isFalse, reason: '⛔전제: 확정이 상자를 닫았다');
        expect(confirmed.recall, isNotNull, reason: '⛔전제: 확정이 기록을 남겼다');
        expect(confirmed.entries, 1, reason: '⛔전제');
        expect(confirmed.undone, original, reason: '⛔전제: 언두 하나로 돌아온다');
        // 확정's own outline is where the box put the picture — the corner
        // the hand carried is the outline's corner afterwards. (Every other
        // ending is held to 확정's below, so this is the one place the
        // outline is read against the gesture itself.)
        final carried = gesture.value.topLeft;
        if (carried != null) {
          expect(
            (confirmed.outlineTopLeft! - carried).distance,
            lessThan(0.5),
            reason: 'the outline went with the corner: '
                '${confirmed.outlineTopLeft} for $carried',
          );
        }

        for (final ending in const [
          'a painting tool',
          'another selection tool',
          'Ctrl+D',
          'a new selection',
        ]) {
          final ended = await endedBy(ending);
          expect(
            ended.pixels,
            confirmed.pixels,
            reason: '$ending: the cel holds what 확정 would have landed',
          );
          // A box whose transform is in the landing is spent — left open, it
          // would show that transform again over the picture it landed on.
          expect(ended.boxOpen, isFalse, reason: '$ending: the box closed');
          final recall = ended.recall;
          expect(recall, isNotNull, reason: '$ending: 재현 has a record');
          expect(recall!.values, confirmed.recall!.values, reason: ending);
          expect(
            recall.cornerOffsets,
            confirmed.recall!.cornerOffsets,
            reason: ending,
          );
          expect(
            recall.meshOffsets,
            confirmed.recall!.meshOffsets,
            reason: ending,
          );
          // Ctrl+D is the landing and then the deselect — two steps back,
          // and no outline left; a tool change leaves it where 확정 does.
          expect(
            ended.entries,
            ending == 'Ctrl+D' ? 2 : 1,
            reason: '$ending: the landing is ONE undo entry of its own',
          );
          expect(
            ended.outline,
            switch (ending) {
              'Ctrl+D' => 'null',
              'a new selection' =>
                '(bottom: 100.0, left: 0.0, right: 100.0, top: 0.0)',
              _ => confirmed.outline,
            },
            reason: '$ending: the outline went where the picture went',
          );
          expect(
            ended.undone,
            original,
            reason: '$ending: undo brings the picture back',
          );
        }
      });
    }
  });

  // 🧪Measured 2026-10-06: a box opened and never touched left an undo
  // step under a tool change — one that stepped back to the same picture.
  // A float lifted and put back is the cel as it stands; it lands nothing.
  testWidgets('🚨a box nobody touched leaves no undo step, whatever ends it',
      (tester) async {
    for (final marquee in const [true, false]) {
      for (final ending in const [
        'a painting tool',
        'another selection tool',
        'Ctrl+D',
        '취소',
      ]) {
        final env = await pumpSelectionPanel(
          tester,
          tool: marquee ? CanvasTool.select : CanvasTool.move,
        );
        if (marquee) {
          await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
          await env.setTool(CanvasTool.move);
        }
        final before = env.history.undoCount;
        final picture = currentSurface(env.coordinator);
        // What the last real transform left for 재현.
        const remembered = TransformRecall(
          values: TransformValues(sx: 2, sy: 2),
        );
        env.commands.transformRecalls[TransformMode.normal] = remembered;
        env.commands.beginTransform();
        await tester.pump();
        expect(env.commands.movePending, isTrue, reason: '⛔전제: 들어 올렸다');
        switch (ending) {
          case 'a painting tool':
            await env.setTool(CanvasTool.brush);
          case 'another selection tool':
            await env.setTool(CanvasTool.select);
          case 'Ctrl+D':
            env.commands.deselect();
          case '취소':
            env.commands.cancelTransform();
        }
        await tester.pump();
        await tester.pump();
        await settle(tester);

        final what = '$ending, ${marquee ? 'a marquee' : 'no selection'}';
        expect(env.commands.movePending, isFalse, reason: what);
        expect(env.commands.transformActive, isFalse, reason: what);
        expect(
          env.history.undoCount - before,
          // Dropping a marquee the user drew is a step of its own.
          ending == 'Ctrl+D' && marquee ? 1 : 0,
          reason: '$what: nothing landed, so nothing to step back to',
        );
        expect(
          currentSurface(env.coordinator),
          same(picture),
          reason: '$what: the cel was never written',
        );
        expect(
          env.commands.recallFor(TransformMode.normal),
          same(remembered),
          reason: '$what: a box that did nothing is not the transform 재현 '
              'replays — the last real one still is',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      }
    }
  });

  for (final mode in const [TransformMode.perspective, TransformMode.mesh]) {
    testWidgets('적용 over a box changed only by its WARP commits it — a '
        'point pulled is a change though every number is at rest ($mode)', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester, transformMode: mode);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      final entriesBefore = env.history.undoCount;

      // A quad corner, or an interior grid point (pitch 17 from (20,20)).
      final grab = mode == TransformMode.perspective
          ? const Offset(20, 20)
          : const Offset(37, 37);
      await dragOnLayer(tester, grab, grab + const Offset(-8, 6));
      final values = env.commands.transformValues!;
      expect(values.tx, 0, reason: '⛔전제: 숫자는 그대로다');
      expect(values.sx, 1);

      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      expect(
        env.commands.movePending,
        isFalse,
        reason: '재현이 아니라 확정 — 당긴 점도 변형이다',
      );
      expect(env.history.undoCount, entriesBefore + 1);
    });
  }

  testWidgets('the preview clips ONLY while a handle is being dragged, and '
      'goes back to the whole rect the moment it is released', (tester) async {
    // A canvas larger than the 800×600 test viewport, so a whole-picture
    // box really is bigger than the screen and clipping has something to
    // clip.
    const big = CanvasSize(width: 1800, height: 1400);
    await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      canvasSize: big,
      sourceDabs: [dab(100, 100), dab(700, 600), dab(1500, 1200)],
      viewport: seedFromRender(tester, CanvasViewport()),
    );

    final origin = tester.getTopLeft(find.byKey(layerKey));
    // The box frames the ink, which runs to (1500,1200) — far past the
    // 800×600 test viewport, so a window really is smaller. Its TOP-LEFT
    // handle is the one that is on screen to grab.
    final gesture = await tester.startGesture(origin + const Offset(100, 100));
    await tester.pump();
    await gesture.moveTo(origin + const Offset(60, 55));
    await tester.pump();
    // Wait for the resample to have HAPPENED, not for a stopwatch — the
    // same lesson the mesh test above learned the hard way.
    await pumpUntil(
      tester,
      () => debugLastResampledFloat?.stamp != null,
      reason: 'the drag-time resample',
    );
    final duringDrag = debugLastResampledFloat!.stamp!.width;

    await gesture.up();
    // Releasing widens it back out to the whole rect.
    await pumpUntil(
      tester,
      () => (debugLastResampledFloat?.stamp?.width ?? duringDrag) > duringDrag,
      reason: 'the at-rest resample to widen past the drag-time window',
    );
    final atRest = debugLastResampledFloat!.stamp!.width;

    expect(
      duringDrag,
      lessThan(atRest),
      reason:
          'mid-drag the preview covers the viewport; at rest it covers the '
          'whole rect, because the viewport can MOVE at rest and a window '
          'computed for where the user was is a window with a hole in it',
    );
  });

  testWidgets('a transform dragged with most of the picture OFF SCREEN '
      'still lands all of it', (tester) async {
    // The failure this exists for: the preview resamples only the visible
    // window, and if that window ever reached the commit the user would
    // keep the rectangle they could see and lose the rest of the drawing.
    // Three things are supposed to prevent it — the commit asks for no
    // window, the window is part of the cache key so it cannot be handed
    // one, and clipping only happens mid-drag while the commit happens at
    // rest. This checks the OUTCOME rather than any of the three.
    const big = CanvasSize(width: 1800, height: 1400);
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      canvasSize: big,
      // The far dab sits at (1500,1200) — far outside the 800×600 test
      // viewport, and therefore outside every window the preview ever
      // computed during the drag below.
      sourceDabs: [dab(100, 100), dab(700, 600), dab(1500, 1200)],
      viewport: seedFromRender(tester, CanvasViewport()),
    );
    expect(
      inkAt(env.coordinator, 1500, 1200),
      isNonZero,
      reason: 'the far ink is there to begin with',
    );
    final entriesBefore = env.history.undoCount;

    // Scale by the top-left handle, which is the one on screen. The drag
    // is what turns clipping on.
    //
    // ⚠️Alt is scaffolding, not the subject: it anchors the FAR corner, so
    // the far ink's landing place is known without arithmetic that would
    // have to track the box. Without it the default centre anchor moves
    // that ink somewhere this test would have to compute.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await dragOnLayer(tester, const Offset(100, 100), const Offset(40, 30));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(env.commands.transformActive, isTrue);
    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    expect(
      env.history.undoCount,
      entriesBefore + 1,
      reason: 'the transform really committed',
    );
    expect(
      inkAt(env.coordinator, 1500, 1200),
      isNonZero,
      reason:
          'the far corner is the anchor, so it lands where it started — and '
          'it is still THERE, which is what says the commit landed the '
          'whole picture and not the window the preview was drawing',
    );
  });

  /// 🚨★★★**③터치가 수정자의 입구, ⑨도중에 들어오면 다음 움직임부터.**
  ///
  /// 🗣️유저 2026-09-22: 「**터치발생하면 수정자 발생**하도록」 ·
  /// 「확대/축소 중 수정자 들어오면 **위치값이나 확대축소 이런거
  /// 초기화같은거 하지말고** 해당 상황에서 수정자 적용해서 **다음부터
  /// 적용**되도록」.
  ///
  /// ↩️The finger used to mean NOTHING here (08-13) — see `_aModifierFinger`
  /// for why, and why 유저 took that risk back.
  testWidgets('a finger landing mid-transform is the MODIFIER: the drag '
      'survives and NOTHING is reset', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    final origin = tester.getTopLeft(find.byKey(layerKey));
    // Grab the BR corner with the pen and scale (70,70)→(85,85): 1.6×
    // about the centre (45,45), which is the default law.
    final pen = await tester.startGesture(
      origin + const Offset(70, 70),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    await pen.moveTo(origin + const Offset(85, 85));
    await tester.pump();
    expect(env.commands.transformActive, isTrue);
    expect(env.commands.transformValues?.sx, closeTo(1.6, 1e-9));

    // ...then rest a palm on the glass. This used to cancel the drag and
    // hand the gesture to the viewport (유저: "변형 도중 터치 들어오면
    // 변형 멈춰버리는데").
    final palm = await tester.startGesture(
      origin + const Offset(20, 200),
      kind: PointerDeviceKind.touch,
    );
    await tester.pump();
    await pen.moveTo(origin + const Offset(95, 95));
    await tester.pump();
    await palm.up();
    await pen.up();
    await tester.pump();

    expect(
      env.commands.transformActive,
      isTrue,
      reason: 'the transform is still open — the finger is not a cancel',
    );
    // The box the palm landed on runs (5,5)–(85,85). Anchored at its TL
    // the last (85,85)→(95,95) is 90/50 = 1.8× — and 1.8 is the number
    // that carries BOTH halves of the law: the centre-pivot 2.0 says the
    // finger did nothing, and 1.2 says the drag restarted at the palm.
    expect(
      env.commands.transformValues?.sx,
      closeTo(1.8, 1e-9),
      reason: '⛔초기화 없이 — the 1.6 is still inside the 1.8',
    );
  });

  testWidgets('메쉬 mode keeps the affine: a scaled box that switches to '
      '메쉬 stays scaled', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    // Scale by a corner in 일반, then switch to 메쉬. The grid used to be
    // seeded from the UNtransformed stamp rect, which threw the scale
    // away; holding the warp as offsets on top of the affine cannot.
    await dragOnLayer(tester, const Offset(20, 20), const Offset(10, 10));
    final scaled = env.commands.transformValues;
    expect(scaled, isNotNull);
    expect(scaled!.sx, isNot(1.0));

    env.transformOptions.value = env.transformOptions.value.copyWith(
      mode: TransformMode.mesh,
    );
    await tester.pump();
    expect(
      env.commands.transformValues?.sx,
      scaled.sx,
      reason: 'switching modes must not silently undo the scale',
    );
  });

  testWidgets('the session floats through the WHOLE interaction: the base '
      'holds only the erase until the confirm; a zero-move confirm is a '
      'byte-identical landing (R16-①)', (tester) async {
    final env = await pumpSelectionPanel(tester);
    final beforeLift = currentSurface(env.coordinator);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);

    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + const Offset(45, 45));
    await tester.pump();
    // Mid-drag: the DOCUMENT is untouched — the session shows its hole and
    // its float without writing either (2026-09-17). ↩️Until then the base
    // carried the erase from the moment of the lift, and these two read 0.
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
    expect(
      inkAt(env.coordinator, 45, 45),
      isNonZero,
      reason: 'the pixels under the grab are still the cel own pixels',
    );

    // Zero-move release: the session STAYS pending (the float keeps
    // showing the pixels); the document is still untouched.
    await gesture.up();
    await tester.pump();
    expect(env.commands.movePending, isTrue);
    expect(
      inkAt(env.coordinator, 45, 45),
      isNonZero,
      reason: 'the release did not land anything either',
    );

    // Confirm: the stamp lands at its origin — byte-identical picture
    // (the R14-④ zero-move lift-and-drop pin, now at the widget level).
    env.commands.confirmPendingMove();
    await tester.pump();
    expect(env.commands.movePending, isFalse);
    expect(currentSurface(env.coordinator), equals(beforeLift));
  });

  testWidgets('취소 puts the pixels back exactly and records nothing '
      '(Escape: the session reverts whole)', (tester) async {
    final env = await pumpSelectionPanel(tester);
    final beforeLift = currentSurface(env.coordinator);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await env.setTool(CanvasTool.move);
    final entriesBefore = env.history.undoCount;

    await moveBoxBy(tester, const Offset(15, 15));
    expect(env.commands.movePending, isTrue);

    env.commands.cancelTransform();
    await tester.pump();

    expect(env.commands.movePending, isFalse);
    expect(
      identical(currentSurface(env.coordinator), beforeLift),
      isTrue,
      reason: 'the pre-lift surface snapshot restores BY REFERENCE',
    );
    expect(env.history.undoCount, entriesBefore, reason: 'nothing recorded');
  });



  /// 🪦**A 「the hole is DRAWN」 case stood here for one afternoon and was
  /// taken out, because it could not see the thing it claimed to measure**
  /// (2026-09-17). It read the composited panel at the origin and found it
  /// blank while a float was up — but the mutant that switches the
  /// session's holed surface off entirely left it GREEN, which is the only
  /// honest verdict on a pin: it was measuring something else.
  ///
  /// 🔬Why, measured: this harness passes no `viewportUnderlayBuilder`, so
  /// the panel draws its own `_canvasView` and never reaches the layer-stack
  /// composite — and the stack is exactly where an open session's holed
  /// surface is served ([_activeSurfacePainter]'s token). A fixture that
  /// mounts no underlay cannot answer a question about the underlay.
  ///
  /// ⇒ The document half of that law IS pinned, all through this file: the
  /// cel keeps every byte while a box is open, and the landing carries the
  /// erase with the stamp. The DRAWING half needs a host that composites —
  /// it is pinned on the real workspace, which does
  /// (`a_new_stroke_survives_a_transform_round_trip_test`: a pending move
  /// shows its hole).
  /// 🚨★★★**전/중/후 같은 그림 — THE ABSOLUTE CONDITION OF THIS ROUND.**
  /// 유저 2026-09-17, choosing the non-destructive session: 「**조작 전/중/후가
  /// 빈 프레임 존재안하고 눈에 보이는 결과가 달라지지 않는건 절대조건**」.
  ///
  /// The round moved WHERE the hole lives — out of the cel and into what the
  /// panel draws — and the whole risk of that is a seam frame: one paint in
  /// which the hole has arrived and the float has not, or the document has
  /// changed and the view has not caught up. Either reads as the picture
  /// flickering, and this file's own rule is that the raster is the oracle.
  ///
  /// ⛔**THE SCREEN, NOT THE CEL.** `inkAt` asks the document, which is
  /// exactly what this round stopped changing; a pin written against it
  /// cannot see a flash at all. [screenInkMask] is 「what the user's eye
  /// gets」 — base, hole, float and all.
  ///
  /// Two seams, because there are two moments a picture could jump:
  /// ① the GRAB — a zero-move lift must leave the screen exactly as it was
  /// ② the CONFIRM — which this mask CANNOT answer; the reason is measured
  ///    and written at the end of the case.
  testWidgets('🚨전/중/후 같은 그림: the GRAB leaves the screen exactly as '
      'it was — a hole without its float is a blank frame', (tester) async {
    final env = await pumpSelectionPanel(tester);
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(env.commands.hasSelection, isTrue, reason: 'fixture premise');
    // 🚨★★★**THE BASELINE IS TAKEN WITH THE TOOL ALREADY ARMED**, because
    // this mask counts CHROME as ink. Arming the move tool puts the box
    // and the anchor cross on screen, and a baseline taken before that
    // reads their pixels as picture that 「appeared」 during the grab —
    // which is what the cross did when it arrived (R5, 16 pixels, over a
    // threshold of 2).
    await env.setTool(CanvasTool.move);
    await settle(tester);
    final before = await screenInkMask(tester);
    final beforeInk = before.where((on) => on).length;
    expect(beforeInk, greaterThan(0), reason: 'there is a picture to watch');

    // ① THE GRAB: press inside the box and let go without moving. The lift
    // happens, the float opens, and nothing may move on screen.
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final grab = await tester.startGesture(origin + insideOffTheCross);
    await tester.pump();
    await grab.up();
    await tester.pump();
    expect(env.commands.movePending, isTrue, reason: 'the session opened');
    await settle(tester);
    final atGrab = await screenInkMask(tester);
    final grabDelta = inkDelta(before, atGrab);
    expect(
      grabDelta.hole + grabDelta.ghost,
      lessThan((beforeInk * 0.02).round() + 1),
      reason:
          'the grab changed the picture: ${grabDelta.hole} pixels lost, '
          '${grabDelta.ghost} appeared — a hole without its float is the '
          'blank frame this round exists to make impossible',
    );

    // ⛔**THE CONFIRM SEAM CANNOT BE ASKED OF THIS MASK, AND THAT IS
    // MEASURED, NOT ASSUMED** (2026-09-17). A frame with the box open and a
    // frame after it closed differ by the box's own CHROME, which is ink to
    // a red predicate: 🔬moved=860 landed=48 here, and on master — with none
    // of this round in it — moved=822 landed=48. The 774 the old code
    // already 「loses」 at that seam are the outline and handles going away,
    // not artwork. ⚠️This file's own rule says so in [screenInkMask]:
    // 「Counting is not enough, and believing a count cost this file a wrong
    // conclusion once」.
    //
    // ⇒ The landing's correctness is a question about PIXELS, and the pins
    // that ask it are already here: 「the confirm lands ONE undoable pixel
    // move」 and 「a zero-move confirm is a byte-identical landing」. What
    // the screen can answer is the GRAB seam above, where both frames wear
    // the same chrome — and that is the one this round could have broken.
  });
  /// 🚨★★★**A WARNING MID-SESSION TAKES THE DERIVED PICTURE BACK, AND THE
  /// BOX GOES ON WORKING** (2026-09-17). The store's discipline over what an
  /// open tool holds is the half of 유저 확정 2026-09-08 that survived the
  /// reversal — what changed is that the held thing is a DERIVATION now, so
  /// it is given back by dropping it rather than by parking it to disk.
  ///
  /// ⛔**BYTES ALONE CANNOT SAY 「registered」**, and that is why this drives
  /// the warning instead of reading a number: a session whose hole empties
  /// its tiles legitimately owes ZERO (the holed picture holds FEWER tiles
  /// than the cel), so 「bytes > 0」 was the old world's shape and would
  /// have passed for the wrong reason here. 🔬Measured 2026-09-17 on this
  /// very fixture: `bytesNotSharedWith` = 0, because the marquee covers the
  /// whole stroke and the erased tile is dropped rather than rebuilt.
  for (final ending in const ['확정', '취소']) {
    testWidgets('a memory warning mid-session gives the picture back, and '
        '$ending still lands correctly', (tester) async {
      final env = await pumpSelectionPanel(tester);
      final store = env.coordinator.frameStore;

      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      await moveBoxBy(tester, const Offset(15, 15));
      expect(env.commands.movePending, isTrue);
      expect(
        inkAt(env.coordinator, 30, 30),
        isNonZero,
        reason: 'the session wrote nothing — the premise of this round',
      );

      // The OS says memory is tight while the box is open.
      store.respondToMemoryPressure();
      await tester.pump();

      expect(
        env.commands.movePending,
        isTrue,
        reason: 'a warning must not end the user\'s session',
      );

      if (ending == '확정') {
        env.commands.confirmPendingMove();
        await tester.pump();
        expect(env.commands.movePending, isFalse);
        expect(
          inkAt(env.coordinator, 30, 30),
          0,
          reason: 'the landing carries the erase too — the origin is free',
        );
        expect(
          inkAt(env.coordinator, 45, 45),
          isNonZero,
          reason: 'and the pixels are where the move put them',
        );
      } else {
        env.commands.cancelTransform();
        await tester.pump();
        expect(env.commands.movePending, isFalse);
        expect(
          inkAt(env.coordinator, 30, 30),
          isNonZero,
          reason: 'a revert has nothing to put back — it never left',
        );
      }
      expect(
        store.reclaimableViewBytes,
        0,
        reason: 'the session ended — going on weighing it is a leak',
      );
    });
  }

  testWidgets('selecting and deselecting are undoable steps (R11-⑧)', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester);

    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(env.commands.hasSelection, isTrue);
    expect(env.history.canUndo, isTrue);

    env.history.undo();
    await tester.pump();
    expect(env.commands.hasSelection, isFalse);

    env.history.redo();
    await tester.pump();
    expect(env.commands.hasSelection, isTrue);

    // Ctrl+D is undoable too.
    env.commands.deselect();
    await tester.pump();
    expect(env.commands.hasSelection, isFalse);
    env.history.undo();
    await tester.pump();
    expect(env.commands.hasSelection, isTrue);
  });

  testWidgets('a marquee missing the stroke selects nothing movable', (
    tester,
  ) async {
    final env = await pumpSelectionPanel(tester);

    await dragOnLayer(tester, const Offset(100, 100), const Offset(140, 140));
    expect(env.commands.hasSelection, isTrue);

    // The move tool grabs nothing there (the region covers no pixels).
    await env.setTool(CanvasTool.move);
    await dragOnLayer(tester, const Offset(110, 110), const Offset(120, 120));
    expect(inkAt(env.coordinator, 30, 30), isNonZero);
  });

  testWidgets('click-away and Ctrl+D deselect', (tester) async {
    final env = await pumpSelectionPanel(tester);

    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(env.commands.hasSelection, isTrue);

    // ↩️This test also nudged the session's float by one pixel and landed
    // it with the confirm. The nudge is gone (F-86, 유저 2026-09-12:
    // 「기능부터 잔존코드 싹 삭제」); a move session driven by a drag is pinned
    // by the free-transform group below.

    // Ctrl+D (through the channel) deselects.
    env.commands.deselect();
    await tester.pump();
    expect(env.commands.hasSelection, isFalse);

    // Re-select. R26 #16: in the DEFAULT 추가 mode a click is inert —
    // clicking away must not throw a composite selection away.
    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(env.commands.hasSelection, isTrue);
    await tester.tapAt(
      tester.getTopLeft(find.byKey(layerKey)) + const Offset(150, 150),
    );
    await tester.pump();
    expect(env.commands.hasSelection, isTrue);

    // In 갱신 (replace) mode the click-away deselect is back — Photoshop's.
    env.brush.value = env.brush.value.copyWith(
      selectionCombineMode: SelectionCombineMode.replace,
    );
    await tester.pump();
    await tester.tapAt(
      tester.getTopLeft(find.byKey(layerKey)) + const Offset(150, 150),
    );
    await tester.pump();
    expect(env.commands.hasSelection, isFalse);
  });

  group('Ctrl+T free transform (R19 pixel model: lift + stamp resample)', () {
    testWidgets('inside-drag translates; Enter confirms the session as one '
        'undo entry — pure translation lands byte-preserved pixels', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));

      env.commands.beginTransform();
      await tester.pump();
      expect(env.commands.transformActive, isTrue);
      expect(
        inkAt(env.coordinator, 30, 30),
        isNonZero,
        reason: 'Ctrl+T opened a session — and a session writes NOTHING '
            '(2026-09-17; it read 0 while the erase landed at lift time)',
      );

      // Drag inside the box: rides the session (nothing committed yet —
      // the history holds only the marquee's Select entry).
      final undoDepthBefore = env.history.undoCount;
      await moveBoxBy(tester, const Offset(10, 3));
      expect(env.history.undoCount, undoDepthBefore);

      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      expect(env.commands.transformActive, isFalse);
      // The (+10,+3) translation landed: (30,30) → (40,33).
      expect(inkAt(env.coordinator, 40, 33), isNonZero);
      expect(inkAt(env.coordinator, 30, 30), 0);
      expect(env.history.canUndo, isTrue);
      env.history.undo();
      expect(
        inkAt(env.coordinator, 30, 30),
        isNonZero,
        reason: 'one Ctrl+Z retires the whole lift session',
      );
    });

    testWidgets('a freshly lifted float never paints pixels its own surface '
        'does not have', (tester) async {
      // The user-visible bug: opening a transform made the artwork
      // "teleport somewhere else, apparently enlarged" for a frame and
      // come back.
      //
      // The float surface is materialised fresh from the lift, so every
      // tile object is new and the identity-keyed image cache misses on
      // all of them. The painter's answer to a missing image used to be to
      // borrow whatever decoded last at that COORDINATE within its stale
      // scope — and the float was the one painter in lib/ built without a
      // scope, which put it in a bucket shared by every float ever lifted.
      // The second Ctrl+T of a session therefore drew the FIRST one's
      // artwork, at the first one's place and size, into this float's tile
      // grid. (From 2026-09-11 every float tile knew its predecessor and
      // never reached that fallback; since 2026-09-17 there is no fallback
      // to reach — a tile pictures itself. The invariant below outlives both.)
      //
      // Stated as the invariant rather than the symptom: a painter may not
      // put ink where its own surface is empty. That holds whatever the
      // borrowing policy is.
      //
      // A box drawn, then the move tool: the lift is Ctrl+T's own, the box
      // untouched. ↩️Drawn with the move tool in hand, the drag turned the
      // box it opened (180°), and the float showed as its surface only
      // while its resample's decode, which fake time never lands, was on
      // its way — until nothing was decoded for it.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);

      Future<void> settle() => lendBothClocks(
        tester,
        rounds: 8,
        beat: const Duration(milliseconds: 16),
        step: const Duration(milliseconds: 16),
      );

      BitmapSurfacePainter floatPainter() {
        final floats = floatPainters(
          tester,
          env.coordinator.currentSurfaceOf(env.coordinator.activeFrameKey),
        );
        expect(
          floats,
          hasLength(1),
          reason: 'expected exactly one float painter over the committed one',
        );
        return floats.single;
      }

      // Generation one, decoded, so the shared bucket is populated with a
      // float's tiles at these coordinates.
      env.commands.beginTransform();
      await tester.pump();
      final generationOne = floatPainter().surface;
      await settle();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 0,
          sx: 0.4,
          sy: 0.4,
        ),
      );
      await tester.pump();
      await settle();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      await settle();

      // Generation two — the reported gesture. Its tiles are new and
      // undecoded, and the bucket from generation one is waiting.
      env.commands.beginTransform();
      await tester.pump();
      final painter = floatPainter();
      expect(
        identical(painter.surface, generationOne),
        isFalse,
        reason:
            'the second lift reused the first float — no borrowing '
            'could happen and this test would prove nothing',
      );
      await tester.runAsync(() async {
        final recorder = PictureRecorder();
        const size = Size(256, 256);
        painter.paint(Canvas(recorder, Offset.zero & size), size);
        final image = await recorder.endRecording().toImage(256, 256);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final painted = data!.buffer.asUint8List();
        var ghost = 0;
        var missing = 0;
        for (var y = 0; y < 256; y += 1) {
          for (var x = 0; x < 256; x += 1) {
            final alpha = painted[(y * 256 + x) * 4 + 3];
            final own = surfaceRgbaInPlace(painter.surface, x, y) ?? 0;
            if (alpha > 0 && ((own >> 24) & 0xff) == 0) {
              ghost += 1;
            } else if (alpha == 0 && ((own >> 24) & 0xff) > 0) {
              missing += 1;
            }
          }
        }
        expect(
          ghost,
          0,
          reason:
              'the float painted $ghost pixels of artwork its own '
              'surface does not contain',
        );
        // The other half of the same frame, and the half a first attempt
        // at this fix got wrong. Not borrowing trades a wrong picture for
        // an ABSENT one, and absent is only acceptable while it does not
        // happen: an undecoded tile falls to the painter's per-pixel path,
        // whose budget is FOUR TILES a frame.
        expect(
          missing,
          0,
          reason:
              'the float left $missing pixels of its own artwork '
              'unpainted — the per-pixel budget no longer covers it',
        );
      });

      // Secondary, and deliberately AFTER the render: the scope is how the
      // invariant is currently kept, but the invariant is the contract. A
      // test that asserted only the scope would pass a painter that had one
      // and borrowed across a lift anyway.
      expect(
        painter.lineage,
        isNotNull,
        reason: 'a scopeless painter shares the bucket every float writes to',
      );
    });

    testWidgets('a float that only MOVED keeps borrowing its own previous '
        'generation', (tester) async {
      // The regression the first version of this fix shipped, and the test
      // that would have caught it.
      //
      // `_floatSurface` used to be rebuilt from an empty surface at five
      // sites, and three of them regenerated a float that ALREADY EXISTED:
      // a drag release, every arrow-key nudge, and Ctrl+T over a pending
      // move. A rebuilt float wider than the painter's four-tile per-pixel
      // budget was three-quarters blank for a frame — and under a held
      // arrow key, which regenerated about thirty times a second, it
      // strobed.
      //
      // The float is built once per lift now (2026-09-11: once per stamp
      // IMAGE, so no site can rebuild it for the same pixels). This is the
      // "merely moves" half, and the fixture must be WIDER than four tiles
      // or the per-pixel path covers the mistake and the test proves
      // nothing.
      final env = await pumpSelectionPanel(tester);
      // The float only holds tiles where the lift found pixels, so the
      // fixture's small stroke yields two however wide the marquee is. A
      // diagonal across the cel is what puts more than four tiles in it —
      // and more than four is the whole point, because at four or fewer
      // the painter's per-pixel path hides the defect.
      env.coordinator.commitSourceStroke(
        sourceDabs: <BrushDab>[
          for (var step = 0; step <= 24; step += 1)
            dab(80 + step * 36.0, 80 + step * 26.0),
        ],
      );
      await tester.pump();
      await dragOnLayer(tester, const Offset(6, 6), const Offset(720, 540));
      await env.setTool(CanvasTool.move);

      BitmapSurfacePainter floatPainter() => floatPainters(
        tester,
        env.coordinator.currentSurfaceOf(env.coordinator.activeFrameKey),
      ).first;

      // A move drag: the lift happens on the way, and the release runs
      // `_commitMove`, which is the first of the three rebuilds that have
      // a legitimate predecessor.
      await dragOnLayer(tester, const Offset(300, 250), const Offset(310, 258));
      await lendBothClocks(
        tester,
        rounds: 10,
        beat: const Duration(milliseconds: 16),
        step: const Duration(milliseconds: 16),
      );

      final lifted = floatPainter().surface;
      expect(
        lifted.tiles.length,
        greaterThan(4),
        reason:
            'a float inside the four-tile per-pixel budget cannot show '
            'this defect — widen the marquee',
      );

      // A SECOND MOVE: the same picture, ten pixels over.
      //
      // ⚠️ This test used to end differently, and the difference is the
      // point. It asserted that the nudge REBUILDS the float and that the
      // rebuilt tiles can borrow their own previous generation — because
      // borrowing was the only thing standing between a rebuilt float and
      // a blank frame. That borrow was always a half-truth: it is the
      // right pixels at the PREVIOUS PLACE, so a nudged float painted the
      // picture one step behind, and a released drag painted it a whole
      // drag behind. It is why the confirm frame of a wide move was 44%
      // absent, and why the user saw tiles jump.
      //
      // A move does not rebuild anything now. The surface stays where it
      // was materialized, its tiles keep the images they already decoded,
      // and the offset is carried at draw time. So the invariant is no
      // longer "the rebuild can borrow" but "there is no rebuild", and
      // the defect the old assertion guarded cannot be expressed.
      //
      // ↩️The second move was an arrow-key nudge. The nudge is gone (F-86,
      // 유저 2026-09-12: 「기능부터 잔존코드 싹 삭제」), so it is a second drag
      // through the same `_commitMove`.
      await dragOnLayer(tester, const Offset(310, 258), const Offset(320, 258));
      await tester.pump();
      final moved = floatPainter();
      expect(
        identical(moved.surface, lifted),
        isTrue,
        reason:
            'a second move rebuilt the float — it is a translation, not new '
            'pixels, and a rebuilt surface has no decoded tiles to paint',
      );
      var undecoded = 0;
      for (final tile in moved.surface.tiles.values) {
        if (BitmapTileImageCache.instance.heldFor(tile) == null) {
          undecoded += 1;
        }
      }
      expect(
        undecoded,
        0,
        reason:
            '$undecoded of the float\'s tiles cannot paint after a second '
            'move; the whole point of not rebuilding is that they already did',
      );
    });

    testWidgets('the green confirm button commits the WARPED stamp, the '
        'same as Enter', (tester) async {
      // The button's visibility test is `_movePending`, which says nothing
      // about whether a transform box is open — so it IS offered mid-Ctrl+T.
      // Wired straight to `_confirmMoveSession` it landed the UNWARPED
      // lift: the artwork committed at its pre-transform position and size,
      // the warped preview kept painting on top of the wrong landing until
      // something closed the box, and the wrong landing went into history.
      // Enter has branched on `_transform != null` since R16-①; the button
      // never did, and a user reaching for the check mark instead of the
      // key silently lost their transform.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();
      // BR (70,70) → (95,95): 2× about the box centre (45,45).
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      await tester.pump();

      final button = find.byKey(
        const ValueKey<String>('selection-move-confirm'),
      );
      expect(
        button,
        findsOneWidget,
        reason:
            'the button is offered with the box open — that is the '
            'premise of this test, not an accident of it',
      );
      await windowBehind(
        tester,
        () => tester.tap(button, warnIfMissed: false),
      );

      // The same landing the corner-scale test asserts for Enter. ⚠️Both
      // witnesses are OUTSIDE the unwarped stroke's 30..60 span, which is
      // what makes them witnesses at all: scaling about the centre leaves
      // the stroke on its own diagonal and only lengthens it, so every
      // point the unwarped landing covers the warped one covers too.
      expect(inkAt(env.coordinator, 15, 15), isNonZero);
      expect(inkAt(env.coordinator, 75, 75), isNonZero);
      expect(
        env.commands.transformActive,
        isFalse,
        reason: 'confirm left the box open over an already-committed stamp',
      );
    });

    testWidgets('the ✓ on an UNTOUCHED box is 적용: it replays the last '
        'transform, and the second tap lands it', (tester) async {
      // ↩️It closed and landed an untouched box in one tap, on a branch of
      // its own beside Enter's. 확정 is one verb now (confirm-button, 유저
      // 2026-09-24: 「변형도구=변형중이지 않으면 마지막 변형 재실행,
      // 변형중이면 확정」) and this button is one of its doors.
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 4,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      expect(env.commands.transformActive, isFalse, reason: '⛔전제: 확정됨');
      final entriesAfterFirst = env.history.undoCount;

      env.commands.beginTransform();
      await tester.pump();
      final confirm = find.byKey(
        const ValueKey<String>('selection-move-confirm'),
      );
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pump();
      expect(
        env.commands.transformValues?.tx,
        10,
        reason: '재현 — 지난 값이 상자에 들어왔다',
      );
      expect(
        env.history.undoCount,
        entriesAfterFirst,
        reason: '⛔재현은 확정이 아니다',
      );

      await windowBehind(
        tester,
        () => tester.tap(confirm, warnIfMissed: false),
      );
      expect(env.commands.transformActive, isFalse);
      expect(env.commands.movePending, isFalse);
      expect(
        env.history.undoCount,
        entriesAfterFirst + 1,
        reason: '두 번째가 확정한다',
      );
    });

    testWidgets('…and over an untouched box with nothing to replay the ✓ is '
        'grey — the answer the rail\'s ↵ reads too', (tester) async {
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      expect(env.commands.transformActive, isTrue, reason: '⛔전제: 상자가 열림');
      expect(env.commands.canApplyTransform, isFalse);
      expect(
        tester
            .appIconButton(
              find.byKey(const ValueKey<String>('selection-move-confirm')),
            )
            .onPressed,
        isNull,
        reason: '할 게 없으면 회색',
      );
      expect(
        tester
            .appIconButton(
              find.byKey(const ValueKey<String>('selection-move-confirm')),
            )
            .isSelected,
        isFalse,
        reason: 'nothing changed: the ✓ is not lit',
      );
    });

    testWidgets('the frame a move CONFIRMS on still has the artwork on it', (
      tester,
    ) async {
      // The user's third symptom: "확정짓는 버튼 누르면 100%로 그림이
      // 아예 사라졌다가 다시생겨."
      //
      // `_confirmMoveSession` used to null the float in the same setState
      // that landed the stamp. The stamp's destination tiles are brand-new
      // objects with no decoded image, so the base painter's stale
      // fallback answered for them with the tiles the LIFT ERASED —
      // emptiness — and the float that had been covering them was already
      // gone. Measured, the selection vanished for two frames. ↩️That
      // fallback is gone since 2026-09-17: a new tile is pictured inside the
      // paint.
      //
      // The float is what should cover that, because it is not a stand-in:
      // by P3a's preview/commit byte-identity contract it holds exactly
      // these bytes at exactly this place.
      final env = await pumpSelectionPanel(tester, sourceDabs: widePicture);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(700, 500));
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(300, 200), const Offset(340, 225));
      await tester.pump();

      // Something on screen must be able to paint the moved artwork: the
      // float, or the committed surface itself. Stated as the OR because
      // which one it is depends on decode timing, and the defect is that
      // on the confirm frame it was NEITHER.
      // ⚠️ "The float is UP" is NOT "the float PAINTS", and an earlier
      // version of this oracle only asked the first. Its tiles are new
      // objects, so they miss the identity-keyed image cache, and the
      // painter's per-pixel fallback covers four tiles a frame — so a
      // mutant that pinned an EMPTY surface, which is the user's symptom
      // verbatim, passed all 29 tests in this file. It asks the raster now.
      // ↩️The per-pixel fallback is gone since 2026-09-17 (a tile with no
      // picture is pictured inside the paint); the raster is still the
      // question to ask.
      //
      // ⚠️ EVERY surface painter, the committed one included. This used to
      // exclude it and ask a separate question of the cache — "has every
      // committed tile decoded" — which stopped being the right question
      // once a committed tile could also answer with a picture composed
      // from the float. Two ways of asking meant a mechanism that made the
      // frame CORRECT could still read as a failure. The raster does not
      // care which mechanism drew.
      //
      // 🚨 THIS ORACLE COULD NOT FAIL, FOR TWO SEPARATE REASONS, AND BOTH
      // ARE FIXED HERE. Measured against a painter rebuilt with a
      // brand-new EMPTY cache — no decode, no stand-in, no borrow, no
      // upload, i.e. every mechanism the assertion names removed:
      //
      //  1. THE WINDOW. Sampled at 128×128 it sits inside a SINGLE 256px
      //     tile whatever the artwork is, so the four-tile per-pixel
      //     budget covers it alone: own=48 missing=0, pass. `widePicture`
      //     over the full 800×600 viewport puts twelve tiles in range,
      //     eight past the budget. Same reason `widePicture` exists at
      //     all — four tiles is the threshold below which every defect in
      //     this family is invisible.
      //  2. THE PAPER, which is the worse one and survived fix 1:
      //     `missing` asked whether the painted pixel had any ALPHA, and
      //     the base painter fills the canvas with opaque paper before it
      //     draws a single tile. So alpha is 255 everywhere in-canvas and
      //     `missing` was structurally 0 — own=1064 missing=0 on an empty
      //     cache. It has to ask for the INK, and it now uses the same
      //     red predicate `screenInkMask` does. With both fixed, the
      //     empty-cache painter reports missing=800 of 1064 and fails.
      bool isInk(Uint8List px, int offset) =>
          px[offset] > 128 && px[offset + 1] < 100 && px[offset + 2] < 100;
      Future<bool> somethingCanPaintIt() async {
        // Both candidates: the base's own painter (a widget's) and the
        // float's (inside the published description since TS1).
        final painters = <BitmapSurfacePainter>[
          ...tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .map((paint) => paint.painter)
              .whereType<BitmapSurfacePainter>(),
          ...tester
              .widgetList<CustomPaint>(find.byType(CustomPaint))
              .map((paint) => paint.painter)
              .whereType<SelectionFloatPainter>()
              .expand((painter) => painter.floats)
              .map((float) => float.surface)
              .whereType<BitmapSurfacePainter>(),
        ];
        for (final painter in painters) {
          var own = 0;
          var missing = 0;
          await tester.runAsync(() async {
            final recorder = PictureRecorder();
            const size = Size(800, 600);
            painter.paint(Canvas(recorder, Offset.zero & size), size);
            final image = await recorder.endRecording().toImage(800, 600);
            final data = await image.toByteData(
              format: ImageByteFormat.rawRgba,
            );
            final painted = data!.buffer.asUint8List();
            // Stepped, like its neighbour: an exhaustive walk of 480k
            // pixels through a per-pixel tile lookup takes minutes and
            // finds nothing extra.
            for (var y = 0; y < 600; y += 2) {
              for (var x = 0; x < 800; x += 2) {
                final own32 = surfaceRgbaInPlace(painter.surface, x, y) ?? 0;
                if (((own32 >> 24) & 0xff) == 0) continue;
                own += 1;
                if (!isInk(painted, (y * 800 + x) * 4)) missing += 1;
              }
            }
          });
          // `own > 0` rejects an empty pinned surface; `missing == 0`
          // rejects a painter the four-tile budget cannot cover.
          if (own > 0 && missing == 0) return true;
        }
        return false;
      }

      expect(
        await somethingCanPaintIt(),
        isTrue,
        reason: 'the float is not up during the session — bad premise',
      );

      env.commands.confirmPendingMove();
      await tester.pump();

      // THE frame the symptom is about.
      expect(
        await somethingCanPaintIt(),
        isTrue,
        reason:
            'the confirm frame has nothing that can paint the artwork — '
            'the float went before the committed tiles could take over',
      );
    });

    testWidgets('a freshly lifted float paints on its FIRST frame, not '
        'four tiles of it', (tester) async {
      // User report (08-04): "from the second transform on, when the
      // transform STARTS, the target intermittently disappears for about
      // a frame."
      //
      // What kept it on screen was never the float: it was the BASE
      // painter's stale borrow, still holding the pre-erase tiles. That
      // borrow dies the moment the erased tiles decode, and the float's
      // own tiles decode on their own schedule — so whether anything is
      // on screen in between is a race nothing in the code orders. The
      // float now borrows the tiles the lift took WHOLE, which are its
      // own pixels by construction, and paints immediately.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      // The cel has to be ON SCREEN before it is lifted — that is the
      // premise of the whole mechanism, and it is not free in a widget
      // test: `decodeImageFromPixels` never completes inside `pump`'s
      // fake-async zone, so without this the base has no decoded tiles to
      // hand over and the seeding has nothing to seed.
      await settle(tester);

      env.commands.beginTransform();
      await tester.pump();

      final committed = env.coordinator.currentSurfaceOf(
        env.coordinator.activeFrameKey,
      );
      final floats = floatPainters(tester, committed);
      expect(floats, isNotEmpty, reason: 'no float is up — bad premise');

      var own = 0;
      var missing = 0;
      await tester.runAsync(() async {
        final recorder = PictureRecorder();
        const size = Size(800, 600);
        floats.first.paint(Canvas(recorder, Offset.zero & size), size);
        final image = await recorder.endRecording().toImage(800, 600);
        final data = await image.toByteData(format: ImageByteFormat.rawRgba);
        final painted = data!.buffer.asUint8List();
        // Every second pixel on each axis: a tile the float cannot draw is
        // a 256 px square, and `surfacePixelRgba` is a tile lookup per
        // call — the exhaustive walk took minutes for no more evidence.
        for (var y = 0; y < 600; y += 2) {
          for (var x = 0; x < 800; x += 2) {
            final own32 = surfaceRgbaInPlace(floats.first.surface, x, y) ?? 0;
            if (((own32 >> 24) & 0xff) == 0) continue;
            own += 1;
            if (painted[(y * 800 + x) * 4 + 3] == 0) missing += 1;
          }
        }
        image.dispose();
      });

      expect(own, greaterThan(0), reason: 'the float has no pixels at all');
      expect(
        missing,
        0,
        reason:
            'the float cannot draw $missing of its own $own pixels on the '
            'frame the lift opened',
      );
    });

    testWidgets('the frame a WARPED transform confirms on still has the '
        'artwork on it', (tester) async {
      // User report (08-04): "on confirming the transform the target
      // disappears for about a frame, almost 100% of the time."
      //
      // The move path above was covered; this one was not, and this is the
      // one the user hits. `_clearTransform` discarded the decoded
      // resample — the single image of exactly the bytes about to land —
      // and rebuilt the float from the warped stamp instead, which is
      // all-new tiles with no cache entries, so what replaced it could not
      // paint. Measured on the real panel: 0 of 107 sampled ink pixels on
      // the confirm frame.
      //
      // The oracle is the COMPOSITED panel, because the question is what
      // the user sees, not which object is mounted.
      //
      // ⚠️ The picture has to be BIGGER THAN FOUR TILES or the defect
      // cannot show: the painter's per-pixel fallback covers four tiles a
      // frame, so a landing that fits inside them is painted whatever
      // else is broken. Written first with the file's 30..60 fixture,
      // this test passed without the fix — that is the whole reason the
      // user sees this on big transforms and not on small ones. ↩️That was
      // the per-pixel fallback's budget, gone since 2026-09-17; the picture
      // stays this big so the test asks what it was written to ask.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );

      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 20,
          ty: 12,
          rotationDegrees: 0,
          sx: 1.5,
          sy: 1.5,
        ),
      );
      // The resample runs once a frame has ended; the preview being up is
      // what says the resample the confirm will keep actually exists yet.
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the warped preview to decode',
      );
      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsOneWidget,
        reason: 'the warped preview never came up — bad premise',
      );

      // The frames the confirm lands in, behind its wait window (F-551).
      await stepBehind(tester, () async => env.commands.applyTransform());
      final atConfirm = await screenInkMask(tester);

      await settle(tester);
      final settled = await screenInkMask(tester);
      final settledInk = settled.where((on) => on).length;
      final delta = inkDelta(atConfirm, settled);

      expect(settledInk, greaterThan(0), reason: 'the landing has ink at all');
      expect(
        delta.hole,
        lessThan((settledInk * 0.1).round()),
        reason:
            'the confirm frame is missing the artwork: ${delta.hole} of '
            '$settledInk absent (ghost ${delta.ghost})',
      );
      // And it must not be shown in the WRONG place: the base's stale
      // fallback paints the pre-lift picture at the pre-lift position, and
      // those pixels are ink too. ↩️(That fallback is gone since
      // 2026-09-17; a displaced copy is what this still catches.)
      expect(
        delta.ghost,
        lessThan((settledInk * 0.1).round()),
        reason:
            '${delta.ghost} pixels of artwork where the settled picture has '
            'none — a displaced copy',
      );
    });

    testWidgets('nothing of the confirm outlives it — the held picture is '
        'let go, and the frame it covered is covered', (tester) async {
      // Keeping a decoded image alive past the session is only safe if it
      // is also let go. A hold that outlived its release would paint one
      // transform state over every later edit for the rest of the session.
      //
      // ⚠️ The premise used to be "the preview IS mounted on the confirm
      // frame", and it stopped being true for a good reason: the landing's
      // tiles now get that same picture composed onto them, so the base
      // paints the landing itself and there is nothing left to hold. A
      // mount assertion cannot tell that apart from the hold failing, so
      // the frame is asked about instead — released early is only correct
      // if the artwork is still there, and that is the question.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 20,
          ty: 12,
          rotationDegrees: 0,
          sx: 1.5,
          sy: 1.5,
        ),
      );
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the warped preview to decode',
      );
      // The frames the confirm lands in, behind its wait window (F-551).
      await stepBehind(tester, () async => env.commands.applyTransform());
      final atConfirm = await screenInkMask(tester);

      await settle(tester);
      final settled = await screenInkMask(tester);
      final settledInk = settled.where((on) => on).length;
      final delta = inkDelta(atConfirm, settled);
      expect(settledInk, greaterThan(0), reason: 'the landing has ink at all');
      expect(
        delta.hole,
        lessThan((settledInk * 0.1).round()),
        reason:
            'the confirm frame lost the artwork: ${delta.hole} of '
            '$settledInk absent',
      );
      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsNothing,
        reason: 'the hold released but the preview is still mounted',
      );
    });

    testWidgets('a WIDE move confirms with the picture on screen too — the '
        'float-surface branch of the compose', (tester) async {
      // The move path hands the base a float SURFACE rather than a
      // resample image, and it is the path the 208,234-pixel
      // double-composite was measured on (when a hold still covered the
      // landing). Both branches need a landing wider than one decode
      // round, or the base paints it on its own and the test is vacuous.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      await dragOnLayer(tester, const Offset(300, 200), const Offset(340, 225));
      expect(env.commands.movePending, isTrue);
      // ⚠️ THE FLOAT HAS TO HAVE DECODED, and only `runAsync` gets it
      // there: `decodeImageFromPixels` never completes inside `pump`'s
      // fake async, so without this the float's tiles have no pictures at
      // the confirm — a state production cannot be in, because the user
      // has been looking at that float for the whole drag. Written
      // without it, this measured a confirm whose float had nothing to
      // give and reported no change from a fix that gives the base the
      // float's picture.
      await settle(tester);
      // ⚠️ THE FLOAT'S tiles, not just the cel's. The comment above names
      // the float as the premise, and the float is by this file's own
      // definition the surface that is NOT `currentSurface` — a separate
      // 9-tile object with its own tiles. Asserting only the cel read as
      // a guard and guarded the wrong thing: after a whole-picture lift
      // those cel tiles are fully TRANSPARENT, so their decodes put no
      // pixels in the frame the bound below measures, while the float's
      // are the operand `inkFromSurface` refuses to compose without.
      // (Both matter — the cel is the pre-image half of the composition —
      // so both are asserted.)
      final committedBefore = currentSurface(env.coordinator);
      final floatSurfaces = floatPainters(
        tester,
        committedBefore,
      ).map((painter) => painter.surface).toList();
      expect(
        floatSurfaces,
        isNotEmpty,
        reason: 'no float is mounted during the session — bad premise',
      );
      for (final surface in [committedBefore, ...floatSurfaces]) {
        expect(
          surface.tiles.values.every(
            (tile) =>
                BitmapTileImageCache.instance.heldFor(tile) != null,
          ),
          isTrue,
          reason:
              'a tile on screen has no picture — the bound below '
              'is measuring the fixture, not the confirm',
        );
      }

      env.commands.confirmPendingMove();
      await tester.pump();
      final atConfirm = await screenInkMask(tester);
      await settle(tester);
      final settled = await screenInkMask(tester);
      final settledInk = settled.where((on) => on).length;
      final delta = inkDelta(atConfirm, settled);

      expect(settledInk, greaterThan(0));
      // 🚨 THIS BOUND USED TO READ 45%, AND THE 45 WAS THE FIXTURE.
      //
      // The comment here recorded a confirm frame "still missing about
      // 42% of the landing", tracked down from 55% and 44% across two
      // earlier fixes, and attributed the rest to the hold's own
      // coverage. It was none of that: the fixture never let the float
      // DECODE. `decodeImageFromPixels` does not complete inside `pump`'s
      // fake async, so the hold was covering with a surface that had no
      // pictures, and the four-tile per-pixel budget was all the coverage
      // there was. Production cannot be in that state — the user has been
      // looking at that float for the whole drag.
      //
      // With the `settle` above, the number is 0. Not "small": the hold
      // covers the landing exactly. So the bound is 0, and the premise
      // that makes it reachable is asserted rather than assumed.
      expect(
        delta.hole,
        0,
        reason:
            '${delta.hole} of $settledInk absent on the confirm frame '
            '(ghost ${delta.ghost})',
      );
      // The picture must not be shown in the WRONG place. This is the
      // real assertion, and it is what the count-based oracle could not
      // make: a displaced copy is ink, so counting called it coverage.
      expect(
        delta.ghost,
        lessThan((settledInk * 0.1).round()),
        reason: '${delta.ghost} pixels of artwork where the result has none',
      );
    });

    testWidgets('the canvas paints its OWN landing: nothing is left covering '
        'for it, and the frame is the settled frame', (tester) async {
      // N4. Everything before this closed the confirm frame by COVERING
      // it — the float, or the held resample, clipped over the tiles the
      // base could not paint yet. The measurements say that cover works:
      // with a float whose tiles have decoded, the confirm frame is
      // already pixel-identical to the settled one, hole 0 and ghost 0.
      //
      // So this test is not about a missing pixel. It is about WHICH
      // object is drawing: composing the float's picture onto the base's
      // new tiles means the canvas answers for itself and the cover can
      // go, and a cover that is never mounted cannot mis-clip, cannot
      // composite a partial-alpha edge twice, and cannot outlive its
      // release.
      //
      // ⚠️ The float must have DECODED before the confirm — `runAsync`,
      // because `decodeImageFromPixels` never completes under `pump`.
      // Without it the float has no picture to give and this measures a
      // state production is never in (the user has been looking at that
      // float for the whole drag).
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      await dragOnLayer(tester, const Offset(300, 200), const Offset(340, 225));
      await settle(tester);
      final committedBefore = currentSurface(env.coordinator);
      expect(
        floatPainters(tester, committedBefore),
        isNotEmpty,
        reason: 'no float during the session — bad premise',
      );

      env.commands.confirmPendingMove();
      await tester.pump();
      final atConfirm = await screenBytes(tester);
      final committed = currentSurface(env.coordinator);
      final covers = floatPainters(tester, committed).length;

      await settle(tester);
      final settled = await screenBytes(tester);
      var differing = 0;
      var worst = 0;
      for (var i = 0; i < settled.length; i += 4) {
        var pixelWorst = 0;
        for (var c = 0; c < 4; c += 1) {
          final delta = (atConfirm[i + c] - settled[i + c]).abs();
          if (delta > pixelWorst) pixelWorst = delta;
        }
        if (pixelWorst > 0) differing += 1;
        if (pixelWorst > worst) worst = pixelWorst;
      }

      expect(
        covers,
        0,
        reason:
            'the landing is still being covered for by $covers surface(s) '
            '— the base did not take its own picture',
      );
      // And taking the cover away cost nothing: composing is only allowed
      // to move fidelity by the rounding step the parity sweep measured,
      // and here the landing sits on erased tiles, so there is not even
      // that.
      expect(
        differing,
        0,
        reason:
            'the confirm frame differs from the settled frame in '
            '$differing pixels (worst channel $worst)',
      );
    });

    testWidgets('confirm, then undo: the frame after the undo is the '
        'pre-lift picture, and nothing of the float is left to paint over '
        'it', (tester) async {
      // The undo restores the pre-lift snapshot — the very tile objects
      // that were on screen before the lift, pictures and all — so the
      // frame after it is whole by construction. What this pins is the
      // other half: that the confirm let the float go. A resample
      // kept past its session paints the landing over whatever comes
      // next, the restored picture included — `ghost` ink where the
      // settled frame has none — and a picture that is let go cannot.
      //
      // A WARPED confirm, deliberately: a pure move has no resample image
      // to keep, so it could not catch a kept one.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 20,
          ty: 12,
          rotationDegrees: 0,
          sx: 1.5,
          sy: 1.5,
        ),
      );
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the warped preview to decode',
      );
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      await settle(tester);
      expect(env.history.undoCount, greaterThan(0), reason: 'no entry to undo');

      env.history.undo();
      await tester.pump();
      final afterUndo = await screenInkMask(tester);
      expect(
        floatPainters(tester, currentSurface(env.coordinator)),
        isEmpty,
        reason: 'a float is still mounted after the undo',
      );
      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsNothing,
        reason: 'a resample is still mounted after the undo',
      );

      await settle(tester);
      final settled = await screenInkMask(tester);
      final settledInk = settled.where((on) => on).length;
      final delta = inkDelta(afterUndo, settled);
      expect(settledInk, greaterThan(0), reason: 'the restored picture has ink');
      expect(
        delta.ghost,
        0,
        reason:
            '${delta.ghost} pixels of the landing are still drawn over the '
            'restored picture',
      );
      expect(
        delta.hole,
        lessThan((settledInk * 0.1).round()),
        reason:
            'the undo frame lost the picture: ${delta.hole} of $settledInk '
            'absent',
      );
    });

    testWidgets('Enter in the middle of a handle drag lands the picture on '
        'screen: the landed tiles ARE the confirm frame, window or not', (
      tester,
    ) async {
      // Mid-drag the preview resamples only the viewport's window of the
      // picture (ABI 26), and Enter can arrive while the drag is down. The
      // confirm recomputes the whole rect, so the decoded window is not
      // `identical`ly what lands — until 2026-09-11 a hold covered the base
      // with it, and from then until 2026-09-17 it was composed onto the
      // base's tiles as their stand-in. Nothing stands in now: the landed
      // tiles picture themselves inside the confirm frame's paint, and this
      // frame has to come out exact wherever the window reached, which is
      // everything on screen.
      //
      const big = CanvasSize(width: 1800, height: 1400);
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        canvasSize: big,
        // Past the 800×600 test viewport in both directions, so a window
        // really is smaller than the picture — and dense enough that the
        // viewport holds more inked tiles than the per-pixel path's four.
        sourceDabs: [
          for (var y = 100; y <= 1140; y += 80)
            for (var x = 100; x <= 1460; x += 80)
              dab(x.toDouble(), y.toDouble()),
        ],
        viewport: seedFromRender(tester, CanvasViewport()),
      );
      await settle(tester);

      // The top-left handle is the one on screen to grab.
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(
        origin + const Offset(100, 100),
      );
      await tester.pump();
      await gesture.moveTo(origin + const Offset(60, 55));
      await tester.pump();
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the drag-time resample to be shown',
      );
      final window = debugLastResampledFloat!.stamp!;
      expect(
        window.width,
        lessThan(1200),
        reason:
            'the decoded preview is the whole picture, not a window of it '
            '— bad premise',
      );

      // The frames the confirm lands in, behind its wait window (F-551).
      await stepBehind(tester, () async => env.commands.applyTransform());
      // The release changes nothing about the landing — the box closed
      // under it, and its release only lowers the drag flags — but it
      // does change the CHROME, and both captures have to be taken with
      // the same chrome to compare pictures.
      await gesture.up();
      await tester.pump();
      final atConfirm = await screenBytes(tester);
      expect(
        floatPainters(tester, currentSurface(env.coordinator)),
        isEmpty,
        reason: 'the landing is still being covered for',
      );

      await settle(tester);
      final settled = await screenBytes(tester);
      final settledInk = await screenInkMask(tester);
      // Anti-vacuity: more inked tiles on screen than the per-pixel path
      // paints in a frame, or a refused window would go unnoticed.
      final inkedTiles = <int>{};
      for (var i = 0; i < settledInk.length; i += 1) {
        if (settledInk[i]) {
          inkedTiles.add((i ~/ 800 ~/ 256) * 16 + (i % 800) ~/ 256);
        }
      }
      expect(
        inkedTiles.length,
        greaterThan(4),
        reason: 'the landing on screen fits the per-pixel budget — vacuous',
      );
      // Ink absent on the confirm frame is a hole (a tile nothing painted);
      // ink present where the settled frame has none is a ghost (a wrong
      // picture). A channel step or two on a resampled edge is the
      // composition's premultiplied rounding, which the parity sweep
      // bounds at two — neither of the other two is allowed at all.
      bool red(Uint8List px, int i) =>
          px[i] > 128 && px[i + 1] < 100 && px[i + 2] < 100;
      var hole = 0;
      var ghost = 0;
      var worst = 0;
      final where = <String>[];
      for (var i = 0; i < settled.length; i += 4) {
        final now = red(atConfirm, i);
        final later = red(settled, i);
        var pixelWorst = 0;
        for (var c = 0; c < 4; c += 1) {
          final delta = (atConfirm[i + c] - settled[i + c]).abs();
          if (delta > pixelWorst) pixelWorst = delta;
        }
        if (pixelWorst > worst) worst = pixelWorst;
        if (later && !now) hole += 1;
        if (now && !later) ghost += 1;
        if (pixelWorst > 2 && where.length < 12) {
          where.add('(${(i ~/ 4) % 800},${(i ~/ 4) ~/ 800}):$pixelWorst');
        }
      }
      expect(
        worst,
        lessThanOrEqualTo(2),
        reason:
            'a channel moved by $worst on the confirm frame: $hole pixels of '
            'the landing absent, $ghost pixels of ink that is not there — '
            'first at ${where.join(' ')}',
      );
    });

    testWidgets('a second drag on a pending float does not rebuild it — '
        'the same tiles, moved', (tester) async {
      // A rebuild is new tile objects with no picture, for the same pixels
      // — the F-68 family's raw material — and it re-materializes the whole
      // stamp. The float is materialized once per lift; a move is carried
      // by the draw offset, so the surface the second drag paints is the
      // surface the first one made.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      await dragOnLayer(tester, const Offset(300, 200), const Offset(340, 225));
      await tester.pump();
      final first = floatPainters(tester, currentSurface(env.coordinator));
      expect(first, hasLength(1), reason: 'no float after the first drag');

      await dragOnLayer(tester, const Offset(340, 225), const Offset(380, 250));
      await tester.pump();
      final second = floatPainters(tester, currentSurface(env.coordinator));
      expect(second, hasLength(1), reason: 'no float after the second drag');
      expect(
        identical(second.single.surface, first.single.surface),
        isTrue,
        reason:
            'the second drag rebuilt the float: new tile objects for the '
            'same pixels',
      );
    });

    testWidgets('🚨a second drag, inside the box the first one opened, '
        'carries the float\'s own pixels — no picture of them is uploaded, '
        'as none was for the first (a-drag-in-an-open-box-resamples-a-move)', (
      tester,
    ) async {
      await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      await dragOnLayer(tester, const Offset(300, 200), const Offset(340, 225));
      await dragOnLayer(tester, const Offset(340, 225), const Offset(380, 250));
      // A decode is real work on a real thread: lend it the time to land,
      // were one asked for.
      await lendBothClocks(
        tester,
        rounds: 50,
        beat: const Duration(milliseconds: 10),
      );

      final floats = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<SelectionFloatPainter>()
          .expand((painter) => painter.floats)
          .toList();
      expect(floats, hasLength(1), reason: '⛔fixture: one float');
      expect(
        (floats.single.surfaceOffset.x, floats.single.surfaceOffset.y),
        (80.0, 50.0),
        reason: '⛔fixture: the second drag moved it on, inside the box',
      );
      expect(floats.single.resampled, isNull);
    });

    testWidgets('🚨a move typed in halves shows the float where it lands — '
        'no pixel stands at a half, and the landing rounds '
        '(a-drag-in-an-open-box-resamples-a-move)', (tester) async {
      // Read off the cel and the float, not off the screen: the screen
      // carries the box's chrome while the float is held, and not after.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      final before = bitmapSurfaceContentBounds(
        currentSurface(env.coordinator),
      )!;
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(tx: 40.5, ty: 25.5),
      );
      await settle(tester);
      final float = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<SelectionFloatPainter>()
          .expand((painter) => painter.floats)
          .single;
      expect(
        float.resampled,
        isNull,
        reason: 'a typed move shows no resample either',
      );
      final held = bitmapSurfaceContentBounds(float.surface!.surface)!;
      final carried = (
        held.left + float.surfaceOffset.x,
        held.top + float.surfaceOffset.y,
      );

      await windowBehind(tester, () async => env.commands.applyTransform());
      await settle(tester);
      final landed = bitmapSurfaceContentBounds(
        currentSurface(env.coordinator),
      )!;

      expect(
        (landed.left, landed.top),
        isNot((before.left, before.top)),
        reason: '⛔CONTROL: the confirm moved the picture',
      );
      expect(
        carried,
        (landed.left.toDouble(), landed.top.toDouble()),
        reason: 'what floats is where it lands',
      );
    });

    testWidgets('a SHRINK confirms and settles to the cel: nothing on screen '
        'where the cel has nothing', (tester) async {
      // 유저 2026-09-11 (F-68 ③, hands-on on Windows debug AND iPad
      // release): 「축소시 변형툴 밖의 이전그림 위치에 그림 생기는건 여전히
      // 존재. 펜으로 바꿔서 그부분 그리려하면 정상적으로 사라짐. 진짜
      // 보이는거만 문제인듯.」 Every other pin in this group compares the
      // confirm frame to the SETTLED frame, and if the settled frame is
      // itself wrong they agree with each other and say nothing. This one
      // holds the settled screen against the CEL.
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        sourceDabs: widePicture,
      );
      await settle(tester);
      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 0,
          sx: 0.5,
          sy: 0.5,
        ),
      );
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the warped preview to decode',
      );
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      await settle(tester);

      final origin = tester.getTopLeft(find.byKey(layerKey));
      final screen = await screenInkMask(tester);
      final surface = currentSurface(env.coordinator);
      var truthInk = 0;
      var ghost = 0;
      var hole = 0;
      final where = <String>[];
      for (var y = 0; y < 600; y += 1) {
        for (var x = 0; x < 800; x += 1) {
          final cx = x - origin.dx.round();
          final cy = y - origin.dy.round();
          final rgba = cx < 0 || cy < 0
              ? 0
              : (surfaceRgbaInPlace(surface, cx, cy) ?? 0);
          final ink = ((rgba >> 24) & 0xff) != 0;
          final shown = screen[y * 800 + x];
          if (ink) truthInk += 1;
          if (shown && !ink) {
            ghost += 1;
            if (where.length < 8) where.add('($x,$y)');
          }
          if (ink && !shown) hole += 1;
        }
      }
      expect(truthInk, greaterThan(0), reason: 'the landing has no ink');
      expect(
        ghost,
        0,
        reason:
            '$ghost pixels of ink on the settled screen where the cel has '
            'none (hole $hole of $truthInk) — first at ${where.join(' ')}',
      );
    });

    testWidgets('🚨the confirm frame IS the settled truth, byte for byte — '
        'and the float the user saw is within a channel step of it', (
      tester,
    ) async {
      // 유저 절대규칙 2026-09-17: 「보이는 중이랑 결과랑 절대로 다르면 안 되」.
      // The question a USER has: on the frame my edit lands, does the
      // picture change under me? Until 2026-09-17 the confirm frame was a
      // composed stand-in (N4 ②: srcOver of the float over the base, up to
      // two channel steps from the commit, one on this fixture) and the
      // truth arrived a decode round later. The landing's tiles picture
      // themselves inside the paint that lands them now, so the confirm
      // frame is measured against the settled truth and must BE it.
      //
      // ⚠️ THE FIXTURE IS THE WHOLE TEST. Every other confirm test here
      // lifts the WHOLE picture with hard opaque dabs, and that is exact by
      // construction: srcOver of an opaque source is exact. So none of
      // them has ever exercised a blend. This one lifts a SUB-REGION of a
      // soft, semi-transparent picture and drops it back on top of the
      // rest, which is the only shape where the float's GPU blend and the
      // commit's kernel can disagree at all — and the anti-vacuity
      // assertion below fails if a future change makes it stop blending.
      final env = await pumpSelectionPanel(tester, sourceDabs: blendedPicture);
      await dragOnLayer(tester, const Offset(120, 120), const Offset(430, 380));
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(250, 220), const Offset(286, 249));
      await settle(tester);

      final live = await screenBytes(tester);
      env.commands.confirmPendingMove();
      await tester.pump();
      final atConfirm = await screenBytes(tester);
      await settle(tester);
      final settled = await screenBytes(tester);

      // ⚠️ The ants and the confirm button vanish AT the confirm, so a
      // whole-panel diff of live-vs-confirm is dominated by chrome —
      // measured 2105 pixels at a full 255. A pixel counts as chrome when
      // live disagrees with SETTLED by more than a rounding step, since
      // the settled frame has no chrome.
      var chrome = 0;
      var vsScreen = 0;
      var vsScreenWorst = 0;
      var vsTruth = 0;
      var vsTruthWorst = 0;
      for (var i = 0; i < settled.length; i += 4) {
        var liveVsSettled = 0;
        var liveVsConfirm = 0;
        var confirmVsSettled = 0;
        for (var c = 0; c < 4; c += 1) {
          final a = (live[i + c] - settled[i + c]).abs();
          final b = (live[i + c] - atConfirm[i + c]).abs();
          final d = (atConfirm[i + c] - settled[i + c]).abs();
          if (a > liveVsSettled) liveVsSettled = a;
          if (b > liveVsConfirm) liveVsConfirm = b;
          if (d > confirmVsSettled) confirmVsSettled = d;
        }
        if (confirmVsSettled > 0) {
          vsTruth += 1;
          if (confirmVsSettled > vsTruthWorst) {
            vsTruthWorst = confirmVsSettled;
          }
        }
        if (liveVsSettled > 1) {
          chrome += 1;
          continue;
        }
        if (liveVsConfirm > 0) {
          vsScreen += 1;
          if (liveVsConfirm > vsScreenWorst) vsScreenWorst = liveVsConfirm;
        }
      }

      // ANTI-VACUITY. The float the user was looking at is the GPU's blend
      // and the landing is the commit kernel's: if no pixel differed
      // between them the landing never blended, and the judgement below
      // would be a statement about nothing.
      expect(
        vsScreen,
        greaterThan(500),
        reason:
            'only $vsScreen pixels differ between the float and the landing '
            '— the landing is not blending, so this measures nothing',
      );
      expect(
        chrome,
        greaterThan(0),
        reason: 'no chrome was masked — the session was not pending',
      );

      // THE JUDGEMENT. The confirm frame is the result: not one byte of it
      // moves when the frame settles.
      // ⛔Mutation: stand anything in for a landed tile (its predecessor's
      // picture, a composition, a blank) → this frame is not the truth.
      expect(
        vsTruth,
        0,
        reason:
            '$vsTruth pixels of the confirm frame differ from the settled '
            'truth (worst channel $vsTruthWorst) — a frame that is not the '
            'result',
      );
      // And the float preview the user confirmed is within one channel step
      // of what landed (the GPU blends premultiplied operands, the kernel
      // blends straight and premultiplies once).
      expect(
        vsScreenWorst,
        lessThanOrEqualTo(1),
        reason:
            'the confirm frame moved the picture under the user by '
            '$vsScreenWorst channel steps on $vsScreen pixels',
      );
    });

    testWidgets('a resample the confirm overtook is NOT held — an absent '
        'picture beats a wrong one', (tester) async {
      // `_resampledFloatImage` is deliberately the last COMPLETED
      // resample, while the confirm recomputes synchronously when the warp
      // changed since. Holding it unconditionally would paint the earlier
      // transform state over the landing for the whole hold. The keep is
      // gated on the image being `identical`ly the dab that landed.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();

      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 0,
          sx: 1.4,
          sy: 1.4,
        ),
      );
      await pumpUntil(
        tester,
        () => resampledPreviewIsUp(tester),
        reason: 'the warped preview to decode',
      );
      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsOneWidget,
        reason: 'the 1.4 preview decoded — bad premise otherwise',
      );

      // Change the warp and confirm WITHOUT letting the new decode land:
      // the image on hand is now the 1.4 picture, the landing is 2.4.
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 0,
          sx: 2.4,
          sy: 2.4,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsNothing,
        reason: 'a stale resample was held over the landing',
      );
      // And nothing is built to stand in its place: the session ends on
      // the confirm, so a float surface built here would be new tiles with
      // no picture — measured 20 tiles, 0 decoded, contributing zero
      // pixels — after re-materialising the whole warped stamp to make it.
      final committed = env.coordinator.currentSurfaceOf(
        env.coordinator.activeFrameKey,
      );
      final floats = tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((paint) => paint.painter)
          .whereType<BitmapSurfacePainter>()
          .where((painter) => !identical(painter.surface, committed));
      expect(
        floats,
        isEmpty,
        reason:
            'a float was built for a session that is over: it cannot paint, '
            'and making it costs a full re-materialisation of the stamp',
      );
    });

    testWidgets('Ctrl+Z over an open transform box folds it in rather than '
        'wedging the box', (tester) async {
      // The third caller with the button's old wiring, and the one that
      // hurt most: `home_page.dart` binds `confirmPendingMove` to
      // `HistoryManager.onBeforeUndoRedo`, which every undo runs
      // unconditionally. Bare, it landed the UNWARPED lift as a fresh
      // entry that the same Ctrl+Z then popped — the keypress consumed
      // itself — and left the box open with `_transform` still set and no
      // float, which wedges the next Ctrl+T against its own guard. Escape
      // was the only way out.
      final env = await pumpSelectionPanel(tester);
      env.history.onBeforeUndoRedo = env.commands.confirmPendingMove;
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      await tester.pump();

      env.history.undo();
      await tester.pump();

      expect(
        env.commands.transformActive,
        isFalse,
        reason: 'the box was left open with no float — Ctrl+T is now wedged',
      );
      // And the session can be reopened, which is what "wedged" cost.
      env.commands.beginTransform();
      await tester.pump();
      expect(env.commands.transformActive, isTrue);
    });

    /// 🚨★★★**④THE ANCHOR IS A CROSS THE USER DRAGS, AND THE ROTATION
    /// HAPPENS THERE.**
    ///
    /// 🗣️유저 2026-09-20: 「tvp도 클튜도 **앵커포인트 별도로 둘수있어.
    /// 기본값은 중심**인데, 그걸 **유저가 드래그해서 움직이는방식** …
    /// **앵커포인트는 회전시 앵커를 기준으로 회전**해」.
    testWidgets('④the ROTATION turns about the cross, wherever it was '
        'dragged to', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);

      // Box (20,20)-(70,70), so the cross starts on (45,45). Drag it to
      // (35,35) and turn a quarter.
      await dragOnLayer(tester, const Offset(45, 45), const Offset(35, 35));
      expect(env.commands.transformValues?.anchorX, closeTo(-10, 1e-9));
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 90,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      // The stroke runs 30..60 down the diagonal. Turned 90° about
      // (35,35) its near end lands on (40,30); about the box centre it
      // would have landed on (60,30) instead — same row, so one witness
      // pair settles which centre ran.
      expect(
        inkAt(env.coordinator, 40, 30),
        isNonZero,
        reason: 'the quarter turn went round the cross at (35,35)',
      );
      expect(
        inkAt(env.coordinator, 60, 30),
        0,
        reason: '⛔and NOT round the box centre — that is the whole feature',
      );
    });

    testWidgets('④the cross moves by the HAND\'S delta and nothing stops it '
        'leaving the box', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      expect(
        env.commands.transformValues,
        isNull,
        reason: 'fixture premise: no session yet, so the cross is at rest',
      );

      // Press 3px off the centre, then travel 50. F-127's law: the thing
      // moves as far as the hand did, so this is 50 and not the 53 that
      // putting the cross under the pointer would give.
      await dragOnLayer(tester, const Offset(48, 48), const Offset(98, 98));
      expect(env.commands.transformValues?.anchorX, closeTo(50, 1e-9));
      expect(env.commands.transformValues?.anchorY, closeTo(50, 1e-9));
      expect(
        env.commands.transformValues?.sx,
        1,
        reason: '⛔and it is not a scale — grabbing the cross moves nothing '
            'but the cross',
      );
      // (45,45) + (50,50) = (95,95), which is outside a box that still
      // runs (20,20)-(70,70). 유저: 「그림이 바깥으로 나가던 뭐던 쓸데없어」.
    });

    testWidgets('⛔typing X does NOT put the cross back in the middle', (
      tester,
    ) async {
      // The reason the anchor has its own verb: a setter that carried all
      // six would reset the cross every time the user typed an X.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(45, 45), const Offset(65, 55));
      expect(env.commands.transformValues?.anchorX, closeTo(20, 1e-9));

      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 5,
          ty: 0,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      expect(env.commands.transformValues?.tx, 5);
      expect(
        env.commands.transformValues?.anchorX,
        closeTo(20, 1e-9),
        reason: '⛔the cross stayed where it was put',
      );
      expect(env.commands.transformValues?.anchorY, closeTo(10, 1e-9));
    });

    /// 🚨★★★**①확대의 기준은 상자의 중심이고, 그게 기본값이다.**
    ///
    /// 🗣️유저 2026-09-22: 「**확대/축소의 기준점은 항상 상자의 중심**이야 …
    /// 일반변형에서 꼭짓점 이동하면 **그림 자체가 중심점 기준으로 커져** …
    /// 지금 **반대쪽 꼭짓점 그대로 두고 현재 꼭짓점만 키우는게 클튜방식**
    /// 이야. 그래서 **tvp방식인 전체 크게하도록** … 그걸 **수정자가아니라
    /// 일반 로직으로 적용**하고」.
    ///
    /// ↩️This pin and the Alt one below TRADED PLACES on 09-22: the anchor
    /// used to be a persistent setting defaulting to the opposite corner,
    /// with Alt inverting it for one drag.
    testWidgets('a corner drag scales about the box CENTER: the '
        'pixels RESAMPLE into the scaled footprint', (tester) async {
      final env = await pumpSelectionPanel(tester);
      // Selection box (20,20)..(70,70): pivot (45,45), BR handle at (70,70).
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();

      // Drag BR to (95,95): 2× about the box centre (45,45).
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      // Dab centers map through q = 45 + 2·(p − 45):
      // (30,30)→(15,15), (45,45) fixed, (60,60)→(75,75).
      expect(inkAt(env.coordinator, 15, 15), isNonZero);
      expect(inkAt(env.coordinator, 45, 45), isNonZero);
      expect(inkAt(env.coordinator, 75, 75), isNonZero);
    });

    /// 🚨★★★**②수정자를 쥐면 클튜식 — 반대 꼭짓점이 고정된다.**
    ///
    /// ⚠️Held BEFORE the press, which is one of the modifier's two moments
    /// (유저: 「**편집전에 수정자를 입력한 채로 변형하면 처음부터 수정자
    /// 적용**」). The other one — arriving mid-drag — is pinned by the
    /// finger test, because the finger is the same modifier's other
    /// entrance.
    testWidgets('Alt anchors the OPPOSITE CORNER; Escape reverts a fresh '
        'Ctrl+T lift byte-exactly', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();

      // Alt+drag BR (70,70)→(95,95): 1.5× about the held TL corner (20,20).
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      // q = 20 + 1.5·(p − 20): (30,30)→(35,35), (45,45)→(57.5,57.5),
      // (60,60)→(80,80).
      expect(inkAt(env.coordinator, 35, 35), isNonZero);
      expect(inkAt(env.coordinator, 57, 57), isNonZero);
      expect(inkAt(env.coordinator, 80, 80), isNonZero);
      expect(
        inkAt(env.coordinator, 15, 15),
        0,
        reason:
            '⛔and the far side did NOT come out to meet it — that is the '
            'whole difference from the centre, and only a negative witness '
            'can see it (the centre-anchored footprint CONTAINS this one)',
      );
      final afterFirst = currentSurface(env.coordinator);

      // A second session cancelled with Escape leaves no trace: the
      // fresh lift it opened reverts whole.
      env.commands.beginTransform();
      await tester.pump();
      await dragOnLayer(tester, const Offset(46, 46), const Offset(60, 60));
      env.commands.cancelTransform();
      await tester.pump();
      expect(env.commands.transformActive, isFalse);
      expect(
        identical(currentSurface(env.coordinator), afterFirst),
        isTrue,
        reason: 'Escape restores the pre-Ctrl+T surface by reference',
      );
    });

    testWidgets('Escape with the handle still DOWN closes the box for good '
        '— the rest of the drag reopens nothing', (tester) async {
      // The box outlives a handle drag (Enter/Escape close it, not the
      // release), so a drag can outlive its box. `_clearTransform` used to
      // stop the leftover drag by nulling its five fields from outside;
      // once those fields moved onto the drag object, the fact that stops
      // it is the box being gone — and nothing measured that either way.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();
      expect(env.commands.transformActive, isTrue);

      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(origin + const Offset(20, 20));
      await tester.pump();
      await gesture.moveTo(origin + const Offset(30, 30));
      await tester.pump();
      expect(
        env.commands.transformActive,
        isTrue,
        reason: 'precondition: the top-left handle drag is live',
      );

      env.commands.cancelTransform();
      await tester.pump();
      expect(env.commands.transformActive, isFalse, reason: 'Escape closed it');

      // The hand keeps going, and then comes off.
      await gesture.moveTo(origin + const Offset(50, 50));
      await tester.pump();
      expect(
        env.commands.transformActive,
        isFalse,
        reason: 'a scale solved from the drag\'s captured affine would put '
            'the box back up under a session the user has already cancelled',
      );
      await gesture.up();
      await tester.pump();
      expect(env.commands.transformActive, isFalse);
      expect(env.commands.movePending, isFalse);
    });

    testWidgets('R17-U 핸들 상시: with the MOVE tool a corner drag scales '
        'WITHOUT Ctrl+T — the grab itself opens the session', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      expect(env.commands.transformActive, isFalse);

      // Grab the BR corner handle of the ALWAYS-ON box and drag to
      // (95,95): 2× about the box centre (45,45).
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      expect(
        env.commands.transformActive,
        isTrue,
        reason: 'the handle grab promoted the implicit box into a session',
      );

      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      expect(inkAt(env.coordinator, 15, 15), isNonZero);
      expect(inkAt(env.coordinator, 75, 75), isNonZero);
    });

    testWidgets('일반변형 follows the hand off the diagonal: the uniform '
        'scale is the PROJECTION, not the larger axis', (tester) async {
      // The test above drags exactly along the diagonal, where every rule
      // for picking one scale from two agrees. This one does not, which is
      // the only way to see which rule is running.
      //
      // Box (20,20)-(70,70), centred on (45,45). Grabbing BR and pulling
      // it sideways to (95,70) asks for 2.0× on x and 1.0× on y:
      //
      //   max(|sx|,|sy|)  → 2.0×, so the stroke's far end (60,60) lands
      //                     at 45 + 15·2.0 = 75 — past the pointer on the
      //                     axis the hand never moved along.
      //   projection      → (50·25 + 25·25)/(25²+25²) = 1.5×, so it
      //                     lands at 45 + 15·1.5 = 67.5.
      //
      // Following the hand is also 1.78× fewer pixels to resample here,
      // which is the whole reason the rule changed.
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);

      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 70));
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      expect(
        inkAt(env.coordinator, 68, 68),
        isNonZero,
        reason: 'the far end landed at the projected 1.5×',
      );
      expect(
        inkAt(env.coordinator, 75, 75),
        0,
        reason:
            'and NOT at the 2.0× the larger-axis rule would have given — '
            'that is the box outrunning the hand',
      );
    });

    testWidgets('numeric transform input (tool settings) applies through '
        'the selection channel', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);

      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 10,
          ty: 5,
          rotationDegrees: 0,
          sx: 1,
          sy: 1,
        ),
      );
      await tester.pump();
      expect(env.commands.transformActive, isTrue);
      expect(env.commands.transformValues?.tx, 10);

      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();
      expect(inkAt(env.coordinator, 40, 35), isNonZero);
      expect(inkAt(env.coordinator, 28, 28), 0);
    });

    testWidgets('the rotate knob turns the selection about its center: '
        'only the shape\'s PIXELS rotate, unlifted content stays', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      // Lower box (20,40)..(70,90): dabs (45,45) and (60,60) lift; the
      // (30,30) dab's pixels sit above the region and stay in the base.
      await dragOnLayer(tester, const Offset(20, 40), const Offset(70, 90));
      expect(env.commands.hasSelection, isTrue);
      env.commands.beginTransform();
      await tester.pump();

      // Knob sits 28px above the top edge midpoint (45,40) → (45,12).
      // Sweep to angle 0° about the center (45,65): +90° rotation.
      await dragOnLayer(tester, const Offset(45, 12), const Offset(90, 65));
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      // R90 about (45,65): (45,45)→(65,65), (60,60)→(50,80).
      expect(inkAt(env.coordinator, 65, 65), isNonZero);
      expect(inkAt(env.coordinator, 50, 80), isNonZero);
      expect(
        inkAt(env.coordinator, 30, 30),
        isNonZero,
        reason: 'the unlifted pixels never move',
      );
      expect(inkAt(env.coordinator, 45, 45), 0, reason: 'origin rotated away');
    });
  });

  testWidgets('the lasso tool selects with a freehand region', (tester) async {
    final env = await pumpSelectionPanel(
      tester,
      shapeKind: CanvasShapeKind.lasso,
    );

    // A rough triangle around the stroke.
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final gesture = await tester.startGesture(origin + const Offset(10, 10));
    await tester.pump();
    for (final point in const [
      Offset(90, 10),
      Offset(90, 90),
      Offset(10, 90),
    ]) {
      await gesture.moveTo(origin + point);
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    expect(env.commands.hasSelection, isTrue);
    // A move drag lifts the lasso region's pixels into a pending session;
    // the confirm lands them moved (+20,0) — the raster is the record.
    // ↩️It was a (+2,0) arrow-key nudge until the nudge went (F-86, 유저
    // 2026-09-12: 「기능부터 잔존코드 싹 삭제」).
    await env.setTool(CanvasTool.move);
    // ⚠️(30,30), well clear of the anchor cross at the lasso's centre
    // (50,50; R5). The DELTA is what this pin is about.
    await dragOnLayer(tester, const Offset(30, 30), const Offset(50, 30));
    env.commands.confirmPendingMove();
    await tester.pump();
    expect(inkAt(env.coordinator, 50, 30), isNonZero);
    expect(inkAt(env.coordinator, 30, 30), 0);
  });

  testWidgets(
    'H56: a lasso traces every point the OS merged into a move, as the '
    'same points moved one by one',
    (tester) async {
      // Each move a list of the points the OS saw of its message — the
      // newest its own — paired as the door pairs a datum.
      Future<CanvasSelectionRegion?> lasso(List<List<Offset>> moves) async {
        final env = await pumpSelectionPanel(
          tester,
          shapeKind: CanvasShapeKind.lasso,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        await dragThroughMergedMoves(tester, origin + const Offset(10, 10), [
          for (final points in moves) [
            for (final point in points) origin + point,
          ],
        ]);
        return env.commands.region;
      }

      final merged = await lasso([
        [const Offset(90, 10), const Offset(90, 90), const Offset(10, 90)],
      ]);
      final apart = await lasso([
        [const Offset(90, 10)],
        [const Offset(90, 90)],
        [const Offset(10, 90)],
      ]);

      expect(merged, isNotNull);
      expect(merged, apart);
    },
  );

  testWidgets(
    'the points the OS merged into the LIFT are the lasso\'s last stretch, '
    'as a stroke\'s (card every-path-takes-every-point-the-os-saw ⓐ⑦)',
    (tester) async {
      Future<CanvasSelectionRegion?> lasso(
        List<List<Offset>> moves, {
        List<Offset> lift = const [],
      }) async {
        final env = await pumpSelectionPanel(
          tester,
          shapeKind: CanvasShapeKind.lasso,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        await dragThroughMergedMoves(
          tester,
          origin + const Offset(10, 10),
          [
            for (final points in moves) [
              for (final point in points) origin + point,
            ],
          ],
          lift: [for (final point in lift) origin + point],
        );
        return env.commands.region;
      }

      // The lift's own point is where the hand left, as a stroke's is: the
      // stretch is the points before it.
      final merged = await lasso(
        [
          [const Offset(90, 10)],
        ],
        lift: [
          const Offset(90, 90),
          const Offset(10, 90),
          const Offset(10, 90),
        ],
      );
      final apart = await lasso([
        [const Offset(90, 10)],
        [const Offset(90, 90)],
        [const Offset(10, 90)],
      ]);

      expect(apart, isNotNull);
      expect(merged, apart);
    },
  );

  testWidgets('the ellipse shape drags out a round region, not a box', (
    tester,
  ) async {
    // The wiring, not the geometry: the shape kind has to reach the drag
    // surface and pick the other factory. A box drag that came back square
    // would pass every pure-function test next door.
    final env = await pumpSelectionPanel(
      tester,
      shapeKind: CanvasShapeKind.ellipse,
    );
    await dragOnLayer(tester, const Offset(10, 10), const Offset(90, 90));

    final region = env.commands.region!;
    expect(
      region.containsPoint(CanvasPoint(x: 50, y: 50)),
      isTrue,
      reason: 'the middle is inside',
    );
    expect(
      region.containsPoint(CanvasPoint(x: 13, y: 13)),
      isFalse,
      reason: 'the box corner is not — that is what makes it an ellipse',
    );
  });

  // 🗣️I-190-Q3 (유저 2026-12-04): 「정다각형 타일 + 꼭짓점 수(3 이상)」.
  testWidgets('the regular polygon drags out as many corners as its tile '
      'counts — the count reaches the drag', (tester) async {
    // A triangle in the box (10,10)–(90,90): its top (50,10), its foot
    // along y = 70 — so (50,85) is in the box and the ellipse, not in it.
    final env = await pumpSelectionPanel(
      tester,
      shapeKind: CanvasShapeKind.regularPolygon,
    );
    env.brush.value = env.brush.value.copyWith(polygonCorners: 3);
    await tester.pump();
    await dragOnLayer(tester, const Offset(10, 10), const Offset(90, 90));

    final region = env.commands.region!;
    expect(region.containsPoint(CanvasPoint(x: 50, y: 50)), isTrue);
    expect(region.containsPoint(CanvasPoint(x: 50, y: 85)), isFalse);
    expect(region.containsPoint(CanvasPoint(x: 13, y: 13)), isFalse);
    expect(
      region.containsPoint(CanvasPoint(x: 50, y: 75)),
      isFalse,
      reason: 'below its foot — where a square or a pentagon would hold it',
    );
  });

  testWidgets('the shape fill paints the outline and leaves the selection '
      'alone', (tester) async {
    // The verb, end to end. 유저 확정: 잘라내기와 같은 법 — filling a shape
    // you drew is not choosing it, so no region is created and Ctrl+Z
    // undoes the FILL rather than a marquee nobody asked for.
    final env = await pumpSelectionPanel(tester, tool: CanvasTool.fillShape);
    expect(inkAt(env.coordinator, 70, 70), 0, reason: 'blank to begin with');

    await dragOnLayer(tester, const Offset(60, 60), const Offset(90, 90));
    await tester.pump();

    expect(inkAt(env.coordinator, 70, 70), isNonZero, reason: 'it painted');
    expect(
      env.commands.region,
      isNull,
      reason: 'and made no selection doing it',
    );
  });

  testWidgets('a shape fill on the erase blend REMOVES ink', (tester) async {
    // 유저 확정 ③: erase is in the blend list, which makes the shapes into
    // an eraser. Asserted on the raster, not on a flag: erase is carried
    // per DAB and not by the blend mode at commit, so a fill handed only
    // `blendMode: erase` takes the plain path and paints the region. That
    // is exactly what this file caught.
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.fillShape,
      blendMode: BrushBlendMode.erase,
    );
    expect(inkAt(env.coordinator, 45, 45), isNonZero, reason: 'ink to erase');

    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    await tester.pump();

    expect(inkAt(env.coordinator, 45, 45), 0, reason: 'the ink is gone');
  });

  group('the shape tool (I-69)', () {
    // 유저 2026-10-04: 「브러시 상태를 그대로 사용해서 도형그림 … 그냥 진짜
    // 브러시랑 똑같이 래스터라이즈되있는 도형」 — the verb, end to end. The
    // fixture's own ink sits at 30..60; these draw clear of it.
    testWidgets('draws the traced rectangle as ONE stroke of the brush — its '
        'outline and not its inside — and leaves the selection alone', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.shape);
      final before = env.history.undoCount;
      expect(inkAt(env.coordinator, 150, 100), 0, reason: 'blank to begin with');

      await dragOnLayer(tester, const Offset(100, 100), const Offset(200, 180));
      await tester.pump();

      expect(inkAt(env.coordinator, 150, 100), isNonZero, reason: 'the top');
      expect(inkAt(env.coordinator, 100, 140), isNonZero, reason: 'the left');
      expect(inkAt(env.coordinator, 200, 140), isNonZero, reason: 'the right');
      expect(inkAt(env.coordinator, 150, 180), isNonZero, reason: 'the bottom');
      expect(
        inkAt(env.coordinator, 150, 140),
        0,
        reason: 'a shape drawn is its line: nothing is filled in',
      );
      expect(env.commands.region, isNull, reason: 'drawing is not selecting');
      expect(
        env.history.undoCount,
        before + 1,
        reason: 'one stroke, one step back',
      );

      env.history.undo();
      await tester.pump();
      expect(inkAt(env.coordinator, 150, 100), 0, reason: 'and it goes whole');
      expect(inkAt(env.coordinator, 100, 140), 0);
    });

    testWidgets('a line is drawn from one end to the other, and nothing '
        'beside it', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.shape,
        shapeKind: CanvasShapeKind.line,
      );

      await dragOnLayer(tester, const Offset(100, 200), const Offset(220, 200));
      await tester.pump();

      expect(inkAt(env.coordinator, 104, 200), isNonZero, reason: 'one end');
      expect(inkAt(env.coordinator, 160, 200), isNonZero, reason: 'between');
      expect(inkAt(env.coordinator, 216, 200), isNonZero, reason: 'the other');
      expect(inkAt(env.coordinator, 160, 230), 0);
      expect(env.commands.region, isNull);
    });

    testWidgets('an ellipse is drawn round the box it was dragged in', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.shape,
        shapeKind: CanvasShapeKind.ellipse,
      );

      await dragOnLayer(tester, const Offset(300, 100), const Offset(400, 180));
      await tester.pump();

      expect(inkAt(env.coordinator, 350, 100), isNonZero, reason: 'the top');
      expect(inkAt(env.coordinator, 300, 140), isNonZero, reason: 'the left');
      expect(inkAt(env.coordinator, 350, 140), 0, reason: 'not its inside');
      expect(
        inkAt(env.coordinator, 303, 103),
        0,
        reason: 'nor the corner of its box — that is what makes it round',
      );
    });

    testWidgets('a click draws nothing and leaves nothing to undo', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.shape);
      final before = env.history.undoCount;

      await tapOnLayer(tester, const Offset(150, 150));
      await tester.pump();

      expect(inkAt(env.coordinator, 150, 150), 0);
      expect(env.history.undoCount, before);
    });

    // 유저 2026-10-04: 「도형도구의 합성모드가 독립적으로 존재」 — and erase is
    // in the blend list, which makes a shape an eraser the way it makes the
    // shape fill one. On the raster, for the shape fill's reason: erase is
    // carried per dab.
    testWidgets('a shape drawn on the erase blend REMOVES ink', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.shape,
        shapeKind: CanvasShapeKind.line,
        blendMode: BrushBlendMode.erase,
      );
      expect(inkAt(env.coordinator, 45, 45), isNonZero, reason: 'ink to erase');

      await dragOnLayer(tester, const Offset(20, 45), const Offset(70, 45));
      await tester.pump();

      expect(inkAt(env.coordinator, 45, 45), 0, reason: 'the ink is gone');
    });

    // 유저 답 I-69-Q7 메모 (2026-10-08): 「새 도형도구에서도 선/채움을 고르는
    // 줄을 넣음. 즉 두곳에 존재하지만 승인. 법만 최대한 하나로 통일」 · Q9:
    // 「채움은 타입과 무관하다」.
    group('「채움」', () {
      // The fixture's fill tool lays an exact shape with a hard edge at
      // full opacity (the harness's own `shapeFillDabsFor`).
      const exactFill = ShapeToolOptions(
        part: ShapePart.fill,
        antiAlias: false,
      );

      testWidgets('🚨lays the traced shape\'s INSIDE as one area, in one '
          'step — pixel for pixel what the fill tool\'s shape fill lays', (
        tester,
      ) async {
        const probes = [
          (150, 140),
          (101, 101),
          (199, 179),
          (100, 100),
          (200, 180),
          (150, 99),
          (150, 181),
          (90, 140),
          (210, 140),
        ];
        Future<List<int>> laidBy(
          CanvasTool tool,
          ShapeToolOptions options,
        ) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: tool,
            shapeOptions: options,
          );
          final before = env.history.undoCount;
          await dragOnLayer(
            tester,
            const Offset(100, 100),
            const Offset(200, 180),
          );
          await tester.pump();
          expect(env.history.undoCount, before + 1, reason: '$tool: one step');
          expect(env.commands.region, isNull, reason: 'nothing is selected');
          return [for (final (x, y) in probes) inkAt(env.coordinator, x, y)];
        }

        final byTheShapeTool = await laidBy(CanvasTool.shape, exactFill);
        expect(byTheShapeTool.first, isNonZero, reason: 'the middle is filled');
        expect(byTheShapeTool.last, 0, reason: 'and nothing outside it');

        final byTheFillTool = await laidBy(
          CanvasTool.fillShape,
          const ShapeToolOptions(),
        );
        expect(byTheShapeTool, byTheFillTool);
      });

      testWidgets('🚨at the tool\'s OWN opacity — the brush\'s is not read', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: exactFill.copyWith(opacity: 0.5),
        );

        await dragOnLayer(tester, const Offset(100, 100), const Offset(200, 180));
        await tester.pump();

        final alpha = inkAt(env.coordinator, 150, 140) & 0xFF;
        expect(
          alpha,
          inInclusiveRange(126, 129),
          reason: 'half: the brush in hand is at full opacity',
        );
      });

      testWidgets('with the edge switch off every pixel is in or out; with '
          'it on the edge is smoothed', (tester) async {
        Future<int> partlyCovered(bool antiAlias) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: CanvasTool.shape,
            shapeKind: CanvasShapeKind.ellipse,
            shapeOptions: exactFill.copyWith(antiAlias: antiAlias),
          );
          await dragOnLayer(
            tester,
            const Offset(300, 100),
            const Offset(400, 180),
          );
          await tester.pump();
          var partly = 0;
          for (var x = 295; x <= 405; x += 1) {
            for (var y = 95; y <= 185; y += 1) {
              final alpha = inkAt(env.coordinator, x, y) & 0xFF;
              if (alpha != 0 && alpha != 0xFF) {
                partly += 1;
              }
            }
          }
          expect(
            inkAt(env.coordinator, 350, 140) & 0xFF,
            0xFF,
            reason: 'the middle of the ellipse is filled either way',
          );
          return partly;
        }

        expect(await partlyCovered(false), 0);
        expect(await partlyCovered(true), greaterThan(0));
      });

      testWidgets('on the erase blend it clears the area', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          blendMode: BrushBlendMode.erase,
          shapeOptions: exactFill,
        );
        expect(inkAt(env.coordinator, 45, 45), isNonZero, reason: 'ink');

        await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
        await tester.pump();

        expect(inkAt(env.coordinator, 45, 45), 0, reason: 'the ink is gone');
      });

      testWidgets('🚨a line has no inside: under the line tile the tool '
          'draws the line, whatever was chosen', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: exactFill,
        );

        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(220, 200),
        );
        await tester.pump();

        expect(inkAt(env.coordinator, 160, 200), isNonZero, reason: 'the line');
        expect(inkAt(env.coordinator, 160, 230), 0);
      });

      // a-marquee-on-a-posed-row, for an area as for a stroke.
      testWidgets('on a posed row it fills the artwork its trace shows', (
        tester,
      ) async {
        const size = BrushCanvasFixture.canvasSize;
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: exactFill,
          placement: (
            pose: TransformPose(
              center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
            ),
            anchorPoint: null,
          ),
        );

        await dragOnLayer(
          tester,
          const Offset(200, 100),
          const Offset(300, 180),
        );
        await tester.pump();

        expect(
          inkAt(env.coordinator, 150, 140),
          isNonZero,
          reason: 'the canvas box (200..300) shows artwork (100..200)',
        );
        expect(inkAt(env.coordinator, 250, 140), 0);
      });
    });

    // 유저 답 I-69-Q8 (2026-10-08): 「둘 다 (설정에 「모서리: 각지게 | 둥글게」)」
    // · 「일반은 브러시랑 전혀 관계없는 독립적인것임」.
    group('「일반」', () {
      // Ten wide and hard-edged: a pixel is the line's or it is not. A
      // trace through (x, y) covers the pixels five either side of it —
      // x - 5 to x + 4.
      const plain = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );

      testWidgets('🚨a rectangle is a ring of the tool\'s OWN width whose '
          'corners are corners — one area, in one step', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: plain,
        );
        final ink = env.coordinator;
        final before = env.history.undoCount;

        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 180),
        );
        await tester.pump();

        expect(inkAt(ink, 150, 95), isNonZero, reason: 'the top, outside');
        expect(inkAt(ink, 150, 104), isNonZero, reason: 'and inside');
        expect(inkAt(ink, 150, 94), 0, reason: 'five and no more');
        expect(inkAt(ink, 150, 105), 0);
        expect(inkAt(ink, 95, 140), isNonZero, reason: 'the left');
        expect(inkAt(ink, 204, 140), isNonZero, reason: 'the right');
        expect(inkAt(ink, 150, 184), isNonZero, reason: 'the bottom');
        expect(inkAt(ink, 150, 140), 0, reason: 'a line: nothing is filled');
        expect(inkAt(ink, 95, 95), isNonZero, reason: 'the corner, whole');
        expect(inkAt(ink, 204, 184), isNonZero);
        expect(inkAt(ink, 94, 94), 0);
        expect(env.commands.region, isNull, reason: 'drawing is not selecting');
        expect(env.history.undoCount, before + 1, reason: 'one step back');

        env.history.undo();
        await tester.pump();
        expect(inkAt(ink, 150, 95), 0, reason: 'and it goes whole');
        expect(inkAt(ink, 95, 95), 0);
      });

      testWidgets('「둥글게」 rounds its corners by half the width', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: plain.copyWith(corners: ShapeCorners.round),
        );
        final ink = env.coordinator;

        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 180),
        );
        await tester.pump();

        expect(inkAt(ink, 95, 95), 0, reason: 'the corner\'s point is gone');
        expect(inkAt(ink, 204, 184), 0);
        expect(inkAt(ink, 97, 97), isNonZero, reason: 'within the half stays');
        expect(inkAt(ink, 202, 182), isNonZero);
        expect(inkAt(ink, 150, 95), isNonZero, reason: 'the sides as wide');
        expect(inkAt(ink, 150, 94), 0);
        expect(inkAt(ink, 150, 105), 0);
        expect(inkAt(ink, 150, 140), 0);
      });

      testWidgets('a line is cut square AT its two ends — and 「둥글게」 '
          'rounds them', (tester) async {
        Future<BrushFrameEditingCoordinator> drawn(ShapeCorners corners) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: CanvasTool.shape,
            shapeKind: CanvasShapeKind.line,
            shapeOptions: plain.copyWith(corners: corners),
          );
          await dragOnLayer(
            tester,
            const Offset(100, 200),
            const Offset(220, 200),
          );
          await tester.pump();
          return env.coordinator;
        }

        final sharp = await drawn(ShapeCorners.sharp);
        expect(inkAt(sharp, 100, 200), isNonZero, reason: 'its first pixel');
        expect(inkAt(sharp, 219, 200), isNonZero, reason: 'its last');
        expect(inkAt(sharp, 99, 200), 0, reason: 'as long as it was traced');
        expect(inkAt(sharp, 220, 200), 0);
        expect(inkAt(sharp, 100, 195), isNonZero, reason: 'square at the end');
        expect(inkAt(sharp, 219, 204), isNonZero);
        expect(inkAt(sharp, 160, 194), 0, reason: 'ten wide');
        expect(inkAt(sharp, 160, 205), 0);

        final round = await drawn(ShapeCorners.round);
        expect(inkAt(round, 97, 200), isNonZero, reason: 'past the end');
        expect(inkAt(round, 222, 200), isNonZero);
        expect(inkAt(round, 94, 200), 0, reason: 'by the half, no more');
        expect(inkAt(round, 225, 200), 0);
        expect(inkAt(round, 96, 195), 0, reason: 'no corner of a square end');
        expect(inkAt(round, 160, 195), isNonZero, reason: 'as wide');
        expect(inkAt(round, 160, 194), 0);
      });

      testWidgets('🚨nothing of the brush in hand is read — not its size, '
          'not its opacity', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: plain,
          brushInHand: (defaults) => defaults.copyWith(size: 40, opacity: 0.3),
        );
        final ink = env.coordinator;

        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(220, 200),
        );
        await tester.pump();

        expect(inkAt(ink, 160, 195) & 0xFF, 0xFF, reason: 'at full strength');
        expect(inkAt(ink, 160, 204) & 0xFF, 0xFF);
        expect(inkAt(ink, 160, 194), 0, reason: 'ten wide, not forty');
        expect(inkAt(ink, 160, 205), 0);
      });

      testWidgets('at the tool\'s OWN opacity', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: plain.copyWith(opacity: 0.5),
        );

        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(220, 200),
        );
        await tester.pump();

        expect(
          inkAt(env.coordinator, 160, 200) & 0xFF,
          inInclusiveRange(126, 129),
        );
      });

      testWidgets('with the edge switch off every pixel is the line\'s or it '
          'is not; with it on the edge is smoothed', (tester) async {
        Future<int> partlyCovered(bool antiAlias) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: CanvasTool.shape,
            shapeKind: CanvasShapeKind.line,
            shapeOptions: plain.copyWith(antiAlias: antiAlias),
          );
          // A slope, so its edges cross the grid.
          await dragOnLayer(
            tester,
            const Offset(300, 100),
            const Offset(400, 180),
          );
          await tester.pump();
          var partly = 0;
          for (var x = 290; x <= 410; x += 1) {
            for (var y = 90; y <= 190; y += 1) {
              final alpha = inkAt(env.coordinator, x, y) & 0xFF;
              if (alpha != 0 && alpha != 0xFF) {
                partly += 1;
              }
            }
          }
          expect(
            inkAt(env.coordinator, 350, 140) & 0xFF,
            0xFF,
            reason: 'the middle of the line is whole either way',
          );
          return partly;
        }

        expect(await partlyCovered(false), 0);
        expect(await partlyCovered(true), greaterThan(0));
      });

      testWidgets('on the erase blend it clears along the line, and leaves '
          'what it goes round', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          blendMode: BrushBlendMode.erase,
          shapeOptions: plain,
        );
        final ink = env.coordinator;
        expect(inkAt(ink, 45, 45), isNonZero, reason: 'ink under the line');
        expect(inkAt(ink, 60, 60), isNonZero, reason: 'ink inside the ring');

        await dragOnLayer(tester, const Offset(20, 45), const Offset(70, 90));
        await tester.pump();

        expect(inkAt(ink, 45, 45), 0, reason: 'the top side went over it');
        expect(inkAt(ink, 60, 60), isNonZero, reason: 'the inside is not it');
      });

      // R26 #18, for an area as for a stroke.
      testWidgets('the selection clips it', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: plain,
        );
        env.commands.setRegion(
          CanvasSelectionRegion.shape(
            CanvasSelectionShape.rect(
              left: 100,
              top: 80,
              right: 150,
              bottom: 220,
            ),
          ),
        );
        await tester.pump();

        await dragOnLayer(
          tester,
          const Offset(60, 150),
          const Offset(240, 150),
        );
        await tester.pump();

        expect(inkAt(env.coordinator, 125, 150), isNonZero, reason: 'inside');
        expect(inkAt(env.coordinator, 80, 150), 0, reason: 'before it');
        expect(inkAt(env.coordinator, 200, 150), 0, reason: 'past it');
      });

      // a-marquee-on-a-posed-row: its width is the row's own pixels, as a
      // brush's is.
      testWidgets('on a posed row it lands on the artwork its trace shows', (
        tester,
      ) async {
        const size = BrushCanvasFixture.canvasSize;
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: plain,
          placement: (
            pose: TransformPose(
              center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
            ),
            anchorPoint: null,
          ),
        );
        final ink = env.coordinator;

        await dragOnLayer(
          tester,
          const Offset(200, 200),
          const Offset(300, 200),
        );
        await tester.pump();

        expect(
          inkAt(ink, 150, 200),
          isNonZero,
          reason: 'the canvas line (200..300) shows artwork (100..200)',
        );
        expect(inkAt(ink, 100, 195), isNonZero, reason: 'from its first pixel');
        expect(inkAt(ink, 99, 200), 0);
        expect(inkAt(ink, 199, 204), isNonZero, reason: 'to its last');
        expect(inkAt(ink, 200, 200), 0);
        expect(inkAt(ink, 250, 200), 0);
      });
    });

    // 유저 답 I-69-Q5 (2026-10-08): 「설정 스위치 + Shift」 · 메모 「태블릿은
    // 지금 다른거 하던거처럼 수정자. 즉 터치 … 그냥 터치면 수정자란뜻」.
    group('「비율 고정」', () {
      // A plain line ten wide with a hard edge, so where a side lies is a
      // row of pixels: a drag (100,100)→(200,150) has its bottom side
      // along y = 150 left free, and along y = 200 as a square.
      const free = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );
      final kept = free.copyWith(ratioLock: true);

      Matcher isASquare() => predicate<BrushFrameEditingCoordinator>(
        (ink) => inkAt(ink, 150, 199) != 0 && inkAt(ink, 150, 150) == 0,
        'has its bottom side along y = 200',
      );
      Matcher isAsDragged() => predicate<BrushFrameEditingCoordinator>(
        (ink) => inkAt(ink, 150, 150) != 0 && inkAt(ink, 150, 199) == 0,
        'has its bottom side along y = 150',
      );

      testWidgets('with the switch on a rectangle is a square, an ellipse a '
          'circle, and a line keeps to one of eight ways', (tester) async {
        final box = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: kept,
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();
        expect(box.coordinator, isASquare());
        expect(inkAt(box.coordinator, 199, 150), isNonZero, reason: 'its right');

        final round = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.ellipse,
          shapeOptions: kept,
        );
        await dragOnLayer(
          tester,
          const Offset(300, 100),
          const Offset(400, 160),
        );
        await tester.pump();
        expect(
          inkAt(round.coordinator, 350, 199),
          isNonZero,
          reason: 'as high as it is wide: its lowest point is at y = 200',
        );
        expect(inkAt(round.coordinator, 350, 160), 0);

        final line = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: kept,
        );
        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(220, 230),
        );
        await tester.pump();
        expect(inkAt(line.coordinator, 219, 200), isNonZero, reason: 'level');
        expect(inkAt(line.coordinator, 219, 204), isNonZero);
        expect(inkAt(line.coordinator, 219, 205), 0, reason: 'with no rise');
        expect(inkAt(line.coordinator, 215, 229), 0);
      });

      // 🗣️H118 (유저 2026-11-30): 「스냅 체크하면 각도 등장해서 각도 따로
      // 설정할수있게」 — the step is the tool's, the line's alone.
      testWidgets('a line keeps to the steps of the angle the tool sets: '
          'dragged at 26.6°, at 30° in steps of 30', (tester) async {
        final line = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: kept.copyWith(snapAngle: 30),
        );
        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(200, 250),
        );
        await tester.pump();
        expect(inkAt(line.coordinator, 195, 255), isNonZero, reason: '30°');
        expect(inkAt(line.coordinator, 195, 247), 0, reason: 'not as dragged');
        expect(inkAt(line.coordinator, 170, 270), 0, reason: 'nor at 45°');
      });

      // 🗣️H117 (유저 2026-11-30, 갤탭): 「각도스냅 체크해도 스냅안되고 다시
      // 체크해제하면 오히려 되고」 — the first shape after the switch moved
      // was drawn by the switch as it had stood: the panel rebuilds for its
      // tool and shape alone (H40 ②), and the switch was read at its build.
      testWidgets('🚨the switch moved reaches the very next shape — on, then '
          'off again — with the panel standing', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
        );
        Future<void> switchTo(ShapeToolOptions options) async {
          env.brush.value = env.brush.value.copyWith(shapeOptions: options);
          await tester.pump();
        }

        await switchTo(kept);
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();
        expect(env.coordinator, isASquare(), reason: 'on: the first shape');

        await switchTo(free);
        await dragOnLayer(
          tester,
          const Offset(300, 100),
          const Offset(400, 150),
        );
        await tester.pump();
        expect(
          inkAt(env.coordinator, 350, 150),
          isNonZero,
          reason: 'off again: the next shape as dragged',
        );
        expect(inkAt(env.coordinator, 350, 199), 0);
      });

      testWidgets('with the switch off a shape is as it was dragged', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();

        expect(env.coordinator, isAsDragged());
      });

      testWidgets('🚨Shift turns the switch the other way round for as long '
          'as it is held — off to on, and on to off', (tester) async {
        Future<BrushFrameEditingCoordinator> drawnWithShift(
          ShapeToolOptions options,
        ) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: CanvasTool.shape,
            shapeOptions: options,
          );
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await dragOnLayer(
            tester,
            const Offset(100, 100),
            const Offset(200, 150),
          );
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump();
          return env.coordinator;
        }

        expect(await drawnWithShift(free), isASquare());
        expect(await drawnWithShift(kept), isAsDragged());
      });

      testWidgets('🚨a finger laid on the glass is the modifier: the shape '
          'goes on being drawn, its ratio kept while the finger rests', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        final before = env.history.undoCount;

        final pen = await tester.startGesture(
          origin + const Offset(100, 100),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump();
        await pen.moveTo(origin + const Offset(180, 130));
        await tester.pump();
        final finger = await tester.startGesture(
          origin + const Offset(500, 400),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        await pen.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await pen.up();
        await tester.pump();
        await finger.up();
        await tester.pump();

        expect(
          env.history.undoCount,
          before + 1,
          reason: 'the finger did not take the shape out of the hand',
        );
        expect(env.coordinator, isASquare());
      });

      // The finger leaves the glass two ways, and either lets go. ↩️A cancel
      // (a palm the OS rejects, the focus lost) used to leave it held for
      // the life of the layer (card a-cancelled-modifier-finger-stays-held).
      final leaves = <String, Future<void> Function(TestGesture finger)>{
        'lifting': (finger) => finger.up(),
        'cancelled': (finger) => finger.cancel(),
      };
      for (final MapEntry(key: way, value: leave) in leaves.entries) {
        testWidgets('the finger $way gives the ratio back at the next move', (
          tester,
        ) async {
          final env = await pumpSelectionPanel(
            tester,
            tool: CanvasTool.shape,
            shapeOptions: free,
          );
          final origin = tester.getTopLeft(find.byKey(layerKey));

          final pen = await tester.startGesture(
            origin + const Offset(100, 100),
            kind: PointerDeviceKind.stylus,
          );
          await tester.pump();
          final finger = await tester.startGesture(
            origin + const Offset(500, 400),
            kind: PointerDeviceKind.touch,
          );
          await tester.pump();
          await pen.moveTo(origin + const Offset(190, 140));
          await tester.pump();
          await leave(finger);
          await tester.pump();
          await pen.moveTo(origin + const Offset(200, 150));
          await tester.pump();
          await pen.up();
          await tester.pump();

          expect(env.coordinator, isAsDragged());
        });
      }

      // 유저 2026-08-27: 「손가락이 동시에 착지하는게 불가능하니까」 — a
      // finger's drag is a gesture of its own only once it has gone the
      // touch commit slop (18 px), here as for a stroke and for the boxes.
      testWidgets('🚨a shape dragged BY a finger: a second finger before it '
          'has gone anywhere makes the pair a screen gesture — nothing is '
          'drawn', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        final before = env.history.undoCount;

        final first = await tester.startGesture(
          origin + const Offset(100, 100),
        );
        await tester.pump();
        await first.moveTo(origin + const Offset(108, 100));
        await tester.pump();
        final second = await tester.startGesture(
          origin + const Offset(300, 300),
        );
        await tester.pump();
        await first.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await first.up();
        await second.up();
        await tester.pump();

        expect(env.history.undoCount, before, reason: 'no shape was drawn');
        expect(inkAt(env.coordinator, 150, 150), 0);
        expect(inkAt(env.coordinator, 150, 199), 0);
      });

      testWidgets('once it has gone its own way, a second finger is its '
          'modifier — and moves no view, slide as it may', (tester) async {
        final asked = <CanvasViewport>[];
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
          onViewportChanged: asked.add,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        final before = env.history.undoCount;

        final first = await tester.startGesture(
          origin + const Offset(100, 100),
        );
        await tester.pump();
        // 17 px is not yet its own way; 2 more is.
        await first.moveTo(origin + const Offset(117, 100));
        await tester.pump();
        await first.moveTo(origin + const Offset(119, 100));
        await tester.pump();
        final second = await tester.startGesture(
          origin + const Offset(300, 300),
        );
        await tester.pump();
        await second.moveTo(origin + const Offset(380, 340));
        await tester.pump();
        await first.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await second.moveTo(origin + const Offset(420, 300));
        await tester.pump();
        await first.up();
        await second.up();
        await tester.pump();

        expect(env.history.undoCount, before + 1);
        expect(env.coordinator, isASquare());
        expect(asked, isEmpty, reason: 'the pair is not a screen gesture');
      });

      testWidgets('🚨while a pen draws a shape the glass is not the view\'s: '
          'two fingers laid beside it move nothing', (tester) async {
        final asked = <CanvasViewport>[];
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: free,
          onViewportChanged: asked.add,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));

        Future<void> spreadTwoFingers() async {
          final a = await tester.startGesture(origin + const Offset(400, 300));
          await tester.pump();
          final b = await tester.startGesture(origin + const Offset(500, 300));
          await tester.pump();
          await a.moveTo(origin + const Offset(340, 300));
          await tester.pump();
          await b.moveTo(origin + const Offset(560, 300));
          await tester.pump();
          await a.up();
          await b.up();
          await tester.pump();
        }

        final pen = await tester.startGesture(
          origin + const Offset(100, 100),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump();
        await pen.moveTo(origin + const Offset(180, 130));
        await tester.pump();
        await spreadTwoFingers();
        expect(asked, isEmpty, reason: 'a finger there is the modifier\'s');

        await pen.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await pen.up();
        await tester.pump();
        expect(
          env.coordinator,
          isAsDragged(),
          reason: 'and the shape went on: both fingers were gone by then',
        );

        // The instrument, last — it moves the view: with nothing in hand
        // the same two fingers DO ask for another one.
        await spreadTwoFingers();
        expect(asked, isNotEmpty, reason: 'two fingers on a still canvas');
      });

      // 🗣️H120 (유저 2026-11-30, iPad): 「손가락 모디파이어 되는데
      // 올가미툴만 안되. 터치하면 사라져」. ↩️Till then a finger beside a
      // selection being traced was the sign to let go, and dropped it.
      testWidgets('beside a selection being traced a finger is its Shift as '
          'beside a shape: the selection is made, not dropped', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(tester);
        final origin = tester.getTopLeft(find.byKey(layerKey));

        final pen = await tester.startGesture(
          origin + const Offset(100, 100),
          kind: PointerDeviceKind.stylus,
        );
        await tester.pump();
        await pen.moveTo(origin + const Offset(180, 130));
        await tester.pump();
        final finger = await tester.startGesture(
          origin + const Offset(500, 400),
          kind: PointerDeviceKind.touch,
        );
        await tester.pump();
        await pen.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await pen.up();
        await tester.pump();
        await finger.up();
        await tester.pump();

        expect(
          env.commands.region,
          isNotNull,
          reason: 'the selection traced beside the finger was made',
        );
      });

      testWidgets('the switch is the shape tool\'s: the fill tool\'s shape '
          'fill is as it was dragged, whatever the switch says', (
        tester,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.fillShape,
          shapeOptions: kept,
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();

        expect(inkAt(env.coordinator, 150, 140), isNonZero, reason: 'filled');
        expect(
          inkAt(env.coordinator, 150, 180),
          0,
          reason: 'fifty high, as dragged — not a square',
        );
      });
    });

    // 🗣️I-190-Q2 (유저 2026-12-04): 「설정 스위치 + Alt(누르는 동안
    // 반대로)」 — the ratio lock's law, Alt for its Shift.
    group('「중심에서」', () {
      // The ratio lock's plain line: a drag (100,100)→(200,150) has its top
      // side along y = 100 from its corner, and along y = 50 about the
      // press.
      const fromACorner = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );
      final fromTheCentre = fromACorner.copyWith(fromCenter: true);

      Matcher isAboutThePress() => predicate<BrushFrameEditingCoordinator>(
        (ink) => inkAt(ink, 150, 51) != 0 && inkAt(ink, 150, 101) == 0,
        'has its top side along y = 50',
      );
      Matcher isFromItsCorner() => predicate<BrushFrameEditingCoordinator>(
        (ink) => inkAt(ink, 150, 101) != 0 && inkAt(ink, 150, 51) == 0,
        'has its top side along y = 100',
      );

      Future<BrushFrameEditingCoordinator> drawn(
        WidgetTester tester,
        ShapeToolOptions options, {
        bool alt = false,
      }) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: options,
        );
        if (alt) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        }
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        if (alt) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        }
        await tester.pump();
        return env.coordinator;
      }

      testWidgets('with the switch on a rectangle is drawn about the press', (
        tester,
      ) async {
        expect(await drawn(tester, fromTheCentre), isAboutThePress());
        expect(await drawn(tester, fromACorner), isFromItsCorner());
      });

      testWidgets('🚨Alt turns the switch the other way round for as long '
          'as it is held — off to on, and on to off', (tester) async {
        expect(await drawn(tester, fromACorner, alt: true), isAboutThePress());
        expect(await drawn(tester, fromTheCentre, alt: true), isFromItsCorner());
      });
    });

    // 🗣️I-190-Q5 (유저 2026-12-04): 「뗀 뒤 회전 한 번(클립 스튜디오식) —
    // 스위치로 켬」 — an open trace, as a polygon being tapped out is.
    group('「확정 후 각도 조정」', () {
      // The plain line of a drag (100,100)→(200,150), ten wide, let go at
      // (200,150): its middle is (150,125), and a hand at (125,175) has
      // gone a quarter round it — the box then stands fifty wide and a
      // hundred tall, its top side along y = 75 and its left along x = 125.
      const laidAsLetGo = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );
      final turnsAfter = laidAsLetGo.copyWith(turnsAfter: true);
      const aQuarterOn = Offset(125, 175);

      bool laidAsDragged(BrushFrameEditingCoordinator ink) =>
          inkAt(ink, 150, 101) != 0;
      bool laidAQuarterTurned(BrushFrameEditingCoordinator ink) =>
          inkAt(ink, 150, 76) != 0 &&
          inkAt(ink, 126, 160) != 0 &&
          inkAt(ink, 110, 101) == 0;
      bool nothingLaid(BrushFrameEditingCoordinator ink) =>
          inkAt(ink, 150, 101) == 0 &&
          inkAt(ink, 150, 76) == 0 &&
          inkAt(ink, 126, 160) == 0;

      Future<
        ({
          BrushFrameEditingCoordinator coordinator,
          HistoryManager history,
          CanvasSelectionCommands commands,
          Future<void> Function(CanvasTool tool) setTool,
          Future<void> Function(CanvasViewport viewport) setViewport,
          ValueNotifier<TransformToolOptions> transformOptions,
          BrushEditCacheInvalidationSink cacheSink,
          ValueNotifier<BrushToolState> brush,
        })
      >
      letGo(
        WidgetTester tester, {
        ShapeToolOptions? options,
        CanvasShapeKind shapeKind = CanvasShapeKind.rect,
      }) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: shapeKind,
          shapeOptions: options ?? turnsAfter,
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();
        return env;
      }

      testWidgets('🚨with the switch on a box let go is not laid: it waits, '
          'and the next press lays it at the angle the press turns it to', (
        tester,
      ) async {
        final env = await letGo(tester);
        expect(nothingLaid(env.coordinator), isTrue, reason: 'it waits');
        expect(env.commands.turningShape, isNotNull);
        expect(env.commands.hasOpenTrace, isTrue);
        expect(
          antsOnScreen(tester)?.outlines,
          hasLength(1),
          reason: 'its outline stands while it waits',
        );
        final undoable = env.history.undoCount;

        await tapOnLayer(tester, aQuarterOn);
        await tester.pump();
        expect(laidAQuarterTurned(env.coordinator), isTrue);
        expect(env.commands.turningShape, isNull, reason: 'the press is spent');
        expect(env.history.undoCount, undoable + 1, reason: 'one landing');
        expect(antsOnScreen(tester)?.outlines, isEmpty);
      });

      testWidgets('with the switch off a box is laid as it is let go', (
        tester,
      ) async {
        final env = await letGo(tester, options: laidAsLetGo);
        expect(laidAsDragged(env.coordinator), isTrue);
        expect(env.commands.turningShape, isNull);
      });

      testWidgets('a line already stands at the angle it was drawn at, and '
          'is laid as it is let go', (tester) async {
        final env = await letGo(tester, shapeKind: CanvasShapeKind.line);
        expect(env.commands.turningShape, isNull);
        expect(inkAt(env.coordinator, 150, 125), isNonZero);
      });

      testWidgets('🚨a hand going round with no button down turns what is '
          'shown — and lays nothing until it presses', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: turnsAfter,
        );
        final origin = tester.getTopLeft(find.byKey(layerKey));
        final mouse = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: origin);
        addTearDown(mouse.removePointer);
        await mouse.down(origin + const Offset(100, 100));
        await tester.pump();
        await mouse.moveTo(origin + const Offset(200, 150));
        await tester.pump();
        await mouse.up();
        await tester.pump();

        await mouse.moveTo(origin + aQuarterOn);
        await tester.pump();
        final shown = antsOnScreen(tester)!.outlines.single.points;
        expect(shown.first.x, closeTo(175, 1e-9));
        expect(shown.first.y, closeTo(75, 1e-9));
        expect(nothingLaid(env.coordinator), isTrue);

        await mouse.down(origin + aQuarterOn);
        await tester.pump();
        await mouse.up();
        await tester.pump();
        expect(laidAQuarterTurned(env.coordinator), isTrue);
      });

      testWidgets('확정 lays it as it stands', (tester) async {
        final env = await letGo(tester);
        expect(env.commands.closeTrace(), isTrue);
        await tester.pump();
        expect(laidAsDragged(env.coordinator), isTrue);
        expect(env.commands.turningShape, isNull);
      });

      testWidgets('🚨undo takes it back whole, Escape and a tool put down '
          'drop it — and none of them lays anything', (tester) async {
        for (final end in ['undo', 'Escape', 'the brush picked up']) {
          final env = await letGo(tester);
          final undoable = env.history.undoCount;
          switch (end) {
            case 'undo':
              env.commands.undoTraceStep();
            case 'Escape':
              env.commands.abandonTrace();
            default:
              await env.setTool(CanvasTool.brush);
          }
          await tester.pump();
          expect(env.commands.turningShape, isNull, reason: end);
          expect(nothingLaid(env.coordinator), isTrue, reason: end);
          expect(env.history.undoCount, undoable, reason: end);
        }
      });
    });

    // 🗣️I-190-Q1 (유저 2026-12-04): 「클립 스튜디오처럼 — 지정 방식(비율 |
    // 길이) + 값」 — the outline the line and the fill both follow.
    group('「둥글기」', () {
      // The plain line of a drag (100,100)→(200,150), ten wide: sharp, the
      // box's corner pixel is inked; rounded by 20, the corner's arc runs
      // about (120,120) and leaves it bare.
      const sharp = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );

      Future<BrushFrameEditingCoordinator> drawn(
        WidgetTester tester,
        CornerRoundness roundness,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: sharp.copyWith(roundness: roundness),
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 150),
        );
        await tester.pump();
        return env.coordinator;
      }

      /// What is inked about the box, row by row.
      List<int> picture(BrushFrameEditingCoordinator ink) => [
        for (var y = 90; y < 160; y += 1)
          for (var x = 90; x < 210; x += 1) inkAt(ink, x, y),
      ];

      testWidgets('rounded, the box\'s corner is bare and its arc is drawn — '
          'twenty pixels told by length, or forty per cent of fifty', (
        tester,
      ) async {
        final square = await drawn(tester, CornerRoundness.sharp);
        expect(inkAt(square, 101, 101), isNot(0), reason: 'premise: sharp');

        final byLength = await drawn(
          tester,
          const CornerRoundness(length: 20),
        );
        expect(inkAt(byLength, 101, 101), 0, reason: 'the corner');
        expect(inkAt(byLength, 105, 105), isNot(0), reason: 'the arc');
        expect(inkAt(byLength, 150, 101), isNot(0), reason: 'the side');

        final byRatio = await drawn(
          tester,
          const CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 40),
        );
        expect(picture(byRatio), picture(byLength));
      });

      testWidgets('a radius past half the shorter side stops there: the '
          'ends are half circles', (tester) async {
        final most = picture(
          await drawn(tester, const CornerRoundness(length: 500)),
        );
        final half = picture(
          await drawn(
            tester,
            const CornerRoundness(by: CornerRoundnessBy.ratio, ratio: 50),
          ),
        );
        final twenty = picture(
          await drawn(tester, const CornerRoundness(length: 20)),
        );
        expect(most, half);
        expect(most, isNot(twenty), reason: 'premise: a radius shows');
      });
    });

    // 🗣️I-190-Q7 (유저 2026-12-04): 「직선에 화살촉(시작 · 끝 · 양쪽)」 — the
    // 「일반」 line lays its heads as the area it is, the brush type with
    // the brush in hand: one path for both (arrowLinePath).
    group('「화살촉」', () {
      // The line from (100, 200) to (220, 200), a head 40 long: its base
      // from (180, 177) to (180, 223), its sides from there to (220, 200),
      // halfway along each at (200, 188.5) and (200, 211.5). (200, 200) is
      // inside the head — ten from either side, twenty from its base.
      const plain = ShapeToolOptions(
        type: ShapeLineType.plain,
        size: 10,
        antiAlias: false,
      );
      const atTheEnd = LineArrowheads(ends: ArrowEnds.end, size: 40);

      Future<BrushFrameEditingCoordinator> drawn(
        WidgetTester tester,
        ShapeToolOptions options,
      ) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeKind: CanvasShapeKind.line,
          shapeOptions: options,
        );
        final before = env.history.undoCount;
        await dragOnLayer(
          tester,
          const Offset(100, 200),
          const Offset(220, 200),
        );
        await tester.pump();
        expect(env.history.undoCount, before + 1, reason: 'one step back');
        return env.coordinator;
      }

      testWidgets('the 「일반」 line: its head\'s outline at the end, and the '
          'line stops at the head\'s base', (tester) async {
        final ink = await drawn(
          tester,
          plain.copyWith(arrowheads: atTheEnd),
        );
        expect(inkAt(ink, 180, 215), isNonZero, reason: 'the base');
        expect(inkAt(ink, 180, 185), isNonZero);
        expect(inkAt(ink, 200, 211), isNonZero, reason: 'a side');
        expect(inkAt(ink, 200, 189), isNonZero, reason: 'the other');
        expect(inkAt(ink, 140, 200), isNonZero, reason: 'the line');
        expect(inkAt(ink, 200, 200), 0, reason: 'nothing inside the head');
      });

      testWidgets('control: with none, the line runs to its end and has no '
          'head', (tester) async {
        final ink = await drawn(tester, plain);
        expect(inkAt(ink, 200, 200), isNonZero);
        expect(inkAt(ink, 180, 215), 0);
        expect(inkAt(ink, 200, 211), 0);
      });

      testWidgets('at the start, the head points where the drag went down — '
          'and both carries one at each end', (tester) async {
        final ink = await drawn(
          tester,
          plain.copyWith(
            arrowheads: atTheEnd.copyWith(ends: ArrowEnds.start),
          ),
        );
        expect(inkAt(ink, 140, 215), isNonZero, reason: 'its base');
        expect(inkAt(ink, 120, 211), isNonZero, reason: 'a side');
        expect(inkAt(ink, 120, 200), 0, reason: 'inside it');
        expect(inkAt(ink, 200, 200), isNonZero, reason: 'the end is a line');

        final both = await drawn(
          tester,
          plain.copyWith(arrowheads: atTheEnd.copyWith(ends: ArrowEnds.both)),
        );
        expect(inkAt(both, 120, 211), isNonZero);
        expect(inkAt(both, 200, 211), isNonZero);
        expect(inkAt(both, 120, 200), 0);
        expect(inkAt(both, 200, 200), 0);
        expect(inkAt(both, 160, 200), isNonZero, reason: 'between, the line');
      });

      testWidgets('the brush type draws the same head with the brush in '
          'hand', (tester) async {
        final ink = await drawn(
          tester,
          const ShapeToolOptions(arrowheads: atTheEnd),
        );
        expect(inkAt(ink, 180, 215), isNonZero, reason: 'the base');
        expect(inkAt(ink, 200, 211), isNonZero, reason: 'a side');
        expect(inkAt(ink, 200, 200), 0, reason: 'nothing inside the head');
        expect(inkAt(ink, 140, 200), isNonZero, reason: 'the line');
      });

      testWidgets('an outline that closes has no end to carry one: heads '
          'its tile was handed draw nothing on the rectangle', (tester) async {
        final env = await pumpSelectionPanel(
          tester,
          tool: CanvasTool.shape,
          shapeOptions: plain.copyWith(arrowheads: atTheEnd),
        );
        await dragOnLayer(
          tester,
          const Offset(100, 100),
          const Offset(200, 180),
        );
        await tester.pump();
        final ink = env.coordinator;
        expect(inkAt(ink, 150, 95), isNonZero, reason: 'the top');
        expect(inkAt(ink, 95, 140), isNonZero, reason: 'the left');
        expect(inkAt(ink, 204, 140), isNonZero, reason: 'the right');
        expect(inkAt(ink, 150, 184), isNonZero, reason: 'the bottom');
        expect(inkAt(ink, 150, 140), 0, reason: 'nothing inside it');
      });
    });

    // R26 #18: 「선택하고 그리면 선택 내부만 그려진다」, whatever drew it.
    testWidgets('the selection clips a shape as it clips a stroke', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.shape,
        shapeKind: CanvasShapeKind.line,
      );
      env.commands.setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 100, top: 80, right: 150, bottom: 220),
        ),
      );
      await tester.pump();

      await dragOnLayer(tester, const Offset(60, 150), const Offset(240, 150));
      await tester.pump();

      expect(inkAt(env.coordinator, 125, 150), isNonZero, reason: 'inside');
      expect(inkAt(env.coordinator, 80, 150), 0, reason: 'before it');
      expect(inkAt(env.coordinator, 200, 150), 0, reason: 'past it');
    });

    // a-marquee-on-a-posed-row: traced on the canvas, so on a posed row the
    // shape goes where the row SHOWS it.
    testWidgets('a shape lands on the artwork its trace shows', (tester) async {
      const size = BrushCanvasFixture.canvasSize;
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.shape,
        shapeKind: CanvasShapeKind.line,
        placement: (
          pose: TransformPose(
            center: CanvasPoint(x: size.width / 2 + 100, y: size.height / 2),
          ),
          anchorPoint: null,
        ),
      );

      await dragOnLayer(tester, const Offset(200, 200), const Offset(300, 200));
      await tester.pump();

      expect(
        inkAt(env.coordinator, 150, 200),
        isNonZero,
        reason: 'the canvas line (200..300) shows artwork (100..200)',
      );
      expect(inkAt(env.coordinator, 250, 200), 0);
    });
  });

  // 🗣️F-714-Q2 a (유저 2026-12-16, 「손을 뗄 때 Alt 가 눌려 있으면 빼기」):
  // an Alt held before the press is the hold's (-Q1 b), so the subtract
  // is an Alt pressed after the outline began, held as the hand comes
  // up — with a Shift the fold took at the press, the intersect.
  group('an Alt held as the hand comes up', () {
    /// Over a box selected from (20,20) to (120,120), a second drag from
    /// (70,10) to (140,140) — Alt pressed once it is under way, and let
    /// go before the hand when [altFirst].
    Future<CanvasSelectionRegion> secondDrag(
      WidgetTester tester, {
      bool shiftAtThePress = false,
      bool altFirst = false,
    }) async {
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(120, 120));
      final origin = tester.getTopLeft(find.byKey(layerKey));
      if (shiftAtThePress) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      }
      final hand = await tester.startGesture(origin + const Offset(70, 10));
      await tester.pump();
      await hand.moveTo(origin + const Offset(100, 80));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await hand.moveTo(origin + const Offset(140, 140));
      await tester.pump();
      if (altFirst) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      }
      await hand.up();
      await tester.pump();
      if (!altFirst) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      }
      if (shiftAtThePress) {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      return env.commands.region!;
    }

    bool selects(CanvasSelectionRegion region, double x, double y) =>
        region.containsPoint(CanvasPoint(x: x, y: y));

    testWidgets('🚨held, it subtracts', (tester) async {
      final region = await secondDrag(tester);
      expect(selects(region, 45, 60), isTrue, reason: 'the box left of it');
      expect(selects(region, 100, 60), isFalse, reason: 'taken away');
      expect(selects(region, 130, 130), isFalse, reason: 'never selected');
    });

    testWidgets('let go before the hand, it is no subtract — the tool\'s '
        'own mode folds it', (tester) async {
      final region = await secondDrag(tester, altFirst: true);
      expect(selects(region, 45, 60), isTrue);
      expect(selects(region, 100, 60), isTrue);
      expect(selects(region, 130, 130), isTrue, reason: 'added');
    });

    testWidgets('🚨with the Shift the press took, it intersects', (
      tester,
    ) async {
      final region = await secondDrag(tester, shiftAtThePress: true);
      expect(selects(region, 45, 60), isFalse, reason: 'outside the drag');
      expect(selects(region, 100, 60), isTrue, reason: 'in both');
      expect(selects(region, 130, 130), isFalse, reason: 'outside the box');
    });

    /// Over a box traced as a polygon from (20,20) to (120,120), a second
    /// outline from (70,10) to (140,140), Alt held at the tap that closes
    /// it — and Shift at the tap that begins it when [shiftAtTheFirst].
    /// Whether an outline stays open, and the region.
    Future<(bool, CanvasSelectionRegion)> secondOutline(
      WidgetTester tester, {
      bool shiftAtTheFirst = false,
    }) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      Future<void> outline(
        List<Offset> corners, {
        bool alt = false,
        bool shift = false,
      }) async {
        for (final corner in corners) {
          if (shift && corner == corners.first) {
            await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          }
          await tapOnLayer(tester, corner);
          if (shift && corner == corners.first) {
            await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          }
        }
        final origin = tester.getTopLeft(find.byKey(layerKey));
        final closing = await tester.startGesture(origin + corners.first);
        await tester.pump();
        if (alt) {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        }
        await closing.up();
        await tester.pump();
        if (alt) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        }
      }

      await outline(const [
        Offset(20, 20),
        Offset(120, 20),
        Offset(120, 120),
        Offset(20, 120),
      ]);
      await outline(
        const [
          Offset(70, 10),
          Offset(140, 10),
          Offset(140, 140),
          Offset(70, 140),
        ],
        alt: true,
        shift: shiftAtTheFirst,
      );
      return (env.commands.hasOpenPolygon, env.commands.region!);
    }

    testWidgets('🚨a polygon reads it at the tap that closes it', (
      tester,
    ) async {
      final (open, region) = await secondOutline(tester);
      expect(open, isFalse);
      expect(selects(region, 45, 60), isTrue);
      expect(selects(region, 100, 60), isFalse, reason: 'taken away');
    });

    testWidgets('🚨with the Shift its first tap took, a polygon intersects', (
      tester,
    ) async {
      final (open, region) = await secondOutline(
        tester,
        shiftAtTheFirst: true,
      );
      expect(open, isFalse);
      expect(selects(region, 45, 60), isFalse, reason: 'outside the outline');
      expect(selects(region, 100, 60), isTrue, reason: 'in both');
      expect(selects(region, 130, 130), isFalse, reason: 'outside the box');
    });
  });

  // 🗣️F-714-Q4 a (유저 2026-12-16 「뜻마다 한 줄」): a tool reads its
  // modifier's ROW. Each case binds the meaning it drives to a key no other
  // row holds — the rest of the rows on no key at all — so a tool reading
  // another row, or the old key, does nothing it should.
  group('a tool modifier rebound, the tool follows its row', () {
    /// Every tool modifier on no key, but [keys].
    void rebound(Map<ToolModifier, SingleActivator> keys) {
      final bindings = EditorShortcutBindings();
      for (final definition in bindings.definitions) {
        final meaning = definition.toolModifier;
        if (meaning != null) {
          bindings.setActivators(definition.id, [?keys[meaning]]);
        }
      }
      ToolModifierKeys.bound = bindings.activatorsFor;
      addTearDown(() {
        ToolModifierKeys.bound = null;
        bindings.dispose();
      });
    }

    const ctrl = SingleActivator(modifiersAlone, control: true);
    const alt = SingleActivator(modifiersAlone, alt: true);

    testWidgets('the far corner on Ctrl: Ctrl anchors the opposite corner', (
      tester,
    ) async {
      rebound({ToolModifier.farCorner: ctrl});
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      env.commands.beginTransform();
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await dragOnLayer(tester, const Offset(70, 70), const Offset(95, 95));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      // 1.5× about the held TL corner (20,20), as Alt did on its own key.
      expect(inkAt(env.coordinator, 57, 57), isNonZero);
      expect(inkAt(env.coordinator, 80, 80), isNonZero);
      expect(
        inkAt(env.coordinator, 15, 15),
        0,
        reason: 'the far side stays — no scale about the centre',
      );
    });

    testWidgets('the add on Ctrl, the subtract on Alt: Ctrl at the press '
        'and Alt as the hand comes up intersect', (tester) async {
      rebound({
        ToolModifier.addToSelection: ctrl,
        ToolModifier.subtractFromSelection: alt,
      });
      final env = await pumpSelectionPanel(tester);
      await dragOnLayer(tester, const Offset(20, 20), const Offset(120, 120));
      final origin = tester.getTopLeft(find.byKey(layerKey));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      final hand = await tester.startGesture(origin + const Offset(70, 10));
      await tester.pump();
      await hand.moveTo(origin + const Offset(100, 80));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await hand.moveTo(origin + const Offset(140, 140));
      await tester.pump();
      await hand.up();
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

      final region = env.commands.region!;
      bool selects(double x, double y) =>
          region.containsPoint(CanvasPoint(x: x, y: y));
      expect(selects(45, 60), isFalse, reason: 'outside the drag');
      expect(selects(100, 60), isTrue, reason: 'in both');
      expect(selects(130, 130), isFalse, reason: 'outside the box');
    });
  });

  group('polygon', () {
    testWidgets('taps place vertices and the first one closes the outline', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      // Nothing is selected while the outline is still open — an unclosed
      // shape has not chosen anything yet.
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      await tapOnLayer(tester, const Offset(80, 80));
      expect(env.commands.polygonPoints, hasLength(3));
      expect(env.commands.region, isNull);

      // Tapping the first vertex again closes it.
      await tapOnLayer(tester, const Offset(20, 20));
      expect(env.commands.hasOpenPolygon, isFalse);
      final region = env.commands.region;
      expect(region, isNotNull);
      expect(region!.containsPoint(CanvasPoint(x: 60, y: 40)), isTrue);
      expect(region.containsPoint(CanvasPoint(x: 30, y: 70)), isFalse);
    });

    testWidgets('the confirm closes it too — a tablet has no Enter key', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      await tapOnLayer(tester, const Offset(80, 80));

      expect(env.commands.closePolygon(), isTrue);
      await tester.pump();
      expect(env.commands.hasOpenPolygon, isFalse);
      expect(env.commands.region, isNotNull);
    });

    testWidgets('an undone vertex leaves the rest of the outline standing', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      await tapOnLayer(tester, const Offset(80, 80));

      expect(env.commands.undoPolygonPoint(), isTrue);
      await tester.pump();
      expect(env.commands.polygonPoints, hasLength(2));
      expect(
        env.commands.region,
        isNull,
        reason: 'taking a vertex back is not a selection change',
      );
    });

    testWidgets('changing tool drops the trace; the region it never made '
        'is not affected', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      expect(env.commands.hasOpenPolygon, isTrue);

      await env.setTool(CanvasTool.brush);
      expect(env.commands.hasOpenPolygon, isFalse);
      expect(env.commands.region, isNull);
    });

    // 🗣️a-lone-alt-tap-leaves-the-held-range-deaf-Q1 (유저 2026-12-11):
    // 「누르는 동안만 바뀌는 도구는 내려놓기가 아니다 — 범위 · 다각형이 남는다」.
    testWidgets('a tool in hand only while it is held — Alt\'s eyedropper, '
        'held and let go — is not the tool put down: the trace goes on', (
      tester,
    ) async {
      final memory = ToolHoldMemory();
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
        toolHold: memory,
      );
      final held = holdOver(env.brush, memory: memory);
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      held.hold(CanvasTool.eyedropper);
      await tester.pump();
      expect(env.brush.value.tool, CanvasTool.eyedropper, reason: 'premise');
      held.release(keep: false);
      await tester.pump();
      expect(env.commands.hasOpenPolygon, isTrue);

      await tapOnLayer(tester, const Offset(80, 80));
      expect(env.commands.polygonPoints, hasLength(3), reason: 'it goes on');
    });

    testWidgets('a panel that mounts while a tool is held takes the tool the '
        'hold sprang from as the one put down: let go, the trace goes on', (
      tester,
    ) async {
      final memory = ToolHoldMemory();
      var mounted = 0;
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
        toolHold: memory,
        panelKey: () => ValueKey<int>(mounted),
      );
      final held = holdOver(env.brush, memory: memory);
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      held.hold(CanvasTool.eyedropper);
      await tester.pump();
      // Another panel, as a tab switched under the pen's tail turned over.
      mounted += 1;
      await env.setTool(CanvasTool.eyedropper);
      expect(env.commands.hasOpenPolygon, isTrue, reason: 'premise');
      held.release(keep: false);
      await tester.pump();
      expect(env.commands.hasOpenPolygon, isTrue);
    });

    // TS6 (유저: 폴리곤필 첫번째 점 찍을때 동그란 포인트 바로 보이게해줬으면함.
    // 지금은 세번째 포인트 찍어야 보여서 첫번째 점 찍은건지 만건지 모르겠음).
    //
    // ⛔The ring used to wait for `canClosePolygon`, on the grounds that it
    // must not promise a tap that would do nothing. The user's answer widened
    // the promise instead of hiding it: a tap there ENDS the trace, closing
    // when it can and abandoning when it cannot ("불가능할땐 그냥
    // 취소시켜버리면 되잖아. 클튜도 그렇게해"). So it is honest from the first
    // vertex — which is also the only thing that says the vertex landed.
    SelectionAntsPainter? antsPainter(WidgetTester tester) {
      for (final paint in tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byKey(layerKey),
          matching: find.byType(CustomPaint),
        ),
      )) {
        final painter = paint.painter;
        if (painter is SelectionAntsPainter) {
          return painter;
        }
      }
      return null;
    }

    testWidgets('the close ring is up from the FIRST vertex', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      expect(antsPainter(tester)?.closeTarget, isNull, reason: 'nothing open');

      await tapOnLayer(tester, const Offset(20, 20));
      expect(antsPainter(tester)?.closeTarget, CanvasPoint(x: 20, y: 20));
      expect(
        antsPainter(tester)?.closeTargetArmed,
        isFalse,
        reason: 'it can only abandon yet, and it says so',
      );

      await tapOnLayer(tester, const Offset(80, 20));
      await tapOnLayer(tester, const Offset(80, 80));
      expect(antsPainter(tester)?.closeTargetArmed, isTrue);
      expect(env.commands.canClosePolygon, isTrue);
    });

    testWidgets('🚨the trace stays drawn while another tool is held over it — '
        'its line and its close ring', (tester) async {
      final memory = ToolHoldMemory();
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
        toolHold: memory,
      );
      final held = holdOver(env.brush, memory: memory);
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));

      held.hold(CanvasTool.eyedropper);
      await tester.pump();
      expect(env.brush.value.tool, CanvasTool.eyedropper, reason: 'premise');
      expect(antsPainter(tester)?.closeTarget, CanvasPoint(x: 20, y: 20));
      expect(antsPainter(tester)?.openTrails.single, hasLength(2));
      held.release(keep: false);
      await tester.pump();
      expect(antsPainter(tester)?.closeTarget, CanvasPoint(x: 20, y: 20));
    });

    testWidgets('tapping the ring before it can close ABANDONS the trace', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      await tapOnLayer(tester, const Offset(20, 20));
      await tapOnLayer(tester, const Offset(80, 20));
      expect(env.commands.polygonPoints, hasLength(2));

      await tapOnLayer(tester, const Offset(20, 20));
      expect(
        env.commands.hasOpenPolygon,
        isFalse,
        reason: 'two vertices enclose nothing, so the tap ends it',
      );
      expect(
        env.commands.region,
        isNull,
        reason: 'and nothing was selected on the way out',
      );
    });

    testWidgets('the rubber band follows the pointer and stops at the vertex', (
      tester,
    ) async {
      // 유저: "직선이 커서를 따라 이동하고 찍히면 고정이란 느낌 나야하는데
      // 그게 없음." The band IS the whole drawing while there is one vertex,
      // which is why the vertices themselves wear no dot.
      await pumpSelectionPanel(tester, shapeKind: CanvasShapeKind.polygon);
      await tapOnLayer(tester, const Offset(20, 20));

      final cursor = antsPainter(tester)?.cursor;
      expect(cursor, isNotNull, reason: 'a vertex-tapping shape has a band');

      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      // A hover, not a drag: the band has to follow a pointer that is not
      // pressing anything, which is how a vertex is aimed with a pen or a
      // mouse. (A finger has no hover at all — there the band follows only
      // while the contact is down, which is that device's aiming window.)
      await gesture.addPointer(location: origin);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(origin + const Offset(60, 40));
      await tester.pump();
      expect(cursor!.value, const Offset(60, 40));

      // …and it keeps up without anyone rebuilding the layer: the notifier
      // is merged into the painter's own repaint.
      await gesture.moveTo(origin + const Offset(70, 50));
      await tester.pump();
      expect(cursor.value, const Offset(70, 50));
    });
  });

  testWidgets('R26 #15: NO frame under the playhead still selects — the '
      'region is view state; only pixel ops need a cel', (tester) async {
    final commands = CanvasSelectionCommands();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            coordinator: null,
            availableFrameKeys: const [],
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            historyManager: HistoryManager(),
            brushToolState: ValueNotifier(BrushToolState.defaults.copyWith(
              tool: CanvasTool.select,
            )),
            selectionCommands: commands,
            // The production no-frame configuration: the blank-canvas
            // placeholder carries the viewport.
            contentOverride: (context, viewport) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      find.byKey(layerKey),
      findsOneWidget,
      reason: 'the layer used to refuse to mount without a coordinator',
    );

    await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
    expect(
      commands.hasSelection,
      isTrue,
      reason: '"어느 상황에서든 무조건" — the marquee works on empty ground',
    );
  });

  // TS9 (유저: 지금 1핑거가 플립모드인데도 선택툴고르고 터치하면 선택이 작동함.
  // 명백한 버그지. 드로잉모드가 아닌이상은 툴이 작동하면 안되지).
  group('a finger only drives a tool when the one-finger slot draws', () {
    setUp(() {
      AppInput.settings.value = AppInput.settings.value.copyWith(
        touchDragOneFinger: CanvasTouchDragAction.flip,
      );
    });
    tearDown(() {
      AppInput.settings.value = AppInputSettings.testCorpusBaseline;
    });

    Future<void> dragWith(
      WidgetTester tester,
      PointerDeviceKind kind, {
      required Offset from,
      required Offset to,
    }) async {
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(origin + from, kind: kind);
      await tester.pump();
      await gesture.moveTo(origin + to);
      await tester.pump();
      await gesture.up();
      await tester.pump();
    }

    testWidgets('a touch marquee makes no selection; the pen still does', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      await dragWith(
        tester,
        PointerDeviceKind.touch,
        from: const Offset(20, 20),
        to: const Offset(70, 70),
      );
      expect(
        env.commands.hasSelection,
        isFalse,
        reason: 'the finger was flipping pages, not selecting',
      );

      await dragWith(
        tester,
        PointerDeviceKind.stylus,
        from: const Offset(20, 20),
        to: const Offset(70, 70),
      );
      expect(
        env.commands.hasSelection,
        isTrue,
        reason: 'the slot is about FINGERS — a pen is never in doubt',
      );
    });

    testWidgets('a touch cannot lay a polygon vertex either', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        shapeKind: CanvasShapeKind.polygon,
      );
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final finger = await tester.startGesture(
        origin + const Offset(20, 20),
        kind: PointerDeviceKind.touch,
      );
      await tester.pump();
      await finger.up();
      await tester.pump();
      expect(env.commands.polygonPoints, isEmpty);
    });
  });

  group('🚨F-68 ②: a PARTIAL lift', () {
    // 「그림의 일부가 1프레임 이상한곳에 생겼다가 사라짐 … 매번 다른데」.
    //
    // Every other lift in this file takes the WHOLE picture, and a coordinate
    // taken whole is the one case the lift already answered: it drops the
    // base's stale entry there. This rect cuts through the tiles along all
    // four edges, so there the lift takes only PART of a tile — and makes
    // TWO new tiles with no picture: the base's, emptied where the float
    // came from, and the float's own. The painter answered for the base with
    // the pre-erase tile, lifted pixels included, and for the float with
    // nothing. While the float sat still the two lies cancelled.
    //
    // ⛔The base must have been ON SCREEN first: the stale fallback only
    // answers with pictures that decoded, and a cold cache would let the
    // first test below pass on the bug. ↩️Since 2026-09-17 there is no
    // stale fallback to answer — a tile with no picture is pictured inside
    // the paint; the base is still put on screen first, as written.
    const from = Offset(150, 110);
    const to = Offset(390, 330);

    testWidgets('leaves no copy of what it took in the old place, and no '
        'hole in the float, on the frame the float moves', (tester) async {
      final env = await pumpSelectionPanel(tester, sourceDabs: widePicture);
      await settle(tester);
      await dragOnLayer(tester, from, to);
      await env.setTool(CanvasTool.move);
      // A MOVE DRAG, not an open box: the drag translates the float's own
      // surface on the very next frame, while a box's translation waits for
      // its preview image to decode — and that wait is a different question
      // from the one this pin asks.
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final hand = await tester.startGesture(origin + (from + to) / 2);
      await tester.pump();
      await hand.moveBy(const Offset(70, 50));
      // ⛔ONE frame, and no `runAsync` before the capture: the float has
      // moved and nothing the lift created has decoded yet.
      await tester.pump();
      final moved = await screenInkMask(tester);
      // ⛔Against the SAME frame state with its pictures landed: the finger
      // is still down, so the ants and the box sit exactly where they did.
      // Compared with a frame that had different chrome, the pixels under a
      // moved ant line count as ink gone — a first draft measured exactly
      // that and blamed it on the tiles.
      await settle(tester);
      final settled = await screenInkMask(tester);
      await hand.up();
      await tester.pump();
      final settledInk = settled.where((on) => on).length;
      final delta = inkDelta(moved, settled);
      expect(settledInk, greaterThan(0), reason: 'the picture has ink at all');
      expect(
        delta.ghost,
        0,
        reason:
            '${delta.ghost} pixels of artwork where the settled picture has '
            'none — what the lift took, drawn back in its old place',
      );
      expect(
        delta.hole,
        0,
        reason:
            '${delta.hole} of $settledInk pixels missing — the float had '
            'nothing to draw where it took only part of a tile',
      );
    });

    testWidgets('shows the picture whole on the frame it lifts', (
      tester,
    ) async {
      // The guard on the fix above, and why its two halves land together:
      // give the base the truth without giving the float pictures of its
      // own, and the lifted part vanishes on exactly this frame.
      final env = await pumpSelectionPanel(tester, sourceDabs: widePicture);
      await settle(tester);
      await dragOnLayer(tester, from, to);
      await env.setTool(CanvasTool.move);
      env.commands.beginTransform();
      await tester.pump();
      final lifted = await screenInkMask(tester);
      // ⛔Against the same box with its pictures landed, for the reason the
      // pin above gives: a frame with different chrome counts the ink under
      // an ant line as gone.
      await settle(tester);
      final settledLift = await screenInkMask(tester);
      final delta = inkDelta(lifted, settledLift);
      expect(
        delta.hole,
        0,
        reason: '${delta.hole} pixels of the picture gone on the lift frame',
      );
      expect(
        delta.ghost,
        0,
        reason: '${delta.ghost} pixels of ink the picture never had',
      );
    });
  });

  testWidgets('🚨a transform past the pasteboard wall builds only what can '
      'land — the preview buffer IS the wall, and everything inside the '
      'wall lands (C-ipad-crash)', (tester) async {
    // Scaled five times about its centre, a 60×40 picture spans
    // (-120,-80)..(180,120) and the pasteboard is (-60,-40)..(120,80).
    // Before the wall the resample built all 300×200 and the landing threw
    // two thirds of it away — at a phone's canvas size, hundreds of MB per
    // transform, and more for every larger scale.
    const canvasSize = CanvasSize(width: 60, height: 40);
    final wall = canvasSize.pasteboardAt(PasteboardReach.whole);
    final env = await pumpSelectionPanel(
      tester,
      tool: CanvasTool.move,
      canvasSize: canvasSize,
      sourceDabs: [
        for (var y = 2.0; y < 40; y += 3)
          for (var x = 2.0; x < 60; x += 3) dab(x, y),
      ],
    );
    env.commands.setRegion(
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 0, top: 0, right: 60, bottom: 40),
      ),
    );
    await tester.pump();

    debugLastResampledFloat = null;
    env.commands.beginTransform();
    await tester.pump();
    env.commands.editTransformValues(
      (now) => now.copyWith(
        tx: 0,
        ty: 0,
        rotationDegrees: 0,
        sx: 5,
        sy: 5,
      ),
    );
    await tester.pump();

    final previewed = debugLastResampledFloat;
    expect(previewed, isNotNull, reason: 'fixture: the preview resampled');
    final stamp = previewed!.stamp!;
    expect(
      (
        left: stamp.landingRect(previewed.center).left,
        top: stamp.landingRect(previewed.center).top,
        width: stamp.width,
        height: stamp.height,
      ),
      (
        left: wall.left,
        top: wall.top,
        width: wall.rightExclusive - wall.left,
        height: wall.bottomExclusive - wall.top,
      ),
      reason:
          'the whole picture is on screen, so the preview is the buffer '
          'Enter lands — and it stops at the wall',
    );

    await windowBehind(tester, () async => env.commands.applyTransform());
    await tester.pump();

    final right = wall.rightExclusive - 1;
    final bottom = wall.bottomExclusive - 1;
    for (final (x, y) in [
      (wall.left, wall.top),
      (right, wall.top),
      (wall.left, bottom),
      (right, bottom),
    ]) {
      expect(
        (inkAt(env.coordinator, x, y) >> 24) & 0xff,
        0xff,
        reason: 'the corner ($x,$y) of the wall is inside the picture',
      );
    }
  });

  /// 🚨★★★**A PENDING MOVE DOES NOT HOLD THE TIMELINE** — F-116 and F-86,
  /// 유저 2026-09-12: 「프레임 3개 그리고 … 버그나서 **타임라인쪽 조작이
  /// 안먹힘. 룰러쪽 선택해도 드래그안되고 화살표이동도 안먹고**」, and on
  /// 2026-09-17: 「둘다 해당 버그 상황에서 타임라인 조작 먹통되니까 원인 하나
  /// 공통되는거 있을거로 예상되니 근본/구조적으로 해결하고 법 통일」.
  ///
  /// R15-⑤ refuses every seek, scrub, row press and cut switch while an
  /// editing interaction is held, and that is right for a GESTURE: the
  /// playhead moves when the pen lifts, never under it. A pending session
  /// is not a gesture — the hand is already off it — and it was held only
  /// because the lift committed its erase, so walking away left a HOLE.
  /// `314aa6e8` stopped writing anything until the landing, and this is the
  /// consequence: there is nothing left behind to protect.
  ///
  /// ⛔The DRAG still holds it, and this asks for that too: what must come
  /// back to zero is the state after the hand lifts, not during it.
  group('a pending move does not hold the timeline', () {
    testWidgets('the hold is back to zero while the move is still pending', (
      tester,
    ) async {
      var held = 0;
      final env = await pumpSelectionPanel(
        tester,
        onSelectionInteractionChanged: (active) => held += active ? 1 : -1,
      );
      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      await moveBoxBy(tester, const Offset(10, 5));

      expect(
        env.commands.movePending,
        isTrue,
        reason: '🚨the session has to be OPEN or this proves nothing',
      );
      expect(
        held,
        0,
        reason:
            'the pending session is still holding the edit lock: every '
            'seek, scrub, row press and cut switch is refused while a box '
            'is open, which is 유저「타임라인쪽 조작이 안먹힘」',
      );
    });

    /// 🚨★★★**AND WALKING THE SHEET DOES NOT LAND IT** — 유저 2026-09-17:
    /// 「프레임이동이나 레이어이동등은 **착지시킬 이유가 없는것들은 착지안하고
    /// 편집중 그대로 유지**. 근데 여기서 **다른 도구 선택하는 등만 착지**
    /// 시키는거고」.
    ///
    /// ⛔This case only became possible with the lock gone: before it, the
    /// seek was refused outright, so a frame move never arrived here at all
    /// (🧪measured 2026-09-17: with a box open, next-frame left the playhead
    /// at 0 of 24).
    testWidgets('a cel change keeps the selection and lands NOTHING', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      final first = env.coordinator.activeFrameKey;
      final before = surfaceRgbaInPlace(
        env.coordinator.currentSurfaceOf(first),
        30,
        30,
      );
      expect(before, isNonZero, reason: 'the fixture premise');

      await dragOnLayer(tester, const Offset(20, 20), const Offset(70, 70));
      await env.setTool(CanvasTool.move);
      await moveBoxBy(tester, const Offset(10, 5));
      expect(env.commands.movePending, isTrue, reason: 'the session opened');

      // Walk to the next cel, the way a seek does.
      final next = BrushCanvasFixture.createFrameKeys()[1];
      env.coordinator.selectFrame(next);
      await env.setTool(CanvasTool.move);

      expect(
        surfaceRgbaInPlace(env.coordinator.currentSurfaceOf(first), 30, 30),
        before,
        reason:
            'the frame we walked away from was WRITTEN: a seek is not an '
            'ending, and landing here puts the user\'s edit into a frame '
            'they were only passing through',
      );
      expect(
        env.commands.hasSelection,
        isTrue,
        reason:
            'F-86: 「선택툴 선택한채로 프레임이나 인덱스 이동하면 사라지는데 '
            '뭘 하든 안사라지도록」 — the region walks with you',
      );
      expect(
        env.commands.movePending,
        isFalse,
        reason:
            'the float belonged to the cel we left; the next move lifts '
            'afresh from the one we are standing on',
      );
    });
  });

  /// 🚨★★★**F-108 — 암시적 모양은 선택이 아니다, 확정하고 되돌린 뒤에도.**
  ///
  /// > 「선택툴 안하고 그냥 변형사용시 … **변형하고 확정하고 되돌리면 선택툴의
  /// > 개미행렬이 남아있음. 그 상태에서 컨트롤d눌러야 되는 그런상황발생.** 아마
  /// > 그냥변형해도 선택툴이 작동되는게 로직인거같은데 그러지않도록. **법
  /// > 통합하되 그런부분은 제대로 독립**」 (유저 2026-09-12)
  ///
  /// R26 #13 already decided this and the confirm and the revert both honour
  /// it. What did not was everything DOWNSTREAM of the channel: the box was
  /// written there as an ordinary region, and that channel is what the lift
  /// captures as `regionBefore` and what the stroke clip reads. So the undo
  /// faithfully restored a selection the user never made.
  ///
  /// ⛔**한 필드가 두 질문에 답하고 있었다** — 「무슨 모양이 그려져 있나」와
  /// 「사용자가 무엇을 골랐나」. 이제 채널이 둘을 따로 답한다(`region` ·
  /// `liveShape`), 그래서 **바깥에서 잘못된 쪽을 읽을 수가 없다.**
  group('a transform with nothing selected is not a selection', () {
    testWidgets('the box is on the canvas and NOT in the document', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      expect(env.commands.hasRegion, isFalse, reason: 'the premise');

      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(30, 30), const Offset(40, 35));

      expect(
        env.commands.movePending,
        isTrue,
        reason: '🚨the implicit session has to be OPEN or this proves nothing',
      );
      expect(
        env.commands.liveShape,
        isNotNull,
        reason: 'the box IS on screen — that is what is being transformed',
      );
      expect(
        env.commands.region,
        isNull,
        reason:
            '유저: 「그냥변형해도 선택툴이 작동되는게 로직인거같은데 '
            '그러지않도록」 — nothing was selected, so nothing clips a stroke '
            'and nothing is captured as the undo\'s 「before」',
      );
    });

    testWidgets('and confirming then undoing does not resurrect one', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(tester);
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(30, 30), const Offset(40, 35));
      expect(env.commands.movePending, isTrue, reason: 'the session opened');

      env.commands.confirmPendingMove();
      await tester.pump();
      expect(
        env.commands.hasRegion,
        isFalse,
        reason: 'R26 #13: the confirm ends it — the premise for the undo',
      );

      env.history.undo();
      await tester.pump();
      expect(
        env.commands.hasRegion,
        isFalse,
        reason:
            '유저: 「변형하고 확정하고 되돌리면 선택툴의 개미행렬이 남아있음. '
            '그 상태에서 컨트롤d눌러야 되는」',
      );

      env.history.redo();
      await tester.pump();
      expect(
        env.commands.hasRegion,
        isFalse,
        reason: '리두도 같은 순서 문제를 갖는다 — 되살릴 선택이 애초에 없다',
      );
    });

    /// 🚨F-401 — 유저 2026-10-19: 「변형도구로 움직이고 확정안누르고 지우개등
    /// 도구바꿈. 그림은 확정되있음. 다시 한번 더 변형도구로 움직이면 빨간
    /// 변형도구 라인 뒤에 개미행렬이 보임. 그 상태서 확정짓거나 하면
    /// 개미행렬이 존재함」.
    ///
    /// A painting tool takes the selection layer down, and the move lands on
    /// the way out. The made-up box has to go with it — and the layer that
    /// mounts again must not take what it finds for a selection.
    testWidgets('a painting tool between two moves leaves no selection '
        'behind', (tester) async {
      final env = await pumpSelectionPanel(tester);
      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(30, 30), const Offset(40, 35));
      expect(env.commands.movePending, isTrue, reason: 'the session opened');

      await env.setTool(CanvasTool.eraser);
      // The unmount lands a frame later — history never runs in a build.
      await tester.pump();
      await tester.pump();
      await settle(tester);
      expect(
        env.commands.movePending,
        isFalse,
        reason: '「그림은 확정되있음」 — the premise',
      );
      expect(
        env.commands.liveShape,
        isNull,
        reason: 'the box closed, and the shape it framed went with it',
      );

      await env.setTool(CanvasTool.move);
      await dragOnLayer(tester, const Offset(40, 35), const Offset(50, 40));
      expect(
        env.commands.movePending,
        isTrue,
        reason: '🚨the second session has to be OPEN or this proves nothing',
      );
      expect(
        antsOnScreen(tester)!.committedRegion,
        isNull,
        reason: '「다시 한번 더 변형도구로 움직이면 빨간 변형도구 라인 뒤에 '
            '개미행렬이 보임」',
      );

      env.commands.confirmPendingMove();
      await tester.pump();
      expect(
        env.commands.liveShape,
        isNull,
        reason: '「그 상태서 확정짓거나 하면 개미행렬이 존재함」',
      );
      expect(antsOnScreen(tester)!.committedRegion, isNull);
    });

    /// The other half of F-401: the layer that mounts again copies the
    /// shape from the channel — and has to copy what it IS with it. It took
    /// the shape and started its flag at false, which made the move tool's
    /// box a selection with ants.
    testWidgets('a layer mounting on a made-up shape does not take it for '
        'a selection', (tester) async {
      final env = await pumpSelectionPanel(tester, tool: CanvasTool.eraser);
      env.commands.setRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 20, top: 20, right: 70, bottom: 70),
        ),
        implicit: true,
      );
      await tester.pump();
      expect(env.commands.region, isNull, reason: 'the premise: not chosen');

      // ⚠️THE FIRST FRAME, not the settled one: the channel's next ping
      // puts a wrong copy right a microtask later, after it has been drawn
      // — and one frame of ants is ants (measured: a mount that dropped
      // the flag passed a check made after `setTool`).
      SelectionAntsPainter? firstFrame;
      var drawn = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        drawn = true;
        firstFrame = antsOnScreen(tester);
      });
      await env.setTool(CanvasTool.move);
      expect(drawn, isTrue, reason: 'the mount drew a frame');
      expect(firstFrame, isNotNull, reason: 'the layer mounted on it');
      expect(firstFrame!.committedRegion, isNull);
      expect(antsOnScreen(tester)!.committedRegion, isNull);
    });
  });

  /// 🚨I-23 — 유저 2026-09-30: 「근데 지금 보니까 페이스트보드 밖도
  /// 선택가능하네? 해당부분 안으로만 가능하게 구조적으로 변경하면서 작업」.
  ///
  /// The doors, driven through the real panel: a drawn outline and a
  /// transform's landing are cut at the pasteboard wall. A 200×150 canvas
  /// puts the right wall at x = 400, which a pointer on the 800-wide test
  /// view can reach — and the viewport is identity, so widget offsets ARE
  /// canvas coordinates.
  group('a selection stops at the pasteboard wall', () {
    const small = CanvasSize(width: 200, height: 150);
    final wall = small.pasteboardAt(PasteboardReach.whole).rect;

    void expectInsideTheWall(
      ({double left, double top, double right, double bottom}) box,
    ) {
      expect(box.left, greaterThanOrEqualTo(wall.left));
      expect(box.top, greaterThanOrEqualTo(wall.top));
      expect(box.right, lessThanOrEqualTo(wall.right));
      expect(box.bottom, lessThanOrEqualTo(wall.bottom));
    }

    testWidgets('a marquee dragged past the wall lands cut at it, and the '
        'live outline shows the cut before the release', (tester) async {
      final env = await pumpSelectionPanel(tester, canvasSize: small);
      expect(wall.right, 400, reason: 'the premise: the wall is reachable');
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(
        origin + const Offset(300, 100),
      );
      await tester.pump();
      await gesture.moveTo(origin + const Offset(480, 200));
      await tester.pump();

      final live = antsOnScreen(tester)!.outlines;
      expect(live, isNotEmpty, reason: 'the drag is tracing');
      for (final point in [for (final shape in live) ...shape.points]) {
        expect(point.x, lessThanOrEqualTo(wall.right), reason: '$point');
      }

      await gesture.up();
      await tester.pump();
      final region = env.commands.region!;
      expectInsideTheWall(region.selectedBounds);
      expect(region.selectedBounds.left, 300, reason: 'the near side stays');
      expect(region.selectedBounds.right, wall.right);
      expect(region.containsPoint(CanvasPoint(x: 390.5, y: 150.5)), isTrue);
      expect(
        region.containsPoint(CanvasPoint(x: 410.5, y: 150.5)),
        isFalse,
        reason: 'past the wall',
      );
    });

    testWidgets('a lasso dragged past the wall lands cut at it', (
      tester,
    ) async {
      final env = await pumpSelectionPanel(
        tester,
        canvasSize: small,
        shapeKind: CanvasShapeKind.lasso,
      );
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(origin + const Offset(350, 50));
      await tester.pump();
      for (final point in const [
        Offset(450, 80),
        Offset(460, 180),
        Offset(340, 200),
      ]) {
        await gesture.moveTo(origin + point);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();

      final region = env.commands.region!;
      expectInsideTheWall(region.selectedBounds);
      expect(region.containsPoint(CanvasPoint(x: 390.5, y: 120.5)), isTrue);
      expect(
        region.containsPoint(CanvasPoint(x: 420.5, y: 120.5)),
        isFalse,
        reason: 'the lasso went there; the selection does not',
      );
    });

    testWidgets('a move carried past the wall SHOWS the whole drag and '
        'LANDS cut at the wall', (tester) async {
      // Ink under the selection, so the move has pixels to lift.
      final env = await pumpSelectionPanel(
        tester,
        canvasSize: small,
        sourceDabs: [dab(340, 70), dab(360, 90)],
      );
      await dragOnLayer(tester, const Offset(320, 50), const Offset(380, 110));
      await env.setTool(CanvasTool.move);

      // A quadrant midpoint of the 60×60 box — clear of every handle and of
      // the anchor cross (see [insideOffTheCross]).
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final gesture = await tester.startGesture(origin + const Offset(335, 65));
      await tester.pump();
      await gesture.moveTo(origin + const Offset(385, 65));
      await tester.pump();
      expect(
        env.commands.transformValues?.tx,
        50,
        reason:
            '「편집값은 절대값」: the box carries the whole drag, the part past '
            'the wall included',
      );
      await gesture.up();
      await tester.pump();

      env.commands.confirmPendingMove();
      await tester.pump();
      final region = env.commands.region!;
      expect(region.selectedBounds.left, 370, reason: 'moved +50');
      expect(region.selectedBounds.right, wall.right, reason: 'cut there');
      expect(region.containsPoint(CanvasPoint(x: 390.5, y: 80.5)), isTrue);
      expect(region.containsPoint(CanvasPoint(x: 410.5, y: 80.5)), isFalse);
    });

    testWidgets('a whole-wall selection scaled up lands as the wall itself, '
        'and the next box opens inside it', (tester) async {
      final env = await pumpSelectionPanel(
        tester,
        tool: CanvasTool.move,
        canvasSize: small,
      );
      env.commands.applyRegion(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(
            left: wall.left,
            top: wall.top,
            right: wall.right,
            bottom: wall.bottom,
          ),
        ),
      );
      await tester.pump();

      env.commands.beginTransform();
      await tester.pump();
      env.commands.editTransformValues(
        (now) => now.copyWith(
          tx: 0,
          ty: 0,
          rotationDegrees: 0,
          sx: 2,
          sy: 2,
        ),
      );
      await tester.pump();
      await windowBehind(tester, () async => env.commands.applyTransform());
      await tester.pump();

      final box = env.commands.region!.selectedBounds;
      expect(
        (box.left, box.top, box.right, box.bottom),
        (wall.left, wall.top, wall.right, wall.bottom),
        reason: 'twice the wall, cut at the wall, is the wall',
      );

      env.commands.beginTransform();
      await tester.pump();
      final chrome = chromeOnScreen(tester);
      expect(chrome, isNotNull, reason: 'a second box opened');
      for (final corner in chrome!.box) {
        expect(corner.dx, inInclusiveRange(wall.left - 1, wall.right + 1));
        expect(corner.dy, inInclusiveRange(wall.top - 1, wall.bottom + 1));
      }
    });
  });
}

/// What paints a rect of [rect] among the rest — `paints..rect` reads only
/// the next rect drawn, and the mark the hand is on is not the first.
PaintPattern _drawsRect(Rect rect) => paints
  ..something(
    (method, arguments) => method == #drawRect && arguments.first == rect,
  );
