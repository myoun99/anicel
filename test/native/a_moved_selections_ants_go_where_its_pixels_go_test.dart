import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/viewport_transform_matrix.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/canvas/selection_float_overlay.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/transform_tool_on_canvas.dart';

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

  // ⛔A move alone: a turn resamples, and its ants are the box's shape.
  testWidgets('a turn\'s ants are the box\'s shape, walked in its frame, '
      'though the selection\'s runs are told', (tester) async {
    final env = await pumpTransformTool(tester, runsAskedAhead: toldAtOnce);
    env.commands.editTransformValues(
      (now) => now.copyWith(rotationDegrees: 30),
    );
    await tester.pump();
    await tester.pump();
    final ants = antsOnScreen(tester);
    final shown = outlineOf(ants.committedRegion!, ants);
    expect(
      shown,
      isNot(near(outlineOf(transformToolSquare, ants))),
      reason: '⛔premise: turned',
    );

    expect(outlinesPainted(ants), [near(shown)]);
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
