import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/kept_tail_row.dart' show FoldFloor;
import 'package:anicel/src/ui/widgets/tick_layer.dart';

/// 🗣️F-685 (유저 2026-12-10): 「타임라인/콘티패널 의 레이어나 프레임버튼있는
/// 알약쪽, 좌우 길이 좁으면 스크롤바 생기는데 그냥 삭제 … 빈공간 드래그해서
/// 스크롤가능하니까」 — a frame panel's command bar, squeezed, wears no bar on
/// any device, its pills' scroller or its zoom's, and scrolls by a drag on
/// its empty space. ↩️F-502 (10-29) asked a bar of both once cut away.
void main() {
  /// A bar [width] wide (inside the 800 the test window is), as the app
  /// lays it: the transport, pills that give way down to the cut pill, and
  /// the right group down to its fit. The pills' room past the cut pill is
  /// empty space a hand can land on.
  Future<void> pumpBar(WidgetTester tester, double width) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        scrollBehavior: const AppScrollBehavior(),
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

  for (final width in [780.0, 560.0, 260.0]) {
    testWidgets('$width wide, it wears none', (tester) async {
      await pumpBar(tester, width);
      expect(barred(tester), [false, false]);
    }, variant: TargetPlatformVariant.all());
  }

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
