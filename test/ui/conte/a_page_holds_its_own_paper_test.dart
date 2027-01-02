import 'package:anicel/src/ui/canvas/viewport_canvas_transform.dart'
    show rectOnScreen;
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_paper_tabs.dart';
import 'package:anicel/src/ui/widgets/paints_within.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_paper.dart';
import '../../helpers/a_picture_left_behind.dart';

/// 🎯The image of the dock a conte's book stands in holds the dock once,
/// however many pages are on screen, and a pointer on the paper takes it
/// again for nothing it comes to (card a-docks-image-grows-with-every-conte-
/// page-it-shows). 🔬Two pages on screen held it 3.10 times, three 4.13; now
/// 1.21 and 1.14 (2027-01-02).
void main() {
  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  Future<void> frames(WidgetTester tester, int count) async {
    for (var i = 0; i < count; i += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  RenderStillRaster dockOf(WidgetTester tester) =>
      tester.renderObject(find.byKey(const ValueKey<String>('dock')));

  /// The book in a still region of its own, drawn from its image.
  Future<RenderStillRaster> pumpBook(
    WidgetTester tester, {
    double zoom = 1,
    bool brush = false,
  }) async {
    await pumpContePaper(
      tester,
      zoom: zoom,
      brush: brush,
      within: (panel) => StillRaster(
        key: const ValueKey<String>('dock'),
        debugLabel: 'dock',
        child: panel,
      ),
    );
    await frames(tester, 40);
    final dock = dockOf(tester);
    expect(dock.debugDrawnFromImage, isTrue, reason: '⛔premise: at rest');
    return dock;
  }

  for (final (zoom, pages) in const [(1.0, 2), (0.4, 3)]) {
    for (final brush in const [false, true]) {
      testWidgets('$pages pages on screen, the brush ${brush ? 'on' : 'off'}: '
          'the dock\'s image is little more than the dock', (tester) async {
        final dock = await pumpBook(tester, zoom: zoom, brush: brush);
        expect(find.byType(ConteBookPage), findsNWidgets(pages));

        final ratio = tester.view.devicePixelRatio;
        final whole = dock.size.width * dock.size.height * ratio * ratio * 4;
        expect(dock.rasterBytes / whole, inInclusiveRange(1, 1.3));
      });
    }
  }

  testWidgets('a page paints where its pictures stand and where the view has '
      'it by now', (tester) async {
    await pumpContePaper(tester);
    await leaveAPictureOn(tester, find.byType(ConteBookPage));

    final pages = tester.widgetList<ConteBookPage>(find.byType(ConteBookPage));
    expect(pages, hasLength(2));
    for (final page in pages) {
      final (:live, :shown) = page.views;
      expect(live, isNot(shown), reason: '⛔premise: a picture left behind');
      final box = tester
          .widget<PaintsWithin>(
            find
                .ancestor(
                  of: find.byWidget(page),
                  matching: find.byType(PaintsWithin),
                )
                .first,
          )
          .box;
      final metrics = page.page.metrics;
      final paper = Offset.zero & Size(metrics.pageWidth, metrics.pageHeight);
      for (final view in [live, shown]) {
        expect(box.expandToInclude(rectOnScreen(view, paper)), box);
      }
    }
  });

  // 🗣️유저 2026-12-29: 「호버하면 불투명하게. 이런거 층 제대로 나눠야
  // 가벼우니까」.
  testWidgets('🎯a pointer over a handle shows it opaque and takes no image '
      'of the dock again', (tester) async {
    final dock = await pumpBook(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(890, 990));
    await frames(tester, 3);

    Future<Color> shownAt(Offset at) async {
      final ratio = tester.view.devicePixelRatio;
      final view = tester.binding.renderViews.first;
      final image = (await tester.runAsync(
        () => (view.debugLayer! as OffsetLayer).toImage(
          (at * ratio) & const Size(1, 1),
        ),
      ))!;
      final bytes = (await tester.runAsync(image.toByteData))!;
      image.dispose();
      return Color.fromARGB(
        255,
        bytes.getUint8(0),
        bytes.getUint8(1),
        bytes.getUint8(2),
      );
    }

    final tabs = tester.widget<ContePaperTabs>(find.byType(ContePaperTabs));
    final layer = tester.getTopLeft(find.byType(ContePaperTabs));
    expect(tabs.tabs.length, greaterThan(1), reason: '⛔premise: handles');
    for (final shown in tabs.tabs) {
      final handle = shown.at.shift(layer);
      // Off its bars.
      final plate = handle.center.translate(0, handle.height / 4);
      final rest = await shownAt(plate);
      final taken = dock.debugCaptureCount;

      await mouse.moveTo(handle.center);
      await frames(tester, 3);
      expect(await shownAt(plate), const Color(0xFFC3CBD1));
      expect(dock.debugDrawnFromImage, isTrue);

      await mouse.moveTo(const Offset(890, 990));
      await frames(tester, 3);
      expect(await shownAt(plate), rest);
      expect(dock.debugCaptureCount, taken);
    }
  });
}
