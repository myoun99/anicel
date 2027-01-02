import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again
/// (2026-11-24): a scrollbar's thumb lays what lights it on the bar's own
/// sheet, so a pointer going onto it leaves the region around it drawn from
/// its image.
///
/// ⚠️Every region of the workspace lays a sheet of its own over what stands
/// in it, so the sweep over every control (`f825643054`) holds for a bar
/// that brings none: a bar alone in a region says it.
void main() {
  setUp(() => StillRaster.debugCachePaysOverride = true);
  tearDown(() => StillRaster.debugCachePaysOverride = null);

  testWidgets('a pointer on the thumb leaves the region it stands in drawn '
      'from its image, where nothing else lays a sheet', (tester) async {
    Future<void> frames(int count) async {
      for (var i = 0; i < count; i += 1) {
        tester.binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    const away = Offset(600, 500);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: away);
    addTearDown(mouse.removePointer);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Align(
          alignment: Alignment.topLeft,
          child: StillRaster(
            debugLabel: 'bare',
            child: SizedBox(
              width: 200,
              height: 200,
              child: AppScrollbar(
                axis: Axis.vertical,
                offset: 0,
                viewportExtent: 100,
                contentExtent: 200,
                onOffsetChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await frames(60);
    final face = find.byType(AppScrollbarThumbFace);
    final thumb = tester.renderObject<RenderAppScrollbarThumb>(face);
    final region = tester.renderObject<RenderStillRaster>(
      find.byWidgetPredicate(
        (widget) => widget is StillRaster && widget.debugLabel == 'bare',
      ),
    );
    expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
    final before = region.debugCaptureCount;

    await mouse.moveTo(tester.getCenter(face));
    await frames(12);
    expect(thumb.shown, isNot(thumb.rest), reason: '⛔premise: lit');
    expect(region.debugDrawnFromImage, isTrue);

    await mouse.moveTo(away);
    await frames(30);
    expect(region.debugCaptureCount, before);
  });
}
