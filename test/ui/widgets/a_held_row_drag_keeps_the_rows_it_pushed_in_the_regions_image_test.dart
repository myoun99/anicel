import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/stand_on_reorder_list.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

/// 🚨A ROW HELD STILL MID-DRAG LEAVES EVERY ROW IT PUSHED DRAWN, in the
/// image the still region around the list takes of it (card
/// a-held-tab-drag-blanks-the-tabs-it-pushed, 2026-12-13: 「브러시 그룹 탭
/// 줄을 끄는 동안 손을 1~1.5초 멈추면 밀려난 탭이 빈칸으로 그려진다 —
/// 놓으면 정상」).
///
/// Flutter's reorderable list pushes a row by a transform INSIDE the
/// repaint boundary its sliver gives the row, so a pushed row paints
/// outside its boundary's box — and a still region reaches a picture by
/// that box ([StillRaster]'s `_lay`). Where two boxes share a device pixel
/// the later picture is cut at the earlier one's box and drawn only within
/// its own pieces: what it painted outside them, the pushed row, is gone
/// from the image. ⚠️Only at a ratio that leaves the rows' edges inside a
/// device pixel — 1.5, the Surface's; at 3.0 nothing touches.
void main() {
  const rowHeight = 23.0;

  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    // Where the still images run, the bakes paint through (Impeller).
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
  });

  Finder rowOf(int index) => find.byKey(ValueKey<String>('grip-$index'));

  /// Pixels of [rect] unlike its most common colour — none where the
  /// image holds no row there.
  Future<int> inkIn(WidgetTester tester, ui.Image image, Rect rect) async {
    final data = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final counts = <int, int>{};
    for (var y = rect.top.ceil(); y < rect.bottom.floor(); y += 1) {
      for (var x = rect.left.ceil(); x < rect.right.floor(); x += 1) {
        final colour = data.getUint32((y * image.width + x) * 4);
        counts[colour] = (counts[colour] ?? 0) + 1;
      }
    }
    final most = counts.values.reduce((a, b) => a > b ? a : b);
    return counts.values.fold<int>(0, (a, b) => a + b) - most;
  }

  testWidgets('🚨the rows a held drag pushed are in the image the region '
      'draws from', (tester) async {
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: shot,
              child: StillRaster(
                debugLabel: 'rows',
                child: LiveSheet(
                  child: SizedBox(
                    width: 120,
                    height: 300,
                    child: StandOnReorderList(
                      listKey: const ValueKey<String>('rows'),
                      itemCount: 8,
                      entryKeyOf: (index) => ValueKey<String>('row-$index'),
                      canMove: (_) => true,
                      onReorderItem: (_, _) {},
                      padding: const EdgeInsets.only(top: 5),
                      itemBuilder: (context, index, row) => row.grip(
                        SizedBox(
                          key: ValueKey<String>('grip-$index'),
                          height: rowHeight,
                          child: Text('row $index'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final laidAt = [for (var i = 0; i < 6; i += 1) tester.getRect(rowOf(i))];
    final drag = await tester.startGesture(
      tester.getCenter(rowOf(2)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump(const Duration(milliseconds: 20));
    for (var step = 0; step < 6; step += 1) {
      await drag.moveBy(const Offset(0, rowHeight / 3));
      await tester.pump(const Duration(milliseconds: 16));
    }
    // The hand held still: frames with nothing changing, as the screen
    // keeps drawing them — the region takes its image and draws from it.
    for (var frame = 0; frame < 30; frame += 1) {
      tester.binding.scheduleFrame();
      await tester.pump(const Duration(milliseconds: 16));
    }

    final region = tester.renderObject<RenderStillRaster>(
      find.byType(StillRaster),
    );
    expect(
      region.debugDrawnFromImage,
      isTrue,
      reason: '⛔premise: the region draws from its image — painted live, '
          'every row is there whatever its box says',
    );
    for (final pushed in [3, 4]) {
      expect(
        tester.getRect(rowOf(pushed)).top,
        moreOrLessEquals(laidAt[pushed - 1].top),
        reason: '⛔premise: row $pushed is pushed up into the row above',
      );
    }

    final boundary =
        shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = (await tester.runAsync(boundary.toImage))!;
    addTearDown(image.dispose);
    final origin = boundary.localToGlobal(Offset.zero);
    for (final pushed in [3, 4]) {
      expect(
        await inkIn(tester, image, tester.getRect(rowOf(pushed)).shift(-origin)),
        greaterThan(0),
        reason: '🚨row $pushed, pushed up a row by the drag, is drawn where '
            'it stands, not left out of the region\'s image',
      );
    }

    await drag.up();
    await tester.pumpAndSettle();
  });
}
