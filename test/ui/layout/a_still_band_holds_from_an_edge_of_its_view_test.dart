import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/layout/device_grid_scroll_controller.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart' show sizedAlong;

/// What the pinned sections stand in (F-689): content at an end of a
/// scrolled body that stays in view once the scroll has brought it to that
/// edge — carried with the content before then — and is pressed where it
/// shows.
void main() {
  const viewExtent = 200.0;
  const contentExtent = 1000.0;
  const band = 50.0;
  const bandKey = ValueKey<String>('band');

  Future<ScrollController> pump(
    WidgetTester tester, {
    required Axis axis,
    required ScrollStillHold hold,
    VoidCallback? onPressed,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final atEnd = hold == ScrollStillHold.atTrailingEdge;
    final along = axis == Axis.vertical;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: viewExtent,
            height: viewExtent,
            child: SingleChildScrollView(
              controller: controller,
              // A body pulled past its start, as a touch pulls one.
              physics: const BouncingScrollPhysics(),
              scrollDirection: axis,
              child: sizedAlong(
                axis,
                along: contentExtent,
                across: viewExtent,
                child: Stack(
                  children: [
                    // Over the whole content, the band at its end inside:
                    // a press is asked of the box where it was laid
                    // before it is asked where the box is held.
                    Positioned.fill(
                      child: ScrollStill(
                        controller: controller,
                        axisDirection: along
                            ? AxisDirection.down
                            : AxisDirection.right,
                        hold: hold,
                        child: Align(
                          alignment: along
                              ? (atEnd
                                    ? Alignment.bottomLeft
                                    : Alignment.topLeft)
                              : (atEnd
                                    ? Alignment.topRight
                                    : Alignment.topLeft),
                          child: sizedAlong(
                            axis,
                            along: band,
                            across: viewExtent,
                            child: GestureDetector(
                              key: bandKey,
                              onTap: onPressed,
                              child: const ColoredBox(
                                color: Color(0xFF000000),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return controller;
  }

  Offset bandAt(WidgetTester tester) => tester.getTopLeft(find.byKey(bandKey));

  testWidgets('at the leading edge: carried to the top, then held there — and '
      'pressed where it shows', (tester) async {
    var presses = 0;
    final controller = await pump(
      tester,
      axis: Axis.vertical,
      hold: ScrollStillHold.atLeadingEdge,
      onPressed: () => presses += 1,
    );
    expect(bandAt(tester).dy, 0);
    controller.jumpTo(300);
    await tester.pump();
    expect(bandAt(tester).dy, 0, reason: 'the rows scroll under it');
    await tester.tapAt(const Offset(10, band / 2));
    expect(presses, 1, reason: 'pressed where it is painted');
    controller.jumpTo(800);
    await tester.pump();
    expect(bandAt(tester).dy, 0);
    controller.jumpTo(-40);
    await tester.pump();
    expect(
      bandAt(tester).dy,
      40,
      reason: 'pulled past its start, it goes with the content',
    );
  });

  testWidgets('at the trailing edge: held at the end of the view while the '
      'content runs on past it, and in its place once the end shows', (
    tester,
  ) async {
    var presses = 0;
    final controller = await pump(
      tester,
      axis: Axis.horizontal,
      hold: ScrollStillHold.atTrailingEdge,
      onPressed: () => presses += 1,
    );
    expect(bandAt(tester).dx, viewExtent - band);
    await tester.tapAt(const Offset(viewExtent - band / 2, 10));
    expect(presses, 1, reason: 'pressed where it is painted');
    controller.jumpTo(400);
    await tester.pump();
    expect(bandAt(tester).dx, viewExtent - band);
    controller.jumpTo(contentExtent - viewExtent);
    await tester.pump();
    expect(bandAt(tester).dx, viewExtent - band, reason: 'its own place now');
  });

  testWidgets('always: still wherever the scroll stands, as before', (
    tester,
  ) async {
    final controller = await pump(
      tester,
      axis: Axis.vertical,
      hold: ScrollStillHold.always,
    );
    controller.jumpTo(300);
    await tester.pump();
    expect(bandAt(tester).dy, 0);
  });
}
