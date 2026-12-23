import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart'
    show debugOpenEngineScreen;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/layout/device_grid_scroll_controller.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/a_shown_surface.dart';
import '../../helpers/layers_added_again.dart';
import '../../helpers/panel_finders.dart' show visibleCanvasPoint;
import '../../helpers/raster_parity.dart';
import '../../helpers/settle_async.dart';

/// 🚨WHAT DID NOT CHANGE IS NOT HANDED TO THE ENGINE AGAIN (card
/// a-stroke-trails-three-times-tvpaints, 유저 2026-12-22: 「부하중이던
/// 조용하던 tvp나 클튜보다 지연 적어야해」).
///
/// 🔬A stroke on an empty canvas, the main PC under twelve suites of tests:
/// 45% of what the UI thread did was handing the scene over, three quarters
/// of that docks nothing had changed in — because of a layer in them that
/// asked to be added to every scene, and of ticks a region had once drawn
/// live, which stood as changed for as long as it drew them.
void main() {
  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    StaticRaster.debugCapturePaysOverride = false;
  });
  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  testWidgets('🚨a region a tick moved in is not added again once the tick '
      'stands, and is in the very frame it moves', (tester) async {
    StaticRaster.ensureFrameClock();
    final at = ValueNotifier<double>(0);
    addTearDown(at.dispose);
    await pumpSurface(
      tester,
      StillRaster(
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
              // Under a layer of its own, as every tick of a dock is.
              child: ClipRect(
                child: TickLayer(child: CustomPaint(painter: _Mark(at))),
              ),
            ),
          ],
        ),
      ),
      left: 20,
      width: 240,
      height: 200,
    );
    final region = tester.renderObject<RenderStillRaster>(
      find.byType(StillRaster),
    );
    for (var i = 0; i < StillRaster.maxStillFrames; i += 1) {
      at.value = (at.value + 1) % 100;
      await tester.pump();
    }
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: strata');

    expect(layersAddedAgain(tester), isEmpty, reason: 'the tick stands');

    at.value = 150;
    await tester.pump();
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise: strata');
    expect(layersAddedAgain(tester), isEmpty, reason: 'and stands again');
    expect(
      capturePixelAt(tester, await captureBytes(tester), const Offset(175, 25)),
      _mark,
      reason: 'the tick is where it moved to, in the frame it moved in',
    );
  });

  testWidgets('🚨what follows a scroll, and what stands still in it, is '
      'added again in the frame it scrolls in and in no other', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            SizedBox(
              height: 20,
              child: ScrollFollower(
                controller: controller,
                axisDirection: AxisDirection.right,
                child: const SizedBox(width: 2000, height: 20),
              ),
            ),
            SizedBox(
              height: 100,
              child: SingleChildScrollView(
                controller: controller,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 4000,
                  child: ScrollStill(
                    controller: controller,
                    axisDirection: AxisDirection.right,
                    child: const SizedBox(width: 40, height: 20),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(layersAddedAgain(tester), isEmpty);

    controller.jumpTo(300);
    await tester.pump();
    expect(layersAddedAgain(tester), isEmpty, reason: 'it stands again');

    // Scrolled, and no frame drawn yet: what the next one adds again.
    controller.jumpTo(340);
    expect(
      layersAddedAgain(tester).whereType<OffsetLayer>(),
      isNotEmpty,
      reason: 'the scroll moved them',
    );
  });

  group('the app', () {
    setUpAll(openAppGpuEngine);
    final opener = debugOpenEngineScreen;
    setUp(
      () => debugOpenEngineScreen = (_, width, height) async =>
          ScreenTexture.debugOnSurface(shownSurfaceOf(width, height)),
    );
    tearDown(() => debugOpenEngineScreen = opener);

    testWidgets('🚨standing still after a stroke, adds nothing again', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const MaterialApp(home: HomePage()));
      await tester.pumpAndSettle();
      // The screens open on the engine, in real time.
      await lendBothClocks(
        tester,
        rounds: 3,
        beat: const Duration(milliseconds: 300),
        step: const Duration(milliseconds: 16),
      );
      await tester.pumpAndSettle();
      final pen = await tester.startGesture(
        visibleCanvasPoint(tester),
        kind: PointerDeviceKind.stylus,
      );
      for (var step = 0; step < 6; step += 1) {
        await pen.moveBy(const Offset(6, 2));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await pen.up();
      await tester.pumpAndSettle();
      // Every dock drawn from its image: one is taken a frame.
      for (var i = 0; i < 40; i += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
      expect(
        StillRaster.census.where((region) => region.debugDrawnFromImage),
        isNotEmpty,
        reason: '⛔premise: some dock is drawn from its image',
      );
      expect(
        tester.layers.whereType<TextureLayer>(),
        isNotEmpty,
        reason: '⛔premise: a screen is up',
      );

      expect(layersAddedAgain(tester), isEmpty);
    });
  });
}

const _ground = Color(0xFF1E88E5);
const _mark = Color(0xFFE53935);

/// A 10×10 mark at [at] along its box.
class _Mark extends CustomPainter {
  _Mark(this.at) : super(repaint: at);

  final ValueNotifier<double> at;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(at.value, 0, 10, 10),
    Paint()..color = _mark,
  );

  @override
  bool shouldRepaint(_Mark oldDelegate) => oldDelegate.at != at;
}
