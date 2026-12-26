import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';

/// The hand on the screen holds still past the long-press time, and is asked
/// what it is doing — on the second frame after the clock rings
/// (`onceTheHandIsHeard`).
///
/// ⛔Not one pump of that time: nothing has been asked by then, and a test
/// that no menu opens passes whatever the press would open.
Future<void> holdPastTheLongPress(WidgetTester tester) async {
  await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
  await tester.pump();
}

/// A long press in the middle of [target], let go once it has been asked:
/// `tester.longPress` lets go before that.
Future<void> longPress(WidgetTester tester, Finder target) =>
    longPressAt(tester, tester.getCenter(target));

/// A long press at [place], let go once it has been asked.
Future<void> longPressAt(WidgetTester tester, Offset place) async {
  final hand = await tester.startGesture(place);
  await holdPastTheLongPress(tester);
  await hand.up();
}
