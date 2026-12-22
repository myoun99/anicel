import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

/// Card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again
/// (2026-11-24), on the real workspace: a scrollbar's thumb lays what lights
/// it on the bar's sheet, so a pointer going onto a thumb leaves the region
/// around it drawn from its image, and the thumb is seen lit where it
/// stands.
const _capture = ValueKey<String>('scrollbar-capture');
const _away = Offset(800, 300);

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

  Future<TestGesture> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RepaintBoundary(
        key: _capture,
        child: MaterialApp(theme: buildAppTheme(), home: const HomePage()),
      ),
    );
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _away);
    addTearDown(mouse.removePointer);
    await frames(tester, 60);
    return mouse;
  }

  RenderStillRaster? regionOf(RenderObject box) {
    for (var above = box.parent; above != null; above = above.parent) {
      if (above is RenderStillRaster) {
        return above;
      }
    }
    return null;
  }

  /// Every thumb on screen that stands in a still region, and its region.
  List<(RenderAppScrollbarThumb, RenderStillRaster)> thumbs(
    WidgetTester tester,
  ) => [
    for (final element in find.byType(AppScrollbarThumbFace).evaluate())
      if (element.renderObject case final RenderAppScrollbarThumb thumb
          when thumb.attached && !thumb.size.isEmpty)
        if (regionOf(thumb) case final region?) (thumb, region),
  ];

  Offset centreOf(RenderBox box) =>
      box.localToGlobal(box.size.center(Offset.zero));

  testWidgets('🎯a pointer going onto each scrollbar\'s thumb leaves the '
      'region around it drawn from its image, and takes none again', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);
    final found = thumbs(tester);
    expect(found, isNotEmpty, reason: 'the workspace shows a scrollbar');
    for (final (thumb, region) in found) {
      final label = region.debugLabel;
      await mouse.moveTo(_away);
      await frames(tester, 30);
      final before = region.debugCaptureCount;
      await mouse.moveTo(centreOf(thumb));
      await frames(tester, 12);
      expect(thumb.shown, isNot(thumb.rest), reason: 'premise: $label lit');
      expect(
        region.debugDrawnFromImage,
        isTrue,
        reason: '$label, on the thumb at ${centreOf(thumb)}',
      );
      await mouse.moveTo(_away);
      await frames(tester, 30);
      expect(region.debugCaptureCount, before, reason: label);
    }
  });

  testWidgets('a thumb a pointer is on is seen lit across its face', (
    tester,
  ) async {
    final mouse = await pumpPage(tester);

    Future<Uint8List> shot() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(_capture),
      );
      late ByteData data;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        data = (await image.toByteData())!;
        image.dispose();
      });
      return data.buffer.asUint8List();
    }

    int changedIn(Rect box, Uint8List a, Uint8List b) {
      const width = 1600;
      var changed = 0;
      for (var y = box.top.ceil(); y < box.bottom.floor(); y += 1) {
        for (var x = box.left.ceil(); x < box.right.floor(); x += 1) {
          final i = (y * width + x) * 4;
          if ((a[i] - b[i]).abs() > 2 ||
              (a[i + 1] - b[i + 1]).abs() > 2 ||
              (a[i + 2] - b[i + 2]).abs() > 2) {
            changed += 1;
          }
        }
      }
      return changed;
    }

    final found = thumbs(tester);
    expect(found, isNotEmpty, reason: 'the workspace shows a scrollbar');
    for (final (thumb, _) in found) {
      await mouse.moveTo(_away);
      await frames(tester, 12);
      final rest = await shot();
      await mouse.moveTo(centreOf(thumb));
      await frames(tester, 12);
      final lit = await shot();
      final box = (thumb.localToGlobal(Offset.zero) & thumb.size).deflate(2);
      expect(
        changedIn(box, rest, lit),
        greaterThan(box.width * box.height / 2),
        reason: 'the thumb at $box is seen lit',
      );
    }
  });
}
