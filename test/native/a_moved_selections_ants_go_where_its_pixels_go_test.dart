import 'dart:async' show Completer;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart'
    show BrushCanvasPanel;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/viewport_transform_matrix.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/settle_async.dart';
import '../helpers/transform_tool_on_canvas.dart';
import '../helpers/wait_window.dart' show theStepUnderWayLands;

/// 🚨★A BOX THAT ONLY MOVES THE SELECTION MOVES ITS TOLD ANTS AS ITS PIXELS
/// MOVE (관제 2026-11-26, the H84 investigation's 「pure move」 row): the
/// standing selection's outline, walked once, moved by the whole canvas
/// pixels the floats are drawn at — in their frame, through the same view,
/// with no region anew and no wait for the GPU a step. On the grid, walking
/// pixels (F-591), and by the ROUNDED offset the pixels take.
void main() {
  opensTheEnginesScreens();

  /// The bounds of every outline a frame of [ants] lays its white
  /// under-stroke along — the box's chrome, in the session's colour, is
  /// none of them.
  List<Rect> outlinesPainted(SelectionAntsPainter ants) {
    final paths = <Rect>[];
    expect(
      (Canvas canvas) => ants.paint(canvas, const Size(800, 600)),
      paints..everything((method, arguments) {
        final paint = arguments.length > 1 ? arguments[1] : null;
        if (method == #drawPath &&
            paint is Paint &&
            paint.style == PaintingStyle.stroke &&
            paint.color == const Color(0xFFFFFFFF)) {
          paths.add((arguments.first as Path).getBounds());
        }
        return true;
      }),
    );
    return paths;
  }

  /// [region]'s pixel outline moved [by] canvas pixels, on the screen of
  /// [ants]' view.
  Rect outlineOf(
    CanvasSelectionRegion region,
    SelectionAntsPainter ants, {
    CanvasPoint? by,
  }) {
    final view = viewportTransformMatrix(ants.viewport)
      ..translateByDouble(by?.x ?? 0, by?.y ?? 0, 0, 1);
    return region.pixelContours.path.transform(view.storage).getBounds();
  }

  Matcher near(Rect rect) => predicate<Rect>(
    (bounds) =>
        (bounds.left - rect.left).abs() < 0.01 &&
        (bounds.top - rect.top).abs() < 0.01 &&
        (bounds.right - rect.right).abs() < 0.01 &&
        (bounds.bottom - rect.bottom).abs() < 0.01,
    'near $rect',
  );

  /// The offset the floats' own pixels are drawn at — the layer draws them
  /// itself here, there being no composite behind it.
  CanvasPoint floatsDrawnBy(WidgetTester tester) {
    final painter = tester
        .widget<CustomPaint>(
          find.byKey(const ValueKey<String>('transform-resample-preview')),
        )
        .painter! as SelectionFloatPainter;
    final offsets = {for (final float in painter.floats) float.surfaceOffset};
    expect(offsets, hasLength(1), reason: '⛔premise: one offset');
    return offsets.single;
  }

  // Told at once: time stands still here.
  Future<void> toldAtOnce(CanvasSelectionRegion _) => Future<void>.value();

  testWidgets('🚨a move\'s ants go round the standing selection moved as '
      'its pixels are, tick by tick, and wait for the GPU at no tick', (
    tester,
  ) async {
    final env = await pumpTransformTool(tester, runsAskedAhead: toldAtOnce);
    final gesture = await pressOnTransformLayer(
      tester,
      const Offset(330, 230),
    );
    final origin = tester.getTopLeft(find.byKey(transformToolLayerKey));
    // The lift's first frame is the press's; the ticks after it count.
    await gesture.moveTo(origin + const Offset(332, 231));
    await tester.pump();
    final waits = debugWaitsHere;
    for (final to in const [Offset(337, 236), Offset(345, 241)]) {
      await gesture.moveTo(origin + to);
      await tester.pump();
      final ants = antsOnScreen(tester);
      expect(
        ants.committedRegion,
        isNot(same(transformToolSquare)),
        reason: '⛔premise: the box moved it',
      );
      final by = floatsDrawnBy(tester);

      expect(
        outlinesPainted(ants),
        [near(outlineOf(transformToolSquare, ants, by: by))],
      );
    }
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU at a tick');

    await gesture.up();
    await tester.pump();
    final moved = outlinesPainted(antsOnScreen(tester));
    // A whole-pixel move lands its outline where its pixels went: the
    // landing's region is the square moved by whole pixels, and a pixel's
    // centre moves with it.
    final commands = env.commands;
    commands.confirmPendingMove();
    await tester.pump();
    expect(
      outlinesPainted(antsOnScreen(tester)),
      [near(moved.single)],
      reason: 'the landing\'s first frame',
    );
    await tester.pump();
    final landed = antsOnScreen(tester);
    expect(landed.committedRegion, same(commands.region));
    expect(outlinesPainted(landed), [near(moved.single)]);
    expect(
      outlinesPainted(landed),
      [near(outlineOf(commands.region!, landed))],
      reason: 'its own, told',
    );
  });

  // A move typed as a fraction: the pixels land at the rounded offset
  // (`BrushStampImage.landingRect`); a selection moved the fraction would
  // take its pixels by centre a pixel off them, here.
  final fractional = CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(
      left: 300.3,
      top: 200,
      right: 360.3,
      bottom: 260,
    ),
  );

  testWidgets('🚨a fractional move puts the ants on the pixels\' rounded '
      'offset, not the fraction', (tester) async {
    final env = await pumpTransformTool(
      tester,
      selected: false,
      runsAskedAhead: toldAtOnce,
    );
    env.commands.setRegion(fractional);
    await tester.pump();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(tx: 3.4));
    await tester.pump();
    await tester.pump();
    final ants = antsOnScreen(tester);
    final by = floatsDrawnBy(tester);
    expect(by, CanvasPoint(x: 3, y: 0), reason: '⛔premise: rounded');
    final onThePixels = outlineOf(fractional, ants, by: by);
    expect(
      outlineOf(fractional.translated(dx: 3.4, dy: 0), ants),
      isNot(near(onThePixels)),
      reason: '⛔premise: the fraction walked lies off the pixels',
    );

    expect(outlinesPainted(ants), [near(onThePixels)]);
    expect(
      outlineOf(ants.committedRegion!, ants),
      near(onThePixels),
      reason: 'the box\'s shape, where the confirm puts it',
    );
  });

  testWidgets('🚨a fractional move lands the selection on its pixels\' '
      'rounded offset, its ants not stepping as it is told', (tester) async {
    final env = await pumpTransformTool(
      tester,
      selected: false,
      runsAskedAhead: toldAtOnce,
    );
    final commands = env.commands;
    commands.setRegion(fractional);
    await tester.pump();
    await tester.pump();
    commands.editTransformValues((now) => now.copyWith(tx: 3.4));
    await tester.pump();
    await tester.pump();
    final moving = antsOnScreen(tester);
    final onThePixels = outlineOf(fractional, moving, by: floatsDrawnBy(tester));

    commands.confirmPendingMove();
    await tester.pump();
    await tester.pump();
    final landed = antsOnScreen(tester);
    expect(landed.committedRegion, same(commands.region));
    expect(outlineOf(commands.region!, landed), near(onThePixels));
    expect(outlinesPainted(landed), [near(onThePixels)]);
  });

  // The same fraction as every point of a quad or a grid moved by it: the
  // box only moves what it holds, and lands it as a move does.
  for (final (mode, points) in [
    (TransformMode.perspective, 4),
    (TransformMode.mesh, 16),
  ]) {
    testWidgets('🚨${mode.name}: every point moved by a fraction lands the '
        'selection on its pixels\' rounded offset', (tester) async {
      final env = await pumpTransformTool(
        tester,
        options: TransformToolOptions(mode: mode),
        selected: false,
        runsAskedAhead: toldAtOnce,
      );
      final commands = env.commands;
      commands.setRegion(fractional);
      await tester.pump();
      await tester.pump();
      for (var point = 0; point < points; point += 1) {
        commands.editWarpPoint(
          point,
          (now) => CanvasPoint(x: now.x + 3.4, y: now.y),
        );
      }
      await tester.pump();
      await tester.pump();
      final moving = antsOnScreen(tester);
      final by = floatsDrawnBy(tester);
      expect(by, CanvasPoint(x: 3, y: 0), reason: '⛔premise: rounded');
      final onThePixels = outlineOf(fractional, moving, by: by);
      expect(outlinesPainted(moving), [near(onThePixels)]);

      commands.applyTransform();
      await tester.pump();
      await tester.pump();
      // A resample's landing is a step on one block: it lands once worked
      // out (a-single-cel-confirm-still-waits-for-the-gpu-in-its-step-Q1 = a).
      await theStepUnderWayLands(tester);
      final landed = antsOnScreen(tester);
      expect(landed.committedRegion, same(commands.region));
      expect(outlineOf(commands.region!, landed), near(onThePixels));
      expect(outlinesPainted(landed), [near(onThePixels)]);
    });
  }

  // 🗣️유저 2026-11-26 13:33 (card the-ui-isolate-still-waits-for-the-gpu-in-
  // places-Q5 = 「픽셀을 따른다(같이 세움)」): a box that RESAMPLES what it
  // holds puts the ants up with the pixels it shows — the selection where
  // the box took it as that resample was asked, its runs asked with the
  // laying — a beat behind the box's frame, and no wait for the GPU.
  // ↩️Till then this file pinned the other way: 「a turn's ants are the box's
  // shape, walked in its frame, though the selection's runs are told」 —
  // H84's ants in the box's frame (관제 2026-11-26), a frame ahead of the
  // resampled pixels and a wait for the GPU each step.
  group('🚨a box that resamples puts its ants up with the pixels it shows', () {
    /// The fixture's square, a region of this test's own ([toldSquare]).
    late CanvasSelectionRegion square;
    setUp(() => square = CanvasSelectionRegion(transformToolSquare.steps));

    /// What the floats are drawn as this frame.
    List<SelectionFloatPaint> floatsDrawn(WidgetTester tester) => (tester
                .widget<CustomPaint>(
                  find.byKey(
                    const ValueKey<String>('transform-resample-preview'),
                  ),
                )
                .painter!
            as SelectionFloatPainter)
        .floats;

    /// The selection the one float's resample on the screen was shown with
    /// — null while none is shown.
    CanvasSelectionRegion? shownWith(WidgetTester tester) {
      final floats = floatsDrawn(tester);
      expect(floats, hasLength(1), reason: '⛔premise: one float');
      return floats.single.resampled?.selection;
    }

    /// This frame's ants go round what its pixels are shown with — where no
    /// resample is shown, the standing selection where its own pixels are.
    void expectWithThePixels(WidgetTester tester) {
      final ants = antsOnScreen(tester);
      final shown = shownWith(tester);
      expect(outlinesPainted(ants), [
        near(
          shown == null
              ? outlineOf(square, ants, by: floatsDrawnBy(tester))
              : outlineOf(shown, ants),
        ),
      ]);
    }

    /// Lends both clocks till the resample shown is the box's as it stands,
    /// each frame on the way going round its pixels; what it was shown
    /// with.
    Future<CanvasSelectionRegion> caughtUp(WidgetTester tester) async {
      expect(
        await settleAsync(
          tester,
          () => identical(
            shownWith(tester),
            antsOnScreen(tester).committedRegion,
          ),
          everyFrame: () => expectWithThePixels(tester),
        ),
        isTrue,
        reason: 'the resample and its selection told',
      );
      return shownWith(tester)!;
    }

    /// A step of the box ([step]) after the one before it is shown: its
    /// first frame shows the pixels and ants before it, and every frame
    /// till it is shown goes round its pixels, waiting for no GPU.
    Future<void> stepsWithThePixels(
      WidgetTester tester,
      Future<void> Function() step,
    ) async {
      final before = await caughtUp(tester);
      final waits = debugWaitsHere;
      final reads = EngineStampPictures.debugReadBack;
      await step();
      await tester.pump();
      final ants = antsOnScreen(tester);
      expect(
        ants.committedRegion,
        isNot(same(before)),
        reason: '⛔premise: the box stepped on',
      );
      // ⚠️Its bounds, not its outline: walking the box's shape here would
      // wait for the GPU in the test's name, and hand the ants a walk done.
      expect(
        ants.committedRegion!.selectedBounds,
        isNot(before.selectedBounds),
        reason: '⛔premise: the box\'s shape now lies off the one shown',
      );
      expect(shownWith(tester), same(before), reason: '⛔premise: unshown');

      expect(
        outlinesPainted(ants),
        [near(outlineOf(before, ants))],
        reason: 'the ants of the pixels shown, not of the box\'s numbers',
      );
      final now = await caughtUp(tester);
      expect(now, isNot(same(before)));
      // ⚠️This host has no composite behind it, so the layer draws the
      // resample's picture itself, read back from the engine — a wait the
      // canvas's composite never asks (`FloatResampleShown.picture`).
      // Every other wait is the ants'.
      expect(
        debugWaitsHere - waits,
        EngineStampPictures.debugReadBack - reads,
        reason: 'a wait for the GPU at a step, past the picture read back',
      );
    }

    /// The square, its runs told: its ants up. ⚠️A region of its own: the
    /// fixture's is asked ahead in another test's clock, whose turns end
    /// with it — and with them what it was told.
    Future<TransformToolOnCanvas> toldSquare(
      WidgetTester tester, {
      TransformMode mode = TransformMode.normal,
      Future<void> Function(CanvasSelectionRegion region)? runsAskedAhead,
    }) async {
      final env = await pumpTransformTool(
        tester,
        options: TransformToolOptions(mode: mode),
        selected: false,
        runsAskedAhead: runsAskedAhead,
      );
      env.commands.setRegion(square);
      await tester.pump();
      await tester.pump();
      expect(
        await settleAsync(
          tester,
          () => outlinesPainted(antsOnScreen(tester)).isNotEmpty,
        ),
        isTrue,
        reason: '⛔premise: the square\'s runs told',
      );
      return env;
    }

    // Typed in the tool settings panel: the box's numbers, its flips and its
    // warp points.
    for (final (name, mode, first, then) in <(
      String,
      TransformMode,
      void Function(CanvasSelectionCommands),
      void Function(CanvasSelectionCommands),
    )>[
      (
        'a turn typed',
        TransformMode.normal,
        (commands) => commands.editTransformValues(
          (now) => now.copyWith(rotationDegrees: 30),
        ),
        (commands) => commands.editTransformValues(
          (now) => now.copyWith(rotationDegrees: 45),
        ),
      ),
      (
        'a scale typed',
        TransformMode.normal,
        (commands) =>
            commands.editTransformValues((now) => now.copyWith(sx: 1.5)),
        (commands) => commands.editTransformValues(
          (now) => now.copyWith(sx: 1.5, sy: 0.6),
        ),
      ),
      // A flip of the square stands on its own bounds: the step after it
      // is a turn.
      (
        'a flip, turned',
        TransformMode.normal,
        (commands) => commands.flipTransform(horizontal: true),
        (commands) => commands.editTransformValues(
          (now) => now.copyWith(rotationDegrees: 30),
        ),
      ),
      (
        'a 퍼스 point typed',
        TransformMode.perspective,
        (commands) => commands.editWarpPoint(
          2,
          (now) => CanvasPoint(x: now.x + 6, y: now.y + 2),
        ),
        (commands) => commands.editWarpPoint(
          2,
          (now) => CanvasPoint(x: now.x + 6, y: now.y + 4),
        ),
      ),
      (
        'a 메쉬 point typed',
        TransformMode.mesh,
        // The top row's second point (320,200): it moves the bounds.
        (commands) => commands.editWarpPoint(
          1,
          (now) => CanvasPoint(x: now.x, y: now.y - 8),
        ),
        (commands) => commands.editWarpPoint(
          1,
          (now) => CanvasPoint(x: now.x + 6, y: now.y - 6),
        ),
      ),
    ]) {
      testWidgets('$name: each step\'s ants go up in the frame its pixels '
          'do, and wait for the GPU at no step', (tester) async {
        final env = await toldSquare(tester, mode: mode);
        // The first opens the box and lifts what it holds.
        first(env.commands);
        await tester.pump();
        expect(shownWith(tester), isNull, reason: '⛔premise: none shown');
        expectWithThePixels(tester);

        await stepsWithThePixels(tester, () async => then(env.commands));
      });
    }

    testWidgets('a resample laid before its selection\'s runs are told is '
        'shown once they are, pixels and ants in one frame', (tester) async {
      // The square's own runs as the panel asks them; the box's, held.
      final held = Completer<void>();
      final env = await toldSquare(
        tester,
        runsAskedAhead: (region) => identical(region, square)
            ? region.askRunsAhead()
            : held.future.then((_) => region.askRunsAhead()),
      );
      env.commands.editTransformValues(
        (now) => now.copyWith(rotationDegrees: 30),
      );
      await tester.pump();
      // Long past a laying, every frame on the way with the pixels.
      await lendBothClocks(
        tester,
        rounds: 30,
        everyFrame: () => expectWithThePixels(tester),
      );
      expect(shownWith(tester), isNull, reason: 'untold: none shown');

      held.complete();
      final shown = await caughtUp(tester);
      expect(shown, same(antsOnScreen(tester).committedRegion));
    });

    // A move, and the box back where it stood.
    for (final tx in [5.0, 0.0]) {
      testWidgets('a turn typed back to a move by $tx: the frame still '
          'showing the turn\'s pixels shows its ants, and the next the '
          'move\'s own', (tester) async {
        final env = await toldSquare(tester);
        env.commands.editTransformValues(
          (now) => now.copyWith(rotationDegrees: 30),
        );
        await tester.pump();
        final turned = await caughtUp(tester);

        env.commands.editTransformValues(
          (now) => now.copyWith(rotationDegrees: 0, tx: tx),
        );
        await tester.pump();
        expect(shownWith(tester), same(turned), reason: '⛔premise: shown');
        expectWithThePixels(tester);
        await tester.pump();

        expect(shownWith(tester), isNull, reason: 'the move\'s own pixels');
        expect(floatsDrawnBy(tester), CanvasPoint(x: tx, y: 0));
        expectWithThePixels(tester);
      });
    }

    // 🗣️공통 2026-11-26: 「한 프레임 보이는 건 무조건 걸린다」 — a turn about an
    // anchor off the middle moves the floats' own pixels by its whole-pixel
    // shift before its first resample is shown.
    testWidgets('a turn about an anchor off the middle: till its first '
        'resample, the ants go where the floats\' own pixels are drawn', (
      tester,
    ) async {
      final env = await toldSquare(tester);
      env.commands.editTransformValues(
        (now) =>
            now.copyWith(rotationDegrees: 30, anchorX: -30, anchorY: -30),
      );
      await tester.pump();
      expect(shownWith(tester), isNull, reason: '⛔premise: none shown');
      final by = floatsDrawnBy(tester);
      expect(
        by,
        isNot(CanvasPoint(x: 0, y: 0)),
        reason: '⛔premise: the anchor\'s shift moves the pixels',
      );

      expect(outlinesPainted(antsOnScreen(tester)), [
        near(outlineOf(square, antsOnScreen(tester), by: by)),
      ]);
      await caughtUp(tester);
    });

    // 🗣️공통 2026-11-26, -Q5 read for a box with no pixels: a walk to
    // another frame lets the float go and keeps the box (F-164).
    testWidgets('a box with nothing floating asks its shape ahead and puts '
        'it up once told, a beat late — waiting for the GPU at no step', (
      tester,
    ) async {
      final env = await toldSquare(tester);
      env.commands.editTransformValues((now) => now.copyWith(tx: 10));
      await tester.pump();
      await tester.pump();
      final panel = tester.widget<BrushCanvasPanel>(
        find.byType(BrushCanvasPanel),
      );
      panel.coordinator!.selectFrame(panel.availableFrameKeys[1]);
      // The host builds its panel anew as it walks.
      tester.element(find.byType(BrushCanvasPanel)).markNeedsBuild();
      await tester.pump();
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('transform-resample-preview')),
        findsNothing,
        reason: '⛔premise: nothing floats on the empty frame',
      );
      expect(env.commands.transformActive, isTrue, reason: '⛔premise');

      for (final tx in [20.0, 30.0]) {
        final up = outlinesPainted(antsOnScreen(tester));
        final waits = debugWaitsHere;
        env.commands.editTransformValues((now) => now.copyWith(tx: tx));
        await tester.pump();
        expect(
          outlinesPainted(antsOnScreen(tester)),
          up,
          reason: 'what was up, till the box\'s shape is told',
        );
        expect(
          await settleAsync(
            tester,
            () => !listEquals(outlinesPainted(antsOnScreen(tester)), up),
          ),
          isTrue,
          reason: 'told: up',
        );
        final ants = antsOnScreen(tester);
        expect(debugWaitsHere, waits, reason: 'a wait for the GPU at a step');
        expect(outlinesPainted(ants), [
          near(outlineOf(ants.committedRegion!, ants)),
        ]);
      }
    });

    // What the box shows is what lands: every point of the quad or the grid
    // moved by one delta moves the float's own pixels by it — no resample.
    for (final (mode, points) in [
      (TransformMode.perspective, 4),
      (TransformMode.mesh, 16),
    ]) {
      testWidgets('${mode.name}: every point moved by one delta draws the '
          'float where the confirm lands it', (tester) async {
        final env = await toldSquare(tester, mode: mode);
        final panel = tester.widget<BrushCanvasPanel>(
          find.byType(BrushCanvasPanel),
        );
        final coordinator = panel.coordinator!;
        final before = bitmapSurfaceContentBounds(
          coordinator.currentSurfaceOf(coordinator.activeFrameKey),
        )!;
        for (var point = 0; point < points; point += 1) {
          env.commands.editWarpPoint(
            point,
            (now) => CanvasPoint(x: now.x + 7, y: now.y + 3),
          );
        }
        await tester.pump();
        await tester.pump();
        expect(shownWith(tester), isNull, reason: '⛔premise: a move');
        final drawn = floatsDrawnBy(tester);
        expectWithThePixels(tester);

        env.commands.applyTransform();
        await tester.pump();
        await tester.pump();
        // A resample's landing is a step on one block: it lands once
        // worked out (a-single-cel-confirm-still-waits-for-the-gpu-in-its-
        // step-Q1 = a).
        await theStepUnderWayLands(tester);
        final landed = bitmapSurfaceContentBounds(
          coordinator.currentSurfaceOf(coordinator.activeFrameKey),
        )!;
        expect(
          CanvasPoint(
            x: (landed.left - before.left).toDouble(),
            y: (landed.top - before.top).toDouble(),
          ),
          CanvasPoint(x: 7, y: 3),
          reason: '⛔premise: the confirm moved the pixels by the delta',
        );
        expect(drawn, CanvasPoint(x: 7, y: 3), reason: 'drawn where it lands');
      });
    }

    // Dragged on the canvas: the turn outside a corner, the scale on it,
    // and the 퍼스 and 메쉬 points.
    for (final (name, mode, from, first, then) in [
      (
        'a turn dragged',
        TransformMode.normal,
        const Offset(291, 191),
        const Offset(291, 203),
        const Offset(291, 215),
      ),
      (
        'a scale dragged',
        TransformMode.normal,
        const Offset(360, 260),
        const Offset(370, 268),
        const Offset(380, 274),
      ),
      (
        'a 퍼스 point dragged',
        TransformMode.perspective,
        const Offset(360, 260),
        const Offset(366, 262),
        const Offset(372, 266),
      ),
      (
        'a 메쉬 point dragged',
        TransformMode.mesh,
        const Offset(320, 200),
        const Offset(320, 192),
        const Offset(326, 186),
      ),
    ]) {
      testWidgets('$name: each step\'s ants go up in the frame its pixels '
          'do, and wait for the GPU at no step', (tester) async {
        await toldSquare(tester, mode: mode);
        final gesture = await pressOnTransformLayer(tester, from);
        final origin = tester.getTopLeft(find.byKey(transformToolLayerKey));
        await gesture.moveTo(origin + first);
        await tester.pump();

        await stepsWithThePixels(tester, () => gesture.moveTo(origin + then));
        await gesture.up();
        await tester.pump();
        expectWithThePixels(tester);
      });
    }
  });

  testWidgets('a move begun before the selection\'s runs are told draws the '
      'box\'s shape, walked in its frame, as it did', (tester) async {
    final env = await pumpTransformTool(tester, selected: false);
    env.commands.setRegion(fractional);
    await tester.pump();
    await tester.pump();
    env.commands.editTransformValues((now) => now.copyWith(tx: 3.4));
    await tester.pump();
    await tester.pump();
    final ants = antsOnScreen(tester);

    expect(outlinesPainted(ants), [
      near(outlineOf(ants.committedRegion!, ants)),
    ]);
  });
}
