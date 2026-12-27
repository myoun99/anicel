import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/canvas/presses_wait_for_the_frame.dart';

/// [PressesWaitForTheFrame] over a canvas a test lays out itself: which
/// press goes when, by whether the canvas is laid out as each comes.
/// (`a_stroke_goes_to_the_frame_stepped_to_test` has what lays it out.)
void main() {
  late List<String> heard;
  late bool isLaidOut;

  /// Told as a press reaches the canvas.
  late void Function() asOneLands;

  setUp(() {
    heard = [];
    isLaidOut = true;
    asOneLands = () {};
  });

  Future<void> aCanvas(WidgetTester tester) => tester.pumpWidget(
    PressesWaitForTheFrame(
      standing: null,
      isLaidOut: () => isLaidOut,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          heard.add('down ${event.localPosition.dx}');
          asOneLands();
        },
        onPointerUp: (event) => heard.add('up ${event.localPosition.dx}'),
        child: const SizedBox.expand(),
      ),
    ),
  );

  Future<void> tapAt(WidgetTester tester, double dx) =>
      tester.tapAt(Offset(dx, 40));

  testWidgets('a press that comes after one held goes after it, though the '
      'canvas is laid out by then', (tester) async {
    await aCanvas(tester);
    isLaidOut = false;
    await tapAt(tester, 10);
    // A tool put down and taken up again: nothing is to be built.
    isLaidOut = true;
    await tapAt(tester, 20);
    expect(heard, isEmpty);

    await tester.pump();
    expect(heard, ['down 10.0', 'up 10.0', 'down 20.0', 'up 20.0']);
    await tapAt(tester, 30);
    expect(heard.skip(4), ['down 30.0', 'up 30.0']);
  });

  testWidgets('🚨one handed on behind a press that stands the canvas elsewhere '
      'waits till it is laid out there', (tester) async {
    await aCanvas(tester);
    isLaidOut = false;
    await tapAt(tester, 10);
    await tapAt(tester, 20);
    await tapAt(tester, 30);
    isLaidOut = true;
    asOneLands = () => isLaidOut = false;

    await tester.pump();
    expect(heard, ['down 10.0', 'up 10.0']);

    isLaidOut = true;
    asOneLands = () {};
    await tester.pump();
    expect(heard.skip(2), ['down 20.0', 'up 20.0', 'down 30.0', 'up 30.0']);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
