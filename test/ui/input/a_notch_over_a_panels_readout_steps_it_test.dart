import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/wheel_law.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/overflow_scrollers.dart';

import '../../helpers/rail_group_button.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// Card the-timeline-zoom-readout-ignores-the-wheel (검증/서피스 2026-12-19,
/// a real wheel on a release build): three notches over the timeline's or the
/// storyboard's zoom readout did nothing, where the canvas's own went a
/// percent a notch. The readout's own pin saw the widget alone; in the app a
/// dock's panel stands in a scroller that is there always and scrolls only
/// where the room is short (`OverflowScrollers`), and the readout gave the
/// notch up to it.
void main() {
  Future<void> notch(WidgetTester tester, Offset at, double dy) async {
    final wheel = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(wheel.hover(at));
    await tester.sendEventToBinding(wheel.scroll(Offset(0, dy)));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯on the real page: the timeline\'s zoom, the storyboard\'s and '
      'the canvas\'s go a percent a notch — and a layer\'s row keeps its '
      'value', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    Future<void> aPercentANotch(String key) async {
      final readout = find.byWidgetPredicate(
        (widget) => widget is DragValueLabel && widget.keyValue == key,
      );
      double percent() => double.parse(
        tester.widget<DragValueLabel>(readout).text.replaceAll('%', ''),
      );
      final at = tester.getCenter(readout);
      final was = percent();
      await notch(tester, at, 100);
      expect(percent(), closeTo(was - 1, 0.01), reason: '$key, down');
      await notch(tester, at, -100);
      expect(percent(), closeTo(was, 0.01), reason: '$key, up');
    }

    await aPercentANotch('canvas-viewport-zoom-label');
    await aPercentANotch('timeline-zoom-readout');

    // A layer's opacity stands in the list of the rows, which all fit here.
    final rows = find.byWidgetPredicate(
      (widget) => widget is FieldSlider && widget.key == null,
    );
    final bar = tester.widget<FieldSlider>(rows.first);
    await notch(tester, tester.getCenter(rows.first), 100);
    expect(tester.widget<FieldSlider>(rows.first).value, bar.value);

    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    await aPercentANotch('timeline-zoom-readout');
    await untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );

    // A rail's column is such a scroller too: no value stands under it
    // alone today, and one laid there hears the wheel by this.
    for (final right in const [false, true]) {
      expect(
        tester.widget<SingleChildScrollView>(railScroll(right: right)).physics,
        isA<ShortRoomScrollPhysics>(),
      );
    }
  });

  group('a value standing in a floor', () {
    Future<List<double>> pump(
      WidgetTester tester, {
      required double room,
      bool inAList = false,
      double? aboutIt,
    }) async {
      final steps = <double>[];
      final value = Align(
        alignment: Alignment.topLeft,
        child: DragValueLabel(
          keyValue: 'value',
          text: '10%',
          tooltip: 'Value',
          width: 60,
          onDragDelta: steps.add,
        ),
      );
      final floored = SizedBox(
        width: 300,
        height: room,
        child: OverflowScrollers(
          minHeight: 200,
          // ⛔Not a `ListView`: one with no controller says it scrolls
          // however short it is, and the pin would ask it nothing.
          child: inAList
              ? SingleChildScrollView(child: SizedBox(height: 40, child: value))
              : value,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: aboutIt == null
                  ? floored
                  : SizedBox(
                      width: 300,
                      height: aboutIt,
                      child: OverflowScrollers(minHeight: room, child: floored),
                    ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return steps;
    }

    final value = find.byKey(const ValueKey<String>('value'));
    double floorAt(WidgetTester tester) => tester
        .stateList<ScrollableState>(find.byType(Scrollable))
        .firstWhere((s) => s.axisDirection == AxisDirection.down)
        .position
        .pixels;

    testWidgets('takes the notch where the room holds the floor', (
      tester,
    ) async {
      final steps = await pump(tester, room: 240);
      await notch(tester, tester.getCenter(value), 20);
      expect(steps, [-1]);
      expect(floorAt(tester), 0);
    });

    testWidgets('gives it to the floor where the room is short — at its end '
        'too, where the floor goes no further', (tester) async {
      final steps = await pump(tester, room: 180);
      await notch(tester, tester.getCenter(value), 20);
      expect(floorAt(tester), 20);
      expect(steps, isEmpty);

      await notch(tester, tester.getCenter(value), 20);
      expect(floorAt(tester), 20);
      expect(steps, isEmpty, reason: 'the hand is scrolling still');
    });

    testWidgets('gives it to what is short about it, its own floor held', (
      tester,
    ) async {
      final steps = await pump(tester, room: 240, aboutIt: 210);
      await notch(tester, tester.getCenter(value), 20);
      expect(floorAt(tester), 20, reason: 'the one about it');
      expect(steps, isEmpty);
    });

    testWidgets('🚨gives it to a list however short: a value in a row does '
        'not turn on how many rows there are', (tester) async {
      final steps = await pump(tester, room: 240, inAList: true);
      await notch(tester, tester.getCenter(value), 20);
      expect(steps, isEmpty);
    });
  });
}
