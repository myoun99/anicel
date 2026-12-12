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
void main() {
  /// A bar [width] wide (inside the 800 the test window is), as the app
  /// lays it: the transport, pills that give way down to the cut pill, and
  /// the right group down to its fit. The pills' room past the cut pill is
  /// empty space a hand can land on. [lane] is the lane the bar's panel
  /// hands its bars.
  Future<void> pumpBar(
    WidgetTester tester,
    double width, {
    double lane = AppScrollbarLane.thin,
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
              child: const TimelineCommandBar(
                transport: SizedBox(width: 60, height: 28),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FoldFloor(child: SizedBox(width: 80, height: 28)),
                    ColoredBox(
                      color: Color(0x00000000),
                      child: SizedBox(width: 300, height: 28),
                    ),
                  ],
                ),
                cluster: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(width: 200, height: 28),
                    FoldFloor(child: SizedBox(width: 40, height: 28)),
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
