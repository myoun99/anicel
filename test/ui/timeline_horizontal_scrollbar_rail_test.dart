import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/timeline/timeline_horizontal_scrollbar_rail.dart';

void main() {
  const scrollbarKey = ValueKey<String>('timeline-horizontal-scrollbar');
  const railKey = ValueKey<String>('timeline-bottom-scrollbar-rail');
  const trackKey = ValueKey<String>('timeline-horizontal-scrollbar-track');
  const thumbKey = ValueKey<String>('timeline-horizontal-scrollbar-thumb');

  Future<void> pumpRail(
    WidgetTester tester, {
    required ScrollController controller,
    double viewportWidth = 240,
    double contentWidth = 720,
    double height = 16,
    bool attachControllerToScrollable = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          // Align breaks the route's tight constraints so the SizedBox
          // actually sizes the rail (the unified scrollbar derives its
          // track from real layout, not the passed extents).
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: viewportWidth,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (attachControllerToScrollable)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      controller: controller,
                      child: SizedBox(width: contentWidth, height: height),
                    ),
                  TimelineHorizontalScrollbarRail(
                    key: scrollbarKey,
                    controller: controller,
                    viewportWidth: viewportWidth,
                    contentWidth: contentWidth,
                    height: height,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Positioned thumbPositioned(WidgetTester tester) {
    return tester.widget<Positioned>(
      find.ancestor(
        of: find.byKey(thumbKey),
        matching: find.byType(Positioned),
      ),
    );
  }

  testWidgets('rail stable key exists exactly once', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(tester, controller: controller);

    expect(find.byKey(scrollbarKey), findsOneWidget);
  });

  testWidgets('internal rail, track, and thumb keys exist exactly once', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(tester, controller: controller);

    expect(find.byKey(railKey), findsOneWidget);
    expect(find.byKey(trackKey), findsOneWidget);
    expect(find.byKey(thumbKey), findsOneWidget);
  });

  // F-409 (user, 2026-10-19): no line over the frame area's bar, and the
  // bar as thick as the lane that takes the pointer.
  testWidgets('no line over the rail: the bar is its whole height, and the '
      'thumb fills it', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(tester, controller: controller);

    final rail = tester.getRect(find.byKey(railKey));
    expect(tester.getRect(find.byKey(trackKey)), rail);
    expect(tester.getRect(find.byKey(thumbKey)).height, rail.height);
  });

  testWidgets('thumb is visible when content is wider than viewport', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(
      tester,
      controller: controller,
      viewportWidth: 240,
      contentWidth: 720,
      height: 16,
    );

    expect(find.byKey(thumbKey), findsOneWidget);
    expect(thumbPositioned(tester).width, greaterThan(0));
  });

  testWidgets('thumb width respects minimum width', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(
      tester,
      controller: controller,
      viewportWidth: 240,
      contentWidth: 4800,
      height: 16,
    );

    expect(thumbPositioned(tester).width, 32);
  });

  // 🗣️F-697 (유저 2026-12-12): 「타임라인/콘티패널의 스크롤바만 예외로 안차도
  // 항상 보이도록」 — an exception to F-692-Q1 「넘칠 때만 — 앱 전체 한 법」.
  // ↩️F-692 left the lane empty here too (12-10 to 12-12).
  testWidgets('content that does not exceed the viewport: the thumb fills '
      'the lane', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);

    await pumpRail(
      tester,
      controller: controller,
      viewportWidth: 240,
      contentWidth: 240,
      height: 16,
    );

    expect(tester.getSize(find.byKey(trackKey)).width, 240);
    expect(tester.getSize(find.byKey(thumbKey)).width, 240);
  });

  testWidgets(
    'rail uses provided external controller, and its lane and thumb act '
    'on it',
    (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await pumpRail(
        tester,
        controller: controller,
        viewportWidth: 240,
        contentWidth: 720,
        height: 16,
        attachControllerToScrollable: true,
      );

      expect(controller.hasClients, isTrue);

      final rail = tester.widget<TimelineHorizontalScrollbarRail>(
        find.byKey(scrollbarKey),
      );
      expect(rail.controller, same(controller));

      // Measured by what they DO, not by which detector they hang on: the
      // thumb's drag is the bar's grip now (F-202), not a GestureDetector's.
      await tester.tapAt(
        tester.getTopLeft(find.byKey(trackKey)) + const Offset(220, 8),
      );
      await tester.pump();
      expect(controller.offset, greaterThan(0), reason: 'a lane tap jumps');
      final jumped = controller.offset;

      await tester.drag(find.byKey(thumbKey), const Offset(-60, 0));
      await tester.pump();
      expect(controller.offset, lessThan(jumped), reason: 'the thumb drags');
    },
  );
}
