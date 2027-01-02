import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/ants_in_the_picture.dart';
import 'package:anicel/src/ui/canvas/ants_line.dart';
import 'package:anicel/src/ui/canvas/ants_round.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/line_in_hand.dart';
import 'package:anicel/src/ui/canvas/outline_in_hand.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/dashed_path.dart' show antsDashes;

import '../../helpers/a_panel_over_a_picture.dart';

/// 🚨THE LINE IN THE HAND IS THE PICTURE'S WHERE THAT IS SEEN BENEATH THE
/// WINDOW ([PictureUpView.ants]): told as the hand moves, in no frame of the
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

  Future<APanel> aPanel(
    WidgetTester tester, {
    required bool beneath,
    CanvasTool tool = CanvasTool.select,
    CanvasShapeKind shape = CanvasShapeKind.lasso,
    CutGuides? guides,
  }) => aPanelOverAPicture(
    tester,
    canvasSize: canvasSize,
    beneath: beneath,
    tool: tool,
    shape: shape,
    guides: guides,
  );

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

  /// The lines in the picture, the ants round a selection apart.
  List<AntsLine> linesOf(PictureUpView clock) =>
      clock.ants.all.whereType<AntsLine>().toList();

  /// The ants round a selection in the picture.
  List<AntsRound> roundsOf(PictureUpView clock) =>
      clock.ants.all.whereType<AntsRound>().toList();

  /// Waits for the runs of the selection the channel holds to be told, in no
  /// frame of the app's.
  Future<void> itsAntsAreUp(
    WidgetTester tester,
    CanvasSelectionCommands commands,
  ) async {
    bool up() => antsOn(tester).committed!.told.isUp(commands.region!);
    for (var turn = 0; !up() && turn < 200; turn += 1) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(up(), isTrue);
  }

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
    final (:clock, picture: _, commands: _, tools: _) = await aPanel(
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
        shown.add(linesOf(clock));
      }
      await tester.pump();
      final painter = antsOn(tester);
      expect(painter.antsAreInThePicture, beneath);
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
    final (:clock, picture: _, commands: _, tools: _) = await aPanel(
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
    expect(clock.ants.all, isEmpty);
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
    final (:clock, :picture, commands: _, tools: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    final told = clock.ants.all;
    expect(told, isNotEmpty);

    picture.isDrawnToBeBeneath = false;
    clock.moved();
    await tester.pump();
    expect(antsOn(tester).antsAreInThePicture, isFalse);
    expect(drawnBy(antsOn(tester)), told);

    picture.isDrawnToBeBeneath = true;
    clock.moved();
    await tester.pump();
    expect(antsOn(tester).antsAreInThePicture, isTrue);
    await hand.cancel();
  });

  for (final beneath in const [true, false]) {
    testWidgets('🚨an outline let go of stands till the ants of the selection '
        'it made are up (${beneath ? 'in the picture' : 'the app\'s'})', (
      tester,
    ) async {
      final (:clock, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: beneath,
      );
      List<AntsLine> line() =>
          beneath ? linesOf(clock) : drawnBy(antsOn(tester));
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
      expect(roundsOf(clock), isEmpty);

      await itsAntsAreUp(tester, commands);
      expect(roundsOf(clock), hasLength(1));
      if (beneath) {
        expect(line(), isEmpty, reason: 'the one goes as the other comes');
      } else {
        expect(line(), hasLength(1), reason: 'the frame that shows them is due');
      }
      await tester.pump(const Duration(milliseconds: 16));
      expect(line(), isEmpty);
      expect(roundsOf(clock), hasLength(1));
      // Another outline begun has nothing of it.
      final next = await tester.startGesture(origin + const Offset(40, 40));
      await tester.pump();
      expect(line().single.length, 1, reason: 'the point it begins at');
      await next.cancel();
      await tester.pump();
      expect(line(), isEmpty);
    });

    testWidgets('🚨an outline let go of goes with its selection\'s ants where a '
        'box put them up and nothing was said of it '
        '(${beneath ? 'in the picture' : 'the app\'s'})', (tester) async {
      final (:clock, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: beneath,
      );
      List<AntsLine> line() =>
          beneath ? linesOf(clock) : drawnBy(antsOn(tester));
      final origin = tester.getTopLeft(find.byKey(layerKey));
      final hand = await tester.startGesture(origin + const Offset(30, 20));
      await tester.pump();
      for (final to in path) {
        await hand.moveTo(origin + to);
      }
      await hand.up();
      await tester.pump();
      expect(line(), hasLength(1), reason: '⛔premise: they are not told yet');

      antsOn(tester).committed!.told.upOf(AntsThroughTheBox(commands.region!));
      clock.moved();
      await tester.pump();
      await tester.pump();
      expect(line(), isEmpty);
      expect(roundsOf(clock), hasLength(1));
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
      final (:clock, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: true,
      );
      await aLassoLetGoOf(tester);
      await tester.pump();
      expect(clock.ants.all, hasLength(1), reason: '⛔premise');
      then(commands);
      await tester.pump();
      expect(clock.ants.all, isEmpty);
      expect(antsOn(tester).outlines, isEmpty);
    });
  }

  testWidgets('🚨the ants of the line in the hand march in the picture, and '
      'ask the app for no frame', (tester) async {
    final (:clock, :picture, commands: _, tools: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    await tester.pump();
    final phases = <double>{};
    clock.ants.addListener(() => phases.add(clock.ants.phase));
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

    // Let go of, it marches on till the selection's own are up, and those
    // after it.
    await hand.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.binding.hasScheduledFrame, isFalse);
    phases.clear();
    await tester.pump(const Duration(milliseconds: 50));
    expect(phases, isNotEmpty);
  });

  testWidgets('🚨a line added to a selection marches in the picture with that '
      'one\'s ants, by one march', (tester) async {
    final (:clock, picture: _, :commands, tools: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));

    final first = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await first.moveTo(origin + to);
    }
    await first.up();
    await tester.pump();
    await itsAntsAreUp(tester, commands);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final hand = await tester.startGesture(origin + const Offset(130, 20));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    for (final to in const [Offset(170, 30), Offset(160, 80)]) {
      await hand.moveTo(origin + to);
    }
    await tester.pump();
    expect(linesOf(clock), hasLength(1));
    expect(roundsOf(clock), hasLength(1));
    expect(commands.hasSelection, isTrue, reason: '⛔premise');
    final phases = <double>{};
    var told = 0;
    clock.ants.addListener(() {
      told += 1;
      phases.add(clock.ants.phase);
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(phases.length, greaterThan(10));
    expect(told, phases.length, reason: 'each step told once');
    expect(tester.binding.hasScheduledFrame, isFalse);
    await hand.cancel();
  });

  testWidgets('🚨a click that selects nothing leaves no line, and a layer that '
      'goes takes its line with it', (tester) async {
    final (:clock, picture: _, commands: _, tools: _) = await aPanel(tester, beneath: true);
    final origin = tester.getTopLeft(find.byKey(layerKey));
    await tester.tapAt(origin + const Offset(30, 20));
    await tester.pump();
    expect(clock.ants.all, isEmpty);

    final hand = await tester.startGesture(origin + const Offset(30, 20));
    await tester.pump();
    for (final to in path) {
      await hand.moveTo(origin + to);
    }
    final ants = clock.ants;
    expect(ants.all, isNotEmpty);
    var left = 0;
    ants.addListener(() => left += ants.isEmpty ? 1 : 0);
    await tester.pumpWidget(const SizedBox());
    expect(left, 1);
    await hand.cancel();
  });

  test('🚨the picture is told of a line that moved, and of the march of one '
      'that rests — of no line, or the same again, nothing', () {
    final ants = AntsInThePicture();
    addTearDown(ants.dispose);
    final hand = Object();
    var told = 0;
    ants.addListener(() => told += 1);
    void tells(int times, void Function() what, String reason) {
      final before = told;
      what();
      expect(told - before, times, reason: reason);
    }

    AntsLine to(double x) => AntsLine(
      AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: x, y: 0)]),
      length: 2,
    );
    tells(0, () => ants.marchTo(1), 'none march');
    tells(1, () => ants.areNow(hand, [to(9)]), 'a line');
    ants.drawn();
    tells(0, () => ants.areNow(hand, [to(9)]), 'the same');
    tells(0, () => ants.marchTo(2), 'drawn since the last step');
    tells(1, () => ants.marchTo(3), 'at rest');
    ants.drawn();
    tells(0, () => ants.marchTo(3), 'no step');
    tells(1, () => ants.marchTo(4), 'its own picture is none of the hand\'s');
    tells(1, () => ants.marchTo(5), 'nor is one not drawn yet');
    ants
      ..drawn()
      ..drawn();
    tells(0, () => ants.marchTo(6), 'and a stroke\'s');
    expect(ants.phase, 6, reason: 'where the next picture has them');
    ants.drawn();
    tells(0, () => ants.marchTo(6.5), 'one of the hand\'s, and none told for');
    tells(1, () => ants.marchTo(7), 'at rest again');
    tells(1, () => ants.areNow(hand, [to(10)]), 'moved');
    AntsLine on(double x) => AntsLine(
      AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: 9, y: 0)]),
      length: 2,
      then: [CanvasPoint(x: x, y: 9)],
    );
    tells(1, () => ants.areNow(hand, [on(1)]), 'its band out');
    tells(1, () => ants.areNow(hand, [on(2)]), 'its band moved');
    final another = Object();
    tells(1, () => ants.areNow(another, [to(3)]), 'another\'s beside it');
    expect(ants.all, [on(2), to(3)]);
    tells(1, () => ants.areNow(hand, const []), 'gone');
    expect(ants.all, [to(3)], reason: 'and the other\'s stay');
    tells(1, () => ants.areNow(another, const []), 'gone too');
    expect(ants.isEmpty, isTrue);
    tells(0, () => ants.areNow(another, const []), 'none, as before');
    tells(0, () => ants.marchTo(8), 'none march');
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
      antsAreInThePicture: inThePicture,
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
