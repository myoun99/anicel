import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/ants_line.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/line_in_hand.dart';
import 'package:anicel/src/ui/canvas/outline_in_hand.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/dashed_path.dart' show antsDashes;

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/device_viewport.dart';

/// A picture of the canvas, seen beneath the window or in the app's frames.
final class _APicture implements StandingPicture {
  _APicture({required this.isDrawnToBeBeneath});

  @override
  bool isDrawnToBeBeneath;

  @override
  Object? get heldBeneath => null;

  @override
  CanvasViewport standingFor(CanvasViewport now) => now;
}

/// 🚨THE LINE IN THE HAND IS THE PICTURE'S WHERE THAT IS SEEN BENEATH THE
/// WINDOW ([PictureUpView.line]): told as the hand moves, in no frame of the
/// app's, by every tool that traces an outline and in every shape — the line
/// the app would have drawn, which it draws no more.
///
/// 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
/// cursor): 「이건 거의 커서랑 동일한곳에 있을수준으로 빨라야할거같은데」.
void main() {
  const layerKey = ValueKey<String>('canvas-selection-layer');
  const canvasSize = CanvasSize(width: 200, height: 120);

  /// A vertical mirror down the middle of the canvas: x → 200 − x.
  CutGuides mirrorGuides() {
    final guide = DrawingGuide(
      id: const GuideId('mirror'),
      name: 'Mirror',
      shape: SymmetryShape(
        axis: GuideAxis(origin: CanvasPoint(x: 100, y: 60), angleDegrees: 90),
        lineCount: 2,
      ),
    );
    return CutGuides(guides: [guide], activeSymmetryId: guide.id);
  }

  Future<
    ({PictureUpView clock, _APicture picture, CanvasSelectionCommands commands})
  >
  aPanel(
    WidgetTester tester, {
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
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BrushCanvasPanel(
            key: UniqueKey(),
            coordinator: coordinator,
            canvasSize: canvasSize,
            availableFrameKeys: frameKeys,
            cacheInvalidationSink: BrushEditCacheInvalidationSink(),
            brushToolState: ValueNotifier(
              BrushToolState.defaults.copyWith(
                tool: tool,
                selectShape: shape,
                cutShape: shape,
                fillShape: shape,
                drawShape: shape,
              ),
            ),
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
    final picture = _APicture(isDrawnToBeBeneath: beneath);
    clock.carriedBy(picture);
    await tester.pump();
    return (clock: clock, picture: picture, commands: commands);
  }

  SelectionAntsPainter antsOn(WidgetTester tester) => tester
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byKey(layerKey),
          matching: find.byType(CustomPaint),
        ),
      )
      .map((paint) => paint.painter)
      .whereType<SelectionAntsPainter>()
      .single;

  /// The lines [painter] draws where the picture has none of them.
  List<AntsLine> drawnBy(SelectionAntsPainter painter) => linesInHand(
    outlines: painter.outlines,
    openTrails: painter.openTrails,
    trailCarries: painter.trailCarries,
    cursor: switch (painter.cursor?.value) {
      null => null,
      final at => painter.viewport.viewportOffsetToCanvas(at),
    },
  );

  const path = [
    Offset(60, 24),
    Offset(90, 30),
    Offset(120, 70),
    Offset(70, 90),
    Offset(34, 60),
  ];

  /// The hand goes along [path] with [tool] in [shape], the picture [beneath]
  /// the window or not: what each move told the picture — or, where the app
  /// draws the line, what the app drew of it a frame on.
  Future<List<List<AntsLine>>> followed(
    WidgetTester tester, {
    required bool beneath,
    required CanvasTool tool,
    required CanvasShapeKind shape,
  }) async {
    final (:clock, picture: _, commands: _) = await aPanel(
      tester,
      beneath: beneath,
      tool: tool,
      shape: shape,
    );
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final shown = <List<AntsLine>>[];
    final taps = shape == CanvasShapeKind.polygon;
    final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await hand.addPointer(location: origin + const Offset(30, 20));
    if (taps) {
      await hand.down(origin + const Offset(30, 20));
      await hand.up();
    } else {
      await hand.down(origin + const Offset(30, 20));
    }
    await tester.pump();
    for (final (step, to) in path.indexed) {
      await hand.moveTo(origin + to);
      if (beneath) {
        shown.add(clock.line.lines);
      }
      await tester.pump();
      final painter = antsOn(tester);
      expect(painter.lineIsInThePicture, beneath);
      if (!beneath) {
        shown.add(drawnBy(painter));
      }
      // A vertex more, half way along.
      if (taps && step == 2) {
        await hand.down(origin + to);
        await hand.up();
        await tester.pump();
      }
    }
    if (!taps) {
      await hand.cancel();
    }
    await hand.removePointer();
    await tester.pump();
    return shown;
  }

  const outlines = [
    CanvasShapeKind.rect,
    CanvasShapeKind.ellipse,
    CanvasShapeKind.regularPolygon,
    CanvasShapeKind.lasso,
    CanvasShapeKind.polygon,
  ];
  for (final (tool, shapes) in const [
    (CanvasTool.select, outlines),
    (CanvasTool.cut, outlines),
    (CanvasTool.fillShape, outlines),
    (
      CanvasTool.shape,
      [
        CanvasShapeKind.line,
        CanvasShapeKind.rect,
        CanvasShapeKind.ellipse,
        CanvasShapeKind.regularPolygon,
        CanvasShapeKind.lasso,
      ],
    ),
  ]) {
    for (final shape in shapes) {
      testWidgets('🎯${tool.name}: a ${shape.name} is told at each move of the '
          'hand, in no frame, as the app would draw it a frame on', (
        tester,
      ) async {
        final told = await followed(
          tester,
          beneath: true,
          tool: tool,
          shape: shape,
        );
        final drawn = await followed(
          tester,
          beneath: false,
          tool: tool,
          shape: shape,
        );
        expect(told, hasLength(path.length));
        expect(told.every((lines) => lines.length == 1), isTrue);
        expect(told.toSet().length, greaterThan(1), reason: '⛔premise: moves');
        expect(told, drawn);
      });
    }
  }

  testWidgets('🚨and this layer is built again for none of the moves', (
    tester,
  ) async {
    await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    await hand.moveTo(origin + path.first);
    await hand.moveTo(origin + path[1]);
    await tester.pump();
    final before = antsOn(tester);
    for (final to in path.skip(2)) {
      await hand.moveTo(origin + to);
      await tester.pump();
    }
    expect(antsOn(tester), same(before));
    await hand.cancel();
  });

  testWidgets('🚨the copies of a guide make one outline between them, which is '
      'the app\'s to draw wherever the picture is seen', (tester) async {
    final (:clock, picture: _, commands: _) = await aPanel(
      tester,
      beneath: true,
      shape: CanvasShapeKind.rect,
      guides: mirrorGuides(),
    );
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(20, 20));
    await tester.pump();
    await hand.moveTo(origin + const Offset(60, 60));
    await tester.pump();
    expect(clock.line.lines, isEmpty);
    expect(antsOn(tester).outlines, hasLength(2));

    await hand.moveTo(origin + const Offset(70, 70));
    await tester.pump();
    expect(
      antsOn(tester).outlines.first.points.any((point) => point.x == 70),
      isTrue,
      reason: 'and it follows the hand',
    );
    await hand.cancel();
  });

  testWidgets('🚨the hand\'s line changes hands where the picture does: the app '
      'draws it as it is now, and leaves it again', (tester) async {
    final (:clock, :picture, commands: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    final told = clock.line.lines;
    expect(told, isNotEmpty);

    picture.isDrawnToBeBeneath = false;
    clock.moved();
    await tester.pump();
    expect(antsOn(tester).lineIsInThePicture, isFalse);
    expect(drawnBy(antsOn(tester)), told);

    picture.isDrawnToBeBeneath = true;
    clock.moved();
    await tester.pump();
    expect(antsOn(tester).lineIsInThePicture, isTrue);
    await hand.cancel();
  });

  for (final beneath in const [true, false]) {
    testWidgets('🚨an outline let go of stands till the ants of the selection '
        'it made are up (${beneath ? 'in the picture' : 'the app\'s'})', (
      tester,
    ) async {
      final (:clock, picture: _, :commands) = await aPanel(
        tester,
        beneath: beneath,
      );
      List<AntsLine> line() =>
          beneath ? clock.line.lines : drawnBy(antsOn(tester));
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final hand = await tester.startGesture(origin + const Offset(30, 20));
      await tester.pump();
      for (final to in path) {
        await hand.moveTo(origin + to);
      }
      await hand.up();
      final made = commands.region;
      expect(made, isNotNull, reason: '⛔premise');
      await tester.pump();
      expect(line(), hasLength(1), reason: 'its ants are not told yet');

      var frames = 0;
      while (!antsOn(tester).committed!.told.isUp(made!) && frames < 200) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        frames += 1;
      }
      expect(antsOn(tester).committed!.told.isUp(made), isTrue);
      expect(line(), hasLength(1), reason: 'the frame that shows them is due');
      await tester.pump(const Duration(milliseconds: 16));
      if (beneath) {
        // Seen ahead of the app's frame: it goes once that one is.
        for (var i = 1; i <= BeneathTheWindow.framesTillShown; i += 1) {
          expect(line(), hasLength(1), reason: '$i frames past them');
          await tester.pump(const Duration(milliseconds: 16));
        }
      }
      expect(line(), isEmpty);
      // Another outline begun has nothing of it.
      final next = await tester.startGesture(origin + const Offset(40, 40));
      await tester.pump();
      expect(line().single.length, 1, reason: 'the point it begins at');
      await next.cancel();
      await tester.pump();
      expect(line(), isEmpty);
    });
  }

  /// A lasso drawn along [path] and let go of: the selection it made is not
  /// shown yet.
  Future<void> aLassoLetGoOf(WidgetTester tester) async {
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    await hand.up();
  }

  for (final (said, then) in <(String, void Function(CanvasSelectionCommands))>[
    ('dropped', (commands) => commands.deselect()),
    ('taken into a box', (commands) => commands.beginTransform()),
  ]) {
    testWidgets('🚨an outline let go of goes with the selection it made, that '
        '$said before its ants were up', (tester) async {
      final (:clock, picture: _, :commands) = await aPanel(
        tester,
        beneath: true,
      );
      await aLassoLetGoOf(tester);
      await tester.pump();
      expect(clock.line.lines, hasLength(1), reason: '⛔premise');
      then(commands);
      await tester.pump();
      expect(clock.line.lines, isEmpty);
      expect(antsOn(tester).outlines, isEmpty);
    });
  }

  testWidgets('🚨the ants of the line in the hand march in the picture, and '
      'ask the app for no frame', (tester) async {
    final (:clock, :picture, commands: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    await tester.pump();
    final phases = <double>{};
    clock.line.addListener(() => phases.add(clock.line.phase));
    // Longer than the ants take to come where the next of them were.
    for (var frame = 0; frame < 14; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.binding.hasScheduledFrame, isFalse);
    }
    expect(phases.length, greaterThan(20));
    expect(phases.every((phase) => phase < antsDashes.period), isTrue);

    // The app's to draw, by the app's own ticker — and back.
    picture.isDrawnToBeBeneath = false;
    clock.moved();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    picture.isDrawnToBeBeneath = true;
    clock.moved();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isFalse);

    // Let go of, it marches with the ants of the selection it made.
    await hand.up();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets('🚨a line added to a selection marches in the picture with that '
      'one\'s ants', (tester) async {
    final (:clock, picture: _, :commands) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));

    final first = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await first.moveTo(origin + to);
    }
    await first.up();
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final hand = await tester.startGesture(origin + const Offset(130, 20));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    for (final to in const [Offset(170, 30), Offset(160, 80)]) {
      await hand.moveTo(origin + to);
    }
    await tester.pump();
    expect(clock.line.lines, hasLength(1));
    expect(commands.hasSelection, isTrue, reason: '⛔premise');
    final phases = <double>{};
    var told = 0;
    clock.line.addListener(() {
      told += 1;
      phases.add(clock.line.phase);
    });
    for (var frame = 0; frame < 6; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(phases.length, greaterThan(3));
    expect(told, lessThanOrEqualTo(6), reason: 'by those ants alone');
    await hand.cancel();
  });

  testWidgets('🚨a click that selects nothing leaves no line, and a layer that '
      'goes takes its line with it', (tester) async {
    final (:clock, picture: _, commands: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    await tester.tapAt(origin + const Offset(30, 20));
    await tester.pump();
    expect(clock.line.lines, isEmpty);

    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    expect(clock.line.lines, isNotEmpty);
    final lines = clock.line;
    var left = 0;
    lines.addListener(() => left += lines.lines.isEmpty ? 1 : 0);
    await tester.pumpWidget(const SizedBox());
    expect(left, 1);
    await hand.cancel();
  });

  test('🚨the picture is told of a line that moved, and of the march of one '
      'that rests — of no line, or the same again, nothing', () {
    final line = LineInHand();
    addTearDown(line.dispose);
    var told = 0;
    line.addListener(() => told += 1);
    void tells(int times, void Function() what, String reason) {
      final before = told;
      what();
      expect(told - before, times, reason: reason);
    }

    AntsLine to(double x) => AntsLine(
      AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: x, y: 0)]),
      length: 2,
    );
    tells(0, () => line.marchesTo(1), 'no line marches');
    tells(1, () => line.isNow([to(9)]), 'a line');
    tells(0, () => line.isNow([to(9)]), 'the same');
    tells(0, () => line.marchesTo(2), 'drawn since the last step');
    tells(1, () => line.marchesTo(3), 'at rest');
    tells(1, () => line.isNow([to(10)]), 'moved');
    AntsLine on(double x) => AntsLine(
      AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: 9, y: 0)]),
      length: 2,
      then: [CanvasPoint(x: x, y: 9)],
    );
    tells(1, () => line.isNow([on(1)]), 'its band out');
    tells(1, () => line.isNow([on(2)]), 'its band moved');
    tells(1, () => line.isNow(const []), 'gone');
    tells(0, () => line.marchesTo(4), 'gone since');
    tells(0, () => line.marchesTo(5), 'no line marches');
  });

  test('🚨what the picture has, the app draws none of — but the outline of a '
      'guide\'s copies, and the ring that ends a polygon', () async {
    Future<int> inkOf(SelectionAntsPainter painter) async {
      final recorder = ui.PictureRecorder();
      painter.paint(ui.Canvas(recorder), const Size(200, 120));
      final picture = recorder.endRecording();
      final image = await picture.toImage(200, 120);
      final bytes = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      var ink = 0;
      for (var at = 3; at < bytes.length; at += 4) {
        ink += bytes[at] > 0 ? 1 : 0;
      }
      return ink;
    }

    final trails = [
      [CanvasPoint(x: 20, y: 20.5), CanvasPoint(x: 120, y: 20.5)],
    ];
    SelectionAntsPainter painter({
      required bool inThePicture,
      CanvasPoint? ring,
      List<OutlineInHand> copies = const [],
    }) => SelectionAntsPainter(
      repaint: const AlwaysStoppedAnimation(0),
      viewport: CanvasViewport(),
      committed: null,
      screenOffset: Offset.zero,
      outlines: copies,
      openTrails: copies.isEmpty ? trails : const [],
      closeTarget: ring,
      lineIsInThePicture: inThePicture,
    );
    expect(await inkOf(painter(inThePicture: false)), 100);
    expect(await inkOf(painter(inThePicture: true)), 0);
    expect(
      await inkOf(
        painter(inThePicture: true, ring: CanvasPoint(x: 60, y: 60)),
      ),
      greaterThan(20),
    );
    final copies = [
      for (final at in const [20.0, 90.0])
        OutlineInHand.of(
          CanvasSelectionShape([
            CanvasPoint(x: at, y: 20),
            CanvasPoint(x: at + 40, y: 20),
            CanvasPoint(x: at + 40, y: 60),
            CanvasPoint(x: at, y: 60),
          ]),
          const Rect.fromLTRB(0, 0, 200, 120),
        )!,
    ];
    expect(
      await inkOf(painter(inThePicture: true, copies: copies)),
      await inkOf(painter(inThePicture: false, copies: copies)),
    );
    expect(
      painter(inThePicture: true).shouldRepaint(painter(inThePicture: true)),
      isFalse,
      reason: '⛔premise',
    );
    expect(
      painter(inThePicture: true).shouldRepaint(painter(inThePicture: false)),
      isTrue,
    );
  });
}
