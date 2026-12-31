import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/ants_line.dart';
import 'package:anicel/src/ui/canvas/ants_march.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/canvas/selection_ants_painter.dart';
import 'package:anicel/src/ui/dashed_path.dart' show antsDashes;

import '../../helpers/a_panel_over_a_picture.dart';

/// 🚨THE ANTS OF A SELECTION THAT STANDS ARE THE PICTURE'S WHERE THAT IS SEEN
/// BENEATH THE WINDOW ([PictureUpView.ants]), and march there in no frame of
/// the app's — under every tool. A box takes them, and the app draws them
/// with it.
///
/// ↩️The march asked the app for a frame at each of the display's, and a
/// stroke drawn within a selection was seen in half its pictures (card
/// a-brush-inside-a-selection-shows-half-its-pictures; 🔬Surface, 2027-01-01:
/// 148 and 131 pictures of a stroke seen, 285 and 286 with no selection).
void main() {
  const canvasSize = CanvasSize(width: 200, height: 120);

  CanvasSelectionRegion aRect(double left) => CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(
      left: left,
      top: 35,
      right: left + 30,
      bottom: 65,
    ),
  );

  Future<APanel> aPanel(
    WidgetTester tester, {
    required bool beneath,
    required CanvasTool tool,
  }) => aPanelOverAPicture(
    tester,
    canvasSize: canvasSize,
    beneath: beneath,
    tool: tool,
  );

  /// The painter the app would draw the selection's ants with.
  SelectionAntsPainter antsOn(WidgetTester tester) => antsPaintersOn(
    tester,
  ).where((painter) => painter.committed != null).single;

  /// [region] selected, and its ants up.
  Future<void> select(
    WidgetTester tester,
    CanvasSelectionCommands commands,
    CanvasSelectionRegion region,
  ) async {
    commands.setRegion(region);
    // Told outside a build, and built the frame after.
    await tester.pump();
    await tester.pump();
    bool up() => antsOn(tester).committed!.told.isUp(region);
    for (var turn = 0; !up() && turn < 200; turn += 1) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
    expect(up(), isTrue, reason: '⛔premise');
  }

  /// The frames a panel asks for as it settles, for what it drew last to be
  /// let go of.
  Future<void> settles(WidgetTester tester) async {
    for (var frame = 0; frame < 6; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// How many pixels the app's own painter of the ants puts ink on.
  Future<int> inkOfTheApps(WidgetTester tester) async {
    final painter = antsOn(tester);
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), const Size(800, 600));
    final picture = recorder.endRecording();
    final bytes = await tester.runAsync(() async {
      final image = await picture.toImage(800, 600);
      final bytes = (await image.toByteData())!;
      image.dispose();
      return bytes;
    });
    picture.dispose();
    return bytes!.buffer.asUint32List().where((pixel) => pixel != 0).length;
  }

  for (final tool in const [
    CanvasTool.brush,
    CanvasTool.eraser,
    CanvasTool.fill,
    CanvasTool.select,
    CanvasTool.cut,
  ]) {
    testWidgets('🚨${tool.name}: a selection\'s ants march in the picture, and '
        'the app draws none and is asked for no frame', (tester) async {
      final (:clock, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: true,
        tool: tool,
      );
      final region = aRect(65);
      await select(tester, commands, region);

      final up = antsOn(tester).committed!.told.up!;
      expect(clock.ants.all, [same(up.ants)]);
      expect(up.region, same(region));
      await tester.pump();
      expect(await inkOfTheApps(tester), 0);
      await settles(tester);
      final phases = <double>{};
      clock.ants.addListener(() => phases.add(clock.ants.phase));
      // Longer than the ants take to come where the next of them were.
      for (var step = 0; step < 14; step += 1) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.binding.hasScheduledFrame, isFalse, reason: '$step');
      }
      expect(phases.length, greaterThan(20));
      expect(phases.every((phase) => phase < antsDashes.period), isTrue);

      commands.setRegion(null);
      await tester.pump();
      expect(clock.ants.all, isEmpty, reason: 'gone with the selection');
      await settles(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('${tool.name}: with no picture beneath the window the app '
        'draws them, in its own frames', (tester) async {
      final (:clock, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: false,
        tool: tool,
      );
      await select(tester, commands, aRect(65));
      await tester.pump();
      expect(await inkOfTheApps(tester), greaterThan(80));
      final before = antsOn(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'they march');
      expect(antsOn(tester), same(before), reason: 'and build nothing');

      commands.setRegion(null);
      await tester.pump();
      await tester.pump();
      expect(await inkOfTheApps(tester), 0);
      expect(clock.ants.all, isEmpty);
      await settles(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('🚨another tool takes the canvas and the ants stay in the '
      'picture, the same and never none', (tester) async {
    final (:clock, picture: _, :commands, :tools) = await aPanel(
      tester,
      beneath: true,
      tool: CanvasTool.brush,
    );
    await select(tester, commands, aRect(65));
    await tester.pump();
    final ants = clock.ants.all.single;
    for (final tool in const [
      CanvasTool.select,
      CanvasTool.brush,
      CanvasTool.cut,
      CanvasTool.eraser,
    ]) {
      tools.value = tools.value.copyWith(tool: tool);
      await tester.pump();
      expect(clock.ants.all.toSet(), {same(ants)}, reason: tool.name);
      await tester.pump();
      expect(clock.ants.all, [same(ants)], reason: tool.name);
    }
  });

  testWidgets('🚨they go from the picture to the app and back as the picture '
      'does, and march on from where they were', (tester) async {
    final (:clock, :picture, :commands, tools: _) = await aPanel(
      tester,
      beneath: true,
      tool: CanvasTool.brush,
    );
    await select(tester, commands, aRect(65));
    await tester.pump(const Duration(milliseconds: 210));
    double aheadOf(double before) =>
        (clock.ants.phase - before) % antsDashes.period;
    var before = clock.ants.phase;
    expect(before, greaterThan(1), reason: '⛔premise: they have marched');

    picture.isDrawnToBeBeneath = false;
    clock.moved();
    await tester.pump();
    expect(antsOn(tester).antsAreInThePicture, isFalse);
    expect(await inkOfTheApps(tester), greaterThan(80));
    expect(aheadOf(before), lessThan(0.3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(aheadOf(before), closeTo(antsDashes.period / 6, 0.3));

    before = clock.ants.phase;
    picture.isDrawnToBeBeneath = true;
    clock.moved();
    await tester.pump();
    expect(await inkOfTheApps(tester), 0);
    expect(aheadOf(before), lessThan(0.3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(aheadOf(before), closeTo(antsDashes.period / 6, 0.4));
    await settles(tester);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('🚨a box takes them: the app draws them with it, and the picture '
      'has them no longer than till that is seen — taken again, as at first', (
    tester,
  ) async {
    final (:clock, picture: _, :commands, tools: _) = await aPanel(
      tester,
      beneath: true,
      tool: CanvasTool.select,
    );
    final region = aRect(65);
    await select(tester, commands, region);
    await tester.pump();
    final standing = clock.ants.all.single;

    for (final time in const ['first', 'again']) {
      commands.beginTransform();
      await tester.pump();
      final up = antsOn(tester).committed!.told.up!;
      expect(up.stands, isFalse, reason: '⛔premise: $time');
      expect(await inkOfTheApps(tester), greaterThan(80), reason: time);
      for (var i = 1; i <= BeneathTheWindow.framesTillShown; i += 1) {
        expect(clock.ants.all, [same(standing)], reason: '$time: $i frames');
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(clock.ants.all, isEmpty, reason: time);
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'they march');

      commands.cancelTransform();
      await tester.pump();
      expect(clock.ants.all, [same(standing)], reason: '$time: back');
      expect(antsOn(tester).committed!.told.up!.stands, isTrue);
      expect(await inkOfTheApps(tester), 0, reason: time);
      await settles(tester);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: time);
    }
  });

  testWidgets('🚨a selection gone while a box has just taken its ants leaves '
      'none in the picture', (tester) async {
    final (:clock, picture: _, :commands, tools: _) = await aPanel(
      tester,
      beneath: true,
      tool: CanvasTool.select,
    );
    await select(tester, commands, aRect(65));
    await tester.pump();
    commands.beginTransform();
    await tester.pump();
    expect(clock.ants.all, hasLength(1), reason: '⛔premise');
    commands.cancelTransform();
    commands.setRegion(null);
    await tester.pump();
    expect(clock.ants.all, isEmpty);
    for (var i = 0; i < 5; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(clock.ants.all, isEmpty);
    }
  });

  testWidgets('🚨a canvas that goes takes its ants and its march with it', (
    tester,
  ) async {
    for (final beneath in const [true, false]) {
      final (clock: _, picture: _, :commands, tools: _) = await aPanel(
        tester,
        beneath: beneath,
        tool: CanvasTool.brush,
      );
      await select(tester, commands, aRect(65));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox());
      expect(tester.binding.transientCallbackCount, 0);
    }
    // And a timer left over fails the test.
  });

  group('the march of a canvas\'s ants', () {
    AntsLine aLine(double to) => AntsLine(
      AntsStrip([CanvasPoint(x: 0, y: 0), CanvasPoint(x: to, y: 0)]),
      length: 2,
    );

    testWidgets('🚨goes by the app\'s frames while anyone\'s are the app\'s to '
        'draw, and by none of them while the picture has them all', (
      tester,
    ) async {
      final clock = PictureUpView();
      final picture = APicture(isDrawnToBeBeneath: true);
      clock.carriedBy(picture);
      final march = AntsMarch(tester, clock);
      final (one, other) = (Object(), Object());
      bool byFrames() => march.inTheApp.isAnimating;
      var told = 0;
      clock.ants.addListener(() => told += 1);
      Future<int> toldIn100() async {
        told = 0;
        await tester.pump(const Duration(milliseconds: 100));
        return told;
      }

      expect(byFrames(), isFalse);
      expect(await toldIn100(), 0, reason: 'nobody has any');

      march.areNow(one, inThePicture: [aLine(5)], byTheApp: false);
      expect(byFrames(), isFalse);
      expect(await toldIn100(), closeTo(6, 1));

      march.areNow(other, inThePicture: [aLine(7)], byTheApp: true);
      expect(byFrames(), isTrue);
      expect(clock.ants.all, [aLine(5), aLine(7)]);
      expect(await toldIn100(), lessThan(3), reason: 'by a frame, not by both');
      march.areNow(one, inThePicture: const [], byTheApp: true);
      march.areNow(other, byTheApp: false);
      expect(byFrames(), isTrue, reason: 'the one\'s still are');
      expect(clock.ants.isEmpty, isTrue);
      march.areNow(one, byTheApp: false);
      expect(byFrames(), isFalse);
      final stands = clock.ants.phase;
      expect(await toldIn100(), 0);
      expect(clock.ants.phase, stands, reason: 'nobody has any left');

      // None is drawn beneath: the picture is told of no march.
      march.areNow(one, inThePicture: [aLine(5)], byTheApp: false);
      expect(await toldIn100(), greaterThan(4), reason: '⛔premise');
      picture.isDrawnToBeBeneath = false;
      clock.moved();
      await tester.pump();
      expect(await toldIn100(), 0);
      picture.isDrawnToBeBeneath = true;
      clock.moved();
      await tester.pump();
      expect(await toldIn100(), greaterThan(4));

      // The window put away: nobody sees them march.
      void window(List<AppLifecycleState> through) =>
          through.forEach(tester.binding.handleAppLifecycleStateChanged);
      window([AppLifecycleState.inactive]);
      expect(await toldIn100(), greaterThan(4), reason: 'seen still');
      window([AppLifecycleState.hidden]);
      addTearDown(
        () => window([AppLifecycleState.inactive, AppLifecycleState.resumed]),
      );
      expect(await toldIn100(), 0);
      march.areNow(one, inThePicture: [aLine(6)], byTheApp: false);
      told = 0;
      expect(await toldIn100(), 0, reason: 'nor one told meanwhile');
      window([AppLifecycleState.inactive]);
      expect(await toldIn100(), greaterThan(4), reason: 'and on again');

      march.dispose();
      clock.dispose();
    });
  });

}
