import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/widgets/raster_grid_fit.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/look_test_binding.dart';

/// 🚨WHICH OF TWO IS DRAWN FIRST SHOWS WHEREVER THEY SHARE A PIXEL — and two
/// boxes edge to edge at a fraction of a device pixel share the pixel the
/// edge is in. A still region lays a picture under every live tick, and
/// every picture over one, that it shares no pixel with
/// (`_Strata._lay`): told by where the boxes land as they are laid out,
/// edge to edge was no touch, and the region's image showed that pixel in
/// another order than the region drawn live.
///
/// 🗣️Card dock-pixels-differ-between-runs-at-one-scroll-position-on-the-
/// surface, again (2026-11-30, 검증 t12–t16 at 0.9): the timeline's layer bar
/// beside the frame grid's screen — the thumb's edge in the screen's first
/// column of pixels, 45/56/57 at rest before a scroll and 54/62/65 ever
/// after. Q2 (유저 2026-11-07): 「원인을 재서 그림 가장자리를 라이브와
/// 맞춘다」.
void main() {
  LookTestBinding.ensureInitialized();

  setUpAll(StaticRaster.ensureFrameClock);

  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  const ground = Color(0xFF0000FF);
  const red = Color(0xFFFF0000);
  const yellow = Color(0xFFFFFF00);

  RenderStillRaster region(WidgetTester tester) =>
      tester.renderObject<RenderStillRaster>(find.byType(StillRaster));

  Widget aRegion(List<Widget> over) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 200,
        height: 100,
        child: StillRaster(
          debugLabel: 'test',
          child: Stack(
            fit: StackFit.expand,
            children: [
              const RepaintBoundary(child: ColoredBox(color: ground)),
              ...over,
            ],
          ),
        ),
      ),
    ),
  );

  Widget aPicture(Color color, {required double from, required double to}) =>
      Positioned(
        left: from,
        width: to - from,
        top: 0,
        bottom: 0,
        child: RepaintBoundary(child: ColoredBox(color: color)),
      );

  Widget aTick({required double from}) => Positioned(
    left: from,
    top: 0,
    right: 0,
    bottom: 0,
    child: const _Ticked(),
  );

  /// The region's scene on the view's pixels, the row through its middle.
  Future<List<List<int>>> shown(WidgetTester tester, double ratio) async {
    final still = region(tester);
    final image = (await tester.runAsync(
      () => (still.debugLayer! as OffsetLayer).toImage(
        Offset.zero & still.size,
        pixelRatio: ratio,
      ),
    ))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final row = image.height ~/ 2 * image.width;
    final pixels = [
      for (var x = 0; x < image.width; x += 1)
        [for (var i = 0; i < 3; i += 1) bytes.getUint8((row + x) * 4 + i)],
    ];
    image.dispose();
    return pixels;
  }

  Future<void> standStill(WidgetTester tester) async {
    for (var i = 0; i < StillRaster.maxStillFrames * 4; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump();
    }
  }

  /// The region drawn live, then from its image: every pixel of its middle
  /// row the same, to a step of rounding — and the pixel the [edge] is in
  /// one neither thing alone has, or the row says nothing of an order.
  Future<void> theSameLiveAndStill(
    WidgetTester tester,
    double ratio,
    double edge,
  ) async {
    expect(region(tester).debugDrawnFromImage, isFalse, reason: '⛔premise');
    final live = await shown(tester, ratio);
    await standStill(tester);
    expect(region(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
    final still = await shown(tester, ratio);

    final shared = live[(edge * ratio).floor()];
    expect(
      [
        for (final pure in const [ground, red, yellow, Color(0xFF00FF00)])
          [
            (pure.r * 255).round(),
            (pure.g * 255).round(),
            (pure.b * 255).round(),
          ],
      ],
      isNot(contains(shared)),
      reason: '⛔premise: the edge stands inside a pixel, which two share',
    );
    for (var x = 0; x < live.length; x += 1) {
      for (var i = 0; i < 3; i += 1) {
        expect(
          still[x][i],
          closeTo(live[x][i], 2),
          reason: 'pixel $x: live ${live[x]}, from the image ${still[x]}',
        );
      }
    }
  }

  // A fraction of a pixel by the ratio, and by where the box is laid.
  for (final (ratio, edge) in const [(0.9, 57.0), (1.0, 57.3)]) {
    testWidgets('a picture painted after a live tick, edge to edge with it '
        'inside a pixel, is over it there — at $ratio, the edge at $edge', (
      tester,
    ) async {
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        aRegion([
          aTick(from: edge),
          aPicture(red, from: edge - 16, to: edge),
        ]),
      );
      await theSameLiveAndStill(tester, ratio, edge);
    });

    testWidgets('a picture painted after one that stands over a live tick, '
        'edge to edge with that one inside a pixel, is over it there — at '
        '$ratio, the edge at $edge', (tester) async {
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        aRegion([
          aTick(from: edge + 10),
          aPicture(red, from: edge, to: edge + 30),
          aPicture(yellow, from: edge - 16, to: edge),
        ]),
      );
      await theSameLiveAndStill(tester, ratio, edge);
    });
  }

  testWidgets('and only there: the rest of a picture that shares a pixel '
      'with one over a live tick goes on down under the tick, and the '
      'region\'s image holds it once', (tester) async {
    const ratio = 0.9;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
    // A narrow picture wholly inside the tick's box, so it stays over the
    // tick whole — and after it one from the region's left edge, half of
    // it outside the tick's box, edge to edge with the narrow one inside a
    // pixel (137 × 0.9 is 123.3).
    await tester.pumpWidget(
      aRegion([
        aTick(from: 100),
        aPicture(red, from: 137, to: 160),
        aPicture(yellow, from: 0, to: 137),
      ]),
    );
    await standStill(tester);
    final still = region(tester);
    expect(still.debugDrawnFromImage, isTrue, reason: '⛔premise');

    final box = (200 * ratio).ceil() * (100 * ratio).ceil() * 4;
    expect(
      still.rasterBytes,
      lessThan(box * 1.4),
      reason:
          'under the tick the ground and the wide picture up to the tick\'s '
          'box, over it the rest of that one and the narrow one — kept whole '
          'with the narrow one, the wide one is over the tick from the '
          'region\'s edge '
          '(${(still.rasterBytes / box).toStringAsFixed(2)} of the region)',
    );
  });

  // A reach is told in whole pixels put in the region's units
  // (`_Strata._reach`), and asked for its pixels again where the image is
  // laid out (`_partsOf`): a pixel more there is a pixel of the image no
  // picture reaches, and a part that lies over its neighbour.
  test('whole pixels put in a surface\'s units are those pixels again, at a '
      'ratio the way there and back lands a hair off them at', () {
    var aHairOff = 0;
    for (final scale in const [0.9, 1.0, 1.1, 1.25, 1.35, 1.5]) {
      for (final phase in const [0.0, 0.3]) {
        final fit = RasterGridFit(
          shift: Offset(phase / scale, phase / scale),
          scale: scale,
        );
        for (var k = 0.0; k < 2000; k += 1) {
          final pixels = Rect.fromLTRB(k, k, k + 3, k + 2);
          final there = fit.logicalOf(pixels);
          if ((there.left + fit.shift.dx) * scale != k) {
            aHairOff += 1;
          }
          expect(
            fit.devicePixelsOf(there),
            pixels,
            reason: 'at $scale, $phase of a pixel in: $pixels',
          );
        }
      }
    }
    expect(aHairOff, greaterThan(0), reason: '⛔premise');
  });
}

class _Ticked extends LeafRenderObjectWidget {
  const _Ticked();

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTicked();
}

class _RenderTicked extends RenderBox {
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    context.addLayer(
      TickSceneLayer(alwaysLive: true)
        ..offset = offset
        ..size = size
        ..append(_Green(Offset.zero & size)),
    );
  }
}

class _Green extends TextureLayer {
  _Green(Rect rect) : super(rect: rect, textureId: 7);

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    super.addToScene(builder);
    // A texture's pixels are the engine's: a test's scene shows none.
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(rect, Paint()..color = const Color(0xFF00FF00));
    final green = recorder.endRecording();
    builder.addPicture(Offset.zero, green);
    green.dispose();
  }
}
