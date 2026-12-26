import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';

void main() {
  group('AppScrollbarGeometry', () {
    test('thumb extent is proportional to viewport/content ratio', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 300,
        viewportExtent: 100,
        contentExtent: 1000,
        offset: 0,
        minThumbExtent: 24,
      );

      expect(geometry.canScroll, isTrue);
      expect(geometry.maxScroll, 900);
      expect(geometry.thumbExtent, 30);
      expect(geometry.thumbTravel, 270);
      expect(geometry.thumbStart, 0);
    });

    test('thumb extent respects the minimum', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 240,
        viewportExtent: 240,
        contentExtent: 4800,
        offset: 0,
        minThumbExtent: 32,
      );

      expect(geometry.thumbExtent, 32);
    });

    // 🗣️F-692 (유저 2026-12-10): 「필요해지면 보이도록 … 공간은 지금처럼
    // 항상 차지」. ↩️The thumb filled the lane.
    test('there is no thumb when there is nothing to scroll', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 240,
        viewportExtent: 240,
        contentExtent: 240,
        offset: 0,
        minThumbExtent: 32,
      );

      expect(geometry.canScroll, isFalse);
      expect(geometry.thumbExtent, 0);
      expect(geometry.thumbStart, 0);
    });

    // 🗣️F-697 (유저 2026-12-12): 「타임라인/콘티패널의 스크롤바만 예외로
    // 안차도 항상 보이도록」 — those bars say [AppScrollbarFitted.filled].
    test('a filled lane''s thumb is the whole lane when there is nothing '
        'to scroll, and scrolls nothing', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 240,
        viewportExtent: 240,
        contentExtent: 120,
        offset: 30,
        minThumbExtent: 32,
        fitted: AppScrollbarFitted.filled,
      );

      expect(geometry.canScroll, isFalse);
      expect((geometry.thumbStart, geometry.thumbExtent), (0, 240));
      expect(geometry.offsetForThumbStart(100), 0);
    });

    test('offset and thumb start round-trip', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 300,
        viewportExtent: 100,
        contentExtent: 1000,
        offset: 450,
        minThumbExtent: 24,
      );

      expect(geometry.thumbStart, closeTo(135, 1e-9));
      expect(
        geometry.offsetForThumbStart(geometry.thumbStart),
        closeTo(450, 1e-9),
      );
    });

    test('offset clamps into the scrollable range', () {
      final geometry = AppScrollbarGeometry(
        trackExtent: 300,
        viewportExtent: 100,
        contentExtent: 1000,
        offset: 5000,
        minThumbExtent: 24,
      );

      expect(geometry.offset, 900);
      expect(geometry.thumbStart, geometry.thumbTravel);
    });
  });

  group('AppScrollbar', () {
    const laneSize = 300.0;

    Future<double Function()> pumpBar(
      WidgetTester tester, {
      required Axis axis,
      AppScrollbarLanePress lanePress = AppScrollbarLanePress.relativeDrag,
      double viewportExtent = 100,
      double contentExtent = 1000,
      double initialOffset = 0,
      VoidCallback? onChangeEnd,
      bool enabled = true,
      AppScrollbarFitted fitted = AppScrollbarFitted.empty,
    }) async {
      var offset = initialOffset;
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: StatefulBuilder(
              builder: (context, setState) => sizedAlong(
                axis,
                along: laneSize,
                across: 14,
                child: AppScrollbar(
                  key: const ValueKey<String>('app-scrollbar-under-test'),
                  axis: axis,
                  offset: offset,
                  viewportExtent: viewportExtent,
                  contentExtent: contentExtent,
                  lanePress: lanePress,
                  minThumbExtent: 24,
                  thumbKey: const ValueKey<String>('app-scrollbar-thumb'),
                  laneKey: const ValueKey<String>('app-scrollbar-lane'),
                  onOffsetChanged: (next) => setState(() => offset = next),
                  onChangeEnd: onChangeEnd,
                  enabled: enabled,
                  fitted: fitted,
                ),
              ),
            ),
          ),
        ),
      );
      return () => offset;
    }

    double thumbStartFor(double offset) => AppScrollbarGeometry(
      trackExtent: laneSize,
      viewportExtent: 100,
      contentExtent: 1000,
      offset: offset,
      minThumbExtent: 24,
    ).thumbStart;

    testWidgets('relative drag moves the thumb 1:1 with the pointer', (
      tester,
    ) async {
      final offsetOf = await pumpBar(tester, axis: Axis.horizontal);

      await tester.drag(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        const Offset(100, 0),
      );
      await tester.pump();

      expect(thumbStartFor(offsetOf()), closeTo(100, 0.001));
    });

    testWidgets('vertical relative drag moves the thumb 1:1', (tester) async {
      final offsetOf = await pumpBar(tester, axis: Axis.vertical);

      await tester.drag(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        const Offset(0, 100),
      );
      await tester.pump();

      expect(thumbStartFor(offsetOf()), closeTo(100, 0.001));
    });

    testWidgets('drag clamps the offset to the scrollable range', (
      tester,
    ) async {
      final offsetOf = await pumpBar(tester, axis: Axis.horizontal);
      final bar = find.byKey(
        const ValueKey<String>('app-scrollbar-under-test'),
      );

      await tester.drag(bar, const Offset(1000, 0));
      await tester.pump();
      expect(offsetOf(), 900);

      await tester.drag(bar, const Offset(-1000, 0));
      await tester.pump();
      expect(offsetOf(), 0);
    });

    testWidgets('drag is ignored when there is no scroll range', (
      tester,
    ) async {
      var changeEnds = 0;
      final offsetOf = await pumpBar(
        tester,
        axis: Axis.horizontal,
        viewportExtent: 300,
        contentExtent: 100,
        onChangeEnd: () => changeEnds += 1,
      );

      await tester.drag(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        const Offset(100, 0),
      );
      await tester.pump();

      expect(offsetOf(), 0);
      expect(changeEnds, 0);
    });

    testWidgets('lane tap jumps the thumb to the pointer in '
        'jumpToPointer mode', (tester) async {
      final offsetOf = await pumpBar(
        tester,
        axis: Axis.horizontal,
        lanePress: AppScrollbarLanePress.jumpToPointer,
      );

      final laneTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
      );
      await tester.tapAt(laneTopLeft + const Offset(200, 7));
      await tester.pump();

      // Thumb (30 wide) centers at the pointer: start 185 of 270 travel.
      expect(thumbStartFor(offsetOf()), closeTo(185, 0.001));
    });

    testWidgets('lane tap does nothing in relativeDrag mode', (tester) async {
      final offsetOf = await pumpBar(tester, axis: Axis.horizontal);

      final laneTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
      );
      await tester.tapAt(laneTopLeft + const Offset(200, 7));
      await tester.pump();

      expect(offsetOf(), 0);
    });

    testWidgets('where the thumb alone takes a press, what lies under the '
        'lane takes the rest, and the thumb still drags', (tester) async {
      var under = 0;
      var offset = 0.0;
      for (final axis in Axis.values) {
        under = 0;
        offset = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: StatefulBuilder(
                builder: (context, setState) => sizedAlong(
                  axis,
                  along: laneSize,
                  across: 14,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => under += 1,
                      ),
                      AppScrollbar(
                        axis: axis,
                        offset: offset,
                        viewportExtent: 100,
                        contentExtent: 1000,
                        lanePress: AppScrollbarLanePress.thumbAlone,
                        minThumbExtent: 24,
                        onOffsetChanged: (next) =>
                            setState(() => offset = next),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        Offset at(double along) =>
            offsetAlong(axis, along: along, across: 7);

        await tester.tapAt(at(200));
        await tester.pump();
        expect((under, offset), (1, 0), reason: '$axis beside the thumb');

        await tester.tapAt(at(15));
        await tester.pump();
        expect((under, offset), (1, 0), reason: '$axis on the thumb');

        await tester.dragFrom(
          at(15),
          offsetAlong(axis, along: 100, across: 0),
        );
        await tester.pump();
        expect(thumbStartFor(offset), closeTo(100, 0.001), reason: '$axis');
      }
    });

    // F-77: a panbar over an empty stage keeps its place and takes nothing.
    testWidgets('disabled, a lane tap jumps nothing', (tester) async {
      final offsetOf = await pumpBar(
        tester,
        axis: Axis.horizontal,
        lanePress: AppScrollbarLanePress.jumpToPointer,
        enabled: false,
      );

      final laneTopLeft = tester.getTopLeft(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
      );
      await tester.tapAt(laneTopLeft + const Offset(200, 7));
      await tester.pump();

      expect(offsetOf(), 0);
    });

    testWidgets('disabled, a drag moves nothing', (tester) async {
      final offsetOf = await pumpBar(
        tester,
        axis: Axis.horizontal,
        enabled: false,
      );

      await tester.drag(
        find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        const Offset(100, 0),
      );
      await tester.pump();

      expect(offsetOf(), 0);
    });

    testWidgets('onChangeEnd fires exactly once on drag end', (tester) async {
      var changeEnds = 0;
      await pumpBar(
        tester,
        axis: Axis.horizontal,
        onChangeEnd: () => changeEnds += 1,
      );

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        ),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(changeEnds, 0);

      await gesture.up();
      await tester.pump();
      expect(changeEnds, 1);
    });

    testWidgets('onChangeEnd fires exactly once on drag cancel', (
      tester,
    ) async {
      var changeEnds = 0;
      await pumpBar(
        tester,
        axis: Axis.horizontal,
        onChangeEnd: () => changeEnds += 1,
      );

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('app-scrollbar-under-test')),
        ),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();

      await gesture.cancel();
      await tester.pump();
      expect(changeEnds, 1);
    });

    Color? thumbColour(WidgetTester tester) {
      return tester
          .renderObject<RenderAppScrollbarThumb>(
            find.byKey(const ValueKey<String>('app-scrollbar-thumb')),
          )
          .color;
    }

    double thumbThickness(WidgetTester tester, Axis axis) => extentAcross(
      axis,
      tester.getSize(find.byKey(const ValueKey<String>('app-scrollbar-thumb'))),
    );

    // F-409 (user, 2026-10-19): 「실제 인식되는 범위보다 스크롤바가 작은데 이런거
    // 개선. 조작 가능한 만큼 위젯의 모양새가 위치하도록」.
    for (final axis in Axis.values) {
      testWidgets('the thumb is as thick as its lane, in the app\'s one '
          'corner (${axis.name})', (tester) async {
        await pumpBar(tester, axis: axis);
        final lane = tester.getRect(
          find.byKey(const ValueKey<String>('app-scrollbar-lane')),
        );
        expect(thumbThickness(tester, axis), extentAcross(axis, lane.size));
        final thumb = tester.renderObject<RenderAppScrollbarThumb>(
          find.byKey(const ValueKey<String>('app-scrollbar-thumb')),
        );
        expect(
          thumb.shape,
          AppShapes.control(extentAcross(axis, lane.size)),
        );
      });
    }

    testWidgets('a press turns the thumb accent and releasing restores it', (
      tester,
    ) async {
      await pumpBar(tester, axis: Axis.vertical);
      final bar = find.byKey(
        const ValueKey<String>('app-scrollbar-under-test'),
      );
      expect(thumbColour(tester), AppColors.hairlineStrong);

      final gesture = await tester.startGesture(tester.getCenter(bar));
      await tester.pump();
      expect(thumbColour(tester), AppColors.accent);

      await gesture.up();
      await tester.pump();
      expect(thumbColour(tester), AppColors.hairlineStrong);
    });

    // 🗣️F-692 (유저 2026-12-10): 「역시 필요해지면 보이도록 … 공간은
    // 지금처럼 항상 차지」 — a panel's list stands so whenever it fits.
    // ↩️A full-lane thumb stood there, lit by a press so it would not read
    // as dead — as the timeline's and the conte panel's bars still do (F-697).
    testWidgets('with nothing to scroll the lane stays and holds no thumb; '
        'it comes when there is something to scroll', (tester) async {
      await pumpBar(
        tester,
        axis: Axis.vertical,
        viewportExtent: 300,
        contentExtent: 100,
      );
      final lane = find.byKey(const ValueKey<String>('app-scrollbar-lane'));
      final thumb = find.byKey(const ValueKey<String>('app-scrollbar-thumb'));
      expect(tester.getSize(lane), const Size(14, laneSize));
      expect(thumb, findsNothing);

      await pumpBar(tester, axis: Axis.vertical);
      expect(tester.getSize(lane), const Size(14, laneSize));
      expect(thumb, findsOneWidget);
    });

    // 🗣️F-697 (유저 2026-12-12): 「타임라인/콘티패널의 스크롤바만 예외로
    // 안차도 항상 보이도록」.
    testWidgets('a filled lane with nothing to scroll stands a thumb as long '
        'as itself, lit by a press like any thumb', (tester) async {
      final offsetOf = await pumpBar(
        tester,
        axis: Axis.vertical,
        viewportExtent: 300,
        contentExtent: 100,
        fitted: AppScrollbarFitted.filled,
      );
      final thumb = find.byKey(const ValueKey<String>('app-scrollbar-thumb'));
      expect(tester.getSize(thumb), const Size(14, laneSize));

      final gesture = await tester.startGesture(tester.getCenter(thumb));
      await tester.pump();
      expect(thumbColour(tester), AppColors.accent);
      await gesture.moveBy(const Offset(0, 40));
      await gesture.up();
      await tester.pump();
      expect(
        (thumbColour(tester), offsetOf()),
        (AppColors.hairlineStrong, 0),
      );
    });

    testWidgets('hovering brightens the thumb to white', (tester) async {
      await pumpBar(tester, axis: Axis.vertical);
      final bar = find.byKey(
        const ValueKey<String>('app-scrollbar-under-test'),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);

      await mouse.moveTo(tester.getCenter(bar));
      await tester.pump();
      expect(thumbColour(tester), Colors.white);

      // Well clear of the bar: it is pinned to the top-left, so the origin
      // is still inside it.
      await mouse.moveTo(const Offset(200, 200));
      await tester.pump();
      expect(thumbColour(tester), AppColors.hairlineStrong);
    });

    testWidgets('disabled, neither hovering nor pressing lights the thumb', (
      tester,
    ) async {
      await pumpBar(tester, axis: Axis.vertical, enabled: false);
      final bar = find.byKey(
        const ValueKey<String>('app-scrollbar-under-test'),
      );

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(bar));
      await tester.pump();
      expect(thumbColour(tester), AppColors.hairlineStrong);

      await mouse.down(tester.getCenter(bar));
      await tester.pump();
      expect(thumbColour(tester), AppColors.hairlineStrong);
      await mouse.up();
    });

    testWidgets('thumb thickness is the same at rest, hovered and pressed', (
      tester,
    ) async {
      await pumpBar(tester, axis: Axis.vertical);
      final bar = find.byKey(
        const ValueKey<String>('app-scrollbar-under-test'),
      );
      final atRest = thumbThickness(tester, Axis.vertical);

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(bar));
      await tester.pump();
      expect(thumbThickness(tester, Axis.vertical), atRest);

      final gesture = await tester.startGesture(tester.getCenter(bar));
      await tester.pump();
      expect(thumbThickness(tester, Axis.vertical), atRest);

      await gesture.up();
      await tester.pump();
      expect(thumbThickness(tester, Axis.vertical), atRest);
    });
  });

  test('a scope that changes its lane tells the bars under it; one that '
      'keeps it does not', () {
    const thick = AppScrollbarLaneScope(
      lane: AppScrollbarLane.thick,
      child: SizedBox(),
    );
    const thin = AppScrollbarLaneScope(
      lane: AppScrollbarLane.thin,
      child: SizedBox(),
    );
    expect(thick.updateShouldNotify(thin), isTrue);
    expect(thin.updateShouldNotify(thin), isFalse);
  });

  group('AppControllerScrollbar', () {
    testWidgets('thumb drag scrolls the controller', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              height: 120,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      controller: controller,
                      child: const SizedBox(width: 720, height: 10),
                    ),
                  ),
                  SizedBox(
                    height: 14,
                    child: AppControllerScrollbar(
                      controller: controller,
                      axis: Axis.horizontal,
                      thumbKey: const ValueKey<String>('controller-thumb'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      await tester.drag(
        find.byKey(const ValueKey<String>('controller-thumb')),
        const Offset(60, 0),
      );
      await tester.pump();

      expect(controller.offset, greaterThan(0));
      expect(controller.offset, lessThanOrEqualTo(480));
    });

    testWidgets('programmatic jump moves the thumb', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              height: 120,
              child: Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      controller: controller,
                      child: const SizedBox(width: 720, height: 10),
                    ),
                  ),
                  SizedBox(
                    height: 14,
                    child: AppControllerScrollbar(
                      controller: controller,
                      axis: Axis.horizontal,
                      thumbKey: const ValueKey<String>('controller-thumb'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final before = tester.getTopLeft(
        find.byKey(const ValueKey<String>('controller-thumb')),
      );
      controller.jumpTo(240);
      await tester.pump();
      final after = tester.getTopLeft(
        find.byKey(const ValueKey<String>('controller-thumb')),
      );

      expect(after.dx, greaterThan(before.dx));
    });

    testWidgets('🚨a view grown or shrunk under a still scroll is measured '
        'again — nothing rebuilds the bar, its lane moves with the view '
        '(F-668)', (tester) async {
      // 🗣️F-668 (유저 2026-12-08): 「변형도구 세로 스크롤바, 패널 세로길이같은거
      // 바뀌면 전혀 갱신안됨」.
      final height = ValueNotifier<double>(200);
      addTearDown(height.dispose);
      // Built once: a new height lays it out again and builds none of it.
      final content = ContentScrollbar(
        builder: (context, controller) => ListView(
          controller: controller,
          children: const [SizedBox(height: 400)],
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: ValueListenableBuilder<double>(
              valueListenable: height,
              builder: (context, extent, child) =>
                  SizedBox(width: 200, height: extent, child: child),
              child: content,
            ),
          ),
        ),
      );
      await tester.pump();
      AppScrollbar bar() => tester.widget<AppScrollbar>(find.byType(AppScrollbar));
      expect(bar().viewportExtent, 200);
      expect(bar().contentExtent, 400);

      height.value = 300;
      await tester.pump();
      await tester.pump();
      expect(bar().viewportExtent, 300);
      expect(bar().contentExtent, 400);

      height.value = 120;
      await tester.pump();
      await tester.pump();
      expect(bar().viewportExtent, 120);
    });

    testWidgets('fallback extents size the thumb before attachment', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              height: 14,
              child: AppControllerScrollbar(
                controller: controller,
                axis: Axis.horizontal,
                minThumbExtent: 32,
                fallbackViewportExtent: 240,
                fallbackContentExtent: 720,
                thumbKey: const ValueKey<String>('controller-thumb'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final thumbPositioned = tester.widget<Positioned>(
        find.ancestor(
          of: find.byKey(const ValueKey<String>('controller-thumb')),
          matching: find.byType(Positioned),
        ),
      );
      expect(thumbPositioned.width, 80);
    });
  });
}
