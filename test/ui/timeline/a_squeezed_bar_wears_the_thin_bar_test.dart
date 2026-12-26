import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/kept_tail_row.dart' show FoldFloor;
import 'package:anicel/src/ui/widgets/tick_layer.dart';

/// 🗣️the-squeezed-pill-row-wears-the-thin-bar-again (유저 2026-12-13, on an
/// iPhone): 「줄어들면 그냥 전처럼 스크롤바 띄우는데 너무 버튼 겹치니까 얇은
/// 스크롤바 … 공용에 있는거 얇은거 쓰고」, -Q1 「둘다로」 — a frame panel's
/// command bar, squeezed, wears the shared thin bar on every device: the
/// pills' scroller once the pills give way, the zoom's once the right group
/// does — and still scrolls by a drag on its empty space (F-685).
/// ↩️F-685 (12-10) wore none.
/// What [scroller] scrolls: its group's row, laid at its own width.
Finder _contentOf(Finder scroller) =>
    find.descendant(of: scroller, matching: find.byType(Row)).first;

void main() {
  const pillKey = ValueKey<String>('a-pill');
  const zoomKey = ValueKey<String>('the-zoom');

  /// A bar [width] wide (inside the 800 the test window is), as the app
  /// lays it: the transport, pills that give way down to the cut pill, and
  /// the right group down to its fit. The pills' room past the cut pill is
  /// a button a hand can press or pull. [lane] is the lane the bar's panel
  /// hands its bars.
  Future<void> pumpBar(
    WidgetTester tester,
    double width, {
    double lane = AppScrollbarLane.thin,
    VoidCallback? onPill,
    VoidCallback? onZoom,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        scrollBehavior: const AppScrollBehavior(),
        builder: (context, child) =>
            AppScrollbarLaneScope(lane: lane, child: child!),
        home: TickLayer.host(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: TimelineCommandBar(
                transport: const SizedBox(width: 60, height: 28),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const FoldFloor(child: SizedBox(width: 80, height: 28)),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPill,
                      child: const SizedBox(
                        key: pillKey,
                        width: 300,
                        height: 28,
                      ),
                    ),
                  ],
                ),
                cluster: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onZoom,
                      child: const SizedBox(
                        key: zoomKey,
                        width: 200,
                        height: 28,
                      ),
                    ),
                    const FoldFloor(child: SizedBox(width: 40, height: 28)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  final scrollers = find.descendant(
    of: find.byType(TimelineCommandBar),
    matching: find.byType(SingleChildScrollView),
  );

  /// The bar's scrollers, pills first, and whether each wears a bar.
  List<bool> barred(WidgetTester tester) => [
    for (final scroller in scrollers.evaluate())
      find
          .descendant(
            of: find.byWidget(scroller.widget),
            matching: find.byType(AppControllerScrollbar),
          )
          .evaluate()
          .isNotEmpty,
  ];

  /// How far the pills' scroller has scrolled.
  double pillsScrolled(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(
          of: scrollers.first,
          matching: find.byType(Scrollable),
        ),
      )
      .position
      .pixels;

  /// How thick the bars the bar's scrollers wear are, pills first.
  List<double> thickness(WidgetTester tester) => [
    for (final bar in find
        .descendant(
          of: find.byType(TimelineCommandBar),
          matching: find.byType(AppControllerScrollbar),
        )
        .evaluate())
      (bar.renderObject! as RenderBox).size.height,
  ];

  testWidgets('wide enough, it wears none', (tester) async {
    await pumpBar(tester, 780);
    expect(barred(tester), [false, false]);
  }, variant: TargetPlatformVariant.all());

  testWidgets('the pills cut away, their scroller wears one at once', (
    tester,
  ) async {
    await pumpBar(tester, 560);
    expect(barred(tester), [true, false]);
  }, variant: TargetPlatformVariant.all());

  testWidgets('the right group cut away too, the zoom\'s scroller wears one',
      (tester) async {
    await pumpBar(tester, 260);
    expect(barred(tester), [true, true]);
  }, variant: TargetPlatformVariant.all());

  testWidgets('each in the thin lane, even where its panel hands its bars '
      'the thick one', (tester) async {
    await pumpBar(tester, 260, lane: AppScrollbarLane.thick);
    expect(thickness(tester), [AppScrollbarLane.thin, AppScrollbarLane.thin]);
  });

  // 관제 12-25, off I-228's pictures: the bar lay over the lower 8 px of a
  // pill's 28 and took every press there, the whole row across.
  testWidgets('🚨the bars lie at the row\'s foot, and neither the row nor what '
      'is on it moves up or down for them', (tester) async {
    await pumpBar(tester, 780);
    final roomy = tester.getRect(find.byType(TimelineCommandBar));
    final pill = tester.getRect(find.byKey(pillKey));
    final zoom = tester.getRect(find.byKey(zoomKey));

    await pumpBar(tester, 260);
    final row = tester.getRect(find.byType(TimelineCommandBar));
    expect(row.height, roomy.height);
    final bars = find.descendant(
      of: find.byType(TimelineCommandBar),
      matching: find.byType(AppControllerScrollbar),
    );
    expect(bars, findsNWidgets(2), reason: '⛔premise');
    for (final bar in bars.evaluate()) {
      final rect = tester.getRect(find.byWidget(bar.widget));
      expect(rect.bottom, row.bottom);
      expect(rect.height, AppScrollbarLane.thin);
    }

    // Squeezed no further than its pills' giving way, nothing on it moved
    // up or down for the bar.
    await pumpBar(tester, 560);
    expect(tester.getRect(find.byKey(pillKey)).top, pill.top);
    expect(tester.getRect(find.byKey(pillKey)).bottom, pill.bottom);
    expect(tester.getRect(find.byKey(zoomKey)).top, zoom.top);
    expect(tester.getRect(find.byKey(zoomKey)).bottom, zoom.bottom);
  }, variant: TargetPlatformVariant.all());

  testWidgets('🚨beside a bar\'s thumb the buttons under it take the press, '
      'down to their foot', (tester) async {
    var pills = 0;
    var zooms = 0;
    final thumbs = find.descendant(
      of: find.byType(TimelineCommandBar),
      matching: find.byType(AppScrollbarThumbFace),
    );
    // Each at a width its own button is in view at, beside the thumb.
    for (final (width, thumb, button, said) in [
      (560.0, thumbs.first, find.byKey(pillKey), () => pills),
      (300.0, thumbs.last, find.byKey(zoomKey), () => zooms),
    ]) {
      await pumpBar(
        tester,
        width,
        onPill: () => pills += 1,
        onZoom: () => zooms += 1,
      );
      final lane = tester.getRect(
        find.ancestor(of: thumb, matching: find.byType(AppControllerScrollbar)),
      );
      final foot = tester.getRect(button).bottom - 0.5;
      expect(foot, greaterThan(lane.top), reason: '⛔premise: under the lane');
      final face = tester.getRect(thumb);
      // Beside the thumb, on whichever side of it the button is in view.
      final shown = tester.getRect(button).intersect(lane.inflate(30));
      final beside = shown.right > face.right + 2
          ? (math.max(face.right, shown.left) + shown.right) / 2
          : (shown.left + math.min(face.left, shown.right)) / 2;
      expect(
        beside > face.right || beside < face.left,
        isTrue,
        reason: '⛔premise: beside the thumb',
      );
      await tester.tapAt(Offset(beside, foot));
      await tester.pump(const Duration(milliseconds: 400));
      expect(said(), 1, reason: 'at $width: $face in $lane, $shown');

      // The thumb is the bar's still.
      final before = tester.getRect(thumb).left;
      final way = face.left > lane.left + 1 ? -10.0 : 10.0;
      await tester.dragFrom(face.center, Offset(way, 0));
      await tester.pumpAndSettle();
      expect(tester.getRect(thumb).left, moreOrLessEquals(before + way));
      expect(said(), 1);
    }
  });

  testWidgets('🚨each thumb stands at the end its group shows, and pulled to '
      'the other shows that one', (tester) async {
    await pumpBar(tester, 260);
    final bars = find.descendant(
      of: find.byType(TimelineCommandBar),
      matching: find.byType(AppControllerScrollbar),
    );
    // The pills hide from their end and the right group from its start
    // (F-491), so the one shows its start and the other its end.
    for (final (bar, content, atEnd) in [
      (bars.first, _contentOf(scrollers.first), false),
      (bars.last, _contentOf(scrollers.last), true),
    ]) {
      final thumb = find.descendant(
        of: bar,
        matching: find.byType(AppScrollbarThumbFace),
      );
      final lane = tester.getRect(bar);
      double away(bool end) => end
          ? lane.right - tester.getRect(thumb).right
          : tester.getRect(thumb).left - lane.left;
      double hidden(bool end) => end
          ? tester.getRect(content).right - lane.right
          : lane.left - tester.getRect(content).left;
      expect(hidden(atEnd), moreOrLessEquals(0), reason: '⛔premise');
      expect(hidden(!atEnd), greaterThan(1), reason: '⛔premise');
      expect(away(atEnd), moreOrLessEquals(0));

      await tester.dragFrom(
        tester.getCenter(thumb),
        Offset(atEnd ? -lane.width : lane.width, 0),
      );
      await tester.pumpAndSettle();
      expect(away(!atEnd), moreOrLessEquals(0));
      expect(hidden(!atEnd), moreOrLessEquals(0));
    }
  });

  testWidgets('the pills cut away, a drag on their empty space scrolls them',
      (tester) async {
    await pumpBar(tester, 560);
    expect(pillsScrolled(tester), 0, reason: '⛔premise');
    final pills = tester.getRect(scrollers.first);
    await tester.dragFrom(
      Offset(pills.right - 20, pills.center.dy),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    expect(pillsScrolled(tester), greaterThan(0));
  });
}
