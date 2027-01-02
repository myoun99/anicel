import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';

import 'brush_canvas_fixture.dart';
import 'device_viewport.dart';

/// A picture of the canvas, seen beneath the window or in the app's frames.
final class APicture implements StandingPicture {
  APicture({required this.isDrawnToBeBeneath});

  @override
  bool isDrawnToBeBeneath;

  @override
  Object? get heldBeneath => null;

  @override
  CanvasViewport standingFor(CanvasViewport now) => now;
}

/// A canvas panel of [canvasSize] over [picture], and what it is told by:
/// the clock its picture is up by, and its selection's commands.
typedef APanel = ({
  PictureUpView clock,
  APicture picture,
  CanvasSelectionCommands commands,
  ValueNotifier<BrushToolState> tools,
});

Future<APanel> aPanelOverAPicture(
  WidgetTester tester, {
  required CanvasSize canvasSize,
  required bool beneath,
  CanvasTool tool = CanvasTool.select,
  CanvasShapeKind shape = CanvasShapeKind.lasso,
  CutGuides? guides,
}) async {
  final frameKeys = BrushCanvasFixture.createFrameKeys();
  // A cel drawn on: a box opens on a picture alone.
  final coordinator = BrushCanvasFixture.createCoordinator(
    frameKeys: frameKeys,
    canvasSize: canvasSize,
  )..commitSourceStroke(
      sourceDabs: [
        BrushDab(
          center: CanvasPoint(x: 80, y: 50),
          color: 0xFF000000,
          size: 40,
          opacity: 1,
          flow: 1,
          hardness: 1,
          pressure: 1,
          sequence: 0,
          tipShape: BrushTipShape.round,
        ),
      ],
    );
  final commands = CanvasSelectionCommands();
  final tools = ValueNotifier(
    BrushToolState.defaults.copyWith(
      tool: tool,
      selectShape: shape,
      cutShape: shape,
      fillShape: shape,
      drawShape: shape,
    ),
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: BrushCanvasPanel(
          key: UniqueKey(),
          coordinator: coordinator,
          canvasSize: canvasSize,
          availableFrameKeys: frameKeys,
          cacheInvalidationSink: BrushEditCacheInvalidationSink(),
          brushToolState: tools,
          selectionCommands: commands,
          guides: guides,
          viewport: seedFromRender(tester, CanvasViewport()),
        ),
      ),
    ),
  );
  final clock = tester
      .widget<PictureUpViewScope>(find.byType(PictureUpViewScope).first)
      .view;
  final picture = APicture(isDrawnToBeBeneath: beneath);
  clock.carriedBy(picture);
  await tester.pump();
  return (clock: clock, picture: picture, commands: commands, tools: tools);
}

/// The painters of ants on the screen now — the selection layer's, or the
/// panel's own.
Iterable<SelectionAntsPainter> antsPaintersOn(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<SelectionAntsPainter>();
