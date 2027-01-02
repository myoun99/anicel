import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../../helpers/look_test_binding.dart';

/// WHAT STANDS APART OVER A LIVE LAYER IS KEPT APART in a still region's
/// image: a scrollbar at a page's side, the band under it and the pill at its
/// head are three small parts. ↩️They were one box of all three, which is
/// the page: 🔬the timesheet's dock at three device pixels held its page
/// three times, 8.0 MB, and holds it once now, 3.9 (2027-01-02).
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

  const size = Size(600, 800);

  Future<void> untilTaken(WidgetTester tester, RenderStillRaster region) async {
    for (var i = 0; i < 90 && !region.debugDrawnFromImage; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
  }

  Future<Uint8List> shown(WidgetTester tester, RenderStillRaster region) async {
    final image = (await tester.runAsync(
      () => (region.debugLayer! as OffsetLayer).toImage(Offset.zero & size),
    ))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    image.dispose();
    return bytes.buffer.asUint8List();
  }

  Widget aPart(Rect at, Color color) => Positioned.fromRect(
    rect: at,
    child: RepaintBoundary(child: ColoredBox(color: color)),
  );

  /// A region of [size] with a layer drawn live over its ground, [parts]
  /// over that: taken, it looks as it did live. What its image holds, in
  /// grounds.
  Future<double> held(WidgetTester tester, List<Widget> parts) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox.fromSize(
            size: size,
            child: StillRaster(
              debugLabel: 'test',
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const RepaintBoundary(
                    child: ColoredBox(color: Color(0xFF204060)),
                  ),
                  LiveSheet.inPlace(
                    child: const ColoredBox(color: Color(0x4000FF00)),
                  ),
                  ...parts,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final region = tester.renderObject<RenderStillRaster>(
      find.byType(StillRaster),
    );
    expect(region.debugDrawnFromImage, isFalse, reason: '⛔premise');
    final live = await shown(tester, region);
    await untilTaken(tester, region);
    final still = await shown(tester, region);

    var apart = 0;
    for (var i = 0; i < live.length; i += 1) {
      if ((live[i] - still[i]).abs() > 2) {
        apart += 1;
      }
    }
    expect(apart, 0, reason: 'bytes that differ of ${live.length}');

    return region.rasterBytes / (size.width * size.height * 4);
  }

  testWidgets('a bar, a band and a pill over a live layer are their own '
      'pixels in the image, and the region looks as it did live', (
    tester,
  ) async {
    expect(
      await held(tester, [
        aPart(
          const Rect.fromLTWH(592, 0, 8, 772),
          const Color(0x80FF0000),
        ),
        aPart(
          const Rect.fromLTWH(0, 772, 600, 28),
          const Color(0x80FFFF00),
        ),
        aPart(
          const Rect.fromLTWH(200, 6, 160, 28),
          const Color(0x800000FF),
        ),
      ]),
      lessThan(1.15),
      reason: 'the ground once, and the parts over the layer',
    );
  });

  testWidgets('⛔two that cross are put back once where they do: the region '
      'looks as it did live, see-through as they are', (tester) async {
    await held(tester, [
      aPart(
        const Rect.fromLTWH(296, 0, 8, 800),
        const Color(0x80FF0000),
      ),
      aPart(
        const Rect.fromLTWH(0, 396, 600, 8),
        const Color(0x80FFFF00),
      ),
    ]);
  });

  testWidgets('a sheet\'s dock holds its page once: what stands around the '
      'page is a layer of its own size, and what shows nothing leaves no '
      'picture', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final dock = StillRaster.census.firstWhere(
      (region) => region.attached && region.debugLabel == 'dock:rail-R2',
    );
    expect(
      find.byKey(const ValueKey<String>('timesheet-form-paint')),
      findsOneWidget,
      reason: '⛔premise: the timesheet stands in it',
    );
    await untilTaken(tester, dock);
    final ratio = tester.view.devicePixelRatio;
    final page = dock.size.width * dock.size.height * ratio * ratio * 4;
    expect(dock.rasterBytes / page, lessThan(1.5));
  });
}
