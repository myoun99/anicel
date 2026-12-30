import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/core/stroke_times.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/pen_into_the_line.dart';
import 'package:anicel/src/ui/debug/stroke_steps.dart';

import '../../helpers/look_test_binding.dart';
import '../../helpers/the_points_the_os_saw.dart';
import '../brush_canvas_test_helpers.dart';

/// 🚨★★★ONE STEP OF A STROKE A FRAME SHOWN, NOT ONE A FRAME BUILT
/// (`_BrushEditOverlay.stepPendingOverlayDabs`; card
/// the-galaxy-tab-canvas-went-slow-on-build-1095, 2026-11-23): while a frame
/// of the canvas's pictures is being drawn, the pen's samples wait, and go
/// on the stroke as ONE step once it is up — the same dabs, in the same
/// order. 🗣️유저 (build 1101, Galaxy Tab) 「그을수록 같은선안에서 점점 느려지고
/// … 선떼고 5초뒤에 그은게 한번에 나오는정도」: a step went to the engine at
/// every frame the app built, the screen drawing one at a time, and the
/// steps piled up behind it without end.
void main() {
  final binding = LookTestBinding.ensureInitialized();

  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  /// A pen pressed on a canvas whose pictures go up [together] — on none
  /// where null — drawn on [overlay], its line steadied by [correction],
  /// landing where its tablet's own report has it where [byReport]; and how
  /// it moves, a sample a call, 8 ms apart.
  Future<({void Function(Offset at) move, void Function(Offset at) lift})>
  aPenOn(
    WidgetTester tester, {
    required ActiveStrokeOverlayModel overlay,
    required PicturesUpTogether? together,
    BrushCorrection? correction,
    bool byReport = false,
  }) async {
    final cel = BitmapSurface(
      canvasSize: const CanvasSize(width: 400, height: 40),
      tileSize: 128,
    );
    final brush = InteractiveBrushEditCanvasView(
      celNow: () => cel,
      layerId: const LayerId('layer-a'),
      pictureId: const PictureId.first(FrameId('frame-a')),
      viewport: CanvasViewport(),
      inputSettings: () => BrushEditCanvasInputSettings(
        size: 4,
        correction: correction ?? BrushCorrection.none,
      ),
      overlayModel: overlay,
      onSourceStrokeCommitted: (_) {},
    );
    final view = PictureUpView();
    addTearDown(view.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: together == null
                ? brush
                : PictureUpViewScope(
                    view: view,
                    together: together,
                    child: brush,
                  ),
          ),
        ),
      ),
    );
    var time = Duration.zero;
    const kind = PointerDeviceKind.stylus;
    tester.binding.handlePointerEvent(
      PointerAddedEvent(
        kind: kind,
        position: canvasGlobalOffset(tester, const Offset(10, 20)),
      ),
    );
    final down = PointerDownEvent(
      pointer: 1,
      kind: kind,
      buttons: kPrimaryButton,
      position: canvasGlobalOffset(tester, const Offset(10, 20)),
      timeStamp: time,
      pressure: 1,
      pressureMin: 0,
      pressureMax: 1,
    );
    if (byReport) {
      pairWithThePointsTheOsSaw(down, [
        seenAt(down.position, time: time, byReport: true),
      ]);
    }
    tester.binding.handlePointerEvent(down);
    await tester.pump();
    return (
      move: (Offset at) {
        time += const Duration(milliseconds: 8);
        tester.binding.handlePointerEvent(
          PointerMoveEvent(
            pointer: 1,
            kind: kind,
            buttons: kPrimaryButton,
            position: canvasGlobalOffset(tester, at),
            timeStamp: time,
            pressure: 1,
            pressureMin: 0,
            pressureMax: 1,
          ),
        );
      },
      lift: (Offset at) {
        time += const Duration(milliseconds: 8);
        tester.binding.handlePointerEvent(
          PointerUpEvent(
            pointer: 1,
            kind: kind,
            position: canvasGlobalOffset(tester, at),
            timeStamp: time,
          ),
        );
      },
    );
  }

  // 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses).
  testWidgets('a hand\'s stroke tells its times by the stamps of its own '
      'points, the newest in each step, and which of them its tablet\'s own '
      'reports laid', (tester) async {
    StrokeTimes.debugMicros = () => 20000;
    addTearDown(() {
      StrokeTimes.debugMicros = null;
      StrokeTimes.debugForget();
    });
    StrokeTimes.watch(
      () => (screen: 0, screenEvery: 10000, composed: 0, composedEvery: 1000),
    );
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final together = PicturesUpTogether();
    final pen = await aPenOn(
      tester,
      overlay: overlay,
      together: together,
      byReport: true,
    );
    // The press's own step, stamped 0.
    StrokeTimes.goesUp()!(20000);
    together.seenBeneath = true;
    pen.move(const Offset(80, 20));
    pen.move(const Offset(120, 20));
    await tester.idle();
    // Up a beat of the screen later.
    StrokeTimes.goesUp()!(30000);

    // Seen at 30000, by the press's stamp of 0 ms — and at 40000, by the
    // second move's of 16.
    final told = StrokeTimes.told().last;
    expect(
      told,
      contains(
        ' stylus by its reports in part (1 of 3), 4.0 px, 2 steps (0 unseen, ',
      ),
    );
    expect(told, contains(' 2 pictures, '));
    expect(told, contains(': 12.0/21 → 0.0/1 → '), reason: '20 and 4 ms');
    expect(told, endsWith(' = 27.0/31'), reason: '30 and 24 ms');
    pen.lift(const Offset(120, 20));
    await tester.pump();
    await tester.pump();
  });

  for (final (line, correction) in [
    ('a line as the pen went', BrushCorrection.none),
    ('a steadied line', const BrushCorrection()),
    // Behind the pen, the frames move it on (`_takeTheLineOn`).
    (
      'a line steadied far behind the pen',
      const BrushCorrection(stabilization: 100),
    ),
  ]) {
    testWidgets('🚨the samples of the frames built while one is drawn go on '
        'the stroke as one step once it is up ($line)', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: together,
        correction: correction,
      );
      pen.move(const Offset(40, 20));
      await tester.pump();
      final before = overlay.dabs.length;
      expect(before, greaterThan(0), reason: 'no frame drawn: a step');

      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      final stepsBefore = overlay.moveMark.count;
      for (final x in const [80.0, 120.0, 160.0, 200.0]) {
        pen.move(Offset(x, 20));
        // A frame's time goes by: a line behind the pen moves on in it.
        await tester.pump(const Duration(milliseconds: 8));
      }
      // The pen rests: from the second frame after its last sample, a line
      // behind it is moved on by the frames alone (StrokeStabilizer.lookAgain).
      for (var frame = 0; frame < 3; frame++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(
        overlay.dabs.length,
        before,
        reason: 'nothing goes on the stroke while a frame is drawn',
      );
      expect(overlay.moveMark.count, stepsBefore);

      // Up: the held dabs wait for the next frame, and a sample come before
      // it goes with them.
      drawn.complete();
      await tester.idle();
      expect(
        [overlay.dabs.length, overlay.moveMark.count],
        [before, stepsBefore],
        reason: 'laid at the frame after the up, not as it goes up',
      );
      pen.move(const Offset(240, 20));
      await tester.pump(const Duration(milliseconds: 8));
      expect(
        overlay.dabs.length,
        greaterThan(before),
        reason: 'on the stroke at the frame after the up',
      );
      expect(
        overlay.moveMark.count,
        stepsBefore + 1,
        reason: 'the four frames\' samples and the one between, one step',
      );
      if (correction == BrushCorrection.none) {
        expect(
          overlay.dabs.last.center.x,
          closeTo(240, 4),
          reason: 'the sample come between the up and the frame, in it',
        );
      }

      pen.lift(const Offset(240, 20));
      await tester.pump();
      await tester.pump();
    });

    // 🗣️유저 2026-12-21 (card a-stroke-trails-three-times-tvpaints): 「일단
    // 최우선항목은 선이 펜을 늦게 따라오는점이야」.
    testWidgets('🚨where the canvas\'s picture is seen beneath the window, a '
        'step waits for no frame of the app\'s — one at a time all the same '
        '($line)', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: together,
        correction: correction,
      );
      pen.move(const Offset(40, 20));
      await tester.pump();
      together.seenBeneath = true;

      var steps = overlay.moveMark.count;
      pen.move(const Offset(80, 20));
      pen.move(const Offset(120, 20));
      expect(overlay.moveMark.count, steps, reason: 'the turn is not over');
      await tester.idle();
      steps += 1;
      expect(overlay.moveMark.count, steps, reason: 'one step, in no frame');

      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      pen.move(const Offset(160, 20));
      await tester.idle();
      pen.move(const Offset(200, 20));
      await tester.idle();
      expect(overlay.moveMark.count, steps, reason: 'a frame is being drawn');
      drawn.complete();
      await tester.idle();
      steps += 1;
      expect(overlay.moveMark.count, steps, reason: 'as it goes up');

      // Up as they go to the GPU ([PicturesUpTogether.goesAhead]): the next
      // goes beside one on its way, and waits for the first of two.
      final gates = [Completer<void>(), Completer<void>()];
      together.goesAhead(gates.first.future);
      pen.move(const Offset(240, 20));
      await tester.idle();
      steps += 1;
      expect(overlay.moveMark.count, steps, reason: 'one is on its way');
      together.goesAhead(gates.last.future);
      pen.move(const Offset(280, 20));
      await tester.idle();
      pen.move(const Offset(320, 20));
      await tester.idle();
      expect(overlay.moveMark.count, steps, reason: 'two are on their way');
      gates.first.complete();
      await tester.idle();
      expect(overlay.moveMark.count, steps + 1, reason: 'one of them through');
      gates.last.complete();

      pen.lift(const Offset(200, 20));
      await tester.pump();
      await tester.pump();
    });

    testWidgets('🚨a frame lays one step, the pen\'s samples and what the '
        'frame moves a steadied line on together ($line)', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: PicturesUpTogether(),
        correction: correction,
      );
      final start = overlay.moveMark.count;
      var steps = start;
      for (final x in const [40.0, 80.0, 120.0, 160.0, 200.0]) {
        pen.move(Offset(x, 20));
        await tester.pump(const Duration(milliseconds: 8));
        expect(
          overlay.moveMark.count,
          lessThanOrEqualTo(steps + 1),
          reason: 'one step a frame, at $x',
        );
        steps = overlay.moveMark.count;
      }
      expect(steps, greaterThan(start), reason: '⛔premise: the line moved');
      pen.lift(const Offset(200, 20));
      await tester.pump();
      await tester.pump();
    });

    testWidgets('🚨the frame after a held step\'s frame is up lays it as one '
        'step with what that frame moves a resting pen\'s line on ($line)', (
      tester,
    ) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: together,
        correction: correction,
      );
      pen.move(const Offset(200, 20));
      await tester.pump(const Duration(milliseconds: 8));
      // The pen rests while a frame is drawn: a line behind it is moved on
      // by the frames, held — the step each lays asks for the next frame's
      // own, before that frame's steadying does.
      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      for (var frame = 0; frame < 4; frame++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      final steps = overlay.moveMark.count;
      drawn.complete();
      await tester.idle();
      await tester.pump(const Duration(milliseconds: 8));
      expect(
        overlay.moveMark.count,
        lessThanOrEqualTo(steps + 1),
        reason: 'what was held and what the frame moved on, one step',
      );
      pen.lift(const Offset(200, 20));
      await tester.pump();
      await tester.pump();
    });

    testWidgets('🚨a pen lifted while a frame is drawn lays every sample it '
        'held before the stroke lands ($line)', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: together,
        correction: correction,
      );
      pen.move(const Offset(40, 20));
      await tester.pump();

      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      pen.move(const Offset(120, 20));
      await tester.pump();
      pen.move(const Offset(200, 20));
      await tester.pump();
      final held = overlay.dabs.length;
      // The stroke lands at the lift and the overlay is let go of there:
      // what it took before that is read as it takes it.
      var most = held;
      void took() => most = overlay.dabs.length > most
          ? overlay.dabs.length
          : most;
      overlay.addListener(took);
      addTearDown(() => overlay.removeListener(took));
      pen.lift(const Offset(200, 20));
      await tester.pump();

      expect(
        most,
        greaterThan(held),
        reason: 'the samples held went on the stroke at the lift, the frame '
            'still being drawn',
      );
      drawn.complete();
      await tester.pump();
      await tester.pump();
    });
  }

  testWidgets('🚨in the app\'s own frames each takes a resting pen\'s line '
      'on, and shows it itself, till it stands at the pen', (tester) async {
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final pen = await aPenOn(
      tester,
      overlay: overlay,
      together: PicturesUpTogether(),
      correction: const BrushCorrection(stabilization: 100),
    );
    pen.move(const Offset(200, 20));
    // The first after a sample tells where the pen's time stands.
    await tester.pump(const Duration(milliseconds: 8));
    var tip = overlay.dabs.last.center.x;
    for (var frame = 0; frame < 5; frame += 1) {
      expect(
        tester.binding.transientCallbackCount,
        greaterThan(0),
        reason: 'the next one is asked for',
      );
      await tester.pump(const Duration(milliseconds: 8));
      expect(overlay.dabs.last.center.x, greaterThan(tip));
      tip = overlay.dabs.last.center.x;
    }
    for (var frame = 0; frame < 1000 && tip < 199; frame += 1) {
      await tester.pump(const Duration(milliseconds: 8));
      tip = overlay.dabs.last.center.x;
    }
    expect(tip, closeTo(200, 1));

    pen.lift(const Offset(200, 20));
    await tester.pump();
    await tester.pump();
  });

  testWidgets('🚨while a step is held for a frame being drawn, none of the '
      'app\'s is drawn for the samples that come, and it is in the first '
      'after', (tester) async {
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final together = PicturesUpTogether();
    final pen = await aPenOn(tester, overlay: overlay, together: together);
    pen.move(const Offset(40, 20));
    for (var gone = 0; gone < 5; gone += 1) {
      await tester.pump();
    }

    final up = Completer<void>();
    unawaited(together.joined(up.future));
    final (drawn, dabs) = (binding.drawnFrames, overlay.dabs.length);
    for (final x in const [80.0, 120.0, 160.0]) {
      pen.move(Offset(x, 20));
      expect(binding.hasScheduledFrame, isTrue, reason: 'it is looked for');
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(overlay.dabs.length, dabs, reason: '⛔premise: held');
    expect(binding.drawnFrames, drawn);

    up.complete();
    await tester.idle();
    await tester.pump(const Duration(milliseconds: 8));
    expect(overlay.dabs.length, greaterThan(dabs));
    expect(binding.drawnFrames, drawn + 1);

    pen.lift(const Offset(160, 20));
    await tester.pump();
    await tester.pump();
  });

  // 🔬검증/서피스 2026-12-28 (card a-pen-down-before-the-canvas-rests-waits-
  // for-the-apps-frame): each was drawn, whatever it found.
  testWidgets('🚨a frame that finds the steadied line where it stood is not '
      'drawn, and one that takes it on is', (tester) async {
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final pen = await aPenOn(
      tester,
      overlay: overlay,
      together: PicturesUpTogether(),
      correction: const BrushCorrection(stabilization: 100),
    );
    pen.move(const Offset(200, 20));
    await tester.pump(const Duration(milliseconds: 8));

    for (var round = 0; round < 6; round += 1) {
      var (drawn, dabs) = (binding.drawnFrames, overlay.dabs.length);
      await tester.pump(const Duration(milliseconds: 8));
      expect(overlay.dabs.length, greaterThan(dabs), reason: '⛔premise');
      expect(binding.drawnFrames, drawn + 1, reason: 'in the look itself');

      // At the time of the one before: the line has nowhere to go. The
      // pictures the step took the place of go by frames drawn, three
      // (`DeferredImageDisposer`).
      for (var gone = 0; gone < 4; gone += 1) {
        await tester.pump();
      }
      (drawn, dabs) = (binding.drawnFrames, overlay.dabs.length);
      for (var look = 0; look < 3; look += 1) {
        expect(binding.hasScheduledFrame, isTrue, reason: 'it looks on');
        await tester.pump();
      }
      expect(overlay.dabs.length, dabs, reason: '⛔premise');
      expect(binding.drawnFrames, drawn);
    }

    pen.lift(const Offset(200, 20));
    await tester.pump();
    await tester.pump();
  });

  // 🗣️유저 2026-12-25 (card the-line-stands-within-ten-ms-of-the-pen):
  // 「그을때마다 모든행 준비하던거 안하게하는거처럼 …」 — a line behind the pen
  // asked for every frame of the app's, and was seen in none.
  testWidgets('🚨where the canvas\'s picture is seen beneath the window, a '
      'steadied line behind the pen is taken on in no frame of the app\'s',
      (tester) async {
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final together = PicturesUpTogether();
    final pen = await aPenOn(
      tester,
      overlay: overlay,
      together: together,
      correction: const BrushCorrection(stabilization: 100),
    );
    final beats = <Timer>[];
    Future<void> hearing(Future<void> Function() what) => runZoned(
      what,
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (self, parent, zone, period, beat) {
          beats.add(parent.createPeriodicTimer(zone, period, beat));
          return beats.last;
        },
      ),
    );
    double tip() => overlay.dabs.last.center.x;
    Future<void> rest(Duration time) async {
      await tester.binding.delayed(time);
      await tester.idle();
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: 'no frame is asked for a line no frame shows',
      );
    }

    // A while into the run, by the frames' clock.
    await tester.pump(const Duration(seconds: 1));
    pen.move(const Offset(100, 20));
    await tester.pump(const Duration(milliseconds: 8));
    expect(
      tester.binding.transientCallbackCount,
      greaterThan(0),
      reason: 'seen in the frames, the next one is to take it on',
    );

    // Seen beneath from here on: the frame asked last takes it on, and the
    // beats go on from where that left it, no sample come since.
    together.seenBeneath = true;
    await hearing(() => tester.pump(const Duration(milliseconds: 8)));
    final left = tip();
    expect(left, lessThan(60), reason: '⛔premise: the line is far behind');
    await rest(const Duration(milliseconds: 40));
    final soon = tip();
    expect(soon, greaterThan(left), reason: 'the beats take the line on');
    expect(soon, lessThan(95), reason: 'by the time gone, not to the pen');

    // The pen goes on, and rests: its line comes to where it is.
    pen.move(const Offset(200, 20));
    await rest(const Duration(seconds: 8));
    expect(tip(), closeTo(200, 1));
    expect(beats.single.isActive, isFalse, reason: 'it stands at the pen');

    // Lifted while the line is behind: no beat is left.
    await hearing(() async => pen.move(const Offset(300, 20)));
    expect(beats.last.isActive, isTrue, reason: '⛔premise: it is behind');
    pen.lift(const Offset(300, 20));
    expect(beats.where((beat) => beat.isActive), isEmpty);
    await tester.pump();
    await tester.pump();
  });

  // 🔬What the frame statistics count of it (`StrokeSteps`): each step as
  // it goes, with the dabs it carried.
  group('the frame statistics', () {
    setUp(() {
      MeasurementMode.debugWindow.value = true;
      StrokeSteps.forget();
    });
    tearDown(() {
      MeasurementMode.reset();
      StrokeSteps.forget();
    });

    testWidgets('count each step as it goes, with every dab it carried — the '
        'samples held while a frame is drawn as one', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(tester, overlay: overlay, together: together);
      pen.move(const Offset(40, 20));
      await tester.pump();
      final steps = StrokeSteps.stepsCounted;
      expect(steps, greaterThan(0));
      expect(
        StrokeSteps.dabsCounted,
        overlay.dabs.length,
        reason: 'every dab on the stroke, of a step counted',
      );

      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      final before = overlay.dabs.length;
      final ups = StrokeSteps.upMicros.length;
      for (final x in const [80.0, 120.0, 160.0]) {
        pen.move(Offset(x, 20));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(StrokeSteps.stepsCounted, steps, reason: 'none goes meanwhile');

      drawn.complete();
      await tester.idle();
      expect(StrokeSteps.stepsCounted, steps, reason: 'out at the next frame');
      // The paint of the frame that lays it puts up the frame of the
      // canvas's that shows it — after the step, before it is told up.
      final shown = Completer<void>();
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => unawaited(together.joined(shown.future)),
      );
      await tester.pump();
      expect(
        StrokeSteps.stepsCounted,
        steps + 1,
        reason: 'the frames\' samples, one step',
      );
      expect(StrokeSteps.dabsKept.last, overlay.dabs.length - before);
      expect(
        StrokeSteps.upMicros,
        hasLength(ups),
        reason: 'not up till the frame that shows it is',
      );
      shown.complete();
      await tester.idle();
      expect(StrokeSteps.upMicros, hasLength(ups + 1));
      expect(
        StrokeSteps.upMicros.last,
        greaterThanOrEqualTo(StrokeSteps.heldMicros.last),
        reason: 'up once out, timed from the same dab',
      );

      pen.lift(const Offset(160, 20));
      await tester.pump();
      await tester.pump();
    });

    testWidgets('tell a stroke\'s first step from its press — its dab queued '
        'as the press is handled, out after — and its landing from its '
        'lift', (tester) async {
      // Each reading of the clock a microsecond on from the one before.
      var reads = 0;
      StrokeSteps.debugMicros = () => reads += 1;
      addTearDown(() => StrokeSteps.debugMicros = null);
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(tester, overlay: overlay, together: together);
      final first = StrokeSteps.firstStep!;
      expect(first.dab, lessThan(first.armed), reason: 'queued in its press');
      expect(
        first.armed,
        lessThan(first.dab + first.held),
        reason: 'armed before the step went out',
      );
      expect(first.up, isNotNull, reason: 'up at the frame painted');
      expect(StrokeSteps.landing, isNull);

      pen.move(const Offset(60, 20));
      await tester.pump();
      expect(StrokeSteps.firstStep, first, reason: 'a step, not the first');
      pen.lift(const Offset(60, 20));
      final landing = StrokeSteps.landing!;
      expect(landing.up, isNull, reason: 'landed, not up');
      expect(landing.commit, greaterThan(0), reason: 'from the lift');
      // The paint after it puts up the frame of the canvas's that shows it.
      final shown = Completer<void>();
      unawaited(together.joined(shown.future));
      await tester.pump();
      expect(StrokeSteps.landing?.up, isNull, reason: 'not up till it is');
      shown.complete();
      await tester.idle();
      expect(StrokeSteps.landing?.up, greaterThan(landing.commit));
      await tester.pump();
    });

    testWidgets('count nothing while they are off', (tester) async {
      MeasurementMode.debugWindow.value = false;
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final pen = await aPenOn(tester, overlay: overlay, together: null);
      pen.move(const Offset(60, 20));
      await tester.pump();
      expect(overlay.moveMark.count, greaterThan(0), reason: 'a stroke drawn');
      pen.lift(const Offset(60, 20));
      await tester.pump();
      await tester.pump();
      expect([StrokeSteps.stepsCounted, StrokeSteps.dabsKept], [0, isEmpty]);
    });
  });

  testWidgets('a stroke under no canvas\'s pictures steps at every frame', (
    tester,
  ) async {
    // A host of the view alone: no canvas's pictures to wait for.
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final pen = await aPenOn(tester, overlay: overlay, together: null);
    var steps = overlay.moveMark.count;
    for (final x in const [60.0, 110.0, 160.0]) {
      pen.move(Offset(x, 20));
      await tester.pump();
      expect(overlay.moveMark.count, steps + 1);
      steps = overlay.moveMark.count;
    }
    pen.lift(const Offset(160, 20));
    await tester.pump();
    await tester.pump();
  });

  // 🔬What the newest stroke did by the span (`StrokeByTheSpan`), told
  // through the doors the frame statistics count by — with those off:
  // a line that stands only while nothing reads it is read after.
  group('the newest stroke by the span, the frame statistics off', () {
    const span = StrokeByTheSpan.spanMicros;
    const pressedAt = 3000000;
    var now = pressedAt;

    setUp(() {
      now = pressedAt;
      StrokeByTheSpan.debugMicros = () => now;
      StrokeByTheSpan.forget();
      StrokeSteps.forget();
    });
    tearDown(() {
      StrokeByTheSpan.debugMicros = null;
      StrokeByTheSpan.forget();
    });

    testWidgets("counts the pen's samples, the dabs queued and the "
        'steps laid where each fell from the press, and when the pen '
        'lifted', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final pen = await aPenOn(tester, overlay: overlay, together: null);
      expect(MeasurementMode.debugWindow.value, isFalse, reason: 'premise');
      expect(
        StrokeByTheSpan.counted(StrokeDid.queued).first,
        greaterThan(0),
        reason: "the press's own dabs",
      );
      expect(
        StrokeByTheSpan.counted(StrokeDid.steps).first,
        1,
        reason: 'laid at the frame after the press',
      );

      now = pressedAt + span * 2;
      pen.move(const Offset(60, 20));
      await tester.pump();
      expect(StrokeByTheSpan.counted(StrokeDid.points)[2], 1);
      expect(StrokeByTheSpan.counted(StrokeDid.queued)[2], greaterThan(0));
      expect(StrokeByTheSpan.counted(StrokeDid.steps)[2], 1);
      for (final what in const [
        StrokeDid.points,
        StrokeDid.queued,
        StrokeDid.steps,
      ]) {
        expect(StrokeByTheSpan.counted(what)[1], 0, reason: what.name);
      }

      now = pressedAt + 260000;
      pen.lift(const Offset(60, 20));
      await tester.pump();
      await tester.pump();
      expect(StrokeByTheSpan.lines().first, endsWith('lift 260 ms'));
      expect(
        StrokeSteps.stepsCounted,
        0,
        reason: 'the statistics are off: their own count is none',
      );
    });

    testWidgets("counts a step held for a frame of the canvas's "
        'pictures being drawn — none laid till it is up', (tester) async {
      final overlay = ActiveStrokeOverlayModel(tileSize: 128);
      addTearDown(overlay.dispose);
      final together = PicturesUpTogether();
      final pen = await aPenOn(
        tester,
        overlay: overlay,
        together: together,
      );
      expect(StrokeByTheSpan.counted(StrokeDid.held), everyElement(0));

      final drawn = Completer<void>();
      unawaited(together.joined(drawn.future));
      now = pressedAt + span;
      pen.move(const Offset(60, 20));
      await tester.pump(const Duration(milliseconds: 8));
      expect(StrokeByTheSpan.counted(StrokeDid.held)[1], 1);
      expect(StrokeByTheSpan.counted(StrokeDid.steps)[1], 0);

      drawn.complete();
      await tester.idle();
      now = pressedAt + span * 2;
      await tester.pump(const Duration(milliseconds: 8));
      expect(
        StrokeByTheSpan.counted(StrokeDid.steps)[2],
        1,
        reason: 'laid at the frame after it is up',
      );
      expect(StrokeByTheSpan.counted(StrokeDid.held)[2], 0);

      pen.lift(const Offset(60, 20));
      await tester.pump();
      await tester.pump();
    });
  });

  testWidgets('🐞the debug window is told the times the pen\'s samples went '
      'into the line at, and the line\'s own where the frames took it on '
      '(PENIN, card every-path-takes-every-point-the-os-saw)', (tester) async {
    MeasurementMode.debugWindow.value = true;
    addTearDown(() => MeasurementMode.debugWindow.value = false);
    addTearDown(PenIntoTheLine.forget);
    final overlay = ActiveStrokeOverlayModel(tileSize: 128);
    addTearDown(overlay.dispose);
    final pen = await aPenOn(
      tester,
      overlay: overlay,
      together: null,
      // Far behind the pen: the frames take the line on while it rests.
      correction: const BrushCorrection(stabilization: 100),
    );
    expect(PenIntoTheLine.newest, isNull, reason: 'pressed: none went in');

    pen.move(const Offset(40, 20));
    for (var frame = 0; frame < 3; frame++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    // A sample from before the time the frames took the line to.
    pen.move(const Offset(80, 20));

    final said = PenIntoTheLine.newest!;
    expect(
      (said.points, said.firstMicros, said.gapMicros, said.gapNth),
      (2, 8000, 8000, 2),
      reason: 'each 8 ms after the one before, on the pen\'s clock',
    );
    expect(said.late, 1, reason: 'the frames had taken the line past it');

    pen.lift(const Offset(80, 20));
    await tester.pump();
    await tester.pump();
  });
}
