import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/present_pacing.dart'
    show clockStarted, clockStopped;
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/look_test_binding.dart';
import '../../helpers/raster_parity.dart';

/// 🚨WHAT A TICK MOVES IS DRAWN LIVE BETWEEN A STILL REGION'S STRATA
/// (10-12): a cut playing changed the timeline's dock on every film frame —
/// its cursor, its playhead's writing, its counter, each on a tick layer of
/// its own — so the region was never still, and every frame drew all of it
/// again (the side rails, which hold no tick, came from their images on 75
/// frames of 75; the timeline's dock on none). A still region is cut at
/// every tick that moved while the rest of it stood still, each part a
/// part of one image, the ticks drawn live in their places — so the order
/// the region paints in is kept by construction.
const double _left = 20;
const double _top = 20;
const double _width = 240;
const double _height = 200;

const _ground = Color(0xFF1E88E5);
const _mark = Color(0xFFE53935);
const _cover = Color(0xFF43A047);

RenderStillRaster _region(WidgetTester tester) =>
    tester.renderObject<RenderStillRaster>(find.byType(StillRaster));

/// A gap in the frames long enough for a region at the shortest wait
/// (`_FrameGap`), and one long enough for a region at its longest.
const _gapStep = Duration(milliseconds: 50);
const _longGap = Duration(milliseconds: 50 * 16);

Future<void> _frame(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i += 1) {
    await _frame(tester);
  }
}

/// The region's live tick stands still past the shortest stay, the frames
/// flowing, and is taken back into its stratum in the gap after them.
Future<void> _takenBackInAGap(WidgetTester tester) async {
  await _frames(tester, StillRaster.maxStillFrames + 2);
  await tester.binding.delayed(_longGap);
  await _frame(tester);
}

/// Moves the tick a pixel a frame — a tick that moves while the rest of
/// the region stands still — until the region draws from its strata.
Future<void> _moveUntilStill(
  WidgetTester tester,
  ValueNotifier<double> at,
) async {
  for (var i = 0; i < StillRaster.maxStillFrames * 4; i += 1) {
    if (_region(tester).debugDrawnFromImage) {
      return;
    }
    at.value = (at.value + 1) % 180;
    await tester.pump();
  }
}

/// Lets the strata just taken live until they paid for themselves — ones
/// thrown away sooner make the next wait longer ([StillRaster.framesToPay]).
Future<void> _untilPaid(WidgetTester tester) async {
  for (var i = 0; i < StillRaster.framesToPay; i += 1) {
    await _frame(tester);
  }
}

/// The bytes of an image that holds the region ONCE: its own device
/// pixels, and one more each way for where it sits on the grid — with
/// [beside] more logical pixels of width.
int _onceBytes(WidgetTester tester, {double beside = 0}) {
  final ratio = tester.view.devicePixelRatio;
  final width = (_width * ratio).ceil() + 1;
  final besides = beside == 0 ? 0 : (beside * ratio).ceil() + 1;
  return (width + besides) * ((_height * ratio).ceil() + 1) * 4;
}

/// A 10×10 mark at [at] along the tick's 200×40 box.
class _Mark extends CustomPainter {
  _Mark(this.at) : super(repaint: at);

  final ValueNotifier<double> at;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(at.value, 0, 10, 10),
      Paint()..color = _mark,
    );
  }

  @override
  bool shouldRepaint(_Mark oldDelegate) => oldDelegate.at != at;
}

/// Painted after the tick: a mark over the tick's box, one beside it and
/// one under it.
class _After extends CustomPainter {
  const _After();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = _cover;
    canvas
      // See-through: drawn in two pieces' places it would show twice.
      ..drawRect(
        const Rect.fromLTWH(20, 0, 30, 20),
        Paint()..color = _cover.withAlpha(0x80),
      )
      ..drawRect(const Rect.fromLTWH(210, 10, 20, 20), paint)
      ..drawRect(const Rect.fromLTWH(180, 150, 30, 30), paint);
  }

  @override
  bool shouldRepaint(_After oldDelegate) => false;
}

/// A region of still ground with a tick across its top — [wrap] put around
/// the tick, [after] painted over everything once the tick is.
Widget _regionWith(
  ValueNotifier<double> at, {
  Widget Function(Widget tick)? wrap,
  Widget? after,
  Key? key,
}) {
  final tick = TickLayer(child: CustomPaint(painter: _Mark(at)));
  return StillRaster(
    key: key,
    debugLabel: 'test',
    child: Stack(
      children: [
        const Positioned.fill(
          child: RepaintBoundary(child: ColoredBox(color: _ground)),
        ),
        Positioned(
          left: 0,
          top: 0,
          width: 200,
          height: 40,
          child: wrap == null ? tick : wrap(tick),
        ),
        ?after,
      ],
    ),
  );
}

/// A region of still ground with two ticks, one under the other.
Widget _regionWithTwo(
  ValueNotifier<double> first,
  ValueNotifier<double> second,
) => StillRaster(
  debugLabel: 'test',
  child: Stack(
    children: [
      const Positioned.fill(
        child: RepaintBoundary(child: ColoredBox(color: _ground)),
      ),
      for (final (top, at) in [(0.0, first), (50.0, second)])
        Positioned(
          left: 0,
          top: top,
          width: 200,
          height: 40,
          child: TickLayer(child: CustomPaint(painter: _Mark(at))),
        ),
    ],
  ),
);

/// Painted after the tick, over its left half.
const Widget _coverOverTheTick = Positioned(
  left: 0,
  top: 0,
  width: 100,
  height: 100,
  child: RepaintBoundary(child: ColoredBox(color: _cover)),
);

Future<void> _pump(WidgetTester tester, Widget region, {double left = _left}) =>
    pumpSurface(tester, region, left: left, width: _width, height: _height);

void main() {
  // The app's own frame law, for a running clock's look to be the real one.
  final binding = LookTestBinding.ensureInitialized();

  setUpAll(StaticRaster.ensureFrameClock);

  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  testWidgets('🚨a region whose only change is a tick is drawn from its '
      'strata — the tick moving live between them, leaving no trace where '
      'it was', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: still');
    final taken = region.debugCaptureCount;

    for (final x in [50.0, 120.0, 30.0]) {
      at.value = x;
      await tester.pump();
      expect(region.debugDrawnFromImage, isTrue, reason: 'the tick at $x');
      final bytes = await captureBytes(tester);
      expect(
        capturePixelAt(tester, bytes, Offset(_left + x + 5, _top + 5)),
        _mark,
        reason: 'the tick drawn where it is now, $x',
      );
      expect(
        capturePixelAt(tester, bytes, const Offset(_left + 175, _top + 5)),
        _ground,
        reason: 'the strata hold no tick of their own',
      );
    }
    expect(region.debugCaptureCount, taken, reason: 'not retaken');
  });

  testWidgets('🚨a stratum is cut to the region — a child laid out past it '
      'costs the image no pixel the region cannot show', (tester) async {
    // A picture's bounds are its boundary's whole box: a row of a timeline
    // is as wide as its whole run, the region shows a page of it.
    await _pump(
      tester,
      const StillRaster(
        debugLabel: 'test',
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: _width * 8,
          maxWidth: _width * 8,
          child: RepaintBoundary(child: ColoredBox(color: _ground)),
        ),
      ),
    );
    final region = _region(tester);
    for (var i = 0; i < StillRaster.stillFrames + 2; i += 1) {
      await _frame(tester);
    }
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: still');
    expect(region.rasterBytes, inInclusiveRange(1, _onceBytes(tester)));
  });

  testWidgets('🚨a tick something painted after it covers is drawn UNDER it '
      '— the strata keep the order the region paints in', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at, after: _coverOverTheTick));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    expect(
      region.debugDrawnFromImage,
      isTrue,
      reason: '↩️a covered tick kept its region painting: a picture\'s '
          'bounds are its boundary\'s box, so nearly every tick in the '
          'timeline read as covered',
    );

    at.value = 50;
    await tester.pump();
    expect(region.debugDrawnFromImage, isTrue);
    var bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 55, _top + 5)),
      _cover,
      reason: 'what is painted after the tick stays over it',
    );

    at.value = 150;
    await tester.pump();
    bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 155, _top + 5)),
      _mark,
      reason: 'past the cover the tick shows',
    );
  });

  testWidgets('🚨a tick under a transform is drawn live under it, as it was '
      'in place', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    Widget scaled(Widget tick) => Transform.scale(scale: 0.5, child: tick);
    await _pump(
      tester,
      _regionWith(at, wrap: scaled, key: const ValueKey('image')),
    );
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    at.value = 120;
    await tester.pump();
    expect(_region(tester).debugDrawnFromImage, isTrue);
    final fromStrata = await captureBytes(tester);

    StillRaster.debugCachePaysOverride = false;
    await _pump(
      tester,
      _regionWith(at, wrap: scaled, key: const ValueKey('painted')),
    );
    await tester.pumpAndSettle();
    final painted = await captureBytes(tester);
    final result = compareRasters(
      fromStrata,
      painted,
      width: (parityCaptureWidth * tester.view.devicePixelRatio).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(result.over, 0, reason: '${result.where} ${result.samples}');
  });

  testWidgets('🚨a tick under a clip is clipped as it was in place', (
    tester,
  ) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        wrap: (tick) => ClipRect(clipper: const _LeftHalf(), child: tick),
      ),
    );
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');

    at.value = 150;
    await tester.pump();

    expect(_region(tester).debugDrawnFromImage, isTrue);
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 155, _top + 5)),
      _ground,
      reason: 'past the clip the tick does not show',
    );
    at.value = 50;
    await tester.pump();
    expect(
      capturePixelAt(
        tester,
        await captureBytes(tester),
        const Offset(_left + 55, _top + 5),
      ),
      _mark,
      reason: '⛔premise: inside the clip it does',
    );
  });

  testWidgets('🚨a tick under a fade stands the region down — a fade is the '
      'group\'s, and cut into parts the parts would show through each '
      'other', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        wrap: (tick) => Opacity(opacity: 0.5, child: tick),
      ),
    );
    await _moveUntilStill(tester, at);
    final region = _region(tester);

    expect(region.debugDrawnFromImage, isFalse);
    expect(region.standDown, StillStandDown.unvouched);
    expect(region.debugTickRefusals.single, contains('OpacityLayer'));
  });

  testWidgets('🚨a tick that stood still while the strata were taken is in '
      'its stratum — when it moves, the strata are taken again in that '
      'frame, it live between them, and the frame is drawn from them', (
    tester,
  ) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    for (var i = 0; i < StillRaster.maxStillFrames * 2; i += 1) {
      if (_region(tester).debugDrawnFromImage) {
        break;
      }
      await _frame(tester);
    }
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: still');
    expect(region.debugLiveTicks, isEmpty, reason: '⛔premise: in a stratum');
    await _untilPaid(tester);

    // 🔬F-244-drag-start: that frame drew the whole region live, and the
    // strata were taken again right after it — at every drag's start.
    final before = region.debugCaptureCount;
    at.value = 60;
    await tester.pump();
    expect(region.debugCaptureCount, before + 1, reason: 'taken again');
    expect(
      region.debugDrawnFromImage,
      isTrue,
      reason: 'in the frame the tick moved in',
    );
    expect(region.debugLiveTicks, hasLength(1), reason: 'the tick, live');
    expect(
      capturePixelAt(
        tester,
        await captureBytes(tester),
        const Offset(_left + 65, _top + 5),
      ),
      _mark,
    );

    final taken = region.debugCaptureCount;
    at.value = 100;
    await tester.pump();
    expect(region.debugDrawnFromImage, isTrue, reason: 'drawn live now');
    expect(region.debugCaptureCount, taken);
  });

  testWidgets('two regions whose ticks start moving in one frame: one is '
      'taken again in that frame and drawn from it, the other drawn live and '
      'taken after it — one image a frame', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    // Each region as wide as its tick — no overflow, so no clip over it.
    await pumpSurface(
      tester,
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _regionWith(at, key: const ValueKey('a'))),
          Expanded(child: _regionWith(at, key: const ValueKey('b'))),
        ],
      ),
      left: 10,
      width: 400,
      height: _height,
    );
    final regions = tester
        .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
        .toList();
    bool still(RenderStillRaster r) =>
        r.debugDrawnFromImage && r.debugLiveTicks.isEmpty;
    for (var i = 0; i < StillRaster.maxStillFrames * 2; i += 1) {
      if (regions.every(still)) {
        break;
      }
      await _frame(tester);
    }
    expect(regions.every(still), isTrue, reason: '⛔premise: both still');
    await _untilPaid(tester);
    int taken() => regions.fold(0, (sum, r) => sum + r.debugCaptureCount);

    final before = taken();
    at.value = 60;
    await tester.pump();
    expect(
      [for (final r in regions) r.debugDrawnFromImage],
      unorderedEquals([true, false]),
      reason: 'one image first drawn a frame',
    );
    expect(taken(), before + 2, reason: 'the other taken after the frame');

    await _frame(tester);
    expect(regions.every((r) => r.debugDrawnFromImage), isTrue);
    expect(taken(), before + 2);
  });

  testWidgets('🚨a tick inside a tick: the inner one moving is drawn live, and '
      'what the outer one holds beside it stays in the strata', (
    tester,
  ) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    // The outer tick is added again with the inner one on every move,
    // whatever it holds itself.
    Widget inside(Widget tick) => SizedBox(
      width: 200,
      height: 40,
      child: TickLayer(
        child: Stack(
          children: [
            const Positioned(
              left: 150,
              top: 20,
              width: 40,
              height: 20,
              child: ColoredBox(color: _cover),
            ),
            Positioned(left: 0, top: 0, width: 140, height: 20, child: tick),
          ],
        ),
      ),
    );
    await _pump(tester, _regionWith(at, wrap: inside));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: still');
    expect(
      region.debugLiveTicks,
      [const Size(140, 20)],
      reason: 'the inner tick alone is drawn live',
    );
    final taken = region.debugCaptureCount;
    at.value = 70;
    await tester.pump();
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugCaptureCount, taken);
    final bytes = await captureBytes(tester);
    expect(capturePixelAt(tester, bytes, const Offset(_left + 75, _top + 5)), _mark);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 165, _top + 25)),
      _cover,
      reason: 'what the outer tick holds is drawn from its stratum',
    );
  });

  testWidgets('🚨a tick that moves once a film frame stays live between its '
      'moves — at 144Hz a 24fps film\'s counter stands still for five '
      'refreshes of six', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    final taken = region.debugCaptureCount;

    for (var film = 0; film < 8; film += 1) {
      at.value = (at.value + 7) % 180;
      await tester.pump();
      for (var refresh = 1; refresh < 6; refresh += 1) {
        await _frame(tester);
      }
    }
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugLiveTicks, hasLength(1), reason: 'still live');
    expect(region.debugCaptureCount, taken, reason: 'not retaken');
  });

  testWidgets('🚨a live tick that stops moving is taken into its stratum IN A '
      'GAP IN THE FRAMES, and in no frame — a row\'s tile lands once, a film '
      'frame\'s counter changes every few refreshes', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    final taken = region.debugCaptureCount;

    // It stands still for longer than a moving tick is ever still, the
    // frames flowing — a pointer over the canvas beside the region.
    for (var i = 0; i < StillRaster.maxStillFrames * 3; i += 1) {
      await _frame(tester);
      expect(region.debugDrawnFromImage, isTrue, reason: 'frame $i');
    }
    expect(
      region.debugCaptureCount,
      taken,
      reason: '↩️taken again in the frame its 48 ran out — an image in a '
          'frame for every tick that stopped (11-22)',
    );
    expect(region.debugLiveTicks, hasLength(1), reason: 'live meanwhile');

    await tester.binding.delayed(_gapStep);
    expect(region.debugCaptureCount, taken + 1, reason: 'in the gap');
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'the next frame that comes anyway draws it',
    );
    await _frame(tester);
    expect(region.debugLiveTicks, isEmpty, reason: 'taken into its stratum');
    expect(region.debugDrawnFromImage, isTrue);
    expect(
      capturePixelAt(
        tester,
        await captureBytes(tester),
        Offset(_left + at.value + 5, _top + 5),
      ),
      _mark,
      reason: 'drawn from the stratum where it stood',
    );
  });

  // 🔬11-23: a conte pin that took a picture of the screen under eighteen
  // suites read a row taken again in its own picture's wait — the gap was
  // asked for in the scene the picture built, and ran on the real clock.
  testWidgets('🚨a picture of the screen taken between frames is no frame — '
      'a tick that stood still waits for the gap the frames left, and no '
      'picture\'s wait takes it', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    for (var i = 0; i < StillRaster.maxStillFrames * 3; i += 1) {
      await _frame(tester);
    }
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    final taken = region.debugCaptureCount;

    // The picture, and the real time a busy machine spends around it —
    // longer than a gap.
    await captureBytes(tester);
    await tester.runAsync(() => Future<void>.delayed(_gapStep * 3));
    expect(
      region.debugCaptureCount,
      taken,
      reason: '↩️taken in the picture\'s own wait (11-23)',
    );

    await tester.binding.delayed(_gapStep);
    expect(region.debugCaptureCount, taken + 1, reason: 'in the frames\' gap');
  });

  testWidgets('🚨ticks that stopped at different frames are taken back in '
      'ONE image, in the gap — the pointer coming over a dock moves its tab '
      'strip, the pick a frame later its ruler', (tester) async {
    final first = ValueNotifier<double>(0);
    final second = ValueNotifier<double>(0);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await _pump(tester, _regionWithTwo(first, second));
    await _moveUntilStill(tester, first);
    final region = _region(tester);
    // The second starts a few frames after the first stopped.
    await _frames(tester, 5);
    second.value = 30;
    await tester.pump();
    await _moveUntilStill(tester, second);
    expect(region.debugLiveTicks, hasLength(2), reason: '⛔premise: both');
    final taken = region.debugCaptureCount;

    // Both stand still past their time, five frames apart.
    for (var i = 0; i < StillRaster.maxStillFrames * 3; i += 1) {
      await _frame(tester);
      expect(region.debugDrawnFromImage, isTrue, reason: 'frame $i');
    }
    expect(
      region.debugCaptureCount,
      taken,
      reason: '↩️an image as each one\'s frames ran out, each in a frame',
    );

    await tester.binding.delayed(_longGap);
    expect(region.debugCaptureCount, taken + 1, reason: 'one image for both');
    await _frame(tester);
    expect(region.debugLiveTicks, isEmpty);
    expect(region.debugDrawnFromImage, isTrue);
  });

  testWidgets('🚨a tick taken back that moves again before that paid stays '
      'live TWICE AS LONG the next time — the ruler\'s tick, taken back in '
      'the rest after one pick, moves at the next', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    await _takenBackInAGap(tester);
    expect(region.debugLiveTicks, isEmpty, reason: '⛔premise: taken back');

    // It moves again in the first frame after.
    at.value = (at.value + 1) % 180;
    await tester.pump();
    await _moveUntilStill(tester, at);
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    final taken = region.debugCaptureCount;

    // Past the shortest stay, short of twice it.
    await _frames(tester, StillRaster.maxStillFrames + 12);
    await tester.binding.delayed(_longGap);
    expect(
      region.debugCaptureCount,
      taken,
      reason: 'not taken back — it has learned to stay',
    );
    await _frame(tester);
    expect(region.debugLiveTicks, hasLength(1));

    // Past twice it.
    await _frames(tester, StillRaster.maxStillFrames);
    await tester.binding.delayed(_longGap);
    expect(region.debugCaptureCount, taken + 1, reason: 'taken back now');
  });

  testWidgets('🚨a tick whose taking back PAID stays live the shortest time '
      'again — a stay that only grew would end with every tick drawn live '
      'in every frame', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    // Taken back, moved at once: it stays twice as long.
    await _takenBackInAGap(tester);
    at.value = (at.value + 1) % 180;
    await tester.pump();
    await _moveUntilStill(tester, at);
    // Taken back again — after twice the time — and drawn from its stratum
    // long enough to have paid, the frames flowing.
    await _frames(tester, StillRaster.maxStillFrames * 2 + 2);
    await tester.binding.delayed(_longGap);
    await _frame(tester);
    expect(region.debugLiveTicks, isEmpty, reason: '⛔premise: taken back');
    await _frames(tester, StillRaster.framesToPay + 2);

    at.value = (at.value + 1) % 180;
    await tester.pump();
    await _moveUntilStill(tester, at);
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    final taken = region.debugCaptureCount;

    // Past the shortest stay, short of twice it.
    await _frames(tester, StillRaster.maxStillFrames + 12);
    await tester.binding.delayed(_longGap);
    expect(region.debugCaptureCount, taken + 1, reason: 'the shortest again');
  });

  testWidgets('a stay grows to sixteen times the shortest and no further — '
      'as far past it as a region\'s wait goes past its own', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(tester, _regionWith(at));
    await _moveUntilStill(tester, at);
    final region = _region(tester);
    const shortest = StillRaster.maxStillFrames;
    const short = 12;
    // Taken back and moved at once, over and over: it stays twice as long
    // each time — and the last time no longer than the time before.
    for (final stay in const [1, 2, 4, 8, 16, 16]) {
      final taken = region.debugCaptureCount;
      // Short of that stay a gap takes nothing.
      await _frames(tester, shortest * stay - short);
      await tester.binding.delayed(_longGap);
      await _frame(tester);
      expect(
        region.debugCaptureCount,
        taken,
        reason: 'live yet short of $stay times the shortest stay',
      );
      expect(region.debugLiveTicks, hasLength(1));
      // Past it the next gap takes it back.
      await _frames(tester, short + 2);
      await tester.binding.delayed(_longGap);
      await _frame(tester);
      expect(
        region.debugLiveTicks,
        isEmpty,
        reason: 'taken back after $stay times the shortest stay',
      );
      at.value = (at.value + 1) % 180;
      await tester.pump();
      await _moveUntilStill(tester, at);
      expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');
    }
  });

  testWidgets('🚨something painted after a tick but beside it lets the region '
      'be still, and is drawn UNDER the tick — which is drawn first shows '
      'only where two things overlap — so the image holds the region once', (
    tester,
  ) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        after: const Positioned(
          left: 0,
          top: 60,
          width: 100,
          height: 100,
          child: RepaintBoundary(child: ColoredBox(color: _cover)),
        ),
      ),
    );
    await _moveUntilStill(tester, at);
    final region = _region(tester);

    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: cut');
    expect(
      region.rasterBytes,
      inInclusiveRange(1, _onceBytes(tester)),
      reason: '🔬F-244-drag-start ③: a stratum was every picture painted '
          'between two live ticks, and the timeline\'s dock kept an image '
          '2.9–3.6 times its size — what was painted after the moving '
          'cursor took a part of its own',
    );
    expect(
      capturePixelAt(
        tester,
        await captureBytes(tester),
        const Offset(_left + 50, _top + 110),
      ),
      _cover,
      reason: 'drawn where it was painted',
    );
  });

  testWidgets('🚨a picture reaches no further than the clips above it — a '
      'box laid out over the tick but clipped beside it goes under it too', (
    tester,
  ) async {
    // A viewport's rows are laid out as far as their run reaches; the
    // viewport shows a page of them.
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        after: const Positioned(
          left: 0,
          top: 60,
          width: 100,
          height: 100,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.bottomLeft,
              minHeight: 400,
              maxHeight: 400,
              child: RepaintBoundary(child: ColoredBox(color: _cover)),
            ),
          ),
        ),
      ),
    );
    await _moveUntilStill(tester, at);
    final region = _region(tester);

    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(region.rasterBytes, inInclusiveRange(1, _onceBytes(tester)));
  });

  testWidgets('🚨a tick reaches no further than the clips above it — laid out '
      'past its clip, it lets what is painted beside the clip go under it', (
    tester,
  ) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        wrap: (tick) => ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minHeight: 200,
            maxHeight: 200,
            child: tick,
          ),
        ),
        after: const Positioned(
          left: 0,
          top: 60,
          width: 100,
          height: 100,
          child: RepaintBoundary(child: ColoredBox(color: _cover)),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(TickLayer)).height,
      200,
      reason: '⛔premise: the tick is laid out over the cover, past its clip',
    );
    await _moveUntilStill(tester, at);
    final region = _region(tester);

    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(region.rasterBytes, inInclusiveRange(1, _onceBytes(tester)));
    expect(
      capturePixelAt(
        tester,
        await captureBytes(tester),
        const Offset(_left + 50, _top + 110),
      ),
      _cover,
      reason: 'drawn where it was painted',
    );
  });

  testWidgets('🚨a picture under a fade stays with the fade — sunk under the '
      'tick apart from the rest of the group, where the two overlap the one '
      'would show through the other', (tester) async {
    // The first of the pair is clear of the tick, the second lies over the
    // tick and over the first.
    const pair = Positioned.fill(
      child: Opacity(
        opacity: 0.5,
        child: Stack(
          children: [
            Positioned(
              left: 50,
              top: 60,
              width: 100,
              height: 80,
              child: RepaintBoundary(child: ColoredBox(color: _cover)),
            ),
            Positioned(
              left: 0,
              top: 20,
              width: 100,
              height: 80,
              child: RepaintBoundary(child: ColoredBox(color: _mark)),
            ),
          ],
        ),
      ),
    );
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(at, after: pair, key: const ValueKey('image')),
    );
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    at.value = 150;
    await tester.pump();
    final fromStrata = await captureBytes(tester);

    StillRaster.debugCachePaysOverride = false;
    await _pump(
      tester,
      _regionWith(at, after: pair, key: const ValueKey('painted')),
    );
    await tester.pumpAndSettle();
    final painted = await captureBytes(tester);
    final result = compareRasters(
      fromStrata,
      painted,
      width: (parityCaptureWidth * tester.view.devicePixelRatio).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(
      result.over,
      lessThanOrEqualTo(parityTieBudget),
      reason: '${result.over} beyond the floor, worst ${result.worst}, in '
          '${result.where}: ${result.samples}',
    );
  });

  testWidgets('a narrow part of the image goes beside a wide one — under it, '
      'it took the wide one\'s whole width', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(
        at,
        after: const Positioned(
          left: 0,
          top: 0,
          width: 10,
          height: _height,
          child: RepaintBoundary(child: ColoredBox(color: _cover)),
        ),
      ),
    );
    await _moveUntilStill(tester, at);
    final region = _region(tester);

    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(
      region.rasterBytes,
      inInclusiveRange(_onceBytes(tester) + 1, _onceBytes(tester, beside: 10)),
      reason: 'the column over the tick is a part of its own, beside the '
          'ground\'s',
    );
  });

  testWidgets('🚨a picture painted after a live tick in the region\'s own '
      'picture stays over the tick only in the tick\'s box, and the region '
      'drawn from its pieces is the region as it paints (card a-hover-in-a-'
      'capsule-or-a-dock-takes-the-regions-image-again, 11-25 — ↩️all of it '
      'stayed over, a part the region\'s size)', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    // Painted in the region's picture, so it reaches the region's whole
    // box: a mark over the tick's box, which the tick moves under, and the
    // others in the pieces around it.
    Widget region(Key key) => _regionWith(
      at,
      key: key,
      after: const Positioned.fill(child: CustomPaint(painter: _After())),
    );
    await _pump(tester, region(const ValueKey('image')));
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(_region(tester).debugLiveTicks, hasLength(1), reason: '⛔premise');
    final ratio = tester.view.devicePixelRatio;
    // The region, and the tick's box under it.
    final once =
        ((_width * ratio).ceil() + 1) *
        (((_height + 40) * ratio).ceil() + 2) *
        4;
    expect(
      _region(tester).rasterBytes,
      lessThanOrEqualTo(once),
      reason: 'over the tick, the tick\'s box of the picture and no more',
    );
    at.value = 25;
    await tester.pump();
    final fromStrata = await captureBytes(tester);

    StillRaster.debugCachePaysOverride = false;
    await _pump(tester, region(const ValueKey('painted')));
    await tester.pumpAndSettle();
    final painted = await captureBytes(tester);
    final result = compareRasters(
      fromStrata,
      painted,
      width: (parityCaptureWidth * ratio).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(
      result.over,
      lessThanOrEqualTo(parityTieBudget),
      reason: '${result.over} beyond the floor, worst ${result.worst}, in '
          '${result.where}: ${result.samples}',
    );
  });

  testWidgets('🚨a band too wide for the room beside the ground goes there '
      'in two halves, and the region drawn from them is the region as it '
      'paints (card a-drag-holds-more-than-the-dock-once-on-master, 11-25 — '
      '↩️it went under the ground\'s part, as wide)', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    // A band over the first tick, the region's whole width, and a column
    // over the second, wider than half the region and half its height:
    // the band's halves fit under the column, beside the ground.
    Widget region(Key key) => StillRaster(
      key: key,
      debugLabel: 'test',
      child: Stack(
        children: [
          const Positioned.fill(
            child: RepaintBoundary(child: ColoredBox(color: _ground)),
          ),
          Positioned(
            left: 0,
            top: 0,
            width: 200,
            height: 40,
            child: TickLayer(child: CustomPaint(painter: _Mark(at))),
          ),
          const Positioned(
            left: 0,
            top: 0,
            width: _width,
            height: 20,
            child: RepaintBoundary(
              child: ColoredBox(color: Color(0x8043A047)),
            ),
          ),
          Positioned(
            left: 0,
            top: 100,
            width: 200,
            height: 40,
            child: TickLayer(child: CustomPaint(painter: _Mark(at))),
          ),
          const Positioned(
            left: 110,
            top: 100,
            width: 130,
            height: 100,
            child: RepaintBoundary(
              child: ColoredBox(color: Color(0x80E53935)),
            ),
          ),
        ],
      ),
    );
    await _pump(tester, region(const ValueKey('image')));
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(_region(tester).debugLiveTicks, hasLength(2), reason: '⛔premise');
    expect(
      _region(tester).rasterBytes,
      lessThanOrEqualTo(_onceBytes(tester, beside: 130)),
      reason: 'the band in halves beside the ground, under the column',
    );
    at.value = 150;
    await tester.pump();
    final fromStrata = await captureBytes(tester);

    StillRaster.debugCachePaysOverride = false;
    await _pump(tester, region(const ValueKey('painted')));
    await tester.pumpAndSettle();
    final painted = await captureBytes(tester);
    final result = compareRasters(
      fromStrata,
      painted,
      width: (parityCaptureWidth * tester.view.devicePixelRatio).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(
      result.over,
      lessThanOrEqualTo(parityTieBudget),
      reason: '${result.over} beyond the floor, worst ${result.worst}, in '
          '${result.where}: ${result.samples}',
    );
  });

  testWidgets('🚨the strata drawn with the tick live are the region as it '
      'paints — a covered tick, at a ratio off the grid', (tester) async {
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetDevicePixelRatio);
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await _pump(
      tester,
      _regionWith(at, after: _coverOverTheTick, key: const ValueKey('image')),
      left: _left + 1 / 3,
    );
    await _moveUntilStill(tester, at);
    expect(_region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    expect(_region(tester).debugGridShift, isNot(Offset.zero));
    at.value = 90;
    await tester.pump();
    final fromStrata = await captureBytes(tester);

    StillRaster.debugCachePaysOverride = false;
    await _pump(
      tester,
      _regionWith(at, after: _coverOverTheTick, key: const ValueKey('painted')),
      left: _left + 1 / 3,
    );
    await tester.pumpAndSettle();
    final painted = await captureBytes(tester);
    final result = compareRasters(
      fromStrata,
      painted,
      width: (parityCaptureWidth * 1.5).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(
      result.over,
      lessThanOrEqualTo(parityTieBudget),
      reason: '${result.over} beyond the floor, worst ${result.worst}, in '
          '${result.where}: ${result.samples}',
    );
  });

  testWidgets('a region moved onto a new spot every frame is taken no more '
      'than it was — a move is a change, ticks or none', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    for (var step = 0; step < 12; step += 1) {
      await _pump(tester, _regionWith(at), left: _left + step * 0.25);
    }

    expect(_region(tester).debugCaptureCount, 0);
  });

  testWidgets('🚨an outer tick moving on its own is drawn live WHOLE, the '
      'tick moving inside it with it — not taken into the strata it leaves '
      'on its next move', (tester) async {
    final at = ValueNotifier<double>(0);
    final outer = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    addTearDown(outer.dispose);
    // The outer tick paints a mark of its own beside the inner one.
    Widget inside(Widget tick) => SizedBox(
      width: 200,
      height: 40,
      child: TickLayer(
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _Mark(outer))),
            Positioned(left: 0, top: 20, width: 140, height: 20, child: tick),
          ],
        ),
      ),
    );
    Future<void> step() async {
      at.value = (at.value + 1) % 130;
      outer.value = (outer.value + 1) % 190;
      await tester.pump();
    }

    await _pump(tester, _regionWith(at, wrap: inside));
    final region = _region(tester);
    for (var i = 0; i < StillRaster.maxStillFrames * 4; i += 1) {
      if (region.debugDrawnFromImage) {
        break;
      }
      await step();
    }
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: still');
    expect(region.debugLiveTicks, [const Size(200, 40)]);
    final taken = region.debugCaptureCount;
    for (var i = 0; i < 12; i += 1) {
      await step();
    }
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugCaptureCount, taken, reason: 'not taken again');
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, Offset(_left + outer.value + 5, _top + 5)),
      _mark,
    );
    expect(
      capturePixelAt(tester, bytes, Offset(_left + at.value + 5, _top + 25)),
      _mark,
    );
  });

  testWidgets('🚨a tick inside a still tick, still when the strata were taken, '
      'is the one drawn live once it moves — the tick around it drew nothing '
      'new of its own', (tester) async {
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    Widget inside(Widget tick) => SizedBox(
      width: 200,
      height: 40,
      child: TickLayer(
        child: Stack(
          children: [
            const Positioned(
              left: 150,
              top: 20,
              width: 40,
              height: 20,
              child: ColoredBox(color: _cover),
            ),
            Positioned(left: 0, top: 0, width: 140, height: 20, child: tick),
          ],
        ),
      ),
    );
    await _pump(tester, _regionWith(at, wrap: inside));
    final region = _region(tester);
    for (var i = 0; i < StillRaster.maxStillFrames * 2; i += 1) {
      if (region.debugDrawnFromImage) {
        break;
      }
      await _frame(tester);
    }
    expect(region.debugLiveTicks, isEmpty, reason: '⛔premise: all taken');

    at.value = 60;
    await tester.pump();
    await _moveUntilStill(tester, at);
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugLiveTicks, [const Size(140, 20)]);
  });

  group('the wait before an image follows how long the region stands '
      'still', () {
    /// [_regionWith]'s region with a ground that changes on [ground] — a
    /// change of the region's own, as a page turn is.
    Widget regionOf(ValueNotifier<Color> ground, ValueNotifier<double> at) =>
        StillRaster(
          debugLabel: 'test',
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<Color>(
                    valueListenable: ground,
                    builder: (context, color, _) => ColoredBox(color: color),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                width: 200,
                height: 40,
                child: TickLayer(child: CustomPaint(painter: _Mark(at))),
              ),
            ],
          ),
        );

    /// The frames until the region is drawn from its image — null when it
    /// is not within [limit].
    Future<int?> framesUntilDrawn(WidgetTester tester, int limit) async {
      for (var frame = 1; frame <= limit; frame += 1) {
        await _frame(tester);
        if (_region(tester).debugDrawnFromImage) {
          return frame;
        }
      }
      return null;
    }

    /// Frames enough for the image on screen to pay for itself: the next
    /// change finds the region at the shortest wait.
    Future<void> letItPay(WidgetTester tester) async {
      for (var frame = 0; frame < StillRaster.framesToPay; frame += 1) {
        await _frame(tester);
      }
    }

    var shade = 0;
    Future<void> change(WidgetTester tester, ValueNotifier<Color> ground) {
      shade += 1;
      ground.value = Color(0xFF000000 | shade);
      return tester.pump();
    }

    /// A clock runs from here to the test's end, as while a cut plays.
    void aClockRuns() {
      final clock = Object();
      clockStarted(clock);
      addTearDown(() => clockStopped(clock));
    }

    /// The frame to come is asked for to look in, by no clock.
    void somethingLooks() =>
        binding.askingOnlyToLook(() => binding.scheduleFrameCallback((_) {}));

    /// Images thrown away the frame after they are first drawn, until the
    /// region waits the most it waits.
    Future<void> backOff(
      WidgetTester tester,
      ValueNotifier<Color> ground,
    ) async {
      for (var round = 0; round < 6; round += 1) {
        expect(
          await framesUntilDrawn(tester, StillRaster.maxStillFrames * 2),
          isNotNull,
          reason: '⛔premise: taken',
        );
        await change(tester, ground);
      }
    }

    testWidgets('🚨an image that lived long enough to pay brings the wait '
        'back to the shortest, however long it was', (tester) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      await backOff(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames - 8),
        isNull,
        reason: '⛔premise: it waits the most',
      );
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
      );
      await letItPay(tester);

      await change(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.stillFrames + 2),
        isNotNull,
        reason: 'it paid: the shortest wait again',
      );
    });

    testWidgets('🚨a region that changes sooner than it waits is taken again '
        'once it stood still long enough for an image to have paid', (
      tester,
    ) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      await backOff(tester, ground);

      // A page every 20 frames — less than the most it waits.
      expect(
        await framesUntilDrawn(tester, 19),
        isNull,
        reason: '⛔premise: it waits the most',
      );
      await change(tester, ground);
      expect(await framesUntilDrawn(tester, 19), isNotNull);
    });

    testWidgets('🚨a tick that moved with the rest of the region is taken '
        'into the strata with it — not drawn live', (tester) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken',
      );

      // A page turn: the region and its tick change in the same frame.
      ground.value = _cover;
      at.value = 60;
      await tester.pump();
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
      );
      expect(_region(tester).debugLiveTicks, isEmpty);
      expect(
        capturePixelAt(
          tester,
          await captureBytes(tester),
          const Offset(_left + 65, _top + 5),
        ),
        _mark,
        reason: 'drawn from the stratum where it stood',
      );
    });

    testWidgets('🚨a tick that moved alone the frame before the region '
        'changed is still moving — the first film frame after a page turn '
        'is drawn from the strata like every other', (tester) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      Future<void> film() {
        at.value = (at.value + 7) % 180;
        return tester.pump();
      }

      await film();
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken',
      );
      final region = _region(tester);
      expect(region.debugLiveTicks, hasLength(1), reason: '⛔premise: live');

      // A film frame, and a page turn on the frame after it.
      await film();
      await change(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken again',
      );
      expect(region.debugLiveTicks, hasLength(1), reason: 'still moving');
      final taken = region.debugCaptureCount;

      await film();
      expect(region.debugDrawnFromImage, isTrue);
      expect(region.debugCaptureCount, taken, reason: 'not retaken');
    });

    testWidgets('with no clock looking, a changed region waits the shortest '
        'wait before its image — an edit may change it again', (tester) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken',
      );
      await letItPay(tester);

      await change(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        StillRaster.stillFrames + 1,
      );
    });

    testWidgets('🚨while a clock runs, a region is taken in the frame it '
        'changed in — the film frame right after a page turn is drawn from '
        'its image, at any refresh rate', (tester) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken',
      );
      await letItPay(tester);

      somethingLooks();
      await change(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        StillRaster.stillFrames + 1,
        reason: 'a steadied line looks too, and is no clock',
      );
      await letItPay(tester);

      aClockRuns();
      await change(tester, ground);
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        1,
        reason: 'taken in the frame of the turn',
      );
    });

    testWidgets('🚨while a clock runs, a region changed on every frame is '
        'taken once, then waits what its thrown-away image taught it', (
      tester,
    ) async {
      final at = ValueNotifier<double>(0);
      final ground = ValueNotifier<Color>(_ground);
      addTearDown(at.dispose);
      addTearDown(ground.dispose);
      await _pump(tester, regionOf(ground, at));
      expect(
        await framesUntilDrawn(tester, StillRaster.maxStillFrames),
        isNotNull,
        reason: '⛔premise: taken',
      );
      await letItPay(tester);
      final region = _region(tester);
      final taken = region.debugCaptureCount;

      aClockRuns();
      for (var frame = 0; frame < 20; frame += 1) {
        await change(tester, ground);
      }
      expect(region.debugCaptureCount, taken + 1);
    });
  });
}

class _LeftHalf extends CustomClipper<Rect> {
  const _LeftHalf();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width / 2, size.height);

  @override
  bool shouldReclip(_LeftHalf oldClipper) => false;
}
