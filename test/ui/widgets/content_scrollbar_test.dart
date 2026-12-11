import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/panels/panel_scrollbar.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';

/// H35 (유저 2026-09-11): 「내용물에 공통적으로 스크롤바 넣자. 항상 보이도록.
/// 법 하나로 최대한 통일하면서」 — the shared lane the two tool panels use.
void main() {
  Widget host({required int rows, ScrollController? controller}) =>
      MaterialApp(
        // The app's own behaviour, so the overlay bar it hands every
        // scrollable is really in play underneath.
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              height: 300,
              child: ContentScrollbar(
                controller: controller,
                builder: (context, controller) => ListView(
                  controller: controller,
                  children: [
                    for (var i = 0; i < rows; i += 1)
                      SizedBox(height: 40, child: Text('row $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Rect laneOf(WidgetTester tester) =>
      tester.getRect(find.byType(AppControllerScrollbar));

  testWidgets('🚨the lane is there when nothing overflows, and nothing is '
      'drawn under it', (tester) async {
    await tester.pumpWidget(host(rows: 2));
    await tester.pumpAndSettle();

    final lane = laneOf(tester);
    expect(lane.width, AppScrollbarLane.thin, reason: 'CLAUDE.md: 얇은 8px');
    expect(lane.height, 300, reason: 'the whole height of the content');
    expect(
      tester.getRect(find.byType(ListView)).right,
      lane.left,
      reason: 'a reserved lane beside the content, not a bar laid over it',
    );
  });

  // 🗣️F-692 (유저 2026-12-10): 「패널 지금 스크롤바 항상 보이게 했는데,
  // 역시 필요해지면 보이도록. 세로스크롤바같은거. 공간은 지금처럼 항상
  // 차지」.
  group('F-692 — the thumb comes when the content overflows, the lane '
      'stays either way', () {
    Finder thumb() => find.descendant(
      of: find.byType(ContentScrollbar),
      matching: find.byType(AppScrollbarThumbFace),
    );

    testWidgets('content that fits: the lane, and no thumb in it', (
      tester,
    ) async {
      await tester.pumpWidget(host(rows: 2));
      await tester.pumpAndSettle();
      expect(laneOf(tester).width, AppScrollbarLane.thin);
      expect(thumb(), findsNothing);

      await tester.pumpWidget(host(rows: 40));
      await tester.pumpAndSettle();
      expect(laneOf(tester).width, AppScrollbarLane.thin);
      expect(thumb(), findsOneWidget);
    });

    // ⚠️What the panels do: their lists change inside the builder, and
    // nothing above them is built again.
    testWidgets('content that grows past the view inside it, with nothing '
        'around it built again, brings the thumb — and takes it back', (
      tester,
    ) async {
      var rows = 2;
      late StateSetter grow;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 200,
              height: 300,
              child: ContentScrollbar(
                builder: (context, controller) => StatefulBuilder(
                  builder: (context, setState) {
                    grow = setState;
                    return ListView(
                      controller: controller,
                      children: [
                        for (var i = 0; i < rows; i += 1)
                          const SizedBox(height: 40),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(thumb(), findsNothing);

      grow(() => rows = 40);
      await tester.pumpAndSettle();
      expect(thumb(), findsOneWidget, reason: 'it overflows now');

      grow(() => rows = 2);
      await tester.pumpAndSettle();
      expect(thumb(), findsNothing, reason: 'it fits again');
    });
  });

  // F-440 (user): 「뒷 배경에 깔리는 패널만 두꺼운 스크롤바 사용」 — the
  // floor's scope reaches the reserved lane as it does the overlay one.
  testWidgets('under a scope, the scope\'s lane', (tester) async {
    await tester.pumpWidget(
      AppScrollbarLaneScope(
        lane: AppScrollbarLane.thick,
        child: host(rows: 2),
      ),
    );
    await tester.pumpAndSettle();

    final lane = laneOf(tester);
    expect(lane.width, AppScrollbarLane.thick);
    expect(tester.getRect(find.byType(ListView)).right, lane.left);
  });

  testWidgets('dragging the lane scrolls the content it belongs to', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(rows: 40, controller: controller));
    await tester.pumpAndSettle();

    final lane = laneOf(tester);
    await tester.dragFrom(
      lane.topCenter + const Offset(0, 10),
      const Offset(0, 120),
    );
    await tester.pumpAndSettle();

    expect(controller.offset, greaterThan(0));
  });

  testWidgets('⛔on a desktop the overlay bar stays off underneath — one bar, '
      'not two', (tester) async {
    await tester.pumpWidget(host(rows: 40));
    await tester.pumpAndSettle();

    expect(find.byType(PanelScrollbar), findsNothing);
    expect(find.byType(AppControllerScrollbar), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
